pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.components.effects
import qs.services
import qs.config
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Control Center › Agent Center: read-only view over the coding/agent
// CLIs HorneroOS discovers on this machine, plus Javi (Hermes) state.
// horneroctl is the single source of truth: this pane only invokes
// fixed argv — `horneroctl --json agent list`,
// `horneroctl --json agent status <id>`,
// `horneroctl --json agent default show`,
// `horneroctl --json agent config status` and
// `horneroctl --json assistant status` — and re-reads state after
// every run. The only action is recording a default agent from an
// explicit per-agent click (`agent default set <id> --yes`); recording
// a default installs and launches nothing. `agent launch` is a
// dry-run proposal only (executed=false), shown as proposal text and
// never presented as a real launch. horneroctl reports no agent
// version or usage data, so none is shown here. Auth state is
// file-presence only as reported by the CLI; credential contents and
// secrets never enter this pane.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property var agentsModel: []
    property string defaultAgent: ""
    property string defaultState: "unknown"
    property bool assistantKnown: false
    property bool assistantEnabled: false
    property string assistantGateway: ""
    property string assistantHermes: ""
    property string assistantMessage: ""
    property string configSummary: ""
    property string listError: ""
    property string actionError: ""
    property string actionMessage: ""
    property string proposalText: ""
    property bool loading: false
    property bool busy: false
    property var pendingStatusIds: []
    property string currentStatusId: ""
    property bool purgeArmed: false
    property string insightsNotice: ""
    readonly property var retentionPresets: [7, 14, 30, 90, 365]
    readonly property var limitKeys: Object.keys(WorkstationInsights.appLimits || ({})).sort()
    readonly property var recordedDays: (WorkstationInsights.weeklyTotals || []).filter(d => (d.totalSeconds || 0) > 0 || (d.agentActivitySeconds || 0) > 0)

    function formatDuration(seconds: int): string {
        const s = Math.max(0, Math.round(seconds || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (h > 0)
            return qsTr("%1h %2m").arg(h).arg(m);
        if (m > 0)
            return qsTr("%1m").arg(m);
        return qsTr("%1s").arg(s);
    }

    function refresh(): void {
        if (root.loading || root.busy || statusProc.running)
            return;
        root.loading = true;
        root.listError = "";
        root.actionError = "";
        listProc.command = ["horneroctl", "--json", "agent", "list"];
        listProc.running = true;
        defaultProc.command = ["horneroctl", "--json", "agent", "default", "show"];
        defaultProc.running = true;
        assistantProc.command = ["horneroctl", "--json", "assistant", "status"];
        assistantProc.running = true;
        configProc.command = ["horneroctl", "--json", "agent", "config", "status"];
        configProc.running = true;
    }

    function parseEnvelope(raw: string): var {
        try {
            return JSON.parse(raw.trim());
        } catch (e) {
            return null;
        }
    }

    // Per-agent detail (auth/config presence) only exists in
    // `agent status <id>`, so queued ids are probed one at a time
    // through the same fixed-argv template.
    function probeNextStatus(): void {
        if (root.pendingStatusIds.length === 0) {
            root.currentStatusId = "";
            root.loading = false;
            return;
        }
        const next = root.pendingStatusIds.slice();
        root.currentStatusId = next.shift().toString();
        root.pendingStatusIds = next;
        statusProc.command = ["horneroctl", "--json", "agent", "status", root.currentStatusId];
        statusProc.running = true;
    }

    function updateAgent(id: string, fields: var): void {
        const rows = root.agentsModel.slice();
        for (let i = 0; i < rows.length; i++) {
            if (rows[i].id === id) {
                const merged = {};
                for (const key in rows[i])
                    merged[key] = rows[i][key];
                for (const key in fields)
                    merged[key] = fields[key];
                rows[i] = merged;
            }
        }
        root.agentsModel = rows;
    }

    // Explicit per-agent user click only. horneroctl records the
    // choice under XDG config; it installs and launches nothing.
    function setDefault(id: string): void {
        if (root.busy || id.length === 0 || id === root.defaultAgent)
            return;
        root.busy = true;
        root.actionError = "";
        root.actionMessage = "";
        setDefaultProc.command = ["horneroctl", "--json", "agent", "default", "set", id, "--yes"];
        setDefaultProc.running = true;
    }

    // Dry-run proposal only: the CLI returns executed=false and never
    // runs the agent, so the result is shown as proposal copy text.
    function showLaunchProposal(id: string): void {
        if (root.busy || id.length === 0)
            return;
        root.busy = true;
        root.actionError = "";
        root.proposalText = "";
        launchProc.command = ["horneroctl", "--json", "agent", "launch", id];
        launchProc.running = true;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: listProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                listProc.out += data;
            }
        }
        onStarted: listProc.out = ""
        onExited: {
            const env = root.parseEnvelope(listProc.out);
            if (!env || env.ok !== true) {
                root.agentsModel = [];
                root.listError = env && env.message ? env.message.toString() : qsTr("Agent list unavailable (is horneroctl installed?).");
                root.loading = false;
                return;
            }
            const data = env.data || {};
            const ids = (data.agents || "").toString().split(",").filter(s => s.length > 0);
            root.defaultAgent = (data.default || "").toString();
            const rows = [];
            for (const id of ids) {
                rows.push({
                    "id": id,
                    "name": id,
                    "exec": (data["agent." + id + ".exec"] || "").toString(),
                    "installed": data["agent." + id + ".installed"] === "true",
                    "auth": "unknown",
                    "configPresent": "unknown",
                    "resolvedPath": ""
                });
            }
            root.agentsModel = rows;
            root.pendingStatusIds = ids.slice();
            root.probeNextStatus();
        }
    }

    Process {
        id: statusProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                statusProc.out += data;
            }
        }
        onStarted: statusProc.out = ""
        onExited: {
            const env = root.parseEnvelope(statusProc.out);
            if (env && env.ok === true) {
                const data = env.data || {};
                root.updateAgent(root.currentStatusId, {
                    "name": (data.name || root.currentStatusId).toString(),
                    "exec": (data.exec || "").toString(),
                    "installed": data.installed === "true",
                    "auth": (data.auth || "unknown").toString(),
                    "configPresent": (data.config_present || "unknown").toString(),
                    "resolvedPath": (data.resolved_path || "").toString()
                });
                if (data.is_default === "true")
                    root.defaultAgent = root.currentStatusId;
            }
            root.probeNextStatus();
        }
    }

    Process {
        id: defaultProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                defaultProc.out += data;
            }
        }
        onStarted: defaultProc.out = ""
        onExited: {
            const env = root.parseEnvelope(defaultProc.out);
            if (env && env.ok === true) {
                const data = env.data || {};
                root.defaultState = (data.state || "unknown").toString();
                root.defaultAgent = (data.default || "").toString();
            } else {
                root.defaultState = "unknown";
            }
        }
    }

    Process {
        id: assistantProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                assistantProc.out += data;
            }
        }
        onStarted: assistantProc.out = ""
        onExited: {
            const env = root.parseEnvelope(assistantProc.out);
            if (!env) {
                root.assistantKnown = false;
                root.assistantMessage = qsTr("Assistant status unavailable (is horneroctl installed?).");
                return;
            }
            const data = env.data || {};
            root.assistantKnown = true;
            root.assistantEnabled = data.enabled === "true";
            root.assistantGateway = (data.gateway || "").toString();
            root.assistantHermes = (data.hermes || "").toString();
            root.assistantMessage = (env.message || "").toString();
        }
    }

    Process {
        id: configProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                configProc.out += data;
            }
        }
        onStarted: configProc.out = ""
        onExited: {
            const env = root.parseEnvelope(configProc.out);
            if (env && env.ok === true) {
                const data = env.data || {};
                root.configSummary = qsTr("Entries: %1 · Targets: %2 · Issues: %3").arg((data.entries || "0").toString()).arg((data.targets || "0").toString()).arg((data.issues || "0").toString());
            } else {
                root.configSummary = qsTr("Agent config status unavailable (is horneroctl installed?).");
            }
        }
    }

    Process {
        id: setDefaultProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                setDefaultProc.out += data;
            }
        }
        onStarted: setDefaultProc.out = ""
        onExited: {
            root.busy = false;
            const env = root.parseEnvelope(setDefaultProc.out);
            if (env && env.ok === true) {
                root.actionMessage = (env.message || "").toString();
                root.refresh();
            } else {
                root.actionError = env && env.message ? env.message.toString() : qsTr("Could not record the default agent.");
            }
        }
    }

    Process {
        id: launchProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                launchProc.out += data;
            }
        }
        onStarted: launchProc.out = ""
        onExited: {
            root.busy = false;
            const env = root.parseEnvelope(launchProc.out);
            if (env && env.ok === true) {
                const data = env.data || {};
                // executed=false: this is proposal copy text only,
                // nothing was launched by showing it.
                root.proposalText = qsTr("Proposal only (executed=false): %1").arg((data.proposal || env.message || "").toString());
            } else {
                root.actionError = env && env.message ? env.message.toString() : qsTr("Launch proposal unavailable.");
            }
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
                        paneId: "agents"
                        title: qsTr("Agent Center")
                        icon: "robot"
                        description: qsTr("Local desktop AI & coding-agent tooling and Javi")
                        intro: qsTr("Local desktop AI and coding assistants found on this computer, plus Javi, Hornero's own assistant. Choose your default local agent here — separate from the planned headless HorneroOS Agents server edition. Nothing is fetched or started from this page.")
                    }

                    SectionContainer {
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr("Your agents")
                                    font.pointSize: Appearance.font.size.large
                                    font.weight: Appearance.font.weight.strong
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.defaultAgent.length > 0 ? qsTr("Default: %1").arg(root.defaultAgent) : root.defaultState === "not-selected" ? qsTr("No default agent recorded. Choose one from the list below.") : qsTr("Default agent state unavailable.")
                                    wrapMode: Text.WordWrap
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }
                            }

                            TextButton {
                                text: qsTr("Refresh")
                                Accessible.name: qsTr("Refresh agent, default, config and assistant state")
                                enabled: !root.loading && !root.busy
                                onClicked: root.refresh()
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.loading
                            text: qsTr("Reading agents…")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: !root.loading && root.listError.length > 0
                            text: root.listError
                            wrapMode: Text.WordWrap
                            color: Signal.palette.alert
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: !root.loading && root.listError.length === 0 && root.agentsModel.length === 0
                            text: qsTr("No agents reported by horneroctl.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionError.length > 0
                            text: root.actionError
                            wrapMode: Text.WordWrap
                            color: Signal.palette.alert
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionMessage.length > 0
                            text: root.actionMessage
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        // One row per agent (shell#458): icon, name, a Default
                        // chip, plain-language status chips, the resolved path,
                        // and the two honest actions.
                        Repeater {
                            model: root.agentsModel

                            StyledRect {
                                id: agentRow

                                required property var modelData
                                readonly property bool isDefault: modelData.id === root.defaultAgent

                                Layout.fillWidth: true
                                implicitHeight: agentLayout.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: agentRow.isDefault ? Signal.palette.signalWell : Signal.tPalette.raised

                                RowLayout {
                                    id: agentLayout

                                    anchors.fill: parent
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.large

                                    StyledRect {
                                        Layout.alignment: Qt.AlignTop
                                        implicitWidth: 44
                                        implicitHeight: 44
                                        radius: Appearance.rounding.small
                                        color: agentRow.isDefault ? Signal.palette.cue : Signal.palette.signalWell

                                        Glyph {
                                            anchors.centerIn: parent
                                            name: agentRow.modelData.id.indexOf("javi") >= 0 ? "feather" : "robot"
                                            font.pointSize: Appearance.font.size.large
                                            color: agentRow.isDefault ? Signal.palette.onCue : Signal.palette.onSignalWell
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.small

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.small

                                            StyledText {
                                                text: agentRow.modelData.name
                                                font.pointSize: Appearance.font.size.normal
                                                font.weight: Appearance.font.weight.strong
                                                color: agentRow.isDefault ? Signal.palette.onSignalWell : Signal.palette.ink
                                            }

                                            AgentChip {
                                                visible: agentRow.isDefault
                                                label: qsTr("Default")
                                                tone: "primary"
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: Appearance.spacing.small

                                            AgentChip {
                                                label: agentRow.modelData.installed ? qsTr("Installed") : qsTr("Not found on PATH")
                                                tone: agentRow.modelData.installed ? "good" : "bad"
                                            }

                                            AgentChip {
                                                label: agentRow.modelData.auth === "present" ? qsTr("Credentials found") : agentRow.modelData.auth === "absent" ? qsTr("No credentials") : qsTr("Credentials unknown")
                                                tone: agentRow.modelData.auth === "present" ? "good" : agentRow.modelData.auth === "absent" ? "bad" : "neutral"
                                            }

                                            AgentChip {
                                                label: agentRow.modelData.configPresent === "true" ? qsTr("Config found") : agentRow.modelData.configPresent === "false" ? qsTr("No config") : qsTr("Config unknown")
                                                tone: agentRow.modelData.configPresent === "true" ? "good" : "neutral"
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: (agentRow.modelData.installed ? (agentRow.modelData.resolvedPath.length > 0 ? agentRow.modelData.resolvedPath : agentRow.modelData.exec) + "  ·  " : "") + qsTr("Version: not reported by horneroctl")
                                            elide: Text.ElideMiddle
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.small
                                        }
                                    }

                                    RowLayout {
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: Appearance.spacing.small

                                        TextButton {
                                            text: qsTr("Set default")
                                            Accessible.name: qsTr("Record %1 as the default agent").arg(agentRow.modelData.id)
                                            enabled: !root.busy && !root.loading && agentRow.modelData.id !== root.defaultAgent
                                            visible: agentRow.modelData.id !== root.defaultAgent
                                            onClicked: root.setDefault(modelData.id)
                                        }

                                        TextButton {
                                            text: qsTr("Launch proposal")
                                            Accessible.name: qsTr("Show the dry-run launch proposal for %1 (nothing is executed)").arg(agentRow.modelData.id)
                                            enabled: !root.busy && !root.loading
                                            onClicked: root.showLaunchProposal(agentRow.modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Recording a default only saves your choice; it does not start the agent. A launch proposal shows the command without running it.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.proposalText.length > 0
                            text: root.proposalText
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Javi assistant")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: !root.assistantKnown ? qsTr("Assistant status unavailable (is horneroctl installed?).") : root.assistantEnabled ? qsTr("Enabled · Gateway: %1 · Hermes: %2").arg(root.assistantGateway.length > 0 ? root.assistantGateway : qsTr("unknown")).arg(root.assistantHermes) : qsTr("Disabled")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.assistantMessage.length > 0
                            text: root.assistantMessage
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Manage Javi in the Javi pane; this pane only reports assistant state.")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Agent config")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.configSummary.length > 0 ? root.configSummary : qsTr("Reading agent config…")
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }

                    SectionContainer {
                        contentSpacing: Appearance.spacing.normal

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr("Workstation Insights & Screen Time")
                                    font.pointSize: Appearance.font.size.large
                                    font.weight: Appearance.font.weight.strong
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    mono: true
                                    tabular: true
                                    text: qsTr("AI agent active time today: %1 · Today total: %2").arg(root.formatDuration(WorkstationInsights.agentActivitySeconds)).arg(root.formatDuration(WorkstationInsights.todayTotalSeconds))
                                    wrapMode: Text.WordWrap
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }
                            }

                            TextButton {
                                text: Experience.focus ? qsTr("Focus Mode active") : qsTr("Focus Mode")
                                type: Experience.focus ? TextButton.Filled : TextButton.Tonal
                                Accessible.name: qsTr("Switch to Focus Mode")
                                onClicked: Experience.set("focus", "user")
                            }
                        }

                        SwitchRow {
                            label: qsTr("Enable local Workstation Insights")
                            checked: WorkstationInsights.enabled
                            onToggled: checked => WorkstationInsights.setEnabled(checked)
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: WorkstationInsights.collectionDisclosure
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            ToggleButton {
                                label: WorkstationInsights.paused ? qsTr("Resume tracking") : qsTr("Pause tracking")
                                icon: WorkstationInsights.paused ? "player-play" : "player-pause"
                                toggled: WorkstationInsights.paused
                                disabled: !WorkstationInsights.enabled
                                onClicked: WorkstationInsights.paused ? WorkstationInsights.resume() : WorkstationInsights.pause()
                            }

                            ToggleButton {
                                label: qsTr("Private session")
                                icon: "eye-off"
                                toggled: WorkstationInsights.privateSession
                                disabled: !WorkstationInsights.enabled
                                onClicked: WorkstationInsights.setPrivateSession(!WorkstationInsights.privateSession)
                            }

                            Item {
                                Layout.fillWidth: true
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("History retention")
                                font.pointSize: Appearance.font.size.normal
                            }

                            SegmentedControl {
                                accessibleName: qsTr("Workstation Insights retention period")
                                model: ["7d", "14d", "30d", "90d", "365d"]
                                currentIndex: Math.max(0, root.retentionPresets.indexOf(WorkstationInsights.retentionDays))
                                onActivated: idx => WorkstationInsights.setRetentionDays(root.retentionPresets[idx])
                            }
                        }

                        Hairline {
                            Layout.fillWidth: true
                        }

                        // Excluded applications & suggested privacy exclusions
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Excluded applications")
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Suggested privacy exclusions (one click):")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                Repeater {
                                    model: WorkstationInsights.suggestedExclusions

                                    ToggleButton {
                                        id: suggestionBtn

                                        required property string modelData
                                        readonly property bool isExcluded: (WorkstationInsights.excludedApps || []).indexOf(modelData) >= 0

                                        label: suggestionBtn.modelData
                                        icon: suggestionBtn.isExcluded ? "shield-check" : "shield"
                                        toggled: suggestionBtn.isExcluded
                                        verticalPadding: Appearance.padding.smaller
                                        horizontalPadding: Appearance.padding.normal
                                        onClicked: suggestionBtn.isExcluded ? WorkstationInsights.includeApp(suggestionBtn.modelData) : WorkstationInsights.excludeApp(suggestionBtn.modelData)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: excludeInput.implicitHeight + Appearance.padding.small * 2
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.sunken
                                    border.width: 1
                                    border.color: excludeInput.activeFocus ? Signal.palette.focus : Signal.palette.rule

                                    StyledTextField {
                                        id: excludeInput

                                        anchors.fill: parent
                                        anchors.margins: Appearance.padding.small
                                        placeholderText: qsTr("App ID to exclude (e.g. keepassxc)")
                                        Accessible.name: qsTr("Application ID to exclude from tracking")
                                    }
                                }

                                TextButton {
                                    text: qsTr("Exclude app")
                                    disabled: excludeInput.text.trim().length === 0
                                    Accessible.name: qsTr("Add application to exclusion list")
                                    onClicked: {
                                        WorkstationInsights.excludeApp(excludeInput.text);
                                        excludeInput.text = "";
                                    }
                                }
                            }

                            Repeater {
                                model: WorkstationInsights.excludedApps

                                RowLayout {
                                    id: excludedRow

                                    required property string modelData

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        mono: true
                                        text: excludedRow.modelData
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    TextButton {
                                        text: qsTr("Include")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Remove %1 from excluded apps").arg(excludedRow.modelData)
                                        onClicked: WorkstationInsights.includeApp(excludedRow.modelData)
                                    }
                                }
                            }
                        }

                        Hairline {
                            Layout.fillWidth: true
                        }

                        // INS-02 Per-app daily limits (non-destructive nudge + snooze/override)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Daily app limits (non-destructive nudges)")
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: limitAppInput.implicitHeight + Appearance.padding.small * 2
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.sunken
                                    border.width: 1
                                    border.color: limitAppInput.activeFocus ? Signal.palette.focus : Signal.palette.rule

                                    StyledTextField {
                                        id: limitAppInput

                                        anchors.fill: parent
                                        anchors.margins: Appearance.padding.small
                                        placeholderText: qsTr("App ID (e.g. firefox)")
                                        Accessible.name: qsTr("Application ID for daily limit")
                                    }
                                }

                                StyledRect {
                                    Layout.preferredWidth: 110
                                    implicitHeight: limitMinInput.implicitHeight + Appearance.padding.small * 2
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.sunken
                                    border.width: 1
                                    border.color: limitMinInput.activeFocus ? Signal.palette.focus : Signal.palette.rule

                                    StyledTextField {
                                        id: limitMinInput

                                        anchors.fill: parent
                                        anchors.margins: Appearance.padding.small
                                        text: "60"
                                        placeholderText: qsTr("Minutes")
                                        validator: IntValidator {
                                            bottom: 1
                                            top: 1440
                                        }
                                        Accessible.name: qsTr("Daily limit in minutes")
                                    }
                                }

                                TextButton {
                                    text: qsTr("Set limit")
                                    disabled: limitAppInput.text.trim().length === 0
                                    Accessible.name: qsTr("Save daily limit for application")
                                    onClicked: {
                                        const mins = parseInt(limitMinInput.text, 10);
                                        WorkstationInsights.setAppLimit(limitAppInput.text, isNaN(mins) ? 60 : mins);
                                        limitAppInput.text = "";
                                    }
                                }
                            }

                            StyledText {
                                visible: root.limitKeys.length === 0
                                text: qsTr("No per-app daily limits configured.")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }

                            Repeater {
                                model: root.limitKeys

                                RowLayout {
                                    id: limitRow

                                    required property string modelData
                                    readonly property int limitMin: Number(WorkstationInsights.appLimits[modelData] || 0)
                                    readonly property int usedSec: WorkstationInsights.todayAppSeconds(modelData)

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        mono: true
                                        text: qsTr("%1 · %2m/day (%3 today)").arg(limitRow.modelData).arg(limitRow.limitMin).arg(root.formatDuration(limitRow.usedSec))
                                        elide: Text.ElideRight
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    TextButton {
                                        text: qsTr("Snooze 15m")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Snooze %1 limit reminder for 15 minutes").arg(limitRow.modelData)
                                        onClicked: {
                                            WorkstationInsights.snoozeAppLimit(limitRow.modelData, 15);
                                            root.insightsNotice = qsTr("Snoozed %1 limit nudge for 15 minutes.").arg(limitRow.modelData);
                                        }
                                    }

                                    TextButton {
                                        text: qsTr("Override today")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Override %1 limit reminder for today").arg(limitRow.modelData)
                                        onClicked: {
                                            WorkstationInsights.overrideToday(limitRow.modelData);
                                            root.insightsNotice = qsTr("Overrode %1 limit nudge for today.").arg(limitRow.modelData);
                                        }
                                    }

                                    TextButton {
                                        text: qsTr("Remove")
                                        type: TextButton.Text
                                        Accessible.name: qsTr("Remove daily limit for %1").arg(limitRow.modelData)
                                        onClicked: WorkstationInsights.removeAppLimit(limitRow.modelData)
                                    }
                                }
                            }
                        }

                        Hairline {
                            Layout.fillWidth: true
                        }

                        // Per-app & per-day selective history deletion
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Recorded history management")
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                            }

                            Repeater {
                                model: (WorkstationInsights.topApps || []).slice(0, 6)

                                RowLayout {
                                    id: appHistRow

                                    required property var modelData

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        mono: true
                                        text: qsTr("%1 · %2 (7d)").arg(appHistRow.modelData.appId).arg(root.formatDuration(appHistRow.modelData.totalSeconds))
                                        elide: Text.ElideRight
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    TextButton {
                                        text: qsTr("Delete app")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Delete recorded history for %1").arg(appHistRow.modelData.appId)
                                        onClicked: {
                                            WorkstationInsights.deleteAppHistory(appHistRow.modelData.appId);
                                            root.insightsNotice = qsTr("Deleted recorded history for %1.").arg(appHistRow.modelData.appId);
                                        }
                                    }
                                }
                            }

                            Repeater {
                                model: root.recordedDays

                                RowLayout {
                                    id: dayHistRow

                                    required property var modelData

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        mono: true
                                        text: qsTr("%1 · %2").arg(dayHistRow.modelData.date).arg(root.formatDuration(dayHistRow.modelData.totalSeconds))
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    TextButton {
                                        text: qsTr("Delete day")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Delete recorded insights for %1").arg(dayHistRow.modelData.date)
                                        onClicked: {
                                            WorkstationInsights.deleteDay(dayHistRow.modelData.date);
                                            root.insightsNotice = qsTr("Deleted recorded data for %1.").arg(dayHistRow.modelData.date);
                                        }
                                    }
                                }
                            }
                        }

                        Hairline {
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Export JSON")
                                type: TextButton.Tonal
                                Accessible.name: qsTr("Export Workstation Insights ledger as local JSON")
                                onClicked: {
                                    const outPath = WorkstationInsights.exportJsonToFile();
                                    Clipboard.copyText(WorkstationInsights.exportJson());
                                    root.insightsNotice = qsTr("Exported local JSON to %1 and copied to clipboard.").arg(outPath);
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            TextButton {
                                visible: !root.purgeArmed
                                text: qsTr("Purge all data")
                                type: TextButton.Text
                                Accessible.name: qsTr("Arm purge of all Workstation Insights data")
                                onClicked: root.purgeArmed = true
                            }

                            TextButton {
                                visible: root.purgeArmed
                                text: qsTr("Confirm purge")
                                Accessible.name: qsTr("Confirm permanent deletion of all Workstation Insights history")
                                onClicked: {
                                    WorkstationInsights.purgeAllData();
                                    root.purgeArmed = false;
                                    root.insightsNotice = qsTr("All Workstation Insights history purged.");
                                }
                            }

                            TextButton {
                                visible: root.purgeArmed
                                text: qsTr("Cancel")
                                type: TextButton.Tonal
                                Accessible.name: qsTr("Cancel purge of Workstation Insights data")
                                onClicked: root.purgeArmed = false
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.insightsNotice.length > 0
                            text: root.insightsNotice
                            wrapMode: Text.WordWrap
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }
                    }
                }
            }
        }
    }

    component AgentChip: StyledRect {
        id: chip

        property string label
        property string tone: "neutral"
        readonly property color fg: chip.tone === "good" ? Signal.palette.phosphor : chip.tone === "bad" ? Signal.palette.alert : chip.tone === "primary" ? Signal.palette.onSignal : Signal.palette.inkMuted

        implicitWidth: chipText.implicitWidth + Appearance.padding.normal * 2
        implicitHeight: chipText.implicitHeight + Appearance.padding.small
        radius: Appearance.rounding.small
        color: chip.tone === "primary" ? Signal.palette.signal : Qt.alpha(chip.fg, 0.14)

        StyledText {
            id: chipText

            anchors.centerIn: parent
            text: chip.label
            color: chip.fg
            font.pointSize: Appearance.font.size.small
            font.weight: Appearance.font.weight.medium
        }
    }
}
