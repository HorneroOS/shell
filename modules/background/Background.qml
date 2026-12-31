pragma ComponentBehavior: Bound

import qs.components
import qs.components.containers
import qs.services
import qs.config
import qs.modules.companion
import qs.modules.plugins
import Quickshell
import Quickshell.Wayland
import QtQuick

Loader {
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

                Visualiser {
                    anchors.fill: parent
                    screen: win.modelData
                    wallpaper: wallpaper
                }
            }

            Loader {
                id: clockLoader
                // Focus and Gaming hide the desktop layer (Experience).
                active: Config.background.desktopClock.enabled && Experience.desktopWidgetsVisible

                anchors.margins: Appearance.padding.large * 2
                anchors.leftMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "left" ? win.barOffset : 0)
                anchors.rightMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "right" ? win.barOffset : 0)
                anchors.topMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "top" ? win.barOffset : 0)
                anchors.bottomMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "bottom" ? win.barOffset : 0)

                state: Config.background.desktopClock.position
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

            PluginDesktopWidgets {
                id: desktopWidgets

                screenName: win.screen.name
                // The desktop clock's box, so the Signal deck flows around it.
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
                opacity: Experience.desktopWidgetsVisible ? 1 : 0
                visible: opacity > 0 && desktopWidgets.hasContent

                Behavior on opacity {
                    Anim {
                        duration: Appearance.anim.durations.medium
                    }
                }
                anchors.fill: parent
                anchors.margins: Appearance.padding.large * 2
                anchors.leftMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "left" ? win.barOffset : 0)
                anchors.rightMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "right" ? win.barOffset : 0)
                anchors.topMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "top" ? win.barOffset : 0)
                anchors.bottomMargin: anchors.margins + (Config.bar.positionFor(win.screen.name) === "bottom" ? win.barOffset : 0)
            }
        }
    }
}
