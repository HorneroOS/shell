pragma ComponentBehavior: Bound

import qs.components
import qs.components.atmosphere
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import QtQuick

Item {
    id: root

    required property PersistentProperties visibilities
    required property var panels
    readonly property bool shouldBeActive: root.visibilities.session && Config.session.enabled
    readonly property real nonAnimWidth: content.implicitWidth

    function _syncRetained(): void {
        if (!shouldBeActive && width <= 0 && content.opacity <= 0)
            content.retained = false;
    }

    visible: width > 0 || content.opacity > 0
    implicitWidth: 0
    implicitHeight: content.implicitHeight

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            content.retained = true;
        else
            _syncRetained();
    }
    onWidthChanged: _syncRetained()

    states: State {
        name: "visible"
        when: root.shouldBeActive

        PropertyChanges {
            root.implicitWidth: root.nonAnimWidth
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            MotionAnim {
                target: root
                property: "implicitWidth"
                kind: "settle"
            }
        },
        Transition {
            from: "visible"
            to: ""

            MotionAnim {
                target: root
                property: "implicitWidth"
                kind: "exit"
                speed: "brief"
            }
        }
    ]

    AtmosphereTexture {
        topLeftRadius: VisualTokens.surfaceRadius
        topRightRadius: 0
        bottomLeftRadius: VisualTokens.surfaceRadius
        bottomRightRadius: 0
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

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

    // Atmosphere: warm lamp, soft inner light, vignette, grain (section 17).
    AtmosphereLayer {
        lampOrigin: "left"
        lampReach: 0.9
        topLeftRadius: VisualTokens.surfaceRadius
        topRightRadius: 0
        bottomLeftRadius: VisualTokens.surfaceRadius
        bottomRightRadius: 0
    }
}
