pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../components/doctor.js" as Doctor
import "../power"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.modules.apps
import qs.services
import qs.config
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Control Center › Gaming: profiles, power, session and diagnostics.
// horneroctl is the single writer: `gaming selection show|set`,
// `gaming doctor` and `apps performance mode [set]` run with fixed
// argv (no shell, no package manager) and state is re-read after
// every run. Recording a selection installs nothing and Steam stays
// an explicit application opt-in. Power changes go through the ctl
// (via power-profiles-daemon, logind-mediated, not root) behind a two-step confirm. Gaming is Preview: detection is
// not hardware qualification and no performance is promised.
//
// Kept separate, never conflated:
// - The gaming experience mode (services/Experience.qml): shell
//   behaviour plus the Hyprland effects hook (services/GameMode.qml),
//   restored on leave/reload; the hook is unavailable on Niri.
// - Feral GameMode: per-process daemon, reported as the `gamemode`
//   doctor check. Not toggled here.
// - The experimental Gamescope session (greeter-selectable) is
//   reported read-only here; it is never launched from this pane.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    // Stable catalogue IDs (HorneroOS/hornero editions/catalogue.yaml).
    // IDs and titles only — package lists stay in the catalogue.
    readonly property var specializationModel: [
        { "id": "desktop-gaming", "title": qsTr("Desktop Gaming"), "note": qsTr("Default profile") },
        { "id": "handheld", "title": qsTr("Handheld"), "note": qsTr("Qualified hardware only") },
        { "id": "streaming", "title": qsTr("Streaming"), "note": "" },
        { "id": "multi-launcher", "title": qsTr("Multi-Launcher"), "note": "" },
        { "id": "vr", "title": qsTr("VR"), "note": qsTr("Experimental") },
        { "id": "advanced-compat", "title": qsTr("Advanced Compatibility"), "note": qsTr("User-managed opt-ins") }
    ]
    readonly property var applicationModel: [
        { "id": "steam", "title": "Steam", "note": qsTr("Proprietary — explicit opt-in") },
        { "id": "lutris", "title": "Lutris", "note": "" },
        { "id": "bottles", "title": "Bottles", "note": "" },
        { "id": "wine", "title": "Wine", "note": "" },
        { "id": "vkbasalt", "title": "vkBasalt", "note": "" },
        { "id": "obs-studio", "title": "OBS Studio", "note": "" },
        { "id": "heroic-games-launcher", "title": "Heroic Games Launcher", "note": qsTr("Reference-only — not installed") },
        { "id": "epic-games-launcher", "title": "Epic Games Launcher", "note": qsTr("Proprietary — guided setup, explicit opt-in"), "catalogId": "epic-games-launcher" },
        { "id": "fortnite", "title": "Fortnite", "note": qsTr("Launcher-managed (Epic Games) · EAC Linux v2 · explicit opt-in"), "catalogId": "fortnite" },
        { "id": "steamvr", "title": "SteamVR", "note": qsTr("Experimental — reference-only") }
    ]
    readonly property var performanceModel: ["power-saver", "balanced", "performance"]

    property var doctorChecks: []
    property string doctorError: ""
    property string doctorSummary: ""
    property bool doctorLoading: false
    property var selectedSpecializations: []
    property var selectedApplications: []
    property string selectionState: "unknown"
    property string actionError: ""
    property bool busy: false
    property string performanceCurrent: ""
    property var performanceAvailable: []
    property string performanceError: ""
    // Called with the CLI envelope when the running set command succeeds;
    // the title names it for a failure notice (services/Undo.qml).
    property var setDone: null
    property string setTitle: ""

    function refresh(): void {
        if (doctorProc.running || selectionProc.running || perfProc.running)
            return;
        root.doctorError = "";
        root.doctorLoading = true;
        doctorProc.running = true;
        selectionProc.running = true;
        perfProc.running = true;
    }

    function applyEnvelope(proc: Process, onOk: var): void {
        try {
            const env = JSON.parse(proc.out.trim());
            if (env.ok === true)
                onOk(env);
            else
                root.actionError = (env.message || qsTr("Gaming command failed")).toString();
        } catch (e) {
            root.actionError = qsTr("Gaming is unavailable (horneroctl did not answer).");
        }
    }

    function toggleId(kind: string, id: string, checked: bool): void {
        if (root.busy)
            return;
        let specs = root.selectedSpecializations.slice();
        let apps = root.selectedApplications.slice();
        const list = kind === "specialization" ? specs : apps;
        const at = list.indexOf(id);
        if (checked && at < 0)
            list.push(id);
        if (!checked && at >= 0)
            list.splice(at, 1);
        if (specs.length === 0 && apps.length === 0) {
            root.actionError = qsTr("Keep at least one specialization or application selected.");
            root.refresh();
            return;
        }
        root.busy = true;
        root.actionError = "";
        const argv = ["horneroctl", "--json", "gaming", "selection", "set"];
        for (const spec of specs)
            argv.push("--specialization", spec);
        for (const app of apps)
            argv.push("--application", app);
        setProc.command = argv;
        setProc.running = true;
    }

    // Switching the power profile applies at once (it is reversible by
    // picking another one) and offers Undo with the previous profile.
    function setPerformance(profile: string): void {
        if (root.busy || profile === root.performanceCurrent)
            return;
        const prev = root.performanceCurrent;
        root.runPerformance(profile, () => {
            // Undo runs the inverse command itself (it outlives this pane).
            if (prev !== "")
                Undo.offerCommand("power-profile", qsTr("Power profile %1").arg(profile), root.performanceArgs(prev), qsTr("Undo returns to %1.").arg(prev));
        });
    }

    function performanceArgs(profile: string): var {
        return ["horneroctl", "--json", "apps", "performance", "mode", "set", profile, "--yes"];
    }

    function runPerformance(profile: string, done: var): void {
        if (root.busy)
            return;
        root.busy = true;
        root.actionError = "";
        root.setDone = done;
        root.setTitle = qsTr("Power profile %1").arg(profile);
        setProc.command = root.performanceArgs(profile);
        setProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: Undo

        function onCommandFinished(key: string, ok: bool): void {
            if (key === "power-profile")
                root.refresh();
        }
    }

    Process {
        id: doctorProc

        command: ["horneroctl", "--json", "gaming", "doctor"]
        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                doctorProc.out += data;
            }
        }
        onStarted: doctorProc.out = ""
        onExited: {
            root.doctorLoading = false;
            const result = Doctor.parse(doctorProc.out);
            root.doctorChecks = result.checks;
            root.doctorSummary = result.summary;
            if (!result.available)
                root.doctorError = qsTr("Gaming health checks are unavailable right now.");
            else if (result.checks.length === 0)
                root.doctorError = qsTr("Gaming diagnostics returned no checks.");
        }
    }

    Process {
        id: selectionProc

        command: ["horneroctl", "--json", "gaming", "selection", "show"]
        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                selectionProc.out += data;
            }
        }
        onStarted: selectionProc.out = ""
        onExited: root.applyEnvelope(selectionProc, env => {
            const data = env.data || {};
            root.selectionState = (data.state || "unknown").toString();
            root.selectedSpecializations = (data.specializations || "").toString().split(",").filter(s => s.length > 0);
            root.selectedApplications = (data.applications || "").toString().split(",").filter(s => s.length > 0);
        })
    }

    Process {
        id: perfProc

        command: ["horneroctl", "--json", "apps", "performance", "mode"]
        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                perfProc.out += data;
            }
        }
        onStarted: perfProc.out = ""
        onExited: {
            try {
                const env = JSON.parse(perfProc.out.trim());
                const data = env.data || {};
                root.performanceCurrent = (data.current || "").toString();
                root.performanceAvailable = (data.available || "").toString().split(",").filter(s => s.length > 0);
                root.performanceError = env.ok === true ? "" : qsTr("Power profile unavailable.");
            } catch (e) {
                root.performanceCurrent = "";
                root.performanceAvailable = [];
                root.performanceError = qsTr("Power profile unavailable right now.");
            }
        }
    }

    Process {
        id: setProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                setProc.out += data;
            }
        }
        onStarted: setProc.out = ""
        onExited: {
            root.busy = false;
            const done = root.setDone;
            const title = root.setTitle;
            root.setDone = null;
            root.setTitle = "";
            root.applyEnvelope(setProc, () => {
                if (done)
                    done();
            });
            if (root.actionError !== "" && title !== "")
                Undo.report("power-profile", qsTr("%1 was not applied").arg(title), root.actionError);
            root.refresh();
        }
    }

    SplitPaneLayout {
        anchors.fill: parent

        rightContent: Component {
            StyledFlickable {
                flickableDirection: Flickable.VerticalFlick
                contentHeight: content.implicitHeight

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: parent
                }

                ColumnLayout {
                    id: content

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    spacing: Appearance.spacing.normal

                    PaneHeader {
                        paneId: "gaming"
                        intro: qsTr("Gaming is in Preview. Choose the gaming setups you want: Hornero remembers your choice and installs nothing until you confirm it. Hardware detection is a hint, not a guarantee that a game will run well.")
                    }

                    SectionContainer {
                        DoctorBoard {
                            Layout.fillWidth: true
                            edition: qsTr("Gaming")
                            checks: root.doctorChecks
                            loading: root.doctorLoading
                            error: root.doctorError
                            summary: root.doctorSummary
                        }

                        TextButton {
                            text: qsTr("Run doctor again")
                            Accessible.name: qsTr("Run Gaming doctor again")
                            enabled: !root.busy && !root.doctorLoading
                            onClicked: root.refresh()
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Profiles")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.selectionState === "recorded" ? qsTr("Selection recorded. No packages were installed or removed by recording it.") : root.selectionState === "not-selected" ? qsTr("No selection recorded yet. Choose a profile or individual applications below.") : qsTr("Reading selection…")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionError.length > 0
                            text: root.actionError
                            wrapMode: Text.WordWrap
                            color: Signal.palette.alert
                            font.pointSize: Appearance.font.size.small
                        }

                        Repeater {
                            model: root.specializationModel

                            SwitchRow {
                                required property var modelData

                                label: modelData.note.length > 0 ? `${modelData.title} — ${modelData.note}` : modelData.title
                                checked: root.selectedSpecializations.includes(modelData.id)
                                enabled: !root.busy
                                onToggled: checked => root.toggleId("specialization", modelData.id, checked)
                            }
                        }

                        TextButton {
                            text: qsTr("Refresh")
                            Accessible.name: qsTr("Refresh Gaming profiles, power and diagnostics")
                            enabled: !root.busy
                            onClicked: root.refresh()
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Applications")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        Repeater {
                            model: root.applicationModel

                            SwitchRow {
                                required property var modelData

                                label: modelData.note.length > 0 ? `${modelData.title} — ${modelData.note}` : modelData.title
                                checked: root.selectedApplications.includes(modelData.id)
                                enabled: !root.busy && modelData.id !== "heroic-games-launcher" && modelData.id !== "steamvr"
                                onToggled: checked => root.toggleId("application", modelData.id, checked)
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Steam is proprietary and always an explicit opt-in. Removing an application from the selection never deletes your files, settings, or games.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Epic Games Launcher in Hornero Apps")
                                type: TextButton.Tonal
                                onClicked: AppsStore.open("epic-games-launcher")
                            }

                            TextButton {
                                text: qsTr("Fortnite (EAC Linux v2) in Hornero Apps")
                                type: TextButton.Text
                                onClicked: AppsStore.open("fortnite")
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Epic Games Launcher and launcher-managed Fortnite require explicit proprietary consent and an Epic account. Local gaming readiness never guarantees upstream Epic/EAC server-side acceptance and never overrides Epic's supported Proton runtime.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    PerformanceProfilePanel {
                        Layout.fillWidth: true
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Competitive Gaming & EAC Linux v2")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Competitive anti-cheat support uses the signed CachyOS EAC Linux v2 kernel and boot loader images, keeping upstream signatures intact without re-signing. Inspect or plan kernel changes in Kernel Manager without automatic reboots.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        TextButton {
                            text: qsTr("Open Kernel Manager")
                            type: TextButton.Tonal
                            onClicked: root.session.navigateTo("updates", "kernel-manager")
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Performance mode")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.performanceError.length > 0 ? root.performanceError : root.performanceCurrent.length > 0 ? qsTr("Current profile: %1. Switching is reversible — pick another profile to change back. Performance can raise heat, fan noise, and battery use; no improvement is guaranteed.").arg(root.performanceCurrent) : qsTr("Reading power profile…")
                            wrapMode: Text.WordWrap
                            color: root.performanceError.length > 0 ? Signal.palette.alert : Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Repeater {
                            model: root.performanceModel

                            TextButton {
                                required property var modelData

                                text: modelData
                                Accessible.name: qsTr("Set power profile to %1").arg(modelData)
                                enabled: !root.busy && root.performanceAvailable.includes(modelData) && root.performanceCurrent !== modelData
                                onClicked: root.setPerformance(modelData)
                            }
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Gaming mode")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Quiets desktop animations, notifications, and background checks while you play, then restores everything afterwards.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        SwitchRow {
                            label: qsTr("Gaming mode")
                            checked: Experience.gaming
                            onToggled: checked => {
                                if (checked !== Experience.gaming)
                                    Experience.toggle("gaming");
                            }
                        }
                    }

                    AdvancedDisclosure {
                        Layout.fillWidth: true
                        session: root.session
                        sectionId: "gaming-advanced"
                        title: qsTr("Advanced")
                        summary: qsTr("Dedicated gaming session notes, power-mode separation, and compositor hooks.")

                        SectionContainer {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Compositor & daemon details")
                                font.pointSize: Appearance.font.size.large
                                font.weight: Appearance.font.weight.strong
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("The gaming experience mode quiets the shell (no motion or glow, notifications queued, telemetry paused under fullscreen) and trims Hyprland visual effects while you play, restoring them afterwards. It is separate from Feral GameMode (per-process performance) and from power profiles. Hyprland effects stay untouched on compositors without Hyprland tuning.")
                                wrapMode: Text.WordWrap
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }
                        }

                        SectionContainer {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Gaming session")
                                font.pointSize: Appearance.font.size.large
                                font.weight: Appearance.font.weight.strong
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("The experimental Gamescope session is chosen at the greeter (login screen), not launched from here. It fails closed when gamescope or Steam is missing; check the doctor above for both. For competitive anti-cheat, EAC Linux v2 requires upstream CachyOS signed artifacts (linux-cachyos-eac, systemd-boot-cachyos-signed) without sbctl re-signing, Secure Boot, and TPM 2.0; EAC/BattlEye still depend on publisher Proton enablement and upstream Epic server-side acceptance.")
                                wrapMode: Text.WordWrap
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }
                        }
                    }
                }
            }
        }
    }
}
