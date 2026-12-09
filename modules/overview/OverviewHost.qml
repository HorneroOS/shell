pragma ComponentBehavior: Bound

import qs.components.containers
import qs.components.misc
import qs.components.motion
import qs.services
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Visual Window Overview / Exposé host (HorneroOS/shell#737).
// Summoned via IPC (`qs ipc call overview toggle|open|close|status`) or the
// `hornero:overview` global shortcut. Uses LazyLoader so zero window/thumbnail
// resources are held while closed, and refuses to steal focus over fullscreen.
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
        target: "overview"

        function toggle(): void {
            root.toggle();
        }

        function open(): void {
            root.show();
        }

        function close(): void {
            root.hide();
        }

        function status(): string {
            return JSON.stringify({
                "open": root.open,
                "windowCount": Compositor.allWindowSummaries().length,
                "supportsThumbnails": Compositor.supports("nativeWindowThumbnails"),
                "backend": Compositor.backendId
            });
        }
    }

    CustomShortcut {
        name: "overview"
        description: "Toggle visual window overview"
        onPressed: root.toggle()
    }

    LazyLoader {
        id: loader

        active: root.open || root._retained

        StyledWindow {
            id: win

            name: "overview"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Rectangle {
                property bool _ready: false

                anchors.fill: parent
                color: Qt.alpha(Signal.palette.scrim, 0.58)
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
                    Accessible.name: qsTr("Close window overview")
                    onClicked: root.hide()
                }
            }

            OverviewWindow {
                anchors.centerIn: parent
                width: Math.min(1160, Math.max(540, win.width - 72))
                height: Math.min(760, Math.max(400, win.height - 84))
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
