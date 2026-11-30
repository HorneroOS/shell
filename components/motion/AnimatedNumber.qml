pragma ComponentBehavior: Bound

import qs.components
import qs.config
import qs.services
import QtQuick

// Smoothly interpolates numeric readouts over Choreography.dataMs while
// keeping `value` (and any threshold color bindings on it) authoritative
// so intermediate frames never flash false critical thresholds.
Item {
    id: root

    property real value: 0
    property real displayValue: 0
    property int duration: Choreography.dataMs
    property var formatter: function (v) {
        return String(Math.round(v));
    }
    property string prefix: ""
    property string suffix: ""
    property bool tabular: true
    property bool mono: false
    property color color: Signal.palette.ink
    property int pointSize: Appearance.font.size.smaller
    property int fontWeight: Appearance.font.weight.regular
    property bool animateOnMount: false

    property bool _ready: false

    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight

    Component.onCompleted: {
        if (root.animateOnMount && !Choreography.reducedMotion && Choreography.animated && root.duration > 0) {
            root.displayValue = 0;
            valueAnim.from = 0;
            valueAnim.to = root.value;
            valueAnim.start();
        } else {
            root.displayValue = root.value;
        }
        root._ready = true;
    }

    onValueChanged: {
        if (!root._ready || Choreography.reducedMotion || !Choreography.animated || root.duration <= 0) {
            valueAnim.stop();
            root.displayValue = root.value;
            return;
        }
        valueAnim.stop();
        valueAnim.from = root.displayValue;
        valueAnim.to = root.value;
        valueAnim.start();
    }

    NumberAnimation {
        id: valueAnim

        target: root
        property: "displayValue"
        duration: root.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
    }

    StyledText {
        id: label

        anchors.centerIn: parent
        text: root.prefix + root.formatter(root.displayValue) + root.suffix
        tabular: root.tabular
        mono: root.mono
        color: root.color
        font.pointSize: root.pointSize
        font.weight: root.fontWeight
    }
}
