pragma Singleton
pragma ComponentBehavior: Bound

import qs.services
import Quickshell
import Quickshell.Io
import QtQuick

// Solar/Circadian Night Light service (DSP-02): wraps
// `horneroctl appearance night-mode ... --json` with zero idle polling.
// Refreshes only on startup, after action completion, or on a single
// one-shot boundary timer when a schedule is enforced or overridden.
Singleton {
    id: root

    property bool active: false
    property string available: ""
    property string backend: ""
    property int temperature: 4000
    property int targetTemperature: 4000
    property int dayTemperature: 6500
    property int nightTemperature: 4000
    property string mode: "manual" // "manual" | "fixed" | "solar"
    property string schedule: ""
    property bool scheduleEnforced: false
    property bool hasCoords: false
    property real lat: 0
    property real lon: 0
    property string sunriseStr: ""
    property string sunsetStr: ""
    property string solarPhase: "none"
    property string polarState: "none"
    property bool manualOverride: false
    property string overrideMode: "none"
    property double overrideUntilMs: 0
    readonly property bool studioWarning: Experience.studio && active

    property bool ready: false
    property bool busy: actionProc.running
    property string statusMessage: ""
    property string actionMessage: ""
    property string lastError: ""
    property double nextBoundaryMs: 0

    property var _queuedJob: null
    property var _runningJob: null

    signal statusUpdated
    signal actionCompleted(bool ok, string message, var undo)

    function _clampKelvin(k: int): int {
        return Math.max(1000, Math.min(6500, Math.round(k)));
    }

    function _parseHhMmToNextMs(hhmm: string, nowMs: double): double {
        const parts = String(hhmm ?? "").split(":");
        if (parts.length !== 2)
            return 0;
        const h = parseInt(parts[0], 10);
        const m = parseInt(parts[1], 10);
        if (isNaN(h) || isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59)
            return 0;
        const d = new Date(nowMs);
        d.setHours(h, m, 0, 0);
        let candidate = d.getTime();
        if (candidate <= nowMs)
            candidate += 24 * 60 * 60 * 1000;
        return candidate;
    }

    function _computeNextBoundaryMs(nowMs: double): double {
        if (!root.scheduleEnforced || root.mode === "manual")
            return 0;
        const candidates = [];
        if (root.mode === "fixed" && root.schedule.indexOf("-") !== -1) {
            const win = root.schedule.split("-");
            if (win.length === 2) {
                const onMs = root._parseHhMmToNextMs(win[0], nowMs);
                const offMs = root._parseHhMmToNextMs(win[1], nowMs);
                if (onMs > nowMs)
                    candidates.push(onMs);
                if (offMs > nowMs)
                    candidates.push(offMs);
            }
        } else if (root.mode === "solar" && root.polarState === "normal") {
            const riseMs = root._parseHhMmToNextMs(root.sunriseStr, nowMs);
            const setMs = root._parseHhMmToNextMs(root.sunsetStr, nowMs);
            if (riseMs > nowMs)
                candidates.push(riseMs);
            if (setMs > nowMs)
                candidates.push(setMs);
        }
        if (candidates.length === 0)
            return 0;
        return Math.min(...candidates);
    }

    function _scheduleBoundaryTimer(): void {
        const nowMs = Date.now();
        root.nextBoundaryMs = root._computeNextBoundaryMs(nowMs);
        const hasOverrideFuture = root.overrideUntilMs > nowMs;
        const hasBoundaryFuture = root.nextBoundaryMs > nowMs;
        if (!root.scheduleEnforced || (!hasOverrideFuture && !hasBoundaryFuture)) {
            boundaryTimer.stop();
            return;
        }
        let targetMs = Infinity;
        if (hasOverrideFuture)
            targetMs = Math.min(targetMs, root.overrideUntilMs);
        if (hasBoundaryFuture)
            targetMs = Math.min(targetMs, root.nextBoundaryMs);
        if (!isFinite(targetMs)) {
            boundaryTimer.stop();
            return;
        }
        // Wait 1.5s past the boundary so systemd user timers finish applying.
        const delayMs = Math.min(2147483647, Math.max(1000, Math.round(targetMs + 1500 - nowMs)));
        boundaryTimer.interval = delayMs;
        boundaryTimer.restart();
    }

    function applyStatusPayload(payload: var): void {
        if (!payload || typeof payload !== "object")
            return;
        const d = payload.data ?? {};
        root.active = (d.active ?? "false") === "true";
        root.backend = String(d.backend ?? "");
        root.temperature = parseInt(d.temperature ?? "4000", 10) || 4000;
        root.targetTemperature = parseInt(d.targetTemperature ?? d.temperature ?? "4000", 10) || root.temperature;
        root.dayTemperature = parseInt(d.dayTemperature ?? "6500", 10) || 6500;
        root.nightTemperature = parseInt(d.nightTemperature ?? d.temperature ?? "4000", 10) || root.temperature;
        root.mode = String(d.scheduleMode ?? "manual");
        root.schedule = String(d.schedule ?? "");
        root.scheduleEnforced = (d.scheduleEnforced ?? "false") === "true";
        root.hasCoords = (d.hasCoords ?? "false") === "true";
        const parsedLat = parseFloat(d.lat ?? "");
        const parsedLon = parseFloat(d.lon ?? "");
        root.lat = root.hasCoords && !isNaN(parsedLat) ? parsedLat : 0;
        root.lon = root.hasCoords && !isNaN(parsedLon) ? parsedLon : 0;
        root.sunriseStr = String(d.sunrise ?? "");
        root.sunsetStr = String(d.sunset ?? "");
        root.solarPhase = String(d.solarPhase ?? "none");
        root.polarState = String(d.polarState ?? "none");
        root.manualOverride = (d.overrideActive ?? "false") === "true";
        root.overrideMode = String(d.overrideMode ?? "none");
        const parsedUntil = Number(d.overrideUntilMs ?? "0");
        root.overrideUntilMs = !isNaN(parsedUntil) && parsedUntil > 0 ? parsedUntil : 0;
        root.statusMessage = payload.message ? String(payload.message) : "";
        root.lastError = payload.ok === false ? root.statusMessage : "";
        root.ready = true;
        root._scheduleBoundaryTimer();
        root.statusUpdated();
    }

    function applyBackendsPayload(payload: var): void {
        if (!payload || typeof payload !== "object")
            return;
        root.available = String((payload.data ?? {}).available ?? "");
    }

    function refresh(): void {
        if (!statusProc.running)
            statusProc.running = true;
        if (!backendsProc.running)
            backendsProc.running = true;
    }

    function _enqueue(cmd: var, undo: var): void {
        const job = {
            "cmd": cmd,
            "undo": undo ?? null
        };
        if (actionProc.running) {
            root._queuedJob = job;
            return;
        }
        root._runningJob = job;
        actionProc.command = cmd;
        actionProc.running = true;
    }

    function toggle(): void {
        root._enqueue(["horneroctl", "appearance", "night-mode", "toggle", "--yes", "--json"], null);
    }

    function setActive(on: bool): void {
        root._enqueue(["horneroctl", "appearance", "night-mode", on ? "on" : "off", "--yes", "--json"], null);
    }

    function setTemperature(k: int): void {
        const kelvin = root._clampKelvin(k);
        root._enqueue(["horneroctl", "appearance", "night-mode", "set", "--temperature", String(kelvin), "--yes", "--json"], null);
    }

    function setDayNightTemperatures(dayTemp: int, nightTemp: int): void {
        const dK = root._clampKelvin(dayTemp);
        const nK = root._clampKelvin(nightTemp);
        root._enqueue(["horneroctl", "appearance", "night-mode", "set", "--day-temp", String(dK), "--night-temp", String(nK), "--yes", "--json"], null);
    }

    function setFixedSchedule(from: string, to: string): void {
        root._enqueue(["horneroctl", "appearance", "night-mode", "schedule", "set", "--from", from, "--to", to, "--yes", "--json"], null);
    }

    function setSolarSchedule(lat: real, lon: real, dayTemp: int, nightTemp: int): void {
        const dK = root._clampKelvin(dayTemp);
        const nK = root._clampKelvin(nightTemp);
        root._enqueue([
            "horneroctl", "appearance", "night-mode", "schedule", "solar",
            "--lat", Number(lat).toFixed(4),
            "--lon", Number(lon).toFixed(4),
            "--day-temp", String(dK),
            "--night-temp", String(nK),
            "--yes", "--json"
        ], null);
    }

    function clearSchedule(): void {
        root._enqueue(["horneroctl", "appearance", "night-mode", "schedule", "clear", "--yes", "--json"], null);
    }

    function resumeSchedule(): void {
        root._enqueue(["horneroctl", "appearance", "night-mode", "override", "resume", "--yes", "--json"], null);
    }

    function pauseForStudio(): void {
        root.setActive(false);
    }

    Component.onCompleted: root.refresh()

    Timer {
        id: boundaryTimer

        repeat: false
        running: false
        onTriggered: root.refresh()
    }

    Process {
        id: statusProc

        command: ["horneroctl", "appearance", "night-mode", "status", "--json"]
        stdout: StdioCollector {
            id: statusOut
        }
        onExited: exitCode => {
            try {
                const payload = JSON.parse(statusOut.text.trim());
                root.applyStatusPayload(payload);
            } catch (e) {
                root.lastError = qsTr("horneroctl night-mode unavailable on this system.");
                root.statusMessage = root.lastError;
                root.ready = true;
                root._scheduleBoundaryTimer();
                root.statusUpdated();
            }
        }
    }

    Process {
        id: backendsProc

        command: ["horneroctl", "appearance", "night-mode", "backends", "--json"]
        stdout: StdioCollector {
            id: backendsOut
        }
        onExited: exitCode => {
            try {
                const payload = JSON.parse(backendsOut.text.trim());
                root.applyBackendsPayload(payload);
            } catch (e) {
                root.available = "";
            }
        }
    }

    Process {
        id: actionProc

        stdout: StdioCollector {
            id: actionOut
        }
        stderr: StdioCollector {
            id: actionErr
        }
        onExited: exitCode => {
            const job = root._runningJob;
            root._runningJob = null;
            let ok = exitCode === 0;
            let message = "";
            try {
                const payload = JSON.parse(actionOut.text.trim());
                message = payload.message ? String(payload.message) : "";
                if (payload.ok === false)
                    ok = false;
            } catch (e) {
                ok = false;
                message = actionErr.text.trim().split("\n").slice(-1)[0] || qsTr("The night-mode command did not answer.");
            }
            root.actionMessage = message;
            if (!ok)
                root.lastError = message;
            else
                root.lastError = "";
            root.actionCompleted(ok, message, job ? job.undo : null);
            root.refresh();
            const next = root._queuedJob;
            root._queuedJob = null;
            if (next)
                root._enqueue(next.cmd, next.undo);
        }
    }
}
