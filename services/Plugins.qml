pragma Singleton

import "deck.js" as Deck
import Hornero
import qs.config
import qs.utils
import Quickshell
import Quickshell.Io
import QtQuick

// Community plugin runtime state (M2). horneroctl is the single writer
// of lifecycle state (install/enable/disable/remove); this service only
// discovers what is enabled and tracks load outcomes for the host.
//
// Manifest v2 (shell#373): one package may declare several entry
// points in `surfaces` (background, bar, dashboard, desktop and
// settings — hosted in Control Center › Extensions — plus the
// launcher surface, hosted by PluginLauncherHost into the
// launcher provider registry).
// Each entry keeps an effective `surfaces` map — name to
// {entrypoint, enabled} — derived by PluginHost from the manifest;
// v1 manifests derive exactly the single placement/entrypoint surface
// and behave as before. The per-surface lists below hand each host a
// copy of the entry whose `entrypoint` is that surface's file, so the
// hosts' Loader contract (modelData.id + modelData.entrypoint) is
// unchanged. Surfaces and capabilities are declarations only: naming
// one grants no privilege and enforces nothing at runtime.
//
// Trust label, stated once and never softened: enabled plugin QML runs
// inside Quickshell with the logged-in user's privileges. It is NOT
// sandboxed, and the static contract validator is not a security
// certification. Only enable plugins whose source you have reviewed.
Singleton {
    id: root

    // Entries: {id, name, version, enabled, installed, state, detail,
    // loadStartedAtMs, loadMs, attempts, diagnostics}
    // state: pending | loaded | failed | disabled | safe-mode
    property var entries: []
    // id -> Date.now() at which a host first began instantiating that
    // plugin's entrypoint since the last discovery. Kept OUT of `entries`
    // on purpose: a Loader reports `Loading` synchronously while its
    // Repeater delegate is being created, which happens inside the change
    // notification of the very host list derived from `entries`
    // (StableList.source, PluginDesktopWidgets.deckEntries). Writing
    // `entries` from there re-entered those bindings ("Binding loop
    // detected"). Nothing derives a model from this map.
    property var hostLoadClock: ({})
    property bool discovered: false
    property string discoveryError: ""
    property string buffer: ""
    readonly property bool loading: listProcess.running

    // Diagnostics & safe recovery (shell#380). Safe mode is effective
    // when forced at launch (HORNERO_SAFE_MODE=1/true, read before any
    // plugin manifest exists in memory) or persisted in config. While
    // it is on, hosts receive no entries: no manifest is parsed and no
    // plugin QML is instantiated, so a malformed or crash-looping
    // plugin cannot block the (core, non-plugin) recovery UI in
    // Control Center › Extensions, where it can still be disabled via
    // horneroctl. Safe mode never writes lifecycle state itself.
    readonly property bool safeModeEnv: ["1", "true"].includes((Quickshell.env("HORNERO_SAFE_MODE") ?? "").toLowerCase())
    readonly property bool safeMode: root.safeModeEnv || Config.plugins.safeMode === true
    readonly property double startedAtMs: Date.now()
    // Performance budgets: advisory diagnostics only — exceeding one
    // is flagged in status/UI, never enforced by killing plugin QML
    // (in-process QML cannot be preempted; see trust label above).
    readonly property int slowLoadBudgetMs: 2000
    // Shared provider telemetry for the Extensions cost readout (gap #4):
    // {domain: {leases, intervalMs, samples, meanMs}}, the same shape as
    // `qs ipc call plugins telemetry`. PluginHost refreshes it every 2 s
    // only while a viewer holds a watch (telemetryWatchers > 0), so an
    // idle shell pays nothing for it.
    property var providerTelemetry: ({})
    property int telemetryWatchers: 0
    readonly property int churnAttemptBudget: 5
    readonly property int churnWindowMs: 60000
    // Bounded, secret-redacted event log: {atMs, id, event, detail}.
    property var diagnosticsLog: []

    // Desktop widget edit mode (PluginKit 3): while true, desktop widget
    // frames show move/resize handles and persist the person's geometry.
    // Session state, never persisted; entered from Control Center or
    // `qs ipc call plugins editDesktop`.
    property bool desktopEditing: false
    // Request flag to open the "+ Add Widget" drawer inside Desktop Studio.
    property bool desktopDrawerRequested: false
    // Ids of enabled desktop widgets the solver could not place (no room);
    // reported by `plugins status`, never drawn overlapping another.
    property var desktopNoRoom: []

    // Loader error strings can embed URLs or argv a plugin built from
    // its own settings; redact credential-looking assignments before
    // anything is logged, stored, or shown.
    function sanitizeDetail(detail: var): string {
        return (detail ?? "").toString()
            .replace(/(token|password|passwd|secret|api[_-]?key|authorization)(\s*[=:]\s*)\S+/gi, "$1$2<redacted>")
            .replace(/Bearer\s+\S+/gi, "Bearer <redacted>")
            .slice(0, 200);
    }

    function logDiagnostic(id: string, event: string, detail: string): void {
        const next = root.diagnosticsLog.concat([{
            atMs: Date.now(),
            id: id,
            event: event,
            detail: root.sanitizeDetail(detail)
        }]);
        root.diagnosticsLog = next.slice(-50);
    }

    function diagnosticsFor(id: string): var {
        return root.diagnosticsLog.filter(entry => entry.id === id);
    }

    // Excessive reload/poll churn visible to the host: load attempts
    // inside the churn window. Plugin-internal Timers are not
    // observable in-process; scripts/validate_plugin.py flags
    // sub-second literal Timer intervals statically instead.
    function attemptDiagnostics(entry: var, loadMs: int): var {
        const codes = [];
        if (loadMs > root.slowLoadBudgetMs)
            codes.push("slow-load");
        const now = Date.now();
        const recent = (entry.attemptTimesMs || []).filter(at => now - at < root.churnWindowMs);
        if (recent.length >= root.churnAttemptBudget)
            codes.push("load-churn");
        return codes;
    }

    readonly property string pluginsDir: `${Paths.data}/plugins`

    function fileUrl(path: string): string {
        return "file://" + String(path).split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function allowedSystemPluginRoots(): var {
        return root._allowedSystemPluginRoots();
    }
    readonly property string systemPluginsDir: "/usr/share/hornero/plugins"

    function _validPluginId(id: var): bool {
        return typeof id === "string" && id.length > 0 && id !== "." && id !== ".."
            && !id.includes("/") && !id.includes("\\") && !id.includes("..")
            && !/[%#?\s\u0000-\u001f\u007f]/.test(id);
    }

    function _isCanonicalAbsPath(path: var): bool {
        if (typeof path !== "string" || path.length <= 1 || !path.startsWith("/") || path.endsWith("/"))
            return false;
        if (path.includes("\\") || path.includes("//") || /[%#?\t\n\r\f\v\u0000-\u001f\u007f]/.test(path))
            return false;
        const segments = path.split("/");
        for (let i = 1; i < segments.length; i++) {
            if (segments[i] === "." || segments[i] === "..")
                return false;
        }
        return true;
    }

    function _isSafeRelPath(path: var): bool {
        if (typeof path !== "string" || path === "" || path.length > 240)
            return false;
        if (path.startsWith("/") || path.endsWith("/"))
            return false;
        if (!/^[A-Za-z0-9._\/ -]+$/.test(path) || path.includes("//"))
            return false;
        const segments = path.split("/");
        for (let i = 0; i < segments.length; i++) {
            if (segments[i] === "" || segments[i] === "." || segments[i] === "..")
                return false;
        }
        return true;
    }

    function _allowedSystemPluginRoots(): var {
        const roots = [];
        const addRoot = candidate => {
            if (typeof candidate !== "string" || candidate === "")
                return;
            const trimmed = candidate.length > 1 ? candidate.replace(/\/+$/, "") : candidate;
            if (root._isCanonicalAbsPath(trimmed) && !roots.includes(trimmed))
                roots.push(trimmed);
        };
        const overrideDir = Quickshell.env("HORNERO_SYSTEM_PLUGINS_DIR") ?? "";
        addRoot(overrideDir);
        addRoot(root.systemPluginsDir);
        addRoot("/usr/local/share/hornero/plugins");
        const xdgDirs = Quickshell.env("XDG_DATA_DIRS") ?? "";
        if (xdgDirs !== "") {
            for (const dir of xdgDirs.split(":")) {
                const clean = dir.length > 1 ? dir.replace(/\/+$/, "") : dir;
                if (root._isCanonicalAbsPath(clean))
                    addRoot(`${clean}/hornero/plugins`);
            }
        }
        return roots;
    }

    // Multi-root payload directory resolution (M1.2): prefers the
    // verified `entry.path` emitted by horneroctl (e.g.
    // /usr/share/hornero/plugins/store/<id> or user pluginsDir/<id>)
    // only after strict path confinement, falling back safely to
    // `${root.pluginsDir}/${id}`. Invalid ids return "".
    function payloadDir(id: string): string {
        if (!root._validPluginId(id))
            return "";
        const fallback = `${root.pluginsDir}/${id}`;
        if (!root._isCanonicalAbsPath(fallback))
            return "";
        const entry = root.entryFor(id);
        const candidate = entry && typeof entry.path === "string" ? entry.path : "";
        if (!root._isCanonicalAbsPath(candidate) || !candidate.endsWith(`/${id}`))
            return fallback;
        if (candidate === fallback)
            return candidate;
        for (const sysRoot of root._allowedSystemPluginRoots()) {
            if (candidate === `${sysRoot}/store/${id}`)
                return candidate;
        }
        return fallback;
    }

    // PluginKit version gate. PluginHost reports the apiLevel of the
    // Hornero.PluginKit module the shell actually resolved (0 when it
    // predates the PluginKitInfo marker, -1 until probed). Manifests are
    // schemaVersion 3, so every extension needs a kit of at least
    // requiredKitLevel; a stale kit left on the QML import path by a
    // partial upgrade would otherwise fail each extension with raw QML
    // noise ("UiTextField is not a type"). While the kit is too old no
    // extension is hosted and each enabled one says so plainly.
    readonly property int requiredKitLevel: 3
    property int kitLevel: -1
    readonly property bool kitBlocked: root.kitLevel >= 0 && root.kitLevel < root.requiredKitLevel
    readonly property string kitMessage: root.kitBlocked
        ? qsTr("The installed PluginKit is too old (API level %1, this Shell needs %2). Update the hornero-shell package or point QML2_IMPORT_PATH at this Shell's plugin/qml. Extensions are not loaded until then.").arg(root.kitLevel).arg(root.requiredKitLevel)
        : ""
    // Hosts must not instantiate anything in safe mode, on a stale kit, or
    // while flushing QQmlEngine's component/directory cache on reload.
    property int reloadEpoch: 0
    property bool cacheFlushing: false
    readonly property bool hostingBlocked: root.safeMode || root.kitBlocked || root.cacheFlushing

    onKitBlockedChanged: root.applyKitGate()

    // Toggling safe mode live: hosts empty at once, so report it instead of
    // leaving stale "loaded" states, and rediscover when it is turned off.
    onSafeModeChanged: {
        if (root.safeMode)
            root.entries = root.entries.map(e => e.enabled && e.installed ? Object.assign({}, e, {
                state: "safe-mode",
                detail: qsTr("Safe mode is on: this plugin was not loaded. Disable it here, or turn safe mode off to load plugins again.")
            }) : e);
        else if (root.discovered)
            root.reload();
    }

    function applyKitGate(): void {
        if (!root.kitBlocked)
            return;
        console.warn(`[plugins] ${root.kitMessage}`);
        root.entries = root.entries.map(e => e.enabled && e.installed ? Object.assign({}, e, {
            state: "failed",
            detail: root.kitMessage
        }) : e);
    }

    function scheduleCacheFlush(): void {
        root.cacheFlushing = true;
        cacheFlushTimer.restart();
    }

    Timer {
        id: cacheFlushTimer

        interval: 16
        repeat: false
        onTriggered: {
            if (listProcess.running)
                return;
            if (typeof CUtils !== "undefined" && CUtils && typeof CUtils.clearQmlComponentCache === "function")
                CUtils.clearQmlComponentCache();
            root.reloadEpoch += 1;
            root.cacheFlushing = false;
        }
    }

    function reload(): void {
        if (listProcess.running)
            return;
        root.buffer = "";
        root.discoveryError = "";
        listProcess.running = true;
    }

    // Normalize an effective-surfaces map from PluginHost: keep only
    // object values with a string entrypoint; `enabled` defaults to
    // true unless it is explicitly false. Malformed shapes were
    // already rejected by PluginHost's runtime manifest gate, so this
    // is defence in depth, never a second parser with new rules.
    function normalizeSurfaces(surfaces: var, placement: string, entrypoint: string): var {
        const normalized = ({});
        if (surfaces && typeof surfaces === "object" && !Array.isArray(surfaces)) {
            for (const name in surfaces) {
                const surface = surfaces[name];
                if (surface && typeof surface === "object" && !Array.isArray(surface)
                        && typeof surface.entrypoint === "string" && surface.entrypoint !== "") {
                    normalized[name] = {
                        entrypoint: surface.entrypoint,
                        enabled: surface.enabled !== false
                    };
                    // Dashboard card hints (shell#378): keep only
                    // validated values; anything else degrades to the
                    // standard/uncategorized defaults at the host.
                    if (name === "bar" && ["status", "actions", "clock", "end"].includes(surface.section))
                        normalized[name].section = surface.section;
                    // Desktop widget hints (PluginKit 3): geometry
                    // defaults the desktop host starts from.
                    if (name === "desktop") {
                        for (const key of ["width", "height", "minWidth", "minHeight"]) {
                            if (Number.isInteger(surface[key]) && surface[key] >= 80 && surface[key] <= 1600)
                                normalized[name][key] = surface[key];
                        }
                        if (typeof surface.resizable === "boolean")
                            normalized[name].resizable = surface.resizable;
                        if (typeof surface.anchor === "string")
                            normalized[name].anchor = surface.anchor;
                        // RFC 0003: the extension reads its settings per
                        // instance (hostInstanceId), so extra instances
                        // may be added in Control Center.
                        if (surface.instances === true)
                            normalized[name].instances = true;
                    }
                    if (name === "dashboard") {
                        if (["compact", "standard", "wide"].includes(surface.size))
                            normalized[name].size = surface.size;
                        if (typeof surface.category === "string" && /\S/.test(surface.category) && surface.category.length <= 40
                                && surface.category.trim().toLowerCase() !== "pinned")
                            normalized[name].category = surface.category;
                    }
                }
            }
        }
        if (Object.keys(normalized).length === 0 && placement !== "" && entrypoint !== "")
            normalized[placement] = {
                entrypoint: entrypoint,
                enabled: true
            };
        return normalized;
    }

    // Extension settings declarations (shell#374), canonical QML
    // mirror of scripts/validate_plugin.py: closed type set
    // (boolean, integer, number, string, enum — no path type, so no
    // setting can name a filesystem path for the shell to open) plus
    // per-type constraints. A declaration that does not satisfy its
    // own rules is dropped here, so the Settings facade and the
    // generated Control Center UI only ever see well-formed
    // declarations; well-formed v1 declarations pass through
    // unchanged. Defence in depth: installed manifests were already
    // validated by horneroctl/validate_plugin.py.
    function settingDeclarationValid(declaration: var): bool {
        if (!declaration || typeof declaration !== "object" || Array.isArray(declaration))
            return false;
        // PluginKit 4 adds colour, list, text and path plus the
        // display-only fields title, group, unit, step, visibleWhen
        // (RFC 0003 section 5). `pluginKit` level gating happens in the
        // validator and the host; the normaliser accepts what the
        // validator accepts.
        const allowed = {
            boolean: [],
            integer: ["minimum", "maximum", "step", "unit"],
            number: ["minimum", "maximum", "step", "unit"],
            string: ["minLength", "maxLength"],
            enum: ["options"],
            colour: ["alpha"],
            list: ["options", "minItems", "maxItems"],
            text: ["minLength", "maxLength", "rows"],
            path: ["kind", "mustExist"],
            strings: ["minItems", "maxItems", "maxLength"]
        };
        if (!Object.prototype.hasOwnProperty.call(allowed, declaration.type))
            return false;
        const keys = Object.keys(declaration);
        const known = ["type", "default", "description", "title", "group", "visibleWhen", "hidden"].concat(allowed[declaration.type]);
        if (!keys.every(key => known.includes(key)) || !keys.includes("default"))
            return false;
        if (declaration.description !== undefined
                && (typeof declaration.description !== "string" || declaration.description.length > 160
                    || !/\S/.test(declaration.description)))
            return false;
        for (const [field, limit] of [["title", 48], ["group", 32], ["unit", 8]]) {
            if (declaration[field] !== undefined
                    && (typeof declaration[field] !== "string" || declaration[field].length > limit
                        || !/\S/.test(declaration[field])))
                return false;
        }
        if (declaration.hidden !== undefined && (typeof declaration.hidden !== "boolean" || declaration.visibleWhen !== undefined))
            return false;
        if (declaration.type === "strings") {
            for (const [bound, ceiling] of [["minItems", 32], ["maxItems", 32], ["maxLength", 128]]) {
                const limit = declaration[bound];
                if (limit !== undefined && (!Number.isInteger(limit) || limit < 0 || limit > ceiling))
                    return false;
            }
            if (declaration.minItems !== undefined && declaration.maxItems !== undefined
                    && declaration.minItems > declaration.maxItems)
                return false;
        }
        if (declaration.visibleWhen !== undefined) {
            const condition = declaration.visibleWhen;
            if (!condition || typeof condition !== "object" || Array.isArray(condition)
                    || Object.keys(condition).length !== 2 || typeof condition.key !== "string"
                    || !Object.prototype.hasOwnProperty.call(condition, "equals"))
                return false;
        }
        if (declaration.step !== undefined
                && (typeof declaration.step !== "number" || !Number.isFinite(declaration.step) || declaration.step <= 0
                    || (declaration.type === "integer" && !Number.isInteger(declaration.step))))
            return false;
        if (declaration.type === "integer" || declaration.type === "number") {
            for (const bound of ["minimum", "maximum"]) {
                const limit = declaration[bound];
                if (limit !== undefined && (typeof limit !== "number" || !Number.isFinite(limit)
                        || (declaration.type === "integer" && !Number.isInteger(limit))))
                    return false;
            }
            if (declaration.minimum !== undefined && declaration.maximum !== undefined
                    && declaration.minimum > declaration.maximum)
                return false;
        }
        if (declaration.type === "string" || declaration.type === "text") {
            for (const bound of ["minLength", "maxLength"]) {
                const limit = declaration[bound];
                if (limit !== undefined && (typeof limit !== "number" || !Number.isInteger(limit) || limit < 0 || limit > 4096))
                    return false;
            }
            if (declaration.minLength !== undefined && declaration.maxLength !== undefined
                    && declaration.minLength > declaration.maxLength)
                return false;
        }
        if (declaration.type === "text" && declaration.rows !== undefined
                && (!Number.isInteger(declaration.rows) || declaration.rows < 1 || declaration.rows > 12))
            return false;
        if (declaration.type === "enum" || declaration.type === "list") {
            const options = declaration.options;
            if (!Array.isArray(options) || options.length === 0 || options.length > 32
                    || options.some(option => typeof option !== "string" || option === "" || option.length > 64)
                    || new Set(options).size !== options.length)
                return false;
        }
        if (declaration.type === "list") {
            for (const bound of ["minItems", "maxItems"]) {
                const limit = declaration[bound];
                if (limit !== undefined && (!Number.isInteger(limit) || limit < 0 || limit > declaration.options.length))
                    return false;
            }
            if (declaration.minItems !== undefined && declaration.maxItems !== undefined
                    && declaration.minItems > declaration.maxItems)
                return false;
        }
        if (declaration.type === "colour" && declaration.alpha !== undefined && typeof declaration.alpha !== "boolean")
            return false;
        if (declaration.type === "path") {
            if (declaration.kind !== undefined && !["file", "directory"].includes(declaration.kind))
                return false;
            if (declaration.mustExist !== undefined && typeof declaration.mustExist !== "boolean")
                return false;
            const fallback = declaration.default;
            if (typeof fallback === "string" && fallback !== ""
                    && (fallback.startsWith("/") || fallback.startsWith("~") || fallback.includes("\\")
                        || fallback.split("/").includes("..")))
                return false;
        }
        return root.settingValueValid(declaration, declaration.default);
    }

    function normalizeSettings(settings: var): var {
        const normalized = ({});
        if (!settings || typeof settings !== "object" || Array.isArray(settings))
            return normalized;
        for (const key of Object.keys(settings)) {
            if (/^[a-z][a-zA-Z0-9]{0,47}$/.test(key) && root.settingDeclarationValid(settings[key]))
                normalized[key] = settings[key];
        }
        return normalized;
    }

    // Exact type match plus every declared constraint. This is the
    // one QML value check: the PluginKit Settings facade layers it
    // (via settingConstraintsSatisfied) on its own type check, and
    // the generated settings UI calls it directly.
    function settingValueValid(declaration: var, value: var): bool {
        if (!declaration || typeof declaration !== "object")
            return false;
        if (declaration.type === "boolean")
            return typeof value === "boolean";
        if (declaration.type === "integer") {
            if (typeof value !== "number" || !Number.isInteger(value))
                return false;
        } else if (declaration.type === "number") {
            if (typeof value !== "number" || !Number.isFinite(value))
                return false;
        } else if (declaration.type === "string" || declaration.type === "text") {
            // Count Unicode code points like JSON Schema/Python,
            // not UTF-16 code units (String.length).
            const length = typeof value === "string" ? [...value].length : -1;
            if (length < 0 || length > 4096)
                return false;
            if (typeof declaration.minLength === "number" && length < declaration.minLength)
                return false;
            if (typeof declaration.maxLength === "number" && length > declaration.maxLength)
                return false;
            return true;
        } else if (declaration.type === "enum") {
            return typeof value === "string" && Array.isArray(declaration.options) && declaration.options.includes(value);
        } else if (declaration.type === "colour") {
            return typeof value === "string" && (declaration.alpha === true ? /^#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?$/ : /^#[0-9a-fA-F]{6}$/).test(value);
        } else if (declaration.type === "list") {
            const options = Array.isArray(declaration.options) ? declaration.options : [];
            if (!Array.isArray(value) || new Set(value).size !== value.length
                    || value.some(item => typeof item !== "string" || !options.includes(item)))
                return false;
            const most = typeof declaration.maxItems === "number" ? declaration.maxItems : options.length;
            const least = typeof declaration.minItems === "number" ? declaration.minItems : 0;
            return value.length >= least && value.length <= most;
        } else if (declaration.type === "strings") {
            if (!Array.isArray(value))
                return false;
            const most = typeof declaration.maxItems === "number" ? declaration.maxItems : 32;
            const least = typeof declaration.minItems === "number" ? declaration.minItems : 0;
            const longest = typeof declaration.maxLength === "number" ? declaration.maxLength : 128;
            return value.length >= least && value.length <= most
                && value.every(item => typeof item === "string" && item.length > 0 && item.length <= longest);
        } else if (declaration.type === "path") {
            return typeof value === "string" && value.length <= 1024 && !/[\u0000-\u001f\u007f]/.test(value);
        } else {
            return false;
        }
        if (typeof declaration.minimum === "number" && value < declaration.minimum)
            return false;
        if (typeof declaration.maximum === "number" && value > declaration.maximum)
            return false;
        return true;
    }

    // Constraint half of settingValueValid for callers that already
    // type-checked the value (PluginKit Settings.validValue).
    function settingConstraintsSatisfied(value: var, declaration: var): bool {
        return root.settingValueValid(declaration, value);
    }

    // Migration (shell#374): a stored value written under an older
    // manifest keeps working while it still satisfies the current
    // declaration; anything else (changed type, removed enum option,
    // tightened range/length, malformed shape) falls back to the
    // declared default — never coerced, never a crash.
    function migratedSettingValue(declaration: var, stored: var): var {
        // Lists read from shell.json are native variant lists whose
        // Array.isArray() is false; hand plain arrays to validation and to
        // extension code (a JSON round trip).
        const value = declaration && (declaration.type === "list" || declaration.type === "strings") && stored !== undefined ? root.plain(stored) : stored;
        return root.settingValueValid(declaration, value) ? value : declaration.default;
    }

    function plain(value: var): var {
        try {
            return JSON.parse(JSON.stringify(value));
        } catch (e) {
            return null;
        }
    }

    // Manifest description for the Extensions pane cards (shell#470):
    // plain text, single spaces, at most 400 characters; anything else is
    // dropped. Unchanged values do not reassign entries.
    function normalizeDescription(description: var): string {
        if (typeof description !== "string")
            return "";
        const text = description.replace(/\s+/g, " ").trim();
        return text.length > 0 && text.length <= 400 ? text : "";
    }

    // Manifest schemaVersion as the host read it (the Extensions pane
    // shows the PluginKit chip from it; horneroctl's list JSON omits it).
    function markSchemaVersion(id: string, version: var): void {
        const current = root.entries.find(e => e.id === id);
        if (!current || current.schemaVersion === version || !Number.isInteger(version))
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            schemaVersion: version
        }) : e);
    }

    // Minimum PluginKit level the manifest declares (default 3), for the
    // Extensions pane chip.
    function markPluginKit(id: string, level: var): void {
        const value = Number.isInteger(level) ? level : 3;
        const current = root.entries.find(e => e.id === id);
        if (!current || current.pluginKit === value)
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            pluginKit: value
        }) : e);
    }

    function markDescription(id: string, description: var): void {
        const text = root.normalizeDescription(description);
        const current = root.entries.find(e => e.id === id);
        if (!current || (current.description || "") === text)
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            description: text
        }) : e);
    }

    function markPlacement(id: string, placement: string, entrypoint: string, settings: var, surfaces: var): void {
        const current = root.entries.find(e => e.id === id);
        const normalized = root.normalizeSettings(settings);
        const normalizedSurfaces = root.normalizeSurfaces(surfaces, placement, entrypoint);
        if (current && current.placement === placement && current.entrypoint === entrypoint
                && JSON.stringify(current.settings || {}) === JSON.stringify(normalized)
                && JSON.stringify(current.surfaces || {}) === JSON.stringify(normalizedSurfaces))
            return;
        const next = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            placement: placement,
            entrypoint: entrypoint,
            surfaces: normalizedSurfaces,
            settings: normalized
        }) : e);
        root.entries = next;
    }

    // Entrypoint URL with the package version and reloadEpoch as cache keys:
    // QML caches a compiled component per URL, and QQmlTypeLoader caches
    // sibling QML files and directory listings until clearComponentCache()
    // runs while plugin Loaders are unmounted.
    function entrypointUrl(id: string, entrypoint: string): string {
        const dir = root.payloadDir(id);
        if (dir === "" || !root._isSafeRelPath(entrypoint))
            return "";
        const entry = root.entryFor(id);
        const version = entry && typeof entry.version === "string" ? entry.version : "";
        const versionQuery = version !== "" ? `?v=${encodeURIComponent(version)}` : "";
        const epochQuery = root.reloadEpoch > 0 ? `${versionQuery !== "" ? "&" : "?"}r=${root.reloadEpoch}` : "";
        return root.fileUrl(`${dir}/${entrypoint}`) + versionQuery + epochQuery;
    }

    // Live entry for one id (state, detail, trust, ...). Delegates built
    // from a StableList read volatile fields here, never from modelData.
    function entryFor(id: string): var {
        return root.entries.find(e => e.id === id) ?? null;
    }

    function surfaceFor(entry: var, surface: string): var {
        if (!entry)
            return null;
        const surfaces = entry.surfaces && typeof entry.surfaces === "object" && !Array.isArray(entry.surfaces) ? entry.surfaces : null;
        if (surfaces) {
            const declared = surfaces[surface];
            return declared && typeof declared === "object" ? declared : null;
        }
        // Entries not yet visited by PluginHost have no surfaces map;
        // fall back to the v1 single placement/entrypoint pair.
        return entry.placement === surface && typeof entry.entrypoint === "string" && entry.entrypoint !== "" ? {
            entrypoint: entry.entrypoint,
            enabled: true
        } : null;
    }

    function hasPlacement(id: string, placement: string): bool {
        return root.hasSurface(id, placement);
    }

    function hasSurface(id: string, surface: string): bool {
        if (root.hostingBlocked)
            return false;
        const entry = root.entries.find(e => e.id === id);
        const declared = root.surfaceFor(entry, surface);
        return !!entry && !!declared && declared.enabled !== false && entry.enabled && entry.installed;
    }

    // Host view of one surface: enabled, installed entries that
    // declare it, each copied with `entrypoint` set to that surface's
    // file (and `surface` naming it), so existing hosts keep loading
    // `modelData.entrypoint` exactly as they did for single-surface
    // manifests. A surface with enabled === false is skipped without
    // affecting the package's other surfaces.
    function pluginsForSurface(surface: string): var {
        if (root.hostingBlocked)
            return [];
        const result = [];
        for (const entry of root.entries) {
            if (!entry.enabled || !entry.installed)
                continue;
            const declared = root.surfaceFor(entry, surface);
            if (!declared || declared.enabled === false || typeof declared.entrypoint !== "string" || declared.entrypoint === "")
                continue;
            result.push(Object.assign({}, entry, {
                entrypoint: declared.entrypoint,
                surface: surface,
                // Dashboard card hints (shell#378): host copies carry
                // the declared size class/category so the dashboard
                // layout never re-reads the surfaces map per card.
                cardSize: typeof declared.size === "string" ? declared.size : "standard",
                category: typeof declared.category === "string" ? declared.category : "",
                // Bar section hint (shell#439): native island to join.
                barSection: typeof declared.section === "string" ? declared.section : "end"
            }));
        }
        return result;
    }

    // Contributions (RFC 0003 section 4.1): declarative commands the Shell
    // lists (launcher, IPC, Control Center) without running extension code.
    // PluginHost records the manifest declaration here; only the validated
    // shape is kept, mirroring scripts/validate_plugin.py, so a malformed
    // entry simply does not exist.
    function normalizeContributes(contributes: var): var {
        const normalized = ({
                commands: [],
                quickSettings: [],
                panels: [],
                dashboardTabs: [],
                companions: [],
                companionAddons: [],
                desktopWidgets: []
            });
        if (!contributes || typeof contributes !== "object" || Array.isArray(contributes))
            return normalized;
        const glyph = /^[a-z0-9-]+$/;
        const desktopAnchors = [
            "top-left", "top-center", "top-right",
            "middle-left", "middle-center", "middle-right",
            "bottom-left", "bottom-center", "bottom-right"
        ];
        const safePath = value => typeof value === "string"
            && /^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+$/.test(value)
            && value.length <= 240;
        const limits = {
            commands: 16,
            quickSettings: 4,
            panels: 4,
            dashboardTabs: 2,
            companions: 4,
            companionAddons: 4,
            desktopWidgets: 8
        };
        for (const kind of Object.keys(limits)) {
            const list = contributes[kind];
            if (!Array.isArray(list))
                continue;
            const seen = new Set();
            const idRe = kind === "desktopWidgets" ? /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$/ : /^[a-z][a-zA-Z0-9]{0,31}$/;
            for (const item of list) {
                if (normalized[kind].length >= limits[kind])
                    break;
                if (!item || typeof item !== "object" || Array.isArray(item)
                        || typeof item.id !== "string" || !idRe.test(item.id) || seen.has(item.id)
                        || typeof item.title !== "string" || !/\S/.test(item.title) || item.title.length > 48)
                    continue;
                const entry = {
                    id: item.id,
                    title: item.title,
                    glyph: typeof item.glyph === "string" && glyph.test(item.glyph) ? item.glyph : (kind === "commands" ? "command" : kind === "panels" ? "layout-sidebar" : kind === "dashboardTabs" ? "layout-grid" : kind === "desktopWidgets" ? "layout-dashboard" : "bolt")
                };
                if (kind === "desktopWidgets") {
                    if (!safePath(item.entrypoint) || !item.entrypoint.endsWith(".qml"))
                        continue;
                    entry.entrypoint = item.entrypoint;
                    entry.description = typeof item.description === "string" && /\S/.test(item.description) && item.description.length <= 140 ? item.description : "";
                    const width = Number.isInteger(item.width) && item.width >= 80 && item.width <= 1600 ? item.width : 320;
                    const height = Number.isInteger(item.height) && item.height >= 80 && item.height <= 1600 ? item.height : 240;
                    const rawMinW = Number.isInteger(item.minWidth) && item.minWidth >= 80 && item.minWidth <= 1600 ? item.minWidth : Math.min(160, width);
                    const rawMinH = Number.isInteger(item.minHeight) && item.minHeight >= 80 && item.minHeight <= 1600 ? item.minHeight : Math.min(96, height);
                    entry.width = width;
                    entry.height = height;
                    entry.minWidth = Math.min(rawMinW, width);
                    entry.minHeight = Math.min(rawMinH, height);
                    entry.resizable = item.resizable !== false;
                    entry.anchor = typeof item.anchor === "string" && desktopAnchors.includes(item.anchor) ? item.anchor : "bottom-right";
                    entry.instances = item.instances === true;
                    entry.defaultEnabled = item.defaultEnabled !== false;
                    const variants = [];
                    if (Array.isArray(item.variants)) {
                        const seenVariants = new Set();
                        for (const v of item.variants) {
                            if (variants.length >= 6)
                                break;
                            if (!v || typeof v !== "object" || Array.isArray(v)
                                    || typeof v.id !== "string" || !idRe.test(v.id) || seenVariants.has(v.id)
                                    || typeof v.label !== "string" || !/\S/.test(v.label) || v.label.length > 48)
                                continue;
                            seenVariants.add(v.id);
                            const variant = { id: v.id, label: v.label };
                            if (Number.isInteger(v.width) && v.width >= 80 && v.width <= 1600)
                                variant.width = v.width;
                            if (Number.isInteger(v.height) && v.height >= 80 && v.height <= 1600)
                                variant.height = v.height;
                            variants.push(variant);
                        }
                    }
                    entry.variants = variants;
                }
                if (kind === "commands") {
                    entry.description = typeof item.description === "string" && /\S/.test(item.description) && item.description.length <= 120 ? item.description : "";
                    entry.keywords = Array.isArray(item.keywords) ? item.keywords.filter(k => typeof k === "string" && /\S/.test(k) && k.length <= 24).slice(0, 8) : [];
                }
                if (kind === "quickSettings")
                    entry.kind = item.kind === "button" ? "button" : "toggle";
                if (kind === "companionAddons") {
                    if (!safePath(item.definition) || !item.definition.toLowerCase().endsWith(".json")
                            || typeof item.forCharacter !== "string" || !/^[a-z][a-zA-Z0-9]{0,31}$/.test(item.forCharacter))
                        continue;
                    entry.definition = item.definition;
                    entry.forCharacter = item.forCharacter;
                }
                if (kind === "companions") {
                    if (!safePath(item.definition) || !item.definition.toLowerCase().endsWith(".json"))
                        continue;
                    entry.definition = item.definition;
                    if (safePath(item.preview) && /\.(?:png|webp|jpg|jpeg)$/i.test(item.preview))
                        entry.preview = item.preview;
                }
                seen.add(item.id);
                normalized[kind].push(entry);
            }
        }
        return normalized;
    }

    // Quick-setting tiles of enabled extensions (manifest data only).
    function tileList(): var {
        const result = [];
        for (const entry of root.pluginsForSurface("quickSetting")) {
            const tiles = entry.contributes && Array.isArray(entry.contributes.quickSettings) ? entry.contributes.quickSettings : [];
            for (const tile of tiles)
                result.push(Object.assign({}, tile, {
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    entrypoint: entry.entrypoint,
                    key: `${entry.id}:${tile.id}`
                }));
        }
        return result;
    }

    // Tiles the person placed (plugins.quickTiles), in their order, that
    // still exist; stale keys are ignored, never shown.
    function placedTiles(): var {
        const wanted = Config.plugins.quickTilesList();
        const all = root.tileList();
        return wanted.map(key => all.find(t => t.key === key)).filter(t => !!t);
    }

    // Dashboard pages (PluginKit 5, shell#709): top-level Dashboard
    // tabs of enabled extensions, manifest data only. Each tab's
    // stable identity is `<pluginId>:<tabId>`; the dashboard persists
    // selection by this key so adding/removing extensions can never
    // retarget a saved selection at a different page.
    property string pendingDashboardTabKey: ""

    function requestDashboardTab(key: string): bool {
        const targetKey = (key ?? "").toString().trim();
        if (!targetKey)
            return false;
        const nativeKeys = ["dash", "media", "performance", "weather", "workspaces", "extensions"];
        if (nativeKeys.includes(targetKey)) {
            root.pendingDashboardTabKey = targetKey;
            return true;
        }
        if (root.dashboardTabList().some(t => t.key === targetKey)) {
            root.pendingDashboardTabKey = targetKey;
            return true;
        }
        if (targetKey === "agents") {
            const agentTab = root.dashboardTabList().find(t => t.id === "agents" || t.key.endsWith(":agents"));
            root.pendingDashboardTabKey = agentTab ? agentTab.key : "extensions";
            return true;
        }
        return false;
    }

    function dashboardTabList(): var {
        const result = [];
        for (const entry of root.pluginsForSurface("dashboardTab")) {
            const tabs = entry.contributes && Array.isArray(entry.contributes.dashboardTabs) ? entry.contributes.dashboardTabs : [];
            for (const tab of tabs)
                result.push(Object.assign({}, tab, {
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    entrypoint: entry.entrypoint,
                    key: `${entry.id}:${tab.id}`
                }));
        }
        return result;
    }

    // Data-only companion packages (PluginKit 6): PluginHost records
    // this from the validated manifest. It is a shell-side admission
    // fact, not a package-granted capability. CompanionRegistry reads
    // only entries for which this is true.
    function markDataOnly(id: string, dataOnly: bool): void {
        const current = root.entries.find(e => e.id === id);
        if (current && (current.dataOnly === true) === dataOnly)
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            dataOnly: dataOnly
        }) : e);
    }

    // Character contributions of enabled data-only packages. Listing
    // reads manifests only; definition files are loaded by the native
    // companion registry, never by package code (there is none run).
    // Deduplicates by canonical characterId (and key), keeping the
    // first/official validated entry so duplicate packages or reloads
    // never show the same companion twice.
    function companionList(): var {
        const result = [];
        const byCharacterId = ({});
        const seenKeys = new Set();
        const ordered = root.entries.slice().sort((a, b) => {
            const ao = a && a.trust === "official" ? 0 : 1;
            const bo = b && b.trust === "official" ? 0 : 1;
            return ao - bo;
        });
        for (const entry of ordered) {
            if (!entry || entry.enabled === false || entry.installed === false || entry.dataOnly !== true)
                continue;
            const companions = entry.contributes && Array.isArray(entry.contributes.companions) ? entry.contributes.companions : [];
            for (const companion of companions) {
                const key = `${entry.id}:${companion.id}`;
                if (seenKeys.has(key) || byCharacterId[companion.id])
                    continue;
                seenKeys.add(key);
                const item = Object.assign({}, companion, {
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    trust: entry.trust || "",
                    version: entry.version || "",
                    key: key,
                    definitionUrl: root.entrypointUrl(entry.id, companion.definition),
                    previewUrl: companion.preview ? root.entrypointUrl(entry.id, companion.preview) : ""
                });
                byCharacterId[companion.id] = item;
                result.push(item);
            }
        }
        return result;
    }

    // Add-on contributions (new skins/habitats for a character from
    // the same package), manifest data only like companionList.
    function companionAddonList(): var {
        const result = [];
        for (const entry of root.entries) {
            if (!entry || !entry.enabled || !entry.installed || entry.dataOnly !== true)
                continue;
            const addons = entry.contributes && Array.isArray(entry.contributes.companionAddons) ? entry.contributes.companionAddons : [];
            for (const addon of addons)
                result.push(Object.assign({}, addon, {
                    pluginId: entry.id,
                    key: `${entry.id}:${addon.forCharacter}`,
                    addonId: addon.id,
                    definitionUrl: root.entrypointUrl(entry.id, addon.definition)
                }));
        }
        return result;
    }

    function panelList(): var {
        const result = [];
        for (const entry of root.pluginsForSurface("panel")) {
            const panels = entry.contributes && Array.isArray(entry.contributes.panels) ? entry.contributes.panels : [];
            for (const panel of panels)
                result.push(Object.assign({}, panel, {
                    pluginId: entry.id,
                    entrypoint: entry.entrypoint
                }));
        }
        return result;
    }

    function markContributes(id: string, contributes: var): void {
        const normalized = root.normalizeContributes(contributes);
        const current = root.entries.find(e => e.id === id);
        if (current && JSON.stringify(current.contributes || null) === JSON.stringify(normalized))
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            contributes: normalized
        }) : e);
    }

    // Every command of an enabled, installed extension whose `commands`
    // surface is enabled, for the launcher, IPC and Control Center. Reads
    // manifests only: listing never runs extension code.
    function commandList(): var {
        const result = [];
        for (const entry of root.pluginsForSurface("commands")) {
            const commands = entry.contributes && Array.isArray(entry.contributes.commands) ? entry.contributes.commands : [];
            for (const command of commands) {
                result.push({
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    id: command.id,
                    title: command.title,
                    description: command.description,
                    glyph: command.glyph,
                    keywords: command.keywords
                });
            }
        }
        return result;
    }

    // Host view for the command host: one copy per enabled extension that
    // hosts the surface, entrypoint set to the commands file.
    function commandPlugins(): var {
        return root.pluginsForSurface("commands");
    }

    // Plugin translations (shell#375): PluginHost records the
    // manifest `translations` declaration here exactly as validated;
    // PluginKit Translations reads it back by plugin id. Recording a
    // declaration grants nothing — catalogs are package files the
    // entrypoint could read anyway; this only gives PluginKit one
    // canonical place to learn which locales the package ships.
    function markTranslations(id: string, translations: var): void {
        const normalized = root.normalizeTranslations(translations);
        const current = root.entries.find(e => e.id === id);
        if (current && JSON.stringify(current.translations || null) === JSON.stringify(normalized))
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            translations: normalized
        }) : e);
    }

    // Keep only the validated shape: a sourceLocale string, a list of
    // locale tag strings, and an optional directory. Malformed shapes
    // were already rejected by PluginHost's runtime manifest gate, so
    // this is defence in depth, never a second parser with new rules.
    function normalizeTranslations(translations: var): var {
        if (!translations || typeof translations !== "object" || Array.isArray(translations))
            return null;
        const locales = Array.isArray(translations.locales) ? translations.locales.filter(l => typeof l === "string" && l !== "") : [];
        return {
            sourceLocale: typeof translations.sourceLocale === "string" && translations.sourceLocale !== "" ? translations.sourceLocale : "en",
            locales: locales,
            directory: typeof translations.directory === "string" && translations.directory !== "" ? translations.directory : "translations"
        };
    }

    // Marketplace metadata (shell#379): static discovery/detail data
    // — screenshots, compatibility, changelog, deprecation — the
    // Extensions pane renders WITHOUT executing plugin code.
    // PluginHost records the manifest declaration here for every
    // installed package (enabled or not, via a manifest-only read);
    // entries may also arrive with it from horneroctl list/catalog
    // JSON, normalized on read below. Recording it grants nothing:
    // install/update/rollback stay on the existing verified
    // provenance contracts (shell#251/#366).
    function markMarketplace(id: string, marketplace: var): void {
        const normalized = root.normalizeMarketplace(marketplace);
        const current = root.entries.find(e => e.id === id);
        if (current && JSON.stringify(current.marketplace || null) === JSON.stringify(normalized))
            return;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            marketplace: normalized
        }) : e);
    }

    // Keep only the validated shape, mirroring
    // scripts/validate_plugin.py: screenshot paths are safe relative
    // static-image files (.png/.jpg/.jpeg/.webp — never .qml/.svg,
    // so a preview can never execute or be interpreted as code),
    // compatibility bounds are semver strings, changelog entries are
    // {version, notes} with unique semver versions, and deprecation
    // keeps an optional message / replacedBy plugin id. Malformed
    // parts are dropped; nothing valid left means null, which
    // renders exactly like a pre-#379 manifest. Defence in depth:
    // installed manifests were already validated strictly.
    function normalizeMarketplace(marketplace: var): var {
        if (!marketplace || typeof marketplace !== "object" || Array.isArray(marketplace))
            return null;
        const semver = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$/;
        const normalized = ({});
        if (Array.isArray(marketplace.screenshots)) {
            const shots = [];
            const seen = new Set();
            for (const shot of marketplace.screenshots) {
                if (shots.length >= 6)
                    break;
                if (!shot || typeof shot !== "object" || Array.isArray(shot)
                        || typeof shot.path !== "string"
                        || !/^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+\.(?:png|jpg|jpeg|webp)$/i.test(shot.path)
                        || shot.path.length > 240 || seen.has(shot.path))
                    continue;
                seen.add(shot.path);
                const entry = {
                    path: shot.path
                };
                if (typeof shot.alt === "string" && /\S/.test(shot.alt) && shot.alt.length <= 160)
                    entry.alt = shot.alt;
                shots.push(entry);
            }
            if (shots.length > 0)
                normalized.screenshots = shots;
        }
        const compatibility = marketplace.compatibility;
        if (compatibility && typeof compatibility === "object" && !Array.isArray(compatibility)) {
            const compat = ({});
            for (const bound of ["minShellVersion", "maxShellVersion"]) {
                if (typeof compatibility[bound] === "string" && semver.test(compatibility[bound]))
                    compat[bound] = compatibility[bound];
            }
            if (Object.keys(compat).length > 0)
                normalized.compatibility = compat;
        }
        if (Array.isArray(marketplace.changelog)) {
            const entries = [];
            const seenVersions = new Set();
            for (const item of marketplace.changelog) {
                if (entries.length >= 20)
                    break;
                if (!item || typeof item !== "object" || Array.isArray(item)
                        || typeof item.version !== "string" || !semver.test(item.version)
                        || seenVersions.has(item.version)
                        || typeof item.notes !== "string" || !/\S/.test(item.notes)
                        || item.notes.length > 1000)
                    continue;
                seenVersions.add(item.version);
                entries.push({
                    version: item.version,
                    notes: item.notes
                });
            }
            if (entries.length > 0)
                normalized.changelog = entries;
        }
        const deprecation = marketplace.deprecation;
        if (deprecation && typeof deprecation === "object" && !Array.isArray(deprecation)) {
            const deprecated = ({});
            if (typeof deprecation.message === "string" && /\S/.test(deprecation.message) && deprecation.message.length <= 280)
                deprecated.message = deprecation.message;
            if (typeof deprecation.replacedBy === "string" && /^[a-z0-9][a-z0-9-]{0,47}$/.test(deprecation.replacedBy))
                deprecated.replacedBy = deprecation.replacedBy;
            // Presence alone means deprecated, even with no detail.
            normalized.deprecation = deprecated;
        }
        return Object.keys(normalized).length > 0 ? normalized : null;
    }

    function marketplaceFor(id: string): var {
        const entry = root.entries.find(e => e.id === id);
        if (!entry || !entry.marketplace || typeof entry.marketplace !== "object")
            return null;
        return entry.marketplace;
    }

    function translationDeclaration(id: string): var {
        const entry = root.entries.find(e => e.id === id);
        if (!entry || !entry.translations || typeof entry.translations !== "object")
            return null;
        return entry.translations;
    }

    function settingDeclaration(id: string, key: string): var {
        const entry = root.entries.find(e => e.id === id);
        if (!entry || !entry.settings || typeof entry.settings !== "object")
            return null;

        const declaration = entry.settings[key];
        return declaration && typeof declaration === "object" ? declaration : null;
    }

    function barPlugins(): var {
        return root.pluginsForSurface("bar");
    }

    // Bar overflow (shell#531). Every bar is keyed "<screen>|<edge>" (a
    // screen can carry one bar per edge). Island hosts that cannot fit all
    // their indicators report the ones to move as
    // `barOverflow["<screen>|<edge>|<section>"]`; the Extensions island of the
    // same bar (an overflow sink, counted per bar) renders them and reports
    // their measured width back in `barItemWidths["<screen>|<edge>"][id]`, so
    // the source island re-plans when an overflowed plugin changes size.
    // Without a sink nothing overflows, so an indicator never vanishes.
    property var barOverflow: ({})
    property var overflowSinks: ({})
    property var barItemWidths: ({})

    function setBarOverflow(bar: string, section: string, ids: var): void {
        const key = `${bar}|${section}`;
        const next = Object.assign({}, root.barOverflow);
        if (ids && ids.length > 0)
            next[key] = Array.from(ids);
        else if (key in next)
            delete next[key];
        else
            return;
        root.barOverflow = next;
    }

    function isBarOverflowed(bar: string, id: string): bool {
        const prefix = `${bar}|`;
        for (const key in root.barOverflow) {
            if (key.startsWith(prefix) && root.barOverflow[key].includes(id))
                return true;
        }
        return false;
    }

    function setOverflowSink(bar: string, on: bool): void {
        const next = Object.assign({}, root.overflowSinks);
        const count = Math.max(0, (next[bar] ?? 0) + (on ? 1 : -1));
        if (count === 0)
            delete next[bar];
        else
            next[bar] = count;
        root.overflowSinks = next;
    }

    function hasOverflowSink(bar: string): bool {
        return (root.overflowSinks[bar] ?? 0) > 0;
    }

    function setBarItemWidth(bar: string, id: string, width: real): void {
        const w = width > 0 ? Math.round(width) : 0;
        if ((root.barItemWidths[bar] ?? {})[id] === w)
            return;
        const next = Object.assign({}, root.barItemWidths);
        next[bar] = Object.assign({}, next[bar] ?? {});
        next[bar][id] = w;
        root.barItemWidths = next;
    }

    // -1 when the bar's Extensions island has not measured `id` yet.
    function barItemWidth(bar: string, id: string): real {
        const w = (root.barItemWidths[bar] ?? {})[id];
        return typeof w === "number" ? w : -1;
    }

    function dashboardPlugins(): var {
        return root.pluginsForSurface("dashboard");
    }

    // PluginKit 8 multi-widget pack entries declared by one plugin.
    function desktopWidgetsForPlugin(pluginId: string): var {
        const entry = root.entryFor(pluginId);
        if (!entry || !entry.contributes || !Array.isArray(entry.contributes.desktopWidgets))
            return [];
        return entry.contributes.desktopWidgets;
    }

    function _inferDesktopCategory(entry: var, widget: var): string {
        const raw = ((widget && typeof widget.category === "string" ? widget.category : "")
            || (entry && entry.marketplace && typeof entry.marketplace.category === "string" ? entry.marketplace.category : "")).trim().toLowerCase();
        if (raw.includes("system") || raw.includes("monitor") || raw.includes("hardware") || raw.includes("network") || raw.includes("telemetry"))
            return "system";
        if (raw.includes("media") || raw.includes("audio") || raw.includes("music") || raw.includes("video"))
            return "media";
        if (raw.includes("prod") || raw.includes("calendar") || raw.includes("task") || raw.includes("note") || raw.includes("clock") || raw.includes("weather") || raw.includes("util"))
            return "productivity";
        const hay = `${entry?.id ?? ""} ${entry?.name ?? ""} ${entry?.description ?? ""} ${widget?.id ?? ""} ${widget?.title ?? ""} ${widget?.description ?? ""}`.toLowerCase();
        if (/(cpu|gpu|ram|mem|disk|net|wifi|sys|temp|battery|telemetry|monitor)/.test(hay))
            return "system";
        if (/(audio|music|media|player|spotify|cava|volume|sound|spectrum)/.test(hay))
            return "media";
        return "productivity";
    }

    // Full catalogue of desktop widgets across all enabled, installed
    // plugins (both single-surface `surfaces.desktop` and PluginKit 8
    // `contributes.desktopWidgets`). Powers the widget gallery and
    // Control Center.
    function allDesktopWidgetDescriptors(): var {
        if (root.hostingBlocked)
            return [];
        const result = [];
        for (const entry of root.entries) {
            if (!entry.enabled || !entry.installed)
                continue;
            const declared = root.surfaceFor(entry, "desktop");
            if (declared && declared.enabled !== false && typeof declared.entrypoint === "string" && declared.entrypoint !== "") {
                const width = Number.isInteger(declared.width) ? declared.width : 320;
                const height = Number.isInteger(declared.height) ? declared.height : 240;
                result.push({
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    widgetId: "",
                    widgetKey: entry.id,
                    title: entry.name || entry.id,
                    description: entry.description || "",
                    category: root._inferDesktopCategory(entry, null),
                    glyph: "wallpaper",
                    entrypoint: declared.entrypoint,
                    width: width,
                    height: height,
                    minWidth: Number.isInteger(declared.minWidth) ? declared.minWidth : Math.min(160, width),
                    minHeight: Number.isInteger(declared.minHeight) ? declared.minHeight : Math.min(96, height),
                    resizable: declared.resizable !== false,
                    anchor: typeof declared.anchor === "string" ? declared.anchor : "bottom-right",
                    instances: declared.instances === true,
                    defaultEnabled: true,
                    installed: true,
                    pluginEnabled: true,
                    enabled: Config.plugins.isDesktopWidgetEnabled(entry.id, true),
                    variants: []
                });
            }
            const packWidgets = entry.contributes && Array.isArray(entry.contributes.desktopWidgets) ? entry.contributes.desktopWidgets : [];
            for (const widget of packWidgets) {
                const widgetKey = `${entry.id}:${widget.id}`;
                const defaultEnabled = widget.defaultEnabled !== false;
                result.push({
                    pluginId: entry.id,
                    pluginName: entry.name || entry.id,
                    widgetId: widget.id,
                    widgetKey: widgetKey,
                    title: widget.title,
                    description: widget.description || "",
                    category: root._inferDesktopCategory(entry, widget),
                    glyph: widget.glyph || "layout-dashboard",
                    entrypoint: widget.entrypoint,
                    width: widget.width,
                    height: widget.height,
                    minWidth: widget.minWidth,
                    minHeight: widget.minHeight,
                    resizable: widget.resizable !== false,
                    anchor: widget.anchor || "bottom-right",
                    instances: widget.instances === true,
                    defaultEnabled: defaultEnabled,
                    installed: true,
                    pluginEnabled: true,
                    enabled: Config.plugins.isDesktopWidgetEnabled(widgetKey, defaultEnabled),
                    variants: Array.isArray(widget.variants) ? widget.variants : []
                });
            }
        }
        return result;
    }

    // Installed-but-disabled desktop-capable extensions for the Catalog tab in AddWidgetDrawer.
    function catalogDesktopWidgetDescriptors(): var {
        if (root.hostingBlocked)
            return [];
        const result = [];
        for (const entry of root.entries) {
            if (!entry.installed || entry.enabled)
                continue;
            const hasDesktopSurface = entry.placement === "desktop"
                || (entry.surfaces && typeof entry.surfaces === "object" && entry.surfaces.desktop)
                || (entry.contributes && Array.isArray(entry.contributes.desktopWidgets) && entry.contributes.desktopWidgets.length > 0);
            if (!hasDesktopSurface)
                continue;
            result.push({
                pluginId: entry.id,
                pluginName: entry.name || entry.id,
                widgetId: "",
                widgetKey: entry.id,
                title: entry.name || entry.id,
                description: entry.description || "",
                category: root._inferDesktopCategory(entry, null),
                glyph: "puzzle",
                installed: true,
                pluginEnabled: false,
                enabled: false,
                width: 320,
                height: 240,
                instances: false
            });
        }
        return result;
    }

    // Desktop widgets, one host copy per instance (RFC 0003 section 6,
    // PluginKit 8 multi-widget packs).
    // The primary instance is the widget every enabled extension already
    // has (instanceId "", key = plugin id or `<pluginId>:<widgetId>`).
    // Extra instances exist only when `instances: true` is declared (it
    // reads its own settings through hostInstanceId), so an extension that
    // never opted in can never render a second copy sharing one state.
    // Every copy keeps `id` = the plugin id (load state, diagnostics and
    // safe mode stay per plugin) and adds widgetId / widgetKey /
    // widgetTitle / variants / desktopHint / pinnedScreen / instanceId /
    // instanceKey / instanceLabel for geometry, anchor, style and settings.
    function desktopPlugins(): var {
        if (root.hostingBlocked)
            return [];
        const result = [];
        for (const entry of root.pluginsForSurface("desktop")) {
            const declared = root.surfaceFor(entry, "desktop");
            if (!Config.plugins.isDesktopWidgetEnabled(entry.id, true))
                continue;
            const baseStyle = Config.plugins.desktopWidgetStyle(entry.id);
            result.push(Object.assign({}, entry, {
                widgetId: "",
                widgetKey: entry.id,
                widgetTitle: "",
                variants: [],
                desktopHint: declared,
                pinnedScreen: baseStyle.screen || "",
                instanceId: "",
                instanceKey: entry.id,
                instanceLabel: ""
            }));
            if (!declared || declared.instances !== true)
                continue;
            for (const instance of Config.plugins.instancesOf(entry.id)) {
                const key = Config.plugins.instanceKey(entry.id, instance.id);
                const style = Config.plugins.desktopWidgetStyle(key);
                result.push(Object.assign({}, entry, {
                    widgetId: "",
                    widgetKey: entry.id,
                    widgetTitle: "",
                    variants: [],
                    desktopHint: declared,
                    pinnedScreen: style.screen || "",
                    instanceId: instance.id,
                    instanceKey: key,
                    instanceLabel: instance.label
                }));
            }
        }
        for (const entry of root.entries) {
            if (!entry.enabled || !entry.installed)
                continue;
            const packWidgets = entry.contributes && Array.isArray(entry.contributes.desktopWidgets) ? entry.contributes.desktopWidgets : [];
            for (const widget of packWidgets) {
                const widgetKey = `${entry.id}:${widget.id}`;
                if (!Config.plugins.isDesktopWidgetEnabled(widgetKey, widget.defaultEnabled !== false))
                    continue;
                const desktopHint = {
                    entrypoint: widget.entrypoint,
                    enabled: true,
                    width: widget.width,
                    height: widget.height,
                    minWidth: widget.minWidth,
                    minHeight: widget.minHeight,
                    resizable: widget.resizable !== false,
                    anchor: widget.anchor || "bottom-right",
                    instances: widget.instances === true
                };
                const baseStyle = Config.plugins.desktopWidgetStyle(widgetKey);
                result.push(Object.assign({}, entry, {
                    entrypoint: widget.entrypoint,
                    surface: "desktop",
                    widgetId: widget.id,
                    widgetKey: widgetKey,
                    widgetTitle: widget.title,
                    variants: Array.isArray(widget.variants) ? widget.variants : [],
                    desktopHint: desktopHint,
                    pinnedScreen: baseStyle.screen || "",
                    instanceId: "",
                    instanceKey: widgetKey,
                    instanceLabel: ""
                }));
                if (widget.instances !== true)
                    continue;
                for (const instance of Config.plugins.instancesOf(widgetKey)) {
                    const key = Config.plugins.instanceKey(widgetKey, instance.id);
                    const style = Config.plugins.desktopWidgetStyle(key);
                    result.push(Object.assign({}, entry, {
                        entrypoint: widget.entrypoint,
                        surface: "desktop",
                        widgetId: widget.id,
                        widgetKey: widgetKey,
                        widgetTitle: widget.title,
                        variants: Array.isArray(widget.variants) ? widget.variants : [],
                        desktopHint: desktopHint,
                        pinnedScreen: style.screen || "",
                        instanceId: instance.id,
                        instanceKey: key,
                        instanceLabel: instance.label
                    }));
                }
            }
        }
        return result;
    }

    // Signal instrument deck (services/deck.js): the curated first-party
    // instruments, in catalogue order. Enforces explicit user consent
    // (`enabled`, `authorized !== false`, `!reauth_required`, not removed)
    // and trust verification so preinstalled system packages never run
    // unconsented QML. Missing, disabled, reauth-required, untrusted, or
    // safe-mode entries are absent here and reported by deckAvailability().
    function deckEligible(entry: var): bool {
        return !!entry && !root.hostingBlocked && !!entry.enabled && !!entry.installed
            && entry.authorized !== false && entry.reauth_required !== true
            && entry.user_decision !== "removed"
            && ["official", "trusted", "signed"].includes(entry.trust)
            && !!root.surfaceFor(entry, "desktop");
    }

    function deckPlugins(): var {
        const result = [];
        for (const id of Deck.ids()) {
            const entry = root.entries.find(e => e.id === id);
            if (!root.deckEligible(entry))
                continue;
            const declared = root.surfaceFor(entry, "desktop");
            if (declared.enabled === false || typeof declared.entrypoint !== "string" || declared.entrypoint === "")
                continue;
            result.push(Object.assign({}, entry, {
                entrypoint: declared.entrypoint,
                surface: "desktop",
                deck: true
            }));
        }
        return result;
    }

    // id -> ready | not-installed | untrusted | reauth-required | disabled | failed | safe-mode | kit-too-old, for Deck.status().
    function deckAvailability(): var {
        const out = ({});
        for (const id of Deck.ids()) {
            const entry = root.entries.find(e => e.id === id);
            if (root.safeMode)
                out[id] = "safe-mode";
            else if (root.kitBlocked)
                out[id] = "kit-too-old";
            else if (!entry || !entry.installed || entry.user_decision === "removed")
                out[id] = "not-installed";
            else if (!["official", "trusted", "signed"].includes(entry.trust))
                out[id] = "untrusted";
            else if (entry.reauth_required === true || (entry.requestedEnabled && entry.authorized === false))
                out[id] = "reauth-required";
            else if (!entry.enabled)
                out[id] = "disabled";
            else if (!root.surfaceFor(entry, "desktop"))
                out[id] = "not-installed";
            else
                out[id] = entry.state === "failed" ? "failed" : "ready";
        }
        return out;
    }

    function setDesktopEditing(editing: bool): void {
        root.desktopEditing = editing && !root.safeMode;
        if (!root.desktopEditing)
            root.desktopDrawerRequested = false;
    }

    function openAddWidgetDrawer(): void {
        if (root.safeMode)
            return;
        root.desktopEditing = true;
        root.desktopDrawerRequested = true;
    }

    function clearAddWidgetDrawerRequest(): void {
        root.desktopDrawerRequested = false;
    }

    function backgroundPlugins(): var {
        return root.pluginsForSurface("background");
    }

    function settingsPlugins(): var {
        return root.pluginsForSurface("settings");
    }

    function launcherPlugins(): var {
        return root.pluginsForSurface("launcher");
    }

    // Effective `settings` surface for one entry, or null: enabled,
    // installed, surface enabled, a non-empty entrypoint, and never
    // in safe mode. The Control Center host gates on this, so a
    // disabled (or safe-mode) plugin's custom settings UI is never
    // loaded and an already-loaded one unloads.
    function settingsSurfaceFor(entry: var): var {
        if (!entry || root.hostingBlocked || !entry.enabled || !entry.installed)
            return null;
        const declared = root.surfaceFor(entry, "settings");
        if (!declared || declared.enabled === false || typeof declared.entrypoint !== "string" || declared.entrypoint === "")
            return null;
        return declared;
    }

    function hasSettingsSurface(entry: var): bool {
        return root.settingsSurfaceFor(entry) !== null;
    }

    // Native bar popouts for extensions (shell#449): an extension asks for
    // its popout (click/keyboard); the bar that owns the requesting host
    // Loader opens or closes it in its shared popout panel.
    signal popoutRequested(Item loader, bool open)

    function requestPopout(loader: Item, open: bool): void {
        if (loader)
            root.popoutRequested(loader, open);
    }

    // Load outcomes are tracked per surface: a package with several entry
    // points is `failed` while ANY of them failed (the last host to report
    // used to win, so a healthy bar indicator hid a broken launcher surface).
    // `surface` is "" for the primary/background entrypoint.
    function markLoading(id: string): void {
        const current = root.entries.find(e => e.id === id);
        if (!current)
            return;
        const started = root.hostLoadClock[id] ?? 0;
        if (started > 0 && started >= (current.loadStartedAtMs || 0))
            return;
        // Honest timing: measured from the moment a host starts
        // instantiating the entrypoint, not from discovery (a dashboard
        // card that is only built when its tab opens is not "slow").
        // Recorded beside `entries`, never in it (see hostLoadClock).
        const next = Object.assign({}, root.hostLoadClock);
        next[id] = Date.now();
        root.hostLoadClock = next;
    }

    function markLoaded(id: string, surface: var): void {
        const key = typeof surface === "string" && surface !== "" ? surface : "main";
        const current = root.entries.find(e => e.id === id);
        const failed = Object.assign({}, current ? current.failedSurfaces : null);
        delete failed[key];
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            failedSurfaces: failed
        }) : e);
        const remaining = Object.keys(failed);
        if (remaining.length > 0) {
            root.setState(id, "failed", failed[remaining[0]]);
            return;
        }
        root.setState(id, "loaded", "");
        root.logDiagnostic(id, "loaded", typeof surface === "string" ? surface : "");
    }

    function markFailed(id: string, detail: var, surface: var): void {
        const clean = root.sanitizeDetail(detail);
        const named = typeof surface === "string" && surface !== "";
        const key = named ? surface : "main";
        const current = root.entries.find(e => e.id === id);
        const failed = Object.assign({}, current ? current.failedSurfaces : null);
        failed[key] = clean;
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            failedSurfaces: failed
        }) : e);
        root.setState(id, "failed", clean);
        root.logDiagnostic(id, "failed", named ? `${surface}: ${clean}` : clean);
        console.warn(`[plugins] ${id} failed to load${named ? ` (${surface})` : ""}: ${clean}`);
    }

    // Loader.errorString is empty for asynchronous loads, so failures used
    // to read "failed to load (see shell log)". Compiling the same URL
    // synchronously yields the real QML error (missing type, syntax, ...),
    // with the plugin's own directory stripped from the path.
    function loaderError(errorString: var, source: var): string {
        // Quickshell/QtQuick Loader has no errorString property, so hosts
        // pass undefined here; a typed string parameter would turn that
        // into the literal text "undefined".
        let text = typeof errorString === "string" ? errorString : "";
        const url = (source ?? "").toString();
        if (text === "" && url !== "") {
            try {
                const component = Qt.createComponent(url, Component.PreferSynchronous);
                text = component.errorString();
                component.destroy();
            } catch (e) {
                text = "";
            }
        }
        for (const e of root.entries) {
            const pdir = root.payloadDir(e.id);
            if (pdir !== "") {
                text = text.split(`file://${pdir}/`).join("");
                text = text.split(`${root.fileUrl(pdir)}/`).join("");
            }
        }
        text = text.split(`file://${root.pluginsDir}/`).join("").split(`file://${root.systemPluginsDir}/store/`).join("");
        return text.replace(/\?(?:v|r)=[^:\s]*/g, "").replace(/\s+/g, " ").trim();
    }

    // Per-extension reload (shell#380): reset one entry to pending
    // with a fresh load clock; reassigning entries makes every host
    // re-instantiate its Loader for that id. Unknown/disabled ids are
    // a no-op, and safe mode reloads nothing (hosts stay empty).
    function reloadPlugin(id: string): bool {
        const current = root.entries.find(e => e.id === id);
        if (!current || !current.enabled || !current.installed || root.safeMode)
            return false;
        // Unmount plugin Loaders before mutating entries or flushing the QML
        // cache so QQmlDataBlob / directory cache entries can be evicted.
        root.cacheFlushing = true;
        const now = Date.now();
        root.entries = root.entries.map(e => e.id === id ? Object.assign({}, e, {
            state: "pending",
            detail: "",
            failedSurfaces: ({}),
            loadMs: -1,
            loadStartedAtMs: now,
            attempts: (e.attempts || 0) + 1,
            attemptTimesMs: (e.attemptTimesMs || []).concat([now]).slice(-20)
        }) : e);
        root.logDiagnostic(id, "reload", "");
        root.scheduleCacheFlush();
        return true;
    }

    function setState(id: string, state: string, detail: string): void {
        const current = root.entries.find(e => e.id === id);
        if (current && current.state === state && (current.detail || "") === detail)
            return;
        const now = Date.now();
        const next = root.entries.map(e => {
            if (e.id !== id)
                return e;
            const hostStarted = root.hostLoadClock[e.id] ?? 0;
            const startedAt = hostStarted > 0 && hostStarted >= (e.loadStartedAtMs || 0) ? hostStarted : (e.loadStartedAtMs || root.startedAtMs);
            const loadMs = Math.max(0, Math.round(now - startedAt));
            return Object.assign({}, e, {
                state: state,
                detail: detail,
                loadMs: loadMs,
                lastStateAtMs: now,
                diagnostics: root.attemptDiagnostics(e, loadMs)
            });
        });
        root.entries = next;
    }

    function status(): var {
        return {
            discovered: root.discovered,
            loading: root.loading,
            discoveryError: root.discoveryError,
            pluginsDir: root.pluginsDir,
            safeMode: root.safeMode,
            safeModeEnv: root.safeModeEnv,
            kit: {
                level: root.kitLevel,
                required: root.requiredKitLevel,
                compatible: !root.kitBlocked,
                message: root.kitMessage
            },
            budgets: {
                slowLoadMs: root.slowLoadBudgetMs,
                churnAttempts: root.churnAttemptBudget,
                churnWindowMs: root.churnWindowMs
            },
            diagnosticsLog: root.diagnosticsLog,
            desktopNoRoom: root.desktopNoRoom,
            count: root.entries.length,
            loaded: root.entries.filter(e => e.state === "loaded").length,
            failed: root.entries.filter(e => e.state === "failed").length,
            plugins: root.entries.map(e => e.state === "pending" && !((root.hostLoadClock[e.id] ?? 0) > 0) ? Object.assign({}, e, {
                instantiated: false,
                detail: e.detail || qsTr("Not instantiated yet: this surface is built when it is shown (a dashboard card when the Extensions tab opens).")
            }) : Object.assign({}, e, {
                instantiated: e.state !== "disabled"
            })).map(e => (root.hostLoadClock[e.id] ?? 0) > 0 ? Object.assign({}, e, {
                hostLoadStartedAtMs: root.hostLoadClock[e.id]
            }) : e)
        };
    }

    Process {
        id: listProcess

        command: ["horneroctl", "plugin", "list", "--json"]

        stdout: SplitParser {
            onRead: data => {
                root.buffer += data;
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                root.discoveryError = qsTr("horneroctl plugin list failed (exit %1)").arg(exitCode);
                root.discovered = true;
                if (root.cacheFlushing)
                    root.scheduleCacheFlush();
                return;
            }
            let parsed = [];
            try {
                const envelope = JSON.parse(root.buffer.trim());
                const raw = envelope && envelope.data ? envelope.data.plugins : null;
                const list = typeof raw === "string" ? JSON.parse(raw) : raw;
                if (!Array.isArray(list))
                    throw new Error("plugins payload is not a list");
                parsed = list;
            } catch (e) {
                root.discoveryError = qsTr("horneroctl plugin list returned malformed JSON");
                root.discovered = true;
                if (root.cacheFlushing)
                    root.scheduleCacheFlush();
                return;
            }
            const wasDiscovered = root.discovered;
            if (wasDiscovered)
                root.cacheFlushing = true;
            const discoveredAtMs = Date.now();
            root.hostLoadClock = ({});
            const previousById = ({});
            for (const prior of root.entries)
                previousById[prior.id] = prior;
            root.entries = parsed.map(e => {
                const reauthRequired = e.reauth_required === true;
                const authorized = e.authorized !== false && !reauthRequired;
                const decision = typeof e.user_decision === "string" ? e.user_decision : "";
                const trusted = ["official", "trusted", "signed"].includes(e.trust);
                const requestedEnabled = (!!e.enabled || decision === "enabled") && decision !== "disabled" && decision !== "removed" && !!e.installed;
                const enabled = !!e.enabled && requestedEnabled && trusted && authorized && !reauthRequired;
                const scope = typeof e.scope === "string" ? e.scope : "";
                const path = typeof e.path === "string" ? e.path : "";
                const provenance = typeof e.provenance === "string" ? e.provenance : "";
                const updateAvailable = e.update_available === true;
                const prior = previousById[e.id] || {};
                const priorAttempts = typeof prior.attempts === "number" ? prior.attempts : 0;
                const priorTimes = Array.isArray(prior.attemptTimesMs) ? prior.attemptTimesMs : [];
                let state = "disabled";
                let detail = "";
                if (enabled && root.safeMode) {
                    state = "safe-mode";
                    detail = qsTr("Safe mode is on: this plugin was not loaded. Disable it here, or turn safe mode off to load plugins again.");
                } else if (reauthRequired) {
                    state = "blocked";
                    detail = qsTr("Capabilities expanded on update; re-authorize this plugin before enabling it again.");
                } else if (requestedEnabled && !trusted) {
                    state = "blocked";
                    detail = qsTr("This plugin is marked enabled, but its payload is not trusted. Review and trust it, then enable it again.");
                } else if (requestedEnabled && !authorized) {
                    state = "blocked";
                    detail = qsTr("User authorization is required before this plugin can run. Review and enable it again.");
                } else if (enabled) {
                    state = "pending";
                }
                return Object.assign({}, e, {
                    // Marketplace metadata may ride the list JSON
                    // (shell#379); sanitize it here so the pane only
                    // ever renders the validated static shape.
                    marketplace: root.normalizeMarketplace(e.marketplace),
                    placement: typeof e.placement === "string" ? e.placement : "",
                    scope: scope,
                    path: path,
                    provenance: provenance,
                    authorized: authorized,
                    userDecision: decision,
                    user_decision: decision,
                    updateAvailable: updateAvailable,
                    update_available: updateAvailable,
                    reauthRequired: reauthRequired,
                    reauth_required: reauthRequired,
                    requestedEnabled: requestedEnabled,
                    enabled: enabled,
                    state: state,
                    detail: detail,
                    loadStartedAtMs: discoveredAtMs,
                    loadMs: -1,
                    attempts: enabled ? priorAttempts + 1 : priorAttempts,
                    attemptTimesMs: enabled ? priorTimes.concat([discoveredAtMs]).slice(-20) : priorTimes,
                    diagnostics: []
                });
            });
            root.discovered = true;
            root.applyKitGate();
            if (wasDiscovered)
                root.scheduleCacheFlush();
        }
    }

    Component.onCompleted: reload()
}
