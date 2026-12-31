pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.containers
import qs.components.misc
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Keybinding overlay (COMPETITIVE gap #5). Summoned by the factory
// SUPER + / bind (`horneroctl hardware keyboard keys` toggles it over
// IPC), the `keybinds` IPC target or the `hornero:keybinds` global
// shortcut. Shows every active bind, live from Hyprland, grouped by
// purpose with Hornero Glyphs; filter-as-you-type in English or
// Spanish; Enter runs the highlighted bind; Ctrl+E rebinds it in place
// (press the new combo, conflicts are named before saving, Swap is one
// key away), Ctrl+D disables it and Ctrl+Z undoes the last change. The
// summon key is an ordinary bind: rebind it here like any other.
Scope {
    id: root

    property bool open: false
    property bool _retained: false
    property string initialQuery: ""
    readonly property var sheet: loader.item ? loader.item.sheet : null

    onOpenChanged: {
        if (root.open)
            root._retained = true;
        else if (!loader.item)
            root._retained = false;
    }

    function show(query: string): void {
        if (Compositor.hasFullscreenOnFocusedOutput())
            return;
        const nextQuery = query ?? "";
        root.initialQuery = nextQuery;
        if (loader.item && loader.item.sheet)
            loader.item.sheet.applyQuery(nextQuery);
        Keybinds.refresh();
        root.open = true;
    }

    function hide(): void {
        root.open = false;
        if (loader.item && loader.item.sheet && loader.item.sheet.mode !== "idle")
            loader.item.sheet.cancelCapture();
        else
            Keybinds.endCapture();
    }

    function toggle(): void {
        if (root.open)
            root.hide();
        else
            root.show("");
    }

    IpcHandler {
        target: "keybinds"

        function toggle(): void {
            root.toggle();
        }

        function open(query: string): void {
            root.show(query);
        }

        function close(): void {
            root.hide();
        }

        function isOpen(): bool {
            return root.open;
        }
    }

    Connections {
        target: Keybinds

        function onOverlayRequested(query: string): void {
            root.show(query);
        }
    }

    CustomShortcut {
        name: "keybinds"
        description: "Toggle the keybinding overlay"
        onPressed: root.toggle()
    }

    Timer {
        id: runLater

        property var entry: null

        interval: 120
        onTriggered: Keybinds.run(runLater.entry)
    }

    LazyLoader {
        id: loader

        active: root.open || root._retained

        StyledWindow {
            id: win

            readonly property alias sheet: sheet

            name: "keybinds"
            screen: Quickshell.screens.find(s => s.name === Compositor.focusedOutputName) ?? Quickshell.screens[0]
            // Top, not Overlay: a fullscreen game always covers shell surfaces
            // (tests/test_gaming_focus_contract.py); show() refuses under one.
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
                    onClicked: root.hide()
                }
            }

            KeybindsSheet {
                id: sheet

                anchors.centerIn: parent
                width: Math.min(980, win.width - 48)
                height: Math.min(760, win.height - 64)
                color: Signal.surface(Signal.palette.panel, "overlays")
                closing: !root.open
                initialQuery: root.initialQuery
                onCloseRequested: root.hide()
                onExited: {
                    if (!root.open)
                        root._retained = false;
                }
                onRunRequested: entry => {
                    runLater.entry = entry;
                    root.hide();
                    runLater.restart();
                }
            }
        }
    }
}
