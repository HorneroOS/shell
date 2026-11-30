pragma Singleton

import "workstationinsights.js" as Model
import qs.services
import qs.utils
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
    readonly property string collectionDisclosure: qsTr("Workstation Insights is off by default. When enabled, it stores only active application IDs, categories, session durations, and local AI agent run time on this device in $XDG_STATE_HOME/hornero/insights/usage.json. It never collects keystrokes, window titles, screen contents, browser history, prompts, or cloud telemetry.")

    property bool enabled: false
    property bool paused: false
    property bool privateSession: false
    property bool idle: false
    property bool locked: false
    property int retentionDays: Model.DEFAULT_RETENTION_DAYS
    property var excludedApps: []

    property var _ledger: Model.emptyLedger()
    property double _lastSampleMs: 0
    property string _lastAppId: ""
    property bool _dirty: false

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

    function purgeAllData(): void {
        root._ledger = Model.purgeAllData(root._ledger);
        root._dirty = false;
        root._lastSampleMs = 0;
        purgeProc.running = true;
        if (root.enabled)
            root._persistNow();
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
        }
    }

    function _flushDirty(): void {
        if (root._dirty)
            root._persistNow();
    }

    function _persistNow(): void {
        persistTimer.stop();
        root._dirty = false;
        writeProc.payload = JSON.stringify(root._ledger, null, 2);
        if (!writeProc.running)
            writeProc.running = true;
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

        path: root.statePath
        watchChanges: false
        onLoaded: {
            const loaded = Model.parseLedger(text());
            root._ledger = Model.pruneRetention(loaded, loaded.retentionDays, Date.now());
            root.enabled = root._ledger.enabled === true;
            root.retentionDays = root._ledger.retentionDays;
            root.excludedApps = root._ledger.excludedApps;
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

        property string payload: ""
        property bool pending: false

        command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_INSIGHTS_PATH")"; tmp="$HORNERO_INSIGHTS_PATH.tmp.$$"; printf "%s" "$HORNERO_INSIGHTS_BODY" > "$tmp"; mv -f "$tmp" "$HORNERO_INSIGHTS_PATH"']
        environment: ({
                "HORNERO_INSIGHTS_PATH": root.statePath,
                "HORNERO_INSIGHTS_BODY": writeProc.payload
            })
        onExited: {
            if (writeProc.pending) {
                writeProc.pending = false;
                writeProc.payload = JSON.stringify(root._ledger, null, 2);
                writeProc.running = true;
            }
        }
    }

    Process {
        id: purgeProc

        command: ["rm", "-f", root.statePath]
    }
}
