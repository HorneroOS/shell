pragma ComponentBehavior: Bound

import "../plugins/canvasguides.js" as CanvasGuides
import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.modules.instruments as Instruments
import qs.modules.plugins
import Hornero.Internal
import Hornero.Services
import Quickshell
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: root

    required property ShellScreen screen
    required property Item wallpaper
    property int insetLeft: -1
    property int insetRight: -1
    property int insetTop: -1
    property int insetBottom: -1
    property var peerRects: []
    property Item overlayParent: null

    signal beforeMutate
    signal activeGuidesChanged(var guides)
    signal undoRequested
    signal redoRequested

    readonly property Item shellBar: screen ? (Visibilities.bars.get(screen) ?? null) : null
    readonly property int frameInset: Config.border.frameEnabled ? Config.border.thickness : 0
    readonly property int barSpacing: Appearance.spacing.small * Config.background.visualiser.spacing
    readonly property bool isFloating: Config.background.visualiser.layoutMode === "floating"
    readonly property bool shouldBeActive: Config.background.visualiser.enabled && (!Config.background.visualiser.autoHide || Plugins.desktopEditing || (screen ? Compositor.hasOnlyFloatingWindowsOnScreen(screen) : false))
    property real offset: shouldBeActive ? 0 : (screen?.height ?? 0) * 0.2

    readonly property int effLeft: (root.insetLeft >= 0 ? root.insetLeft : (root.shellBar?.marginLeft ?? root.frameInset)) + (Config.bar.positionFor(root.screen?.name ?? "") === "left" ? root.barSpacing : 0)
    readonly property int effRight: (root.insetRight >= 0 ? root.insetRight : (root.shellBar?.marginRight ?? root.frameInset)) + (Config.bar.positionFor(root.screen?.name ?? "") === "right" ? root.barSpacing : 0)
    readonly property int effTop: (root.insetTop >= 0 ? root.insetTop : (root.shellBar?.marginTop ?? root.frameInset)) + (Config.bar.positionFor(root.screen?.name ?? "") === "top" ? root.barSpacing : 0)
    readonly property int effBottom: (root.insetBottom >= 0 ? root.insetBottom : (root.shellBar?.marginBottom ?? root.frameInset)) + (Config.bar.positionFor(root.screen?.name ?? "") === "bottom" ? root.barSpacing : 0)

    readonly property real safeW: Math.max(160, root.width - root.effLeft - root.effRight)
    readonly property real safeH: Math.max(96, root.height - root.effTop - root.effBottom)

    readonly property color resolvedBaseColor: {
        const role = Config.background.visualiser.colorRole;
        if (role === "signal")
            return Signal.palette.signal;
        if (role === "cue")
            return Signal.palette.cue;
        if (role === "ink")
            return Signal.palette.ink;
        if (role === "custom" && /^#[0-9a-fA-F]{6}$/.test(Config.background.visualiser.customColor || ""))
            return Config.background.visualiser.customColor;
        return Signal.palette.phosphor;
    }
    readonly property real resolvedOpacity: Math.max(0.1, Math.min(1.0, Config.background.visualiser.opacity || 0.6))
    readonly property int resolvedDirection: {
        const d = Config.background.visualiser.direction;
        if (d === "top")
            return SpectrumMeter.Down;
        if (d === "left")
            return SpectrumMeter.Right;
        if (d === "right")
            return SpectrumMeter.Left;
        return SpectrumMeter.Up;
    }
    readonly property bool segmentedStyle: Config.background.visualiser.style === "segmented"
    readonly property int resolvedBands: Config.background.visualiser.bands > 0 ? Math.max(16, Math.min(128, Config.background.visualiser.bands)) : 0

    property bool _dragging: false
    property bool _resizing: false
    property bool _inspectorOpen: false
    property real _liveX: 0
    property real _liveY: 0
    property real _liveW: 0
    property real _liveH: 0

    readonly property real floatW: Math.min(root.safeW, Math.max(240, root._resizing ? root._liveW : Config.background.visualiser.width))
    readonly property real floatH: Math.min(root.safeH, Math.max(96, root._resizing ? root._liveH : Config.background.visualiser.height))
    readonly property real floatX: root._dragging || root._resizing ? root._liveX : (root.effLeft + Math.round(Math.max(0, Math.min(1, Config.background.visualiser.fx)) * Math.max(0, root.safeW - root.floatW)))
    readonly property real floatY: root._dragging || root._resizing ? root._liveY : (root.effTop + Math.round(Math.max(0, Math.min(1, Config.background.visualiser.fy)) * Math.max(0, root.safeH - root.floatH)))

    Connections {
        target: Plugins
        function onDesktopEditingChanged(): void {
            if (!Plugins.desktopEditing) {
                root._inspectorOpen = false;
                root._dragging = false;
                root._resizing = false;
                root.activeGuidesChanged([]);
            }
        }
    }

    function _guideOptions(altBypass: bool): var {
        return {
            gridEnabled: Config.plugins.desktopSnapGrid,
            guidesEnabled: Config.plugins.desktopSnapGuides,
            gridSize: Config.plugins.desktopGridSize,
            threshold: CanvasGuides.SNAP_THRESHOLD,
            gap: CanvasGuides.STANDARD_GAP,
            safeMargin: Config.plugins.desktopSafeMargin,
            bypassSnap: altBypass === true
        };
    }

    function _persistFloating(relX: real, relY: real, w: real, h: real): void {
        const cw = Math.round(Math.max(240, Math.min(root.safeW, w)));
        const ch = Math.round(Math.max(96, Math.min(root.safeH, h)));
        const cx = Math.max(0, Math.min(Math.max(0, root.safeW - cw), relX));
        const cy = Math.max(0, Math.min(Math.max(0, root.safeH - ch), relY));
        const freeW = Math.max(1, root.safeW - cw);
        const freeH = Math.max(1, root.safeH - ch);
        Config.background.visualiser.layoutMode = "floating";
        Config.background.visualiser.width = cw;
        Config.background.visualiser.height = ch;
        Config.background.visualiser.fx = Math.round((root.safeW - cw <= 0 ? 0 : cx / freeW) * 10000) / 10000;
        Config.background.visualiser.fy = Math.round((root.safeH - ch <= 0 ? 0 : cy / freeH) * 10000) / 10000;
        Config.save();
    }

    function _nudge(dx: real, dy: real, resize: bool): void {
        root.beforeMutate();
        const curRelX = visEditFrame.x - root.effLeft;
        const curRelY = visEditFrame.y - root.effTop;
        const curW = root.isFloating ? root.floatW : Math.min(root.safeW, Config.background.visualiser.width);
        const curH = root.isFloating ? root.floatH : Math.min(root.safeH, Config.background.visualiser.height);
        if (resize)
            root._persistFloating(curRelX, curRelY, curW + dx, curH + dy);
        else
            root._persistFloating(curRelX + dx, curRelY + dy, curW, curH);
    }

    function resetToSplitBottom(): void {
        root.beforeMutate();
        Config.background.visualiser.layoutMode = "split-bottom";
        Config.save();
    }

    opacity: shouldBeActive ? 1 : 0

    Loader {
        anchors.fill: parent
        active: root.opacity > 0 && Config.background.visualiser.blur

        sourceComponent: MultiEffect {
            source: root.wallpaper
            maskSource: wrapper
            maskEnabled: true
            blurEnabled: true
            blur: 1
            blurMax: 32
            autoPaddingEnabled: false
        }
    }

    Item {
        id: wrapper

        anchors.fill: parent
        layer.enabled: root.opacity > 0 && Config.background.visualiser.blur

        Loader {
            anchors.fill: parent
            anchors.topMargin: root.offset
            anchors.bottomMargin: -root.offset

            active: root.opacity > 0

            sourceComponent: Item {
                ServiceRef {
                    service: Audio.cava
                }

                Item {
                    id: content

                    x: root.isFloating ? root.floatX : root.effLeft
                    y: root.isFloating ? root.floatY : root.effTop
                    width: root.isFloating ? root.floatW : Math.max(0, root.width - root.effLeft - root.effRight)
                    height: root.isFloating ? root.floatH : Math.max(0, root.height - root.effTop - root.effBottom)

                    Side {
                        content: content
                        floatingMode: root.isFloating
                    }
                    Side {
                        content: content
                        floatingMode: root.isFloating
                        isRight: true
                    }

                    Behavior on x {
                        enabled: !root._dragging && !root._resizing

                        Anim {}
                    }
                    Behavior on y {
                        enabled: !root._dragging && !root._resizing

                        Anim {}
                    }
                }
            }
        }
    }

    // Edit-mode drag & 8-way resize overlay for Visualiser.
    Item {
        id: visEditFrame

        visible: Plugins.desktopEditing && Config.background.visualiser.enabled
        x: root.isFloating ? root.floatX : root.effLeft
        y: root.isFloating ? root.floatY : (root.effTop + root.safeH * 0.6)
        width: root.isFloating ? root.floatW : root.safeW
        height: root.isFloating ? root.floatH : (root.safeH * 0.4)
        z: 1640
        activeFocusOnTab: Plugins.desktopEditing

        Accessible.role: Accessible.Pane
        Accessible.name: qsTr("Audio Visualiser")

        Keys.onPressed: event => {
            if (!Plugins.desktopEditing)
                return;
            if (event.key === Qt.Key_Escape) {
                if (root._inspectorOpen)
                    root._inspectorOpen = false;
                else
                    Plugins.setDesktopEditing(false);
                event.accepted = true;
                return;
            }
            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
            const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
            if (ctrl && event.key === Qt.Key_Z) {
                if (shift)
                    root.redoRequested();
                else
                    root.undoRequested();
                event.accepted = true;
                return;
            }
            if (ctrl && event.key === Qt.Key_Y) {
                root.redoRequested();
                event.accepted = true;
                return;
            }
            const step = shift ? 1 : Math.max(1, Config.plugins.desktopGridSize);
            if (event.key === Qt.Key_Left) {
                root._nudge(-step, 0, ctrl);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                root._nudge(step, 0, ctrl);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up) {
                root._nudge(0, -step, ctrl);
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                root._nudge(0, step, ctrl);
                event.accepted = true;
            } else if (event.key === Qt.Key_I || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root._inspectorOpen = !root._inspectorOpen;
                event.accepted = true;
            }
        }

        FocusRing {
            anchors.margins: -4
            radius: Appearance.rounding.small + 2
            visible: Plugins.desktopEditing && visEditFrame.activeFocus && FocusMode.keyboard
        }

        Shape {
            anchors.fill: parent
            anchors.margins: -2

            ShapePath {
                strokeColor: Signal.palette.cue
                strokeWidth: 1
                strokeStyle: ShapePath.DashLine
                dashPattern: [4, 3]
                fillColor: "transparent"
                startX: 0.5
                startY: 0.5

                PathLine {
                    x: visEditFrame.width + 3.5
                    y: 0.5
                }
                PathLine {
                    x: visEditFrame.width + 3.5
                    y: visEditFrame.height + 3.5
                }
                PathLine {
                    x: 0.5
                    y: visEditFrame.height + 3.5
                }
                PathLine {
                    x: 0.5
                    y: 0.5
                }
            }
        }

        MouseArea {
            id: visDragArea

            property real _startRelX: 0
            property real _startRelY: 0
            property bool _moved: false
            property bool _snapshotTaken: false
            property point _startMouse: Qt.point(0, 0)

            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            preventStealing: true

            onPressed: mouse => {
                visEditFrame.forceActiveFocus();
                visDragArea._startMouse = mapToItem(root, mouse.x, mouse.y);
                visDragArea._startRelX = visEditFrame.x - root.effLeft;
                visDragArea._startRelY = visEditFrame.y - root.effTop;
                visDragArea._moved = false;
                visDragArea._snapshotTaken = false;
                root._liveX = visEditFrame.x;
                root._liveY = visEditFrame.y;
                root._liveW = root.isFloating ? root.floatW : Math.min(root.safeW, Config.background.visualiser.width);
                root._liveH = root.isFloating ? root.floatH : Math.min(root.safeH, Config.background.visualiser.height);
                root._dragging = true;
            }
            onPositionChanged: mouse => {
                if (!root._dragging)
                    return;
                const p = mapToItem(root, mouse.x, mouse.y);
                if (!visDragArea._moved && Math.hypot(p.x - visDragArea._startMouse.x, p.y - visDragArea._startMouse.y) < 4)
                    return;
                if (!visDragArea._snapshotTaken) {
                    visDragArea._snapshotTaken = true;
                    root.beforeMutate();
                }
                visDragArea._moved = true;
                const w = root.isFloating ? root.floatW : Math.min(root.safeW, Config.background.visualiser.width);
                const h = root.isFloating ? root.floatH : Math.min(root.safeH, Config.background.visualiser.height);
                const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
                const snapped = CanvasGuides.computeDragGuides({
                    x: visDragArea._startRelX + p.x - visDragArea._startMouse.x,
                    y: visDragArea._startRelY + p.y - visDragArea._startMouse.y,
                    width: w,
                    height: h
                }, root.peerRects, {
                    width: root.safeW,
                    height: root.safeH
                }, root._guideOptions(altBypass));
                root._liveX = root.effLeft + snapped.x;
                root._liveY = root.effTop + snapped.y;
                root.activeGuidesChanged(snapped.guides);
                if (!root.isFloating) {
                    Config.background.visualiser.layoutMode = "floating";
                    Config.background.visualiser.width = Math.round(w);
                    Config.background.visualiser.height = Math.round(h);
                }
            }
            onReleased: {
                if (!root._dragging)
                    return;
                if (visDragArea._moved)
                    root._persistFloating(root._liveX - root.effLeft, root._liveY - root.effTop, root.floatW, root.floatH);
                root._dragging = false;
                visDragArea._moved = false;
                visDragArea._snapshotTaken = false;
                root.activeGuidesChanged([]);
            }
            onCanceled: {
                root._dragging = false;
                visDragArea._moved = false;
                visDragArea._snapshotTaken = false;
                root.activeGuidesChanged([]);
            }

            Accessible.role: Accessible.Grip
            Accessible.name: qsTr("Move Audio Visualiser")
        }

        // 7 additional resize handles (N, S, E, W, NW, NE, SW) for full 8-way resize.
        VisResizeHandle {
            edgeMask: ({ left: false, right: false, top: true, bottom: false })
            cursorShape: Qt.SizeVerCursor
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            height: 10
            accessibleName: qsTr("Resize Audio Visualiser top edge")
        }

        VisResizeHandle {
            edgeMask: ({ left: false, right: false, top: false, bottom: true })
            cursorShape: Qt.SizeVerCursor
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 20
            anchors.rightMargin: 24
            height: 10
            accessibleName: qsTr("Resize Audio Visualiser bottom edge")
        }

        VisResizeHandle {
            edgeMask: ({ left: true, right: false, top: false, bottom: false })
            cursorShape: Qt.SizeHorCursor
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.topMargin: 20
            anchors.bottomMargin: 20
            width: 10
            accessibleName: qsTr("Resize Audio Visualiser left edge")
        }

        VisResizeHandle {
            edgeMask: ({ left: false, right: true, top: false, bottom: false })
            cursorShape: Qt.SizeHorCursor
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.topMargin: 20
            anchors.bottomMargin: 24
            width: 10
            accessibleName: qsTr("Resize Audio Visualiser right edge")
        }

        VisResizeHandle {
            edgeMask: ({ left: true, right: false, top: true, bottom: false })
            cursorShape: Qt.SizeFDiagCursor
            anchors.left: parent.left
            anchors.top: parent.top
            width: 18
            height: 18
            accessibleName: qsTr("Resize Audio Visualiser top-left corner")
        }

        VisResizeHandle {
            edgeMask: ({ left: false, right: true, top: true, bottom: false })
            cursorShape: Qt.SizeBDiagCursor
            anchors.right: parent.right
            anchors.top: parent.top
            width: 18
            height: 18
            accessibleName: qsTr("Resize Audio Visualiser top-right corner")
        }

        VisResizeHandle {
            edgeMask: ({ left: true, right: false, top: false, bottom: true })
            cursorShape: Qt.SizeBDiagCursor
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: 18
            height: 18
            accessibleName: qsTr("Resize Audio Visualiser bottom-left corner")
        }

        // Bottom-right SE resize grip for floating Visualiser.
        MouseArea {
            id: visResizeGrip

            property real _startRelX: 0
            property real _startRelY: 0
            property real _startW: 0
            property real _startH: 0
            property point _startMouse: Qt.point(0, 0)

            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 24
            height: 24
            cursorShape: Qt.SizeFDiagCursor
            preventStealing: true

            onPressed: mouse => {
                visEditFrame.forceActiveFocus();
                visResizeGrip._startMouse = mapToItem(root, mouse.x, mouse.y);
                visResizeGrip._startRelX = visEditFrame.x - root.effLeft;
                visResizeGrip._startRelY = visEditFrame.y - root.effTop;
                visResizeGrip._startW = visEditFrame.width;
                visResizeGrip._startH = visEditFrame.height;
                root._liveX = visEditFrame.x;
                root._liveY = visEditFrame.y;
                root._liveW = visEditFrame.width;
                root._liveH = visEditFrame.height;
                root._resizing = true;
            }
            onPositionChanged: mouse => {
                if (!root._resizing)
                    return;
                const p = mapToItem(root, mouse.x, mouse.y);
                const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
                const res = CanvasGuides.computeResizeGuides({
                    x: visResizeGrip._startRelX,
                    y: visResizeGrip._startRelY,
                    width: visResizeGrip._startW,
                    height: visResizeGrip._startH
                }, {
                    left: false,
                    right: true,
                    top: false,
                    bottom: true
                }, p.x - visResizeGrip._startMouse.x, p.y - visResizeGrip._startMouse.y, 240, 96, root.peerRects, {
                    width: root.safeW,
                    height: root.safeH
                }, root._guideOptions(altBypass));
                root._liveX = root.effLeft + res.x;
                root._liveY = root.effTop + res.y;
                root._liveW = res.width;
                root._liveH = res.height;
                root.activeGuidesChanged(res.guides);
            }
            onReleased: {
                if (!root._resizing)
                    return;
                root.beforeMutate();
                root._persistFloating(root._liveX - root.effLeft, root._liveY - root.effTop, root._liveW, root._liveH);
                root._resizing = false;
                root.activeGuidesChanged([]);
            }
            onCanceled: {
                root._resizing = false;
                root.activeGuidesChanged([]);
            }

            Rectangle {
                x: parent.width - 12
                y: parent.height - 3
                width: 9
                height: 1
                color: Signal.palette.cue
            }

            Rectangle {
                x: parent.width - 3
                y: parent.height - 12
                width: 1
                height: 9
                color: Signal.palette.cue
            }

            Accessible.role: Accessible.Grip
            Accessible.name: qsTr("Resize Audio Visualiser")
        }

        Row {
            x: 0
            y: visEditFrame.y < 36 ? visEditFrame.height + 8 : -height - 8
            spacing: Appearance.spacing.small

            Rectangle {
                height: 24
                width: visLabel.implicitWidth + 12
                radius: Appearance.rounding.small
                color: Signal.palette.lifted
                border.width: 1
                border.color: Signal.palette.ruleStrong

                StyledText {
                    id: visLabel

                    anchors.centerIn: parent
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.ink
                    text: root.isFloating ? qsTr("Visualiser · %1 × %2").arg(Math.round(visEditFrame.width)).arg(Math.round(visEditFrame.height)) : qsTr("Visualiser · Split bottom")
                }
            }

            Rectangle {
                height: 24
                width: 24
                radius: Appearance.rounding.small
                color: root._inspectorOpen ? Signal.palette.signal : visInspMouse.containsMouse ? Signal.palette.raised : Signal.palette.lifted
                border.width: 1
                border.color: root._inspectorOpen ? Signal.palette.signal : Signal.palette.ruleStrong
                activeFocusOnTab: true

                Keys.onReturnPressed: event => {
                    root._inspectorOpen = !root._inspectorOpen;
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    root._inspectorOpen = !root._inspectorOpen;
                    event.accepted = true;
                }

                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Inspect Audio Visualiser")

                Glyph {
                    anchors.centerIn: parent
                    name: "adjustments"
                    size: Appearance.font.size.small
                    color: root._inspectorOpen ? Signal.palette.onSignal : Signal.palette.ink
                }

                FocusRing {
                    radius: Appearance.rounding.small + 2
                }

                MouseArea {
                    id: visInspMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root._inspectorOpen = !root._inspectorOpen
                }
            }

            Rectangle {
                visible: root.isFloating
                height: 24
                width: resetVisLabel.implicitWidth + 12
                radius: Appearance.rounding.small
                color: resetVisMouse.containsMouse ? Signal.palette.raised : Signal.palette.lifted
                border.width: 1
                border.color: Signal.palette.ruleStrong
                activeFocusOnTab: true

                Keys.onReturnPressed: event => {
                    root.resetToSplitBottom();
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    root.resetToSplitBottom();
                    event.accepted = true;
                }

                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Reset Audio Visualiser to split bottom")

                StyledText {
                    id: resetVisLabel

                    anchors.centerIn: parent
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.ink
                    text: qsTr("Reset to split bottom")
                }

                FocusRing {
                    radius: Appearance.rounding.small + 2
                }

                MouseArea {
                    id: resetVisMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.resetToSplitBottom()
                }
            }
        }
    }

    // Lazy Audio Visualiser inspector popover.
    Loader {
        id: visInspectorLoader

        active: Plugins.desktopEditing && Config.background.visualiser.enabled && root._inspectorOpen
        parent: root.overlayParent ?? root
        sourceComponent: VisualiserInspector {
            anchorItem: visEditFrame
            area: root.overlayParent ?? root
            onBeforeMutate: root.beforeMutate()
            onResetLayoutRequested: root.resetToSplitBottom()
            onCloseRequested: root._inspectorOpen = false
        }
    }

    Behavior on offset {
        Anim {}
    }

    Behavior on opacity {
        Anim {}
    }

    component VisResizeHandle: MouseArea {
        id: handle

        property var edgeMask: ({ left: false, right: false, top: false, bottom: false })
        property string accessibleName: ""
        property real _startRelX: 0
        property real _startRelY: 0
        property real _startW: 0
        property real _startH: 0
        property point _startMouse: Qt.point(0, 0)

        preventStealing: true

        onPressed: mouse => {
            visEditFrame.forceActiveFocus();
            handle._startMouse = mapToItem(root, mouse.x, mouse.y);
            handle._startRelX = visEditFrame.x - root.effLeft;
            handle._startRelY = visEditFrame.y - root.effTop;
            handle._startW = visEditFrame.width;
            handle._startH = visEditFrame.height;
            root._liveX = visEditFrame.x;
            root._liveY = visEditFrame.y;
            root._liveW = visEditFrame.width;
            root._liveH = visEditFrame.height;
            root._resizing = true;
        }
        onPositionChanged: mouse => {
            if (!root._resizing)
                return;
            const p = mapToItem(root, mouse.x, mouse.y);
            const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
            const res = CanvasGuides.computeResizeGuides({
                x: handle._startRelX,
                y: handle._startRelY,
                width: handle._startW,
                height: handle._startH
            }, handle.edgeMask, p.x - handle._startMouse.x, p.y - handle._startMouse.y, 240, 96, root.peerRects, {
                width: root.safeW,
                height: root.safeH
            }, root._guideOptions(altBypass));
            root._liveX = root.effLeft + res.x;
            root._liveY = root.effTop + res.y;
            root._liveW = res.width;
            root._liveH = res.height;
            root.activeGuidesChanged(res.guides);
        }
        onReleased: {
            if (!root._resizing)
                return;
            root.beforeMutate();
            root._persistFloating(root._liveX - root.effLeft, root._liveY - root.effTop, root._liveW, root._liveH);
            root._resizing = false;
            root.activeGuidesChanged([]);
        }
        onCanceled: {
            root._resizing = false;
            root.activeGuidesChanged([]);
        }

        Accessible.role: Accessible.Grip
        Accessible.name: handle.accessibleName
    }

    // One flat or segmented spectrum item per side (VU convention, Signal
    // Bezel §6.2): level read from the real audio spectrum, low frequencies
    // toward the centre. One scene-graph item per side; it sleeps once the
    // bands settle. The Experience glow budget does not apply here.
    component Side: Instruments.Spectrum {
        id: sideItem

        required property Item content
        property bool isRight
        property bool floatingMode: false

        x: isRight ? (floatingMode ? content.width * 0.5 : content.width * 0.6) : 0
        y: floatingMode ? 0 : content.height - height
        width: floatingMode ? content.width * 0.5 : content.width * 0.4
        height: floatingMode ? content.height : content.height * 0.4

        values: Audio.cava.values
        bands: root.resolvedBands
        reversed: !isRight
        direction: root.resolvedDirection
        segment: root.segmentedStyle ? 4 : 0
        segmentGap: root.segmentedStyle ? 2 : 0
        bandGap: root.barSpacing
        peakHold: Config.background.visualiser.peakHold
        hotThreshold: 2
        onColor: Qt.alpha(root.resolvedBaseColor, root.resolvedOpacity)

        Binding {
            target: sideItem
            property: "barRounding"
            value: Config.background.visualiser.rounding
            when: "barRounding" in sideItem
            restoreMode: Binding.RestoreNone
        }
    }
}
