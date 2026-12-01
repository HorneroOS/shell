import Quickshell
import QtQuick

// labwc backend: no native workspace IPC. Until ext-workspace-v1 /
// wlr-foreign-toplevel wiring lands, it is honestly unavailable and
// returns no fabricated workspaces or windows.
QtObject {
    id: root

    readonly property string backendId: "labwc"
    readonly property bool detected: (Quickshell.env("LABWC_PID") ?? "") !== ""
    readonly property bool available: false
    readonly property bool connected: false
    readonly property string unavailableReason: detected ? "labwc-ipc-not-wired" : "no-live-labwc-session"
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
