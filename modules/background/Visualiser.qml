pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.modules.instruments as Instruments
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

    property bool _dragging: false
    property bool _resizing: false
    property real _liveX: 0
    property real _liveY: 0
    property real _liveW: 0
    property real _liveH: 0

    readonly property real floatW: Math.min(root.safeW, Math.max(240, root._resizing ? root._liveW : Config.background.visualiser.width))
    readonly property real floatH: Math.min(root.safeH, Math.max(96, root._resizing ? root._liveH : Config.background.visualiser.height))
    readonly property real floatX: root._dragging || root._resizing ? root._liveX : (root.effLeft + Math.round(Math.max(0, Math.min(1, Config.background.visualiser.fx)) * Math.max(0, root.safeW - root.floatW)))
    readonly property real floatY: root._dragging || root._resizing ? root._liveY : (root.effTop + Math.round(Math.max(0, Math.min(1, Config.background.visualiser.fy)) * Math.max(0, root.safeH - root.floatH)))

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

    // Edit-mode drag & resize overlay for Visualiser.
    Item {
        id: visEditFrame

        visible: Plugins.desktopEditing && Config.background.visualiser.enabled
        x: root.isFloating ? root.floatX : root.effLeft
        y: root.isFloating ? root.floatY : (root.effTop + root.safeH * 0.6)
        width: root.isFloating ? root.floatW : root.safeW
        height: root.isFloating ? root.floatH : (root.safeH * 0.4)
        z: 1640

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

            property real _startX: 0
            property real _startY: 0
            property bool _moved: false
            property point _startMouse: Qt.point(0, 0)

            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            preventStealing: true

            onPressed: mouse => {
                visDragArea._startMouse = mapToItem(root, mouse.x, mouse.y);
                visDragArea._startX = visEditFrame.x;
                visDragArea._startY = visEditFrame.y;
                visDragArea._moved = false;
                root._liveX = visEditFrame.x;
                root._liveY = visEditFrame.y;
                root._liveW = root.isFloating ? root.floatW : Math.min(root.safeW, 720);
                root._liveH = root.isFloating ? root.floatH : Math.min(root.safeH, 220);
                root._dragging = true;
            }
            onPositionChanged: mouse => {
                if (!root._dragging)
                    return;
                const p = mapToItem(root, mouse.x, mouse.y);
                if (!visDragArea._moved && Math.hypot(p.x - visDragArea._startMouse.x, p.y - visDragArea._startMouse.y) < 4)
                    return;
                visDragArea._moved = true;
                const w = root.isFloating ? root.floatW : Math.min(root.safeW, Config.background.visualiser.width);
                const h = root.isFloating ? root.floatH : Math.min(root.safeH, Config.background.visualiser.height);
                root._liveX = Math.max(root.effLeft, Math.min(root.effLeft + Math.max(0, root.safeW - w), visDragArea._startX + p.x - visDragArea._startMouse.x));
                root._liveY = Math.max(root.effTop, Math.min(root.effTop + Math.max(0, root.safeH - h), visDragArea._startY + p.y - visDragArea._startMouse.y));
                if (!root.isFloating) {
                    Config.background.visualiser.layoutMode = "floating";
                    Config.background.visualiser.width = Math.round(w);
                    Config.background.visualiser.height = Math.round(h);
                }
            }
            onReleased: {
                if (!root._dragging)
                    return;
                if (visDragArea._moved) {
                    const w = root.floatW;
                    const h = root.floatH;
                    const freeW = Math.max(1, root.safeW - w);
                    const freeH = Math.max(1, root.safeH - h);
                    Config.background.visualiser.layoutMode = "floating";
                    Config.background.visualiser.fx = Math.round(Math.max(0, Math.min(1, (root._liveX - root.effLeft) / freeW)) * 10000) / 10000;
                    Config.background.visualiser.fy = Math.round(Math.max(0, Math.min(1, (root._liveY - root.effTop) / freeH)) * 10000) / 10000;
                    Config.save();
                }
                root._dragging = false;
                visDragArea._moved = false;
            }
            onCanceled: {
                root._dragging = false;
                visDragArea._moved = false;
            }

            Accessible.role: Accessible.Grip
            Accessible.name: qsTr("Move Audio Visualiser")
        }

        // Bottom-right resize grip for floating Visualiser.
        MouseArea {
            id: visResizeGrip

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
                visResizeGrip._startMouse = mapToItem(root, mouse.x, mouse.y);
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
                const maxW = Math.max(240, root.effLeft + root.safeW - root._liveX);
                const maxH = Math.max(96, root.effTop + root.safeH - root._liveY);
                root._liveW = Math.round(Math.max(240, Math.min(maxW, visResizeGrip._startW + p.x - visResizeGrip._startMouse.x)));
                root._liveH = Math.round(Math.max(96, Math.min(maxH, visResizeGrip._startH + p.y - visResizeGrip._startMouse.y)));
            }
            onReleased: {
                if (!root._resizing)
                    return;
                const freeW = Math.max(1, root.safeW - root._liveW);
                const freeH = Math.max(1, root.safeH - root._liveH);
                Config.background.visualiser.layoutMode = "floating";
                Config.background.visualiser.width = Math.round(root._liveW);
                Config.background.visualiser.height = Math.round(root._liveH);
                Config.background.visualiser.fx = Math.round(Math.max(0, Math.min(1, (root._liveX - root.effLeft) / freeW)) * 10000) / 10000;
                Config.background.visualiser.fy = Math.round(Math.max(0, Math.min(1, (root._liveY - root.effTop) / freeH)) * 10000) / 10000;
                root._resizing = false;
                Config.save();
            }
            onCanceled: root._resizing = false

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
                visible: root.isFloating
                height: 24
                width: resetVisLabel.implicitWidth + 12
                radius: Appearance.rounding.small
                color: resetVisMouse.containsMouse ? Signal.palette.raised : Signal.palette.lifted
                border.width: 1
                border.color: Signal.palette.ruleStrong
                activeFocusOnTab: true

                Keys.onReturnPressed: event => {
                    Config.background.visualiser.layoutMode = "split-bottom";
                    Config.save();
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    Config.background.visualiser.layoutMode = "split-bottom";
                    Config.save();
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
                    onClicked: {
                        Config.background.visualiser.layoutMode = "split-bottom";
                        Config.save();
                    }
                }
            }
        }
    }

    Behavior on offset {
        Anim {}
    }

    Behavior on opacity {
        Anim {}
    }

    // One flat `phosphor` column per cava band (VU convention, Signal
    // Bezel §6.2): square tops, no gradient, level read from the real audio
    // spectrum, low frequencies toward the centre. One scene-graph item per
    // side; it sleeps once the bands settle. The Experience glow budget does
    // not apply here.
    component Side: Instruments.Spectrum {
        required property Item content
        property bool isRight
        property bool floatingMode: false

        x: isRight ? (floatingMode ? content.width * 0.5 : content.width * 0.6) : 0
        y: floatingMode ? 0 : content.height - height
        width: floatingMode ? content.width * 0.5 : content.width * 0.4
        height: floatingMode ? content.height : content.height * 0.4

        values: Audio.cava.values
        reversed: !isRight
        segment: 0
        bandGap: root.barSpacing
        peakHold: false
        hotThreshold: 2
        onColor: Qt.alpha(Signal.palette.phosphor, 0.6)
    }
}
