import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Three channel cells (night mode, gaming mode, screen recording). Cells
// are fixed rectangles in a shared well: a selected cell takes the
// `signalWell` fill plus an on-air bar, so state is never colour alone.
Item {
    id: root

    implicitWidth: row.implicitWidth
    implicitHeight: 32

    RowLayout {
        id: row

        anchors.fill: parent
        spacing: 4

        ToggleChip {
            Layout.fillWidth: true
            icon: "moon"
            label: qsTr("Night")
            description: {
                const temp = NightLight.mode === "solar" && NightLight.active ? NightLight.targetTemperature : NightLight.temperature;
                if (NightLight.studioWarning)
                    return qsTr("Night light active in Studio mode (%1K) — pause for Studio").arg(temp);
                if (NightLight.active)
                    return NightLight.mode === "solar"
                        ? qsTr("Night light on (%1K, solar) — turn off").arg(temp)
                        : qsTr("Night light on (%1K) — turn off").arg(temp);
                if (NightLight.manualOverride && NightLight.overrideMode === "force_off")
                    return qsTr("Night light paused (%1K) — turn on").arg(temp);
                return qsTr("Night light off (%1K) — turn on").arg(temp);
            }
            tooltip: {
                const temp = NightLight.mode === "solar" && NightLight.active ? NightLight.targetTemperature : NightLight.temperature;
                if (NightLight.studioWarning)
                    return qsTr("Studio warning: Night light %1K active").arg(temp);
                if (NightLight.active)
                    return qsTr("Night light · %1K%2").arg(temp).arg(NightLight.mode === "solar" ? qsTr(" · solar") : NightLight.mode === "fixed" ? qsTr(" · scheduled") : "");
                if (NightLight.manualOverride && NightLight.overrideMode === "force_off")
                    return qsTr("Night light paused (override) · %1K").arg(temp);
                return qsTr("Night light off · %1K").arg(temp);
            }
            active: NightLight.active
            onToggled: NightLight.toggle()
        }

        ToggleChip {
            Layout.fillWidth: true
            icon: "device-gamepad-2"
            label: qsTr("Game")
            description: Experience.gaming ? qsTr("Leave gaming mode") : qsTr("Switch to gaming mode")
            active: Experience.gaming
            onToggled: Experience.toggle("gaming")
        }

        ToggleChip {
            Layout.fillWidth: true
            icon: Recorder.running ? "player-stop" : "point"
            label: Recorder.running ? (Recorder.elapsed > 0 ? "%1:%2".arg(Math.floor(Recorder.elapsed / 60)).arg(String(Math.floor(Recorder.elapsed % 60)).padStart(2, "0")) : qsTr("Rec")) : qsTr("Record")
            description: Recorder.running ? qsTr("Stop screen recording") : qsTr("Start screen recording")
            active: Recorder.running
            onToggled: {
                if (Recorder.running)
                    Recorder.stop();
                else
                    Recorder.start();
            }
        }
    }

    component ToggleChip: Rectangle {
        id: chip

        required property string icon
        required property string label
        required property bool active
        property string description: chip.label
        property string tooltip: ""
        signal toggled

        implicitHeight: 32
        implicitWidth: chipRow.implicitWidth + 20
        radius: Appearance.rounding.small
        border.width: 1
        border.color: chip.active ? Signal.palette.signal : Signal.palette.rule
        // Inactive cells keep a visible container (shell#462).
        color: chip.active ? Signal.palette.signalWell : Signal.palette.lifted

        Accessible.role: Accessible.Button
        Accessible.name: chip.description

        Interactive {
            radius: parent.radius
            color: chip.active ? Signal.palette.onSignalWell : Signal.palette.ink

            function onClicked(): void {
                chip.toggled();
            }
        }

        Row {
            id: chipRow

            anchors.centerIn: parent
            spacing: Appearance.spacing.small

            Glyph {
                anchors.verticalCenter: parent.verticalCenter

                name: chip.icon
                color: chip.active ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter

                mono: true
                text: chip.label
                color: chip.active ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                font.weight: chip.active ? Font.DemiBold : Font.Normal
            }
        }

        OnAirBar {
            edge: "bottom"
            active: chip.active
        }

        Loader {
            active: chip.tooltip !== ""
            width: 0
            height: 0
            sourceComponent: Component {
                Tooltip {
                    target: chip
                    text: chip.tooltip
                }
            }
        }
    }
}
