pragma Singleton

import ".."
import qs.modules.companion
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick

Searcher {
    id: root

    function transformSearch(search: string): string {
        return search.slice(Config.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: Config.launcher.useFuzzy.actions

    // Pristine compiled defaults. Config.launcher.actions is wholesale
    // replaced by the persisted shell.json list, so a new shipped action
    // (e.g. Welcome) would stay invisible for existing users. Merge by
    // name instead: every shipped default stays visible, persisted edits
    // win per action, and user-added custom entries are appended.
    LauncherConfig {
        id: bakedDefaults
    }

    Variants {
        id: variants

        model: {
            const live = Config.launcher.actions ?? [];
            const baked = bakedDefaults.actions ?? [];
            const byName = {};
            for (const a of live) {
                if (a && a.name)
                    byName[a.name] = a;
            }
            const bakedNames = {};
            const merged = baked.map(d => {
                if (!d || !d.name)
                    return d;
                bakedNames[d.name] = true;
                const o = byName[d.name] ?? {};
                return {
                    name: d.name,
                    icon: o.icon ?? d.icon,
                    description: o.description ?? d.description,
                    command: o.command ?? d.command,
                    enabled: o.enabled ?? d.enabled ?? true,
                    dangerous: o.dangerous ?? d.dangerous ?? false
                };
            });
            for (const a of live) {
                if (a && a.name && !bakedNames[a.name])
                    merged.push(a);
            }
            return merged.filter(a => (a.enabled ?? true) && (Config.launcher.enableDangerousActions || !(a.dangerous ?? false)));
        }

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ?? qsTr("Unnamed")
        readonly property string desc: modelData.description ?? qsTr("No description")
        readonly property string icon: modelData.icon ?? "help-circle"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "wallpaper" && command.length > 1 && command[1] === "random") {
                list.visibilities.launcher = false;
                Wallpapers.randomWallpaper();
            } else if (command[0] === "wallpaper" || (command[0] === "autocomplete" && command.length > 1 && command[1] === "wallpaper")) {
                list.visibilities.launcher = false;
                Qt.callLater(() => Wallpapers.openGallery());
            } else if (command[0] === "autocomplete" && command.length > 1) {
                list.search.text = `${Config.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "theme" && command.length > 1) {
                list.visibilities.launcher = false;
                ThemePipeline.applyTheme(command[1], "");
            } else if (command[0] === "mode" && command.length > 1) {
                // Experience modes (services/Experience.qml).
                list.visibilities.launcher = false;
                if (command[1] === "revert")
                    Experience.revert();
                else
                    Experience.set(command[1], "user");
            } else if (command[0] === "javiradio") {
                // In-process, so the open is the user's launcher gesture
                // (an IPC call could come from any process).
                list.visibilities.launcher = false;
                Qt.callLater(() => JaviRadio.openFrom("launcher"));
            } else if (command[0] === "layoutpicker") {
                list.visibilities.launcher = false;
                Visibilities.getForActive().layoutPicker = true;
            } else {
                list.visibilities.launcher = false;
                Quickshell.execDetached(command);
            }
        }
    }
}
