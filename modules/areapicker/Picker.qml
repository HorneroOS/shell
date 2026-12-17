pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

MouseArea {
    id: root

    required property LazyLoader loader
    required property ShellScreen screen
    property string initialMode: "screenshot"

    property bool onClient

    property real realBorderWidth: Compositor.borderWidth(onClient)
    property real realRounding: Compositor.borderRounding(onClient)

    property string captureMode: initialMode // screenshot | ocr | color
    property string ocrLanguage: "eng"
    property bool hasHorneroctl: false
    property bool hasTesseract: false
    property bool hasTessdata: false
    property bool hasGrim: false
    property bool hasHyprpicker: false
    property string statusHint: ""

    readonly property bool ocrAvailable: root.hasHorneroctl || (root.hasTesseract && root.hasTessdata)
    readonly property bool colorAvailable: root.hasHorneroctl || root.hasHyprpicker
    readonly property string privatePickerDir: `${Quickshell.env("XDG_RUNTIME_DIR") || Paths.cache}/hornero-picker`
    property string _resolvedPrivateDir: ""
    property bool _privateDirReady: false
    property bool _toolsProbed: false
    property var _pendingSaveArgs: null

    property real ssx
    property real ssy

    property real sx: 0
    property real sy: 0
    property real ex: screen.width
    property real ey: screen.height

    property real rsx: Math.min(sx, ex)
    property real rsy: Math.min(sy, ey)
    property real sw: Math.abs(sx - ex)
    property real sh: Math.abs(sy - ey)

    property list<var> clients: Compositor.pickerClientsForScreen(screen)

    onInitialModeChanged: root.setCaptureMode(root.initialMode)

    function checkClientRects(x: real, y: real): void {
        for (const client of clients) {
            if (!client)
                continue;
            const at = client.lastIpcObject?.at;
            const size = client.lastIpcObject?.size;
            if (!at || at.length < 2 || !size || size.length < 2)
                continue;

            let cx = at[0] - screen.x;
            let cy = at[1] - screen.y;
            const cw = size[0];
            const ch = size[1];
            if (cx <= x && cy <= y && cx + cw >= x && cy + ch >= y) {
                onClient = true;
                sx = cx;
                sy = cy;
                ex = cx + cw;
                ey = cy + ch;
                break;
            }
        }
    }

    function setCaptureMode(mode: string): void {
        root.captureMode = mode;
        if (mode === "ocr" && root._toolsProbed && !root.ocrAvailable) {
            root.statusHint = !root.hasTesseract
                ? qsTr("OCR unavailable — install tesseract and tessdata (e.g. tesseract-data-eng)")
                : qsTr("No tessdata language packs found — install tesseract-data-eng");
        } else if (mode === "color" && root._toolsProbed && !root.colorAvailable) {
            root.statusHint = qsTr("Color picker unavailable — install hyprpicker or update horneroctl");
        } else if (mode === "color") {
            root.statusHint = qsTr("Click anywhere to sample a HEX color");
        } else if (mode === "ocr") {
            root.statusHint = qsTr("Drag a region to copy recognized text");
        } else {
            root.statusHint = "";
        }
    }

    function runColorPicker(): void {
        if (!root.colorAvailable) {
            Toaster.toast(qsTr("Color picker unavailable"), qsTr("Install hyprpicker or update horneroctl to pick HEX colors."), "color-picker");
            closeAnim.start();
            return;
        }
        closeAnim.start();
        Quickshell.execDetached([
            "sh", "-c",
            'sleep 0.15; '
            + 'if command -v horneroctl >/dev/null 2>&1 && horneroctl capture color --help >/dev/null 2>&1; then '
            + '  exec horneroctl capture color --yes --json; '
            + 'elif command -v hyprpicker >/dev/null 2>&1; then '
            + '  hex="$(hyprpicker -a -f hex 2>/dev/null | tr -d "[:space:]")"; '
            + '  if [ -n "$hex" ]; then '
            + '    printf "%s" "$hex" | wl-copy 2>/dev/null || true; '
            + '    notify-send -a hornero-cli "Color copied" "$hex" 2>/dev/null || true; '
            + '  fi; '
            + 'fi'
        ]);
    }

    function runOcr(imagePath: string): void {
        if (!root.ocrAvailable) {
            Quickshell.execDetached(["rm", "-f", imagePath]);
            Toaster.toast(qsTr("OCR unavailable"), qsTr("Install tesseract and tessdata (e.g. tesseract-data-eng)."), "typography");
            return;
        }
        const userTess = `${Paths.data}/tessdata`;
        Quickshell.execDetached([
            "sh", "-c",
            'img="$1"; lang="$2"; user_tess="$3"; '
            + 'cleanup() { rm -f "$img"; }; trap cleanup EXIT; '
            + 'if command -v horneroctl >/dev/null 2>&1 && horneroctl capture ocr --help >/dev/null 2>&1; then '
            + '  horneroctl capture ocr --file "$img" --lang "$lang" --yes --json && exit 0; '
            + 'fi; '
            + 'if command -v tesseract >/dev/null 2>&1; then '
            + '  if [ -n "$user_tess" ] && [ -d "$user_tess" ] && [ -z "${TESSDATA_PREFIX:-}" ]; then '
            + '    export TESSDATA_PREFIX="$user_tess"; '
            + '  fi; '
            + '  txt="$(tesseract "$img" stdout -l "$lang" 2>/dev/null | sed -e "s/[[:space:]]*$//")"; '
            + '  if [ -n "$txt" ]; then '
            + '    printf "%s" "$txt" | wl-copy 2>/dev/null || true; '
            + '    notify-send -a hornero-cli "OCR text copied" "$(printf "%.120s" "$txt")" 2>/dev/null || true; '
            + '  else '
            + '    notify-send -a hornero-cli "OCR finished" "No text recognized in selection" 2>/dev/null || true; '
            + '  fi; '
            + 'elif command -v grim >/dev/null 2>&1; then '
            + '  notify-send -a hornero-cli "OCR unavailable" "Install tesseract and tessdata" 2>/dev/null || true; '
            + 'fi',
            "--", imagePath, root.ocrLanguage || "eng", userTess
        ]);
    }

    function _performSave(rect: rect, clipboardOnly: bool, captureMode: string): void {
        const dir = root._resolvedPrivateDir || root.privatePickerDir;
        const tmpPath = `${dir}/hornero-picker-${Quickshell.processId}-${Date.now()}.png`;
        const tmpfile = Qt.resolvedUrl(`file://${tmpPath}`);
        CUtils.saveItem(screencopy, tmpfile, rect, path => {
            if (captureMode === "ocr") {
                root.runOcr(path);
            } else if (clipboardOnly) {
                Quickshell.execDetached([
                    "sh", "-c",
                    'img="$1"; cleanup() { rm -f "$img"; }; trap cleanup EXIT; wl-copy --type image/png < "$img"; notify-send -a hornero-cli -i "$img" "Screenshot taken" "Screenshot copied to clipboard" 2>/dev/null || true; sleep 1',
                    "--", path
                ]);
            } else {
                Quickshell.execDetached([
                    "sh", "-c",
                    'img="$1"; cleanup() { rm -f "$img"; }; trap cleanup EXIT; '
                    + 'if command -v swappy >/dev/null 2>&1; then swappy -f "$img"; '
                    + 'else '
                    + '  dest_dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"; '
                    + '  mkdir -p "$dest_dir"; '
                    + '  dest="$dest_dir/hornero-screenshot-$(date +%Y%m%d-%H%M%S).png"; '
                    + '  cp "$img" "$dest"; '
                    + '  command -v wl-copy >/dev/null 2>&1 && wl-copy --type image/png < "$dest" 2>/dev/null || true; '
                    + '  notify-send -a hornero-cli -i "$dest" "Screenshot saved" "Saved to $dest (install swappy to annotate)" 2>/dev/null || true; '
                    + 'fi',
                    "--", path
                ]);
            }
        });
        closeAnim.start();
    }

    function save(): void {
        if (root.captureMode === "color") {
            root.runColorPicker();
            return;
        }
        const rect = Qt.rect(Math.ceil(rsx), Math.ceil(rsy), Math.floor(sw), Math.floor(sh));
        if (root._privateDirReady) {
            root._performSave(rect, root.loader.clipboardOnly, root.captureMode);
        } else {
            root._pendingSaveArgs = {
                rect: rect,
                clipboardOnly: root.loader.clipboardOnly,
                captureMode: root.captureMode
            };
            if (!prepareDirProc.running)
                prepareDirProc.running = true;
        }
    }

    onClientsChanged: checkClientRects(mouseX, mouseY)

    anchors.fill: parent
    opacity: 0
    hoverEnabled: true
    cursorShape: Qt.CrossCursor

    Component.onCompleted: {
        Compositor.refreshOptions();
        prepareDirProc.running = true;
        toolProbeProc.running = true;
        root.setCaptureMode(root.initialMode);

        // Break binding if frozen
        if (loader.freeze)
            clients = clients;

        opacity = 1;

        const c = clients[0];
        const at = c?.lastIpcObject?.at;
        const size = c?.lastIpcObject?.size;
        if (c && at && at.length >= 2 && size && size.length >= 2) {
            const cx = at[0] - screen.x;
            const cy = at[1] - screen.y;
            onClient = true;
            sx = cx;
            sy = cy;
            ex = cx + size[0];
            ey = cy + size[1];
        } else {
            sx = screen.width / 2 - 100;
            sy = screen.height / 2 - 100;
            ex = screen.width / 2 + 100;
            ey = screen.height / 2 + 100;
        }
    }

    onPressed: event => {
        ssx = event.x;
        ssy = event.y;
    }

    onReleased: {
        if (closeAnim.running)
            return;

        if (root.captureMode === "color") {
            root.runColorPicker();
            return;
        }

        if (root.loader.freeze) {
            save();
        } else {
            overlay.visible = border.visible = false;
            screencopy.visible = false;
            screencopy.active = true;
        }
    }

    onPositionChanged: event => {
        const x = event.x;
        const y = event.y;

        if (pressed) {
            onClient = false;
            sx = ssx;
            sy = ssy;
            ex = x;
            ey = y;
        } else {
            checkClientRects(x, y);
        }
    }

    focus: true
    Keys.onEscapePressed: closeAnim.start()
    Keys.onTabPressed: event => {
        if (!modeBar.visible)
            return;
        const target = modeBar.nextItemInFocusChain(true);
        if (target && target !== root) {
            target.forceActiveFocus(Qt.TabFocusReason);
            FocusMode.reportFocus(false);
            event.accepted = true;
        }
    }
    Keys.onBacktabPressed: event => {
        if (!modeBar.visible)
            return;
        const target = modeBar.nextItemInFocusChain(false);
        if (target && target !== root) {
            target.forceActiveFocus(Qt.BacktabFocusReason);
            FocusMode.reportFocus(false);
            event.accepted = true;
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_1) {
            root.setCaptureMode("screenshot");
            event.accepted = true;
        } else if (event.key === Qt.Key_2) {
            root.setCaptureMode("ocr");
            event.accepted = true;
        } else if (event.key === Qt.Key_3) {
            root.setCaptureMode("color");
            event.accepted = true;
        }
    }

    Process {
        id: prepareDirProc

        command: ["sh", "-c", 'd="$1"; mkdir -p "$d" && chmod 700 "$d" && printf "%s" "$d"', "--", root.privatePickerDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const dir = text.trim();
                if (dir.length > 0)
                    root._resolvedPrivateDir = dir;
            }
        }
        onExited: exitCode => {
            root._privateDirReady = exitCode === 0;
            if (root._pendingSaveArgs) {
                const args = root._pendingSaveArgs;
                root._pendingSaveArgs = null;
                if (root._privateDirReady) {
                    root._performSave(args.rect, args.clipboardOnly, args.captureMode);
                } else {
                    console.warn(`[areapicker] failed to prepare private directory ${root.privatePickerDir} (exit ${exitCode})`);
                    Toaster.toast(qsTr("Capture failed"), qsTr("Could not prepare private capture directory."), "alert-circle", Toast.Warning);
                    closeAnim.start();
                }
            }
        }
    }

    Process {
        id: toolProbeProc

        property string out: ""

        command: [
            "sh", "-c",
            'hctl=0; tess=0; gr=0; hp=0; '
            + 'command -v horneroctl >/dev/null 2>&1 && hctl=1; '
            + 'command -v tesseract >/dev/null 2>&1 && tess=1; '
            + 'command -v grim >/dev/null 2>&1 && gr=1; '
            + 'command -v hyprpicker >/dev/null 2>&1 && hp=1; '
            + 'printf "%s|%s|%s|%s" "$hctl" "$tess" "$gr" "$hp"'
        ]
        stdout: StdioCollector {
            onStreamFinished: toolProbeProc.out = text.trim()
        }
        onExited: {
            const parts = toolProbeProc.out.split("|");
            if (parts.length >= 4) {
                root.hasHorneroctl = parts[0] === "1";
                root.hasTesseract = parts[1] === "1";
                root.hasGrim = parts[2] === "1";
                root.hasHyprpicker = parts[3] === "1";
            }
            if (root.hasHorneroctl) {
                ocrLangsProc.running = true;
            } else if (root.hasTesseract) {
                ocrFallbackProc.running = true;
            } else {
                root._toolsProbed = true;
                root.setCaptureMode(root.captureMode);
            }
        }
    }

    Process {
        id: ocrLangsProc

        property string out: ""

        command: ["horneroctl", "capture", "ocr-langs", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: ocrLangsProc.out = text
        }
        onExited: (exitCode, exitStatus) => {
            let ok = false;
            if (exitCode === 0 && exitStatus === 0) {
                try {
                    const env = JSON.parse(ocrLangsProc.out.trim());
                    if (env && env.ok === true) {
                        const d = env.data ?? {};
                        const langs = JSON.parse(d.languages || "[]");
                        if (d.tesseract_present !== undefined)
                            root.hasTesseract = String(d.tesseract_present) === "true";
                        root.hasTessdata = Array.isArray(langs) && langs.length > 0;
                        if (Array.isArray(langs) && langs.length > 0 && langs.indexOf("eng") < 0)
                            root.ocrLanguage = String(langs[0]);
                        ok = true;
                    }
                } catch (e) {
                    ok = false;
                }
            }
            if (!ok && root.hasTesseract) {
                ocrFallbackProc.running = true;
                return;
            }
            root._toolsProbed = true;
            root.setCaptureMode(root.captureMode);
        }
    }

    Process {
        id: ocrFallbackProc

        property string out: ""

        command: ["tesseract", "--list-langs"]
        stdout: StdioCollector {
            onStreamFinished: ocrFallbackProc.out = text
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && exitStatus === 0) {
                const lines = ocrFallbackProc.out.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
                const langs = lines.filter(l => /^[a-zA-Z0-9_-]+$/.test(l));
                root.hasTessdata = langs.length > 0;
                if (langs.length > 0 && langs.indexOf("eng") < 0)
                    root.ocrLanguage = langs[0];
            } else {
                root.hasTessdata = false;
            }
            root._toolsProbed = true;
            root.setCaptureMode(root.captureMode);
        }
    }

    SequentialAnimation {
        id: closeAnim

        PropertyAction {
            target: root.loader
            property: "closing"
            value: true
        }
        ParallelAnimation {
            Anim {
                target: root
                property: "opacity"
                to: 0
                duration: Appearance.anim.durations.long
            }
            ExAnim {
                target: root
                properties: "rsx,rsy"
                to: 0
            }
            ExAnim {
                target: root
                property: "sw"
                to: root.screen.width
            }
            ExAnim {
                target: root
                property: "sh"
                to: root.screen.height
            }
        }
        PropertyAction {
            target: root.loader
            property: "activeAsync"
            value: false
        }
    }

    Loader {
        id: screencopy

        anchors.fill: parent

        active: root.loader.freeze

        sourceComponent: ScreencopyView {
            captureSource: root.screen

            onHasContentChanged: {
                if (hasContent && !root.loader.freeze) {
                    overlay.visible = border.visible = true;
                    root.save();
                }
            }
        }
    }

    StyledRect {
        id: overlay

        anchors.fill: parent
        color: Signal.palette.scrim
        opacity: 0.3

        layer.enabled: true
        layer.effect: MultiEffect {
            maskSource: selectionWrapper
            maskEnabled: true
            maskInverted: true
            maskSpreadAtMin: 1
            maskThresholdMin: 0.5
        }
    }

    Item {
        id: selectionWrapper

        anchors.fill: parent
        layer.enabled: true
        visible: false

        Rectangle {
            id: selectionRect

            radius: root.realRounding
            x: root.rsx
            y: root.rsy
            implicitWidth: root.sw
            implicitHeight: root.sh
        }
    }

    Rectangle {
        id: border

        color: "transparent"
        radius: root.realRounding > 0 ? root.realRounding + root.realBorderWidth : 0
        border.width: root.realBorderWidth
        border.color: Signal.palette.signal

        x: selectionRect.x - root.realBorderWidth
        y: selectionRect.y - root.realBorderWidth
        implicitWidth: selectionRect.implicitWidth + root.realBorderWidth * 2
        implicitHeight: selectionRect.implicitHeight + root.realBorderWidth * 2

        Behavior on border.color {
            CAnim {}
        }
    }

    // Selection size readout: real pixel values of the live selection, in a
    // well beside the marquee (signal-visual-language §6.3).
    Well {
        id: sizeReadout

        visible: border.visible && root.sw > 0 && root.sh > 0
        x: Math.min(Math.max(border.x + border.width - width, 0), root.width - width)
        y: Math.min(border.y + border.height + Appearance.spacing.small, root.height - height)
        implicitWidth: sizeText.implicitWidth + Appearance.padding.normal * 2
        implicitHeight: sizeText.implicitHeight + Appearance.padding.small * 2

        StyledText {
            id: sizeText

            anchors.centerIn: parent
            mono: true
            text: `${Math.round(root.sw)} × ${Math.round(root.sh)}`
            font.pointSize: Appearance.font.size.small
        }
    }

    // Capture mode pills (Screenshot / OCR / Color Picker) anchored top-center.
    Well {
        id: modeBar

        z: 10
        visible: !root.pressed && !closeAnim.running
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Appearance.padding.large * 2
        implicitWidth: modeCol.implicitWidth + Appearance.padding.normal * 2
        implicitHeight: modeCol.implicitHeight + Appearance.padding.small * 2

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onPressed: mouse => mouse.accepted = true
            onReleased: mouse => mouse.accepted = true
        }

        FocusScope {
            id: modeCol

            anchors.centerIn: parent
            implicitWidth: modeInner.implicitWidth
            implicitHeight: modeInner.implicitHeight

            ColumnLayout {
                id: modeInner

                anchors.fill: parent
                spacing: Appearance.spacing.smaller

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Appearance.spacing.small

                    Repeater {
                        id: modeRepeater

                        model: [
                            { id: "screenshot", label: qsTr("Screenshot"), glyph: "camera", enabled: true },
                            { id: "ocr", label: qsTr("OCR (Copy Text)"), glyph: "typography", enabled: root.ocrAvailable },
                            { id: "color", label: qsTr("Color Picker (HEX)"), glyph: "color-picker", enabled: root.colorAvailable }
                        ]

                        delegate: ToggleButton {
                            required property var modelData

                            toggled: root.captureMode === modelData.id
                            label: modelData.label
                            icon: modelData.glyph
                            accent: "signal"
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.smaller
                            onClicked: root.setCaptureMode(modelData.id)
                        }
                    }
                }

                StyledText {
                    id: statusHintText

                    visible: root.statusHint.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    text: root.statusHint
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: ((root.captureMode === "ocr" && !root.ocrAvailable) || (root.captureMode === "color" && !root.colorAvailable))
                        ? Signal.palette.alert
                        : Signal.palette.inkMuted
                    Accessible.role: Accessible.StatusBar
                    Accessible.description: root.statusHint
                }
            }
        }
    }

    Behavior on opacity {
        Anim {
            duration: Appearance.anim.durations.long
        }
    }

    Behavior on rsx {
        enabled: !root.pressed

        ExAnim {}
    }

    Behavior on rsy {
        enabled: !root.pressed

        ExAnim {}
    }

    Behavior on sw {
        enabled: !root.pressed

        ExAnim {}
    }

    Behavior on sh {
        enabled: !root.pressed

        ExAnim {}
    }

    component ExAnim: Anim {
        duration: Appearance.anim.durations.settle
        easing.bezierCurve: Appearance.anim.curves.settle
    }
}
