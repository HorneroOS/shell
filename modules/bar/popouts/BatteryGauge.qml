pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Animated circular power ring + layered charge tank for the bar battery popout:
// circular progress arc, smooth AnimatedNumber readouts (percentage, wattage,
// health) without flashing false low/critical thresholds on mount/update,
// semantic palette colours, and a charging sheen gated by reduced motion.
//
// Layered tank fill inspired by ItsXyzzy/caelestia-material-battery (GPL-3.0,
// https://github.com/ItsXyzzy/caelestia-material-battery): two layered
// copies of the content, the top one clipped to the fill. Hornero
// implementation on Appearance tokens.
ColumnLayout {
    id: root

    readonly property var device: UPower.displayDevice
    readonly property bool ready: root.device?.ready ?? false
    readonly property bool charging: [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(root.device.state)
    readonly property bool full: root.device.state === UPowerDeviceState.FullyCharged || (root.charging && Math.round(root.level * 100) >= 100)
    readonly property real level: Math.max(0, Math.min(1, root.device?.percentage ?? 0))
    // Threshold colour binds strictly to authoritative ready + level, never to
    // interpolated display values, preventing false critical flashes on load.
    readonly property bool low: root.ready && !root.charging && root.level <= 0.2
    readonly property bool reducedMotion: Appearance.anim.reduced || Appearance.anim.durations.scale <= 0
    readonly property bool hasWattage: (root.device?.changeRate ?? 0) > 0.05
    readonly property bool hasHealth: !!(root.device?.healthSupported && (root.device?.healthPercentage ?? 0) > 0)

    readonly property color fillColour: root.charging ? Signal.palette.phosphor : root.low ? Signal.palette.alert : Signal.palette.cue
    readonly property color trackColour: root.charging ? Qt.alpha(Signal.palette.phosphor, 0.22) : root.low ? Qt.alpha(Signal.palette.alert, 0.22) : Signal.palette.cueWell
    readonly property color onTrack: Signal.palette.ink
    readonly property color onFill: Signal.on(root.fillColour)

    readonly property string stateLabel: {
        if (!root.ready)
            return qsTr("Reading battery…");
        if (root.full)
            return qsTr("Fully charged");
        if (root.charging)
            return qsTr("Charging");
        if (root.low)
            return qsTr("Low battery");
        return qsTr("On battery");
    }

    readonly property string timeLabel: {
        if (root.full)
            return qsTr("Fully charged");
        const secs = UPower.onBattery ? root.device.timeToEmpty : root.device.timeToFull;
        if (!(secs > 0))
            return UPower.onBattery ? qsTr("Estimating time left…") : qsTr("Charging");
        const h = Math.floor(secs / 3600);
        const m = Math.floor(secs / 60) % 60;
        const dur = h > 0 ? (m > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1h").arg(h)) : qsTr("%1m").arg(Math.max(1, m));
        return UPower.onBattery ? qsTr("%1 left").arg(dur) : qsTr("%1 to full").arg(dur);
    }

    property real shownLevel: level
    property bool _mounted: false

    spacing: Appearance.spacing.smaller
    implicitWidth: Config.bar.sizes.batteryWidth

    Accessible.role: Accessible.ProgressBar
    Accessible.name: qsTr("Battery %1%, %2").arg(Math.round(root.level * 100)).arg(root.timeLabel)

    Component.onCompleted: {
        root.shownLevel = root.level;
        root._mounted = true;
    }

    Behavior on shownLevel {
        enabled: root._mounted && !root.reducedMotion && Choreography.animated
        MotionAnim {
            kind: "standard"
            speed: "medium"
        }
    }

    component Contents: Item {
        id: contents

        required property color textColour

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Appearance.padding.normal
            anchors.rightMargin: Appearance.padding.normal
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: root.timeLabel
                font.pointSize: Appearance.font.size.smaller
                font.weight: Appearance.font.weight.medium
                color: contents.textColour
                wrapMode: Text.Wrap
            }

            StyledText {
                text: `${Math.round(root.level * 100)}%`
                tabular: true
                mono: true
                font.pointSize: Appearance.font.size.smaller
                font.weight: Appearance.font.weight.strong
                color: contents.textColour
            }
        }
    }

    // Hero circular power ring + live UPower telemetry.
    RowLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.normal

        Item {
            id: ringHost

            Layout.preferredWidth: 84
            Layout.preferredHeight: 84

            Shape {
                id: ringShape

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                asynchronous: true

                readonly property real cx: width / 2
                readonly property real cy: height / 2
                readonly property real radius: Math.max(8, Math.min(width, height) / 2 - 6)

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.trackColour
                    strokeWidth: 7
                    capStyle: ShapePath.RoundCap

                    PathAngleArc {
                        centerX: ringShape.cx
                        centerY: ringShape.cy
                        radiusX: ringShape.radius
                        radiusY: ringShape.radius
                        startAngle: 0
                        sweepAngle: 360
                    }

                    Behavior on strokeColor {
                        CAnim {}
                    }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: root.fillColour
                    strokeWidth: 7
                    capStyle: ShapePath.RoundCap

                    PathAngleArc {
                        centerX: ringShape.cx
                        centerY: ringShape.cy
                        radiusX: ringShape.radius
                        radiusY: ringShape.radius
                        startAngle: -90
                        sweepAngle: 360 * root.shownLevel
                    }

                    Behavior on strokeColor {
                        CAnim {}
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: 0

                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: root.charging
                    name: "bolt"
                    size: Appearance.font.size.small
                    color: root.fillColour
                }

                AnimatedNumber {
                    anchors.horizontalCenter: parent.horizontalCenter
                    value: Math.round(root.level * 100)
                    suffix: "%"
                    tabular: true
                    mono: true
                    animateOnMount: false
                    pointSize: Appearance.font.size.larger
                    fontWeight: Appearance.font.weight.strong
                    color: root.low ? Signal.palette.alert : Signal.palette.ink
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small / 2

            StyledText {
                Layout.fillWidth: true
                text: root.stateLabel
                font.weight: Appearance.font.weight.medium
                color: root.low ? Signal.palette.alert : (root.charging ? Signal.palette.phosphor : Signal.palette.ink)
                wrapMode: Text.Wrap
            }

            RowLayout {
                visible: root.hasWattage
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                StyledText {
                    text: root.charging ? qsTr("Input:") : qsTr("Draw:")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                }

                AnimatedNumber {
                    value: root.device?.changeRate ?? 0
                    formatter: function (v) {
                        return v.toFixed(1);
                    }
                    suffix: " W"
                    tabular: true
                    mono: true
                    animateOnMount: false
                    pointSize: Appearance.font.size.small
                    fontWeight: Appearance.font.weight.medium
                    color: Signal.palette.ink
                }
            }

            RowLayout {
                visible: root.hasHealth
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                StyledText {
                    text: qsTr("Health:")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                }

                AnimatedNumber {
                    value: Math.round(root.device?.healthPercentage ?? 0)
                    suffix: "%"
                    tabular: true
                    mono: true
                    animateOnMount: false
                    pointSize: Appearance.font.size.small
                    fontWeight: Appearance.font.weight.medium
                    color: (root.device?.healthPercentage ?? 100) < 80 ? Signal.palette.signal : Signal.palette.phosphor
                }
            }
        }
    }

    // Layered charge tank bar with clipped color flip and charging sheen.
    StyledRect {
        id: tank

        Layout.fillWidth: true
        implicitHeight: 36
        radius: Appearance.rounding.large
        color: root.trackColour
        clip: true

        Contents {
            id: trackContents

            anchors.fill: parent
            textColour: root.onTrack
        }

        Rectangle {
            id: fill

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: tank.width * root.shownLevel
            radius: Appearance.rounding.small
            color: root.fillColour
            clip: true

            Behavior on color {
                CAnim {}
            }

            // Same content, clipped to the fill: the label changes colour
            // exactly at the fill edge.
            Contents {
                x: trackContents.x
                y: trackContents.y
                width: trackContents.width
                height: trackContents.height
                textColour: root.onFill
            }

            Rectangle {
                id: sheen

                visible: root.visible && root.charging && !root.reducedMotion && Choreography.ambientIntensity > 0
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(24, fill.width * 0.35)
                x: -width

                gradient: Gradient {
                    orientation: Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: Qt.alpha(root.onFill, 0)
                    }
                    GradientStop {
                        position: 0.5
                        color: Qt.alpha(root.onFill, 0.18)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.alpha(root.onFill, 0)
                    }
                }

                SequentialAnimation {
                    running: root.visible && root.charging && !root.reducedMotion && Choreography.ambientIntensity > 0
                    loops: Animation.Infinite

                    NumberAnimation {
                        target: sheen
                        property: "x"
                        from: -sheen.width
                        to: fill.width
                        duration: Appearance.anim.durations.scan * 2
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Choreography.curves.standard
                    }
                    PauseAnimation {
                        duration: Appearance.anim.durations.scan
                    }
                }
            }
        }
    }
}
