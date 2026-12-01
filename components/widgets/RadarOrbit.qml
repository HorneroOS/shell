pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.services
import QtQuick
import QtQuick.Shapes

// Concentric Signal radar orbit with visibility- and reduced-motion-gated
// scanning sweep beam and polar-positioned device/signal nodes.
Item {
    id: root

    property bool scanning: false
    property var nodes: []
    property int ringCount: 3
    property color ringColor: Signal.palette.rule
    property color sweepColor: Signal.palette.signal
    property color nodeColor: Signal.palette.signal
    property int sweepDurationMs: 2400
    property string accessibleName: qsTr("Signal radar")

    signal nodeClicked(int index, var node)

    readonly property real _cx: width / 2
    readonly property real _cy: height / 2
    readonly property real _maxRadius: Math.max(4, Math.min(width, height) * 0.46)

    implicitWidth: 160
    implicitHeight: 160

    Accessible.role: Accessible.Chart
    Accessible.name: root.accessibleName

    Shape {
        id: crosshairShape

        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        asynchronous: true

        // Crosshair axes.
        ShapePath {
            strokeWidth: 1
            strokeColor: Qt.alpha(root.ringColor, 0.7)
            fillColor: "transparent"

            PathMove {
                x: root._cx - root._maxRadius
                y: root._cy
            }
            PathLine {
                x: root._cx + root._maxRadius
                y: root._cy
            }
            PathMove {
                x: root._cx
                y: root._cy - root._maxRadius
            }
            PathLine {
                x: root._cx
                y: root._cy + root._maxRadius
            }
        }

    }

    // Concentric Signal rings. Each ring is its own Shape (an Item): a
    // Shape only accepts ShapePath children, so a Repeater cannot live
    // inside one — its delegate must be an Item.
    Repeater {
        model: Math.max(1, root.ringCount)

        Shape {
            id: ringShape

            required property int index

            readonly property real r: root._maxRadius * ((index + 1) / Math.max(1, root.ringCount))

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            asynchronous: true

            ShapePath {
                strokeWidth: 1
                strokeColor: root.ringColor
                fillColor: "transparent"

                PathAngleArc {
                    centerX: root._cx
                    centerY: root._cy
                    radiusX: ringShape.r
                    radiusY: ringShape.r
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }
    }

    // Scanning sweep beam, strictly gated so idle cost is 0%.
    Item {
        id: sweepRotor

        anchors.fill: parent
        visible: root.scanning && !Choreography.reducedMotion && Choreography.ambientIntensity > 0
        transformOrigin: Item.Center

        RotationAnimation {
            target: sweepRotor
            property: "rotation"
            from: 0
            to: 360
            duration: Math.max(600, Choreography.effectiveDuration(root.sweepDurationMs))
            loops: Animation.Infinite
            running: root.visible && root.scanning && !Choreography.reducedMotion && Choreography.ambientIntensity > 0
        }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            asynchronous: true

            ShapePath {
                strokeWidth: 0
                strokeColor: "transparent"
                fillGradient: ConicalGradient {
                    centerX: root._cx
                    centerY: root._cy
                    angle: 90
                    GradientStop {
                        position: 0.0
                        color: Qt.alpha(root.sweepColor, 0.32)
                    }
                    GradientStop {
                        position: 0.14
                        color: Qt.alpha(root.sweepColor, 0.04)
                    }
                    GradientStop {
                        position: 0.16
                        color: Qt.alpha(root.sweepColor, 0.0)
                    }
                    GradientStop {
                        position: 1.0
                        color: Qt.alpha(root.sweepColor, 0.0)
                    }
                }

                PathAngleArc {
                    centerX: root._cx
                    centerY: root._cy
                    radiusX: root._maxRadius
                    radiusY: root._maxRadius
                    startAngle: -90
                    sweepAngle: 56
                }
                PathLine {
                    x: root._cx
                    y: root._cy
                }
            }

            ShapePath {
                strokeWidth: 1.5
                strokeColor: Qt.alpha(root.sweepColor, 0.85)
                fillColor: "transparent"

                PathMove {
                    x: root._cx
                    y: root._cy
                }
                PathLine {
                    x: root._cx
                    y: root._cy - root._maxRadius
                }
            }
        }
    }

    // Polar-positioned signal / device nodes.
    Repeater {
        model: root.nodes ?? []

        Item {
            id: nodeItem

            required property int index
            required property var modelData

            readonly property real angleRad: ((modelData?.angle ?? 0) - 90) * Math.PI / 180
            readonly property real dist: Math.max(0, Math.min(1, modelData?.distance ?? 0.5)) * root._maxRadius
            readonly property bool active: modelData?.active === true
            readonly property color dotColor: modelData?.color ?? (active ? root.nodeColor : Signal.palette.cue)
            readonly property string label: modelData?.label ?? qsTr("Node %1").arg(index + 1)

            width: 24
            height: 24
            x: root._cx + Math.cos(angleRad) * dist - width / 2
            y: root._cy + Math.sin(angleRad) * dist - height / 2
            focus: true
            activeFocusOnTab: root.visible && root.enabled
            onActiveFocusChanged: {
                if (activeFocus)
                    FocusMode.reportFocus(nodePointer.pressed);
            }
            Keys.onTabPressed: event => FocusMode.handleTab(nodeItem, event, false)
            Keys.onBacktabPressed: event => FocusMode.handleTab(nodeItem, event, true)
            Keys.onReturnPressed: event => {
                root.nodeClicked(nodeItem.index, nodeItem.modelData);
                event.accepted = true;
            }
            Keys.onSpacePressed: event => {
                root.nodeClicked(nodeItem.index, nodeItem.modelData);
                event.accepted = true;
            }

            Accessible.role: Accessible.Button
            Accessible.name: nodeItem.label

            Rectangle {
                anchors.centerIn: parent
                width: nodeItem.active ? 12 : 9
                height: width
                radius: Appearance.rounding.full
                color: nodeItem.dotColor
                border.width: 1
                border.color: Signal.palette.ground
            }

            FocusRing {
                radius: Appearance.rounding.full
            }

            MouseArea {
                id: nodePointer

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.nodeClicked(nodeItem.index, nodeItem.modelData)
            }
        }
    }
}
