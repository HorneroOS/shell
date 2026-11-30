import ".."
import qs.components.controls
import qs.services
import qs.config
import QtQuick

StyledRect {
    id: root

    enum Type {
        Filled,
        Tonal,
        Text
    }

    property alias icon: label.name
    // Icon glyphs are not human-readable; callers that know the action
    // set this so the button is named for assistive tech.
    property string accessibleName: ""

    Accessible.role: Accessible.Button
    Accessible.name: root.accessibleName
    property bool checked
    property bool toggle
    property real padding: type === IconButton.Text ? Appearance.padding.small : Appearance.padding.smaller
    property alias font: label.font
    property int type: IconButton.Filled
    property bool disabled

    property alias stateLayer: stateLayer
    property alias label: label
    property alias radiusAnim: radiusAnim

    property bool internalChecked
    property color activeColour: type === IconButton.Filled ? Signal.palette.signal : Signal.palette.cue
    property color inactiveColour: {
        if (!toggle && type === IconButton.Filled)
            return Signal.palette.signal;
        return type === IconButton.Filled ? Signal.tPalette.panel : Signal.palette.cueWell;
    }
    property color activeOnColour: type === IconButton.Filled ? Signal.palette.onSignal : type === IconButton.Tonal ? Signal.palette.onCue : Signal.palette.signal
    property color inactiveOnColour: {
        if (!toggle && type === IconButton.Filled)
            return Signal.palette.onSignal;
        return type === IconButton.Tonal ? Signal.palette.onCueWell : Signal.palette.inkMuted;
    }
    property color disabledColour: Qt.alpha(Signal.palette.ink, 0.1)
    property color disabledOnColour: Qt.alpha(Signal.palette.ink, 0.38)

    signal clicked

    onCheckedChanged: internalChecked = checked

    // Signal Bezel: rectangular channel cells, radius `small` in every
    // state — no pill morph between checked and unchecked.
    radius: Appearance.rounding.small
    color: type === IconButton.Text ? "transparent" : disabled ? disabledColour : internalChecked ? activeColour : inactiveColour

    implicitWidth: Math.max(24, implicitHeight)
    implicitHeight: Math.max(24, label.implicitHeight + padding * 2)

    Interactive {
        id: stateLayer

        color: root.internalChecked ? root.activeOnColour : root.inactiveOnColour
        disabled: root.disabled

        function onClicked(): void {
            if (root.toggle)
                root.internalChecked = !root.internalChecked;
            root.clicked();
        }
    }

    Glyph {
        id: label

        anchors.centerIn: parent
        color: root.disabled ? root.disabledOnColour : root.internalChecked ? root.activeOnColour : root.inactiveOnColour
    }

    Behavior on radius {
        Anim {
            id: radiusAnim
        }
    }
}
