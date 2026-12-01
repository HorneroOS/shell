import Quickshell
import QtQuick

// MangoWC backend: detection only in this facade step. Its dwl-ipc /
// `watch all-clients` stream is not wired yet, so every capability is
// honestly unavailable and no workspace/window state is fabricated.
QtObject {
    id: root

    readonly property string backendId: "mango"
    readonly property bool detected: (Quickshell.env("MANGO_INSTANCE_SIGNATURE") ?? "") !== ""
    readonly property bool available: false
    readonly property bool connected: false
    readonly property string unavailableReason: detected ? "mango-ipc-not-wired" : "no-live-mango-socket"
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
