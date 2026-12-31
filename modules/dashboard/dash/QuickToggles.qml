import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Configurable quick-toggle channel cells (night mode, gaming mode, screen
// recording). Cells are fixed rectangles in a shared well: a selected cell
// takes the `signalWell` fill plus an on-air bar, so state is never colour alone.
Item {
    id: root

    readonly property var defaultOrder: ["night", "game", "record"]
    readonly property var visibleToggles: {
        const order = Config.dashboard.quickTogglesOrder ?? [];
        const hidden = Config.dashboard.hiddenQuickToggles ?? [];
        const ordered = [];
        for (let i = 0; i < order.length; i++) {
            const id = String(order[i]);
            if (defaultOrder.includes(id) && !ordered.includes(id))
                ordered.push(id);
        }
        for (let j = 0; j < defaultOrder.length; j++) {
            if (!ordered.includes(defaultOrder[j]))
                ordered.push(defaultOrder[j]);
        }
        return ordered.filter(id => !hidden.includes(id));
    }

    visible: visibleToggles.length > 0 && !Config.dashboard.hiddenTiles.includes("quickActions")
    implicitWidth: row.implicitWidth
    implicitHeight: visible ? 32 : 0

    RowLayout {
        id: row

        anchors.fill: parent
        spacing: 4

        Repeater {
            model: root.visibleToggles

            delegate: ToggleChip {
                id: itemChip

                required property string modelData

                Layout.fillWidth: true
                icon: {
                    if (modelData === "night")
                        return "moon";
                    if (modelData === "game")
                        return "device-gamepad-2";
                    return Recorder.running ? "player-stop" : "point";
                }
                label: {
                    if (modelData === "night")
                        return qsTr("Night");
                    if (modelData === "game")
                        return qsTr("Game");
                    return Recorder.running
                        ? (Recorder.elapsed > 0 ? "%1:%2".arg(Math.floor(Recorder.elapsed / 60)).arg(String(Math.floor(Recorder.elapsed % 60)).padStart(2, "0")) : qsTr("Rec"))
                        : qsTr("Record");
                }
                description: {
                    if (modelData === "night") {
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
                    if (modelData === "game")
                        return Experience.gaming ? qsTr("Leave gaming mode") : qsTr("Switch to gaming mode");
                    return Recorder.running ? qsTr("Stop screen recording") : qsTr("Start screen recording");
                }
                tooltip: {
                    if (modelData !== "night")
                        return "";
                    const temp = NightLight.mode === "solar" && NightLight.active ? NightLight.targetTemperature : NightLight.temperature;
                    if (NightLight.studioWarning)
                        return qsTr("Studio warning: Night light %1K active").arg(temp);
                    if (NightLight.active)
                        return qsTr("Night light · %1K%2").arg(temp).arg(NightLight.mode === "solar" ? qsTr(" · solar") : NightLight.mode === "fixed" ? qsTr(" · scheduled") : "");
                    if (NightLight.manualOverride && NightLight.overrideMode === "force_off")
                        return qsTr("Night light paused (override) · %1K").arg(temp);
                    return qsTr("Night light off · %1K").arg(temp);
                }
                active: {
                    if (modelData === "night")
                        return NightLight.active;
                    if (modelData === "game")
                        return Experience.gaming;
                    return Recorder.running;
                }
                onToggled: {
                    if (modelData === "night") {
                        NightLight.toggle();
                    } else if (modelData === "game") {
                        Experience.toggle("gaming");
                    } else if (Recorder.running) {
                        Recorder.stop();
                    } else {
                        Recorder.start();
                    }
                }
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
