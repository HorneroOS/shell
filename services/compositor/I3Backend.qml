import Quickshell
import Quickshell.I3
import QtQuick

// Shared i3-IPC backend for Sway, Scroll and MiracleWM, parameterised by
// `variant`. Uses Quickshell's native I3 models (workspaces/monitors) over
// the compositor socket. `live` is set by the facade only after a one-shot
// socket liveness probe, so a stale SWAYSOCK/SCROLLSOCK/MIRACLESOCK never
// claims availability. Quickshell.I3 exposes no window list, so window
// summaries stay honestly empty and no window state is fabricated.
QtObject {
    id: root

    property string variant: "sway"
    property bool live: false
    readonly property string backendId: variant
    readonly property string socketPath: I3.socketPath ?? ""
    readonly property string socketEnv: variant === "scroll" ? (Quickshell.env("SCROLLSOCK") ?? Quickshell.env("SWAYSOCK") ?? "") : variant === "miracle" ? (Quickshell.env("MIRACLESOCK") ?? Quickshell.env("I3SOCK") ?? "") : (Quickshell.env("SWAYSOCK") ?? "")
    readonly property bool detected: socketEnv !== ""
    readonly property bool available: live && socketPath !== ""
    readonly property bool connected: available
    readonly property string unavailableReason: !detected ? "no-live-i3-socket" : !live ? "i3-socket-not-live" : "i3-ipc-not-connected"
    readonly property var workspaceList: connected ? I3.workspaces.values : []
    readonly property var monitorList: connected ? I3.monitors.values : []
    readonly property string focusedOutputName: {
        if (!connected)
            return "";
        const mon = monitorList.find(m => m.focused === true);
        if (mon && mon.name)
            return mon.name;
        const ws = workspaceList.find(w => w.focused === true);
        return ws?.monitor?.name ?? "";
    }
    readonly property var capabilities: ({
            workspaces: connected, tags: false, specialWorkspaces: false, scratchpad: false,
            overview: false, windowGeometry: false, focusedWindowRect: false,
            keyboardLayoutRead: false, keyboardLayoutSwitch: false, dpms: connected,
            gamma: false, outputManagement: false, windowRules: false,
            compositorTuning: false, extWorkspace: false,
            workspaceEvents: connected, windowEvents: false, workspaceFocus: connected,
            monitorPower: connected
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
        if (!connected || !screen)
            return [];
        return workspaceList.filter(ws => !ws.monitor || ws.monitor.name === screen.name);
    }

    function activeWorkspaceIdForScreen(screen: var, perMonitor: var): var {
        if (!connected)
            return null;
        if (perMonitor !== false && screen) {
            const onScreen = workspaceList.filter(ws => ws.monitor && ws.monitor.name === screen.name);
            const activeOnScreen = onScreen.find(ws => ws.focused === true || ws.active === true);
            if (activeOnScreen)
                return activeOnScreen.number ?? activeOnScreen.id ?? null;
        }
        const focused = workspaceList.find(ws => ws.focused === true);
        return focused ? (focused.number ?? focused.id ?? null) : null;
    }

    function focusWorkspaceDirection(direction: int): bool {
        if (!connected || direction === 0)
            return false;
        I3.dispatch(direction > 0 ? "workspace next_on_output" : "workspace prev_on_output");
        return true;
    }

    function setMonitorsPowered(powered: bool): bool {
        if (!connected)
            return false;
        I3.dispatch(powered ? "output * power on" : "output * power off");
        return true;
    }

    function allWindowSummaries(): var {
        return [];
    }

    function focusWorkspace(workspace: var): bool {
        if (!connected || !workspace)
            return false;
        if (typeof workspace.activate === "function") {
            workspace.activate();
            return true;
        }
        if (workspace.name !== undefined) {
            I3.dispatch(`workspace ${workspace.name}`);
            return true;
        }
        return false;
    }

    function dispatch(request: string): bool {
        if (!connected)
            return false;
        I3.dispatch(request);
        return true;
    }
}
