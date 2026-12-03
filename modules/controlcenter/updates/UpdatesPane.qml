pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.components.effects
import qs.services
import qs.config
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Updates & backups pane: system update state plus config backups,
// both driven by horneroctl (read-only until an explicit action).
// Mirrors the Hub-style "update island": determinate state first,
// one clearly-marked mutating action second, refresh after every run.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    // ── State ────────────────────────────────────────────────────────────────
    property int pendingCount: -1 // -1 = unknown yet
    property var pendingList: []
    // Status lanes (horneroctl package status): Hornero-owned behind,
    // system waiting, snapshot availability. -1 = unknown yet.
    property int horneroPendingCount: -1
    property var horneroPending: []
    property string snapshotStatus: ""
    // Machine key from the backend ('none' until an OS snapshot backend
    // ships, hornero#179). Availability UI keys on this, never on the
    // human-readable snapshot_status prose.
    property string snapshotBackend: ""
    // Reboot-required state from package status (structured fields,
    // hornero#359): true when the running kernel was replaced by an
    // upgrade. Unknown/older backends simply never set it.
    property bool rebootRequired: false
    property string rebootReason: ""
    property string updatesError: ""
    property string backupsError: ""
    property var backupList: []
    // The CLI exits nonzero on empty/error states it already reports as
    // JSON (ok:false + message): stdout wins over the exit code, so a
    // an answered query never shows a spurious "(exit N)" error.
    property bool updatesAnswered: false
    property bool backupsAnswered: false
    property bool busy: false
    property string lastAction: ""
    property string lastResult: ""
    // Two-step confirm for the mutating actions: first click arms, second
    // click runs. Any other click path resets.
    property string armedAction: ""
    property string snapshotIdField: ""
    property string _pendingRevealSection: ""

    function envelope(text: string): var {
        try {
            return JSON.parse(text);
        } catch (e) {
            return null;
        }
    }

    function refresh(): void {
        if (updatesProc.running || backupsProc.running)
            return;
        root.updatesError = "";
        root.backupsError = "";
        root.updatesAnswered = false;
        root.backupsAnswered = false;
        updatesProc.running = true;
        if (!statusProc.running)
            statusProc.running = true;
        backupsProc.running = true;
    }

    function runMutating(action: string, argv: var): void {
        if (root.busy)
            return;
        if (root.armedAction !== action) {
            root.armedAction = action; // first click arms
            return;
        }
        root.armedAction = "";
        root.busy = true;
        root.lastAction = action;
        root.lastResult = "";
        mutProc.command = argv;
        mutProc.running = true;
    }

    function revealSection(section: string): void {
        if (section !== "kernel-manager")
            return;
        root._pendingRevealSection = section;
        Qt.callLater(() => {
            if (root._pendingRevealSection !== "kernel-manager")
                return;
            if (flick.height <= 0 || kernelManagerSection.y <= 0)
                return;
            const maxY = Math.max(0, flick.contentHeight - flick.height);
            flick.contentY = Math.min(maxY, Math.max(0, kernelManagerSection.y - Appearance.padding.normal));
            root._pendingRevealSection = "";
            if (root.session.requestedSection === section)
                root.session.requestedSection = "";
        });
    }

    Connections {
        target: root.session

        function onRequestedSectionChanged(): void {
            if (root.session.active === "updates" && root.session.requestedSection)
                root.revealSection(root.session.requestedSection);
        }

        function onActiveChanged(): void {
            if (root.session.active === "updates" && root.session.requestedSection)
                root.revealSection(root.session.requestedSection);
        }
    }

    Component.onCompleted: {
        root.refresh();
        if (root.session.active === "updates" && root.session.requestedSection)
            root.revealSection(root.session.requestedSection);
    }

    Process {
        id: updatesProc

        command: ["horneroctl", "--json", "package", "check"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root.envelope(text);
                root.updatesAnswered = env !== null;
                if (!env || env.ok !== true) {
                    root.updatesError = (env && env.message) ? env.message : qsTr("Could not read pending updates.");
                    root.pendingCount = -1;
                    root.pendingList = [];
                    return;
                }
                const count = parseInt(env.data && env.data.count, 10);
                root.pendingCount = isNaN(count) ? 0 : count;
                const lines = String(env.message || "").split("\n").filter(l => l.trim().length > 0);
                // The summary line ("N update(s) pending") is the count, not
                // a package: keep only "old -> new" rows.
                root.pendingList = lines.filter(l => l.indexOf("->") !== -1);
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.updatesAnswered) {
                root.updatesError = qsTr("Update check failed (exit %1).").arg(exitCode);
                root.pendingCount = -1;
            }
        }
    }

    Process {
        id: statusProc

        command: ["horneroctl", "--json", "package", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root.envelope(text);
                if (!env || env.ok !== true || !env.data)
                    return;
                const n = parseInt(env.data.hornero_pending_count, 10);
                root.horneroPendingCount = isNaN(n) ? 0 : n;
                root.horneroPending = String(env.data.hornero_pending || "").split(",").map(s => s.trim()).filter(s => s.length > 0);
                root.snapshotStatus = String(env.data.snapshot_status || "");
                root.snapshotBackend = String(env.data.snapshot_backend || "");
                root.rebootRequired = String(env.data.reboot_required || "") === "true";
                root.rebootReason = String(env.data.reboot_reason || "");
            }
        }
    }

    Process {
        id: backupsProc

        command: ["horneroctl", "--json", "backup", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const env = root.envelope(text);
                root.backupsAnswered = env !== null;
                if (!env || env.ok !== true) {
                    // No backups yet is a state, not an error: the CLI says
                    // so in message, and the empty state below explains it.
                    root.backupList = [];
                    root.backupsError = "";
                    return;
                }
                const lines = String(env.message || "").split("\n").filter(l => l.trim().length > 0);
                root.backupList = lines;
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.backupsAnswered)
                root.backupsError = qsTr("Backup list failed (exit %1).").arg(exitCode);
        }
    }

    Process {
        id: mutProc

        stdout: StdioCollector {
            onStreamFinished: root.lastResult = text.trim()
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0)
                    root.lastResult = text.trim();
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.lastResult.length === 0)
                root.lastResult = qsTr("Action failed (exit %1).").arg(exitCode);
            root.refresh();
        }
    }

    // ── Main layout ──────────────────────────────────────────────────────────
    ClippingRectangle {
        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal
        radius: border.innerRadius
        color: "transparent"

        StyledFlickable {
            id: flick

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large
            flickableDirection: Flickable.VerticalFlick
            contentHeight: content.implicitHeight
            onHeightChanged: if (root._pendingRevealSection !== "")
                root.revealSection(root._pendingRevealSection)
            onContentHeightChanged: if (root._pendingRevealSection !== "")
                root.revealSection(root._pendingRevealSection)

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: flick
            }

            ColumnLayout {
                id: content

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.large

                PaneHeader {
                    paneId: "updates"
                    title: qsTr("Updates & backups")
                    description: qsTr("Review available system updates and restore earlier config snapshots")
                }

                ChannelPanel {
                    title: qsTr("System updates")
                    readoutAvailable: root.pendingCount >= 0 && root.updatesError.length === 0
                    readout: root.pendingCount === 0 ? qsTr("up to date") : qsTr("%1 pending").arg(root.pendingCount)
                    readoutColor: root.pendingCount > 0 ? Signal.palette.signal : Signal.palette.phosphor

                    SettingRow {
                        label: root.pendingCount < 0 ? qsTr("Checking for updates…") : root.pendingCount === 0 ? qsTr("System up to date") : qsTr("%n update(s) pending", "", root.pendingCount)
                        description: root.updatesError

                        TextButton {
                            text: qsTr("Refresh")
                            type: TextButton.Text
                            enabled: !updatesProc.running
                            onClicked: root.refresh()
                        }
                    }

                    // Informational only: restarting stays a session action
                    // the user takes from the power menu; this pane never
                    // reboots anything itself.
                    SettingRow {
                        visible: root.rebootRequired
                        label: qsTr("Reboot required to finish updating")
                        description: (root.rebootReason.length > 0 ? root.rebootReason + " " : "") + qsTr("Save your work and restart from the power menu when ready. Nothing restarts automatically.")

                        Glyph {
                            name: "reload"
                            color: Signal.palette.signal
                        }
                    }

                    SettingRow {
                        visible: root.horneroPendingCount >= 0
                        label: root.horneroPendingCount > 0 ? qsTr("%n Hornero package(s) behind: %1", "", root.horneroPendingCount).arg(root.horneroPending.join(", ")) : qsTr("Hornero packages up to date")
                        description: root.snapshotStatus.length > 0 ? qsTr("Snapshots: %1").arg(root.snapshotStatus) : ""
                    }

                    // Mutating: armed, second click confirms.
                    SettingRow {
                        label: qsTr("Upgrade")
                        description: qsTr("Installs every pending package. Asks for a second click.")

                        TextButton {
                            text: root.armedAction === "upgrade" ? qsTr("Click again to upgrade now") : qsTr("Upgrade system now")
                            type: root.armedAction === "upgrade" ? TextButton.Filled : TextButton.Tonal
                            enabled: !root.busy && root.pendingCount > 0
                            onClicked: root.runMutating("upgrade", ["horneroctl", "package", "upgrade", "--yes"])
                        }
                    }
                }

                ChannelPanel {
                    visible: root.pendingList.length > 0
                    title: qsTr("Pending packages")
                    readout: qsTr("%1").arg(root.pendingList.length)

                    Repeater {
                        model: root.pendingList

                        delegate: SettingRow {
                            required property string modelData

                            label: modelData
                            labelMono: true
                        }
                    }
                }

                KernelManagerSection {
                    id: kernelManagerSection

                    Layout.fillWidth: true
                    session: root.session
                    onYChanged: if (root._pendingRevealSection === "kernel-manager")
                        root.revealSection("kernel-manager")
                }

                ChannelPanel {
                    title: qsTr("Backups")
                    readoutAvailable: root.backupsError.length === 0
                    readout: qsTr("%1 saved").arg(root.backupList.length)

                    SettingRow {
                        visible: root.backupList.length === 0 && root.backupsError.length === 0
                        label: qsTr("No backups yet")
                        description: qsTr("Create one before big changes; restore brings it back.")
                    }

                    SettingRow {
                        visible: root.backupsError.length > 0
                        label: root.backupsError
                    }

                    Repeater {
                        model: root.backupList

                        delegate: SettingRow {
                            required property string modelData

                            label: modelData
                            labelMono: true
                        }
                    }

                    SettingRow {
                        label: qsTr("Create backup")

                        TextButton {
                            text: root.armedAction === "backup" ? qsTr("Click again to back up") : qsTr("Create backup")
                            type: TextButton.Tonal
                            enabled: !root.busy
                            onClicked: root.runMutating("backup", ["horneroctl", "backup", "create", "--yes"])
                        }

                        TextButton {
                            text: qsTr("Refresh")
                            type: TextButton.Text
                            enabled: !backupsProc.running
                            onClicked: root.refresh()
                        }
                    }
                }

                AdvancedDisclosure {
                    title: qsTr("Advanced dependencies & recovery")
                    summary: qsTr("System dependency checks, configuration snapshots, and backup schedule")
                    session: root.session
                    sectionId: "dependencies-recovery"

                    ChannelPanel {
                        title: qsTr("Dependencies & recovery")
                        readoutAvailable: root.snapshotBackend !== "none"
                        readout: root.snapshotBackend === "none" ? "" : root.snapshotBackend

                        SettingRow {
                            visible: root.snapshotBackend === "none"
                            label: qsTr("Update rollback is unavailable")
                            description: qsTr("No snapshot backend is recorded for this system.")
                        }

                        SettingRow {
                            label: qsTr("Restore a config snapshot")
                            description: qsTr("Restoring first creates a safety snapshot.")

                            below: [
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    Well {
                                        Layout.fillWidth: true
                                        implicitHeight: snapshotInput.implicitHeight + Appearance.padding.small * 2
                                        outline: snapshotInput.activeFocus ? Signal.palette.focus : Signal.palette.rule

                                        StyledTextField {
                                            id: snapshotInput

                                            anchors.fill: parent
                                            anchors.margins: Appearance.padding.small
                                            placeholderText: qsTr("Snapshot id to restore")
                                            text: root.snapshotIdField
                                            onTextChanged: root.snapshotIdField = text
                                        }
                                    }

                                    TextButton {
                                        text: root.armedAction === "snapshot-restore" ? qsTr("Click again to restore") : qsTr("Restore snapshot")
                                        type: root.armedAction === "snapshot-restore" ? TextButton.Filled : TextButton.Tonal
                                        enabled: !root.busy && root.snapshotIdField.trim() !== ""
                                        onClicked: root.runMutating("snapshot-restore", ["horneroctl", "config", "snapshot", "restore", root.snapshotIdField.trim(), "--yes"])
                                    }
                                }
                            ]
                        }
                    }

                    CtlCard {
                        title: qsTr("Dependencies")
                        description: qsTr("Core compositor dependencies. Installing missing ones asks for administrator approval outside this pane.")
                        probeArgv: ["horneroctl", "--json", "package", "deps"]
                        actionLabel: qsTr("Install missing")
                        actionArgv: ["horneroctl", "--json", "package", "deps", "--install", "--yes"]
                    }

                    CtlCard {
                        title: qsTr("Config snapshots")
                        description: qsTr("Snapshots archive Hornero configuration; restoring one first creates a safety snapshot. Restore a snapshot from the list by running: horneroctl config snapshot restore <id>")
                        probeArgv: ["horneroctl", "--json", "config", "snapshot", "list"]
                        actionLabel: qsTr("Create snapshot")
                        actionArgv: ["horneroctl", "--json", "config", "snapshot", "create", "--yes"]
                    }

                    CtlCard {
                        title: qsTr("Backup schedule")
                        description: qsTr("Automatic backups are a documented recipe, never installed from here.")
                        probeArgv: ["horneroctl", "--json", "backup", "schedule"]
                    }
                }

                // ── Last action result ───────────────────────────────────
                StyledText {
                    visible: root.lastResult.length > 0
                    text: root.lastResult
                    font.pointSize: Appearance.font.size.smaller
                    font.family: Appearance.font.family.mono
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }
    }

    InnerBorder {
        id: border

        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }
}
