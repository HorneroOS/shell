import Quickshell
import QtQuick

// labwc backend: no native workspace IPC and Quickshell 0.3.2 ships no
// ext-workspace-v1 module, so workspace state cannot be wired honestly yet.
// It stays unavailable with empty lists; the generic Wayland toplevel list in
// the facade still supplies window titles without inventing workspaces.
QtObject {
    id: root

    property bool live: false
    readonly property string backendId: "labwc"
    readonly property string streamKind: "ext-workspace-v1"
    readonly property bool detected: (Quickshell.env("LABWC_PID") ?? "") !== ""
    readonly property bool available: false
    readonly property bool connected: false
    readonly property string unavailableReason: detected ? "ext-workspace-unsupported-by-quickshell" : "no-live-labwc-session"
    readonly property var capabilities: ({
            workspaces: false, tags: false, specialWorkspaces: false, scratchpad: false,
            overview: false, windowGeometry: false, focusedWindowRect: false,
            keyboardLayoutRead: false, keyboardLayoutSwitch: false, dpms: false,
            gamma: false, outputManagement: false, windowRules: false,
            compositorTuning: false, extWorkspace: false
        })

    function supports(cap: string): bool {
        return capabilities[cap] === true;
    }

    function unavailable(cap: string): var {
        return {
            "available": supports(cap),
            "backendId": backendId,
            "capability": cap,
            "reason": supports(cap) ? "" : unavailableReason
        };
    }

    function workspacesForScreen(screen: var): var {
        return [];
    }

    function allWindowSummaries(): var {
        return [];
    }

    function focusWorkspace(workspace: var): bool {
        return false;
    }
}
