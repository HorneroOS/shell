pragma ComponentBehavior: Bound

import ".."
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Hornero
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// First-class Hornero Nests picker in Control Center > Appearance.
// Loads starter and user Nests from `horneroctl nest list --json` with
// built-in offline fallbacks so starter compositions are immediately usable.
SectionContainer {
    id: root

    required property var rootPane

    property var nests: root.fallbackNests
    property string applyingId: ""
    property string appliedId: ""
    property string statusMessage: ""
    property bool statusError: false

    readonly property var fallbackNests: [
        {
            id: "kawaii-desktop",
            name: qsTr("Kawaii Desktop"),
            description: qsTr("Playful lavender warmth with plush corners and a bottom dock."),
            personality: "kawaii",
            theme: "jacaranda",
            layoutPreset: "dock-bottom",
            experienceMode: "everyday"
        },
        {
            id: "cozy-desktop",
            name: qsTr("Cozy Desktop"),
            description: qsTr("Warm ceramic calm with soft corners and a left rail."),
            personality: "cozy",
            theme: "hornero-signal-night",
            layoutPreset: "hornero-left",
            experienceMode: "everyday"
        },
        {
            id: "signal-night",
            name: qsTr("Signal Night"),
            description: qsTr("Precision dark instrument deck with dual bars and live scopes."),
            personality: "signal",
            theme: "hornero-signal-night",
            layoutPreset: "cockpit",
            experienceMode: "signal"
        },
        {
            id: "professional-light",
            name: qsTr("Professional Light"),
            description: qsTr("Calm light workspace in Quiet style with Focus mode."),
            personality: "quiet",
            theme: "hornero-signal-alabaster",
            layoutPreset: "hornero-left",
            experienceMode: "focus"
        },
        {
            id: "studio",
            name: qsTr("Studio"),
            description: qsTr("Creative audio workstation layout with trace indicators."),
            personality: "signal",
            theme: "hornero-signal-night",
            layoutPreset: "cockpit",
            experienceMode: "studio"
        },
        {
            id: "gaming",
            name: qsTr("Gaming"),
            description: qsTr("Retro Arcade feel with a clear bar and low-distraction Gaming mode."),
            personality: "arcade",
            theme: "hornero-signal-night",
            layoutPreset: "cockpit-clear",
            experienceMode: "gaming"
        }
    ]

    function loadNests(): void {
        if (nestListProc.running)
            return;
        nestListProc.out = "";
        nestListProc.command = ["horneroctl", "nest", "list", "--json"];
        nestListProc.running = true;
    }

    function applyNest(nest: var): void {
        if (!nest || !nest.id || nestApplyProc.running)
            return;
        root.applyingId = String(nest.id);
        root.statusError = false;
        root.statusMessage = qsTr("Switching to %1…").arg(String(nest.name || nest.id));
        nestApplyProc.targetId = String(nest.id);
        nestApplyProc.targetName = String(nest.name || nest.id);
        nestApplyProc.out = "";
        nestApplyProc.err = "";
        nestApplyProc.command = ["horneroctl", "nest", "apply", String(nest.id), "--yes"];
        nestApplyProc.running = true;
    }

    function isActiveNest(nest: var): bool {
        if (!nest)
            return false;
        if (root.appliedId !== "" && root.appliedId === String(nest.id))
            return true;
        const p = String(nest.personality || "");
        const t = String(nest.theme || "");
        const m = String(nest.experienceMode || "");
        const activeTheme = Signal.themeId || Config.appearance.theme;
        return p !== "" && p === Appearance.personality.id && t !== "" && t === activeTheme && (m === "" || m === Experience.mode);
    }

    Component.onCompleted: root.loadNests()

    contentSpacing: Appearance.spacing.small

    Process {
        id: nestListProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                nestListProc.out += data;
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                return;
            try {
                const payload = JSON.parse(nestListProc.out.trim());
                if (!payload || !payload.ok || !payload.data)
                    return;
                const rawNests = payload.data.nests;
                let parsed = [];
                if (typeof rawNests === "string" && rawNests.trim() !== "")
                    parsed = JSON.parse(rawNests);
                else if (Array.isArray(rawNests))
                    parsed = rawNests;
                if (!Array.isArray(parsed) || parsed.length === 0)
                    return;
                const normalized = [];
                for (let i = 0; i < parsed.length; i++) {
                    const item = parsed[i];
                    if (!item || !item.id)
                        continue;
                    normalized.push({
                        id: String(item.id),
                        name: String(item.name || item.id),
                        description: String(item.description || ""),
                        personality: String(item.personality || ""),
                        theme: String(item.theme || ""),
                        layoutPreset: String(item.layoutPreset || item.layout_preset || ""),
                        experienceMode: String(item.experienceMode || item.experience_mode || "")
                    });
                }
                if (normalized.length > 0)
                    root.nests = normalized;
            } catch (e) {
                // Keep built-in fallback starter Nests when output is unavailable.
            }
        }
    }

    Process {
        id: nestApplyProc

        property string targetId: ""
        property string targetName: ""
        property string out: ""
        property string err: ""

        stdout: SplitParser {
            onRead: data => {
                nestApplyProc.out += data;
            }
        }

        stderr: SplitParser {
            onRead: data => {
                nestApplyProc.err += data;
            }
        }

        onExited: (exitCode, exitStatus) => {
            const id = nestApplyProc.targetId;
            const name = nestApplyProc.targetName || id;
            root.applyingId = "";
            if (exitCode === 0) {
                root.appliedId = id;
                root.statusError = false;
                root.statusMessage = qsTr("Switched to %1.").arg(name);
                Signal.reloadFromDisk();
                if (root.rootPane && typeof root.rootPane.resyncFromConfig === "function")
                    root.rootPane.resyncFromConfig();
                Toaster.toast(qsTr("Hornero Nest"), qsTr("Switched to %1.").arg(name), "circle-check", Toast.Success);
            } else {
                root.statusError = true;
                root.statusMessage = qsTr("Could not switch to %1.").arg(name);
                Toaster.toast(qsTr("Hornero Nest"), qsTr("Could not switch to %1.").arg(name), "alert-circle", Toast.Error);
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Nests")
            font.pointSize: Appearance.font.size.normal
            font.weight: Appearance.font.weight.strong
        }

        StyledText {
            visible: root.applyingId !== ""
            text: qsTr("Switching…")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.cue
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Complete desktop looks combining personality, colours, layout, and mode in one click.")
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        Repeater {
            model: root.nests

            delegate: StyledRect {
                id: nestCard

                required property var modelData

                readonly property bool isApplying: root.applyingId === String(modelData.id)
                readonly property bool isCurrent: root.isActiveNest(modelData)

                Layout.fillWidth: true
                implicitHeight: cardRow.implicitHeight + Appearance.padding.normal * 2
                radius: VisualTokens.cardRadius
                color: isCurrent ? Signal.palette.signalWell : "transparent"
                border.width: isCurrent ? Math.max(VisualTokens.borderWidth, 1) : VisualTokens.borderWidth
                border.color: isCurrent ? Signal.palette.signal : VisualTokens.softBorderColor

                RowLayout {
                    id: cardRow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.normal

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: Appearance.spacing.small / 2

                        StyledText {
                            Layout.fillWidth: true
                            text: nestCard.modelData.name
                            font.pointSize: Appearance.font.size.normal
                            font.weight: Appearance.font.weight.strong
                            color: nestCard.isCurrent ? Signal.palette.onSignalWell : Signal.palette.ink
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: (nestCard.modelData.description ?? "") !== ""
                            text: nestCard.modelData.description ?? ""
                            font.pointSize: Appearance.font.size.small
                            color: nestCard.isCurrent ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small / 2

                            Repeater {
                                model: {
                                    const chips = [];
                                    if (nestCard.modelData.personality)
                                        chips.push(String(nestCard.modelData.personality));
                                    if (nestCard.modelData.theme)
                                        chips.push(String(nestCard.modelData.theme));
                                    if (nestCard.modelData.layoutPreset)
                                        chips.push(String(nestCard.modelData.layoutPreset));
                                    return chips;
                                }

                                delegate: Rectangle {
                                    required property string modelData

                                    implicitWidth: chipText.implicitWidth + Appearance.padding.small * 2
                                    implicitHeight: chipText.implicitHeight + 4
                                    radius: VisualTokens.wellRadius
                                    color: Signal.palette.sunken
                                    border.width: 1
                                    border.color: VisualTokens.softBorderColor

                                    StyledText {
                                        id: chipText

                                        anchors.centerIn: parent
                                        text: parent.modelData
                                        mono: true
                                        font.pointSize: Appearance.font.size.small * 0.9
                                        color: Signal.palette.inkMuted
                                    }
                                }
                            }
                        }
                    }

                    TextButton {
                        Layout.alignment: Qt.AlignVCenter
                        text: nestCard.isApplying ? qsTr("Switching…") : (nestCard.isCurrent ? qsTr("In use") : qsTr("Use"))
                        type: nestCard.isCurrent ? TextButton.Filled : TextButton.Tonal
                        disabled: root.applyingId !== ""
                        Accessible.name: qsTr("Use %1 nest").arg(nestCard.modelData.name)
                        onClicked: root.applyNest(nestCard.modelData)
                    }
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: root.statusMessage !== ""
        text: root.statusMessage
        font.pointSize: Appearance.font.size.small
        color: root.statusError ? Signal.palette.alert : Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }
}
