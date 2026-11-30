pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.config
import Quickshell
import QtQuick

// Centered modal panel hosting the shell layout picker.
// Toggled via `visibilities.layoutPicker` (IPC: `drawers toggle layoutPicker`).
Item {
    id: root

    required property PersistentProperties visibilities
    required property var panels

    readonly property bool shouldBeActive: root.visibilities.layoutPicker
    readonly property real nonAnimWidth: content.item?.implicitWidth ?? 0
    readonly property real nonAnimHeight: content.item?.implicitHeight ?? 0

    function _syncRetained(): void {
        if (!shouldBeActive && width <= 0 && height <= 0 && content.opacity <= 0)
            content.retained = false;
    }

    visible: (width > 0 && height > 0) || content.opacity > 0
    implicitWidth: 0
    implicitHeight: 0

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            content.retained = true;
        else
            _syncRetained();
    }
    onWidthChanged: _syncRetained()
    onHeightChanged: _syncRetained()

    states: State {
        name: "visible"
        when: root.shouldBeActive

        PropertyChanges {
            root.implicitWidth: root.nonAnimWidth
            root.implicitHeight: root.nonAnimHeight
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            MotionAnim {
                target: root
                properties: "implicitWidth,implicitHeight"
                kind: "settle"
            }
        },
        Transition {
            from: "visible"
            to: ""

            MotionAnim {
                target: root
                properties: "implicitWidth,implicitHeight"
                kind: "exit"
                speed: "brief"
            }
        }
    ]

    Loader {
        id: content

        anchors.centerIn: parent

        opacity: root.shouldBeActive ? 1 : 0
        onOpacityChanged: root._syncRetained()

        Behavior on opacity {
            NumberAnimation {
                duration: root.shouldBeActive ? Choreography.fadeIn : Choreography.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.shouldBeActive ? Choreography.curves.enter : Choreography.curves.exit
            }
        }

        property bool retained: false
        active: root.shouldBeActive || retained

        sourceComponent: Content {
            visibilities: root.visibilities
        }
    }
}
