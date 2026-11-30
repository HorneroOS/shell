pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.config
import qs.services
import qs.utils
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Capture (shell#237): screenshot and screen-recording
// state plus the actions horneroctl capture already owns. The CLI owns
// the backends (sss / Niri native, gpu-screen-recorder), the recorder
// state files, and the output directories; this pane only surfaces
// `horneroctl capture status` and runs the existing leaves. Controls
// only appear when the backend that would honour them is present —
// there are no format/quality knobs because the backend has none.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property string screenshotBackendName: ""
    property string screenshotBackend: ""
    property bool screenshotPresent: false
    property string recorderBackend: ""
    property bool recorderPresent: false
    property bool recording: false
    property bool recordingPaused: false
    property string currentFile: ""
    property string picturesDir: ""
    property string recordingsDir: ""
    property string clipboardState: ""

    property string statusText: qsTr("Reading capture state…")
    property string actionText: ""
    property bool busy: false

    property bool tesseractPresent: false
    property string tessdataPath: ""
    property var ocrLanguages: []
    property string selectedOcrLang: "eng"
    readonly property string userTessdataDir: `${Paths.data}/tessdata`

    function refresh(): void {
        statusProc.out = "";
        statusProc.command = ["horneroctl", "capture", "status", "--json"];
        statusProc.running = true;
        root.refreshOcr();
    }

    function refreshOcr(): void {
        if (ocrProbeProc.running)
            return;
        ocrProbeProc.out = "";
        ocrProbeProc.usingFallback = false;
        ocrProbeProc.command = ["horneroctl", "capture", "ocr-langs", "list", "--json"];
        ocrProbeProc.running = true;
    }

    function openUserTessdataDir(): void {
        if (!mkdirTessProc.running)
            mkdirTessProc.running = true;
    }

    function runAction(argv: var): void {
        if (root.busy)
            return;
        root.busy = true;
        root.actionText = qsTr("Working…");
        actionProc.out = "";
        actionProc.command = argv;
        actionProc.running = true;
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
                const d = payload.data ?? {};
                root.screenshotBackendName = d.screenshot_backend_name ?? "";
                root.screenshotBackend = d.screenshot_backend ?? "";
                root.screenshotPresent = (d.screenshot_backend_present ?? "false") === "true";
                root.recorderBackend = d.recorder_backend ?? "";
                root.recorderPresent = (d.recorder_backend_present ?? "false") === "true";
                root.recording = (d.recorder_running ?? "false") === "true";
                root.recordingPaused = (d.recorder_paused ?? "false") === "true";
                root.currentFile = d.recorder_current_file ?? "";
                root.picturesDir = d.pictures_dir ?? "";
                root.recordingsDir = d.recordings_dir ?? "";
                const clip = (name, key) => name + ((d[key] ?? "false") === "true" ? " ✓" : " ✗");
                root.clipboardState = [clip("copyq", "clipboard_copyq_present"), clip("cliphist", "clipboard_cliphist_present"), clip("wl-paste", "clipboard_wl_paste_present")].join(" · ");
                root.statusText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.statusText = qsTr("horneroctl capture status is unavailable on this system (needs a horneroctl with the capture status verb).");
            }
        }
    }

    Process {
        id: actionProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                actionProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.busy = false;
            try {
                const payload = JSON.parse(actionProc.out.trim());
                root.actionText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.actionText = qsTr("The capture command did not answer. Check: horneroctl capture status");
            }
            root.refresh();
        }
    }

    Process {
        id: ocrProbeProc

        property string out: ""
        property bool usingFallback: false

        stdout: StdioCollector {
            onStreamFinished: ocrProbeProc.out = text
        }
        onExited: (exitCode, exitStatus) => {
            if (!ocrProbeProc.usingFallback) {
                if (exitCode === 0 && exitStatus === 0) {
                    try {
                        const env = JSON.parse(ocrProbeProc.out.trim());
                        if (env && env.ok === true) {
                            const d = env.data ?? {};
                            const langs = JSON.parse(d.languages || "[]");
                            const locs = JSON.parse(d.locations || "{}");
                            root.tesseractPresent = d.tesseract_present !== undefined
                                ? String(d.tesseract_present) === "true"
                                : (Array.isArray(langs) && langs.length > 0);
                            const firstDir = Array.isArray(langs) && langs.length > 0 && locs[langs[0]]
                                ? String(locs[langs[0]])
                                : "";
                            root.tessdataPath = firstDir || (d.user_dir ? String(d.user_dir) : "");
                            root.ocrLanguages = Array.isArray(langs) ? langs.map(String) : [];
                            if (root.ocrLanguages.length > 0 && root.ocrLanguages.indexOf(root.selectedOcrLang) < 0)
                                root.selectedOcrLang = root.ocrLanguages.indexOf("eng") >= 0 ? "eng" : root.ocrLanguages[0];
                            return;
                        }
                    } catch (e) {
                        // Fall through to tesseract --list-langs
                    }
                }
                ocrProbeProc.usingFallback = true;
                ocrProbeProc.out = "";
                ocrProbeProc.command = ["tesseract", "--list-langs"];
                ocrProbeProc.running = true;
                return;
            }
            if (exitCode !== 0 || exitStatus !== 0) {
                root.tesseractPresent = false;
                root.tessdataPath = "";
                root.ocrLanguages = [];
                return;
            }
            root.tesseractPresent = true;
            const lines = ocrProbeProc.out.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
            let dir = "";
            const langs = [];
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i];
                const hdr = line.match(/^List of available languages in "([^"]+)"/i);
                if (hdr) {
                    dir = hdr[1];
                } else if (/^[a-zA-Z0-9_-]+$/.test(line)) {
                    langs.push(line);
                }
            }
            root.tessdataPath = dir;
            root.ocrLanguages = langs;
            if (langs.length > 0 && langs.indexOf(root.selectedOcrLang) < 0)
                root.selectedOcrLang = langs.indexOf("eng") >= 0 ? "eng" : langs[0];
        }
    }

    Process {
        id: mkdirTessProc

        command: ["mkdir", "-p", root.userTessdataDir]
        onExited: exitCode => {
            if (exitCode === 0 && !openTessProc.running)
                openTessProc.running = true;
        }
    }

    Process {
        id: openTessProc

        command: ["xdg-open", root.userTessdataDir]
    }

    ClippingRectangle {
        id: clipRect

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
                    paneId: "capture"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.statusText
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                ChannelPanel {
                    title: qsTr("Screenshots")

                    ColumnLayout {
                        id: capCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: root.screenshotPresent ? qsTr("Backend: %1 (%2) · Saved to %3").arg(root.screenshotBackendName).arg(root.screenshotBackend).arg(root.picturesDir) : qsTr("No screenshot backend detected (sss, or Niri in a Niri session).")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Take screenshot")
                                type: TextButton.Filled
                                enabled: root.screenshotPresent && !root.busy
                                disabled: !(root.screenshotPresent && !root.busy)
                                onClicked: root.runAction(["horneroctl", "capture", "screenshot", "--yes", "--json"])
                            }

                            TextButton {
                                text: qsTr("Select region")
                                type: TextButton.Tonal
                                enabled: root.screenshotPresent && !root.busy
                                disabled: !(root.screenshotPresent && !root.busy)
                                onClicked: root.runAction(["horneroctl", "capture", "screenshot", "--region", "--yes", "--json"])
                            }

                            TextButton {
                                text: qsTr("Pick color")
                                Accessible.name: qsTr("Pick screen color")
                                type: TextButton.Tonal
                                enabled: !root.busy
                                disabled: root.busy
                                onClicked: root.runAction(["horneroctl", "capture", "color", "--yes", "--json"])
                            }
                        }

                    }
                }

                ChannelPanel {
                    title: qsTr("Screen recording")

                    ColumnLayout {
                        id: recCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small


                        StyledText {
                            Layout.fillWidth: true
                            text: root.recorderPresent ? (root.recording ? (root.recordingPaused ? qsTr("Recording (paused): %1").arg(root.currentFile) : qsTr("Recording: %1").arg(root.currentFile)) : qsTr("Recorder ready (gpu-screen-recorder) · Saved to %1").arg(root.recordingsDir)) : qsTr("gpu-screen-recorder is not installed; recording controls stay hidden until it is.")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        RowLayout {
                            spacing: Appearance.spacing.small

                            TextButton {
                                visible: root.recorderPresent && !root.recording
                                text: qsTr("Start recording")
                                type: TextButton.Filled
                                enabled: !root.busy
                                disabled: root.busy
                                onClicked: root.runAction(["horneroctl", "capture", "record", "start", "--yes", "--json"])
                            }

                            TextButton {
                                visible: root.recorderPresent && root.recording
                                text: root.recordingPaused ? qsTr("Resume") : qsTr("Pause")
                                type: TextButton.Tonal
                                enabled: !root.busy
                                disabled: root.busy
                                onClicked: root.runAction(["horneroctl", "capture", "record", "pause", "--yes", "--json"])
                            }

                            TextButton {
                                visible: root.recorderPresent && root.recording
                                text: qsTr("Stop recording")
                                type: TextButton.Filled
                                enabled: !root.busy
                                disabled: root.busy
                                onClicked: root.runAction(["horneroctl", "capture", "record", "stop", "--yes", "--json"])
                            }

                            TextButton {
                                text: qsTr("Refresh")
                                type: TextButton.Tonal
                                onClicked: root.refresh()
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.clipboardState !== ""
                            text: qsTr("Clipboard backends: %1").arg(root.clipboardState)
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionText !== ""
                            text: root.actionText
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Screenshot and recording defaults live in horneroctl capture (XDG pictures/videos directories); this pane never shows a control the backend cannot honour.")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("OCR & Language Packs")
                    readoutAvailable: root.tesseractPresent
                    readout: root.tesseractPresent ? qsTr("%1 languages").arg(root.ocrLanguages.length) : ""

                    SettingRow {
                        label: qsTr("Local Tesseract OCR")
                        description: root.tesseractPresent
                            ? (root.ocrLanguages.length > 0
                                ? qsTr("Detected tessdata at %1").arg(root.tessdataPath || root.userTessdataDir)
                                : qsTr("Tesseract is installed, but no tessdata language packs were found."))
                            : qsTr("Tesseract is not installed. Install tesseract and language packs (e.g. tesseract-data-eng, tesseract-data-spa) for offline OCR.")

                        TextButton {
                            text: qsTr("Refresh")
                            Accessible.name: qsTr("Refresh OCR languages")
                            type: TextButton.Tonal
                            disabled: root.busy
                            onClicked: root.refreshOcr()
                        }
                    }

                    SettingRow {
                        visible: root.tesseractPresent && root.ocrLanguages.length > 0
                        label: qsTr("Active OCR language")
                        description: qsTr("Selected language pack: %1").arg(root.selectedOcrLang)

                        below: Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.ocrLanguages

                                delegate: ToggleButton {
                                    required property string modelData

                                    toggled: root.selectedOcrLang === modelData
                                    label: modelData
                                    accent: "signal"
                                    horizontalPadding: Appearance.padding.normal
                                    verticalPadding: Appearance.padding.smaller
                                    onClicked: root.selectedOcrLang = modelData
                                }
                            }
                        }
                    }

                    SettingRow {
                        label: qsTr("OCR capture & local tessdata")
                        description: qsTr("Place custom .traineddata packs in %1 or install system tesseract-data packages.").arg(root.userTessdataDir)

                        TextButton {
                            visible: root.tesseractPresent && root.ocrLanguages.length > 0
                            text: qsTr("Capture OCR")
                            type: TextButton.Filled
                            disabled: root.busy
                            onClicked: root.runAction(["horneroctl", "capture", "ocr", "--lang", root.selectedOcrLang, "--yes", "--json"])
                        }

                        TextButton {
                            text: qsTr("Open tessdata folder")
                            type: TextButton.Tonal
                            onClicked: root.openUserTessdataDir()
                        }
                    }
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
