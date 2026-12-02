import Quickshell
import QtQuick
import qs.services

// Adapter wrapping services/Hypr.qml. No new Hyprland IPC is invented here.
QtObject {
    id: root

    readonly property string backendId: "hyprland"
    readonly property bool available: Hypr.isHyprlandSession
    readonly property bool connected: available
    readonly property string unavailableReason: available ? "" : "no-live-hyprland-socket"
    readonly property var capabilities: ({
            workspaces: true,
            tags: false,
            specialWorkspaces: true,
            scratchpad: true,
            overview: false,
            windowGeometry: true,
            focusedWindowRect: true,
            keyboardLayoutRead: true,
            keyboardLayoutSwitch: true,
            dpms: true,
            gamma: false,
            outputManagement: false,
            windowRules: true,
            compositorTuning: true,
            extWorkspace: false,
            workspaceEvents: true,
            windowEvents: true,
            workspaceFocus: true,
            windowFocus: true,
            windowClose: true,
            windowFloatingToggle: true,
            fullscreen: true,
            fullscreenState: true,
            keyboardLayoutState: true,
            lockStatus: true,
            compositorLayoutControls: true,
            liveOutputMetadata: true,
            nativeWindowThumbnails: true,
            globalShortcuts: true,
            monitorPower: true,
            workspaceCreate: true,
            workspaceRename: true,
            nativeScreenshotSelection: false,
            customScreenshotRegion: true,
            screencastState: false,
            hyprlandTuning: true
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
        return available ? Hypr.workspaces.values : [];
    }

    function allWindowSummaries(): var {
        if (!available)
            return [];
        return Hypr.toplevels.values.map(w => ({
                    "id": w.address,
                    "address": w.address,
                    "title": w.title ?? "",
                    "appClass": w.lastIpcObject?.class ?? "",
                    "workspaceId": w.workspace?.id ?? null,
                    "workspaceName": w.workspace?.name ?? "?",
                    "activated": w.wayland?.activated === true,
                    "floating": w.lastIpcObject?.floating === true,
                    "isNiri": false,
                    "wayland": w.wayland ?? null
                }));
    }

    function focusWorkspace(workspace: var): bool {
        if (!available)
            return false;
        Hypr.dispatch(`workspace ${workspace.id}`);
        return true;
    }

    function dispatch(request: string): bool {
        if (!available)
            return false;
        Hypr.dispatch(request);
        return true;
    }
}
