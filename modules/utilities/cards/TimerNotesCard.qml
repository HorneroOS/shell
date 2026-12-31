pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.utils
import Hornero
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

StyledRect {
    id: root

    property var props: null
    property bool compact: false
    property int _localMinutes: 5
    property int _localRemaining: 300
    property bool _localRunning: false

    readonly property int selectedMinutes: root.props ? root.props.timerMinutes : root._localMinutes
    readonly property int remainingSeconds: root.props ? root.props.timerRemaining : root._localRemaining
    readonly property bool timerRunning: root.props ? root.props.timerRunning : root._localRunning

    readonly property string notesDir: `${Paths.state}/quickactions`
    readonly property string notesPath: `${notesDir}/notes.txt`
    property bool _notesLoaded: false
    property bool _notesDirty: false

    function _setTimer(mins: int, secs: int, run: bool): void {
        if (root.props) {
            root.props.timerMinutes = mins;
            root.props.timerRemaining = secs;
            root.props.timerRunning = run;
        } else {
            root._localMinutes = mins;
            root._localRemaining = secs;
            root._localRunning = run;
        }
    }

    function selectPreset(mins: int): void {
        root._setTimer(mins, mins * 60, false);
    }

    function toggleTimer(): void {
        if (root.remainingSeconds <= 0)
            root._setTimer(root.selectedMinutes, root.selectedMinutes * 60, true);
        else
            root._setTimer(root.selectedMinutes, root.remainingSeconds, !root.timerRunning);
    }

    function resetTimer(): void {
        root._setTimer(root.selectedMinutes, root.selectedMinutes * 60, false);
    }

    function formatClock(totalSec: int): string {
        const s = Math.max(0, totalSec);
        const m = Math.floor(s / 60);
        const rem = s % 60;
        return `${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
    }

    function _persistNotesNow(): void {
        if (!root._notesDirty || notesWriteProc.running)
            return;
        root._notesDirty = false;
        notesWriteProc.begin(notesArea.text);
    }

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + (root.compact ? Appearance.padding.normal : Appearance.padding.large) * 2

    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.rule

    // Fallback timer only when instantiated standalone without Wrapper.props.
    // Runs ONLY while countdown timer is active (0% idle CPU otherwise).
    Timer {
        interval: 1000
        repeat: true
        running: !root.props && root._localRunning && root._localRemaining > 0
        onTriggered: {
            if (root._localRemaining > 1) {
                root._localRemaining -= 1;
            } else {
                root._localRemaining = 0;
                root._localRunning = false;
                Toaster.toast(qsTr("Timer finished"), qsTr("%1 minute timer completed.").arg(root._localMinutes), "clock", Toast.Success);
            }
        }
    }

    FileView {
        id: notesFile

        // Optional state file: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.notesPath
        watchChanges: false
        onLoaded: {
            const loaded = text();
            root._notesLoaded = false;
            notesArea.text = loaded;
            root._notesLoaded = true;
        }
        onLoadFailed: err => {
            root._notesLoaded = true;
            if (err !== FileViewError.FileNotFound)
                console.warn(`[quickactions] could not read ${root.notesPath}: ${FileViewError.toString(err)}`);
        }
    }

    Timer {
        id: notesSaveTimer

        interval: 400
        repeat: false
        onTriggered: root._persistNotesNow()
    }

    Process {
        id: notesWriteProc

        property string sending: ""

        function begin(body: string): void {
            notesWriteProc.sending = body;
            notesWriteProc.command = [
                "sh", "-c",
                'mkdir -p "$1" && tmp="$(mktemp "$1/.notes.XXXXXX")" && cat > "$tmp" && mv -f "$tmp" "$2"',
                "--",
                root.notesDir,
                root.notesPath
            ];
            notesWriteProc.stdinEnabled = true;
            notesWriteProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            notesWriteProc.write(notesWriteProc.sending);
            notesWriteProc.sending = "";
            notesWriteProc.stdinEnabled = false;
        }
        onRunningChanged: {
            if (!notesWriteProc.running && root._notesDirty)
                notesSaveTimer.restart();
        }
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.compact ? Appearance.padding.normal : Appearance.padding.large
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.normal

        // Section 1: Local countdown timer
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Glyph {
                name: "clock"
                color: root.timerRunning ? Signal.palette.signal : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Timer")
                font.family: Appearance.font.family.mono
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                text: root.formatClock(root.remainingSeconds)
                mono: true
                tabular: true
                color: root.timerRunning ? Signal.palette.signal : Signal.palette.ink
                font.pointSize: Appearance.font.size.large
                font.weight: Font.Medium
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small / 2

            Repeater {
                model: [1, 5, 10, 25]

                delegate: TextButton {
                    required property int modelData

                    Layout.fillWidth: true
                    implicitHeight: Math.max(24, label.implicitHeight + verticalPadding * 2)
                    type: TextButton.Tonal
                    toggle: true
                    checked: root.selectedMinutes === modelData
                    text: qsTr("%1m").arg(modelData)
                    Accessible.name: qsTr("Set %1 minute timer").arg(modelData)
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: Appearance.padding.smaller / 2
                    font.family: Appearance.font.family.mono
                    font.pointSize: Appearance.font.size.small
                    onClicked: root.selectPreset(modelData)
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            TextButton {
                Layout.fillWidth: true
                implicitHeight: Math.max(28, label.implicitHeight + verticalPadding * 2)
                type: root.timerRunning ? TextButton.Tonal : TextButton.Filled
                text: root.timerRunning ? qsTr("Pause") : qsTr("Start")
                onClicked: root.toggleTimer()
            }

            IconButton {
                icon: "refresh"
                accessibleName: qsTr("Reset timer")
                type: IconButton.Tonal
                inactiveColour: Signal.palette.lifted
                inactiveOnColour: Signal.palette.ink
                implicitWidth: Math.max(28, implicitHeight)
                implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                onClicked: root.resetTimer()
            }
        }

        Hairline {
            Layout.fillWidth: true
        }

        // Section 2: Local scratchpad notes
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Scratchpad")
                font.family: Appearance.font.family.mono
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            IconButton {
                icon: "trash"
                accessibleName: qsTr("Clear notes")
                type: IconButton.Text
                disabled: notesArea.text.length === 0
                implicitWidth: Math.max(24, implicitHeight)
                implicitHeight: Math.max(24, label.implicitHeight + padding * 2)
                onClicked: {
                    notesArea.text = "";
                    root._notesDirty = true;
                    root._persistNotesNow();
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: Math.max(78, Math.min(130, notesArea.contentHeight + Appearance.padding.normal * 2))

            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: notesArea.activeFocus ? Signal.palette.focus : Signal.palette.ruleStrong

            Flickable {
                id: notesFlick

                anchors.fill: parent
                anchors.margins: Appearance.padding.small
                contentWidth: width
                contentHeight: notesArea.implicitHeight
                clip: true

                TextArea.flickable: TextArea {
                    id: notesArea

                    width: notesFlick.width
                    wrapMode: TextEdit.Wrap
                    color: Signal.palette.ink
                    placeholderTextColor: Signal.palette.ruleStrong
                    selectionColor: Signal.palette.signal
                    selectedTextColor: Signal.palette.onSignal
                    font.family: Appearance.font.family.sans
                    font.pointSize: Appearance.font.size.smaller
                    placeholderText: qsTr("Quick local notes…")
                    background: null

                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("Quick scratchpad notes")

                    Keys.onTabPressed: event => FocusMode.handleTab(notesArea, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(notesArea, event, true)

                    onTextChanged: {
                        if (!root._notesLoaded)
                            return;
                        root._notesDirty = true;
                        notesSaveTimer.restart();
                    }
                }
            }
        }
    }
}
