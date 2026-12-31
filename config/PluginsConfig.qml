import Quickshell.Io
import QtQuick

JsonObject {
    // User-owned plugin data is namespaced by the manifest ID. Installed
    // packages and extension code never write the canonical shell config.
    property var settings: ({})
    // Desktop widget anchor per screen and plugin (one of the nine
    // allowedDesktopSlots): where a widget starts before it is moved.
    property var desktopWidgetSlots: ({})
    // Desktop widget geometry per screen and plugin (PluginKit 3):
    // {screen: {pluginId: {fx, fy, width, height}}}. fx/fy are the
    // widget's position as a fraction (0–1) of the free space on that
    // screen's widget area, so a resolution change keeps it in the same
    // relative place; width/height are logical pixels. Written only when
    // the person moves or resizes a widget in edit mode.
    property var desktopWidgets: ({})
    // Per-widget enabled overrides (PluginKit 8):
    // { "<pluginId>" | "<pluginId>:<widgetId>": bool }.
    property var desktopWidgetEnabled: ({})
    // Per-instance desktop widget appearance & placement preferences (PluginKit 8):
    // { "<instanceKey>": { surface?, opacity?, accent?, density?, scale?, locked?, zOrder?, variant?, screen? } }.
    property var desktopWidgetStyles: ({})
    // Global default surface style for user desktop widgets (PluginKit 8).
    property string desktopSurfaceStyle: "solid"
    // Snap user desktop widgets to a configurable grid while dragging/resizing.
    property bool desktopSnapGrid: true
    property int desktopGridSize: 8
    property bool desktopShowGrid: false
    property string desktopGridStyle: "dots"
    property bool desktopSnapGuides: true
    property int desktopSafeMargin: 0
    // Per-screen named desktop layout snapshots:
    // { screenName: { presetName: { widgets, styles, enabled, clock, visualiser } } }.
    property var desktopLayoutPresets: ({})
    readonly property var allowedDesktopGridSizes: [4, 8, 12, 16, 24]
    readonly property var allowedDesktopGridStyles: ["dots", "lines"]
    readonly property var allowedDesktopWidgetSurfaces: ["default", "solid", "glass", "blur", "frosted", "clear"]
    readonly property var allowedDesktopSurfaceStyles: ["solid", "glass", "blur", "frosted", "clear"]
    readonly property var allowedDesktopWidgetAccents: ["default", "signal", "cue"]
    readonly property var allowedDesktopWidgetDensities: ["compact", "cozy", "roomy"]
    readonly property var allowedDesktopWidgetBorders: ["default", "none", "hairline", "accent", "strong"]
    readonly property var allowedDesktopWidgetShadows: ["default", "none", "subtle", "elevated"]
    readonly property var allowedDesktopWidgetTintTokens: ["", "panel", "surface", "signal", "cue", "phosphor"]
    readonly property int maxLayoutPresetsPerScreen: 12
    // Persisted dashboard extension layout (shell#378):
    // {order: [pluginId], pinned: [pluginId], sizes: {pluginId:
    // "compact"|"standard"|"wide"}}. User-owned like settings above;
    // DashboardLayout.normalizeLayout tolerates any malformed shape,
    // so a stale or hand-edited value degrades to manifest order.
    property var dashboardLayout: ({})
    // Extra instances of a plugin's desktop widget (RFC 0003 section 6):
    // {pluginId: [{id, label}]}. The primary instance (the widget every
    // enabled extension already has) is implicit and has the empty
    // instance id; its storage key is the plugin id, so no stored data
    // is migrated. An extra instance's key is `<pluginId>#<instanceId>`
    // and namespaces its settings, geometry and anchor like a plugin id.
    property var instances: ({})
    readonly property int maxInstances: 8
    // Extension quick-setting tiles the person placed in the quick toggles
    // (RFC 0003 section 4.3): ["<pluginId>:<tileId>"], in display order.
    // Tiles are off until added here; stale keys are ignored on read.
    property var quickTiles: []
    readonly property int maxQuickTiles: 12
    // Safe recovery mode (shell#380): when true, no user extension
    // QML (and no plugin manifest) is loaded at all, so the Control
    // Center Extensions pane stays reachable to disable a broken
    // plugin. HORNERO_SAFE_MODE=1 at launch forces the same without
    // touching this persisted value.
    property bool safeMode: false
    // Extension store (Control Center › Extensions, gap #4):
    // fetch the official catalogue when the pane opens (off: only on
    // Refresh catalogue, so opening the pane makes no network request),
    // show the measured cost readouts, and the language of the
    // store's own lines and catalogue permission text ("auto" follows
    // the shell UI language, Language.active; see ExtensionStore).
    property bool storeRefreshOnOpen: true
    property bool storeShowCost: true
    // Automatically update installed official catalogue extensions in the
    // background (SHA-256 verified, rollback payload preserved, enabled state
    // kept unchanged). Third-party or locally modified extensions are never
    // touched automatically.
    property bool storeAutoUpdate: true
    property string storeLanguage: "auto"
    readonly property var allowedStoreLanguages: ["auto", "en", "es"]
    signal saveRequested

    function setStoreOption(key: string, value: var): bool {
        if (key === "storeRefreshOnOpen" || key === "storeShowCost" || key === "storeAutoUpdate") {
            if (typeof value !== "boolean" || this[key] === value)
                return false;
        } else if (key === "storeLanguage") {
            if (!allowedStoreLanguages.includes(value) || storeLanguage === value)
                return false;
        } else {
            return false;
        }
        this[key] = value;
        saveRequested();
        return true;
    }

    function setSafeMode(enabled: bool): bool {
        if (safeMode === enabled)
            return false;
        safeMode = enabled;
        saveRequested();
        return true;
    }

    readonly property var allowedDesktopSlots: [
        "top-left", "top-center", "top-right",
        "middle-left", "middle-center", "middle-right",
        "bottom-left", "bottom-center", "bottom-right"
    ]

    function desktopWidgetSlot(pluginId: string, screenName: string): string {
        const source = desktopWidgetSlots && typeof desktopWidgetSlots === "object" && !Array.isArray(desktopWidgetSlots) ? desktopWidgetSlots : ({});
        const screenSlots = source[screenName || "default"];
        const pluginSlots = screenSlots && typeof screenSlots === "object" && !Array.isArray(screenSlots) ? screenSlots : ({});
        const slot = pluginSlots[pluginId] || "bottom-right";
        return allowedDesktopSlots.includes(slot) ? slot : "bottom-right";
    }

    function setDesktopWidgetSlot(pluginId: string, screenName: string, slot: string): bool {
        if (!validPluginId(pluginId) || !allowedDesktopSlots.includes(slot))
            return false;

        const source = desktopWidgetSlots && typeof desktopWidgetSlots === "object" && !Array.isArray(desktopWidgetSlots) ? desktopWidgetSlots : ({});
        const next = JSON.parse(JSON.stringify(source));
        const screenId = screenName || "default";
        if (!next[screenId] || typeof next[screenId] !== "object" || Array.isArray(next[screenId]))
            next[screenId] = {};
        next[screenId][pluginId] = slot;
        desktopWidgetSlots = next;
        // Choosing an anchor places the widget there: drop any saved
        // free position so the anchor takes effect (size is kept).
        const geometry = desktopWidgetGeometry(pluginId, screenName);
        if (geometry)
            setDesktopWidgetGeometry(pluginId, screenName, {
                width: geometry.width,
                height: geometry.height
            }, false);
        saveRequested();
        return true;
    }

    // Saved geometry or null. Malformed entries read as null.
    function desktopWidgetGeometry(pluginId: string, screenName: string): var {
        const source = desktopWidgets && typeof desktopWidgets === "object" && !Array.isArray(desktopWidgets) ? desktopWidgets : ({});
        const screenGeometry = source[screenName || "default"];
        const entry = screenGeometry && typeof screenGeometry === "object" && !Array.isArray(screenGeometry) ? screenGeometry[pluginId] : null;
        if (!entry || typeof entry !== "object" || Array.isArray(entry))
            return null;
        const result = {};
        for (const key of ["fx", "fy"]) {
            if (typeof entry[key] === "number" && isFinite(entry[key]))
                result[key] = Math.max(0, Math.min(1, entry[key]));
        }
        for (const key of ["width", "height"]) {
            if (Number.isInteger(entry[key]) && entry[key] >= 80 && entry[key] <= 4000)
                result[key] = entry[key];
        }
        return Object.keys(result).length > 0 ? result : null;
    }

    function setDesktopWidgetGeometry(pluginId: string, screenName: string, geometry: var, save: bool): bool {
        if (!validPluginId(pluginId) || !geometry || typeof geometry !== "object")
            return false;
        const clean = {};
        for (const key of ["fx", "fy"]) {
            if (typeof geometry[key] === "number" && isFinite(geometry[key]))
                clean[key] = Math.round(Math.max(0, Math.min(1, geometry[key])) * 10000) / 10000;
        }
        for (const key of ["width", "height"]) {
            if (typeof geometry[key] === "number" && isFinite(geometry[key]))
                clean[key] = Math.max(80, Math.min(4000, Math.round(geometry[key])));
        }
        const source = desktopWidgets && typeof desktopWidgets === "object" && !Array.isArray(desktopWidgets) ? desktopWidgets : ({});
        const next = JSON.parse(JSON.stringify(source));
        const screenId = screenName || "default";
        if (!next[screenId] || typeof next[screenId] !== "object" || Array.isArray(next[screenId]))
            next[screenId] = {};
        next[screenId][pluginId] = clean;
        desktopWidgets = next;
        if (save !== false)
            saveRequested();
        return true;
    }

    function resetDesktopWidgetGeometry(pluginId: string, screenName: string): bool {
        const source = desktopWidgets && typeof desktopWidgets === "object" && !Array.isArray(desktopWidgets) ? desktopWidgets : ({});
        const screenId = screenName || "default";
        if (!source[screenId] || !Object.prototype.hasOwnProperty.call(source[screenId], pluginId))
            return false;
        const next = JSON.parse(JSON.stringify(source));
        delete next[screenId][pluginId];
        desktopWidgets = next;
        saveRequested();
        return true;
    }

    function setSetting(pluginId: string, key: string, value: var): bool {
        if (!validPluginId(pluginId) || !/^[a-z][a-zA-Z0-9]{0,47}$/.test(key))
            return false;

        const source = settings && typeof settings === "object" && !Array.isArray(settings) ? settings : ({});
        const next = JSON.parse(JSON.stringify(source));
        if (!next[pluginId] || typeof next[pluginId] !== "object" || Array.isArray(next[pluginId]))
            next[pluginId] = {};
        next[pluginId][key] = value;
        settings = next;
        saveRequested();
        return true;
    }

    // Reset (shell#374): drop stored values so reads fall back to
    // the manifest defaults. Returns true only when storage changed
    // (and a save was requested); resetting an absent key is a no-op.
    function resetSetting(pluginId: string, key: string): bool {
        if (!validPluginId(pluginId) || !/^[a-z][a-zA-Z0-9]{0,47}$/.test(key))
            return false;

        const source = settings && typeof settings === "object" && !Array.isArray(settings) ? settings : ({});
        const stored = source[pluginId];
        if (!stored || typeof stored !== "object" || Array.isArray(stored)
                || !Object.prototype.hasOwnProperty.call(stored, key))
            return false;

        const next = JSON.parse(JSON.stringify(source));
        delete next[pluginId][key];
        if (Object.keys(next[pluginId]).length === 0)
            delete next[pluginId];
        settings = next;
        saveRequested();
        return true;
    }

    function resetSettings(pluginId: string): bool {
        if (!validPluginId(pluginId))
            return false;

        const source = settings && typeof settings === "object" && !Array.isArray(settings) ? settings : ({});
        if (!Object.prototype.hasOwnProperty.call(source, pluginId))
            return false;

        const next = JSON.parse(JSON.stringify(source));
        delete next[pluginId];
        settings = next;
        saveRequested();
        return true;
    }

    readonly property var allowedDashboardSizes: ["compact", "standard", "wide"]

    function dashboardLayoutSource(): var {
        return dashboardLayout && typeof dashboardLayout === "object" && !Array.isArray(dashboardLayout) ? dashboardLayout : ({});
    }

    function setDashboardLayout(next: var): void {
        dashboardLayout = next;
        saveRequested();
    }

    function setDashboardPinned(pluginId: string, pinned: bool): bool {
        if (!validPluginId(pluginId))
            return false;
        const next = JSON.parse(JSON.stringify(dashboardLayoutSource()));
        const current = Array.isArray(next.pinned) ? next.pinned.filter(id => id !== pluginId) : [];
        if (pinned)
            current.push(pluginId);
        next.pinned = current;
        setDashboardLayout(next);
        return true;
    }

    function setDashboardCardSize(pluginId: string, size: string): bool {
        if (!validPluginId(pluginId) || !allowedDashboardSizes.includes(size))
            return false;
        const next = JSON.parse(JSON.stringify(dashboardLayoutSource()));
        if (!next.sizes || typeof next.sizes !== "object" || Array.isArray(next.sizes))
            next.sizes = {};
        next.sizes[pluginId] = size;
        setDashboardLayout(next);
        return true;
    }

    // `order` is the full new visible order (DashboardLayout.
    // movedOrder computes it); only well-formed ids are stored.
    function setDashboardOrder(order: var): bool {
        if (!Array.isArray(order) || order.some(id => !validPluginId(id)))
            return false;
        const next = JSON.parse(JSON.stringify(dashboardLayoutSource()));
        next.order = order;
        setDashboardLayout(next);
        return true;
    }

    // Namespace for stored per-instance data: a plugin id, optionally
    // followed by `:<widgetId>` (PluginKit 8 multi-widget pack) and
    // optionally `#<instanceId>` for an extra instance. Plugin ids,
    // widget ids and instance ids are validated separately so keys
    // can never collide (`:` and `#` are not plugin id characters).
    function validWidgetKey(key: string): bool {
        return /^[a-z0-9]+(?:-[a-z0-9]+)*(?::[a-zA-Z0-9][a-zA-Z0-9_-]{0,31})?$/.test(key);
    }

    function validPluginId(pluginId: string): bool {
        return /^[a-z0-9]+(?:-[a-z0-9]+)*(?::[a-zA-Z0-9][a-zA-Z0-9_-]{0,31})?(?:#[a-z0-9]{1,8})?$/.test(pluginId);
    }

    function isDesktopWidgetEnabled(widgetKey: string, defaultEnabled: bool): bool {
        const source = plain(desktopWidgetEnabled);
        if (source && typeof source === "object" && !Array.isArray(source)
                && Object.prototype.hasOwnProperty.call(source, widgetKey)
                && typeof source[widgetKey] === "boolean")
            return source[widgetKey];
        return defaultEnabled !== false;
    }

    function setDesktopWidgetEnabled(widgetKey: string, enabled: bool): bool {
        if (!validWidgetKey(widgetKey) || typeof enabled !== "boolean")
            return false;
        const source = plain(desktopWidgetEnabled);
        const next = source && typeof source === "object" && !Array.isArray(source) ? source : ({});
        next[widgetKey] = enabled;
        desktopWidgetEnabled = next;
        saveRequested();
        return true;
    }

    function setDesktopSurfaceStyle(style: string): bool {
        if (!allowedDesktopSurfaceStyles.includes(style) || desktopSurfaceStyle === style)
            return false;
        desktopSurfaceStyle = style;
        saveRequested();
        return true;
    }

    function setDesktopSnapGrid(enabled: bool): bool {
        if (typeof enabled !== "boolean" || desktopSnapGrid === enabled)
            return false;
        desktopSnapGrid = enabled;
        saveRequested();
        return true;
    }

    function setDesktopGridSize(size: int): bool {
        if (!allowedDesktopGridSizes.includes(size) || desktopGridSize === size)
            return false;
        desktopGridSize = size;
        saveRequested();
        return true;
    }

    function setDesktopShowGrid(show: bool): bool {
        if (typeof show !== "boolean" || desktopShowGrid === show)
            return false;
        desktopShowGrid = show;
        saveRequested();
        return true;
    }

    function setDesktopGridStyle(style: string): bool {
        if (!allowedDesktopGridStyles.includes(style) || desktopGridStyle === style)
            return false;
        desktopGridStyle = style;
        saveRequested();
        return true;
    }

    function setDesktopSnapGuides(enabled: bool): bool {
        if (typeof enabled !== "boolean" || desktopSnapGuides === enabled)
            return false;
        desktopSnapGuides = enabled;
        saveRequested();
        return true;
    }

    function setDesktopSafeMargin(margin: int): bool {
        if (typeof margin !== "number" || !isFinite(margin))
            return false;
        const clean = Math.max(0, Math.min(48, Math.round(margin)));
        if (desktopSafeMargin === clean)
            return false;
        desktopSafeMargin = clean;
        saveRequested();
        return true;
    }

    function validLayoutPresetName(name: string): bool {
        return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9 _-]{0,23}$/.test(name.trim());
    }

    function _desktopLayoutPresetsSource(): var {
        const source = plain(desktopLayoutPresets);
        return source && typeof source === "object" && !Array.isArray(source) ? source : ({});
    }

    function _cleanLayoutPresetEntry(raw: var): var {
        if (!raw || typeof raw !== "object" || Array.isArray(raw))
            return null;
        const clean = {};
        if (raw.widgets && typeof raw.widgets === "object" && !Array.isArray(raw.widgets)) {
            const w = {};
            for (const key of Object.keys(raw.widgets)) {
                if (!validPluginId(key))
                    continue;
                const entry = raw.widgets[key];
                if (!entry || typeof entry !== "object" || Array.isArray(entry))
                    continue;
                const item = {};
                for (const fk of ["fx", "fy"]) {
                    if (typeof entry[fk] === "number" && isFinite(entry[fk]))
                        item[fk] = Math.round(Math.max(0, Math.min(1, entry[fk])) * 10000) / 10000;
                }
                for (const sk of ["width", "height"]) {
                    if (typeof entry[sk] === "number" && isFinite(entry[sk]))
                        item[sk] = Math.max(80, Math.min(4000, Math.round(entry[sk])));
                }
                if (Object.keys(item).length > 0)
                    w[key] = item;
            }
            clean.widgets = w;
        } else {
            clean.widgets = {};
        }
        if (raw.styles && typeof raw.styles === "object" && !Array.isArray(raw.styles)) {
            const s = {};
            for (const key of Object.keys(raw.styles)) {
                if (!validPluginId(key))
                    continue;
                const cleaned = _cleanWidgetStyleEntry(raw.styles[key]);
                if (Object.keys(cleaned).length > 0)
                    s[key] = cleaned;
            }
            clean.styles = s;
        } else {
            clean.styles = {};
        }
        if (raw.enabled && typeof raw.enabled === "object" && !Array.isArray(raw.enabled)) {
            const e = {};
            for (const key of Object.keys(raw.enabled)) {
                if (validWidgetKey(key) && typeof raw.enabled[key] === "boolean")
                    e[key] = raw.enabled[key];
            }
            clean.enabled = e;
        } else {
            clean.enabled = {};
        }
        if (raw.clock && typeof raw.clock === "object" && !Array.isArray(raw.clock))
            clean.clock = plain(raw.clock) || ({});
        if (raw.visualiser && typeof raw.visualiser === "object" && !Array.isArray(raw.visualiser))
            clean.visualiser = plain(raw.visualiser) || ({});
        return clean;
    }

    function desktopLayoutPresetNames(screenName: string): var {
        const screenId = screenName || "default";
        const screenMap = _desktopLayoutPresetsSource()[screenId];
        if (!screenMap || typeof screenMap !== "object" || Array.isArray(screenMap))
            return [];
        return Object.keys(screenMap).filter(name => validLayoutPresetName(name));
    }

    function desktopLayoutPreset(screenName: string, presetName: string): var {
        const screenId = screenName || "default";
        const trimmed = typeof presetName === "string" ? presetName.trim() : "";
        if (!validLayoutPresetName(trimmed))
            return null;
        const screenMap = _desktopLayoutPresetsSource()[screenId];
        if (!screenMap || typeof screenMap !== "object" || Array.isArray(screenMap))
            return null;
        return _cleanLayoutPresetEntry(screenMap[trimmed]);
    }

    function saveDesktopLayoutPreset(screenName: string, presetName: string, snapshot: var): bool {
        const trimmed = typeof presetName === "string" ? presetName.trim() : "";
        if (!validLayoutPresetName(trimmed))
            return false;
        const cleaned = _cleanLayoutPresetEntry(snapshot);
        if (!cleaned)
            return false;
        const screenId = screenName || "default";
        const next = _desktopLayoutPresetsSource();
        if (!next[screenId] || typeof next[screenId] !== "object" || Array.isArray(next[screenId]))
            next[screenId] = {};
        const existingNames = Object.keys(next[screenId]);
        if (!Object.prototype.hasOwnProperty.call(next[screenId], trimmed) && existingNames.length >= maxLayoutPresetsPerScreen)
            return false;
        next[screenId][trimmed] = cleaned;
        desktopLayoutPresets = next;
        saveRequested();
        return true;
    }

    function deleteDesktopLayoutPreset(screenName: string, presetName: string): bool {
        const screenId = screenName || "default";
        const trimmed = typeof presetName === "string" ? presetName.trim() : "";
        const next = _desktopLayoutPresetsSource();
        if (!next[screenId] || typeof next[screenId] !== "object" || !Object.prototype.hasOwnProperty.call(next[screenId], trimmed))
            return false;
        delete next[screenId][trimmed];
        if (Object.keys(next[screenId]).length === 0)
            delete next[screenId];
        desktopLayoutPresets = next;
        saveRequested();
        return true;
    }

    function _desktopWidgetStylesSource(): var {
        const source = plain(desktopWidgetStyles);
        return source && typeof source === "object" && !Array.isArray(source) ? source : ({});
    }

    function _cleanWidgetStyleEntry(raw: var): var {
        const out = ({});
        if (!raw || typeof raw !== "object" || Array.isArray(raw))
            return out;
        if (typeof raw.surface === "string" && allowedDesktopWidgetSurfaces.includes(raw.surface))
            out.surface = raw.surface;
        if (typeof raw.opacity === "number" && isFinite(raw.opacity))
            out.opacity = Math.round(Math.max(0.0, Math.min(1.0, raw.opacity)) * 1000) / 1000;
        if (typeof raw.accent === "string" && allowedDesktopWidgetAccents.includes(raw.accent))
            out.accent = raw.accent;
        if (typeof raw.density === "string" && allowedDesktopWidgetDensities.includes(raw.density))
            out.density = raw.density;
        if (typeof raw.scale === "number" && isFinite(raw.scale))
            out.scale = Math.round(Math.max(0.75, Math.min(1.5, raw.scale)) * 1000) / 1000;
        if (typeof raw.locked === "boolean")
            out.locked = raw.locked;
        if (typeof raw.zOrder === "number" && isFinite(raw.zOrder))
            out.zOrder = Math.max(0, Math.min(1000, Math.round(raw.zOrder)));
        if (typeof raw.variant === "string" && (raw.variant === "" || /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$/.test(raw.variant)))
            out.variant = raw.variant;
        if (typeof raw.screen === "string" && raw.screen.length <= 128 && !/[\u0000-\u001f\u007f]/.test(raw.screen))
            out.screen = raw.screen;
        if (typeof raw.radius === "number" && isFinite(raw.radius)) {
            const r = Math.round(raw.radius);
            out.radius = r < 0 ? -1 : Math.min(32, r);
        }
        if (typeof raw.borderStyle === "string" && allowedDesktopWidgetBorders.includes(raw.borderStyle))
            out.borderStyle = raw.borderStyle;
        if (typeof raw.shadow === "string" && allowedDesktopWidgetShadows.includes(raw.shadow))
            out.shadow = raw.shadow;
        if (typeof raw.padding === "number" && isFinite(raw.padding)) {
            const p = Math.round(raw.padding);
            out.padding = p < 0 ? -1 : Math.min(32, p);
        }
        if (typeof raw.tintColor === "string") {
            const t = raw.tintColor.trim();
            if (allowedDesktopWidgetTintTokens.includes(t) || /^#[0-9a-fA-F]{6}$/.test(t))
                out.tintColor = t;
        }
        if (typeof raw.showHeader === "boolean")
            out.showHeader = raw.showHeader;
        if (typeof raw.clickThrough === "boolean")
            out.clickThrough = raw.clickThrough;
        return out;
    }

    function desktopWidgetStyle(instanceKey: string): var {
        const stored = _cleanWidgetStyleEntry(_desktopWidgetStylesSource()[instanceKey]);
        return {
            surface: stored.surface !== undefined ? stored.surface : "default",
            opacity: stored.opacity !== undefined ? stored.opacity : 1,
            accent: stored.accent !== undefined ? stored.accent : "default",
            density: stored.density !== undefined ? stored.density : "cozy",
            scale: stored.scale !== undefined ? stored.scale : 1,
            locked: stored.locked === true,
            zOrder: stored.zOrder !== undefined ? stored.zOrder : 0,
            variant: stored.variant !== undefined ? stored.variant : "",
            screen: stored.screen !== undefined ? stored.screen : "",
            radius: stored.radius !== undefined ? stored.radius : -1,
            borderStyle: stored.borderStyle !== undefined ? stored.borderStyle : "default",
            shadow: stored.shadow !== undefined ? stored.shadow : "default",
            padding: stored.padding !== undefined ? stored.padding : -1,
            tintColor: stored.tintColor !== undefined ? stored.tintColor : "",
            showHeader: stored.showHeader !== undefined ? stored.showHeader : true,
            clickThrough: stored.clickThrough === true
        };
    }

    function setDesktopWidgetStyle(instanceKey: string, patch: var): bool {
        if (!validPluginId(instanceKey) || !patch || typeof patch !== "object" || Array.isArray(patch))
            return false;
        const allowed = [
            "surface", "opacity", "accent", "density", "scale", "locked",
            "zOrder", "variant", "screen", "radius", "borderStyle", "shadow",
            "padding", "tintColor", "showHeader", "clickThrough"
        ];
        const next = _desktopWidgetStylesSource();
        const current = _cleanWidgetStyleEntry(next[instanceKey]);
        let changed = false;
        for (const key of allowed) {
            if (!Object.prototype.hasOwnProperty.call(patch, key))
                continue;
            if (patch[key] === null) {
                if (Object.prototype.hasOwnProperty.call(current, key)) {
                    delete current[key];
                    changed = true;
                }
                continue;
            }
            const probe = ({});
            probe[key] = patch[key];
            const cleaned = _cleanWidgetStyleEntry(probe);
            if (!Object.prototype.hasOwnProperty.call(cleaned, key))
                continue;
            current[key] = cleaned[key];
            changed = true;
        }
        if (!changed)
            return false;
        if (Object.keys(current).length > 0)
            next[instanceKey] = current;
        else
            delete next[instanceKey];
        desktopWidgetStyles = next;
        saveRequested();
        return true;
    }

    function clearDesktopWidgetStyle(instanceKey: string): bool {
        if (!validPluginId(instanceKey))
            return false;
        const next = _desktopWidgetStylesSource();
        if (!Object.prototype.hasOwnProperty.call(next, instanceKey))
            return false;
        delete next[instanceKey];
        desktopWidgetStyles = next;
        saveRequested();
        return true;
    }

    function bringDesktopWidgetToFront(instanceKey: string): bool {
        if (!validPluginId(instanceKey))
            return false;
        const next = _desktopWidgetStylesSource();
        let maxZ = 0;
        for (const key of Object.keys(next)) {
            if (key === instanceKey)
                continue;
            const entry = _cleanWidgetStyleEntry(next[key]);
            if (entry.zOrder !== undefined && entry.zOrder > maxZ)
                maxZ = entry.zOrder;
        }
        if (maxZ >= 1000) {
            const others = Object.keys(next).filter(k => k !== instanceKey).sort((a, b) => {
                const za = _cleanWidgetStyleEntry(next[a]).zOrder ?? 0;
                const zb = _cleanWidgetStyleEntry(next[b]).zOrder ?? 0;
                return za - zb;
            });
            for (let i = 0; i < others.length; i++) {
                const entry = _cleanWidgetStyleEntry(next[others[i]]);
                entry.zOrder = Math.min(999, i);
                next[others[i]] = entry;
            }
            const target = _cleanWidgetStyleEntry(next[instanceKey]);
            target.zOrder = Math.min(1000, others.length);
            next[instanceKey] = target;
            desktopWidgetStyles = next;
            saveRequested();
            return true;
        }
        return setDesktopWidgetStyle(instanceKey, {
            zOrder: Math.min(1000, maxZ + 1)
        });
    }

    function sendDesktopWidgetToBack(instanceKey: string): bool {
        if (!validPluginId(instanceKey))
            return false;
        const next = _desktopWidgetStylesSource();
        const others = Object.keys(next).filter(k => k !== instanceKey);
        let minZ = others.length > 0 ? 1000 : 0;
        for (const key of others) {
            const z = _cleanWidgetStyleEntry(next[key]).zOrder ?? 0;
            if (z < minZ)
                minZ = z;
        }
        if (others.length > 0 && minZ <= 0) {
            for (const key of others) {
                const entry = _cleanWidgetStyleEntry(next[key]);
                entry.zOrder = Math.min(1000, (entry.zOrder ?? 0) + 1);
                next[key] = entry;
            }
        }
        const target = _cleanWidgetStyleEntry(next[instanceKey]);
        target.zOrder = others.length > 0 && minZ > 0 ? Math.max(0, minZ - 1) : 0;
        next[instanceKey] = target;
        desktopWidgetStyles = next;
        saveRequested();
        return true;
    }

    function validInstanceId(instanceId: string): bool {
        return /^[a-z0-9]{1,8}$/.test(instanceId);
    }

    function instanceKey(pluginId: string, instanceId: string): string {
        return instanceId ? `${pluginId}#${instanceId}` : pluginId;
    }

    // Values read from shell.json arrive as native variant lists whose
    // Array.isArray() is false; a JSON round trip yields plain JS arrays.
    function plain(value: var): var {
        try {
            return JSON.parse(JSON.stringify(value));
        } catch (e) {
            return null;
        }
    }

    function validTileKey(key: string): bool {
        return /^[a-z0-9]+(?:-[a-z0-9]+)*:[a-z][a-zA-Z0-9]{0,31}$/.test(key);
    }

    function quickTilesList(): var {
        const stored = plain(quickTiles);
        const list = Array.isArray(stored) ? stored : [];
        const result = [];
        for (const key of list) {
            if (typeof key === "string" && validTileKey(key) && !result.includes(key))
                result.push(key);
            if (result.length >= maxQuickTiles)
                break;
        }
        return result;
    }

    function setQuickTile(key: string, placed: bool): bool {
        if (!validTileKey(key))
            return false;
        const current = quickTilesList();
        const has = current.includes(key);
        if (placed === has)
            return true;
        if (placed && current.length >= maxQuickTiles)
            return false;
        quickTiles = placed ? current.concat([key]) : current.filter(k => k !== key);
        saveRequested();
        return true;
    }

    function instancesSource(): var {
        const source = plain(instances);
        return source && typeof source === "object" && !Array.isArray(source) ? source : ({});
    }

    // Normalised extra instances of one plugin: well-formed, unique,
    // bounded. Anything malformed in a hand-edited config is ignored.
    function instancesOf(pluginId: string): var {
        const list = instancesSource()[pluginId];
        if (!Array.isArray(list))
            return [];
        const seen = new Set();
        const result = [];
        for (const item of list) {
            if (!item || typeof item !== "object" || typeof item.id !== "string" || !validInstanceId(item.id) || seen.has(item.id))
                continue;
            seen.add(item.id);
            const label = typeof item.label === "string" ? item.label.trim().slice(0, 32) : "";
            result.push({
                id: item.id,
                label: label
            });
            if (result.length >= maxInstances)
                break;
        }
        return result;
    }

    // Adds an extra instance and returns its id ("" when refused). A new
    // instance starts from the declared defaults, or from a copy of the
    // stored settings of `copyFrom` (an instance key, e.g. the primary).
    function addInstance(pluginId: string, label: string, copyFrom: string): string {
        if (!validWidgetKey(pluginId))
            return "";
        const current = instancesOf(pluginId);
        if (current.length >= maxInstances)
            return "";
        let n = 1;
        while (current.some(item => item.id === `i${n}`))
            n++;
        const id = `i${n}`;
        const next = JSON.parse(JSON.stringify(instancesSource()));
        next[pluginId] = current.concat([{
                id: id,
                label: (label || "").trim().slice(0, 32)
            }]);
        instances = next;
        if (copyFrom && validPluginId(copyFrom)) {
            const source = settings && typeof settings === "object" && !Array.isArray(settings) ? settings : ({});
            const stored = source[copyFrom];
            if (stored && typeof stored === "object" && !Array.isArray(stored)) {
                const copy = JSON.parse(JSON.stringify(settings));
                copy[instanceKey(pluginId, id)] = JSON.parse(JSON.stringify(stored));
                settings = copy;
            }
        }
        saveRequested();
        return id;
    }

    function renameInstance(pluginId: string, instanceId: string, label: string): bool {
        const current = instancesOf(pluginId);
        if (!current.some(item => item.id === instanceId))
            return false;
        const next = JSON.parse(JSON.stringify(instancesSource()));
        next[pluginId] = current.map(item => item.id === instanceId ? {
                id: item.id,
                label: (label || "").trim().slice(0, 32)
            } : item);
        instances = next;
        saveRequested();
        return true;
    }

    // Removes an extra instance and everything stored for it: settings,
    // geometry and anchor on every display.
    function removeInstance(pluginId: string, instanceId: string): bool {
        const current = instancesOf(pluginId);
        if (!current.some(item => item.id === instanceId))
            return false;
        const key = instanceKey(pluginId, instanceId);
        const next = JSON.parse(JSON.stringify(instancesSource()));
        const kept = current.filter(item => item.id !== instanceId);
        if (kept.length > 0)
            next[pluginId] = kept;
        else
            delete next[pluginId];
        instances = next;
        const withoutKey = source => {
            if (!source || typeof source !== "object" || Array.isArray(source))
                return null;
            const copy = JSON.parse(JSON.stringify(source));
            let changed = false;
            if (Object.prototype.hasOwnProperty.call(copy, key)) {
                delete copy[key];
                changed = true;
            }
            return changed ? copy : null;
        };
        const withoutKeyPerScreen = source => {
            if (!source || typeof source !== "object" || Array.isArray(source))
                return null;
            const copy = JSON.parse(JSON.stringify(source));
            let changed = false;
            for (const screen of Object.keys(copy)) {
                if (copy[screen] && typeof copy[screen] === "object" && Object.prototype.hasOwnProperty.call(copy[screen], key)) {
                    delete copy[screen][key];
                    changed = true;
                }
            }
            return changed ? copy : null;
        };
        const nextSettings = withoutKey(settings);
        if (nextSettings)
            settings = nextSettings;
        const nextStyles = withoutKey(desktopWidgetStyles);
        if (nextStyles)
            desktopWidgetStyles = nextStyles;
        const nextWidgets = withoutKeyPerScreen(desktopWidgets);
        if (nextWidgets)
            desktopWidgets = nextWidgets;
        const nextSlots = withoutKeyPerScreen(desktopWidgetSlots);
        if (nextSlots)
            desktopWidgetSlots = nextSlots;
        saveRequested();
        return true;
    }
}
