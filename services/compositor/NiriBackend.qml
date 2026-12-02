import QtQuick
import qs.services

// Adapter wrapping services/Niri.qml, preserving its native IPC contract.
QtObject {
    id: root

    readonly property string backendId: "niri"
    readonly property bool available: Niri.available
    readonly property bool connected: Niri.connected
    readonly property string unavailableReason: available ? "" : "no-live-niri-socket"
    // Legacy map stays sourced from Niri itself; canonical caps are derived
    // only from facts Niri already reports, nothing is fabricated.
    readonly property var capabilities: ({
            workspaces: true,
            tags: false,
            specialWorkspaces: false,
            scratchpad: false,
            overview: false,
            windowGeometry: false,
            focusedWindowRect: false,
            keyboardLayoutRead: true,
            keyboardLayoutSwitch: true,
            dpms: true,
            gamma: false,
            outputManagement: false,
            windowRules: false,
            compositorTuning: false,
            extWorkspace: false,
            workspaceEvents: true,
            windowEvents: true,
            workspaceFocus: true,
            windowFocus: true,
            windowClose: true,
            windowFloatingToggle: true,
            fullscreen: true,
            fullscreenState: false,
            keyboardLayoutState: true,
            lockStatus: false,
            compositorLayoutControls: false,
            liveOutputMetadata: false,
            nativeWindowThumbnails: false,
            globalShortcuts: false,
            monitorPower: true,
            workspaceCreate: false,
            workspaceRename: false,
            nativeScreenshotSelection: true,
            customScreenshotRegion: false,
            screencastState: Niri.capabilities.screencastState === true,
            hyprlandTuning: false
        })

    function supports(cap: string): bool {
        return capabilities[cap] === true;
    }

    function unavailable(cap: string): var {
        return {
            "available": supports(cap),
            "backendId": backendId,
            "capability": cap,
            "reason": supports(cap) ? "" : unavailableReason || "unsupported"
        };
    }

    function workspacesForScreen(screen: var): var {
        return available && screen ? Niri.workspacesForOutput(screen.name) : [];
    }

    function allWindowSummaries(): var {
        if (!available)
            return [];
        const wsMap = ({});
        for (const ws of (Niri.workspaces ?? []))
            wsMap[ws.id] = ws.name ? String(ws.name) : String(ws.idx);
        return Niri.windows.map(w => ({
                    "id": w.id,
                    "address": String(w.id),
                    "title": w.title ?? "",
                    "appClass": w.app_id ?? "",
                    "workspaceId": w.workspace_id ?? null,
                    "workspaceName": wsMap[w.workspace_id] ?? "?",
                    "activated": w.is_focused === true || Niri.focusedWindowId === w.id,
                    "floating": w.is_floating === true,
                    "isNiri": true,
                    "wayland": null
                }));
    }

    function focusWorkspace(workspace: var): bool {
        return available && Niri.focusWorkspace(workspace.id);
    }
}
