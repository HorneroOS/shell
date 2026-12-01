pragma Singleton

import "workstationinsights.js" as Model
import qs.services
import qs.utils
import Hornero
import Hornero.Internal
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Local-first, strictly opt-in Workstation Insights & Screen Time ledger.
//
// Privacy contract:
//   - Disabled by default (`enabled: false`) until explicit user consent.
//   - Tracks ONLY active application ID / class (`Compositor.activeWindowAppId`),
//     derived category, session duration, and autonomous agent run time
//     (`AssistantRun.active`).
//   - NEVER collects keystrokes, window titles/content, screenshots, browser
//     history, prompts, passwords, credentials, or cloud telemetry.
//   - 0% idle cost when disabled (every timer and IdleMonitor is gated).
Singleton {
    id: root

    readonly property string statePath: `${Paths.state}/insights/usage.json`
    readonly property string exportPath: `${Paths.state}/insights/export.json`
    readonly property string collectionDisclosure: qsTr("Workstation Insights is off by default. When enabled, it stores only active application IDs, categories, session durations, and local AI agent run time on this device in $XDG_STATE_HOME/hornero/insights/usage.json. It never collects keystrokes, window titles, screen contents, browser history, prompts, or cloud telemetry.")
    readonly property var suggestedExclusions: Model.DEFAULT_EXCLUDED_SUGGESTIONS

    property bool enabled: false
    property bool paused: false
    property bool privateSession: false
    property bool idle: false
    property bool locked: false
    property int retentionDays: Model.DEFAULT_RETENTION_DAYS
    property var excludedApps: []
    property var appLimits: ({})

    property var _ledger: Model.emptyLedger()
    property double _lastSampleMs: 0
    property string _lastAppId: ""
    property bool _dirty: false
    property var _snoozedUntilMs: ({})
    property var _overriddenToday: ({})

    signal appLimitReached(string appId, int usedSeconds, int limitSeconds)
    signal jsonExported(string path, bool ok)

    readonly property bool recordingActive: root.enabled && !root.paused && !root.privateSession && ((!root.idle && !root.locked) || AssistantRun.active)

    // Computed real views.
    readonly property int todayTotalSeconds: Model.todayTotalSeconds(root._ledger, Date.now())
    readonly property int agentActivitySeconds: Model.todayAgentActivitySeconds(root._ledger, Date.now())
    readonly property int averageDailySeconds: Model.averageDailySeconds(root._ledger, 7, Date.now())
    readonly property int deltaVsPreviousDay: Model.deltaVsPreviousDay(root._ledger, Date.now())
    readonly property var weeklyTotals: Model.weeklyTotals(root._ledger, Date.now())
    readonly property var monthlyHeatmap: Model.monthlyHeatmap(root._ledger, Date.now())
    readonly property var dayHourHeatmap: Model.dayHourHeatmap(root._ledger, Date.now())
    readonly property var peakHours: Model.peakHours(root._ledger, Date.now(), 3)
    readonly property var topApps: Model.topApps(root._ledger, 7, 10, Date.now())

    function appHistory(appId: string, daysWindow: var): var {
        const win = typeof daysWindow === "number" && daysWindow > 0 ? daysWindow : 7;
        return Model.appHistory(root._ledger, appId, win, Date.now());
    }

    function hourlyBreakdown(date: var): var {
        return Model.hourlyBreakdown(root._ledger, date);
    }

    function setEnabled(consent: bool): void {
        const next = !!consent;
        if (root.enabled === next)
            return;
        if (!next)
            root._flushDirty();
        root.enabled = next;
        root._ledger = Object.assign({}, root._ledger, { enabled: next });
        root._lastSampleMs = next ? Date.now() : 0;
        root._lastAppId = next ? Compositor.activeWindowAppId : "";
        root._persistNow();
    }

    function pause(): void {
        root.paused = true;
        root._lastSampleMs = 0;
        root._flushDirty();
    }

    function resume(): void {
        root.paused = false;
        if (root.enabled)
            root._lastSampleMs = Date.now();
    }

    function setPrivateSession(active: bool): void {
        root.privateSession = !!active;
        root._lastSampleMs = root.privateSession ? 0 : (root.enabled ? Date.now() : 0);
        if (root.privateSession)
            root._flushDirty();
    }

    function setLocked(isLocked: bool): void {
        root.locked = !!isLocked;
        root._lastSampleMs = root.locked ? 0 : (root.enabled ? Date.now() : 0);
        if (root.locked)
            root._flushDirty();
    }

    function setRetentionDays(days: int): void {
        const clamped = Model.clampRetention(days);
        root.retentionDays = clamped;
        root._ledger = Model.pruneRetention(root._ledger, clamped, Date.now());
        root._persistNow();
    }

    function setExcludedApps(apps: var): void {
        const clean = [];
        const seen = ({});
        if (Array.isArray(apps)) {
            for (let i = 0; i < apps.length; i++) {
                const norm = Model.normalizeAppId(String(apps[i] || ""));
                if (norm && !seen[norm]) {
                    seen[norm] = true;
                    clean.push(norm);
                }
            }
        }
        root.excludedApps = clean;
        root._ledger = Object.assign({}, root._ledger, { excludedApps: clean });
        root._persistNow();
    }

    function excludeApp(appId: string): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm || root.excludedApps.indexOf(norm) >= 0)
            return;
        root.setExcludedApps(root.excludedApps.concat([norm]));
    }

    function includeApp(appId: string): void {
        const norm = Model.normalizeAppId(appId);
        root.setExcludedApps(root.excludedApps.filter(a => a !== norm));
    }

    function exportJson(): string {
        return Model.exportJson(root._ledger);
    }

    function exportJsonToFile(): string {
        const json = root.exportJson();
        if (!exportProc.running) {
            exportProc.begin(json);
        } else {
            exportProc.pendingPayload = json;
            exportProc.pending = true;
        }
        return root.exportPath;
    }

    function deleteAppHistory(appId: string): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm)
            return;
        root._ledger = Model.deleteAppHistory(root._ledger, norm);
        root._persistNow();
    }

    function deleteDay(dateKeyStr: string): void {
        root._ledger = Model.deleteDay(root._ledger, dateKeyStr);
        root._persistNow();
    }

    function setAppLimit(appId: string, minutes: int): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm)
            return;
        root._ledger = Model.setAppLimit(root._ledger, norm, minutes);
        root.appLimits = root._ledger.appLimits || ({});
        root._persistNow();
    }

    function removeAppLimit(appId: string): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm)
            return;
        root._ledger = Model.removeAppLimit(root._ledger, norm);
        root.appLimits = root._ledger.appLimits || ({});
        root._persistNow();
    }

    function snoozeAppLimit(appId: string, minutes: int): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm)
            return;
        const mins = Math.max(1, Math.min(240, Math.round(Number(minutes) || 15)));
        const next = Object.assign({}, root._snoozedUntilMs);
        next[norm] = Date.now() + mins * 60000;
        root._snoozedUntilMs = next;
    }

    function overrideToday(appId: string): void {
        const norm = Model.normalizeAppId(appId);
        if (!norm)
            return;
        const key = Model.dateKey(Date.now()) + "|" + norm;
        const next = Object.assign({}, root._overriddenToday);
        next[key] = true;
        root._overriddenToday = next;
    }

    function todayAppSeconds(appId: string): int {
        return Model.todayAppSeconds(root._ledger, appId, Date.now());
    }

    function purgeAllData(): void {
        root._ledger = Model.purgeAllData(root._ledger);
        root.appLimits = root._ledger.appLimits || ({});
        root._dirty = false;
        root._lastSampleMs = 0;
        root._snoozedUntilMs = ({});
        root._overriddenToday = ({});
        if (root.enabled) {
            purgeProc.pendingAfterWrite = false;
            root._persistNow();
        } else {
            writeProc.pending = false;
            if (writeProc.running)
                purgeProc.pendingAfterWrite = true;
            else
                purgeProc.running = true;
        }
    }

    function _captureTick(appOverride: string): void {
        if (!root.recordingActive)
            return;
        const now = Date.now();
        if (root._lastSampleMs <= 0) {
            root._lastSampleMs = now;
            root._lastAppId = appOverride || Compositor.activeWindowAppId || "";
            return;
        }
        const deltaSec = Math.min(30, Math.max(0, Math.round((now - root._lastSampleMs) / 1000)));
        root._lastSampleMs = now;
        const appId = appOverride || root._lastAppId || Compositor.activeWindowAppId || "";
        root._lastAppId = Compositor.activeWindowAppId || "";
        if (deltaSec <= 0)
            return;
        const res = Model.recordSample(root._ledger, {
            enabled: root.enabled,
            paused: root.paused,
            privateSession: root.privateSession,
            idle: root.idle,
            locked: root.locked,
            appId: appId,
            deltaSeconds: deltaSec,
            agentActive: AssistantRun.active,
            nowMs: now,
            excludedApps: root.excludedApps
        });
        if (res.recorded) {
            root._ledger = res.ledger;
            root._dirty = true;
            if (!persistTimer.running)
                persistTimer.restart();

            const normApp = Model.normalizeAppId(appId);
            const limitMin = normApp ? Number(root.appLimits[normApp] || 0) : 0;
            if (limitMin > 0 && !root.idle && !root.locked) {
                const todayKey = Model.dateKey(now);
                const overrideKey = todayKey + "|" + normApp;
                const snoozeUntil = Number(root._snoozedUntilMs[normApp] || 0);
                const usedSec = Model.todayAppSeconds(root._ledger, normApp, now);
                const limitSec = limitMin * 60;
                if (!root._overriddenToday[overrideKey] && now >= snoozeUntil && usedSec >= limitSec) {
                    // Non-destructive nudge + 15-minute auto-snooze to avoid 5s spam.
                    root.snoozeAppLimit(normApp, 15);
                    root.appLimitReached(normApp, usedSec, limitSec);
                    Toaster.toast(qsTr("Daily limit reached"), qsTr("%1 reached its %2 min daily limit.").arg(normApp).arg(limitMin), "clock", Toast.Warning);
                }
            }
        }
    }

    function _flushDirty(): void {
        if (root._dirty)
            root._persistNow();
    }

    function _persistNow(): void {
        persistTimer.stop();
        root._dirty = false;
        const json = JSON.stringify(root._ledger, null, 2);
        if (!writeProc.running)
            writeProc.begin(json);
        else
            writeProc.pending = true;
    }

    Component.onCompleted: {
        ledgerFile.reload();
    }

    Connections {
        target: Compositor
        enabled: root.enabled && !root.paused && !root.privateSession

        function onActiveWindowAppIdChanged(): void {
            root._captureTick(root._lastAppId);
            root._lastAppId = Compositor.activeWindowAppId || "";
        }
    }

    LogindManager {
        onLockRequested: root.setLocked(true)
        onUnlockRequested: root.setLocked(false)
        onAboutToSleep: root.setLocked(true)
        onResumed: root.setLocked(false)
    }

    IdleMonitor {
        enabled: root.enabled && !root.paused && !root.privateSession
        timeout: 120
        respectInhibitors: false
        onIsIdleChanged: {
            if (isIdle) {
                root._captureTick(root._lastAppId);
                root.idle = true;
                root._lastSampleMs = 0;
                root._flushDirty();
            } else {
                root.idle = false;
                root._lastSampleMs = Date.now();
                root._lastAppId = Compositor.activeWindowAppId || "";
            }
        }
    }

    // 5s active sampling timer; strictly stopped whenever disabled, paused,
    // private, or idle+locked (0% idle cost when disabled).
    Timer {
        id: sampleTimer

        interval: 5000
        repeat: true
        running: root.recordingActive
        onTriggered: root._captureTick("")
    }

    Timer {
        id: persistTimer

        interval: 30000
        repeat: false
        onTriggered: root._flushDirty()
    }

    FileView {
        id: ledgerFile

        // Optional ledger: missing on fresh profile is normal, onLoadFailed handles it.
        printErrors: false
        path: root.statePath
        watchChanges: false
        onLoaded: {
            const loaded = Model.parseLedger(text());
            root._ledger = Model.pruneRetention(loaded, loaded.retentionDays, Date.now());
            root.enabled = root._ledger.enabled === true;
            root.retentionDays = root._ledger.retentionDays;
            root.excludedApps = root._ledger.excludedApps;
            root.appLimits = root._ledger.appLimits || ({});
            if (root.enabled)
                root._lastSampleMs = Date.now();
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[insights] could not read ${root.statePath}: ${FileViewError.toString(err)}`);
        }
    }

    Process {
        id: writeProc

        property string sending: ""
        property bool pending: false

        function begin(jsonText: string): void {
            writeProc.sending = jsonText;
            writeProc.command = [
                "sh", "-c",
                'set -e; dir="$(dirname "$1")"; mkdir -p "$dir"; chmod 700 "$dir" 2>/dev/null || true; tmp="$(mktemp "$dir/.usage.XXXXXX")"; chmod 600 "$tmp"; cat > "$tmp"; mv -f "$tmp" "$1"',
                "--",
                root.statePath
            ];
            writeProc.stdinEnabled = true;
            writeProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            writeProc.write(writeProc.sending);
            writeProc.sending = "";
            writeProc.stdinEnabled = false;
        }
        onExited: {
            if (writeProc.pending) {
                writeProc.pending = false;
                writeProc.begin(JSON.stringify(root._ledger, null, 2));
            } else if (purgeProc.pendingAfterWrite) {
                purgeProc.pendingAfterWrite = false;
                if (!root.enabled)
                    purgeProc.running = true;
            }
        }
    }

    Process {
        id: exportProc

        property string sending: ""
        property string pendingPayload: ""
        property bool pending: false

        function begin(jsonText: string): void {
            exportProc.sending = jsonText;
            exportProc.command = [
                "sh", "-c",
                'set -e; dir="$(dirname "$1")"; mkdir -p "$dir"; chmod 700 "$dir" 2>/dev/null || true; tmp="$(mktemp "$dir/.export.XXXXXX")"; chmod 600 "$tmp"; cat > "$tmp"; mv -f "$tmp" "$1"',
                "--",
                root.exportPath
            ];
            exportProc.stdinEnabled = true;
            exportProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            exportProc.write(exportProc.sending);
            exportProc.sending = "";
            exportProc.stdinEnabled = false;
        }
        onExited: exitCode => {
            const ok = exitCode === 0;
            root.jsonExported(root.exportPath, ok);
            if (ok)
                Toaster.toast(qsTr("Insights exported"), qsTr("Saved local JSON report to %1").arg(root.exportPath), "file-text", Toast.Success);
            else
                Toaster.toast(qsTr("Insights export failed"), qsTr("Could not write %1").arg(root.exportPath), "alert-circle", Toast.Warning);

            if (exportProc.pending) {
                exportProc.pending = false;
                const next = exportProc.pendingPayload;
                exportProc.pendingPayload = "";
                exportProc.begin(next);
            }
        }
    }

    Process {
        id: purgeProc

        property bool pendingAfterWrite: false

        command: ["rm", "-f", root.statePath]
    }
}
