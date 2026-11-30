import qs.services
import qs.config
import qs.components.controls
import Quickshell.Widgets
import QtQuick

// Hover/pressed wash (signal-visual-language §8): hover and pressed are
// flat fills only — no ripple, no scale. `color` is the wash ink; the
// layer tints it at 8 % (hover) / 12 % (pressed) over the owner's fill.
// Opt-in keyboard/focus parity via `focusable: true` (`false` by default
// so parent controls or Interactive keep single Tab stops).
MouseArea {
    id: root

    property bool disabled
    property bool showHoverBackground: true
    property color color: Signal.palette.ink
    property real radius: parent?.radius ?? 0
    property alias rect: hoverLayer

    property bool focusable: false
    property string accessibleName: ""
    property string accessibleDescription: ""
    property int accessibleRole: Accessible.Button

    function onClicked(): void {
    }

    anchors.fill: parent

    enabled: !disabled
    focus: root.focusable && !root.disabled
    activeFocusOnTab: root.focusable && root.enabled && root.visible
    cursorShape: disabled ? undefined : Qt.PointingHandCursor
    hoverEnabled: true

    Accessible.role: (root.focusable || root.accessibleName !== "") ? root.accessibleRole : Accessible.NoRole
    Accessible.name: root.accessibleName
    Accessible.description: root.accessibleDescription

    onClicked: event => !disabled && onClicked(event)
    onActiveFocusChanged: {
        if (root.focusable && activeFocus)
            FocusMode.reportFocus(root.pressed);
    }
    onPressedChanged: {
        if (root.focusable && pressed)
            FocusMode.reportPointer();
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
        if (root.focusable && !root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (root.focusable && !root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }
    Keys.onSpacePressed: event => {
        if (root.focusable && !root.disabled) {
            root.clicked(null);
            event.accepted = true;
        }
    }

    // Plain ClippingRectangle, not StyledClippingRect: that one already
    // animates `color` (a Behavior on its shader's backgroundColor), and a
    // second Behavior here would register a second interceptor on the same
    // property ("Attempting to set another interceptor ... unsupported").
    ClippingRectangle {
        id: hoverLayer

        anchors.fill: parent

        color: Qt.alpha(root.color, root.disabled ? 0 : root.pressed ? 0.12 : (root.showHoverBackground && root.containsMouse) ? 0.08 : 0)
        radius: root.radius

        Behavior on color {
            CAnim {
                duration: Appearance.anim.durations.quick
                easing.bezierCurve: Appearance.anim.curves.standard
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.focusable
        sourceComponent: FocusRing {
            visible: root.focusable && root.visible && root.activeFocus && FocusMode.keyboard && root.enabled
            radius: root.radius + 2
        }
    }
}
