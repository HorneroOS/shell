pragma ComponentBehavior: Bound

import ".."
import "../components"
import "displays_helpers.js" as DisplaysHelpers
import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts
import Quickshell.Io

ChannelPanel {
    id: root

    property string currentTopologyKey: ""
    property string actionStatusText: ""
    property string compositor: ""
    property string configFormat: ""
    property string dropinPath: ""
    property string dropinIncluded: ""
    property string activeProfile: ""
    property string matchedProfile: ""
    property var profiles: []
    property bool statusAvailable: false
    readonly property bool busy: statusProc.running || profileMutProc.running || persistProc.running

    signal requestProfileApply(string profileId, string profileLabel)

    title: qsTr("Profiles & Persistence")
    readoutAvailable: root.activeProfile !== "" || root.currentTopologyKey !== ""
    readout: root.activeProfile !== "" ? root.activeProfile : root.currentTopologyKey

    function refresh(): void {
        if (!statusProc.running) {
            statusProc.out = "";
            statusProc.command = ["horneroctl", "displays", "status", "--json"];
            statusProc.running = true;
        }
        if (!listProc.running) {
            listProc.out = "";
            listProc.command = ["horneroctl", "displays", "profile", "list", "--json"];
            listProc.running = true;
        }
    }

    function persistConfirmed(): void {
        if (persistProc.running)
            return;
        persistProc.out = "";
        persistProc.command = ["horneroctl", "displays", "persist", "--yes", "--json"];
        persistProc.running = true;
    }

    function createProfile(label: string): void {
        const cleanLabel = String(label ?? "").trim();
        if (cleanLabel.length === 0 || profileMutProc.running)
            return;
        const id = DisplaysHelpers.slugifyProfileId(cleanLabel, root.currentTopologyKey || "display");
        profileMutProc.out = "";
        profileMutProc.actionKind = "save";
        profileMutProc.command = ["horneroctl", "displays", "profile", "save", id, "--name", cleanLabel, "--yes", "--json"];
        profileMutProc.running = true;
    }

    function deleteProfile(id: string): void {
        if (!id || profileMutProc.running)
            return;
        profileMutProc.out = "";
        profileMutProc.actionKind = "delete";
        profileMutProc.command = ["horneroctl", "displays", "profile", "delete", id, "--yes", "--json"];
        profileMutProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: statusProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                statusProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(statusProc.out.trim());
                if (payload && payload.ok && payload.data) {
                    const d = payload.data;
                    root.statusAvailable = true;
                    root.compositor = String(d.compositor ?? "");
                    root.configFormat = String(d.configFormat ?? "");
                    root.dropinPath = String(d.dropinPath ?? "");
                    root.dropinIncluded = String(d.dropinIncluded ?? "");
                    root.activeProfile = String(d.activeProfile ?? "");
                    root.matchedProfile = String(d.matchedProfile ?? "");
                    if (String(d.topologyKey ?? "") !== "")
                        root.currentTopologyKey = String(d.topologyKey);
                    if (String(d.profilesJson ?? "") !== "") {
                        const parsed = JSON.parse(d.profilesJson);
                        if (Array.isArray(parsed))
                            root.profiles = parsed;
                    }
                } else {
                    root.statusAvailable = false;
                }
            } catch (e) {
                root.statusAvailable = false;
            }
        }
    }

    Process {
        id: listProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                listProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(listProc.out.trim());
                if (payload && payload.ok && payload.data) {
                    const d = payload.data;
                    if (String(d.activeProfile ?? "") !== "")
                        root.activeProfile = String(d.activeProfile);
                    if (String(d.matchedProfile ?? "") !== "")
                        root.matchedProfile = String(d.matchedProfile);
                    if (String(d.topologyKey ?? "") !== "" && root.currentTopologyKey === "")
                        root.currentTopologyKey = String(d.topologyKey);
                    if (String(d.profilesJson ?? "") !== "") {
                        const parsed = JSON.parse(d.profilesJson);
                        if (Array.isArray(parsed))
                            root.profiles = parsed;
                    }
                }
            } catch (e) {
                // Keep existing list when horneroctl is unavailable.
            }
        }
    }

    Process {
        id: profileMutProc

        property string out: ""
        property string actionKind: ""

        stdout: SplitParser {
            onRead: data => {
                profileMutProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(profileMutProc.out.trim());
                root.actionStatusText = payload.message ? String(payload.message) : "";
                if (payload.ok && profileMutProc.actionKind === "save")
                    profileNameField.text = "";
            } catch (e) {
                root.actionStatusText = qsTr("Display profile command did not respond.");
            }
            root.refresh();
        }
    }

    Process {
        id: persistProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                persistProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(persistProc.out.trim());
                if (payload && payload.data) {
                    if (payload.data.dropinIncluded !== undefined)
                        root.dropinIncluded = String(payload.data.dropinIncluded);
                    if (payload.data.dropinPath !== undefined)
                        root.dropinPath = String(payload.data.dropinPath);
                }
                root.actionStatusText = payload.message ? String(payload.message) : "";
            } catch (e) {
                // Best-effort persistence when horneroctl displays is available.
            }
            root.refresh();
        }
    }

    SettingRow {
        visible: root.statusAvailable && root.dropinIncluded === "false"
        label: qsTr("Startup drop-in not included")
        description: {
            if (root.configFormat === "niri-kdl")
                return qsTr("Niri config.kdl does not include outputs-user.kdl yet. Add `include \"outputs-user.kdl\"` to ~/.config/niri/config.kdl so confirmed settings load on login (%1).").arg(root.dropinPath);
            if (root.configFormat === "hypr-lua")
                return qsTr("Hyprland config does not reference %1 yet. Load it in hyprland.lua so confirmed settings apply on login.").arg(root.dropinPath);
            return qsTr("Hyprland config does not source %1 yet. Include it in hyprland.conf so confirmed settings apply on login.").arg(root.dropinPath);
        }
    }

    SettingRow {
        label: qsTr("Startup configuration")
        description: root.statusAvailable
            ? qsTr("Topology %1 · drop-in %2 (%3)").arg(root.currentTopologyKey || qsTr("unknown")).arg(root.dropinPath || qsTr("unavailable")).arg(root.dropinIncluded === "true" ? qsTr("included") : qsTr("not included"))
            : qsTr("Run horneroctl displays status to inspect persistence drop-ins.")

        TextButton {
            text: qsTr("Write startup config")
            type: TextButton.Tonal
            disabled: root.busy || !root.statusAvailable
            onClicked: root.persistConfirmed()
        }
    }

    SettingRow {
        label: qsTr("Create display profile")
        description: qsTr("Snapshot current outputs for topology %1.").arg(root.currentTopologyKey || qsTr("connected"))

        below: [
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledTextField {
                    id: profileNameField

                    Layout.fillWidth: true
                    placeholderText: qsTr("Profile name (e.g. Desk dock)")
                    Accessible.name: qsTr("New display profile name")
                    onAccepted: {
                        if (text.trim().length > 0 && !root.busy)
                            root.createProfile(text);
                    }
                }

                TextButton {
                    text: qsTr("Create profile")
                    type: TextButton.Filled
                    disabled: root.busy || profileNameField.text.trim().length === 0
                    onClicked: root.createProfile(profileNameField.text)
                }
            }
        ]
    }

    Repeater {
        model: root.profiles

        delegate: SettingRow {
            id: profRow

            required property var modelData
            readonly property bool isActive: modelData.id === root.activeProfile
            readonly property bool matchesTopology: root.currentTopologyKey !== "" && modelData.topologyKey === root.currentTopologyKey

            label: modelData.name || modelData.id
            description: {
                const count = Array.isArray(modelData.outputs) ? modelData.outputs.length : 0;
                const topo = modelData.topologyKey || qsTr("any topology");
                const parts = [`${topo}`, qsTr("%1 output(s)").arg(count)];
                if (profRow.isActive)
                    parts.push(qsTr("Active"));
                else if (profRow.matchesTopology)
                    parts.push(qsTr("Matches current displays"));
                return parts.join(" · ");
            }

            TextButton {
                text: profRow.isActive ? qsTr("Active") : qsTr("Activate")
                type: profRow.isActive ? TextButton.Filled : TextButton.Tonal
                disabled: root.busy
                onClicked: root.requestProfileApply(profRow.modelData.id, profRow.modelData.name || profRow.modelData.id)
            }

            TextButton {
                text: qsTr("Delete")
                type: TextButton.Text
                disabled: root.busy
                onClicked: root.deleteProfile(profRow.modelData.id)
            }
        }
    }

    SettingRow {
        visible: root.profiles.length === 0
        label: qsTr("No saved profiles")
        description: qsTr("Create a profile above to switch monitor layouts with 15 s Safe Apply confirmation.")
    }

    SettingRow {
        visible: root.actionStatusText !== ""
        label: qsTr("Profile status")
        description: root.actionStatusText
    }
}
