pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.config
import qs.services
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Windows (shell#235): window geometry (gaps,
// border, rounding), focus follow-mouse, and user float/pin rules
// through `horneroctl hypr windows` (its own bounded, confirmed
// writer; subset sets keep the untouched values). Rules live in the
// user window-rules overlay and apply on Hyprland reload/restart.
// This pane never hand-edits compositor config, and Niri window
// behaviour is not faked here.
Item {
    id: root

    required property Session session

    readonly property bool hyprlandTuningSupported: Compositor.supports("hyprlandTuning")
    readonly property int paneIndex: PaneRegistry.getIndexByLabel("windows")
    readonly property bool isActivePane: root.session.activeIndex === root.paneIndex

    anchors.fill: parent

    property int gapsIn: 5
    property int gapsOut: 20
    property int borderSize: 2
    property int rounding: 10
    property int followMouse: 1
    property bool blurEnabled: true
    property bool shadowEnabled: true
    property real inactiveOpacity: 1.0
    property var _pendingFlags: ({})
    property bool _pendingRestore: false
    property string statusText: hyprlandTuningSupported ? qsTr("Reading window geometry…") : (Compositor.isNiri ? qsTr("Window layout is managed by your session settings.") : qsTr("Window tuning is unavailable on this session."))
    property string actionText: ""
    property var rules: []
    property string ruleMatch: "class"
    property string rulePattern: ""
    property string ruleEffect: "float"
    property string rulesText: ""

    function ruleName(line: string): string {
        const i = line.indexOf(":");
        return i > 0 ? line.slice(0, i) : "";
    }

    function refreshRules(): void {
        if (!root.hyprlandTuningSupported) {
            root.rules = [];
            return;
        }
        rulesProc.out = "";
        rulesProc.command = ["horneroctl", "hypr", "windows", "rules", "list", "--json"];
        rulesProc.running = true;
    }

    function addRule(): void {
        if (!root.hyprlandTuningSupported)
            return;
        if (root.rulePattern.trim() === "")
            return;
        root.rulesText = qsTr("Adding…");
        ruleActionProc.out = "";
        ruleActionProc.command = ["horneroctl", "hypr", "windows", "rules", "add", "--match", root.ruleMatch, "--pattern", root.rulePattern, "--effect", root.ruleEffect, "--yes", "--json"];
        ruleActionProc.running = true;
    }

    function removeRule(name: string): void {
        if (!root.hyprlandTuningSupported)
            return;
        if (name === "")
            return;
        root.rulesText = qsTr("Removing…");
        ruleActionProc.out = "";
        ruleActionProc.command = ["horneroctl", "hypr", "windows", "rules", "remove", "--name", name, "--yes", "--json"];
        ruleActionProc.running = true;
    }

    function refresh(): void {
        if (!root.hyprlandTuningSupported) {
            root.statusText = Compositor.isNiri
                ? qsTr("Window layout is managed by your session settings.")
                : qsTr("Window tuning is unavailable on this session.");
            root.rules = [];
            return;
        }
        statusProc.out = "";
        statusProc.command = ["horneroctl", "hypr", "windows", "status", "--json"];
        statusProc.running = true;
        root.refreshRules();
    }

    function _parseBool(val: var, fallback: bool): bool {
        if (val === undefined || val === null || val === "")
            return fallback;
        if (typeof val === "boolean")
            return val;
        const s = String(val).trim().toLowerCase();
        if (s === "true" || s === "1" || s === "on" || s === "yes")
            return true;
        if (s === "false" || s === "0" || s === "off" || s === "no")
            return false;
        return fallback;
    }

    function apply(flag: string, value: var): void {
        if (!root.hyprlandTuningSupported)
            return;
        const next = Object.assign({}, root._pendingFlags);
        next[flag] = String(value);
        root._pendingFlags = next;
        root._pendingRestore = false;
        root.actionText = qsTr("Applying…");
        root._drainSetQueue();
    }

    function restoreSaved(): void {
        if (!root.hyprlandTuningSupported)
            return;
        root._pendingFlags = ({});
        root._pendingRestore = true;
        root.actionText = qsTr("Restoring…");
        root._drainSetQueue();
    }

    function _drainSetQueue(): void {
        if (setProc.running)
            return;
        if (root._pendingRestore) {
            root._pendingRestore = false;
            setProc.out = "";
            setProc.command = ["horneroctl", "hypr", "windows", "restore", "--yes", "--json"];
            setProc.running = true;
            return;
        }
        const keys = Object.keys(root._pendingFlags);
        if (keys.length === 0)
            return;
        const args = ["horneroctl", "hypr", "windows", "set", "--yes", "--json"];
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            args.push(k, String(root._pendingFlags[k]));
        }
        root._pendingFlags = ({});
        setProc.out = "";
        setProc.command = args;
        setProc.running = true;
    }

    function probeIfActive(): void {
        if (root.isActivePane && root.visible)
            root.refresh();
    }

    Component.onCompleted: root.probeIfActive()
    onVisibleChanged: root.probeIfActive()

    Connections {
        target: root.session

        function onActiveIndexChanged(): void {
            root.probeIfActive();
        }
    }

    Timer {
        id: personalityRefreshTimer

        interval: 350
        repeat: false
        onTriggered: {
            if (root.isActivePane && root.visible)
                root.refresh();
        }
    }

    Connections {
        target: Config.appearance

        function onPersonalityChanged(): void {
            if (root.isActivePane)
                personalityRefreshTimer.restart();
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
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(statusProc.out.trim());
                const d = payload.data ?? {};
                root.gapsIn = parseInt(d.gaps_in ?? "5");
                root.gapsOut = parseInt(d.gaps_out ?? "20");
                root.borderSize = parseInt(d.border_size ?? "2");
                root.rounding = parseInt(d.rounding ?? "10");
                root.followMouse = parseInt(d.follow_mouse ?? "1");
                root.blurEnabled = root._parseBool(d.blur !== undefined ? d.blur : d.blur_enabled, root.blurEnabled);
                root.shadowEnabled = root._parseBool(d.shadow !== undefined ? d.shadow : d.shadow_enabled, root.shadowEnabled);
                const parsedOp = parseFloat(d.inactive_opacity !== undefined ? String(d.inactive_opacity) : "");
                if (!isNaN(parsedOp))
                    root.inactiveOpacity = Math.max(0.3, Math.min(1.0, parsedOp));
                root.statusText = payload.ok ? qsTr("Connected to your desktop window manager") : payload.message.toString();
            } catch (e) {
                root.statusText = qsTr("Window settings are unavailable on this system.");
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
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(setProc.out.trim());
                root.actionText = payload.message ? payload.message.toString() : "";
            } catch (e) {
                root.actionText = qsTr("Could not update window settings.");
            }
            if (root._pendingRestore || Object.keys(root._pendingFlags).length > 0)
                root._drainSetQueue();
            else
                root.refresh();
        }
    }

    Process {
        id: rulesProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                rulesProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(rulesProc.out.trim());
                const msg = (payload.message ?? "").toString();
                root.rules = payload.ok && !msg.startsWith("No user window rules") ? msg.split("\n").filter(l => l.trim() !== "") : [];
            } catch (e) {
                root.rules = [];
            }
        }
    }

    Process {
        id: ruleActionProc

        property string out: ""

        stdout: SplitParser {
            onRead: data => {
                ruleActionProc.out += data;
            }
        }
        onExited: (exitCode, exitStatus) => {
            try {
                const payload = JSON.parse(ruleActionProc.out.trim());
                root.rulesText = payload.message ? payload.message.toString() : "";
                if (payload.ok)
                    root.rulePattern = "";
            } catch (e) {
                root.rulesText = qsTr("Could not update window rules.");
            }
            root.refreshRules();
        }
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
                    paneId: "windows"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.statusText
                    font.pointSize: Appearance.font.size.smaller
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                ChannelPanel {
                    visible: !root.hyprlandTuningSupported
                    title: qsTr("Compositor")
                    readoutAvailable: Compositor.isNiri
                    readout: Compositor.isNiri ? "Niri" : ""

                    SettingRow {
                        label: qsTr("Unavailable on this session")
                        description: qsTr("Window spacing, focus, and rules use session features that are inactive here.")
                    }
                }

                ChannelPanel {
                    visible: root.hyprlandTuningSupported
                    title: qsTr("Window spacing & borders")

                    ColumnLayout {
                        id: geoCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.normal

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Inner gaps")
                            value: root.gapsIn
                            from: 0
                            to: 100
                            stepSize: 1
                            suffix: "px"
                            validator: IntValidator {
                                bottom: 0
                                top: 100
                            }
                            onValueModified: newValue => root.apply("--gaps-in", Math.round(newValue))
                        }

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Outer gaps")
                            value: root.gapsOut
                            from: 0
                            to: 200
                            stepSize: 1
                            suffix: "px"
                            validator: IntValidator {
                                bottom: 0
                                top: 200
                            }
                            onValueModified: newValue => root.apply("--gaps-out", Math.round(newValue))
                        }

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Border size")
                            value: root.borderSize
                            from: 0
                            to: 20
                            stepSize: 1
                            suffix: "px"
                            validator: IntValidator {
                                bottom: 0
                                top: 20
                            }
                            onValueModified: newValue => root.apply("--border-size", Math.round(newValue))
                        }

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Corner rounding")
                            value: root.rounding
                            from: 0
                            to: 60
                            stepSize: 1
                            suffix: "px"
                            validator: IntValidator {
                                bottom: 0
                                top: 60
                            }
                            onValueModified: newValue => root.apply("--rounding", Math.round(newValue))
                        }

                        RowLayout {
                            spacing: Appearance.spacing.small

                            TextButton {
                                text: qsTr("Restore saved")
                                type: TextButton.Tonal
                                onClicked: root.restoreSaved()
                            }

                            TextButton {
                                text: qsTr("Refresh")
                                type: TextButton.Tonal
                                onClicked: root.refresh()
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.actionText !== ""
                            text: root.actionText
                            font.pointSize: Appearance.font.size.smaller
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
                        }

                    }
                }

                ChannelPanel {
                    visible: root.hyprlandTuningSupported
                    title: qsTr("Window surface & effects")

                    ColumnLayout {
                        id: surfaceCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.normal

                        SwitchRow {
                            label: qsTr("Window blur")
                            checked: root.blurEnabled
                            onToggled: checked => {
                                root.blurEnabled = checked;
                                root.apply("--blur", checked ? "true" : "false");
                            }
                        }

                        SwitchRow {
                            label: qsTr("Window shadow")
                            checked: root.shadowEnabled
                            onToggled: checked => {
                                root.shadowEnabled = checked;
                                root.apply("--shadow", checked ? "true" : "false");
                            }
                        }

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Inactive window opacity")
                            value: root.inactiveOpacity
                            from: 0.3
                            to: 1.0
                            stepSize: 0.05
                            decimals: 2
                            parseValueFunction: text => parseFloat(text)
                            validator: DoubleValidator {
                                bottom: 0.3
                                top: 1.0
                            }
                            onValueModified: newValue => {
                                const clamped = Math.max(0.3, Math.min(1.0, Math.round(newValue * 100) / 100));
                                root.inactiveOpacity = clamped;
                                root.apply("--inactive-opacity", clamped.toFixed(2));
                            }
                        }
                    }
                }

                ChannelPanel {
                    visible: root.hyprlandTuningSupported
                    title: qsTr("Focus", "window focus")

                    ColumnLayout {
                        id: focusCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SliderInput {
                            Layout.fillWidth: true
                            label: qsTr("Focus follows mouse (0 off, 1 loose, 2 strict)")
                            value: root.followMouse
                            from: 0
                            to: 2
                            stepSize: 1
                            validator: IntValidator {
                                bottom: 0
                                top: 2
                            }
                            onValueModified: newValue => root.apply("--follow-mouse", Math.round(newValue))
                        }

                    }
                }

                AdvancedDisclosure {
                    visible: root.hyprlandTuningSupported
                    title: qsTr("Advanced window rules")
                    summary: qsTr("Automatic float and pin rules matched by app class or window title")
                    session: root.session
                    sectionId: "window-rules"

                    ChannelPanel {
                        visible: root.hyprlandTuningSupported
                        title: qsTr("Window rules (float / pin)")

                        ColumnLayout {
                            id: rulesCol

                            Layout.fillWidth: true
                            Layout.margins: Appearance.padding.large
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.rules

                                delegate: RowLayout {
                                    required property string modelData

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modelData
                                        font.family: Appearance.font.family.mono
                                        font.pointSize: Appearance.font.size.smaller
                                        color: Signal.palette.ink
                                        wrapMode: Text.Wrap
                                    }

                                    TextButton {
                                        text: qsTr("Remove")
                                        type: TextButton.Tonal
                                        onClicked: root.removeRule(root.ruleName(modelData))
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: root.rules.length === 0
                                text: qsTr("No user window rules.")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                TextButton {
                                    text: root.ruleMatch === "class" ? qsTr("Match: class") : qsTr("Match: title")
                                    type: TextButton.Tonal
                                    onClicked: root.ruleMatch = root.ruleMatch === "class" ? "title" : "class"
                                }

                                StyledTextField {
                                    Layout.fillWidth: true
                                    placeholderText: qsTr("kitty or ^kitty$")
                                    text: root.rulePattern
                                    onTextChanged: root.rulePattern = text
                                    onAccepted: root.addRule()
                                }

                                TextButton {
                                    text: root.ruleEffect === "float" ? qsTr("Effect: float") : qsTr("Effect: pin")
                                    type: TextButton.Tonal
                                    onClicked: root.ruleEffect = root.ruleEffect === "float" ? "pin" : "float"
                                }

                                TextButton {
                                    text: qsTr("Add rule")
                                    type: TextButton.Filled
                                    enabled: root.rulePattern.trim() !== ""
                                    onClicked: root.addRule()
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                visible: root.rulesText !== ""
                                text: root.rulesText
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                                wrapMode: Text.Wrap
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Rules are stored in your window-rules overlay and take effect on Hyprland config reload (Super+Shift+R) or restart; already-open windows are unaffected. Geometry and focus apply live and are restored at login.")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                                wrapMode: Text.Wrap
                            }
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
