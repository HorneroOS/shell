pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.misc
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

// Anchored bar popout for System Resources (11 · SYSTEM): live SystemUsage
// telemetry summary, 05 · POWER-style quick performance/power profile switcher,
// and direct Performance dashboard link.
Item {
    id: root

    required property Item wrapper

    property bool perfProbed: false
    property bool perfAvailable: false
    property string perfProfile: "balanced"
    property string perfScheduler: ""
    property bool perfBusy: false
    property string perfStatusText: ""
    property bool perfRebootRequired: false

    readonly property var perfProfiles: [
        { id: "balanced", label: qsTr("Balanced"), glyph: "scale" },
        { id: "performance", label: qsTr("Perf"), glyph: "rocket" },
        { id: "studio", label: qsTr("Studio"), glyph: "wave-square" },
        { id: "gaming", label: qsTr("Gaming"), glyph: "device-gamepad-2" },
        { id: "battery", label: qsTr("Battery"), glyph: "leaf" }
    ]

    readonly property string memSummary: {
        if (SystemUsage.memTotal <= 0)
            return qsTr("Unavailable");
        const used = SystemUsage.formatKib(SystemUsage.memUsed);
        const total = SystemUsage.formatKib(SystemUsage.memTotal);
        return `${used.value.toFixed(1)}/${total.value.toFixed(1)} ${total.unit}`;
    }

    readonly property string uptimeSummary: {
        const s = Math.floor(SystemUsage.uptimeSeconds);
        if (s <= 0)
            return qsTr("Unavailable");
        const days = Math.floor(s / 86400);
        const hours = Math.floor((s % 86400) / 3600);
        const mins = Math.floor((s % 3600) / 60);
        if (days > 0)
            return `${days}d ${hours}h ${mins}m`;
        if (hours > 0)
            return `${hours}h ${mins}m`;
        return `${mins}m`;
    }

    function perfProfileLabel(id: string): string {
        for (const p of root.perfProfiles)
            if (p.id === id)
                return p.label;
        return id;
    }

    function probePerf(): void {
        if (perfProbeProc.running)
            return;
        perfProbeProc.out = "";
        perfProbeProc.running = true;
    }

    function setPerfProfile(id: string): void {
        if (!root.perfAvailable || root.perfBusy || perfSetProc.running)
            return;
        root.perfBusy = true;
        root.perfStatusText = "";
        perfSetProc.out = "";
        perfSetProc.err = "";
        perfSetProc.targetProfile = id;
        perfSetProc.command = ["horneroctl", "--json", "perf", "set", id, "--yes"];
        perfSetProc.running = true;
    }

    Component.onCompleted: root.probePerf()
    onVisibleChanged: {
        if (root.visible)
            root.probePerf();
    }

    Ref {
        service: SystemUsage
    }

    Process {
        id: perfProbeProc

        property string out: ""

        command: ["horneroctl", "--json", "perf", "status"]
        stdout: StdioCollector {
            onStreamFinished: perfProbeProc.out = text
        }
        onExited: exitCode => {
            root.perfProbed = true;
            try {
                const env = JSON.parse(perfProbeProc.out);
                if (env && env.ok === true && env.data) {
                    const d = env.data;
                    root.perfAvailable = true;
                    root.perfProfile = String(d.active_profile || "balanced");
                    root.perfScheduler = String(d.effective_scheduler || "");
                    root.perfRebootRequired = String(d.reboot_required || "").toLowerCase() === "true";
                    return;
                }
            } catch (e) {}
            root.perfAvailable = false;
        }
    }

    Process {
        id: perfSetProc

        property string out: ""
        property string err: ""
        property string targetProfile: ""

        stdout: StdioCollector {
            onStreamFinished: perfSetProc.out = text
        }
        stderr: StdioCollector {
            onStreamFinished: perfSetProc.err = text
        }
        onExited: exitCode => {
            root.perfBusy = false;
            try {
                const env = JSON.parse(perfSetProc.out);
                if (env && env.ok === true) {
                    root.perfProfile = String(env.data?.active_profile || perfSetProc.targetProfile);
                    root.perfRebootRequired = String(env.data?.reboot_required || "").toLowerCase() === "true";
                    root.perfStatusText = root.perfRebootRequired
                        ? qsTr("Profile staged — reboot required for kernel flags.")
                        : "";
                    root.probePerf();
                    return;
                }
                if (env && env.message) {
                    root.perfStatusText = String(env.message).split("\n")[0];
                    return;
                }
            } catch (e) {}
            const errLine = perfSetProc.err.trim().split("\n")[0];
            root.perfStatusText = errLine || qsTr("Failed to switch performance profile.");
        }
    }

    implicitWidth: 360
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.normal

        // Live SystemUsage telemetry grid
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: metricsGrid.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            GridLayout {
                id: metricsGrid

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                columns: 2
                columnSpacing: Appearance.spacing.normal
                rowSpacing: Appearance.spacing.small

                MetricCell {
                    label: qsTr("CPU")
                    value: SystemUsage.cpuTempAvailable
                        ? `${Math.round(SystemUsage.cpuPerc * 100)}% · ${Math.round(SystemUsage.cpuTemp)}°C`
                        : `${Math.round(SystemUsage.cpuPerc * 100)}%`
                    alert: SystemUsage.cpuPerc >= 0.9 || (SystemUsage.cpuTempAvailable && SystemUsage.cpuTemp >= 85)
                }

                MetricCell {
                    label: qsTr("MEMORY")
                    value: SystemUsage.memTotal > 0 ? `${Math.round(SystemUsage.memPerc * 100)}% · ${root.memSummary}` : qsTr("Unavailable")
                    alert: SystemUsage.memPerc >= 0.9
                }

                MetricCell {
                    label: qsTr("DISK")
                    value: SystemUsage.disks.length > 0 ? `${Math.round(SystemUsage.storagePerc * 100)}%` : qsTr("Unavailable")
                    alert: SystemUsage.storagePerc >= 0.9
                }

                MetricCell {
                    label: SystemUsage.powerAvailable ? qsTr("POWER") : qsTr("UPTIME")
                    value: SystemUsage.powerAvailable ? `${SystemUsage.powerWatts.toFixed(1)} W` : root.uptimeSummary
                    alert: false
                }
            }
        }

        // Workstation Performance Profile switcher (when horneroctl perf is available)
        ColumnLayout {
            visible: root.perfAvailable
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: qsTr("Profile: %1").arg(root.perfProfileLabel(root.perfProfile))
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    visible: root.perfScheduler.length > 0
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    text: root.perfScheduler
                }
            }

            StyledRect {
                id: perfWell

                Layout.fillWidth: true
                implicitHeight: perfRow.implicitHeight + Appearance.padding.small * 2
                color: Signal.tPalette.panel
                radius: Appearance.rounding.small
                border.width: 1
                border.color: Signal.palette.rule
                opacity: root.perfBusy ? 0.6 : 1.0

                StyledRect {
                    id: perfIndicator

                    color: Signal.palette.signal
                    radius: Appearance.rounding.small
                    state: root.perfProfile

                    states: [
                        State { name: "balanced"; PerfFill { item: perfBalanced } },
                        State { name: "performance"; PerfFill { item: perfPerf } },
                        State { name: "studio"; PerfFill { item: perfStudio } },
                        State { name: "gaming"; PerfFill { item: perfGaming } },
                        State { name: "battery"; PerfFill { item: perfBattery } }
                    ]

                    transitions: Transition {
                        AnchorAnimation {
                            duration: Choreography.medium
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Choreography.curves.standard
                        }
                    }
                }

                RowLayout {
                    id: perfRow

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.small
                    spacing: Appearance.spacing.smaller / 2

                    PerfCell { id: perfBalanced; profileId: "balanced"; label: qsTr("Balanced"); glyph: "scale" }
                    PerfCell { id: perfPerf; profileId: "performance"; label: qsTr("Perf"); glyph: "rocket" }
                    PerfCell { id: perfStudio; profileId: "studio"; label: qsTr("Studio"); glyph: "wave-square" }
                    PerfCell { id: perfGaming; profileId: "gaming"; label: qsTr("Gaming"); glyph: "device-gamepad-2" }
                    PerfCell { id: perfBattery; profileId: "battery"; label: qsTr("Battery"); glyph: "leaf" }
                }
            }

            StyledText {
                visible: root.perfStatusText.length > 0
                Layout.fillWidth: true
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                text: root.perfStatusText
                wrapMode: Text.WordWrap
            }
        }

        // UPower PowerProfiles fallback when horneroctl perf is unavailable
        ColumnLayout {
            visible: !root.perfAvailable
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                mono: true
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                text: qsTr("Power profile: %1").arg(PowerProfile.toString(PowerProfiles.profile))
                wrapMode: Text.WordWrap
            }

            SegmentedControl {
                Layout.fillWidth: true
                accessibleName: qsTr("Power profile")
                controlled: true
                model: [qsTr("Saver"), qsTr("Balanced"), qsTr("Perf")]
                currentIndex: PowerProfiles.profile === PowerProfile.PowerSaver ? 0 : (PowerProfiles.profile === PowerProfile.Performance ? 2 : 1)
                onActivated: index => {
                    PowerProfiles.profile = index === 0 ? PowerProfile.PowerSaver : (index === 2 ? PowerProfile.Performance : PowerProfile.Balanced);
                }
            }
        }

        IconTextButton {
            Layout.fillWidth: true
            icon: "gauge"
            text: qsTr("Open Performance")
            type: IconTextButton.Tonal
            onClicked: {
                Plugins.requestDashboardTab("performance");
                const v = Visibilities.getForActive();
                if (v)
                    v.dashboard = true;
                root.wrapper.close();
            }
        }
    }

    component MetricCell: ColumnLayout {
        required property string label
        required property string value
        property bool alert: false

        Layout.fillWidth: true
        spacing: Appearance.spacing.small / 2

        StyledText {
            mono: true
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            text: label
        }

        StyledText {
            Layout.fillWidth: true
            mono: true
            tabular: true
            font.pointSize: Appearance.font.size.small
            font.weight: Appearance.font.weight.medium
            color: alert ? Signal.palette.alert : Signal.palette.ink
            text: value
            wrapMode: Text.WordWrap
        }
    }

    component PerfFill: AnchorChanges {
        required property Item item

        target: perfIndicator
        anchors.left: item.left
        anchors.right: item.right
        anchors.top: item.top
        anchors.bottom: item.bottom
    }

    component PerfCell: TactileLayer {
        id: pCell

        required property string profileId
        required property string label
        required property string glyph

        readonly property bool selected: root.perfProfile === pCell.profileId

        Layout.fillWidth: true
        implicitWidth: pCol.implicitWidth + Appearance.padding.small
        implicitHeight: Math.max(44, pCol.implicitHeight + Appearance.padding.small * 2)
        pressed: pState.pressed
        hovered: pState.containsMouse
        activeFocusOnTab: !root.perfBusy
        accessibleRole: Accessible.RadioButton
        accessibleName: pCell.label
        Accessible.checked: pCell.selected

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }
        Keys.onTabPressed: event => FocusMode.handleTab(pCell, event, false)
        Keys.onBacktabPressed: event => FocusMode.handleTab(pCell, event, true)
        Keys.onReturnPressed: event => {
            root.setPerfProfile(pCell.profileId);
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            root.setPerfProfile(pCell.profileId);
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            root.setPerfProfile(pCell.profileId);
            event.accepted = true;
        }

        StateLayer {
            id: pState

            radius: Appearance.rounding.small
            color: pCell.selected ? Signal.palette.onSignal : Signal.palette.ink

            function onClicked(): void {
                root.setPerfProfile(pCell.profileId);
            }
        }

        ColumnLayout {
            id: pCol

            anchors.centerIn: parent
            width: Math.max(0, parent.width - Appearance.padding.small)
            spacing: Appearance.spacing.small / 2

            Glyph {
                Layout.alignment: Qt.AlignHCenter
                name: pCell.glyph
                size: Appearance.font.size.normal
                color: pCell.selected ? Signal.palette.onSignal : Signal.palette.ink
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: pCell.label
                font.pointSize: Math.max(7, Appearance.font.size.small - 1)
                font.weight: pCell.selected ? Appearance.font.weight.medium : Appearance.font.weight.regular
                fontSizeMode: Text.HorizontalFit
                minimumPointSize: 6
                color: pCell.selected ? Signal.palette.onSignal : Signal.palette.inkMuted
            }
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }
}
