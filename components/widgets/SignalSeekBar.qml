pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.services
import Quickshell
import QtQuick

// Clean-room Signal waveform seekbar backed by seekbarwave.frag.qsb.
// Plays a subtle carrier wave while playing && visible && !Appearance.anim.reduced;
// decays smoothly to a razor-crisp flat bar when paused and stops its
// FrameAnimation completely (0% idle GPU/CPU cost). Includes a full software
// fallback, pointer click+drag scrubbing, hover reticle, and slider a11y.
FocusScope {
    id: root

    property real value: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0.02
    property bool playing: false
    property bool available: true
    property string accessibleName: ""
    property string valueText: ""
    property color waveColor: root.available ? Signal.palette.signal : Signal.palette.inkFaint
    property color glowColor: Qt.alpha(Signal.palette.glow, VisualTokens.glowWeight)
    property color trackColor: Signal.palette.ruleStrong
    property real amplitude: 0
    readonly property real visualStrokeWidth: VisualTokens.strokeWidth
    readonly property int visualCornerRadius: VisualTokens.cornerRadius
    readonly property int visualTrackHeight: Math.max(2, Math.round(root.visualStrokeWidth * 1.35))
    readonly property int visualTrackRadius: (VisualTokens.trackStyle === "stepped" || VisualTokens.trackStyle === "bezel") ? Math.min(1, root.visualCornerRadius) : Math.min(2, root.visualCornerRadius)

    signal moved(real value)

    property real _wavePhase: 0
    property real _scrubFraction: 0
    property bool _dragging: false
    property bool _settled: false
    readonly property real fraction: {
        if (root._dragging)
            return root._scrubFraction;
        return root.to > root.from ? Math.max(0, Math.min(1, (root.value - root.from) / (root.to - root.from))) : 0;
    }
    readonly property bool reading: Config.appearance.sliders.readout && (pointerArea.pressed || pointerArea.containsMouse || readoutTimer.running)
    readonly property bool waveAllowed: root.visible && root.available && !Appearance.anim.reduced && Choreography.ambientIntensity > 0
    readonly property real targetAmplitude: (root.playing && root.waveAllowed) ? Math.min(3.5, Math.max(1.8, root.height * 0.22)) * Choreography.ambientIntensity : 0
    readonly property bool useShader: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null && !Appearance.anim.reduced && shader.status !== ShaderEffect.Error

    function nudge(): void {
        readoutTimer.restart();
    }

    function _commitFraction(f: real): void {
        const clamped = Math.max(0, Math.min(1, f));
        root._scrubFraction = clamped;
        const nextVal = root.from + clamped * (root.to - root.from);
        root.moved(nextVal);
        root.nudge();
    }

    function _syncAmplitude(): void {
        if (!root.visible || Appearance.anim.reduced || !Choreography.animated) {
            ampAnim.stop();
            root.amplitude = 0;
            return;
        }
        ampAnim.stop();
        ampAnim.from = root.amplitude;
        ampAnim.to = root.targetAmplitude;
        ampAnim.start();
    }

    implicitWidth: 200
    implicitHeight: 16
    activeFocusOnTab: root.enabled

    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(pointerArea.pressed);
    }

    onTargetAmplitudeChanged: {
        if (root._settled)
            root._syncAmplitude();
    }

    onVisibleChanged: {
        if (!root.visible) {
            ampAnim.stop();
            root.amplitude = 0;
            waveAnim.stop();
        } else if (root._settled) {
            root._syncAmplitude();
        }
    }

    Component.onCompleted: {
        root._settled = true;
        root.amplitude = root.targetAmplitude;
    }

    Accessible.role: Accessible.Slider
    Accessible.name: root.accessibleName
    Accessible.description: root.valueText !== "" ? root.valueText : `${Math.round(root.fraction * 100)} %`
    Accessible.focusable: true
    Accessible.onIncreaseAction: {
        if (root.enabled)
            root._commitFraction(root.fraction + root.stepSize);
    }
    Accessible.onDecreaseAction: {
        if (root.enabled)
            root._commitFraction(root.fraction - root.stepSize);
    }

    Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)
    Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)
    Keys.onLeftPressed: event => {
        if (!root.enabled)
            return;
        root._commitFraction(root.fraction - root.stepSize);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        if (!root.enabled)
            return;
        root._commitFraction(root.fraction + root.stepSize);
        event.accepted = true;
    }
    Keys.onPressed: event => {
        if (!root.enabled)
            return;
        if (event.key === Qt.Key_PageUp) {
            root._commitFraction(root.fraction + Math.max(0.1, root.stepSize * 2));
            event.accepted = true;
        } else if (event.key === Qt.Key_PageDown) {
            root._commitFraction(root.fraction - Math.max(0.1, root.stepSize * 2));
            event.accepted = true;
        } else if (event.key === Qt.Key_Home) {
            root._commitFraction(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            root._commitFraction(1);
            event.accepted = true;
        }
    }

    Timer {
        id: readoutTimer

        interval: Math.max(100, Config.appearance.sliders.readoutHold)
    }

    NumberAnimation {
        id: ampAnim

        target: root
        property: "amplitude"
        duration: Choreography.effectiveDuration(460)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
    }

    FrameAnimation {
        id: waveAnim

        running: root.visible && ((root.playing && root.waveAllowed) || root.amplitude > 0.001) && !Appearance.anim.reduced && root.useShader
        // 20 full turns is an exact period for both fundamental (1x) and secondary (0.65x -> 13 turns).
        onTriggered: root._wavePhase = (root._wavePhase + frameTime * 4.2) % (Math.PI * 40.0)
    }

    ShaderEffect {
        id: shader

        anchors.fill: parent
        visible: root.useShader
        fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/seekbarwave.frag.qsb`)

        property color waveColor: root.waveColor
        property color glowColor: root.glowColor
        property color trackColor: root.trackColor
        property size size: Qt.size(width, height)
        property real progress: root.fraction
        property real phase: root._wavePhase
        property real amplitude: root.amplitude
        property real strokeWidth: root.visualStrokeWidth
        property real wavelength: VisualTokens.trackStyle === "calibrated" ? 24.0 : 26.0
        property real pad: 3.0
        property real available: root.available ? 1.0 : 0.0
    }

    // Software / reduced-motion crisp Signal progress bar fallback.
    Item {
        id: softwareFallback

        readonly property real pad: 3
        readonly property real span: Math.max(1, width - pad * 2)

        anchors.fill: parent
        visible: !root.useShader

        Rectangle {
            x: softwareFallback.pad
            y: Math.round((parent.height - height) / 2)
            width: softwareFallback.span
            height: root.visualTrackHeight
            radius: root.visualTrackRadius
            color: root.trackColor
        }

        Rectangle {
            x: softwareFallback.pad
            y: Math.round((parent.height - height) / 2)
            width: Math.round(softwareFallback.span * root.fraction)
            height: root.visualTrackHeight
            radius: root.visualTrackRadius
            visible: root.available && root.fraction > 0.001
            color: root.waveColor
        }
    }

    // Playhead reticle thumb (highlights on hover/drag/focus).
    Rectangle {
        id: thumbReticle

        readonly property real pad: 3
        readonly property real span: Math.max(1, root.width - pad * 2)
        readonly property bool active: root._dragging || pointerArea.containsMouse || root.activeFocus

        Accessible.ignored: true
        visible: root.available && root.width > 12
        x: Math.round(pad + span * root.fraction - width / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: active ? 4 : 2
        height: active ? Math.min(root.height, 14) : Math.min(root.height - 2, 10)
        radius: VisualTokens.trackStyle === "stepped" ? 0 : Math.min(2, root.visualCornerRadius)
        color: active ? Signal.palette.ink : root.waveColor
        border.width: active ? VisualTokens.borderWidth : 0
        border.color: Signal.palette.signal
    }

    // Compact live readout pill above the playhead during hover/scrub/nudge.
    Rectangle {
        id: readoutPill

        Accessible.ignored: true
        visible: root.enabled && root.reading && root.valueText !== ""
        x: Math.max(0, Math.min(root.width - width, thumbReticle.x + thumbReticle.width / 2 - width / 2))
        y: -height - 4
        width: readoutLabel.implicitWidth + 10
        height: readoutLabel.implicitHeight + 4
        radius: root.visualCornerRadius
        color: Signal.palette.signal
        border.width: VisualTokens.borderWidth
        border.color: Signal.palette.ruleStrong
        z: 4

        StyledText {
            id: readoutLabel

            anchors.centerIn: parent
            mono: true
            tabular: true
            text: root.valueText
            font.pointSize: Math.max(7, Appearance.font.size.small - 1)
            font.weight: Appearance.font.weight.medium
            color: Signal.palette.onSignal
        }
    }

    FocusRing {
        radius: root.visualCornerRadius
    }

    MouseArea {
        id: pointerArea

        anchors.fill: parent
        anchors.margins: -3
        enabled: root.enabled
        hoverEnabled: true
        preventStealing: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPressed: mouse => {
            root.forceActiveFocus(Qt.MouseFocusReason);
            root._dragging = true;
            const localX = mouse.x - 3 - 3;
            const span = Math.max(1, root.width - 6);
            root._commitFraction(localX / span);
        }
        onPositionChanged: mouse => {
            if (!root._dragging || !(mouse.buttons & Qt.LeftButton))
                return;
            const localX = mouse.x - 3 - 3;
            const span = Math.max(1, root.width - 6);
            root._commitFraction(localX / span);
        }
        onReleased: {
            root._dragging = false;
        }
        onCanceled: {
            root._dragging = false;
        }
    }
}
