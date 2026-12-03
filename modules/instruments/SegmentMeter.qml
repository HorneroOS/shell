pragma ComponentBehavior: Bound

import qs.services
import QtQuick

// Discrete VU-style meter (Signal Bezel §6.2). `value` is 0..1; NaN (or
// `available: false`) renders every segment off — never invented data.
// Off `rule`; on `onColor` (default `ink`); above `threshold` `signal`;
// above `critical` (only when a real critical level exists) `alert`.
Item {
    id: root

    property real value: 0
    property bool available: true
    property int count: 24
    property bool vertical: false
    property real segmentWidth: 3
    property real segmentLength: 12
    property real gap: 2
    property real threshold: 0.85
    property real critical: 2
    property color onColor: Signal.palette.ink
    property color offColor: Signal.palette.rule
    property real peak: -1

    readonly property bool live: available && !isNaN(value)
    readonly property real clamped: live ? Math.max(0, Math.min(1, value)) : 0
    readonly property int lit: live ? Math.round(clamped * count) : 0
    readonly property bool continuousStyle: VisualTokens.meterStyle === "pill" || VisualTokens.meterStyle === "hairline"
    readonly property color fillColor: !live ? root.offColor : clamped > root.critical ? Signal.palette.alert : clamped > root.threshold ? Signal.palette.signal : (VisualTokens.meterStyle === "pill" ? Signal.palette.signal : root.onColor)

    implicitWidth: vertical ? segmentLength : count * segmentWidth + (count - 1) * gap
    implicitHeight: vertical ? count * segmentWidth + (count - 1) * gap : segmentLength

    Accessible.role: Accessible.ProgressBar
    Accessible.name: ""

    // Cozy / Kawaii pill bar & Quiet hairline bar (shares identical live data & thresholds).
    Rectangle {
        visible: root.continuousStyle
        anchors.verticalCenter: root.vertical ? undefined : parent.verticalCenter
        anchors.horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
        width: root.vertical ? (VisualTokens.meterStyle === "hairline" ? 4 : Math.max(6, root.segmentLength * 0.65)) : parent.width
        height: root.vertical ? parent.height : (VisualTokens.meterStyle === "hairline" ? 4 : Math.max(7, root.segmentLength * 0.65))
        radius: VisualTokens.meterStyle === "pill" ? Math.min(width, height) / 2 : 2
        color: Qt.alpha(root.offColor, 0.55)
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: root.vertical ? parent.width : Math.round(parent.width * root.clamped)
            height: root.vertical ? Math.round(parent.height * root.clamped) : parent.height
            radius: parent.radius
            color: root.fillColor
        }
    }

    Repeater {
        model: root.continuousStyle ? 0 : root.count

        Rectangle {
            required property int index

            readonly property real level: (index + 1) / root.count
            readonly property bool on: index < root.lit
            readonly property bool isPeak: root.live && root.peak >= 0 && index === Math.max(0, Math.round(root.peak * root.count) - 1)

            x: root.vertical ? 0 : index * (root.segmentWidth + root.gap)
            y: root.vertical ? root.height - (index + 1) * root.segmentWidth - index * root.gap : 0
            width: root.vertical ? root.segmentLength : root.segmentWidth
            height: root.vertical ? root.segmentWidth : root.segmentLength
            color: !on && !isPeak ? root.offColor : level > root.critical ? Signal.palette.alert : level > root.threshold ? Signal.palette.signal : root.onColor
        }
    }
}
