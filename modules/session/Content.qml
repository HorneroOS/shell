pragma ComponentBehavior: Bound

import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.services
import qs.config
import qs.utils
import qs.modules.instruments as Instruments
import Quickshell
import QtQuick

// Session menu: one armed action per button — first press arms (with a
// confirm label), second press runs. Mirrors the control-center
// PowerTile pattern so destructive actions never fire on a stray key.
Column {
    id: root

    required property PersistentProperties visibilities

    readonly property int buttonSize: Math.max(56, Math.min(128, Config.session.sizes.button))
    readonly property int rowHeight: Math.round(Math.max(36, buttonSize * 0.55))
    readonly property var defaultActions: ["lock", "suspend", "logout", "shutdown", "hibernate", "reboot"]
    readonly property var orderedActions: {
        const order = Config.session.actionsOrder ?? [];
        const out = [];
        for (let i = 0; i < order.length; i++) {
            const id = String(order[i]);
            if (defaultActions.includes(id) && !out.includes(id))
                out.push(id);
        }
        for (let j = 0; j < defaultActions.length; j++) {
            if (!out.includes(defaultActions[j]))
                out.push(defaultActions[j]);
        }
        return out;
    }
    readonly property var visibleActions: {
        const hidden = Config.session.hiddenActions ?? [];
        const filtered = orderedActions.filter(id => !hidden.includes(id));
        return filtered.length > 0 ? filtered : [orderedActions[0] ?? "lock"];
    }

    padding: 12
    spacing: 2
    width: Math.round(Math.max(240, buttonSize * 3.5))

    function actionMeta(action: string): var {
        switch (action) {
        case "lock":
            return { label: qsTr("Lock"), icon: Config.session.icons.lock, command: Config.session.commands.lock, destructive: false };
        case "suspend":
            return { label: qsTr("Suspend"), icon: Config.session.icons.suspend, command: Config.session.commands.suspend, destructive: false };
        case "logout":
            return { label: qsTr("Log out"), icon: Config.session.icons.logout, command: Config.session.commands.logout, destructive: true };
        case "shutdown":
            return { label: qsTr("Shut down"), icon: Config.session.icons.shutdown, command: Config.session.commands.shutdown, destructive: true };
        case "hibernate":
            return { label: qsTr("Hibernate"), icon: Config.session.icons.hibernate, command: Config.session.commands.hibernate, destructive: true };
        case "reboot":
            return { label: qsTr("Restart"), icon: Config.session.icons.reboot, command: Config.session.commands.reboot, destructive: true };
        default:
            return { label: action, icon: "power", command: [], destructive: true };
        }
    }

    function focusActionAt(idx: int, reason: int): void {
        const n = actionRepeater.count;
        if (n <= 0)
            return;
        const wrapped = ((idx % n) + n) % n;
        const item = actionRepeater.itemAt(wrapped);
        if (item)
            item.forceActiveFocus(reason);
    }

    // Header: channel eyebrow + the honest context (uptime).
    Item {
        width: root.width - root.padding * 2
        height: 28

        Instruments.Eyebrow {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            label: root.title
            color: Signal.palette.ink
        }

        Instruments.Eyebrow {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            visible: SysInfo.uptime !== ""
            label: root.uptimeLabel
        }
    }

    Rectangle {
        width: root.width - root.padding * 2
        height: 1
        color: Signal.palette.rule
    }

    Item {
        width: 1
        height: 6
    }

    // Two-step confirm for armed actions: first press arms, second press
    // runs. When Config.session.confirmDestructiveOnly is enabled, non-destructive
    // actions (Lock, Suspend) run immediately. Focus loss or Escape resets.
    property string armedAction: ""
    readonly property string title: qsTr("Session")
    // "2 hours, 17 minutes" -> "2h 17m": the header stays one short line.
    readonly property string uptimeLabel: qsTr("up %1").arg(SysInfo.uptime.replace(/ days?/, "d").replace(/ hours?/, "h").replace(/ minutes?/, "m").replace(/,/g, ""))

    Component.onCompleted: {
        SysInfo.refreshUptime();
        Qt.callLater(() => root.focusActionAt(0, Qt.OtherFocusReason));
    }

    Connections {
        target: root.visibilities

        function onSessionChanged(): void {
            if (root.visibilities.session) {
                SysInfo.refreshUptime();
                Qt.callLater(() => root.focusActionAt(0, Qt.OtherFocusReason));
            } else {
                root.armedAction = "";
            }
        }
    }

    function runOrArm(action: string, command: var, destructive: bool): void {
        const needsConfirm = !Config.session.confirmDestructiveOnly || destructive;
        if (needsConfirm && root.armedAction !== action) {
            root.armedAction = action; // first press arms
            return;
        }
        root.armedAction = "";
        root.visibilities.session = false;
        const resolved = [];
        const currentUser = Quickshell.env("USER") ?? "";
        for (let i = 0; i < command.length; i++) {
            const arg = String(command[i]);
            if (arg === "" && i > 0 && String(command[i - 1]) === "terminate-user" && currentUser !== "")
                resolved.push(currentUser);
            else
                resolved.push(arg);
        }
        Quickshell.execDetached(resolved);
    }

    Repeater {
        id: actionRepeater

        model: root.visibleActions

        SessionButton {
            required property string modelData
            required property int index

            readonly property var meta: root.actionMeta(modelData)

            actionIndex: index
            action: modelData
            label: meta.label
            icon: meta.icon
            command: meta.command
            destructive: meta.destructive
        }
    }

    // Footer: the hornero dozing beside a quiet hint, in the active voice.
    Row {
        topPadding: 8
        leftPadding: 4
        spacing: Appearance.spacing.smaller

        HorneroSprite {
            anchors.verticalCenter: parent.verticalCenter
            pixel: 2
            pose: "sleep"
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: Microcopy.line("session.hint")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }
    }

    component SessionButton: Column {
        id: entry

        required property int actionIndex
        required property string action
        required property string label
        required property string icon
        required property list<string> command
        property bool destructive: true

        readonly property bool armed: root.armedAction === entry.action

        spacing: 0
        focus: true
        activeFocusOnTab: true

        Keys.onUpPressed: {
            root.focusActionAt(entry.actionIndex - 1, Qt.BacktabFocusReason);
            FocusMode.keyboard = true;
        }
        Keys.onDownPressed: {
            root.focusActionAt(entry.actionIndex + 1, Qt.TabFocusReason);
            FocusMode.keyboard = true;
        }
        Keys.onEnterPressed: root.runOrArm(entry.action, entry.command, entry.destructive)
        Keys.onReturnPressed: root.runOrArm(entry.action, entry.command, entry.destructive)
        Keys.onSpacePressed: event => {
            event.accepted = true;
            if (!event.isAutoRepeat)
                root.runOrArm(entry.action, entry.command, entry.destructive);
        }
        Keys.onEscapePressed: event => {
            if (root.armedAction.length > 0) {
                root.armedAction = ""; // first Escape disarms
                event.accepted = true;
            } else {
                root.visibilities.session = false;
            }
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                root.focusActionAt(entry.actionIndex - 1, Qt.BacktabFocusReason);
                FocusMode.keyboard = true;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Tab) {
                root.focusActionAt(entry.actionIndex + 1, Qt.TabFocusReason);
                FocusMode.keyboard = true;
                event.accepted = true;
                return;
            }
            if (!Config.session.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J) {
                    root.focusActionAt(entry.actionIndex + 1, Qt.TabFocusReason);
                    FocusMode.keyboard = true;
                    event.accepted = true;
                } else if (event.key === Qt.Key_K) {
                    root.focusActionAt(entry.actionIndex - 1, Qt.BacktabFocusReason);
                    FocusMode.keyboard = true;
                    event.accepted = true;
                }
            }
        }

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(rowStateLayer.pressed);
            else if (root.armedAction === entry.action)
                root.armedAction = "";
        }

        // Instrument row: glyph cell, label, mono key cue. Focus shows the
        // on-air bar + `raised` fill; armed turns the row `alertWell` and
        // asks for the second press in words, not only colour.
        StyledRect {
            id: button

            width: root.width - root.padding * 2
            implicitHeight: root.rowHeight

            radius: Appearance.rounding.small
            color: entry.armed ? Signal.palette.alertWell : entry.activeFocus ? Signal.palette.raised : "transparent"

            Accessible.role: Accessible.Button
            Accessible.name: entry.armed ? qsTr("Confirm %1").arg(entry.label) : entry.label
            Accessible.onPressAction: root.runOrArm(entry.action, entry.command, entry.destructive)

            StateLayer {
                id: rowStateLayer

                radius: parent.radius
                color: entry.armed ? Signal.palette.onAlertWell : Signal.palette.ink

                onPressedChanged: {
                    if (pressed) {
                        FocusMode.reportPointer();
                        entry.forceActiveFocus(Qt.MouseFocusReason);
                    }
                }

                function onClicked(): void {
                    entry.forceActiveFocus(Qt.MouseFocusReason);
                    FocusMode.reportPointer();
                    root.runOrArm(entry.action, entry.command, entry.destructive);
                }
            }

            FocusRing {
                radius: button.radius + 2
                visible: entry.visible && entry.activeFocus && FocusMode.keyboard && entry.enabled
            }

            Rectangle {
                visible: entry.activeFocus || entry.armed
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 6
                anchors.bottomMargin: 6
                width: 2
                color: entry.armed ? Signal.palette.alert : Signal.palette.signal
            }

            Glyph {
                id: glyph

                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter

                name: entry.icon
                color: entry.armed ? Signal.palette.onAlertWell : entry.activeFocus ? Signal.palette.ink : Signal.palette.inkMuted
                size: Appearance.font.size.large
            }

            StyledText {
                anchors.left: glyph.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: entry.armed ? qsTr("Confirm %1").arg(entry.label.toLowerCase()) : entry.label
                color: entry.armed ? Signal.palette.onAlertWell : Signal.palette.ink
                font.pointSize: Appearance.font.size.normal
                font.weight: entry.activeFocus || entry.armed ? Font.Medium : Font.Normal
            }

            StyledText {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                visible: entry.activeFocus || entry.armed
                mono: true
                text: entry.armed ? qsTr("⏎ again") : "⏎"
                color: entry.armed ? Signal.palette.onAlertWell : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                Accessible.ignored: true
            }
        }
    }
}
