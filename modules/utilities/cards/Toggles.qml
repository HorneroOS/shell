pragma ComponentBehavior: Bound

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

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + Appearance.padding.large * 2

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
        anchors.margins: Appearance.padding.large
        spacing: Appearance.spacing.normal

        StyledText {
            text: qsTr("Quick toggles")
            font.family: Appearance.font.family.mono
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Appearance.spacing.small

            Toggle {
                icon: "wifi"
                accessibleName: qsTr("Toggle Wi-Fi")
                checked: Network.wifiEnabled
                onClicked: Network.toggleWifi()
            }

            Toggle {
                icon: "bluetooth"
                accessibleName: qsTr("Toggle Bluetooth")
                checked: Bluetooth.defaultAdapter?.enabled ?? false
                onClicked: {
                    const adapter = Bluetooth.defaultAdapter;
                    if (adapter)
                        adapter.enabled = !adapter.enabled;
                }
            }

            Toggle {
                icon: "microphone"
                accessibleName: qsTr("Toggle microphone")
                checked: !Audio.sourceMuted
                onClicked: {
                    const audio = Audio.source?.audio;
                    if (audio)
                        audio.muted = !audio.muted;
                }
            }

            Toggle {
                icon: "settings"
                accessibleName: qsTr("Open network settings")
                inactiveOnColour: Signal.palette.inkMuted
                toggle: false
                onClicked: {
                    root.visibilities.utilities = false;
                    root.popouts.detach("network");
                }
            }

            Toggle {
                icon: "device-gamepad"
                accessibleName: qsTr("Toggle gaming mode")
                checked: Experience.gaming
                onClicked: Experience.toggle("gaming")
            }

            Toggle {
                icon: "bell-off"
                accessibleName: qsTr("Toggle do not disturb")
                checked: Notifs.dnd
                onClicked: Notifs.dnd = !Notifs.dnd
            }

            Toggle {
                icon: "key"
                accessibleName: qsTr("Toggle VPN")
                checked: VPN.connected
                enabled: !VPN.connecting
                visible: Config.utilities.vpn.provider.some(p => typeof p === "object" ? (p.enabled === true) : false)
                onClicked: VPN.toggle()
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

        Hairline {
            Layout.fillWidth: true
        }

        StyledText {
            text: qsTr("Capture strip")
            font.family: Appearance.font.family.mono
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }

        RowLayout {
            Layout.fillWidth: true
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

    component Toggle: IconButton {
        Layout.fillWidth: true
        // Fixed cell: pressed and checked change fill, never size or radius.
        radius: Appearance.rounding.small
        inactiveColour: Signal.palette.lifted
        toggle: true
    }
}
