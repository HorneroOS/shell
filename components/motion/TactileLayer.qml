pragma ComponentBehavior: Bound

import qs.components.controls
import qs.config
import qs.services
import QtQuick

// Subtle tactile press-scale (0.97, Choreography.quick) and hover wrapper
// respecting Choreography.spatial (strict no-op scale under reduced motion).
// Opt-in keyboard/focus parity via `focusable: true` (`false` by default
// so callers that already wrap focusable controls keep a single Tab stop).
Item {
    id: root

    default property alias content: body.data

    property bool enabled: true
    property bool interactive: false
    property bool focusable: false
    property bool pressed: false
    property bool hovered: false
    property real pressScale: 0.97
    property real hoverScale: 1.0
    property real focusRadius: Appearance.rounding.small + 2
    property string accessibleName: ""
    property string accessibleDescription: ""
    property int accessibleRole: Accessible.Button

    property bool _keyPressed: false
    readonly property bool isPressed: root.pressed || root._keyPressed || (root.interactive && area.pressed)
    readonly property bool isHovered: root.hovered || (root.interactive && area.containsMouse)
    readonly property real activeScale: (root.enabled && Choreography.spatial) ? (root.isPressed ? root.pressScale : root.isHovered ? root.hoverScale : 1.0) : 1.0

    signal clicked

    implicitWidth: body.childrenRect.width
    implicitHeight: body.childrenRect.height

    focus: root.focusable && root.enabled
    activeFocusOnTab: root.focusable && root.enabled && root.visible

    Accessible.role: (root.interactive || root.focusable || root.accessibleName !== "") ? root.accessibleRole : Accessible.Grouping
    Accessible.name: root.accessibleName
    Accessible.description: root.accessibleDescription

    onActiveFocusChanged: {
        if (root.focusable && activeFocus)
            FocusMode.reportFocus(area.pressed);
    }

    Keys.onTabPressed: event => {
        if (root.focusable)
            FocusMode.handleTab(root, event, false);
    }
    Keys.onBacktabPressed: event => {
        if (root.focusable)
            FocusMode.handleTab(root, event, true);
    }
    Keys.onReturnPressed: event => {
        if (root.focusable && root.enabled) {
            root._keyPressed = true;
            root.clicked();
            Qt.callLater(() => { root._keyPressed = false; });
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (root.focusable && root.enabled) {
            root._keyPressed = true;
            root.clicked();
            Qt.callLater(() => { root._keyPressed = false; });
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: event => {
        if (root.focusable && root.enabled) {
            root._keyPressed = true;
            root.clicked();
            Qt.callLater(() => { root._keyPressed = false; });
            event.accepted = true;
        }
    }

    Item {
        id: body

        anchors.fill: parent
        scale: root.activeScale
        transformOrigin: Item.Center

        Behavior on scale {
            enabled: Choreography.spatial
            MotionAnim {
                kind: "standard"
                speed: "quick"
            }
        }
    }

    MouseArea {
        id: area

        anchors.fill: parent
        visible: root.interactive
        enabled: root.interactive && root.enabled
        hoverEnabled: root.interactive
        cursorShape: root.interactive && root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressedChanged: {
            if (root.focusable && pressed) {
                FocusMode.reportPointer();
                root.forceActiveFocus(Qt.MouseFocusReason);
            }
        }
        onClicked: root.clicked()
    }

    Loader {
        anchors.fill: parent
        active: root.focusable
        sourceComponent: FocusRing {
            visible: root.focusable && root.visible && root.activeFocus && FocusMode.keyboard && root.enabled
            radius: root.focusRadius
        }
    }
}
