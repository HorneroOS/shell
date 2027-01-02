pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../components/doctor.js" as Doctor
import "../../../services/profiles.js" as Profiles
import qs.components
import qs.components.controls
import qs.components.containers
import qs.components.effects
import qs.services
import qs.config
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Control Center › Studio: workload and application selection manager.
// horneroctl is the single writer of Studio selection state: this pane
// only invokes `horneroctl studio selection show|set`,
// `horneroctl studio doctor` and `horneroctl studio mode …` with fixed
// argv (no shell, no package manager) and re-reads state after every
// run. Recording a selection is
// user intent only — no package is installed or removed here, and
// removing a workload never touches user data, settings, or projects.
// Studio is a Supported HorneroOS edition; diagnostics come live from
// horneroctl studio doctor.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    // Stable catalogue IDs (HorneroOS/hornero editions/catalogue.yaml).
    // IDs and display titles only — package lists stay in the catalogue.
    readonly property var specializationModel: [
        { "id": "audio-music-production", "title": qsTr("Audio & Music Production") },
        { "id": "video-editing-post-production", "title": qsTr("Video Editing & Post-Production") },
        { "id": "streaming-content-creation", "title": qsTr("Streaming & Content Creation") },
        { "id": "graphic-design-illustration", "title": qsTr("Graphic Design & Illustration") },
        { "id": "photography-raw-processing", "title": qsTr("Photography & RAW Processing") },
        { "id": "3d-animation-vfx", "title": qsTr("3D, Animation & VFX") },
        { "id": "game-development", "title": qsTr("Game Development") },
        { "id": "maker-cad", "title": qsTr("Maker & CAD") },
        { "id": "complete-creative-workstation", "title": qsTr("Complete Creative Workstation") },
        { "id": "custom-selection", "title": qsTr("Custom Selection") }
    ]
    readonly property var applicationModel: [
        { "id": "ardour", "title": "Ardour", "note": "" },
        { "id": "guitarix", "title": "Guitarix", "note": "" },
        { "id": "carla", "title": "Carla", "note": "" },
        { "id": "audacity", "title": "Audacity", "note": "" },
        { "id": "reaper", "title": "REAPER", "note": qsTr("Proprietary — vendor EULA, explicit opt-in") },
        { "id": "yabridge", "title": "yabridge", "note": qsTr("Windows VST bridge — needs Wine and your own plugins") },
        { "id": "obs-studio", "title": "OBS Studio", "note": "" },
        { "id": "kdenlive", "title": "Kdenlive", "note": "" },
        { "id": "blender", "title": "Blender", "note": "" },
        { "id": "krita", "title": "Krita", "note": "" },
        { "id": "gimp", "title": "GIMP", "note": "" },
        { "id": "inkscape", "title": "Inkscape", "note": "" },
        { "id": "darktable", "title": "darktable", "note": "" },
        { "id": "rawtherapee", "title": "RawTherapee", "note": "" },
        { "id": "graphite", "title": "Graphite", "note": qsTr("Experimental") },
        { "id": "penpot", "title": "Penpot", "note": qsTr("Reference-only — browser tool, not installed") },
        { "id": "scribus", "title": "Scribus", "note": "" },
        { "id": "freecad", "title": "FreeCAD", "note": "" },
        { "id": "godot", "title": "Godot", "note": "" },
        { "id": "artcraft-launcher", "title": "ArtCraft Launcher", "note": qsTr("Experimental — managed by ArtCraft Launcher, manual opt-in only") }
    ]

    property var selectedSpecializations: []
    property var selectedApplications: []
    property string selectionState: "unknown"
    property string selectionError: ""
    property string actionError: ""
    property var doctorChecks: []
    property string doctorSummary: ""
    property string doctorError: ""
    property bool doctorLoading: false
    property string artcraftState: "unknown"
    property string artcraftVersion: "unknown"
    property bool busy: false
    property string audioMode: "unknown"
    property string previousAudioMode: ""
    property bool performanceActive: false
    property bool modeKnown: false
    property var jobsModel: []
    property bool jobsKnown: false
    property string jobsError: ""
    property string jobLogText: ""
    property string jobAdapter: "ffmpeg-export"
    property string jobInput: ""
    property string jobOutput: ""
    property string armedRunId: ""
    property bool profilesAvailable: false
    property string activeProfileId: ""
    property string activeProfileName: ""
    property var quickProfiles: []
    property bool routingAvailable: false
    property var routingKits: []
    property string routingError: ""
    property bool qpwgraphInstalled: false

    function refresh(): void {
        if (selectionProc.running || doctorProc.running || modeProc.running || jobsProc.running)
            return;
        root.selectionError = "";
        selectionProc.command = ["horneroctl", "--json", "studio", "selection", "show"];
        selectionProc.running = true;
        doctorProc.command = ["horneroctl", "--json", "studio", "doctor"];
        root.doctorLoading = true;
        doctorProc.running = true;
        modeProc.command = ["horneroctl", "--json", "studio", "mode"];
        modeProc.running = true;
        jobsProc.command = ["horneroctl", "--json", "studio", "jobs", "list"];
        jobsProc.running = true;
        appProc.command = ["horneroctl", "--json", "studio", "app", "show", "artcraft-launcher"];
        appProc.running = true;
        if (!profileListProc.running) {
            profileListProc.command = ["horneroctl", "--json", "profile", "list"];
            profileListProc.running = true;
        }
        if (!routingProc.running) {
            routingProc.command = ["horneroctl", "--json", "studio", "routing", "status"];
            routingProc.running = true;
        }
        if (!qpwgraphProbeProc.running) {
            qpwgraphProbeProc.command = ["which", "qpwgraph"];
            qpwgraphProbeProc.running = true;
        }
    }

    function kitState(kitId: string): var {
        for (let i = 0; i < root.routingKits.length; i++) {
            if (root.routingKits[i].id === kitId)
                return root.routingKits[i];
        }
        return {
            "id": kitId,
            "name": kitId,
            "description": "",
            "active": false,
            "external": false,
            "configFile": ""
        };
    }

    function kitTitle(kitId: string): string {
        if (kitId === "live-call")
            return qsTr("Live Call Bus");
        if (kitId === "browser-backing")
            return qsTr("Browser Backing Sink");
        if (kitId === "reaper-low-latency")
            return qsTr("REAPER Low-Latency JACK Rule");
        return kitId;
    }

    function kitDescription(kitId: string): string {
        if (kitId === "live-call")
            return qsTr("Creates virtual REAPER Lesson Mic, REAPER Program, and Discord Call endpoints.");
        if (kitId === "browser-backing")
            return qsTr("Creates an isolated Browser Backing sink to feed backing tracks into your DAW.");
        if (kitId === "reaper-low-latency")
            return qsTr("Applies a scoped 256/48000 scheduling period to REAPER via pipewire-jack.");
        return "";
    }

    function toggleRoutingKit(kitId: string, enable: bool): void {
        root.runModeAction(["horneroctl", "--json", "studio", "routing", enable ? "enable" : "disable", kitId, "--yes"]);
    }

    function captureStudioSnapshot(): void {
        const slug = "studio-" + Math.floor(Date.now() / 1000);
        root.runModeAction(["horneroctl", "--json", "profile", "capture", slug, "--name", "Studio Snapshot", "--domains", "experience,audio,power,extensions,apps", "--yes"]);
    }

    // Job actions reuse the single fixed-argv writer: cancellation is
    // an explicit per-job user action, and horneroctl owns the state
    // transition. No job is submitted, inferred, or polled from
    // application processes here.
    function runJobAction(argv: var): void {
        root.runModeAction(argv);
    }

    // Queue-only submission: no --execute, so nothing runs until the
    // user separately confirms Run for the queued job. horneroctl
    // validates adapter/input/output and never overwrites output.
    function queueJob(): void {
        if (root.busy)
            return;
        if (root.jobInput.trim().length === 0 || root.jobOutput.trim().length === 0) {
            root.actionError = qsTr("Choose an input and an output path first.");
            return;
        }
        root.armedRunId = "";
        root.runModeAction(["horneroctl", "--json", "studio", "jobs", "submit", "--adapter", root.jobAdapter, "--input", root.jobInput.trim(), "--output", root.jobOutput.trim()]);
    }

    // Two-step Run: first click arms, second click executes with the
    // CLI --yes gate. Running changes files, so it is never one-click.
    function runJob(id: string): void {
        if (root.busy)
            return;
        if (root.armedRunId !== id) {
            root.armedRunId = id;
            return;
        }
        root.armedRunId = "";
        root.runModeAction(["horneroctl", "--json", "studio", "jobs", "run", id, "--yes"]);
    }

    function showJobLog(id: string): void {
        if (root.busy)
            return;
        logProc.command = ["horneroctl", "--json", "studio", "jobs", "log", id];
        logProc.running = true;
    }

    // Mode actions go through the same fixed-argv writer as selection:
    // horneroctl owns opt-in checks, previous-state recording, and
    // restore. This pane never touches power or PipeWire directly.
    function runModeAction(argv: var): void {
        if (root.busy)
            return;
        root.busy = true;
        root.actionError = "";
        setProc.command = argv;
        setProc.running = true;
    }

    function applyEnvelope(proc: Process, onOk: var): void {
        try {
            const env = JSON.parse(proc.out.trim());
            if (env.ok === true) {
                onOk(env);
            } else {
                root.actionError = (env.message || qsTr("Studio command failed")).toString();
            }
        } catch (e) {
            root.actionError = qsTr("Studio is unavailable right now.");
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
        const argv = ["horneroctl", "--json", "studio", "selection", "set"];
        for (const spec of specs)
            argv.push("--specialization", spec);
        for (const app of apps)
            argv.push("--application", app);
        setProc.command = argv;
        setProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: selectionProc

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
        id: doctorProc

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
            root.doctorError = result.available ? "" : qsTr("Studio health is unavailable: the system helper did not answer. Refresh to try again.");
        }
    }

    Process {
        id: appProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                appProc.out += data;
            }
        }
        onStarted: appProc.out = ""
        onExited: {
            try {
                const env = JSON.parse(appProc.out.trim());
                const data = env.data || {};
                root.artcraftState = env.ok === true ? (data.state || "unknown").toString() : "unknown";
                root.artcraftVersion = (data.version || "unknown").toString();
            } catch (e) {
                root.artcraftState = "unknown";
                root.artcraftVersion = "unknown";
            }
        }
    }

    Process {
        id: modeProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                modeProc.out += data;
            }
        }
        onStarted: modeProc.out = ""
        onExited: {
            try {
                const env = JSON.parse(modeProc.out.trim());
                const data = env.data || {};
                root.audioMode = (data.audio_mode || "unknown").toString();
                root.previousAudioMode = (data.previous_audio_mode || "").toString();
                root.performanceActive = data.performance_active === "true";
                root.modeKnown = env.ok === true;
            } catch (e) {
                root.modeKnown = false;
                root.audioMode = "unknown";
            }
        }
    }

    Process {
        id: jobsProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                jobsProc.out += data;
            }
        }
        onStarted: jobsProc.out = ""
        onExited: {
            try {
                const env = JSON.parse(jobsProc.out.trim());
                const data = env.data || {};
                const count = parseInt(data.count || "0", 10);
                const rows = [];
                for (let i = 0; i < count; i++) {
                    const parts = (data["job_" + i] || "").toString().split("\t");
                    if (parts.length === 5) {
                        rows.push({
                            "id": parts[0],
                            "state": parts[1],
                            "adapter": parts[2],
                            "input": parts[3],
                            "output": parts[4]
                        });
                    }
                }
                root.jobsModel = rows;
                root.jobsKnown = env.ok === true;
                root.jobsError = env.ok === true ? "" : qsTr("Job state unavailable right now.");
            } catch (e) {
                root.jobsModel = [];
                root.jobsKnown = false;
                root.jobsError = qsTr("Job state unavailable right now.");
            }
        }
    }

    Process {
        id: logProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                logProc.out += data;
            }
        }
        onStarted: logProc.out = ""
        onExited: {
            try {
                const env = JSON.parse(logProc.out.trim());
                // horneroctl redacts secrets on every log read; this
                // pane only displays what the CLI returns.
                root.jobLogText = (env.message || "").toString();
            } catch (e) {
                root.jobLogText = qsTr("Job log unavailable right now.");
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
            root.applyEnvelope(setProc, () => {});
            root.refresh();
        }
    }

    Process {
        id: profileListProc

        stdout: StdioCollector {
            onStreamFinished: {
                const res = Profiles.parseProfileList(text);
                root.profilesAvailable = res.available;
                root.activeProfileId = res.active;
                root.quickProfiles = res.profiles.slice(0, 6);
                let activeName = "";
                for (let i = 0; i < res.profiles.length; i++) {
                    if (res.profiles[i].id === res.active) {
                        activeName = res.profiles[i].name;
                        break;
                    }
                }
                root.activeProfileName = activeName;
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.profilesAvailable) {
                root.quickProfiles = [];
                root.activeProfileId = "";
                root.activeProfileName = "";
            }
        }
    }

    Process {
        id: routingProc

        stdout: StdioCollector {
            onStreamFinished: {
                const res = Profiles.parseRoutingStatus(text);
                root.routingAvailable = res.available;
                root.routingKits = res.kits;
                root.routingError = res.available ? "" : res.error;
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.routingAvailable && root.routingError.length === 0) {
                root.routingKits = [];
                root.routingError = qsTr("Routing kits unavailable right now.");
            }
        }
    }

    Process {
        id: qpwgraphProbeProc

        onExited: (exitCode, exitStatus) => {
            root.qpwgraphInstalled = exitCode === 0 && exitStatus === 0;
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
                        paneId: "studio"
                        intro: qsTr("Studio is a Supported edition. Choose the kinds of creative work you do on this computer: Hornero remembers your choice, and installing the related apps is a separate step you review and confirm later.")
                    }

                    SectionContainer {
                        DoctorBoard {
                            Layout.fillWidth: true
                            edition: qsTr("Studio")
                            checks: root.doctorChecks
                            loading: root.doctorLoading
                            error: root.doctorError
                            summary: root.doctorSummary
                        }

                        TextButton {
                            text: qsTr("Run doctor again")
                            Accessible.name: qsTr("Run Studio doctor again")
                            enabled: !root.busy && !root.doctorLoading
                            onClicked: root.refresh()
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Workspace Profiles & Snapshots")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.profilesAvailable
                                ? qsTr("Active profile: %1").arg(root.activeProfileName || root.activeProfileId || qsTr("Custom / Unsaved"))
                                : qsTr("Workspace profiles are not available yet")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Flow {
                            Layout.fillWidth: true
                            visible: root.quickProfiles.length > 0
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.quickProfiles

                                delegate: TextButton {
                                    required property var modelData

                                    text: modelData.id === root.activeProfileId ? qsTr("%1 (Active)").arg(modelData.name) : modelData.name
                                    type: modelData.id === root.activeProfileId ? TextButton.Filled : TextButton.Tonal
                                    disabled: root.busy || modelData.id === root.activeProfileId
                                    onClicked: root.runModeAction(["horneroctl", "--json", "profile", "apply", modelData.id, "--yes"])
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Capture Studio Snapshot")
                                Accessible.name: qsTr("Capture Studio Snapshot")
                                disabled: root.busy || !root.profilesAvailable
                                onClicked: root.captureStudioSnapshot()
                            }

                            TextButton {
                                text: qsTr("Manage Profiles")
                                Accessible.name: qsTr("Open Profiles pane")
                                type: TextButton.Tonal
                                onClicked: root.session.navigateTo("profiles", "")
                            }
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Readiness")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        // First-run checklist derived strictly from recorded
                        // selection state and live read-only studio doctor data.
                        StyledText {
                            Layout.fillWidth: true
                            text: (root.selectionState === "recorded" ? qsTr("✓ Selection recorded") : qsTr("○ Record a selection below")) + "\n" + (root.doctorLoading ? qsTr("○ Running Studio doctor checks…") : (root.doctorChecks.length > 0 ? (Doctor.passing(root.doctorChecks) === root.doctorChecks.length ? qsTr("✓ Studio doctor: all %1 checks passed").arg(root.doctorChecks.length) : qsTr("○ Studio doctor: %1 of %2 checks passed").arg(Doctor.passing(root.doctorChecks)).arg(root.doctorChecks.length)) : qsTr("○ Studio doctor unavailable")))
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Selection")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.selectionState === "recorded" ? qsTr("Selection recorded. No packages were installed or removed by recording it.") : root.selectionState === "not-selected" ? qsTr("No selection recorded yet. Choose a specialization or individual applications below.") : qsTr("Reading selection…")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionError.length > 0 || root.selectionError.length > 0
                            text: root.actionError.length > 0 ? root.actionError : root.selectionError
                            wrapMode: Text.WordWrap
                            color: Signal.palette.alert
                            font.pointSize: Appearance.font.size.small
                        }

                        TextButton {
                            text: qsTr("Refresh")
                            Accessible.name: qsTr("Refresh Studio selection and health")
                            enabled: !root.busy
                            onClicked: root.refresh()
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Specializations")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        Repeater {
                            model: root.specializationModel

                            SwitchRow {
                                required property var modelData

                                label: modelData.title
                                checked: root.selectedSpecializations.includes(modelData.id)
                                enabled: !root.busy
                                onToggled: checked => root.toggleId("specialization", modelData.id, checked)
                            }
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
                                enabled: !root.busy && modelData.id !== "penpot"
                                onToggled: checked => root.toggleId("application", modelData.id, checked)
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Removing a workload or application from the selection never deletes your files, settings, or projects.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    AdvancedDisclosure {
                        Layout.fillWidth: true
                        session: root.session
                        sectionId: "studio-advanced"
                        title: qsTr("Advanced")
                        summary: qsTr("Audio routing kits, performance modes, ArtCraft launcher, and render jobs.")

                        SectionContainer {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("ArtCraft Launcher")
                                font.pointSize: Appearance.font.size.large
                                font.weight: Appearance.font.weight.strong
                            }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Experimental, early-alpha. State: %1. Launcher version: %2 (reported by the launcher itself).").arg(root.artcraftState).arg(root.artcraftVersion)
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Managed by ArtCraft Launcher, outside system package repositories. Selecting it above only records your intent; installation is a separate manual step documented in the English Studio ArtCraft runbook, and removing the selection never uninstalls it.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Audio routing & health")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        // Read-only view over the existing Audio service
                        // (Quickshell Pipewire). Shell owns no second
                        // audio graph: devices and streams come from the
                        // shared backend, and anything the backend does
                        // not expose reliably is labelled unsupported
                        // instead of being estimated.
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Output: %1").arg(Audio.sink ? (Audio.sink.description || Audio.sink.name) : qsTr("No output device detected"))
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Input: %1").arg(Audio.source ? (Audio.source.description || Audio.source.name) : qsTr("No input device detected"))
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Audio.streams.length > 0 ? qsTr("Active streams: %1").arg(Audio.streams.map(stream => Audio.getStreamName(stream)).join(", ")) : qsTr("No active application streams.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Effective rate/quantum and XRUN counts are not exposed by this backend, so they are not estimated here. Use Balanced unless you measured otherwise; no audio is recorded by this view.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Live Audio Routing Kits")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.routingAvailable
                                ? qsTr("Toggle reversible PipeWire drop-ins under ~/.config/pipewire/ for mic, guitar DI, browser backing, and REAPER.")
                                : (root.routingError.length > 0 ? root.routingError : qsTr("Routing kits unavailable (is horneroctl updated?)."))
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Repeater {
                            model: Profiles.ROUTING_KITS

                            delegate: ColumnLayout {
                                id: kitDelegate

                                required property var modelData
                                readonly property var state: root.kitState(modelData.id)

                                Layout.fillWidth: true
                                spacing: Appearance.spacing.smaller

                                SwitchRow {
                                    label: root.kitTitle(kitDelegate.modelData.id) + (kitDelegate.state.external ? " — " + qsTr("Managed externally (read-only)") : "")
                                    checked: kitDelegate.state.active
                                    enabled: !root.busy && root.routingAvailable && !kitDelegate.state.external
                                    onToggled: checked => root.toggleRoutingKit(kitDelegate.modelData.id, checked)
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.kitDescription(kitDelegate.modelData.id)
                                    wrapMode: Text.WordWrap
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: root.qpwgraphInstalled ? qsTr("Open Patchbay (qpwgraph)") : qsTr("Patchbay (qpwgraph not installed)")
                                Accessible.name: qsTr("Open qpwgraph PipeWire patchbay")
                                type: TextButton.Tonal
                                disabled: !root.qpwgraphInstalled
                                onClicked: Quickshell.execDetached(["qpwgraph"])
                            }

                            TextButton {
                                text: qsTr("Open Audio Stream Router")
                                Accessible.name: qsTr("Open Control Center Audio pane")
                                type: TextButton.Text
                                onClicked: root.session.navigateTo("audio", "")
                            }
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Performance")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        // Presentation over `horneroctl studio mode`
                        // (HorneroOS/hornero#286/#287) only. No QML-side
                        // power, CPU, IRQ, GPU, or PipeWire tuning exists
                        // here, and no performance gain is promised:
                        // Temporary Performance can raise heat, fan noise,
                        // and battery use.
                        StyledText {
                            Layout.fillWidth: true
                            text: root.modeKnown ? qsTr("Audio mode: %1").arg(root.audioMode) + (root.previousAudioMode.length > 0 ? qsTr(" (previous: %1)").arg(root.previousAudioMode) : "") : qsTr("Mode state unavailable (is horneroctl installed?)")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.performanceActive ? qsTr("Temporary Performance is active. Restoring returns the exact previous power profile.") : qsTr("Temporary Performance is off. Enabling switches the power profile through power-profiles-daemon and records the previous profile for exact restore; it can increase heat, fan noise, and battery use. No performance improvement is guaranteed.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        TextButton {
                            text: qsTr("Balanced")
                            Accessible.name: qsTr("Set Studio audio mode to Balanced")
                            enabled: !root.busy && root.modeKnown && root.audioMode !== "balanced"
                            onClicked: root.runModeAction(["horneroctl", "--json", "studio", "mode", "audio", "balanced"])
                        }

                        TextButton {
                            text: qsTr("Low Latency")
                            Accessible.name: qsTr("Set Studio audio mode to Low Latency (explicit opt-in)")
                            enabled: !root.busy && root.modeKnown && root.audioMode !== "low-latency"
                            onClicked: root.runModeAction(["horneroctl", "--json", "studio", "mode", "audio", "low-latency", "--yes"])
                        }

                        TextButton {
                            text: qsTr("Advanced")
                            Accessible.name: qsTr("Set Studio audio mode to Advanced (explicit opt-in)")
                            enabled: !root.busy && root.modeKnown && root.audioMode !== "advanced"
                            onClicked: root.runModeAction(["horneroctl", "--json", "studio", "mode", "audio", "advanced", "--yes"])
                        }

                        TextButton {
                            text: qsTr("Enable Temporary Performance")
                            Accessible.name: qsTr("Enable Temporary Performance (explicit opt-in)")
                            enabled: !root.busy && root.modeKnown && !root.performanceActive
                            onClicked: root.runModeAction(["horneroctl", "--json", "studio", "mode", "performance", "--yes"])
                        }

                        TextButton {
                            text: qsTr("Restore previous mode")
                            Accessible.name: qsTr("Restore previous Studio mode and power profile")
                            enabled: !root.busy && root.modeKnown && (root.previousAudioMode.length > 0 || root.performanceActive)
                            onClicked: root.runModeAction(["horneroctl", "--json", "studio", "mode", "restore"])
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Render jobs (experimental)")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        // Typed job state from horneroctl
                        // (HorneroOS/hornero#289). Submitting only
                        // queues; executing is a separate two-step Run
                        // confirm per job. Cancellation
                        // never deletes source or output files. There
                        // is no assistant/agent surface here: assisted
                        // workflows stay optional and disabled.
                        StyledText {
                            Layout.fillWidth: true
                            text: root.busy ? qsTr("Working…") : root.jobsError.length > 0 ? root.jobsError : root.jobsKnown ? (root.jobsModel.length > 0 ? qsTr("Jobs recorded by horneroctl. Queuing a job does not run it.") : qsTr("No Studio jobs recorded yet. Queue one below — queuing does not run it.")) : qsTr("Reading jobs…")
                            wrapMode: Text.WordWrap
                            color: root.jobsError.length > 0 ? Signal.palette.alert : Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        RowLayout {
                            Layout.fillWidth: true

                            ToggleButton {
                                toggled: root.jobAdapter === "ffmpeg-export"
                                label: qsTr("FFmpeg export")
                                Accessible.name: qsTr("Use FFmpeg export adapter")
                                onClicked: root.jobAdapter = "ffmpeg-export"
                            }

                            ToggleButton {
                                toggled: root.jobAdapter === "blender-render"
                                label: qsTr("Blender render")
                                Accessible.name: qsTr("Use Blender render adapter")
                                onClicked: root.jobAdapter = "blender-render"
                            }
                        }

                        StyledTextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("Input path (existing file)")
                            text: root.jobInput
                            enabled: !root.busy
                            Accessible.name: qsTr("Studio job input path")
                            onTextEdited: root.jobInput = text
                        }

                        StyledTextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("Output path (never overwritten)")
                            text: root.jobOutput
                            enabled: !root.busy
                            Accessible.name: qsTr("Studio job output path")
                            onTextEdited: root.jobOutput = text
                        }

                        TextButton {
                            text: qsTr("Queue job")
                            Accessible.name: qsTr("Queue Studio job without running it")
                            enabled: !root.busy && root.jobInput.trim().length > 0 && root.jobOutput.trim().length > 0
                            onClicked: root.queueJob()
                        }

                        Repeater {
                            model: root.jobsModel

                            ColumnLayout {
                                required property var modelData

                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                StyledText {
                                    Layout.fillWidth: true
                                    text: `${modelData.id} — ${modelData.state} (${modelData.adapter})`
                                    wrapMode: Text.WordWrap
                                    font.pointSize: Appearance.font.size.small
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: `${modelData.input} → ${modelData.output}`
                                    wrapMode: Text.WordWrap
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }

                                RowLayout {
                                    TextButton {
                                        text: qsTr("Log")
                                        Accessible.name: qsTr("Show redacted log for job %1").arg(modelData.id)
                                        enabled: !root.busy
                                        onClicked: root.showJobLog(modelData.id)
                                    }

                                    TextButton {
                                        text: root.armedRunId === modelData.id ? qsTr("Confirm run") : qsTr("Run job")
                                        Accessible.name: qsTr("Run queued job %1 (two-step confirm)").arg(modelData.id)
                                        visible: modelData.state === "queued"
                                        enabled: !root.busy
                                        onClicked: root.runJob(modelData.id)
                                    }

                                    TextButton {
                                        text: qsTr("Cancel job")
                                        Accessible.name: qsTr("Cancel queued job %1").arg(modelData.id)
                                        visible: modelData.state === "queued"
                                        enabled: !root.busy
                                        onClicked: root.runJobAction(["horneroctl", "--json", "studio", "jobs", "cancel", modelData.id])
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.jobLogText.length > 0
                            text: root.jobLogText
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
