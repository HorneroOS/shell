import "streams.js" as Streams
import Quickshell
import Quickshell.Io
import QtQuick

// MangoWC backend. Mango speaks dwl-ipc-unstable-v2 on the compositor side;
// the user-facing stream is `mmsg watch`, spawned only when the facade has
// proven the Mango socket live (`live`). Lines are normalised by streams.js;
// unrecognised lines are dropped, so tags/clients stay empty and every
// capability stays false until a real snapshot arrives. Zero idle cost: no
// process runs when Mango is not the live session.
Item {
    id: root

    visible: false
    property bool live: false
    property var tags: []
    property var clients: []
    property var monitors: []
    property bool snapshotReceived: false
    property string lastError: ""

    readonly property string backendId: "mango"
    readonly property bool detected: (Quickshell.env("MANGO_INSTANCE_SIGNATURE") ?? "") !== ""
    readonly property bool available: live
    readonly property bool connected: live && snapshotReceived
    readonly property string unavailableReason: !detected ? "no-live-mango-socket" : !live ? "mango-socket-not-live" : "mango-ipc-awaiting-snapshot"
    readonly property var capabilities: ({
            workspaces: false, tags: connected, specialWorkspaces: false, scratchpad: false,
            overview: false, windowGeometry: connected, focusedWindowRect: false,
            keyboardLayoutRead: false, keyboardLayoutSwitch: false, dpms: false,
            gamma: false, outputManagement: false, windowRules: false,
            compositorTuning: false, extWorkspace: false,
            workspaceEvents: connected, windowEvents: connected, workspaceFocus: false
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

    function consumeLine(line: string): void {
        const parsed = Streams.parseMangoLine(line);
        if (!parsed)
            return;
        snapshotReceived = true;
        if (parsed.kind === "monitors")
            monitors = parsed.monitors;
        else if (parsed.kind === "clients")
            clients = parsed.clients;
        else if (parsed.kind === "tags")
            tags = parsed.tags;
    }

    function workspacesForScreen(screen: var): var {
        if (!connected)
            return [];
        const mon = monitors.find(m => screen && m.name === screen.name) ?? monitors[0];
        return mon ? mon.tags : tags;
    }

    function allWindowSummaries(): var {
        if (!connected)
            return [];
        return clients.map(c => ({
                    "id": c.id ?? "",
                    "address": String(c.id ?? ""),
                    "title": c.title,
                    "appClass": c.appId,
                    "workspaceId": c.tagId ?? null,
                    "workspaceName": c.tagId !== undefined && c.tagId !== null ? String(c.tagId) : "?",
                    "activated": c.focused,
                    "floating": c.floating,
                    "isNiri": false,
                    "wayland": null
                }));
    }

    function focusWorkspace(workspace: var): bool {
        return false;
    }

    Process {
        id: watchClients

        running: root.live
        command: ["mmsg", "watch", "all-clients"]
        stdout: SplitParser {
            onRead: data => root.consumeLine(data)
        }
        stderr: StdioCollector {
            onStreamFinished: root.lastError = text.trim()
        }
        onExited: {
            root.snapshotReceived = false;
            root.tags = [];
            root.clients = [];
            root.monitors = [];
        }
    }

    Process {
        id: watchMonitors

        running: root.live
        command: ["mmsg", "watch", "all-monitors"]
        stdout: SplitParser {
            onRead: data => root.consumeLine(data)
        }
        onExited: {
            if (!watchClients.running) {
                root.snapshotReceived = false;
                root.monitors = [];
            }
        }
    }
}
