pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.config
import qs.services
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Night Light (shell#225, DSP-02): manual on/off,
// temperature slider, and Manual / Fixed / Solar schedule controls over
// `horneroctl appearance night-mode` — the CLI owns the temperature
// backends (redshift/gammastep/wlsunset/xrandr), NOAA solar math,
// stored state, and systemd user timers. Controls only appear when a
// backend exists to honour them.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property bool active: false
    property string backend: ""
    property string available: ""
    property int temperature: 4000
    property int targetTemperature: 4000
    property int dayTemperature: 6500
    property int nightTemperature: 4000
    property string schedule: ""
    property bool scheduleEnforced: false
    property string scheduleMode: "manual"
    property string selectedMode: "manual"
    property bool _pendingSolarSetup: false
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
    property int onHour: 22
    property int onMinute: 0
    property int offHour: 7
    property int offMinute: 0

    readonly property bool studioWarning: Experience.studio && (NightLight.active || root.active)

    function pad2(n: int): string {
        return (n < 10 ? "0" : "") + n;
    }

    function formatSolarPhase(phase: string): string {
        switch (phase) {
        case "day":
            return qsTr("Daylight");
        case "twilight_dusk":
            return qsTr("Dusk transition");
        case "night":
            return qsTr("Night");
        case "twilight_dawn":
            return qsTr("Dawn transition");
        case "polar_night":
            return qsTr("Polar night");
        case "midnight_sun":
            return qsTr("Midnight sun");
        default:
            return qsTr("Not computed");
        }
    }

    function formatPolarState(state: string): string {
        switch (state) {
        case "normal":
            return qsTr("Normal day/night cycle");
        case "polar_night":
            return qsTr("Polar night (sun stays below horizon)");
        case "midnight_sun":
            return qsTr("Midnight sun (sun stays above horizon)");
        default:
            return qsTr("Not applicable");
        }
    }

    function formatOverrideUntil(ms: double): string {
        if (!ms || ms <= 0)
            return "";
        const d = new Date(ms);
        return Time.formatDate(d, Config.services.useTwelveHourClock ? "h:mm ap" : "HH:mm");
    }

    function parseCoordsFromFields(): var {
        const latVal = parseFloat(String(latField.text ?? "").trim().replace(",", "."));
        const lonVal = parseFloat(String(lonField.text ?? "").trim().replace(",", "."));
        if (isNaN(latVal) || isNaN(lonVal))
            return null;
        if (latVal < -89.9 || latVal > 89.9 || lonVal < -180 || lonVal > 180)
            return null;
        return {
            "lat": latVal,
            "lon": lonVal
        };
    }

    property string statusText: qsTr("Reading night light…")
    property string actionText: ""
    property string solarValidationError: ""

    function _syncFromService(): void {
        root.active = NightLight.active;
        root.backend = NightLight.backend;
        if (NightLight.available !== "")
            root.available = NightLight.available;
        root.temperature = NightLight.temperature;
        root.targetTemperature = NightLight.targetTemperature;
        root.dayTemperature = NightLight.dayTemperature;
        root.nightTemperature = NightLight.nightTemperature;
        root.schedule = NightLight.schedule;
        root.scheduleEnforced = NightLight.scheduleEnforced;
        root.scheduleMode = NightLight.mode;
        root.hasCoords = NightLight.hasCoords;
        root.lat = NightLight.lat;
        root.lon = NightLight.lon;
        root.sunriseStr = NightLight.sunriseStr;
        root.sunsetStr = NightLight.sunsetStr;
        root.solarPhase = NightLight.solarPhase;
        root.polarState = NightLight.polarState;
        root.manualOverride = NightLight.manualOverride;
        root.overrideMode = NightLight.overrideMode;
        root.overrideUntilMs = NightLight.overrideUntilMs;
        if (root.scheduleMode === "fixed" && root.schedule.indexOf("-") !== -1) {
            const win = root.schedule.split("-");
            if (win.length === 2) {
                const onParts = win[0].split(":");
                const offParts = win[1].split(":");
                root.onHour = parseInt(onParts[0], 10) || 0;
                root.onMinute = parseInt(onParts[1], 10) || 0;
                root.offHour = parseInt(offParts[0], 10) || 0;
                root.offMinute = parseInt(offParts[1], 10) || 0;
            }
        }
        if (root.hasCoords && !latField.hasFocus && !lonField.hasFocus) {
            latField.replaceText(root.lat.toFixed(4));
            lonField.replaceText(root.lon.toFixed(4));
        }
        if (root.scheduleMode === "solar")
            root._pendingSolarSetup = false;
        if (!root._pendingSolarSetup || root.scheduleMode !== "manual")
            root.selectedMode = root.scheduleMode;
    }

    function refresh(): void {
        statusProc.out = "";
        statusProc.command = ["horneroctl", "appearance", "night-mode", "status", "--json"];
        statusProc.running = true;
        backendsProc.out = "";
        backendsProc.command = ["horneroctl", "appearance", "night-mode", "backends", "--json"];
        backendsProc.running = true;
    }

    // Every change goes through send(): one command at a time, a newer one
    // issued meanwhile replaces the queued one (newest wins), failures are
    // reported with the CLI's own message.
    property var queuedJob: null
    property var runningJob: null

    function send(cmd: var, undo: var): void {
        const job = {
            "cmd": cmd,
            "undo": undo ?? null
        };
        if (setProc.running) {
            root.queuedJob = job;
            return;
        }
        root.runningJob = job;
        root.actionText = qsTr("Applying…");
        setProc.out = "";
        setProc.command = cmd;
        setProc.running = true;
    }

    function scheduleArgs(from: string, to: string): var {
        return ["horneroctl", "appearance", "night-mode", "schedule", "set", "--from", from, "--to", to, "--yes", "--json"];
    }

    function solarScheduleArgs(latVal: real, lonVal: real, dayK: int, nightK: int): var {
        return [
            "horneroctl", "appearance", "night-mode", "schedule", "solar",
            "--lat", Number(latVal).toFixed(4),
            "--lon", Number(lonVal).toFixed(4),
            "--day-temp", String(dayK),
            "--night-temp", String(nightK),
            "--yes", "--json"
        ];
    }

    function _restoreCmdForCurrentMode(): var {
        if (root.scheduleMode === "fixed" && root.schedule.indexOf("-") !== -1) {
            const win = root.schedule.split("-");
            if (win.length === 2)
                return root.scheduleArgs(win[0], win[1]);
        }
        if (root.scheduleMode === "solar" && root.hasCoords)
            return root.solarScheduleArgs(root.lat, root.lon, root.dayTemperature, root.nightTemperature);
        return ["horneroctl", "appearance", "night-mode", "schedule", "clear", "--yes", "--json"];
    }

    // The schedule mode and time fields apply as you change them (the
    // times after a short pause, so typing 22:30 is one change, not four).
    function setSchedule(forceApply: bool): void {
        const prev = root.schedule;
        const from = root.pad2(root.onHour) + ":" + root.pad2(root.onMinute);
        const to = root.pad2(root.offHour) + ":" + root.pad2(root.offMinute);
        if (!forceApply && root.scheduleMode === "fixed" && prev === from + "-" + to)
            return;
        const restoreCmd = root._restoreCmdForCurrentMode();
        root.send(root.scheduleArgs(from, to), {
            "title": qsTr("Night light schedule %1 to %2").arg(from).arg(to),
            "restore": restoreCmd,
            "detail": root.scheduleMode === "manual" ? qsTr("Undo removes the schedule.") : qsTr("Undo restores the previous schedule.")
        });
    }

    function setSolarSchedule(): void {
        const coords = root.parseCoordsFromFields();
        if (!coords) {
            root.solarValidationError = qsTr("Enter valid latitude (-89.9 to 89.9) and longitude (-180 to 180).");
            return;
        }
        if (root.nightTemperature >= root.dayTemperature) {
            root.solarValidationError = qsTr("Night temperature (%1K) must be lower than day temperature (%2K).").arg(root.nightTemperature).arg(root.dayTemperature);
            return;
        }
        root.solarValidationError = "";
        root._pendingSolarSetup = false;
        const restoreCmd = root._restoreCmdForCurrentMode();
        root.send(root.solarScheduleArgs(coords.lat, coords.lon, root.dayTemperature, root.nightTemperature), {
            "title": qsTr("Solar schedule (%1, %2)").arg(coords.lat.toFixed(2)).arg(coords.lon.toFixed(2)),
            "restore": restoreCmd,
            "detail": root.scheduleMode === "manual" ? qsTr("Undo removes the solar schedule.") : qsTr("Undo restores the previous schedule.")
        });
    }

    function setSolarTemperatures(dayK: int, nightK: int): void {
        const dK = Math.max(5500, Math.min(6500, Math.round(dayK)));
        const nK = Math.max(1000, Math.min(5500, Math.round(nightK)));
        if (nK >= dK) {
            root.solarValidationError = qsTr("Night temperature (%1K) must be lower than day temperature (%2K).").arg(nK).arg(dK);
            return;
        }
        root.solarValidationError = "";
        root.dayTemperature = dK;
        root.nightTemperature = nK;
        if (root.scheduleMode === "solar") {
            root.send([
                "horneroctl", "appearance", "night-mode", "set",
                "--day-temp", String(dK),
                "--night-temp", String(nK),
                "--yes", "--json"
            ], null);
        } else if (root.parseCoordsFromFields() !== null) {
            root.setSolarSchedule();
        }
    }

    function fillFromWeatherLocation(): void {
        const raw = String(Weather.loc ?? "").trim();
        if (raw === "")
            return;
        const parts = raw.split(",");
        if (parts.length !== 2)
            return;
        const latVal = parseFloat(parts[0].trim());
        const lonVal = parseFloat(parts[1].trim());
        if (isNaN(latVal) || isNaN(lonVal) || latVal < -89.9 || latVal > 89.9 || lonVal < -180 || lonVal > 180) {
            root.solarValidationError = qsTr("Weather location is not valid coordinates.");
            return;
        }
        root.solarValidationError = "";
        latField.replaceText(latVal.toFixed(4));
        lonField.replaceText(lonVal.toFixed(4));
        root.selectedMode = "solar";
        root.setSolarSchedule();
    }

    function clearSchedule(): void {
        const restoreCmd = root._restoreCmdForCurrentMode();
        root.send(["horneroctl", "appearance", "night-mode", "schedule", "clear", "--yes", "--json"], root.scheduleMode === "manual" ? null : {
            "title": qsTr("Night light schedule removed"),
            "restore": restoreCmd,
            "detail": qsTr("Undo restores the previous schedule.")
        });
    }

    Timer {
        id: scheduleTimer

        interval: 700
        onTriggered: root.setSchedule(false)
    }

    Timer {
        id: solarTimer

        interval: 700
        onTriggered: root.setSolarSchedule()
    }

    function setMode(mode: string): void {
        root.send(["horneroctl", "appearance", "night-mode", mode, "--yes", "--json"], null);
    }

    function setTemperature(kelvin: int): void {
        root.send(["horneroctl", "appearance", "night-mode", "set", "--temperature", kelvin.toString(), "--yes", "--json"], null);
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: Undo

        function onCommandFinished(key: string, ok: bool): void {
            if (key === "night-light")
                root.refresh();
        }
    }

    Connections {
        target: NightLight

        function onStatusUpdated(): void {
            root._syncFromService();
        }

        function onActionCompleted(ok: bool, message: string, undo: var): void {
            root.actionText = message;
            if (!ok)
                Undo.report("night-light", qsTr("Night light was not changed"), message);
        }
    }

    Process {
        id: statusProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                statusProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(statusProc.out.trim());
                const d = payload.data ?? {};
                root.active = (d.active ?? "false") === "true";
                root.backend = d.backend ?? "";
                root.temperature = parseInt(d.temperature ?? "4000") || 4000;
                root.targetTemperature = parseInt(d.targetTemperature ?? d.temperature ?? "4000") || root.temperature;
                root.dayTemperature = parseInt(d.dayTemperature ?? "6500") || 6500;
                root.nightTemperature = parseInt(d.nightTemperature ?? d.temperature ?? "4000") || root.temperature;
                root.schedule = d.schedule ?? "";
                root.scheduleEnforced = (d.scheduleEnforced ?? "false") === "true";
                root.scheduleMode = String(d.scheduleMode ?? "manual");
                root.hasCoords = (d.hasCoords ?? "false") === "true";
                if (root.schedule !== "" && root.scheduleMode === "fixed") {
                    const win = root.schedule.split("-");
                    if (win.length === 2) {
                        const onParts = win[0].split(":");
                        const offParts = win[1].split(":");
                        root.onHour = parseInt(onParts[0]) || 0;
                        root.onMinute = parseInt(onParts[1]) || 0;
                        root.offHour = parseInt(offParts[0]) || 0;
                        root.offMinute = parseInt(offParts[1]) || 0;
                    }
                }
                NightLight.applyStatusPayload(payload);
                root._syncFromService();
                root.statusText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.statusText = qsTr("horneroctl night-mode unavailable on this system.");
            }
        }
    }

    Process {
        id: backendsProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                backendsProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(backendsProc.out.trim());
                root.available = (payload.data ?? {}).available ?? "";
                NightLight.applyBackendsPayload(payload);
            } catch (e) {
                root.available = "";
            }
        }
    }

    Process {
        id: setProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                setProc.out += data;
            }
        }
        stderr: StdioCollector {
            id: setErr
        }
        onExited: (exitCode, exitStatus) => {
            const job = root.runningJob;
            root.runningJob = null;
            let ok = exitCode === 0;
            let message = "";
            try {
                const payload = JSON.parse(setProc.out.trim());
                message = payload.message ? payload.message.toString() : "";
                if (payload.ok === false)
                    ok = false;
            } catch (e) {
                ok = false;
                message = qsTr("The night-mode command did not answer. Check: horneroctl appearance night-mode status");
            }
            root.actionText = message;
            if (!ok) {
                Undo.report("night-light", qsTr("Night light was not changed"), message || setErr.text.trim().split("\n").slice(-1)[0]);
            } else if (job && job.undo) {
                const u = job.undo;
                // Undo runs the inverse command itself (it outlives this pane).
                Undo.offerCommand("night-light", u.title, u.restore, u.detail);
            }
            root.refresh();
            const next = root.queuedJob;
            root.queuedJob = null;
            if (next)
                root.send(next.cmd, next.undo);
        }
    }

    ClippingRectangle {
        id: clipRect

        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal
        radius: border.innerRadius
        color: "transparent"

        StyledFlickable {
            id: flick

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large
            flickableDirection: Flickable.VerticalFlick
            contentHeight: content.implicitHeight

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: flick
            }

            ColumnLayout {
                id: content

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.large

                PaneHeader {
                    paneId: "nightlight"
                }

                // Studio color-critical warning banner
                StyledRect {
                    Layout.fillWidth: true
                    visible: root.studioWarning
                    implicitHeight: studioBannerRow.implicitHeight + Appearance.padding.normal * 2
                    radius: Appearance.rounding.small
                    color: Signal.palette.alertWell
                    border.width: 1
                    border.color: Signal.palette.alert

                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: qsTr("Color-critical Studio warning: Night Light is active at %1K").arg(root.scheduleMode === "solar" ? root.targetTemperature : root.temperature)

                    RowLayout {
                        id: studioBannerRow

                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.normal

                        Glyph {
                            name: "alert-triangle"
                            color: Signal.palette.onAlertWell
                            font.pointSize: Appearance.font.size.large
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Color-critical Studio mode active")
                                color: Signal.palette.onAlertWell
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Night Light (%1K) shifts display white balance and color grading accuracy.").arg(root.scheduleMode === "solar" ? root.targetTemperature : root.temperature)
                                color: Signal.palette.onAlertWell
                                font.pointSize: Appearance.font.size.small
                                wrapMode: Text.WordWrap
                            }
                        }

                        TextButton {
                            text: qsTr("Pause for Studio")
                            type: TextButton.Tonal
                            inactiveColour: Signal.palette.alert
                            inactiveOnColour: Signal.palette.onAlert
                            onClicked: NightLight.pauseForStudio()
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.statusText
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                ChannelPanel {
                    title: qsTr("Warm the display for the night")
                    readout: root.available === "" ? "" : (root.active ? qsTr("%1K · ON").arg(root.scheduleMode === "solar" ? root.targetTemperature : root.temperature) : qsTr("OFF"))
                    readoutAvailable: root.available !== ""
                    readoutColor: root.active ? Signal.palette.signal : Signal.palette.inkMuted

                    ColumnLayout {
                        id: nlCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.normal

                        StyledText {
                            Layout.fillWidth: true
                            text: root.backend !== "" ? qsTr("Active backend: %1 · Available: %2").arg(root.backend).arg(root.available !== "" ? root.available : qsTr("none")) : qsTr("Available backends: %1").arg(root.available !== "" ? root.available : qsTr("none detected"))
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        RowLayout {
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: root.active ? qsTr("Turn off") : qsTr("Turn on")
                                type: TextButton.Filled
                                onClicked: root.setMode(root.active ? "off" : "on")
                            }

                            TextButton {
                                text: qsTr("Refresh")
                                type: TextButton.Tonal
                                onClicked: root.refresh()
                            }
                        }

                        // Manual override banner (when user toggled on/off during Fixed or Solar schedule)
                        StyledRect {
                            Layout.fillWidth: true
                            visible: root.available !== "" && root.scheduleMode !== "manual" && root.manualOverride
                            implicitHeight: overrideRow.implicitHeight + Appearance.padding.small * 2
                            radius: Appearance.rounding.small
                            color: Signal.palette.cueWell
                            border.width: 1
                            border.color: Signal.palette.cue

                            Accessible.role: Accessible.AlertMessage
                            Accessible.name: qsTr("Manual override active")

                            RowLayout {
                                id: overrideRow

                                anchors.fill: parent
                                anchors.margins: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.overrideUntilMs > 0
                                            ? qsTr("Paused/forced until next transition (%1)").arg(root.formatOverrideUntil(root.overrideUntilMs))
                                            : qsTr("Manual override active")
                                        color: Signal.palette.onCueWell
                                        font.pointSize: Appearance.font.size.small
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                TextButton {
                                    text: qsTr("Manual override active — Resume schedule")
                                    type: TextButton.Tonal
                                    onClicked: NightLight.resumeSchedule()
                                }
                            }
                        }

                        SliderInput {
                            Layout.fillWidth: true
                            visible: root.available !== "" && root.selectedMode !== "solar"
                            label: qsTr("Temperature")
                            value: root.temperature
                            from: 1000
                            to: 6500
                            stepSize: 100
                            decimals: 0
                            suffix: "K"
                            validator: IntValidator {
                                bottom: 1000
                                top: 6500
                            }

                            onValueModified: newValue => root.setTemperature(Math.round(newValue))
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: root.available !== ""
                            spacing: Appearance.spacing.small

                            StyledText {
                                text: qsTr("Schedule")
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                            }

                            SegmentedControl {
                                id: modeSegment

                                accessibleName: qsTr("Night light schedule mode")
                                model: [qsTr("Manual"), qsTr("Fixed"), qsTr("Solar")]
                                currentIndex: root.selectedMode === "solar" ? 2 : root.selectedMode === "fixed" ? 1 : 0
                                onActivated: index => {
                                    scheduleTimer.stop();
                                    solarTimer.stop();
                                    root.solarValidationError = "";
                                    if (index === 0) {
                                        root._pendingSolarSetup = false;
                                        root.selectedMode = "manual";
                                        if (root.scheduleMode !== "manual")
                                            root.clearSchedule();
                                    } else if (index === 1) {
                                        root._pendingSolarSetup = false;
                                        root.selectedMode = "fixed";
                                        root.setSchedule(true);
                                    } else {
                                        root.selectedMode = "solar";
                                        if (root.parseCoordsFromFields() !== null) {
                                            root._pendingSolarSetup = false;
                                            root.setSolarSchedule();
                                        } else {
                                            root._pendingSolarSetup = true;
                                        }
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: root.selectedMode === "manual"
                                text: qsTr("Manual control only. Switch to Fixed or Solar for automatic transitions.")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                wrapMode: Text.Wrap
                            }

                            // Fixed Schedule Controls
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: root.selectedMode === "fixed"
                                spacing: Appearance.spacing.small

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.schedule !== "" && root.scheduleMode === "fixed"
                                        ? qsTr("On at %1 · Off at %2 · Enforced by timers: %3").arg(root.schedule.split("-")[0]).arg(root.schedule.split("-")[1]).arg(root.scheduleEnforced ? qsTr("yes") : qsTr("no"))
                                        : qsTr("Times use your local clock; timers catch up after login if a boundary was missed.")
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.Wrap
                                }

                                SpinBoxRow {
                                    label: qsTr("Turn on — hour")
                                    value: root.onHour
                                    min: 0
                                    max: 23
                                    onValueModified: value => {
                                        root.onHour = Math.round(value);
                                        if (root.selectedMode === "fixed")
                                            scheduleTimer.restart();
                                    }
                                }

                                SpinBoxRow {
                                    label: qsTr("Turn on — minutes")
                                    value: root.onMinute
                                    min: 0
                                    max: 59
                                    step: 5
                                    onValueModified: value => {
                                        root.onMinute = Math.round(value);
                                        if (root.selectedMode === "fixed")
                                            scheduleTimer.restart();
                                    }
                                }

                                SpinBoxRow {
                                    label: qsTr("Turn off — hour")
                                    value: root.offHour
                                    min: 0
                                    max: 23
                                    onValueModified: value => {
                                        root.offHour = Math.round(value);
                                        if (root.selectedMode === "fixed")
                                            scheduleTimer.restart();
                                    }
                                }

                                SpinBoxRow {
                                    label: qsTr("Turn off — minutes")
                                    value: root.offMinute
                                    min: 0
                                    max: 59
                                    step: 5
                                    onValueModified: value => {
                                        root.offMinute = Math.round(value);
                                        if (root.selectedMode === "fixed")
                                            scheduleTimer.restart();
                                    }
                                }
                            }

                            // Solar Circadian Schedule Controls
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: root.selectedMode === "solar"
                                spacing: Appearance.spacing.normal

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr("Computes local sunrise and sunset offline from latitude and longitude (NOAA solar math, zero network lookup).")
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.Wrap
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        StyledText {
                                            text: qsTr("Latitude")
                                            font.pointSize: Appearance.font.size.small
                                            color: Signal.palette.inkMuted
                                        }

                                        StyledInputField {
                                            id: latField

                                            Layout.fillWidth: true
                                            horizontalAlignment: TextInput.AlignLeft
                                            Accessible.role: Accessible.EditableText
                                            Accessible.name: qsTr("Latitude")
                                            validator: DoubleValidator {
                                                bottom: -89.9
                                                top: 89.9
                                                decimals: 4
                                                notation: DoubleValidator.StandardNotation
                                                locale: "C"
                                            }
                                            onAccepted: root.setSolarSchedule()
                                            onEditingFinished: {
                                                if (root.parseCoordsFromFields() !== null)
                                                    solarTimer.restart();
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        StyledText {
                                            text: qsTr("Longitude")
                                            font.pointSize: Appearance.font.size.small
                                            color: Signal.palette.inkMuted
                                        }

                                        StyledInputField {
                                            id: lonField

                                            Layout.fillWidth: true
                                            horizontalAlignment: TextInput.AlignLeft
                                            Accessible.role: Accessible.EditableText
                                            Accessible.name: qsTr("Longitude")
                                            validator: DoubleValidator {
                                                bottom: -180.0
                                                top: 180.0
                                                decimals: 4
                                                notation: DoubleValidator.StandardNotation
                                                locale: "C"
                                            }
                                            onAccepted: root.setSolarSchedule()
                                            onEditingFinished: {
                                                if (root.parseCoordsFromFields() !== null)
                                                    solarTimer.restart();
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    TextButton {
                                        text: qsTr("Use Weather location")
                                        type: TextButton.Tonal
                                        disabled: Weather.loc === ""
                                        onClicked: root.fillFromWeatherLocation()
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Weather.loc !== ""
                                            ? qsTr("Weather location: %1").arg(Weather.city !== "" ? Weather.city : Weather.loc)
                                            : qsTr("Set a location in Weather to auto-fill coordinates.")
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                        wrapMode: Text.WordWrap
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    visible: root.solarValidationError !== ""
                                    text: root.solarValidationError
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.alert
                                    wrapMode: Text.WordWrap
                                }

                                SliderInput {
                                    Layout.fillWidth: true
                                    label: qsTr("Day temperature")
                                    value: root.dayTemperature
                                    from: 5500
                                    to: 6500
                                    stepSize: 100
                                    decimals: 0
                                    suffix: "K"
                                    validator: IntValidator {
                                        bottom: 5500
                                        top: 6500
                                    }
                                    onValueModified: newValue => root.setSolarTemperatures(Math.round(newValue), root.nightTemperature)
                                }

                                SliderInput {
                                    Layout.fillWidth: true
                                    label: qsTr("Night temperature")
                                    value: root.nightTemperature
                                    from: 1000
                                    to: 5500
                                    stepSize: 100
                                    decimals: 0
                                    suffix: "K"
                                    validator: IntValidator {
                                        bottom: 1000
                                        top: 5500
                                    }
                                    onValueModified: newValue => root.setSolarTemperatures(root.dayTemperature, Math.round(newValue))
                                }

                                // Solar ephemeris readout preview
                                Well {
                                    Layout.fillWidth: true
                                    implicitHeight: solarPreviewCol.implicitHeight + Appearance.padding.normal * 2

                                    ColumnLayout {
                                        id: solarPreviewCol

                                        anchors.fill: parent
                                        anchors.margins: Appearance.padding.normal
                                        spacing: Appearance.spacing.smaller

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.normal

                                            StyledText {
                                                text: qsTr("Sunrise")
                                                color: Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.small
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                mono: true
                                                tabular: true
                                                text: root.polarState === "normal" && root.sunriseStr !== "" ? root.sunriseStr : "—"
                                                font.pointSize: Appearance.font.size.small
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.normal

                                            StyledText {
                                                text: qsTr("Sunset")
                                                color: Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.small
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                mono: true
                                                tabular: true
                                                text: root.polarState === "normal" && root.sunsetStr !== "" ? root.sunsetStr : "—"
                                                font.pointSize: Appearance.font.size.small
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.normal

                                            StyledText {
                                                text: qsTr("Solar phase")
                                                color: Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.small
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                mono: true
                                                text: root.formatSolarPhase(root.solarPhase)
                                                font.pointSize: Appearance.font.size.small
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.normal

                                            StyledText {
                                                text: qsTr("Cycle state")
                                                color: Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.small
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                mono: true
                                                text: root.formatPolarState(root.polarState)
                                                font.pointSize: Appearance.font.size.small
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.normal

                                            StyledText {
                                                text: qsTr("Current target")
                                                color: Signal.palette.inkMuted
                                                font.pointSize: Appearance.font.size.small
                                            }

                                            StyledText {
                                                Layout.fillWidth: true
                                                horizontalAlignment: Text.AlignRight
                                                mono: true
                                                tabular: true
                                                text: root.scheduleMode === "solar" ? qsTr("%1K · Timers: %2").arg(root.targetTemperature).arg(root.scheduleEnforced ? qsTr("enforced") : qsTr("daemon/pending")) : qsTr("Pending coordinates")
                                                font.pointSize: Appearance.font.size.small
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionText !== ""
                            text: root.actionText
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Temperature applies immediately while Night Light is on and is stored for the next time otherwise. This pane never shows a control the backend cannot honour.")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
    }

    InnerBorder {
        id: border

        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }
}
