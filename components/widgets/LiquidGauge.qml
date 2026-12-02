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
    readonly property bool useShader: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null && shader.status !== ShaderEffect.Error

    implicitWidth: 64
    implicitHeight: 64
    focus: true
    activeFocusOnTab: root.enabled
    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(pointerArea.pressed);
    }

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

    Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)
    Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_PageUp) {
            root._commitValue(root.value + Math.max(0.1, root.stepSize * 2));
            event.accepted = true;
        } else if (event.key === Qt.Key_PageDown) {
            root._commitValue(root.value - Math.max(0.1, root.stepSize * 2));
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            root._commitValue(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            root._commitValue(1);
            event.accepted = true;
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
        duration: Math.max(400, Choreography.effectiveDuration(1400))
        loops: Animation.Infinite
        running: root.visible && root.waveActive && !Choreography.reducedMotion && Choreography.ambientIntensity > 0
    }

    NumberAnimation {
        id: ampDecayAnim

        target: root
        property: "_waveAmp"
        to: 0
        duration: Choreography.effectiveDuration(1100)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
        onFinished: root.waveActive = false
    }

    ShaderEffect {
        id: shader

        anchors.fill: parent
        visible: root.useShader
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

    // Software/non-shader fallback vessel so offscreen and VM rendering stay crisp.
    Rectangle {
        id: softwareFallback

        readonly property real borderPx: Math.max(1, VisualTokens.borderWidth * 0.75 + 0.75)

        anchors.fill: parent
        visible: !root.useShader
        radius: VisualTokens.effectiveRounding.normal
        color: root.bgColor
        border.width: softwareFallback.borderPx
        border.color: root.borderColor
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: softwareFallback.borderPx
            anchors.rightMargin: softwareFallback.borderPx
            anchors.bottomMargin: softwareFallback.borderPx
            height: Math.max(0, Math.round((parent.height - softwareFallback.borderPx * 2) * root._animatedLevel))
            color: root.fillColor

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(1, Math.round(2 * VisualTokens.crestContrast))
                visible: root._animatedLevel > 0.02
                opacity: root.muted ? 0.5 : Math.max(0.55, VisualTokens.crestContrast)
                color: root.crestColor
            }
        }

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: softwareFallback.borderPx
            height: 1
            visible: VisualTokens.bevelOpacity > 0
            color: Qt.alpha(Signal.palette.ink, VisualTokens.bevelOpacity * 0.3)
        }
    }

    StyledRect {
        id: readoutPlate

        anchors.centerIn: parent
        visible: root.showReadout
        implicitWidth: readoutText.implicitWidth + Appearance.padding.small * 2
        implicitHeight: readoutText.implicitHeight + 4
        radius: VisualTokens.cornerRadius
        color: Qt.alpha(Signal.palette.panel, 0.94)
        border.width: VisualTokens.borderWidth
        border.color: VisualTokens.borderColor

        StyledText {
            id: readoutText

            anchors.centerIn: parent
            text: root.muted ? qsTr("Mute") : `${Math.round(root.value * 100)}%`
            tabular: true
            mono: true
            font.pointSize: Appearance.font.size.small
            font.weight: Appearance.font.weight.strong
            color: Signal.palette.ink
        }
    }

    FocusRing {
        radius: Appearance.rounding.full
    }

    MouseArea {
        id: pointerArea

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
