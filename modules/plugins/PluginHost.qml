pragma ComponentBehavior: Bound

import qs.services
import qs.utils
import Hornero.PluginKit as Kit
import Quickshell
import Quickshell.Io
import QtQuick

// Plugin runtime host (M2 slice 1): loads every enabled, installed
// community plugin entrypoint exactly once per discovery, each in its
// own Loader so a plugin that fails to compile or instantiate is
// marked failed and never takes the shell (or other plugins) down.
//
// Slice 1 is headless for `background` plugins (the default):
// entrypoints are instantiated under an invisible root. Plugins whose
// manifest declares `placement: "bar"` are not loaded here; the bar
// renders them in its end group (modules/plugins/PluginBarWidgets.qml
// via modules/bar/Bar.qml). `placement: "dashboard"` plugins are
// rendered as cards by the dashboard Extensions tab
// (modules/plugins/PluginDashboardCards.qml); desktop plugins are
// placed by modules/plugins/PluginDesktopWidgets.qml. Unknown
// placements are rejected.
//
// Manifest v2 (shell#373): `surfaces` may add entry points on other
// surfaces, each independently enabled. This host validates the
// manifest, records the effective surfaces map in the Plugins
// service, and itself loads only the effective `background` surface
// (the headless one); the bar/dashboard/desktop hosts load theirs
// from the service's per-surface lists. `settings` is hosted by
// Control Center › Extensions (PluginSettingsHost.qml), not
// here; `launcher` is hosted by PluginLauncherHost.qml into the
// launcher provider registry — nothing loads it here. A v1 manifest derives the single
// placement surface and loads exactly as before.
// Plugin QML runs with full user privileges — see services/Plugins.qml
// for the trust label.
Scope {
    id: root

    // Report which PluginKit the shell really resolved so a stale kit on
    // the import path is refused plainly (Plugins.kitBlocked) instead of
    // surfacing as per-extension QML type errors. A kit that predates the
    // PluginKitInfo marker reads as level 0.
    Component.onCompleted: Plugins.kitLevel = Kit.PluginKitInfo ? Kit.PluginKitInfo.apiLevel : 0

    // A Repeater placed directly under a Scope (a non-visual QObject)
    // never materialises its delegates: they are counted but their
    // components never complete, so manifests were never read and every
    // plugin stayed "pending" forever. The invisible Item root gives the
    // delegates a real parent so they instantiate; `background`
    // entrypoints load under it, still invisible by design.
    StableList {
        id: enabledStable

        source: Plugins.hostingBlocked ? [] : Plugins.entries.filter(e => e.enabled && e.installed)
    }

    StableList {
        id: previewStable

        source: Plugins.entries.filter(e => e.installed && !e.enabled)
    }

    Item {
        visible: false

    Repeater {
        // Safe mode (shell#380): no delegate, so no manifest is even
        // read — a malformed plugin cannot block recovery access.
        model: enabledStable.list

        delegate: Item {
            id: slot

            required property var modelData
            readonly property string pluginDir: Plugins.payloadDir(modelData.id)
            property string entrypoint: ""
            property string placement: ""
            // Effective background-surface file ("" when the package
            // has no enabled background surface); the only entrypoint
            // this headless host loads. For a v1 manifest this is the
            // top-level entrypoint exactly when placement is
            // background, matching the pre-v2 behaviour.
            property string backgroundEntrypoint: ""

            FileView {
                id: manifestView

                path: slot.pluginDir !== "" ? `${slot.pluginDir}/manifest.json` : ""
                printErrors: false

                onLoaded: {
                    try {
                        const manifest = JSON.parse(manifestView.text());
                        if (manifest.id !== slot.modelData.id) {
                            Plugins.markFailed(slot.modelData.id, "manifest id does not match its directory");
                            return;
                        }
                        // PluginKit 3 (Hornero Signal) is a breaking
                        // contract: extensions built for the Material-era
                        // kit (schemaVersion 1/2) would fail to load or
                        // render blank glyphs, so they are refused with
                        // a migration pointer instead.
                        if (manifest.schemaVersion === 1 || manifest.schemaVersion === 2) {
                            Plugins.markFailed(slot.modelData.id, `built for PluginKit ${manifest.schemaVersion} (Material-era); update the extension to PluginKit 3 (Hornero Signal) and schemaVersion 3 — see docs/PLUGINS.md "Migrating to PluginKit 3"`);
                            return;
                        }
                        if (manifest.schemaVersion !== 3) {
                            Plugins.markFailed(slot.modelData.id, "manifest schemaVersion must be 3 (unknown manifest versions are rejected)");
                            return;
                        }
                        // RFC 0003: `pluginKit` is the minimum apiLevel the
                        // package needs (default 3). A package that needs a
                        // newer kit than the one resolved is refused plainly,
                        // per package; the others keep loading.
                        if (manifest.pluginKit !== undefined && (!Number.isInteger(manifest.pluginKit) || manifest.pluginKit < 3)) {
                            Plugins.markFailed(slot.modelData.id, "manifest pluginKit must be an integer of at least 3");
                            return;
                        }
                        if (Number.isInteger(manifest.pluginKit) && Plugins.kitLevel >= 0 && manifest.pluginKit > Plugins.kitLevel) {
                            Plugins.markFailed(slot.modelData.id, qsTr("This extension needs PluginKit %1 and the installed one is API level %2. Update the hornero-shell package.").arg(manifest.pluginKit).arg(Plugins.kitLevel));
                            return;
                        }
                        const dataOnly = manifest.dataOnly === true;
                        if (manifest.dataOnly !== undefined && typeof manifest.dataOnly !== "boolean") {
                            Plugins.markFailed(slot.modelData.id, "manifest dataOnly must be a boolean");
                            return;
                        }
                        if (manifest.contributes && manifest.contributes.companions !== undefined && !dataOnly) {
                            Plugins.markFailed(slot.modelData.id, "manifest contributes.companions is data-only and requires dataOnly: true");
                            return;
                        }
                        if (dataOnly) {
                            const contributes = manifest.contributes && typeof manifest.contributes === "object" && !Array.isArray(manifest.contributes) ? manifest.contributes : null;
                            const capabilities = manifest.capabilities && typeof manifest.capabilities === "object" && !Array.isArray(manifest.capabilities) ? manifest.capabilities : null;
                            if (!Number.isInteger(manifest.pluginKit) || manifest.pluginKit < 6) {
                                Plugins.markFailed(slot.modelData.id, "manifest dataOnly requires PluginKit 6");
                                return;
                            }
                            if ((manifest.placement ?? "background") !== "background" || manifest.entrypoint !== "Main.qml"
                                    || (manifest.surfaces && Object.keys(manifest.surfaces).length > 0)
                                    || !contributes || !Array.isArray(contributes.companions)
                                    || Object.keys(contributes).some(k => k !== "companions" && k !== "companionAddons")
                                    || (contributes.companionAddons !== undefined && !Array.isArray(contributes.companionAddons))
                                    || !capabilities
                                    || (Array.isArray(capabilities.processCommands) && capabilities.processCommands.length > 0)
                                    || (Array.isArray(capabilities.networkHosts) && capabilities.networkHosts.length > 0)
                                    || (capabilities.settings && Object.keys(capabilities.settings).length > 0)
                                    || capabilities.actions !== undefined || capabilities.providers !== undefined) {
                                Plugins.markFailed(slot.modelData.id, "manifest dataOnly packages may contribute companions only, with no executable surfaces or capabilities");
                                return;
                            }
                        }
                        if (typeof manifest.version !== "string" || !/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$/.test(manifest.version)) {
                            Plugins.markFailed(slot.modelData.id, "manifest version must be semantic versioning");
                            return;
                        }
                        if (typeof manifest.entrypoint !== "string" || manifest.entrypoint.includes("..") || manifest.entrypoint.includes("\\")
                                || !/^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+\.qml$/.test(manifest.entrypoint)) {
                            Plugins.markFailed(slot.modelData.id, "manifest entrypoint is not a safe relative path");
                            return;
                        }
                        if (!Array.isArray(manifest.files) || !manifest.files.includes(manifest.entrypoint)) {
                            Plugins.markFailed(slot.modelData.id, "manifest files must list the entrypoint");
                            return;
                        }
                        const placement = typeof manifest.placement === "string" ? manifest.placement : "background";
                        if (placement !== "background" && placement !== "bar" && placement !== "dashboard" && placement !== "desktop") {
                            Plugins.markFailed(slot.modelData.id, "manifest placement must be background, bar, dashboard or desktop");
                            return;
                        }
                        // Manifest v2 surfaces: strict runtime gate
                        // mirroring scripts/validate_plugin.py, with
                        // actionable failures. Only the six known
                        // surfaces are accepted, each entrypoint must
                        // be a safe relative .qml listed in files, and
                        // redeclaring the primary placement with a
                        // different file is a conflict, not an override.
                        const knownSurfaces = ["background", "bar", "dashboard", "desktop", "launcher", "settings", "commands", "quickSetting", "panel", "dashboardTab"];
                        const safeEntrypoint = value => typeof value === "string" && !value.includes("..") && !value.includes("\\")
                            && /^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+\.qml$/.test(value);
                        const effectiveSurfaces = ({});
                        effectiveSurfaces[placement] = {
                            entrypoint: manifest.entrypoint,
                            enabled: true
                        };
                        if (manifest.surfaces !== undefined) {
                            if (!manifest.surfaces || typeof manifest.surfaces !== "object" || Array.isArray(manifest.surfaces)
                                    || Object.keys(manifest.surfaces).length === 0) {
                                Plugins.markFailed(slot.modelData.id, "manifest surfaces must be a non-empty object");
                                return;
                            }
                            for (const name of Object.keys(manifest.surfaces)) {
                                if (!knownSurfaces.includes(name)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces contains unknown surface "${name}"`);
                                    return;
                                }
                                if (["commands", "quickSetting", "panel"].includes(name) && !(Number.isInteger(manifest.pluginKit) && manifest.pluginKit >= 4)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name} is a PluginKit 4 surface and requires pluginKit 4`);
                                    return;
                                }
                                if (name === "dashboardTab" && !(Number.isInteger(manifest.pluginKit) && manifest.pluginKit >= 5)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest surfaces.dashboardTab is a PluginKit 5 surface and requires pluginKit 5");
                                    return;
                                }
                                const surface = manifest.surfaces[name];
                                if (!surface || typeof surface !== "object" || Array.isArray(surface)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name} must be an object`);
                                    return;
                                }
                                const desktopKeys = ["width", "height", "minWidth", "minHeight", "resizable", "anchor", "instances"];
                                const extra = Object.keys(surface).filter(key => key !== "entrypoint" && key !== "enabled" && key !== "size" && key !== "category" && key !== "section" && !desktopKeys.includes(key));
                                if (extra.length > 0) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name} contains unknown fields: ${extra.join(", ")}`);
                                    return;
                                }
                                // Dashboard card hints (shell#378),
                                // mirroring validate_plugin.py: size is
                                // a closed class set, category a short
                                // grouping label, both dashboard-only.
                                if ((surface.size !== undefined || surface.category !== undefined) && name !== "dashboard") {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.size/category are dashboard card hints and are only allowed on the dashboard surface`);
                                    return;
                                }
                                if (surface.size !== undefined && !["compact", "standard", "wide"].includes(surface.size)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.size must be one of compact, standard, wide`);
                                    return;
                                }
                                if (surface.category !== undefined
                                        && (typeof surface.category !== "string" || !/\S/.test(surface.category)
                                            || surface.category.length > 40
                                            || surface.category.trim().toLowerCase() === "pinned")) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.category must be a non-empty grouping label of at most 40 characters (and not the reserved "Pinned" section)`);
                                    return;
                                }
                                // Bar section hint (shell#439): the native island
                                // a bar indicator joins; bar-only, closed set.
                                if (surface.section !== undefined && name !== "bar") {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.section is a bar hint and is only allowed on the bar surface`);
                                    return;
                                }
                                if (surface.section !== undefined && !["status", "actions", "clock", "end"].includes(surface.section)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.section must be one of status, actions, clock, end`);
                                    return;
                                }
                                // Desktop widget geometry hints (PluginKit 3):
                                // default and minimum logical size, whether
                                // the person may resize it, and the default
                                // anchor. The person's saved geometry wins.
                                const desktopHints = desktopKeys.filter(key => surface[key] !== undefined);
                                if (desktopHints.length > 0 && name !== "desktop") {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.${desktopHints[0]} is a desktop widget hint and is only allowed on the desktop surface`);
                                    return;
                                }
                                for (const key of ["width", "height", "minWidth", "minHeight"]) {
                                    if (surface[key] !== undefined && (!Number.isInteger(surface[key]) || surface[key] < 80 || surface[key] > 1600)) {
                                        Plugins.markFailed(slot.modelData.id, `manifest surfaces.desktop.${key} must be an integer between 80 and 1600 (logical pixels)`);
                                        return;
                                    }
                                }
                                if (surface.resizable !== undefined && typeof surface.resizable !== "boolean") {
                                    Plugins.markFailed(slot.modelData.id, "manifest surfaces.desktop.resizable must be a boolean");
                                    return;
                                }
                                if (surface.instances !== undefined && (typeof surface.instances !== "boolean" || (surface.instances && !(Number.isInteger(manifest.pluginKit) && manifest.pluginKit >= 4)))) {
                                    Plugins.markFailed(slot.modelData.id, "manifest surfaces.desktop.instances must be a boolean and requires pluginKit 4");
                                    return;
                                }
                                if (surface.anchor !== undefined && !["top-left", "top-center", "top-right", "middle-left", "middle-center", "middle-right", "bottom-left", "bottom-center", "bottom-right"].includes(surface.anchor)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest surfaces.desktop.anchor must be one of top-left, top-center, top-right, middle-left, middle-center, middle-right, bottom-left, bottom-center, bottom-right");
                                    return;
                                }
                                if (!safeEntrypoint(surface.entrypoint)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.entrypoint is not a safe relative path`);
                                    return;
                                }
                                if (!manifest.files.includes(surface.entrypoint)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.entrypoint must be listed in files`);
                                    return;
                                }
                                if (name === placement && surface.entrypoint !== manifest.entrypoint) {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.entrypoint conflicts with the top-level entrypoint for the primary placement`);
                                    return;
                                }
                                if (surface.enabled !== undefined && typeof surface.enabled !== "boolean") {
                                    Plugins.markFailed(slot.modelData.id, `manifest surfaces.${name}.enabled must be a boolean`);
                                    return;
                                }
                                effectiveSurfaces[name] = {
                                    entrypoint: surface.entrypoint,
                                    enabled: surface.enabled !== false
                                };
                                if (name === "bar" && surface.section !== undefined)
                                    effectiveSurfaces[name].section = surface.section;
                                if (name === "desktop") {
                                    for (const key of desktopKeys) {
                                        if (surface[key] !== undefined)
                                            effectiveSurfaces[name][key] = surface[key];
                                    }
                                }
                                if (name === "dashboard") {
                                    if (surface.size !== undefined)
                                        effectiveSurfaces[name].size = surface.size;
                                    if (surface.category !== undefined)
                                        effectiveSurfaces[name].category = surface.category;
                                }
                            }
                        }
                        // Plugin translations (shell#375): optional in
                        // every schema version. Strict runtime gate
                        // mirroring scripts/validate_plugin.py — a
                        // malformed declaration fails the plugin with
                        // an actionable message instead of silently
                        // loading untranslated. Catalogs themselves are
                        // read by PluginKit Translations; a catalog
                        // that fails to load there degrades to source
                        // strings and never fails the plugin.
                        if (manifest.translations !== undefined) {
                            const translations = manifest.translations;
                            const localeTag = /^[a-z]{2,3}(_[A-Z]{2})?$/;
                            if (!translations || typeof translations !== "object" || Array.isArray(translations)) {
                                Plugins.markFailed(slot.modelData.id, "manifest translations must be an object");
                                return;
                            }
                            const extraTranslations = Object.keys(translations).filter(key => key !== "sourceLocale" && key !== "locales" && key !== "directory");
                            if (extraTranslations.length > 0) {
                                Plugins.markFailed(slot.modelData.id, `manifest translations contains unknown fields: ${extraTranslations.join(", ")}`);
                                return;
                            }
                            if (typeof translations.sourceLocale !== "string" || !localeTag.test(translations.sourceLocale)) {
                                Plugins.markFailed(slot.modelData.id, "manifest translations.sourceLocale must be a locale tag like \"en\" or \"es_AR\"");
                                return;
                            }
                            if (!Array.isArray(translations.locales) || translations.locales.length === 0
                                    || translations.locales.some(l => typeof l !== "string" || !localeTag.test(l))
                                    || new Set(translations.locales).size !== translations.locales.length) {
                                Plugins.markFailed(slot.modelData.id, "manifest translations.locales must be a non-empty list of unique locale tags like \"es\" or \"es_AR\"");
                                return;
                            }
                            const translationsDir = translations.directory === undefined ? "translations" : translations.directory;
                            if (typeof translationsDir !== "string" || translationsDir.includes("..") || translationsDir.includes("\\")
                                    || !/^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+$/.test(translationsDir)
                                    || translationsDir.endsWith("/")) {
                                Plugins.markFailed(slot.modelData.id, "manifest translations.directory is not a safe relative path");
                                return;
                            }
                            for (const locale of translations.locales) {
                                if (!manifest.files.includes(`${translationsDir}/${locale}.json`)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest translations declares locale "${locale}" but files does not list ${translationsDir}/${locale}.json`);
                                    return;
                                }
                            }
                        }
                        // Marketplace metadata (shell#379): optional
                        // in every schema version. Strict runtime
                        // gate mirroring scripts/validate_plugin.py
                        // for enabled packages — screenshots must be
                        // static image files listed in files (never
                        // QML/SVG, so a preview never executes code),
                        // compatibility bounds are ordered semver,
                        // changelog versions are unique semver, and
                        // replacedBy never names the plugin itself.
                        if (manifest.marketplace !== undefined) {
                            const marketplace = manifest.marketplace;
                            const semverRe = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$/;
                            const semverKey = value => {
                                const core = value.split("+")[0];
                                const parts = core.split("-");
                                const numbers = parts[0].split(".").map(n => parseInt(n, 10));
                                return parts.length > 1 ? numbers.concat([0], parts.slice(1).join("-").split(".").map(p => isNaN(parseInt(p, 10)) ? p : parseInt(p, 10))) : numbers.concat([1]);
                            };
                            const semverGreater = (a, b) => {
                                const ka = semverKey(a);
                                const kb = semverKey(b);
                                for (let i = 0; i < Math.max(ka.length, kb.length); i++) {
                                    const va = ka[i] === undefined ? 0 : ka[i];
                                    const vb = kb[i] === undefined ? 0 : kb[i];
                                    if (va === vb)
                                        continue;
                                    if (typeof va === "number" && typeof vb === "number")
                                        return va > vb;
                                    return typeof va === "string" && typeof vb === "number" ? true : typeof va === "number" ? false : String(va) > String(vb);
                                }
                                return false;
                            };
                            if (!marketplace || typeof marketplace !== "object" || Array.isArray(marketplace)
                                    || Object.keys(marketplace).length === 0) {
                                Plugins.markFailed(slot.modelData.id, "manifest marketplace must be a non-empty object");
                                return;
                            }
                            const extraMarketplace = Object.keys(marketplace).filter(key => key !== "screenshots" && key !== "compatibility" && key !== "changelog" && key !== "deprecation");
                            if (extraMarketplace.length > 0) {
                                Plugins.markFailed(slot.modelData.id, `manifest marketplace contains unknown fields: ${extraMarketplace.join(", ")}`);
                                return;
                            }
                            if (marketplace.screenshots !== undefined) {
                                const shots = marketplace.screenshots;
                                if (!Array.isArray(shots) || shots.length === 0 || shots.length > 6
                                        || new Set(shots.map(s => s && s.path)).size !== shots.length) {
                                    Plugins.markFailed(slot.modelData.id, "manifest marketplace.screenshots must list 1 to 6 unique screenshots");
                                    return;
                                }
                                for (const shot of shots) {
                                    if (!shot || typeof shot !== "object" || Array.isArray(shot)
                                            || Object.keys(shot).some(key => key !== "path" && key !== "alt")
                                            || typeof shot.path !== "string"
                                            || !/^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+\.(?:png|jpg|jpeg|webp)$/i.test(shot.path)) {
                                        Plugins.markFailed(slot.modelData.id, "manifest marketplace.screenshots entries must name a static image path (.png/.jpg/.jpeg/.webp) and optional alt");
                                        return;
                                    }
                                    if (!manifest.files.includes(shot.path)) {
                                        Plugins.markFailed(slot.modelData.id, `manifest marketplace screenshot "${shot.path}" must be listed in files`);
                                        return;
                                    }
                                    if (shot.alt !== undefined && (typeof shot.alt !== "string" || !/\S/.test(shot.alt) || shot.alt.length > 160)) {
                                        Plugins.markFailed(slot.modelData.id, "manifest marketplace screenshot alt must be a non-empty string of at most 160 characters");
                                        return;
                                    }
                                }
                            }
                            if (marketplace.compatibility !== undefined) {
                                const compat = marketplace.compatibility;
                                if (!compat || typeof compat !== "object" || Array.isArray(compat)
                                        || Object.keys(compat).length === 0
                                        || Object.keys(compat).some(key => key !== "minShellVersion" && key !== "maxShellVersion")
                                        || Object.keys(compat).some(key => typeof compat[key] !== "string" || !semverRe.test(compat[key]))) {
                                    Plugins.markFailed(slot.modelData.id, "manifest marketplace.compatibility must declare minShellVersion and/or maxShellVersion as semantic versions");
                                    return;
                                }
                                if (compat.minShellVersion !== undefined && compat.maxShellVersion !== undefined
                                        && semverGreater(compat.minShellVersion, compat.maxShellVersion)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest marketplace.compatibility.minShellVersion must not exceed maxShellVersion");
                                    return;
                                }
                            }
                            if (marketplace.changelog !== undefined) {
                                const log = marketplace.changelog;
                                if (!Array.isArray(log) || log.length === 0 || log.length > 20
                                        || new Set(log.map(e => e && e.version)).size !== log.length
                                        || log.some(e => !e || typeof e !== "object" || Array.isArray(e)
                                            || Object.keys(e).some(key => key !== "version" && key !== "notes")
                                            || typeof e.version !== "string" || !semverRe.test(e.version)
                                            || typeof e.notes !== "string" || !/\S/.test(e.notes) || e.notes.length > 1000)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest marketplace.changelog must list 1 to 20 unique {version, notes} entries with semantic versions");
                                    return;
                                }
                            }
                            if (marketplace.deprecation !== undefined) {
                                const deprecation = marketplace.deprecation;
                                if (!deprecation || typeof deprecation !== "object" || Array.isArray(deprecation)
                                        || Object.keys(deprecation).some(key => key !== "message" && key !== "replacedBy")
                                        || (deprecation.message !== undefined && (typeof deprecation.message !== "string" || !/\S/.test(deprecation.message) || deprecation.message.length > 280))
                                        || (deprecation.replacedBy !== undefined && (typeof deprecation.replacedBy !== "string" || !/^[a-z0-9][a-z0-9-]{0,47}$/.test(deprecation.replacedBy) || deprecation.replacedBy === slot.modelData.id))) {
                                    Plugins.markFailed(slot.modelData.id, "manifest marketplace.deprecation must name only an optional message and a replacedBy plugin id different from this plugin");
                                    return;
                                }
                            }
                        }
                        // PluginKit 8 multi-widget desktop packs: strict
                        // runtime gate mirroring scripts/validate_plugin.py.
                        if (manifest.contributes && manifest.contributes.desktopWidgets !== undefined) {
                            if (!Number.isInteger(manifest.pluginKit) || manifest.pluginKit < 8) {
                                Plugins.markFailed(slot.modelData.id, "manifest contributes.desktopWidgets needs PluginKit 8; declare \"pluginKit\": 8");
                                return;
                            }
                            const pack = manifest.contributes.desktopWidgets;
                            if (!Array.isArray(pack) || pack.length === 0 || pack.length > 8) {
                                Plugins.markFailed(slot.modelData.id, "manifest contributes.desktopWidgets must be an array of 1 to 8 objects");
                                return;
                            }
                            const widgetIdRe = /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$/;
                            const anchorNames = ["top-left", "top-center", "top-right", "middle-left", "middle-center", "middle-right", "bottom-left", "bottom-center", "bottom-right"];
                            const allowedWidgetFields = ["id", "title", "entrypoint", "description", "glyph", "width", "height", "minWidth", "minHeight", "resizable", "anchor", "instances", "defaultEnabled", "variants"];
                            const seenWidgetIds = new Set();
                            for (const widget of pack) {
                                if (!widget || typeof widget !== "object" || Array.isArray(widget)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest contributes.desktopWidgets entries must be objects");
                                    return;
                                }
                                const extraW = Object.keys(widget).filter(k => !allowedWidgetFields.includes(k));
                                if (extraW.length > 0) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets contains unknown fields: ${extraW.join(", ")}`);
                                    return;
                                }
                                if (typeof widget.id !== "string" || !widgetIdRe.test(widget.id) || seenWidgetIds.has(widget.id)) {
                                    Plugins.markFailed(slot.modelData.id, "manifest contributes.desktopWidgets entries need unique valid ids");
                                    return;
                                }
                                seenWidgetIds.add(widget.id);
                                if (typeof widget.title !== "string" || !/\S/.test(widget.title) || widget.title.length > 48) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].title must be a non-empty string of at most 48 characters`);
                                    return;
                                }
                                if (!safeEntrypoint(widget.entrypoint) || !manifest.files.includes(widget.entrypoint)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].entrypoint must be a safe relative .qml path listed in files`);
                                    return;
                                }
                                if (widget.description !== undefined && (typeof widget.description !== "string" || !/\S/.test(widget.description) || widget.description.length > 140)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].description must be a non-empty string of at most 140 characters`);
                                    return;
                                }
                                for (const dim of ["width", "height", "minWidth", "minHeight"]) {
                                    if (widget[dim] !== undefined && (!Number.isInteger(widget[dim]) || widget[dim] < 80 || widget[dim] > 1600)) {
                                        Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].${dim} must be an integer between 80 and 1600`);
                                        return;
                                    }
                                }
                                if (widget.minWidth !== undefined && widget.width !== undefined && widget.minWidth > widget.width) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].minWidth must not exceed width`);
                                    return;
                                }
                                if (widget.minHeight !== undefined && widget.height !== undefined && widget.minHeight > widget.height) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].minHeight must not exceed height`);
                                    return;
                                }
                                for (const flag of ["resizable", "instances", "defaultEnabled"]) {
                                    if (widget[flag] !== undefined && typeof widget[flag] !== "boolean") {
                                        Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].${flag} must be a boolean`);
                                        return;
                                    }
                                }
                                if (widget.anchor !== undefined && !anchorNames.includes(widget.anchor)) {
                                    Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].anchor is invalid`);
                                    return;
                                }
                                if (widget.variants !== undefined) {
                                    if (!Array.isArray(widget.variants) || widget.variants.length === 0 || widget.variants.length > 6) {
                                        Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].variants must be an array of 1 to 6 entries`);
                                        return;
                                    }
                                    const seenVariants = new Set();
                                    for (const variant of widget.variants) {
                                        if (!variant || typeof variant !== "object" || Array.isArray(variant)
                                                || Object.keys(variant).some(k => k !== "id" && k !== "label" && k !== "width" && k !== "height")
                                                || typeof variant.id !== "string" || !widgetIdRe.test(variant.id) || seenVariants.has(variant.id)
                                                || typeof variant.label !== "string" || !/\S/.test(variant.label) || variant.label.length > 48
                                                || (variant.width !== undefined && (!Number.isInteger(variant.width) || variant.width < 80 || variant.width > 1600))
                                                || (variant.height !== undefined && (!Number.isInteger(variant.height) || variant.height < 80 || variant.height > 1600))) {
                                            Plugins.markFailed(slot.modelData.id, `manifest contributes.desktopWidgets[${widget.id}].variants contains an invalid entry`);
                                            return;
                                        }
                                        seenVariants.add(variant.id);
                                    }
                                }
                            }
                        }
                        // Provider permission declarations (RFC §5b):
                        // the shared data domains the extension reads.
                        const providerDomains = ["system", "network", "spectrum", "media", "audio", "power", "weather", "time", "workspaces"];
                        const declaredProviders = manifest.capabilities ? manifest.capabilities.providers : undefined;
                        if (declaredProviders !== undefined && (!Array.isArray(declaredProviders) || declaredProviders.some(d => !providerDomains.includes(d)) || new Set(declaredProviders).size !== declaredProviders.length)) {
                            Plugins.markFailed(slot.modelData.id, `manifest capabilities.providers must list unique provider domains from: ${providerDomains.join(", ")}`);
                            return;
                        }
                        slot.placement = placement;
                        const settings = manifest.capabilities && manifest.capabilities.settings;
                        Plugins.markDataOnly(slot.modelData.id, dataOnly);
                        Plugins.markPlacement(slot.modelData.id, placement, manifest.entrypoint, settings || ({}), effectiveSurfaces);
                        Plugins.markContributes(slot.modelData.id, manifest.contributes === undefined ? null : manifest.contributes);
                        Plugins.markTranslations(slot.modelData.id, manifest.translations === undefined ? null : manifest.translations);
                        Plugins.markMarketplace(slot.modelData.id, manifest.marketplace === undefined ? null : manifest.marketplace);
                        Plugins.markDescription(slot.modelData.id, manifest.description);
                        Plugins.markSchemaVersion(slot.modelData.id, manifest.schemaVersion);
                        Plugins.markPluginKit(slot.modelData.id, manifest.pluginKit);
                        slot.entrypoint = manifest.entrypoint;
                        const background = effectiveSurfaces.background;
                        slot.backgroundEntrypoint = dataOnly ? "" : background && background.enabled !== false ? background.entrypoint : "";
                        if (dataOnly)
                            Plugins.markLoaded(slot.modelData.id, "companions");
                    } catch (e) {
                        Plugins.markFailed(slot.modelData.id, "manifest.json is not readable JSON");
                    }
                }

                onLoadFailed: Plugins.markFailed(slot.modelData.id, "manifest.json could not be read")
            }

            Loader {
                id: pluginLoader

                // Only the effective background surface loads here:
                // visible surfaces are never double-loaded by this
                // headless host, and a background surface added by a
                // v2 manifest loads even when the primary placement
                // is visible. Disabled background surfaces (and v1
                // manifests, which have one only when placement is
                // background) load nothing here.
                active: slot.backgroundEntrypoint !== ""
                source: active ? Plugins.entrypointUrl(slot.modelData.id, slot.backgroundEntrypoint) : ""
                asynchronous: true

                onStatusChanged: {
                    if (status === Loader.Loading)
                        Plugins.markLoading(slot.modelData.id);
                    else if (status === Loader.Ready)
                        Plugins.markLoaded(slot.modelData.id, "background");
                    else if (status === Loader.Error)
                        Plugins.markFailed(slot.modelData.id, Plugins.loaderError(pluginLoader.errorString, pluginLoader.source) || "entrypoint failed to load (see shell log)", "background");
                }
            }
        }
    }

    // Marketplace previews for installed-but-disabled packages
    // (shell#379): the delegate above only visits enabled plugins,
    // but a preview must never require enabling (executing) plugin
    // code first. This reader loads ONLY manifest.json as text —
    // there is deliberately no Loader here — and records the
    // normalized marketplace declaration for the Extensions pane.
    // A malformed declaration degrades to no preview; it never
    // fails a disabled plugin that is not being loaded.
    Repeater {
        model: previewStable.list

        delegate: Item {
            id: previewSlot

            required property var modelData

            FileView {
                id: previewManifestView

                readonly property string pluginDir: Plugins.payloadDir(previewSlot.modelData.id)
                path: pluginDir !== "" ? `${pluginDir}/manifest.json` : ""
                printErrors: false

                onLoaded: {
                    try {
                        const manifest = JSON.parse(previewManifestView.text());
                        if (manifest.id === previewSlot.modelData.id)
                            Plugins.markSchemaVersion(previewSlot.modelData.id, manifest.schemaVersion);
                        Plugins.markPluginKit(previewSlot.modelData.id, manifest.pluginKit);
                        // Surfaces of an installed-but-not-enabled package. The
                        // Signal instrument deck loads trusted first-party
                        // widgets without a per-widget enable, so it must
                        // know their desktop surface even though the
                        // headless host above never visits a disabled
                        // package (the deck stayed empty with the six
                        // widgets "disabled"). Only safe relative .qml
                        // entrypoints listed in `files` are recorded; the
                        // full strict gate still runs when a package is
                        // enabled.
                        if (manifest.id === previewSlot.modelData.id && manifest.schemaVersion === 3 && Array.isArray(manifest.files)) {
                            const safe = value => typeof value === "string" && !value.includes("..") && !value.includes("\\")
                                && /^(?!\/)(?!\.{1,2}(\/|$))(?!.*\/\.{1,2}(\/|$))(?!.*\/\/)[A-Za-z0-9._\/-]+\.qml$/.test(value) && manifest.files.includes(value);
                            const placement = typeof manifest.placement === "string" ? manifest.placement : "background";
                            if (safe(manifest.entrypoint) && ["background", "bar", "dashboard", "desktop"].includes(placement)) {
                                const effective = ({});
                                effective[placement] = {
                                    entrypoint: manifest.entrypoint,
                                    enabled: true
                                };
                                if (manifest.surfaces && typeof manifest.surfaces === "object" && !Array.isArray(manifest.surfaces)) {
                                    for (const name of Object.keys(manifest.surfaces)) {
                                        const surface = manifest.surfaces[name];
                                        if (["background", "bar", "dashboard", "desktop", "launcher", "settings", "commands", "quickSetting", "panel", "dashboardTab"].includes(name) && surface && typeof surface === "object" && safe(surface.entrypoint))
                                            effective[name] = Object.assign({}, surface, {
                                                enabled: surface.enabled !== false
                                            });
                                    }
                                }
                                Plugins.markPlacement(previewSlot.modelData.id, placement, manifest.entrypoint, manifest.capabilities && manifest.capabilities.settings || ({}), effective);
                                if (manifest.contributes && typeof manifest.contributes === "object" && !Array.isArray(manifest.contributes)) {
                                    const previewContributes = Object.assign({}, manifest.contributes);
                                    if (previewContributes.desktopWidgets !== undefined) {
                                        if (!Number.isInteger(manifest.pluginKit) || manifest.pluginKit < 8 || !Array.isArray(previewContributes.desktopWidgets)) {
                                            delete previewContributes.desktopWidgets;
                                        } else {
                                            previewContributes.desktopWidgets = previewContributes.desktopWidgets.filter(w => w && typeof w === "object" && safe(w.entrypoint));
                                        }
                                    }
                                    Plugins.markContributes(previewSlot.modelData.id, previewContributes);
                                } else {
                                    Plugins.markContributes(previewSlot.modelData.id, null);
                                }
                            }
                        }
                        if (manifest.id === previewSlot.modelData.id)
                            Plugins.markMarketplace(previewSlot.modelData.id, manifest.marketplace === undefined ? null : manifest.marketplace);
                    } catch (e) {
                        // Unreadable manifest: no preview, no failure.
                    }
                }
            }
        }
    }
    }

    function providerTelemetry(): var {
        const out = {};
        for (const domain of Kit.Providers.domains) {
            const cost = Kit.Providers.cost(domain);
            out[domain] = {
                leases: Kit.Providers.subscriberCount(domain),
                intervalMs: Kit.Providers.refreshIntervalMs(domain),
                samples: cost.samples,
                meanMs: Math.round(cost.meanMs * 1000) / 1000
            };
        }
        return out;
    }

    // Feeds Plugins.providerTelemetry while Control Center › Extensions
    // shows cost readouts; stopped otherwise.
    Timer {
        running: Plugins.telemetryWatchers > 0
        repeat: true
        triggeredOnStart: true
        interval: 2000
        onTriggered: Plugins.providerTelemetry = root.providerTelemetry()
    }

    IpcHandler {
        target: "plugins"

        function status(): string {
            return JSON.stringify(Plugins.status());
        }

        function reload(): void {
            Plugins.reload();
        }

        function reloadPlugin(id: string): string {
            return Plugins.reloadPlugin(id) ? "reloading" : "not reloadable (unknown, disabled, or safe mode)";
        }

        // Desktop widget edit mode: move/resize desktop extensions.
        function editDesktop(): string {
            Plugins.setDesktopEditing(true);
            return Plugins.desktopEditing ? "editing" : "not available (safe mode)";
        }

        function doneDesktop(): void {
            Plugins.setDesktopEditing(false);
        }

        function toggleEditDesktop(): string {
            Plugins.setDesktopEditing(!Plugins.desktopEditing);
            return Plugins.desktopEditing ? "editing" : "done";
        }

        // Shared provider leases and measured PluginKit-side cost per
        // sample (JSON): {domain: {leases, intervalMs, samples, meanMs}}.
        function telemetry(): string {
            return JSON.stringify(root.providerTelemetry());
        }
    }
}
