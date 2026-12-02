pragma Singleton

import "hyprdispatch.js" as HyprDispatch
import qs.components.misc
import qs.config
import Hornero
import Hornero.Internal
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors

    readonly property HyprlandToplevel activeToplevel: Hyprland.activeToplevel?.wayland?.activated ? Hyprland.activeToplevel : null
    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int activeWsId: focusedWorkspace?.id ?? 1

    readonly property bool isHyprlandSession: (Quickshell.env("NIRI_SOCKET") ?? "") === "" && (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "") !== ""

    readonly property HyprKeyboard keyboard: extras?.devices?.keyboards?.find(kb => kb.main) ?? null
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout.split(",")[0] ?? "??"
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? "Unknown"
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property var extras: extrasLoader.item
    readonly property var options: extras?.options ?? null
    readonly property var devices: extras?.devices ?? null

    property bool hadKeyboard
    property string lastSpecialWorkspace: ""
    property bool isLua: false
    property bool _luaProbed: false
    property var _pendingDispatches: []

    signal configReloaded

    function _sendDispatch(request: string): void {
        Hyprland.dispatch(root.isLua ? HyprDispatch.toLuaDispatch(request) : request);
    }

    function dispatch(request: string): void {
        if (root.isHyprlandSession && !root._luaProbed && luaProbe.running) {
            root._pendingDispatches = [...root._pendingDispatches, request];
            return;
        }
        root._sendDispatch(request);
    }

    function refreshLuaMode(): void {
        if (!root.isHyprlandSession)
            return;
        root._luaProbed = false;
        if (luaProbe.running)
            return;
        luaProbe.out = "";
        luaProbe.running = true;
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values.filter(w => w.name.startsWith("special:") && w.lastIpcObject.windows > 0);

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedMonitor.lastIpcObject.specialWorkspace.name ?? "";

        if (!activeSpecial) {
            if (lastSpecialWorkspace) {
                const workspace = workspaces.values.find(w => w.name === lastSpecialWorkspace);
                if (workspace && workspace.lastIpcObject.windows > 0) {
                    dispatch(`workspace ${lastSpecialWorkspace}`);
                    return;
                }
            }
            dispatch(`workspace ${openSpecials[0].name}`);
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.name === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        dispatch(`workspace ${openSpecials[nextIndex].name}`);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function reloadDynamicConfs(): void {
        if (extras)
            extras.batchMessage(["keyword bindlni ,Caps_Lock,global,hornero:refreshDevices", "keyword bindlni ,Num_Lock,global,hornero:refreshDevices"]);
    }

    // HyprExtras can only install bindings while a Hyprland session owns the
    // IPC socket. The singleton is still available to QML in other sessions.
    Component.onCompleted: {
        if (root.isHyprlandSession) {
            refreshLuaMode();
            reloadDynamicConfs();
        }
    }

    onCapsLockChanged: {
        if (!Config.utilities.toasts.capsLockChanged)
            return;

        if (capsLock)
            Toaster.toast(qsTr("Caps lock enabled"), qsTr("Caps lock is currently enabled"), "letter-case-upper");
        else
            Toaster.toast(qsTr("Caps lock disabled"), qsTr("Caps lock is currently disabled"), "letter-case-upper");
    }

    onNumLockChanged: {
        if (!Config.utilities.toasts.numLockChanged)
            return;

        if (numLock)
            Toaster.toast(qsTr("Num lock enabled"), qsTr("Num lock is currently enabled"), "square-number-1");
        else
            Toaster.toast(qsTr("Num lock disabled"), qsTr("Num lock is currently disabled"), "hourglass");
    }

    onKbLayoutFullChanged: {
        if (hadKeyboard && Config.utilities.toasts.kbLayoutChanged)
            Toaster.toast(qsTr("Keyboard layout changed"), qsTr("Layout changed to: %1").arg(kbLayoutFull), "keyboard");

        hadKeyboard = !!keyboard;
    }

    Connections {
        target: Hyprland

        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n.endsWith("v2"))
                return;

            if (n === "configreloaded") {
                root.refreshLuaMode();
                root.configReloaded();
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
            } else if (n.includes("mon")) {
                Hyprland.refreshMonitors();
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
            } else if (n.includes("window") || n.includes("group") || ["pin", "fullscreen", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
            }
        }
    }

    Connections {
        target: root.focusedMonitor

        function onLastIpcObjectChanged(): void {
            const specialName = root.focusedMonitor.lastIpcObject.specialWorkspace.name;

            if (specialName && specialName.startsWith("special:")) {
                root.lastSpecialWorkspace = specialName;
            }
        }
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("HORNERO_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    IpcHandler {
        target: "hypr"

        function refreshDevices(): void {
            extras?.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => w.name.startsWith("special:") && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }
    }

    CustomShortcut {
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras?.refreshDevices()
        onReleased: extras?.refreshDevices()
    }

    Process {
        id: luaProbe

        property string out: ""

        running: false
        command: ["hyprctl", "eval", "return true"]
        stdout: StdioCollector {
            onStreamFinished: luaProbe.out += text
        }
        stderr: StdioCollector {
            onStreamFinished: luaProbe.out += text
        }
        onExited: exitCode => {
            const reply = luaProbe.out.trim();
            root.isLua = exitCode === 0 && !reply.includes("eval is only supported") && !reply.includes("unknown request") && !reply.startsWith("error:");
            root._luaProbed = true;
            const queued = root._pendingDispatches;
            root._pendingDispatches = [];
            for (let i = 0; i < queued.length; i++)
                root._sendDispatch(queued[i]);
        }
    }

    Loader {
        id: extrasLoader

        active: root.isHyprlandSession
        sourceComponent: HyprExtras {}
    }
}
