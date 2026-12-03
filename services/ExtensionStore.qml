pragma Singleton

import "extensionstore.js" as Store
import qs.config
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

// Extension store (competitive gap #4): the official catalogue and the
// lifecycle verbs Control Center › Extensions runs. horneroctl stays the
// single writer of plugin state; this service only runs its documented
// JSON verbs (hornero docs/PLUGIN_LIFECYCLE_JSON.md) asynchronously, one
// at a time, and keeps what the pane needs to show: the running verb with
// elapsed seconds, and the last result or error per extension id.
//
// Consent lives in the pane (a two-step guard per verb, the Control
// Center apply policy for commands without an inverse); run() is only
// called from the confirming click. Nothing here loads plugin code.
Singleton {
    id: root

    property var catalogue: []
    property string catalogueRevision: ""
    property string catalogueSource: ""
    property bool catalogueOffline: false
    property string catalogueError: ""
    property string catalogueErrorCode: ""
    property bool catalogueLoaded: false
    readonly property bool catalogueLoading: catalogueProc.running

    // Canonical ExtensionComposition policy (`horneroctl --json plugin composition`).
    property string compositionEdition: ""
    property string compositionEditionSource: ""
    property bool compositionGraphical: true
    property string compositionBaseProfile: ""
    property var compositionEditionProfiles: []
    property var compositionOptionalCapabilities: []
    property var compositionProfiles: []
    property var compositionPlugins: []
    property string compositionSource: ""
    property string compositionError: ""
    property string compositionErrorCode: ""
    property bool compositionLoaded: false
    readonly property bool compositionLoading: compositionProc.running

    // Running verb: {verb, id, name, startedAtMs} or null.
    property var job: null
    property int jobSeconds: 0
    readonly property bool busy: job !== null
    // Sequential batch update state (used by "Update all" and background
    // auto-update; still runs strictly one horneroctl process at a time).
    property var _batchQueue: []
    property string _batchRevision: ""
    property int batchTotal: 0
    property int batchDone: 0
    property int _batchUpdated: 0
    property int _batchFailed: 0
    property bool batchAuto: false
    property string lastBatchSummary: ""
    property bool _autoCheckPending: false
    property var _autoAttempted: ({})
    // Last outcome per id: {verb, ok, message, code, guidance, atMs}.
    property var outcomes: ({})

    readonly property var updatable: Store.updatableEntries(root.catalogue, Plugins.entries)
    readonly property int updatableCount: root.updatable.length

    signal finished(string verb, string pluginId, bool ok)
    signal batchFinished(int updated, int failed, bool autoTriggered)

    // Language of the store's own lines (consent, guidance, progress) and
    // of the catalogue's bilingual permission text: the shell UI language
    // unless plugins.storeLanguage forces one.
    readonly property bool spanish: Config.plugins.storeLanguage === "es" || (Config.plugins.storeLanguage === "auto" && Language.active.toLowerCase().startsWith("es"))

    function isSpanish(): bool {
        return root.spanish;
    }

    function entry(pluginId: string): var {
        return root.catalogue.find(e => e.id === pluginId) ?? null;
    }

    function compositionEntry(pluginId: string): var {
        return root.compositionPlugins.find(e => e.id === pluginId) ?? null;
    }

    function compositionPluginsForProfile(profileId: string): var {
        return root.compositionPlugins.filter(e => e.profile === profileId);
    }

    function compositionPluginsForWelcomeBundle(bundle: string): var {
        return root.compositionPlugins.filter(e => e.welcome_bundle === bundle);
    }

    function compositionPluginsForMode(mode: string): var {
        return root.compositionPlugins.filter(e => Array.isArray(e.mode_affinity) && e.mode_affinity.includes(mode));
    }

    function outcome(pluginId: string): var {
        return root.outcomes[pluginId] ?? null;
    }

    function clearOutcome(pluginId: string): void {
        if (!(pluginId in root.outcomes))
            return;
        const next = Object.assign({}, root.outcomes);
        delete next[pluginId];
        root.outcomes = next;
    }

    function refreshCatalogue(): void {
        if (!catalogueProc.running) {
            root.catalogueError = "";
            root.catalogueErrorCode = "";
            catalogueProc.running = true;
        }
        root.refreshComposition();
    }

    function refreshComposition(): void {
        if (compositionProc.running)
            return;
        root.compositionError = "";
        root.compositionErrorCode = "";
        compositionProc.running = true;
    }

    // Single job launcher: every horneroctl lifecycle verb runs through here,
    // strictly one process at a time.
    function _launchJob(verb: string, pluginId: string, name: string, argv: var): void {
        root.clearOutcome(pluginId);
        root.job = {
            verb: verb,
            id: pluginId,
            name: name || pluginId,
            startedAtMs: Date.now()
        };
        root.jobSeconds = 0;
        jobProc.command = argv;
        jobProc.running = true;
    }

    // Run one guarded verb. Returns false (and runs nothing) while another
    // verb is in flight or when the verb/id is not one horneroctl accepts.
    function run(verb: string, pluginId: string, name: string): bool {
        if (root.busy)
            return false;
        const needsRevision = verb === "install" || verb === "update";
        if (needsRevision && root.catalogueRevision.length === 0)
            return false;
        const argv = Store.commandFor(verb, pluginId, needsRevision ? root.catalogueRevision : "");
        if (argv.length === 0)
            return false;
        root._clearBatchState();
        root._launchJob(verb, pluginId, name, argv);
        return true;
    }

    // Sequentially update a list of official catalogue entries, one verb at a
    // time, pinned to the currently loaded catalogue revision.
    function runUpdateAll(entries: var, isAuto: bool): bool {
        if (root.busy || root.catalogueRevision.length === 0)
            return false;
        const list = Store.asArray(entries).filter(e => e && typeof e.id === "string" && e.id.length > 0);
        if (list.length === 0)
            return false;
        const rev = root.catalogueRevision;
        const queue = [];
        for (const item of list) {
            if (isAuto && root._autoAttempted[item.id] === rev)
                continue;
            const argv = Store.commandFor("update", item.id, rev);
            if (argv.length === 0)
                continue;
            queue.push({
                id: item.id,
                name: String(item.name || item.id)
            });
        }
        if (queue.length === 0)
            return false;
        root._batchQueue = queue;
        root._batchRevision = rev;
        root.batchTotal = queue.length;
        root.batchDone = 0;
        root._batchUpdated = 0;
        root._batchFailed = 0;
        root.batchAuto = !!isAuto;
        root._startNextBatchItem();
        return true;
    }

    function _clearBatchState(): void {
        root._batchQueue = [];
        root._batchRevision = "";
        root.batchTotal = 0;
        root.batchDone = 0;
        root._batchUpdated = 0;
        root._batchFailed = 0;
        root.batchAuto = false;
    }

    function _startNextBatchItem(): void {
        if (root._batchQueue.length === 0)
            return;
        const item = root._batchQueue[0];
        root._batchQueue = root._batchQueue.slice(1);
        const argv = Store.commandFor("update", item.id, root._batchRevision);
        if (argv.length === 0) {
            root.batchDone += 1;
            root._batchFailed += 1;
            if (root._batchQueue.length > 0)
                root._startNextBatchItem();
            else
                root._finishBatch();
            return;
        }
        if (root.batchAuto) {
            const nextAttempted = Object.assign({}, root._autoAttempted);
            nextAttempted[item.id] = root._batchRevision;
            root._autoAttempted = nextAttempted;
        }
        root._launchJob("update", item.id, item.name, argv);
    }

    function _finishBatch(): void {
        const updated = root._batchUpdated;
        const failed = root._batchFailed;
        const wasAuto = root.batchAuto;
        root._clearBatchState();
        if (updated > 0 && failed === 0) {
            root.lastBatchSummary = wasAuto
                ? (root.isSpanish()
                    ? (updated === 1 ? "Se actualizó automáticamente 1 extensión oficial." : `Se actualizaron automáticamente ${updated} extensiones oficiales.`)
                    : (updated === 1 ? "Automatically updated 1 official extension." : `Automatically updated ${updated} official extensions.`))
                : (root.isSpanish()
                    ? (updated === 1 ? "Se actualizó 1 extensión oficial." : `Se actualizaron ${updated} extensiones oficiales.`)
                    : (updated === 1 ? "Updated 1 official extension." : `Updated ${updated} official extensions.`));
            Toaster.toast(
                qsTr("Extensions updated"),
                root.lastBatchSummary,
                "puzzle"
            );
        } else if (updated > 0 && failed > 0) {
            root.lastBatchSummary = root.isSpanish()
                ? `Se actualizaron ${updated} extensiones; ${failed} fallaron.`
                : `Updated ${updated} extensions; ${failed} failed.`;
        } else if (failed > 0 && !wasAuto) {
            root.lastBatchSummary = root.isSpanish()
                ? `No se pudieron actualizar ${failed} extensiones.`
                : `Could not update ${failed} extension(s).`;
        }
        Plugins.reload();
        root.refreshCatalogue();
        root.batchFinished(updated, failed, wasAuto);
    }

    function _maybeRunAutoUpdate(): void {
        if (!Config.plugins.storeAutoUpdate || Plugins.safeMode || root.busy)
            return;
        if (root.catalogueOffline || root.catalogueRevision.length === 0)
            return;
        const candidates = Store.updatableEntries(root.catalogue, Plugins.entries);
        if (candidates.length > 0)
            root.runUpdateAll(candidates, true);
    }

    function triggerAutoUpdateCheck(): void {
        if (!Config.loaded || !Config.plugins.storeAutoUpdate || Plugins.safeMode || root.busy)
            return;
        root._autoCheckPending = true;
        if (!catalogueProc.running)
            root.refreshCatalogue();
    }

    function progressText(): string {
        if (!root.job)
            return "";
        const idx = root.batchTotal > 1 ? Math.min(root.batchTotal, root.batchDone + 1) : 0;
        return Store.progressText(root.job.verb, root.job.name, root.jobSeconds, root.isSpanish(), idx, root.batchTotal);
    }

    function _record(verb: string, pluginId: string, env: var): void {
        const next = Object.assign({}, root.outcomes);
        next[pluginId] = {
            verb: verb,
            ok: env.ok,
            message: env.message,
            code: env.code,
            guidance: env.ok ? "" : Store.guidance(env.code, root.isSpanish()),
            data: env.data,
            atMs: Date.now()
        };
        root.outcomes = next;
    }

    Process {
        id: catalogueProc

        command: ["horneroctl", "--json", "plugin", "catalog"]
        stdout: StdioCollector {
            id: catalogueOut
        }
        onExited: (exitCode, exitStatus) => {
            const env = Store.parseEnvelope(catalogueOut.text, exitCode);
            const autoPending = root._autoCheckPending;
            root._autoCheckPending = false;
            if (env.ok) {
                try {
                    root.catalogue = JSON.parse(env.data.plugins || "[]");
                } catch (e) {
                    root.catalogue = [];
                }
                root.catalogueRevision = String(env.data.revision || "");
                root.catalogueSource = String(env.data.source || "");
                root.catalogueOffline = env.data.offline === true || env.data.offline === "true";
                root.catalogueLoaded = true;
                if (autoPending)
                    root._maybeRunAutoUpdate();
            } else {
                root.catalogueRevision = "";
                root.catalogueSource = "";
                root.catalogueOffline = false;
                root.catalogueErrorCode = env.code;
                root.catalogueError = env.message || qsTr("Catalogue unavailable (network or horneroctl).");
            }
        }
    }

    Process {
        id: compositionProc

        command: ["horneroctl", "--json", "plugin", "composition"]
        stdout: StdioCollector {
            id: compositionOut
        }
        onExited: (exitCode, exitStatus) => {
            const parsed = Store.parseComposition(compositionOut.text, exitCode);
            if (parsed.ok) {
                root.compositionEdition = parsed.edition;
                root.compositionEditionSource = parsed.editionSource;
                root.compositionGraphical = parsed.graphical;
                root.compositionBaseProfile = parsed.baseProfile;
                root.compositionEditionProfiles = parsed.editionProfiles;
                root.compositionOptionalCapabilities = parsed.optionalCapabilities;
                root.compositionProfiles = parsed.profiles;
                root.compositionPlugins = parsed.plugins;
                root.compositionSource = parsed.source;
                root.compositionLoaded = true;
            } else {
                root.compositionErrorCode = parsed.code;
                root.compositionError = parsed.message || qsTr("Extension composition unavailable.");
            }
        }
    }

    Process {
        id: jobProc

        stdout: StdioCollector {
            id: jobOut
        }
        onExited: (exitCode, exitStatus) => {
            const job = root.job;
            const env = Store.parseEnvelope(jobOut.text, exitCode);
            root.job = null;
            if (!job)
                return;
            root._record(job.verb, job.id, env);
            root.finished(job.verb, job.id, env.ok);
            if (root.batchTotal > 0) {
                root.batchDone += 1;
                if (env.ok)
                    root._batchUpdated += 1;
                else
                    root._batchFailed += 1;
                if (root._batchQueue.length > 0) {
                    root._startNextBatchItem();
                    return;
                }
                root._finishBatch();
                return;
            }
            // Re-read state from its owners: the shell's plugin host,
            // composition state, and the catalogue.
            Plugins.reload();
            if (["install", "update", "rollback", "remove"].includes(job.verb))
                root.refreshCatalogue();
            else
                root.refreshComposition();
        }
    }

    Timer {
        running: root.busy
        repeat: true
        interval: 1000
        onTriggered: root.jobSeconds = root.job ? Math.floor((Date.now() - root.job.startedAtMs) / 1000) : 0
    }

    // Background auto-update check: runs once 45 s after session start (zero
    // startup impact) and then every 6 hours while storeAutoUpdate is enabled.
    Timer {
        id: autoUpdateStartTimer

        running: Config.loaded && Config.plugins.storeAutoUpdate && !Plugins.safeMode
        repeat: false
        interval: 45000
        onTriggered: root.triggerAutoUpdateCheck()
    }

    Timer {
        id: autoUpdatePeriodicTimer

        running: Config.loaded && Config.plugins.storeAutoUpdate && !Plugins.safeMode
        repeat: true
        interval: 21600000
        onTriggered: root.triggerAutoUpdateCheck()
    }
}
