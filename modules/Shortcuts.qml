import qs.components.misc
import qs.modules.apps
import qs.modules.controlcenter
import qs.modules.welcome
import qs.services
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Compositor.hasFullscreenOnFocusedOutput()

    CustomShortcut {
        name: "controlCenter"
        description: "Toggle control center"
        onPressed: {
            if (WindowFactory.windows.length > 0)
                WindowFactory.closeAll();
            else
                WindowFactory.create();
        }
    }

    CustomShortcut {
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = Visibilities.getForActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    CustomShortcut {
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            visibilities.dashboard = !visibilities.dashboard;
        }
    }

    CustomShortcut {
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            visibilities.session = !visibilities.session;
        }
    }

    CustomShortcut {
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const visibilities = Visibilities.getForActive();
                visibilities.launcher = !visibilities.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    CustomShortcut {
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }


    CustomShortcut {
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            visibilities.sidebar = !visibilities.sidebar;
        }
    }

    CustomShortcut {
        name: "layoutPicker"
        description: "Toggle shell layout picker"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            visibilities.layoutPicker = !visibilities.layoutPicker;
        }
    }

    CustomShortcut {
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const visibilities = Visibilities.getForActive();
            visibilities.utilities = !visibilities.utilities;
        }
    }

    IpcHandler {
        target: "drawers"

        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const visibilities = Visibilities.getForActive();
                if (!visibilities)
                    return;
                visibilities[drawer] = !visibilities[drawer];
            } else {
                console.warn(`[IPC] Drawer "${drawer}" does not exist`);
            }
        }

        // Empty until a screen is active (startup): never throw over IPC.
        function list(): string {
            const visibilities = Visibilities.getForActive();
            if (!visibilities)
                return "";
            return Object.keys(visibilities).filter(k => typeof visibilities[k] === "boolean").join("\n");
        }

        // Deep link to any native or contributed Dashboard page:
        // `qs ipc call drawers dashboardTab <key>` records the request
        // and opens the dashboard on the active screen; the dashboard
        // content consumes the pending key when it loads.
        function dashboardTab(key: string): string {
            if (root.hasFullscreen)
                return "blocked by fullscreen";
            if (!Plugins.requestDashboardTab(key))
                return "unknown dashboard tab";
            const visibilities = Visibilities.getForActive();
            if (!visibilities)
                return "no active screen";
            visibilities.dashboard = true;
            return `opening: ${Plugins.pendingDashboardTabKey || key}`;
        }

        // Read-only: "true"/"false" for a known drawer, "" otherwise.
        // An empty list() ("") must not make "" a member: reject empty names.
        function state(drawer: string): string {
            if (drawer !== "" && list().split("\n").includes(drawer)) {
                const visibilities = Visibilities.getForActive();
                return visibilities && visibilities[drawer] ? "true" : "false";
            }
            return "";
        }
    }

    Connections {
        target: ShellActions

        function onSettingsRequested(): void {
            WindowFactory.create();
        }
    }

    IpcHandler {
        target: "controlCenter"

        function open(pane: string): string {
            const id = (pane ?? "").toString().trim();
            if (id === "") {
                if (!WindowFactory.create())
                    return "error: could not create Settings window";
                return "opened";
            }
            const target = PaneRegistry.resolveTarget(id);
            if (!target) {
                console.warn(`[IPC] Unknown control-center pane "${id}"`);
                return `error: unknown control-center pane ${id}`;
            }
            if (!WindowFactory.create(null, { pane: target.pane, section: target.section }))
                return "error: could not create Settings window";
            // Search sections open their host pane scrolled to the section.
            return target.section === "" ? `opened: ${target.pane}` : `opened: ${target.pane}#${target.section}`;
        }

        function close(): void {
            WindowFactory.closeAll();
        }
    }

    IpcHandler {
        target: "welcome"

        function open(page: string): void {
            Welcome.open((page ?? "").toString());
        }

        function close(): void {
            Welcome.close();
        }

        function status(): string {
            return JSON.stringify(Welcome.status());
        }
    }

    IpcHandler {
        target: "apps"

        function open(target: string): void {
            AppsStore.open((target ?? "").toString());
        }

        function close(): void {
            AppsStore.close();
        }

        function toggle(target: string): void {
            AppsStore.toggle((target ?? "").toString());
        }

        function status(): string {
            return JSON.stringify(AppsStore.status());
        }
    }

    IpcHandler {
        target: "toaster"

        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }
    }

    readonly property var _knownPopouts: ["network", "ethernet", "bluetooth", "audio", "battery", "clock", "weather", "activewindow", "kblayout", "lockstatus"]

    function _activePopoutHost(): var {
        const focusedName = Compositor.focusedOutputName || Quickshell.screens[0]?.name || "";
        const targetScreen = Quickshell.screens.find(s => s.name === focusedName) ?? Quickshell.screens[0] ?? null;
        if (!targetScreen)
            return null;
        const barSet = Visibilities.bars.get(targetScreen);
        if (!barSet)
            return null;
        return {
            screen: targetScreen,
            barSet: barSet,
            popouts: barSet.popouts
        };
    }

    function _findPopoutAnchor(barSet: var, name: string): var {
        const bars = barSet?.bars ?? [];
        const targetMap = ({
                "activewindow": "activeWindow",
                "clock": "clock",
                "weather": "weather"
            });
        const statusNames = ["network", "ethernet", "bluetooth", "audio", "battery", "kblayout", "lockstatus"];
        let fallbackOwner = null;
        let fallbackAnchor = null;

        for (const bw of bars) {
            let barItem = null;
            for (const ch of (bw?.children ?? [])) {
                if (ch && "item" in ch && ch.item && "surfaceOwner" in ch.item && typeof ch.item.allGroups === "function") {
                    barItem = ch.item;
                    break;
                }
            }
            if (!barItem)
                continue;
            if (!fallbackOwner && bw.visible) {
                fallbackOwner = barItem.surfaceOwner;
                fallbackAnchor = barItem.visualItem ?? bw;
            }
            const groups = barItem.allGroups();
            for (const g of groups) {
                const children = g?.layout?.children ?? [];
                for (const loader of children) {
                    if (!loader)
                        continue;
                    if (statusNames.includes(name) && loader.id === "statusIcons" && loader.item) {
                        const grid = loader.item.items;
                        if (grid) {
                            for (const trigger of grid.children) {
                                if (trigger && trigger.name === name && trigger.visible)
                                    return { anchor: trigger, owner: barItem.surfaceOwner };
                            }
                        }
                        if (loader.visible && loader.item) {
                            fallbackAnchor = loader.item;
                            fallbackOwner = barItem.surfaceOwner;
                        }
                    } else if (targetMap[name] && loader.id === targetMap[name] && loader.item) {
                        if (loader.visible)
                            return { anchor: loader.item, owner: barItem.surfaceOwner };
                        if (!fallbackAnchor) {
                            fallbackAnchor = loader.item;
                            fallbackOwner = barItem.surfaceOwner;
                        }
                    } else if (name === "battery" && loader.id === "battery" && loader.item && loader.visible) {
                        return { anchor: loader.item, owner: barItem.surfaceOwner };
                    } else if (name === "kblayout" && loader.id === "kbLayout" && loader.item && loader.visible) {
                        return { anchor: loader.item, owner: barItem.surfaceOwner };
                    }
                }
            }
        }
        if (fallbackAnchor && fallbackOwner)
            return { anchor: fallbackAnchor, owner: fallbackOwner };
        return null;
    }

    IpcHandler {
        target: "popouts"

        function list(): string {
            return root._knownPopouts.join("\n");
        }

        function open(name: string): string {
            const id = (name ?? "").toString().trim().toLowerCase();
            if (!root._knownPopouts.includes(id))
                return `error: unknown popout ${id}`;
            if (root.hasFullscreen)
                return "blocked by fullscreen";
            const host = root._activePopoutHost();
            if (!host || !host.popouts)
                return "no active screen";
            const target = root._findPopoutAnchor(host.barSet, id);
            if (!target)
                return "no active bar";
            host.popouts.openFor(id, target.anchor, target.owner, "keyboard");
            return `opened: ${id}`;
        }

        function close(): string {
            const host = root._activePopoutHost();
            if (!host || !host.popouts)
                return "no active screen";
            host.popouts.close();
            return "closed";
        }

        function toggle(name: string): string {
            const id = (name ?? "").toString().trim().toLowerCase();
            if (!root._knownPopouts.includes(id))
                return `error: unknown popout ${id}`;
            const host = root._activePopoutHost();
            if (!host || !host.popouts)
                return "no active screen";
            if (host.popouts.hasCurrent && host.popouts.currentName === id && !host.popouts.isDetached) {
                host.popouts.close();
                return `closed: ${id}`;
            }
            return open(id);
        }

        function status(): string {
            const host = root._activePopoutHost();
            if (!host || !host.popouts)
                return JSON.stringify({ open: false, name: "", detached: "" });
            return JSON.stringify({
                open: host.popouts.hasCurrent,
                name: host.popouts.currentName,
                detached: host.popouts.detachedMode
            });
        }
    }
}
