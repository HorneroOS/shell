pragma ComponentBehavior: Bound

import qs.components.containers
import qs.components.misc
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Cinematic Diagonal Wallpaper Gallery host (Wayland-native Signal Bezel overlay).
// Exposes the unified `wallpaper` IPC target and uses LazyLoader so closing
// the gallery holds 0 RAM/VRAM.
Scope {
    id: root

    property bool open: false

    function show(): void {
        if (Compositor.hasFullscreenOnFocusedOutput())
            return;
        root.open = true;
    }

    function hide(): void {
        root.open = false;
    }

    function toggle(): void {
        if (root.open)
            root.hide();
        else
            root.show();
    }

    Connections {
        target: Wallpapers

        function onGalleryRequested(): void {
            root.show();
        }
    }

    IpcHandler {
        target: "wallpaper"

        function get(): string {
            return Wallpapers.actualCurrent;
        }

        function set(path: string): void {
            Wallpapers.setWallpaper(path);
        }

        function list(): string {
            return Wallpapers.list.map(w => w.path).join("\n");
        }

        function toggle(): void {
            root.toggle();
        }

        function open(): void {
            root.show();
        }

        function close(): void {
            root.hide();
        }

        function next(): string {
            return Wallpapers.nextWallpaper();
        }

        function prev(): string {
            return Wallpapers.prevWallpaper();
        }

        function random(): string {
            return Wallpapers.randomWallpaper();
        }

        function status(): string {
            return JSON.stringify({
                "open": root.open,
                "current": Wallpapers.actualCurrent,
                "count": Wallpapers.list.length,
                "favoritesCount": Wallpapers.favorites.length,
                "slideshow": Wallpapers.slideshowEnabled,
                "transition": Config.background.wallpaperTransition,
                "origin": Config.background.wallpaperTransitionOrigin
            });
        }
    }

    CustomShortcut {
        name: "wallpaperGallery"
        description: "Toggle Cinematic Wallpaper Gallery"
        onPressed: root.toggle()
    }

    LazyLoader {
        active: root.open

        StyledWindow {
            id: win

            name: "wallpaper-gallery"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "transparent"

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            // Translucent scrim keeps the live desktop & circular reveals visible behind the gallery.
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Signal.palette.scrim, 0.28)
                opacity: 0

                Component.onCompleted: opacity = 1

                Behavior on opacity {
                    FadeAnim {}
                }

                MouseArea {
                    anchors.fill: parent
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close wallpaper gallery")
                    onClicked: root.hide()
                }
            }

            WallpaperGalleryWindow {
                anchors.fill: parent
                hostScreenName: win.screen?.name ?? ""
                onCloseRequested: root.hide()
            }
        }
    }
}
