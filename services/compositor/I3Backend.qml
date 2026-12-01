import Quickshell
import QtQuick

// Shared i3-IPC backend for Sway, Scroll and MiracleWM. Parameterised by
// `variant`; the Quickshell.I3 stream is not wired in this facade step, so
// it reports structured unavailable states and fabricates nothing.
QtObject {
    id: root

    property string variant: "sway"
    readonly property string backendId: variant
    readonly property string socketEnv: variant === "scroll" ? (Quickshell.env("SCROLLSOCK") ?? Quickshell.env("SWAYSOCK") ?? "") : variant === "miracle" ? (Quickshell.env("MIRACLESOCK") ?? Quickshell.env("I3SOCK") ?? "") : (Quickshell.env("SWAYSOCK") ?? "")
    readonly property bool detected: socketEnv !== ""
    readonly property bool available: false
    readonly property bool connected: false
    readonly property string unavailableReason: detected ? "i3-ipc-not-wired" : "no-live-i3-socket"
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
            "available": false,
            "backendId": backendId,
            "capability": cap,
            "reason": unavailableReason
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
