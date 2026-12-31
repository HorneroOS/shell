pragma ComponentBehavior: Bound

import qs.components.containers
import qs.components.misc
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Cinematic Diagonal Wallpaper Gallery host (Wayland-native Signal Bezel overlay).
// Exposes the unified `wallpaper` IPC target and uses LazyLoader so closing
// the gallery holds 0 RAM/VRAM.
Scope {
    id: root

    property bool open: false
    property string initialSearchQuery: ""
    readonly property var activeGalleryWindow: galleryLoader.item?.galleryWindow ?? null

    function _hasFullscreenOnTarget(): bool {
        if (Compositor.hasFullscreenOnFocusedOutput())
            return true;
        const targetScreen = Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0] ?? null;
        return targetScreen ? Compositor.hasFullscreenOnScreen(targetScreen) : false;
    }

    function show(): void {
        if (_hasFullscreenOnTarget() || Experience.gaming) {
            Wallpapers.pendingGalleryQuery = "";
            return;
        }
        root.showWithQuery("");
    }

    function showWithQuery(query: string): void {
        if (_hasFullscreenOnTarget() || Experience.gaming) {
            Wallpapers.pendingGalleryQuery = "";
            return;
        }
        const q = (query ?? "").toString().trim();
        Wallpapers.pendingGalleryQuery = "";
        root.initialSearchQuery = q;
        if (root.open && galleryLoader.item?.galleryWindow)
            galleryLoader.item.galleryWindow.applySearchQuery(q);
        root.open = true;
    }

    function hide(): void {
        root.open = false;
        root.initialSearchQuery = "";
        Wallpapers.pendingGalleryQuery = "";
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
            root.showWithQuery(Wallpapers.pendingGalleryQuery);
        }
    }

    Connections {
        target: Experience

        function onGamingChanged(): void {
            if (Experience.gaming && root.open)
                root.hide();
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

        function setForScreen(screen: string, path: string): void {
            Wallpapers.setWallpaperForScreen(screen, path);
        }

        function clearForScreen(screen: string): void {
            Wallpapers.clearWallpaperForScreen(screen);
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
                "transition": Config.background?.wallpaperTransition ?? "circular",
                "origin": Config.background?.wallpaperTransitionOrigin ?? "cursor"
            });
        }
    }

    CustomShortcut {
        name: "wallpaperGallery"
        description: "Toggle Cinematic Wallpaper Gallery"
        onPressed: root.toggle()
    }

    LazyLoader {
        id: galleryLoader

        active: root.open

        StyledWindow {
            id: win

            readonly property alias galleryWindow: galleryWindow
            readonly property bool hasFullscreen: Compositor.hasFullscreenOnScreen(win.screen) || Compositor.hasFullscreenOnFocusedOutput()

            onHasFullscreenChanged: {
                if (hasFullscreen)
                    root.hide();
            }

            name: "wallpaper-gallery"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            // Top, not Overlay: fullscreen windows always cover shell surfaces
            // (tests/test_gaming_focus_contract.py); show() refuses under fullscreen/gaming.
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: root.open ? (Compositor.isNiri ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand) : WlrKeyboardFocus.None
            color: "transparent"

            onVisibleChanged: {
                if (visible && root.open)
                    Qt.callLater(() => galleryWindow.forceActiveFocus());
            }

            Component.onCompleted: {
                if (root.open)
                    Qt.callLater(() => galleryWindow.forceActiveFocus());
            }

            HyprlandFocusGrab {
                active: Compositor.isHyprland && root.open
                windows: [win]
                onActiveChanged: {
                    if (active && root.open)
                        Qt.callLater(() => galleryWindow.forceActiveFocus());
                }
                onCleared: root.hide()
            }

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
                id: galleryWindow

                anchors.fill: parent
                hostScreenName: win.screen?.name ?? ""
                initialSearchQuery: root.initialSearchQuery
                onCloseRequested: root.hide()
            }
        }
    }
}
