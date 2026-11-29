pragma ComponentBehavior: Bound

import qs.components.containers
import qs.components.misc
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
        active: root.open

        StyledWindow {
            id: win

            name: "clipboard"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            // Top, not Overlay: fullscreen games always cover shell surfaces;
            // show() also refuses while a fullscreen window is active.
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Signal.palette.scrim, 0.55)

                MouseArea {
                    anchors.fill: parent
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Close clipboard")
                    onClicked: root.hide()
                }
            }

            ClipboardWindow {
                anchors.centerIn: parent
                width: Math.min(980, Math.max(520, win.width - 48))
                height: Math.min(680, Math.max(420, win.height - 64))
                onCloseRequested: root.hide()
            }
        }
    }
}
