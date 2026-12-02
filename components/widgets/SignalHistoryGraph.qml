pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.config
import qs.services
import Quickshell
import QtQuick
import QtQuick.Shapes

// Clean-room Signal GPU history curve backed by historygraph.frag.qsb.
// Supports up to 64 normalized samples with <=700ms OutCubic smooth scrolling
// on sample push, zero idle animations when settled or hidden, Dark/Light
// legibility via Signal.palette, and a Shape software fallback.
Item {
    id: root

    property var samples: []
    property int window: 30
    property real maxValue: 1.0
    property color lineColor: Signal.palette.phosphor
    property color fillTopColor: Qt.alpha(root.lineColor, (Signal.light ? 0.22 : 0.28) * (0.7 + 0.3 * VisualTokens.crestContrast))
    property color fillBottomColor: Qt.alpha(root.lineColor, 0.02)
    property color gridColor: Qt.alpha(Signal.palette.ruleStrong, Signal.light ? 0.45 : 0.6)
    property color bgColor: Signal.palette.sunken
    property real strokeWidth: Math.max(1.25, VisualTokens.strokeWidth * 0.8)
    property string accessibleName: ""

    property real _scrollShift: 0
    property var _buffered: []
    property var _prevNorm: []
    property bool _ready: false
    property matrix4x4 _mat0: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    property matrix4x4 _mat1: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    property matrix4x4 _mat2: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    property matrix4x4 _mat3: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)

    readonly property int effectiveCapacity: Math.max(2, Math.min(63, root.window))
    readonly property bool useShader: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null && shader.status !== ShaderEffect.Error

    function _packMatrix(arr: var, offset: int): matrix4x4 {
        const v = i => (offset + i < arr.length ? arr[offset + i] : 0);
        return Qt.matrix4x4(
            v(0), v(1), v(2), v(3),
            v(4), v(5), v(6), v(7),
            v(8), v(9), v(10), v(11),
            v(12), v(13), v(14), v(15)
        );
    }

    function _sliceMatches(a: var, aStart: int, b: var, bStart: int, len: int): bool {
        for (let i = 0; i < len; i++) {
            if (Math.abs(a[aStart + i] - b[bStart + i]) > 1e-6)
                return false;
        }
        return true;
    }

    function _syncSamples(animateShift: bool): void {
        const src = Array.isArray(root.samples) ? root.samples : [];
        const denom = root.maxValue > 0 ? root.maxValue : 1.0;
        const cap = root.effectiveCapacity;
        const tailStart = Math.max(0, src.length - cap);
        const norm = [];
        for (let i = tailStart; i < src.length; i++) {
            const raw = Number(src[i]);
            norm.push(isFinite(raw) ? Math.max(0, Math.min(1, raw / denom)) : 0);
        }

        const prev = root._prevNorm;
        const unchanged = norm.length === prev.length && root._sliceMatches(norm, 0, prev, 0, norm.length);
        const appendPush = norm.length === prev.length + 1 && prev.length >= 1 && root._sliceMatches(norm, 0, prev, 0, prev.length);
        const rollingPush = !unchanged && norm.length === prev.length && norm.length >= 2 && root._sliceMatches(norm, 0, prev, 1, norm.length - 1);
        const pushed = animateShift && root._ready && root.visible && !Appearance.anim.reduced && Choreography.animated
            && norm.length >= 2 && (appendPush || rollingPush);

        let plotList = norm;
        if (pushed && rollingPush && norm.length >= cap)
            plotList = [prev[0]].concat(norm);

        if (plotList.length > 64)
            plotList = plotList.slice(plotList.length - 64);

        root._buffered = plotList;
        root._prevNorm = norm;

        root._mat0 = root._packMatrix(plotList, 0);
        root._mat1 = root._packMatrix(plotList, 16);
        root._mat2 = root._packMatrix(plotList, 32);
        root._mat3 = root._packMatrix(plotList, 48);

        if (pushed) {
            shiftAnim.stop();
            root._scrollShift = 1.0;
            shiftAnim.start();
        } else {
            shiftAnim.stop();
            root._scrollShift = 0.0;
        }
    }

    function _fallbackPoints(w: real, h: real): var {
        const data = root._buffered;
        const n = data.length;
        if (n === 0 || w <= 4 || h <= 4)
            return [];
        const px0 = 3;
        const py0 = 3;
        const plotW = Math.max(1, w - px0 * 2);
        const plotH = Math.max(1, h - py0 * 2);
        const stepX = plotW / Math.max(1, root.effectiveCapacity - 1);
        const rightX = w - px0;
        const out = [];
        for (let i = 0; i < n; i++) {
            const x = rightX - ((n - 1 - i) - root._scrollShift) * stepX;
            const y = h - py0 - data[i] * plotH;
            out.push(Qt.point(x, y));
        }
        return out;
    }

    implicitWidth: 240
    implicitHeight: 56

    Accessible.role: Accessible.StaticText
    Accessible.name: root.accessibleName

    onSamplesChanged: root._syncSamples(true)
    onMaxValueChanged: root._syncSamples(false)
    onWindowChanged: root._syncSamples(false)
    onVisibleChanged: {
        if (!root.visible) {
            shiftAnim.stop();
            root._scrollShift = 0.0;
        }
    }

    Component.onCompleted: {
        root._ready = true;
        root._syncSamples(false);
    }

    NumberAnimation {
        id: shiftAnim

        target: root
        property: "_scrollShift"
        from: 1.0
        to: 0.0
        duration: Math.min(700, Choreography.effectiveDuration(460))
        easing.type: Easing.OutCubic
    }

    Rectangle {
        anchors.fill: parent
        radius: VisualTokens.cornerRadius
        color: root.bgColor
        border.width: VisualTokens.borderWidth
        border.color: VisualTokens.borderColor
        clip: true

        ShaderEffect {
            id: shader

            anchors.fill: parent
            anchors.margins: VisualTokens.borderWidth
            visible: root.useShader
            fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/historygraph.frag.qsb`)

            property matrix4x4 samples0: root._mat0
            property matrix4x4 samples1: root._mat1
            property matrix4x4 samples2: root._mat2
            property matrix4x4 samples3: root._mat3
            property color lineColor: root.lineColor
            property color fillTopColor: root.fillTopColor
            property color fillBottomColor: root.fillBottomColor
            property color gridColor: root.gridColor
            property color bgColor: root.bgColor
            property size size: Qt.size(width, height)
            property real count: root._buffered.length
            property real capacity: root.effectiveCapacity
            property real shift: root._scrollShift
            property real strokeWidth: root.strokeWidth
            property real padX: 3.0
            property real padY: 3.0
        }

        // Software / non-shader fallback: 4-div Signal graticule + CurveRenderer polyline.
        Item {
            id: softwareFallback

            anchors.fill: parent
            anchors.margins: VisualTokens.borderWidth
            visible: !root.useShader
            clip: true

            Repeater {
                model: 3

                Rectangle {
                    required property int index

                    y: Math.round((index + 1) * softwareFallback.height / 4)
                    width: softwareFallback.width
                    height: 1
                    color: root.gridColor
                }
            }

            Repeater {
                model: 5

                Rectangle {
                    required property int index

                    x: Math.round((index + 1) * softwareFallback.width / 6)
                    width: 1
                    height: softwareFallback.height
                    color: root.gridColor
                }
            }

            Shape {
                id: fallbackShape

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: root.lineColor
                    strokeWidth: root.strokeWidth
                    fillColor: "transparent"
                    joinStyle: VisualTokens.trackStyle === "stepped" ? ShapePath.MiterJoin : ShapePath.RoundJoin
                    capStyle: VisualTokens.trackStyle === "stepped" ? ShapePath.SquareCap : ShapePath.RoundCap

                    PathPolyline {
                        path: root._fallbackPoints(fallbackShape.width, fallbackShape.height)
                    }
                }
            }
        }

        // Subtle inner top bevel when personality enables structural highlight.
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: VisualTokens.borderWidth
            height: 1
            visible: VisualTokens.bevelOpacity > 0
            color: Qt.alpha(Signal.palette.ink, VisualTokens.bevelOpacity * 0.25)
        }

        // Static scanlines overlay matching VisualTokens (GPU and software).
        Canvas {
            id: scanlineCanvas

            anchors.fill: parent
            anchors.margins: VisualTokens.borderWidth
            visible: root.visible && VisualTokens.scanlineIntensity > 0
            renderStrategy: Canvas.Cooperative
            onWidthChanged: if (visible) requestPaint()
            onHeightChanged: if (visible) requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            Connections {
                target: VisualTokens
                function onScanlineIntensityChanged(): void {
                    if (scanlineCanvas.visible)
                        scanlineCanvas.requestPaint();
                }
            }
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.fillStyle = Qt.alpha(Signal.palette.ink, VisualTokens.scanlineIntensity);
                for (let y = 0; y < height; y += 3)
                    ctx.fillRect(0, y, width, 1);
            }
        }
    }
}
