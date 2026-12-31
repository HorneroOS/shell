pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.config
import qs.modules.companion
import qs.modules.plugins
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Shapes

Loader {
    id: loaderRoot

    property var lock: null

    // Keep ThemePipeline singleton (and appearance IPC) loaded at shell start.
    readonly property string _wallpaperKeepAlive: Wallpapers.actualCurrent
    readonly property bool _themePipelineKeepAlive: ThemePipeline.busy
    active: Config.background.enabled

    sourceComponent: Variants {
        model: Quickshell.screens

        StyledWindow {
            id: win

            required property ShellScreen modelData
            readonly property Item shellBar: Visibilities.bars.get(modelData) ?? null
            readonly property int barOffset: shellBar && !shellBar.disabled ? shellBar.currentThickness : 0
            readonly property int frameInset: Config.border.frameEnabled ? Config.border.thickness : 0
            readonly property int baseMargin: Appearance.padding.large * 2

            // Aggregate safe insets across ALL active bars on this screen.
            function _barEdgeFallback(edge: string): int {
                const list = Config.bar.barsFor(win.screen?.name ?? "");
                let maxThickness = win.frameInset;
                for (let i = 0; i < list.length; i++) {
                    const b = list[i];
                    if (!b || b.edge !== edge || !b.reserve)
                        continue;
                    const gap = b.style !== "attached" ? (b.margin ?? 0) : 0;
                    const thick = Density.thickness(b.thickness) + gap;
                    if (thick > maxThickness)
                        maxThickness = thick;
                }
                return maxThickness;
            }

            readonly property int barInsetLeft: win.shellBar ? win.shellBar.marginLeft : win._barEdgeFallback("left")
            readonly property int barInsetRight: win.shellBar ? win.shellBar.marginRight : win._barEdgeFallback("right")
            readonly property int barInsetTop: win.shellBar ? win.shellBar.marginTop : win._barEdgeFallback("top")
            readonly property int barInsetBottom: win.shellBar ? win.shellBar.marginBottom : win._barEdgeFallback("bottom")

            readonly property int safeLeft: win.baseMargin + win.barInsetLeft
            readonly property int safeRight: win.baseMargin + win.barInsetRight
            readonly property int safeTop: win.baseMargin + win.barInsetTop
            readonly property int safeBottom: win.baseMargin + win.barInsetBottom
            readonly property real safeWidth: Math.max(1, win.width - win.safeLeft - win.safeRight)
            readonly property real safeHeight: Math.max(1, win.height - win.safeTop - win.safeBottom)

            readonly property bool clockFreePlaced: Config.background.desktopClock.fx >= 0 && Config.background.desktopClock.fy >= 0

            screen: modelData
            name: "background"
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: Config.background.wallpaperEnabled ? WlrLayer.Background : WlrLayer.Bottom
            color: Config.background.wallpaperEnabled ? "black" : "transparent"
            surfaceFormat.opaque: false

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Item {
                id: behindClock

                anchors.fill: parent

                Loader {
                    id: wallpaper

                    anchors.fill: parent
                    active: Config.background.wallpaperEnabled

                    sourceComponent: Wallpaper {
                        screenName: win.modelData?.name ?? ""
                    }
                }

                // Right-click on bare wallpaper opens DeskMenu (never during fullscreen gaming).
                MouseArea {
                    id: deskMenuArea

                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    enabled: !Experience.gaming && !Plugins.desktopEditing
                    onClicked: mouse => deskMenu.showAt(mouse.x, mouse.y)
                }

                Visualiser {
                    anchors.fill: parent
                    screen: win.modelData
                    wallpaper: wallpaper
                    insetLeft: win.barInsetLeft
                    insetRight: win.barInsetRight
                    insetTop: win.barInsetTop
                    insetBottom: win.barInsetBottom
                }
            }

            Loader {
                id: clockLoader
                // Focus and Gaming hide the desktop layer (Experience).
                active: Config.background.desktopClock.enabled && Experience.desktopWidgetsVisible

                property bool _draggingClock: false
                readonly property real _freeX: win.safeLeft + Math.round(Math.max(0, Math.min(1, Config.background.desktopClock.fx)) * Math.max(0, win.safeWidth - clockLoader.width))
                readonly property real _freeY: win.safeTop + Math.round(Math.max(0, Math.min(1, Config.background.desktopClock.fy)) * Math.max(0, win.safeHeight - clockLoader.height))

                anchors.margins: win.baseMargin
                anchors.leftMargin: win.safeLeft
                anchors.rightMargin: win.safeRight
                anchors.topMargin: win.safeTop
                anchors.bottomMargin: win.safeBottom

                x: win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeX : 0
                y: win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeY : 0

                state: win.clockFreePlaced ? "" : Config.background.desktopClock.position
                states: [
                    State {
                        name: "top-left"
                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "top-center"
                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "top-right"
                        AnchorChanges {
                            target: clockLoader
                            anchors.top: parent.top
                            anchors.right: parent.right
                        }
                    },
                    State {
                        name: "middle-left"
                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "middle-center"
                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "middle-right"
                        AnchorChanges {
                            target: clockLoader
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                        }
                    },
                    State {
                        name: "bottom-left"
                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.left: parent.left
                        }
                    },
                    State {
                        name: "bottom-center"
                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                    },
                    State {
                        name: "bottom-right"
                        AnchorChanges {
                            target: clockLoader
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                        }
                    }
                ]

                transitions: Transition {
                    enabled: !win.clockFreePlaced && !Plugins.desktopEditing

                    AnchorAnimation {
                        duration: Appearance.anim.durations.settle
                        easing.bezierCurve: Appearance.anim.curves.settle
                    }
                }

                sourceComponent: DesktopClock {
                    wallpaper: behindClock
                    absX: clockLoader.x
                    absY: clockLoader.y
                }
            }

            // Edit-mode drag/scale chrome for the built-in DesktopClock.
            Item {
                id: clockEditFrame

                visible: Plugins.desktopEditing && clockLoader.active && clockLoader.item !== null
                x: clockLoader.x
                y: clockLoader.y
                width: clockLoader.width
                height: clockLoader.height
                z: 1650

                Shape {
                    anchors.fill: parent
                    anchors.margins: -4

                    ShapePath {
                        strokeColor: Signal.palette.cue
                        strokeWidth: 1
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [4, 3]
                        fillColor: "transparent"
                        startX: 0.5
                        startY: 0.5

                        PathLine {
                            x: clockEditFrame.width + 7.5
                            y: 0.5
                        }
                        PathLine {
                            x: clockEditFrame.width + 7.5
                            y: clockEditFrame.height + 7.5
                        }
                        PathLine {
                            x: 0.5
                            y: clockEditFrame.height + 7.5
                        }
                        PathLine {
                            x: 0.5
                            y: 0.5
                        }
                    }
                }

                MouseArea {
                    id: clockDragArea

                    property real _startX: 0
                    property real _startY: 0
                    property point _startMouse: Qt.point(0, 0)

                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    preventStealing: true

                    onPressed: mouse => {
                        const p = mapToItem(win.contentItem, mouse.x, mouse.y);
                        clockDragArea._startMouse = p;
                        clockDragArea._startX = clockLoader.x;
                        clockDragArea._startY = clockLoader.y;
                        clockLoader._draggingClock = true;
                        clockLoader.x = clockDragArea._startX;
                        clockLoader.y = clockDragArea._startY;
                        // Persist current position into free coordinates immediately so
                        // AnchorChanges releases before dragging.
                        const freeW = Math.max(1, win.safeWidth - clockLoader.width);
                        const freeH = Math.max(1, win.safeHeight - clockLoader.height);
                        Config.background.desktopClock.fx = Math.max(0, Math.min(1, (clockLoader.x - win.safeLeft) / freeW));
                        Config.background.desktopClock.fy = Math.max(0, Math.min(1, (clockLoader.y - win.safeTop) / freeH));
                    }
                    onPositionChanged: mouse => {
                        if (!clockLoader._draggingClock)
                            return;
                        const p = mapToItem(win.contentItem, mouse.x, mouse.y);
                        const nx = Math.max(win.safeLeft, Math.min(win.safeLeft + Math.max(0, win.safeWidth - clockLoader.width), clockDragArea._startX + p.x - clockDragArea._startMouse.x));
                        const ny = Math.max(win.safeTop, Math.min(win.safeTop + Math.max(0, win.safeHeight - clockLoader.height), clockDragArea._startY + p.y - clockDragArea._startMouse.y));
                        clockLoader.x = Math.round(nx);
                        clockLoader.y = Math.round(ny);
                    }
                    onReleased: {
                        if (!clockLoader._draggingClock)
                            return;
                        const freeW = Math.max(1, win.safeWidth - clockLoader.width);
                        const freeH = Math.max(1, win.safeHeight - clockLoader.height);
                        const fx = Math.max(0, Math.min(1, (clockLoader.x - win.safeLeft) / freeW));
                        const fy = Math.max(0, Math.min(1, (clockLoader.y - win.safeTop) / freeH));
                        Config.background.desktopClock.fx = Math.round(fx * 10000) / 10000;
                        Config.background.desktopClock.fy = Math.round(fy * 10000) / 10000;
                        clockLoader._draggingClock = false;
                        clockLoader.x = Qt.binding(() => win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeX : 0);
                        clockLoader.y = Qt.binding(() => win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeY : 0);
                        Config.save();
                    }
                    onCanceled: {
                        clockLoader._draggingClock = false;
                        clockLoader.x = Qt.binding(() => win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeX : 0);
                        clockLoader.y = Qt.binding(() => win.clockFreePlaced && !clockLoader._draggingClock ? clockLoader._freeY : 0);
                    }

                    Accessible.role: Accessible.Grip
                    Accessible.name: qsTr("Move Desktop Clock")
                }

                // Bottom-right scale handle (0.6..2.0; double-click resets to 1.0).
                MouseArea {
                    id: clockScaleGrip

                    property bool _scaling: false
                    property real _startScale: 1
                    property point _startMouse: Qt.point(0, 0)

                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: 24
                    height: 24
                    cursorShape: Qt.SizeFDiagCursor
                    preventStealing: true

                    onPressed: mouse => {
                        clockScaleGrip._startMouse = mapToItem(win.contentItem, mouse.x, mouse.y);
                        clockScaleGrip._startScale = Config.background.desktopClock.scale;
                        clockScaleGrip._scaling = true;
                    }
                    onPositionChanged: mouse => {
                        if (!clockScaleGrip._scaling)
                            return;
                        const p = mapToItem(win.contentItem, mouse.x, mouse.y);
                        const delta = (p.x - clockScaleGrip._startMouse.x + p.y - clockScaleGrip._startMouse.y) / 220;
                        const next = Math.max(0.6, Math.min(2.0, Math.round((clockScaleGrip._startScale + delta) * 20) / 20));
                        Config.background.desktopClock.scale = next;
                    }
                    onReleased: {
                        if (!clockScaleGrip._scaling)
                            return;
                        clockScaleGrip._scaling = false;
                        Config.save();
                    }
                    onCanceled: clockScaleGrip._scaling = false
                    onDoubleClicked: {
                        clockScaleGrip._scaling = false;
                        Config.background.desktopClock.scale = 1.0;
                        Config.save();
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
                    Accessible.name: qsTr("Scale Desktop Clock")
                }

                // Header pill with scale readout and Reset to anchor.
                Row {
                    x: 0
                    y: clockEditFrame.y < 36 ? clockEditFrame.height + 8 : -height - 8
                    spacing: Appearance.spacing.small

                    Rectangle {
                        height: 24
                        width: clockLabel.implicitWidth + 12
                        radius: Appearance.rounding.small
                        color: Signal.palette.lifted
                        border.width: 1
                        border.color: Signal.palette.ruleStrong

                        StyledText {
                            id: clockLabel

                            anchors.centerIn: parent
                            mono: true
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.ink
                            text: qsTr("Clock · %1%").arg(Math.round(Config.background.desktopClock.scale * 100))
                        }
                    }

                    Rectangle {
                        visible: win.clockFreePlaced
                        height: 24
                        width: resetAnchorLabel.implicitWidth + 12
                        radius: Appearance.rounding.small
                        color: resetAnchorMouse.containsMouse ? Signal.palette.raised : Signal.palette.lifted
                        border.width: 1
                        border.color: Signal.palette.ruleStrong
                        activeFocusOnTab: true

                        Keys.onReturnPressed: event => {
                            Config.background.desktopClock.fx = -1;
                            Config.background.desktopClock.fy = -1;
                            Config.save();
                            event.accepted = true;
                        }
                        Keys.onSpacePressed: event => {
                            Config.background.desktopClock.fx = -1;
                            Config.background.desktopClock.fy = -1;
                            Config.save();
                            event.accepted = true;
                        }

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Reset Desktop Clock to anchor")

                        StyledText {
                            id: resetAnchorLabel

                            anchors.centerIn: parent
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.ink
                            text: qsTr("Reset to anchor")
                        }

                        FocusRing {
                            radius: Appearance.rounding.small + 2
                        }

                        MouseArea {
                            id: resetAnchorMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Config.background.desktopClock.fx = -1;
                                Config.background.desktopClock.fy = -1;
                                Config.save();
                            }
                        }
                    }
                }
            }

            PluginDesktopWidgets {
                id: desktopWidgets

                screenName: win.screen.name
                // Reserved zones: the desktop clock's box and the Companion
                // mascot's perch (widgets never start under the bird).
                readonly property real mascotSize: Math.round(128 * CompanionStore.sizeScale)
                readonly property bool mascotHere: CompanionStore.visible && win.screen.name === (CompanionStore.screenName !== "" ? CompanionStore.screenName : (Compositor.focusedOutputName || win.screen.name))
                reserved: (clockLoader.item ? [
                        {
                            x: clockLoader.x - desktopWidgets.x,
                            y: clockLoader.y - desktopWidgets.y,
                            width: clockLoader.width,
                            height: clockLoader.height
                        }
                    ] : []).concat(desktopWidgets.mascotHere ? [
                        {
                            x: Math.round(CompanionStore.posX * win.width - desktopWidgets.mascotSize / 2) - desktopWidgets.x,
                            y: Math.round(CompanionStore.posY * win.height - desktopWidgets.mascotSize) - desktopWidgets.y,
                            width: desktopWidgets.mascotSize,
                            height: desktopWidgets.mascotSize
                        }
                    ] : [])
                opacity: Experience.desktopWidgetsVisible || Plugins.desktopEditing ? 1 : 0
                visible: opacity > 0 && (desktopWidgets.hasContent || Plugins.desktopEditing)

                Behavior on opacity {
                    Anim {
                        duration: Appearance.anim.durations.medium
                    }
                }
                anchors.fill: parent
                anchors.leftMargin: win.safeLeft
                anchors.rightMargin: win.safeRight
                anchors.topMargin: win.safeTop
                anchors.bottomMargin: win.safeBottom
            }

            DeskMenu {
                id: deskMenu

                hostWidth: win.width
                hostHeight: win.height
                minLeft: win.barInsetLeft
                minTop: win.barInsetTop
                maxRight: win.width - win.barInsetRight
                maxBottom: win.height - win.barInsetBottom
                lock: loaderRoot.lock
            }
        }
    }
}
