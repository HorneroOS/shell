pragma ComponentBehavior: Bound

import QtQuick

// Subtle tactile press-scale (0.97, Choreography.quick) and hover wrapper
// respecting Choreography.spatial (strict no-op scale under reduced motion).
Item {
    id: root

    default property alias content: body.data

    property bool enabled: true
    property bool interactive: false
    property bool pressed: false
    property bool hovered: false
    property real pressScale: 0.97
    property real hoverScale: 1.0
    property string accessibleName: ""
    property int accessibleRole: Accessible.Button

    readonly property bool isPressed: root.pressed || (root.interactive && area.pressed)
    readonly property bool isHovered: root.hovered || (root.interactive && area.containsMouse)
    readonly property real activeScale: (root.enabled && Choreography.spatial) ? (root.isPressed ? root.pressScale : root.isHovered ? root.hoverScale : 1.0) : 1.0

    signal clicked

    implicitWidth: body.childrenRect.width
    implicitHeight: body.childrenRect.height

    Accessible.role: root.interactive ? root.accessibleRole : Accessible.Grouping
    Accessible.name: root.accessibleName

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
        onClicked: root.clicked()
    }
}
