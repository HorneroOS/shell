pragma ComponentBehavior: Bound

import qs.components
import qs.components.effects
import qs.components.motion
import qs.config
import qs.services
import QtQuick
import QtQuick.Shapes

// Optional rotating vinyl disc with circular OpacityMask album art via
// CrossfadeImage, groove/spindle Shape overlay, strictly gated infinite spin,
// and graceful coast-to-stop settle on pause.
Item {
    id: root

    property url source: ""
    property bool playing: false
    property bool spinEnabled: Config.dashboard.vinylMode
    property real rpm: 12
    property string accessibleName: qsTr("Album disc")

    property real _restAngle: 0
    property bool _wasSpinning: false

    readonly property bool shouldSpin: root.visible && root.playing && root.spinEnabled && !Choreography.reducedMotion && Choreography.ambientIntensity > 0

    implicitWidth: 120
    implicitHeight: 120

    Accessible.role: Accessible.Graphic
    Accessible.name: root.accessibleName

    onShouldSpinChanged: {
        if (shouldSpin) {
            settleAnim.stop();
            root._wasSpinning = true;
        } else if (root._wasSpinning && root.visible && root.spinEnabled && !Choreography.reducedMotion && Choreography.ambientIntensity > 0) {
            root._wasSpinning = false;
            settleAnim.from = settleRotor.rotation;
            settleAnim.to = settleRotor.rotation + 14;
            settleAnim.start();
        } else {
            root._wasSpinning = false;
        }
    }

    NumberAnimation {
        id: settleAnim

        target: settleRotor
        property: "rotation"
        duration: Choreography.medium
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
    }

    Item {
        id: settleRotor

        anchors.fill: parent
        transformOrigin: Item.Center

        Item {
            id: rotor

            anchors.fill: parent
            transformOrigin: Item.Center

            RotationAnimation {
                id: spinAnim

                target: rotor
                property: "rotation"
                from: root._restAngle
                to: root._restAngle + 360
                duration: Math.round(60000 / Math.max(1, root.rpm))
                loops: Animation.Infinite
                running: root.visible && root.playing && root.spinEnabled && !Choreography.reducedMotion && Choreography.ambientIntensity > 0
                onStopped: root._restAngle = rotor.rotation % 360
            }

            // Outer vinyl disc plate.
            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.full
                color: Signal.palette.sunken
                border.width: 1
                border.color: Signal.palette.ruleStrong
            }

            // Vinyl grooves rendered via CurveRenderer. Each groove is
            // its own Shape (an Item): a Shape only accepts ShapePath
            // children, so a Repeater cannot live inside one — its
            // delegate must be an Item (same pattern as RadarOrbit).
            Repeater {
                model: [0.45, 0.39, 0.33]

                Shape {
                    id: grooveShape

                    required property real modelData

                    readonly property real r: Math.min(root.width, root.height) * modelData

                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    asynchronous: true

                    ShapePath {
                        strokeWidth: 1
                        strokeColor: Qt.alpha(Signal.palette.ruleStrong, 0.45)
                        fillColor: "transparent"

                        PathAngleArc {
                            centerX: root.width / 2
                            centerY: root.height / 2
                            radiusX: grooveShape.r
                            radiusY: grooveShape.r
                            startAngle: 0
                            sweepAngle: 360
                        }
                    }
                }
            }

            // Circular center album artwork masked via OpacityMask.
            Item {
                id: artMaskHost

                anchors.centerIn: parent
                width: Math.max(16, Math.round(parent.width * 0.56))
                height: width

                layer.enabled: true
                layer.smooth: true
                layer.effect: OpacityMask {
                    maskSource: circleMask
                }

                CrossfadeImage {
                    anchors.fill: parent
                    source: root.source
                    sourceSize: Qt.size(Math.max(64, artMaskHost.width * 2), Math.max(64, artMaskHost.height * 2))
                }
            }

            Rectangle {
                id: circleMask

                anchors.centerIn: parent
                width: artMaskHost.width
                height: artMaskHost.height
                radius: Appearance.rounding.full
                visible: false
                layer.enabled: true
            }

            // Center spindle ring & pin.
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(8, Math.round(parent.width * 0.13))
                height: width
                radius: Appearance.rounding.full
                color: Signal.palette.ground
                border.width: 2
                border.color: Signal.palette.signal
            }
        }
    }
}
