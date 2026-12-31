pragma ComponentBehavior: Bound

import "../utilitiescustomize.js" as UtilitiesCustomize
import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.modules.controlcenter
import qs.modules.plugins
import Hornero
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    required property var visibilities
    required property Item popouts
    property bool customizing: false
    property bool compact: false

    // Structurally stable model: load-state churn never rebuilds the tiles.
    readonly property StableList tileModel: StableList {
        source: Plugins.placedTiles()
    }

    property string _pendingCaptureKind: ""

    function triggerCapture(kind: string): void {
        root.visibilities.utilities = false;
        if (kind === "screenshot") {
            ShellActions.run("screenshot");
            return;
        }
        if (captureProc.running)
            return;
        root._pendingCaptureKind = kind;
        captureDelayTimer.restart();
    }

    readonly property var visibleToggles: UtilitiesCustomize.visibleToggles(Config.utilities.toggleOrder, Config.utilities.hiddenToggles)
    readonly property var hiddenToggles: UtilitiesCustomize.hiddenToggleIds(Config.utilities.toggleOrder, Config.utilities.hiddenToggles)
    readonly property int gridColumns: Math.max(2, Math.min(6, Config.utilities.toggleColumns))

    function toggleLabel(toggleId: string): string {
        switch (toggleId) {
        case "wifi":
            return qsTr("Wi-Fi");
        case "bluetooth":
            return qsTr("Bluetooth");
        case "microphone":
            return qsTr("Microphone");
        case "networkSettings":
            return qsTr("Network settings");
        case "gaming":
            return qsTr("Gaming mode");
        case "dnd":
            return qsTr("Do not disturb");
        case "vpn":
            return qsTr("VPN");
        default:
            return toggleId;
        }
    }

    function spanFor(toggleId: string): int {
        return Math.min(root.gridColumns, UtilitiesCustomize.toggleSpanFor(toggleId, Config.utilities.toggleSpans));
    }

    function setSpan(toggleId: string, span: int): void {
        Config.utilities.toggleSpans = UtilitiesCustomize.setToggleSpan(Config.utilities.toggleSpans, toggleId, span);
        Config.save();
    }

    function moveToggle(toggleId: string, delta: int): void {
        Config.utilities.toggleOrder = UtilitiesCustomize.moveToggle(Config.utilities.toggleOrder, toggleId, delta);
        Config.save();
    }

    function setToggleHidden(toggleId: string, hidden: bool): void {
        Config.utilities.hiddenToggles = UtilitiesCustomize.setToggleHidden(Config.utilities.hiddenToggles, toggleId, hidden);
        Config.save();
    }

    function activateToggle(toggleId: string): void {
        switch (toggleId) {
        case "wifi":
            Network.toggleWifi();
            break;
        case "bluetooth": {
            const adapter = Bluetooth.defaultAdapter;
            if (adapter)
                adapter.enabled = !adapter.enabled;
            break;
        }
        case "microphone": {
            const audio = Audio.source?.audio;
            if (audio)
                audio.muted = !audio.muted;
            break;
        }
        case "networkSettings":
            root.visibilities.utilities = false;
            root.popouts.detach("network");
            break;
        case "gaming":
            Experience.toggle("gaming");
            break;
        case "dnd":
            Notifs.dnd = !Notifs.dnd;
            break;
        case "vpn":
            VPN.toggle();
            break;
        }
    }

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + (root.compact ? Appearance.padding.normal : Appearance.padding.large) * 2

    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.rule

    Timer {
        id: captureDelayTimer

        interval: 180
        repeat: false
        onTriggered: {
            if (root._pendingCaptureKind === "ocr") {
                captureProc.out = "";
                captureProc.kind = "ocr";
                captureProc.command = ["horneroctl", "capture", "ocr", "--region", "--yes", "--json"];
                captureProc.running = true;
            } else if (root._pendingCaptureKind === "color") {
                captureProc.out = "";
                captureProc.kind = "color";
                captureProc.command = ["horneroctl", "capture", "color", "--yes", "--json"];
                captureProc.running = true;
            }
            root._pendingCaptureKind = "";
        }
    }

    Process {
        id: captureProc

        property string kind: ""
        property string out: ""

        running: false
        stdout: StdioCollector {
            onStreamFinished: captureProc.out = text
        }
        onExited: exitCode => {
            let parsed = null;
            try {
                parsed = JSON.parse(captureProc.out);
            } catch (e) {
                parsed = null;
            }
            const ok = exitCode === 0 && parsed && parsed.ok === true;
            if (captureProc.kind === "ocr") {
                if (ok) {
                    const chars = parsed.data?.chars ?? "";
                    const lang = parsed.data?.lang ?? "eng";
                    Toaster.toast(qsTr("OCR copied"), qsTr("%1 characters (%2) copied to clipboard.").arg(chars).arg(lang), "typography", Toast.Success);
                } else {
                    Toaster.toast(qsTr("OCR capture"), parsed?.message || qsTr("OCR cancelled or unavailable."), "typography", Toast.Warning);
                }
            } else if (captureProc.kind === "color") {
                if (ok) {
                    const hex = parsed.data?.color ?? "";
                    Toaster.toast(qsTr("Color copied"), qsTr("%1 copied to clipboard.").arg(hex), "color-picker", Toast.Success);
                } else {
                    Toaster.toast(qsTr("Color picker"), parsed?.message || qsTr("Color pick cancelled or unavailable."), "color-picker", Toast.Warning);
                }
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.compact ? Appearance.padding.normal : Appearance.padding.large
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.normal

        StyledText {
            text: qsTr("Quick toggles")
            font.family: Appearance.font.family.mono
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        GridLayout {
            Layout.fillWidth: true
            columns: root.gridColumns
            rowSpacing: Appearance.spacing.small
            columnSpacing: Appearance.spacing.small

            Repeater {
                model: root.visibleToggles

                ToggleCell {
                    required property string modelData
                    required property int index

                    toggleId: modelData
                    cellIndex: index
                    cellCount: root.visibleToggles.length
                    icon: UtilitiesCustomize.TOGGLE_CATALOG[modelData]?.icon ?? "bolt"
                    accessibleName: {
                        switch (modelData) {
                        case "wifi":
                            return qsTr("Toggle Wi-Fi");
                        case "bluetooth":
                            return qsTr("Toggle Bluetooth");
                        case "microphone":
                            return qsTr("Toggle microphone");
                        case "networkSettings":
                            return qsTr("Open network settings");
                        case "gaming":
                            return qsTr("Toggle gaming mode");
                        case "dnd":
                            return qsTr("Toggle do not disturb");
                        case "vpn":
                            return qsTr("Toggle VPN");
                        default:
                            return root.toggleLabel(modelData);
                        }
                    }
                    toggle: modelData !== "networkSettings"
                    inactiveOnColour: modelData === "networkSettings" ? Signal.palette.inkMuted : Signal.palette.ink
                    checked: {
                        switch (modelData) {
                        case "wifi":
                            return Network.wifiEnabled;
                        case "bluetooth":
                            return Bluetooth.defaultAdapter?.enabled ?? false;
                        case "microphone":
                            return !Audio.sourceMuted;
                        case "gaming":
                            return Experience.gaming;
                        case "dnd":
                            return Notifs.dnd;
                        case "vpn":
                            return VPN.connected;
                        default:
                            return false;
                        }
                    }
                    enabled: modelData === "vpn" ? !VPN.connecting : true
                    visible: modelData === "vpn"
                        ? (root.customizing || Config.utilities.vpn.provider.some(p => typeof p === "object" ? (p.enabled === true) : false))
                        : true
                    onClicked: root.activateToggle(modelData)
                }
            }

            Repeater {
                model: root.tileModel.list

                delegate: PluginQuickTile {
                    required property var modelData

                    tile: modelData
                    inactiveColour: Signal.palette.lifted
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: root.customizing && root.hiddenToggles.length > 0
            spacing: Appearance.spacing.small

            Repeater {
                model: root.hiddenToggles

                TextButton {
                    required property string modelData

                    text: "+ " + root.toggleLabel(modelData)
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: 2
                    font.pointSize: Appearance.font.size.smaller
                    Accessible.name: qsTr("Restore %1 toggle").arg(root.toggleLabel(modelData))
                    onClicked: root.setToggleHidden(modelData, false)
                }
            }
        }

        Hairline {
            Layout.fillWidth: true
            visible: Config.utilities.showCaptureStrip
        }

        StyledText {
            visible: Config.utilities.showCaptureStrip
            text: qsTr("Capture strip")
            font.family: Appearance.font.family.mono
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        RowLayout {
            Layout.fillWidth: true
            visible: Config.utilities.showCaptureStrip
            spacing: Appearance.spacing.small

            IconTextButton {
                Layout.fillWidth: true
                implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                type: IconTextButton.Tonal
                inactiveColour: Signal.palette.lifted
                inactiveOnColour: Signal.palette.ink
                icon: "camera"
                text: qsTr("Screenshot")
                horizontalPadding: Appearance.padding.small
                verticalPadding: Appearance.padding.smaller
                font.pointSize: Appearance.font.size.small
                onClicked: root.triggerCapture("screenshot")
            }

            IconTextButton {
                Layout.fillWidth: true
                implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                type: IconTextButton.Tonal
                inactiveColour: Signal.palette.lifted
                inactiveOnColour: Signal.palette.ink
                icon: "typography"
                text: qsTr("OCR")
                horizontalPadding: Appearance.padding.small
                verticalPadding: Appearance.padding.smaller
                font.pointSize: Appearance.font.size.small
                onClicked: root.triggerCapture("ocr")
            }

            IconTextButton {
                Layout.fillWidth: true
                implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                type: IconTextButton.Tonal
                inactiveColour: Signal.palette.lifted
                inactiveOnColour: Signal.palette.ink
                icon: "color-picker"
                text: qsTr("Color")
                horizontalPadding: Appearance.padding.small
                verticalPadding: Appearance.padding.smaller
                font.pointSize: Appearance.font.size.small
                onClicked: root.triggerCapture("color")
            }
        }
    }

    component ToggleCell: ColumnLayout {
        id: cell

        required property string toggleId
        property int cellIndex: 0
        property int cellCount: 1
        property alias icon: btn.icon
        property alias accessibleName: btn.accessibleName
        property alias checked: btn.checked
        property alias toggle: btn.toggle
        property alias inactiveOnColour: btn.inactiveOnColour
        readonly property int span: root.spanFor(cell.toggleId)
        signal clicked

        Layout.columnSpan: span
        Layout.fillWidth: true
        spacing: 2

        IconButton {
            id: btn

            Layout.fillWidth: true
            // Fixed cell: pressed and checked change fill, never size or radius.
            radius: Appearance.rounding.small
            inactiveColour: Signal.palette.lifted
            toggle: true
            onClicked: cell.clicked()
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.customizing
            spacing: 2

            IconButton {
                icon: "chevron-left"
                type: IconButton.Text
                accessibleName: qsTr("Move %1 toggle earlier").arg(root.toggleLabel(cell.toggleId))
                disabled: cell.cellIndex <= 0
                implicitWidth: 18
                implicitHeight: 18
                font.pointSize: Appearance.font.size.smaller
                onClicked: root.moveToggle(cell.toggleId, -1)
            }

            Repeater {
                model: [1, 2]

                TextButton {
                    required property int modelData

                    Layout.fillWidth: true
                    text: modelData === 2 ? "2×" : "1×"
                    type: TextButton.Tonal
                    toggle: true
                    checked: cell.span === modelData
                    horizontalPadding: 2
                    verticalPadding: 1
                    font.family: Appearance.font.family.mono
                    font.pointSize: Appearance.font.size.smaller
                    Accessible.name: qsTr("%1 column span %2x").arg(cell.accessibleName).arg(modelData)
                    onClicked: root.setSpan(cell.toggleId, modelData)
                }
            }

            IconButton {
                icon: "chevron-right"
                type: IconButton.Text
                accessibleName: qsTr("Move %1 toggle later").arg(root.toggleLabel(cell.toggleId))
                disabled: cell.cellIndex >= cell.cellCount - 1
                implicitWidth: 18
                implicitHeight: 18
                font.pointSize: Appearance.font.size.smaller
                onClicked: root.moveToggle(cell.toggleId, 1)
            }

            IconButton {
                icon: "eye-off"
                type: IconButton.Text
                accessibleName: qsTr("Hide %1 toggle").arg(root.toggleLabel(cell.toggleId))
                implicitWidth: 18
                implicitHeight: 18
                font.pointSize: Appearance.font.size.smaller
                onClicked: root.setToggleHidden(cell.toggleId, true)
            }
        }
    }
}
