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

    property alias text: label.text
    property bool checked
    property bool toggle
    property bool disabled
    property real horizontalPadding: Appearance.padding.normal
    property real verticalPadding: Appearance.padding.smaller
    property alias font: label.font
    property int type: TextButton.Filled

    Accessible.role: Accessible.Button
    Accessible.name: label.text

    property alias stateLayer: stateLayer
    property alias label: label

    property bool internalChecked
    property color activeColour: type === TextButton.Filled ? Signal.palette.signal : Signal.palette.signalWell
    property color inactiveColour: {
        if (!toggle && type === TextButton.Filled)
            return Signal.palette.signal;
        return type === TextButton.Filled ? Signal.tPalette.panel : Signal.palette.cueWell;
    }
    property color activeOnColour: {
        if (type === TextButton.Text)
            return Signal.palette.signal;
        return type === TextButton.Filled ? Signal.palette.onSignal : Signal.palette.onSignalWell;
    }
    property color inactiveOnColour: {
        if (!toggle && type === TextButton.Filled)
            return Signal.palette.onSignal;
        if (type === TextButton.Text)
            return Signal.palette.signal;
        return type === TextButton.Filled ? Signal.palette.ink : Signal.palette.onCueWell;
    }

    signal clicked

    onCheckedChanged: internalChecked = checked

    readonly property real personalityRadius: {
        const cs = Appearance.personality.chipStyle;
        if (cs === "kawaii")
            return Math.round(height / 2);
        if (cs === "stepped")
            return 0;
        if (Appearance.personality.id === "neo")
            return 2;
        if (cs === "bezel")
            return Appearance.rounding.small;
        return Appearance.personality.effectiveRounding.normal;
    }

    radius: personalityRadius
    color: type === TextButton.Text ? "transparent" : root.disabled ? Signal.palette.sunken : internalChecked ? activeColour : inactiveColour
    border.width: type === TextButton.Text ? 0 : (root.disabled || VisualTokens.borderWidth > 1 || Appearance.personality.id === "neo" || Appearance.personality.id === "arcade" || !internalChecked ? VisualTokens.borderWidth : 0)
    border.color: root.internalChecked ? Signal.palette.ruleStrong : VisualTokens.softBorderColor

    implicitWidth: label.implicitWidth + horizontalPadding * 2
    implicitHeight: label.implicitHeight + verticalPadding * 2

    Interactive {
        id: stateLayer

        color: root.disabled ? Signal.palette.inkMuted : (root.internalChecked ? root.activeOnColour : root.inactiveOnColour)
        disabled: root.disabled

        function onClicked(): void {
            if (root.toggle)
                root.internalChecked = !root.internalChecked;
            root.clicked();
        }
    }

    StyledText {
        id: label

        anchors.centerIn: parent
        color: root.disabled ? Signal.palette.inkMuted : (root.internalChecked ? root.activeOnColour : root.inactiveOnColour)
    }

    Behavior on radius {
        Anim {}
    }
}
