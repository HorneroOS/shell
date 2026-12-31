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
Item {
    id: root

    required property PersistentProperties visibilities

    readonly property int padding: 12
    readonly property int spacing: 2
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
    // Header (28) + spacing (2) + rule (1) + spacing (2) + gap (6) + spacing (2)
    readonly property real actionsTopY: root.padding + 28 + root.spacing + 1 + root.spacing + 6 + root.spacing

    width: Math.round(Math.max(240, buttonSize * 3.5))
    implicitWidth: width
    implicitHeight: footerRow.y + footerRow.implicitHeight + root.padding

    function buttonFor(action: string): Item {
        switch (action) {
        case "lock":
            return lockBtn;
        case "suspend":
            return suspend;
        case "logout":
            return logout;
        case "shutdown":
            return shutdown;
        case "hibernate":
            return hibernate;
        case "reboot":
            return reboot;
        default:
            return null;
        }
    }

    function focusRelative(currentAction: string, delta: int, reason: int): void {
        const list = root.visibleActions;
        const n = list.length;
        if (n <= 0)
            return;
        const curIdx = list.indexOf(currentAction);
        const targetIdx = curIdx < 0 ? 0 : ((curIdx + delta) % n + n) % n;
        const item = root.buttonFor(list[targetIdx]);
        if (item)
            item.forceActiveFocus(reason);
    }

    function focusFirstAction(): void {
        const first = root.buttonFor(root.visibleActions[0] ?? "lock");
        if (first)
            first.forceActiveFocus();
    }

    function _needsConfirm(action: string): bool {
        if (!Config.session.confirmDestructiveOnly)
            return true;
        return action !== "lock" && action !== "suspend";
    }

    function _resolveCommand(command: var): var {
        const resolved = [];
        const currentUser = (typeof Quickshell !== "undefined" ? Quickshell.env("USER") : "") ?? "";
        for (let i = 0; i < command.length; i++) {
            const arg = String(command[i]);
            if (arg === "" && i > 0 && String(command[i - 1]) === "terminate-user" && currentUser !== "")
                resolved.push(currentUser);
            else
                resolved.push(arg);
        }
        return resolved;
    }

    // Header: channel eyebrow + the honest context (uptime).
    Item {
        id: headerRow

        x: root.padding
        y: root.padding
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
        x: root.padding
        y: headerRow.y + headerRow.height + root.spacing
        width: root.width - root.padding * 2
        height: 1
        color: Signal.palette.rule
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
        Qt.callLater(root.focusFirstAction);
    }

    Connections {
        target: root.visibilities

        function onSessionChanged(): void {
            if (root.visibilities.session) {
                SysInfo.refreshUptime();
                Qt.callLater(root.focusFirstAction);
            } else {
                root.armedAction = "";
            }
        }
    }

    function runOrArm(action: string, command: var): void {
        const skipConfirm = (typeof Config !== "undefined" && Config.session && Config.session.confirmDestructiveOnly)
            && (action === "lock" || action === "suspend");
        if (!skipConfirm && root.armedAction !== action) {
            root.armedAction = action; // first press arms
            return;
        }
        root.armedAction = "";
        if ("visibilities" in root && root.visibilities)
            root.visibilities.session = false;
        if (typeof root._resolveCommand === "function")
            command = root._resolveCommand(command);
        Quickshell.execDetached(command);
    }

    SessionButton {
        id: lockBtn

        action: "lock"
        label: qsTr("Lock")
        icon: Config.session.icons.lock
        command: Config.session.commands.lock

        KeyNavigation.up: reboot
        KeyNavigation.down: suspend
    }

    SessionButton {
        id: suspend

        action: "suspend"
        label: qsTr("Suspend")
        icon: Config.session.icons.suspend
        command: Config.session.commands.suspend

        KeyNavigation.up: lockBtn
        KeyNavigation.down: logout
    }

    SessionButton {
        id: logout

        action: "logout"
        label: qsTr("Log out")
        icon: Config.session.icons.logout
        command: Config.session.commands.logout

        KeyNavigation.up: suspend
        KeyNavigation.down: shutdown
    }

    SessionButton {
        id: shutdown

        action: "shutdown"
        label: qsTr("Shut down")
        icon: Config.session.icons.shutdown
        command: Config.session.commands.shutdown

        KeyNavigation.up: logout
        KeyNavigation.down: hibernate
    }

    SessionButton {
        id: hibernate

        action: "hibernate"
        label: qsTr("Hibernate")
        icon: Config.session.icons.hibernate
        command: Config.session.commands.hibernate

        KeyNavigation.up: shutdown
        KeyNavigation.down: reboot
    }

    SessionButton {
        id: reboot

        action: "reboot"
        label: qsTr("Restart")
        icon: Config.session.icons.reboot
        command: Config.session.commands.reboot

        KeyNavigation.up: hibernate
        KeyNavigation.down: lockBtn
    }

    // Footer: the hornero dozing beside a quiet hint, in the active voice.
    Row {
        id: footerRow

        x: root.padding
        y: root.actionsTopY + root.visibleActions.length * (root.rowHeight + root.spacing)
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

        required property string action
        required property string label
        required property string icon
        required property list<string> command

        readonly property int orderIndex: root.visibleActions.indexOf(entry.action)
        readonly property bool armed: root.armedAction === entry.action

        visible: orderIndex >= 0
        x: root.padding
        y: root.actionsTopY + Math.max(0, orderIndex) * (root.rowHeight + root.spacing)
        spacing: 0
        focus: true
        activeFocusOnTab: true

        Keys.onUpPressed: {
            root.focusRelative(entry.action, -1, Qt.BacktabFocusReason);
            FocusMode.keyboard = true;
        }
        Keys.onDownPressed: {
            root.focusRelative(entry.action, 1, Qt.TabFocusReason);
            FocusMode.keyboard = true;
        }
        Keys.onEnterPressed: root.runOrArm(entry.action, entry.command)
        Keys.onReturnPressed: root.runOrArm(entry.action, entry.command)
        Keys.onSpacePressed: event => {
            event.accepted = true;
            if (!event.isAutoRepeat)
                root.runOrArm(entry.action, entry.command);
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
                root.focusRelative(entry.action, -1, Qt.BacktabFocusReason);
                FocusMode.keyboard = true;
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Tab) {
                root.focusRelative(entry.action, 1, Qt.TabFocusReason);
                FocusMode.keyboard = true;
                event.accepted = true;
                return;
            }
            if (!Config.session.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J) {
                    root.focusRelative(entry.action, 1, Qt.TabFocusReason);
                    FocusMode.keyboard = true;
                    event.accepted = true;
                } else if (event.key === Qt.Key_K) {
                    root.focusRelative(entry.action, -1, Qt.BacktabFocusReason);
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
            Accessible.onPressAction: root.runOrArm(entry.action, entry.command)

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
                    root.runOrArm(entry.action, entry.command);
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
