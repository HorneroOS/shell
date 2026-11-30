pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.services
import Quickshell
import QtQuick

// Circular liquid-meniscus volume/level gauge backed by liquidwave.frag.qsb.
// Wave motion decays to zero amplitude after ~1.1s so idle cost is 0%.
Item {
    id: root

    property real value: 0.5
    property bool muted: false
    property real stepSize: 0.05
    property bool showReadout: true
    property color fillColor: root.muted ? Signal.palette.inkFaint : Signal.palette.signal
    property color crestColor: root.muted ? Signal.palette.inkMuted : Signal.palette.glow
    property color bgColor: Signal.palette.sunken
    property color borderColor: root.activeFocus && FocusMode.keyboard ? Signal.palette.focus : Signal.palette.ruleStrong
    property string accessibleName: qsTr("Volume level")
    property bool waveActive: false

    signal valueModified(real newValue)
    signal muteToggled

    property real _animatedLevel: Math.max(0, Math.min(1, value))
    property real _wavePhase: 0
    property real _waveAmp: 0
    property bool _ready: false
    property bool _dragging: false
    property real _dragStartY: 0
    property bool _dragMoved: false

    implicitWidth: 64
    implicitHeight: 64
    focus: true
    activeFocusOnTab: root.enabled

    Accessible.role: Accessible.Slider
    Accessible.name: root.accessibleName
    Accessible.description: root.muted ? qsTr("Muted") : qsTr("%1%").arg(Math.round(root.value * 100))

    function _clampValue(v: real): real {
        return Math.max(0, Math.min(1, v));
    }

    function _commitValue(v: real): void {
        const next = root._clampValue(v);
        root.valueModified(next);
        root._triggerWave();
    }

    function _triggerWave(): void {
        if (!root.visible || Choreography.reducedMotion || Choreography.ambientIntensity <= 0) {
            root.waveActive = false;
            root._waveAmp = 0;
            ampDecayAnim.stop();
            return;
        }
        root._waveAmp = 0.045 * Choreography.ambientIntensity;
        root.waveActive = true;
        ampDecayAnim.restart();
    }

    Component.onCompleted: {
        root._animatedLevel = root._clampValue(root.value);
        root._ready = true;
    }

    onValueChanged: {
        const clamped = root._clampValue(root.value);
        if (!root._ready || Choreography.reducedMotion || !Choreography.animated) {
            levelAnim.stop();
            root._animatedLevel = clamped;
            return;
        }
        levelAnim.stop();
        levelAnim.from = root._animatedLevel;
        levelAnim.to = clamped;
        levelAnim.start();
        root._triggerWave();
    }

    onMutedChanged: {
        if (root._ready)
            root._triggerWave();
    }

    onVisibleChanged: {
        if (!root.visible) {
            ampDecayAnim.stop();
            root.waveActive = false;
            root._waveAmp = 0;
        }
    }

    Keys.onUpPressed: event => {
        root._commitValue(root.value + root.stepSize);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        root._commitValue(root.value + root.stepSize);
        event.accepted = true;
    }
    Keys.onDownPressed: event => {
        root._commitValue(root.value - root.stepSize);
        event.accepted = true;
    }
    Keys.onLeftPressed: event => {
        root._commitValue(root.value - root.stepSize);
        event.accepted = true;
    }
    Keys.onSpacePressed: event => {
        root.muteToggled();
        event.accepted = true;
    }

    NumberAnimation {
        id: levelAnim

        target: root
        property: "_animatedLevel"
        duration: Choreography.quick
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
    }

    NumberAnimation {
        id: phaseAnim

        target: root
        property: "_wavePhase"
        from: 0
        to: Math.PI * 2
        duration: 1400
        loops: Animation.Infinite
        running: root.visible && root.waveActive && !Choreography.reducedMotion && Choreography.ambientIntensity > 0
    }

    NumberAnimation {
        id: ampDecayAnim

        target: root
        property: "_waveAmp"
        to: 0
        duration: 1100
        easing.type: Easing.OutQuad
        onFinished: root.waveActive = false
    }

    ShaderEffect {
        id: shader

        anchors.fill: parent
        fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/liquidwave.frag.qsb`)

        property color fillColor: root.fillColor
        property color crestColor: root.crestColor
        property color bgColor: root.bgColor
        property color borderColor: root.borderColor
        property size size: Qt.size(width, height)
        property real level: root._animatedLevel
        property real phase: root._wavePhase
        property real amplitude: root._waveAmp
        property real muted: root.muted ? 1.0 : 0.0
    }

    StyledText {
        anchors.centerIn: parent
        visible: root.showReadout
        text: root.muted ? qsTr("Mute") : `${Math.round(root.value * 100)}%`
        tabular: true
        mono: true
        font.pointSize: Appearance.font.size.small
        font.weight: Appearance.font.weight.strong
        color: Signal.palette.ink
    }

    FocusRing {
        radius: Appearance.rounding.full
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPressed: mouse => {
            root.forceActiveFocus(Qt.MouseFocusReason);
            if (mouse.button === Qt.RightButton) {
                root.muteToggled();
                return;
            }
            root._dragging = true;
            root._dragMoved = false;
            root._dragStartY = mouse.y;
        }
        onPositionChanged: mouse => {
            if (!root._dragging || !(mouse.buttons & Qt.LeftButton))
                return;
            if (Math.abs(mouse.y - root._dragStartY) > 3)
                root._dragMoved = true;
            if (root._dragMoved && height > 0)
                root._commitValue(1.0 - mouse.y / height);
        }
        onReleased: mouse => {
            if (root._dragging && !root._dragMoved && mouse.button === Qt.LeftButton && height > 0)
                root._commitValue(1.0 - mouse.y / height);
            root._dragging = false;
            root._dragMoved = false;
        }
        onCanceled: {
            root._dragging = false;
            root._dragMoved = false;
        }
        onWheel: wheel => {
            const delta = wheel.angleDelta.y > 0 ? root.stepSize : wheel.angleDelta.y < 0 ? -root.stepSize : 0;
            if (delta !== 0)
                root._commitValue(root.value + delta);
            wheel.accepted = true;
        }
    }
}
