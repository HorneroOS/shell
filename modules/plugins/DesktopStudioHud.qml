pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick

// Signal-styled Desktop Studio HUD.
// Always visible when Plugins.desktopEditing is true — including when the
// desktop currently has 0 widgets — so the user always has "+ Add Widget",
// snap toggle, global surface style, auto-arrange, reset/undo, and Done.
Rectangle {
    id: root

    required property bool hasContent
    required property bool deckWanted
    required property int noRoomCount
    required property bool drawerOpen
    required property bool canUndo
    required property real hostWidth

    signal toggleDrawerRequested
    signal autoArrangeRequested
    signal resetLayoutRequested
    signal undoRequested
    signal doneRequested

    readonly property var surfaceOrder: ["solid", "glass", "blur", "frosted", "clear"]
    readonly property string surfaceLabel: {
        const s = Config.plugins.desktopSurfaceStyle;
        if (s === "glass")
            return qsTr("Glass");
        if (s === "blur")
            return qsTr("Blur");
        if (s === "frosted")
            return qsTr("Frosted");
        if (s === "clear")
            return qsTr("Clear");
        return qsTr("Solid");
    }

    function cycleSurface(): void {
        const current = Config.plugins.desktopSurfaceStyle || "solid";
        const idx = root.surfaceOrder.indexOf(current);
        const next = root.surfaceOrder[(idx + 1) % root.surfaceOrder.length];
        Config.plugins.setDesktopSurfaceStyle(next);
    }

    readonly property bool compactLayout: root.hostWidth < 1180

    width: Math.min(Math.max(240, root.hostWidth - Appearance.padding.normal * 2), hudContent.implicitWidth + Appearance.padding.larger * 2)
    height: hudContent.implicitHeight + Appearance.padding.normal * 2
    radius: Appearance.rounding.small
    color: Signal.palette.lifted
    border.width: 1
    border.color: Signal.palette.ruleStrong
    z: 2000

    Column {
        id: hudContent

        anchors.centerIn: parent
        width: Math.min(root.hostWidth - Appearance.padding.larger * 4, Math.max(toolbarFlow.implicitWidth, emptyHint.visible ? emptyHint.implicitWidth : 0))
        spacing: Appearance.spacing.smaller

        Flow {
            id: toolbarFlow

            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, implicitWidth)
            spacing: Appearance.spacing.normal

            Rectangle {
                width: 2
                height: 24
                color: Signal.palette.cue
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                mono: true
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.ink
                text: qsTr("Desktop Studio")
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                visible: root.hasContent && root.hostWidth >= 1640
                text: qsTr("Arrows move · Ctrl+Arrows resize · Esc done")
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                visible: root.noRoomCount > 0
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.alert
                text: qsTr("%n hidden: no room", "", root.noRoomCount)
            }

            ToolbarButton {
                label: root.drawerOpen ? qsTr("Close drawer") : qsTr("+ Add Widget")
                active: root.drawerOpen
                onActivated: root.toggleDrawerRequested()
            }

            ToolbarButton {
                label: Config.plugins.desktopSnapGrid ? qsTr("Snap: 8px") : qsTr("Snap: Free")
                onActivated: Config.plugins.setDesktopSnapGrid(!Config.plugins.desktopSnapGrid)
            }

            ToolbarButton {
                visible: !root.deckWanted
                enabled: !Config.appearance.highContrast
                label: qsTr("Surface: %1").arg(Config.appearance.highContrast ? qsTr("Solid") : root.surfaceLabel)
                onActivated: root.cycleSurface()
            }

            ToolbarButton {
                visible: root.hasContent && !root.compactLayout
                label: qsTr("Auto-arrange")
                onActivated: root.autoArrangeRequested()
            }

            ToolbarButton {
                visible: root.hasContent
                label: qsTr("Reset layout")
                onActivated: root.resetLayoutRequested()
            }

            ToolbarButton {
                visible: root.canUndo
                label: qsTr("Undo")
                onActivated: root.undoRequested()
            }

            ToolbarButton {
                label: qsTr("Done")
                primary: true
                onActivated: root.doneRequested()
            }
        }

        StyledText {
            id: emptyHint

            anchors.horizontalCenter: parent.horizontalCenter
            visible: !root.hasContent
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            text: qsTr("No widgets on this screen yet — click + Add Widget to start.")
        }
    }

    component ToolbarButton: Rectangle {
        id: button

        property string label: ""
        property bool primary: false
        property bool active: false

        signal activated

        width: Math.max(24, buttonLabel.implicitWidth + Appearance.padding.larger * 2)
        height: 24
        implicitWidth: width
        implicitHeight: 24
        radius: Appearance.rounding.small
        opacity: button.enabled ? 1 : 0.45
        color: button.primary || button.active ? Signal.palette.signal : buttonArea.containsMouse ? Signal.palette.raised : Signal.palette.panel
        border.width: button.primary || button.active ? 0 : 1
        border.color: Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: button.label
        Accessible.onPressAction: {
            if (button.enabled)
                button.activated();
        }

        StyledText {
            id: buttonLabel

            anchors.centerIn: parent
            font.pointSize: Appearance.font.size.small
            font.weight: button.primary || button.active ? Font.Medium : Font.Normal
            color: button.primary || button.active ? Signal.palette.onSignal : Signal.palette.ink
            text: button.label
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: button.radius + 2
            color: "transparent"
            border.width: 2
            border.color: Signal.palette.focus
            visible: button.activeFocus && FocusMode.keyboard
        }

        MouseArea {
            id: buttonArea

            anchors.fill: parent
            enabled: button.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.activated()
        }
    }
}
