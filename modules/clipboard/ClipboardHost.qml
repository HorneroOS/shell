pragma ComponentBehavior: Bound

import qs.components.containers
import qs.components.misc
import qs.components.motion
import qs.services
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Hornero Clipboard host (Wayland-native Signal Bezel overlay).
// Summoned via IPC (`qs ipc call clipboard toggle|open|close|pause|clearUnpinned|status`)
// or the `hornero:clipboard` global shortcut. Refuses to steal focus under
// a fullscreen window; uses LazyLoader so zero window/UI resources are held
// while closed.
Scope {
    id: root

    property bool open: false
    property bool _retained: false

    onOpenChanged: {
        if (root.open)
            root._retained = true;
        else if (!loader.item)
            root._retained = false;
    }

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

    IpcHandler {
        target: "clipboard"

        function toggle(): void {
            root.toggle();
        }

        function open(): void {
            root.show();
        }

        function close(): void {
            root.hide();
        }

        function pause(): bool {
            Clipboard.togglePaused();
            return Clipboard.paused;
        }

        function clearUnpinned(): void {
            Clipboard.clearUnpinned();
        }

        function status(): string {
            return JSON.stringify({
                "open": root.open,
                "paused": Clipboard.paused,
                "count": Clipboard.entries.length,
                "pinnedCount": Clipboard.pinnedCount,
                "active": Clipboard.active
            });
        }
    }

    CustomShortcut {
        name: "clipboard"
        description: "Toggle Hornero Clipboard"
        onPressed: root.toggle()
    }

    LazyLoader {
        id: loader

        active: root.open || root._retained

        StyledWindow {
            id: win

            name: "clipboard"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            // Top, not Overlay: fullscreen games always cover shell surfaces;
            // show() also refuses while a fullscreen window is active.
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            onVisibleChanged: {
                if (visible && root.open)
                    Qt.callLater(() => clipboardWindow._focusSearchOnOpen());
            }

            Component.onCompleted: {
                if (root.open)
                    Qt.callLater(() => clipboardWindow._focusSearchOnOpen());
            }

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Rectangle {
                property bool _ready: false

                anchors.fill: parent
                color: Qt.alpha(Signal.palette.scrim, 0.55)
                opacity: _ready && root.open ? 1 : 0
                Component.onCompleted: _ready = true

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.open ? Choreography.fadeIn : Choreography.fade
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.open ? Choreography.curves.enter : Choreography.curves.exit
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.open
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close clipboard")
                    onClicked: root.hide()
                }
            }

            ClipboardWindow {
                id: clipboardWindow

                anchors.centerIn: parent
                width: Math.min(980, Math.max(520, win.width - 48))
                height: Math.min(680, Math.max(420, win.height - 64))
                closing: !root.open
                onCloseRequested: root.hide()
                onExited: {
                    if (!root.open)
                        root._retained = false;
                }
            }
        }
    }
}
