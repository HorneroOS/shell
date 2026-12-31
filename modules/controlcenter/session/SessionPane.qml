pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.config
import qs.services
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Session: the session menu behavior the shell
// actually honors (Config.session), in one place.
Item {
    id: root

    required property Session session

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
    readonly property int visibleCount: orderedActions.filter(id => !(Config.session.hiddenActions ?? []).includes(id)).length

    function actionLabel(id: string): string {
        switch (id) {
        case "lock":
            return qsTr("Lock");
        case "suspend":
            return qsTr("Suspend");
        case "logout":
            return qsTr("Log out");
        case "shutdown":
            return qsTr("Shut down");
        case "hibernate":
            return qsTr("Hibernate");
        case "reboot":
            return qsTr("Restart");
        default:
            return id;
        }
    }

    function actionIcon(id: string): string {
        return Config.session.icons[id] ?? "power";
    }

    function moveAction(id: string, delta: int): void {
        const list = root.orderedActions.slice();
        const idx = list.indexOf(id);
        const target = idx + delta;
        if (idx < 0 || target < 0 || target >= list.length)
            return;
        const item = list.splice(idx, 1)[0];
        list.splice(target, 0, item);
        Config.session.actionsOrder = list;
        Config.save();
    }

    function setActionVisible(id: string, shown: bool): void {
        const hidden = Array.from(Config.session.hiddenActions ?? []).map(x => String(x));
        const idx = hidden.indexOf(id);
        if (shown) {
            if (idx >= 0)
                hidden.splice(idx, 1);
        } else {
            if (root.visibleCount <= 1)
                return;
            if (idx < 0)
                hidden.push(id);
        }
        Config.session.hiddenActions = hidden;
        Config.save();
    }

    function resetActions(): void {
        Config.session.actionsOrder = root.defaultActions.slice();
        Config.session.hiddenActions = [];
        Config.save();
    }

    anchors.fill: parent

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
                    paneId: "session"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("The power/session menu and how it responds to keyboard and drag.")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                ChannelPanel {
                    title: qsTr("Session menu")

                    ColumnLayout {
                        id: sessionCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Session menu enabled")
                            checked: Config.session.enabled
                            onToggled: checked => {
                                Config.session.enabled = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Vim keybinds in menus")
                            checked: Config.session.vimKeybinds
                            onToggled: checked => {
                                Config.session.vimKeybinds = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Require second press for destructive actions only")
                            checked: Config.session.confirmDestructiveOnly
                            onToggled: checked => {
                                Config.session.confirmDestructiveOnly = checked;
                                Config.save();
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("When enabled, Lock and Suspend run immediately while Shut down, Restart, Log out, and Hibernate still require a second press.")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.WordWrap
                        }

                        ChoiceRow {
                            target: Config.session
                            key: "align"
                            label: qsTr("Vertical alignment on the right edge")
                            defaultValue: "center"
                            options: [
                                {
                                    id: "top",
                                    label: qsTr("Top")
                                },
                                {
                                    id: "center",
                                    label: qsTr("Centre")
                                },
                                {
                                    id: "bottom",
                                    label: qsTr("Bottom")
                                }
                            ]
                        }

                        SizeSlider {
                            target: Config.session.sizes
                            key: "button"
                            label: qsTr("Button size")
                            from: 56
                            to: 128
                            defaultValue: 80
                            stepSize: 4
                        }

                        SliderInput {
                            Layout.fillWidth: true

                            label: qsTr("Drag threshold")
                            value: Config.session.dragThreshold
                            from: 5
                            to: 100
                            stepSize: 1
                            suffix: "px"
                            validator: IntValidator {
                                bottom: 5
                                top: 100
                            }
                            formatValueFunction: val => `${Math.round(val)} px`
                            parseValueFunction: text => parseInt(text)
                            onValueModified: newValue => {
                                Config.session.dragThreshold = Math.round(newValue);
                                Config.save();
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Session actions")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        RowLayout {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Reorder or hide power actions. At least one action always stays visible.")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                wrapMode: Text.WordWrap
                            }

                            TextButton {
                                text: qsTr("Reset")
                                type: TextButton.Text
                                visible: (Config.session.hiddenActions?.length ?? 0) > 0
                                    || JSON.stringify(root.orderedActions) !== JSON.stringify(root.defaultActions)
                                Accessible.name: qsTr("Reset session actions to default order and visibility")
                                onClicked: root.resetActions()
                            }
                        }

                        Repeater {
                            model: root.orderedActions

                            StyledRect {
                                id: actionRow

                                required property string modelData
                                required property int index

                                readonly property bool isHidden: (Config.session.hiddenActions ?? []).includes(modelData)

                                Layout.fillWidth: true
                                implicitHeight: actionRowLayout.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken

                                RowLayout {
                                    id: actionRowLayout

                                    anchors.fill: parent
                                    anchors.leftMargin: Appearance.padding.normal
                                    anchors.rightMargin: Appearance.padding.small
                                    spacing: Appearance.spacing.small

                                    Glyph {
                                        name: root.actionIcon(actionRow.modelData)
                                        color: actionRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.pointSize: Appearance.font.size.normal
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.actionLabel(actionRow.modelData)
                                        color: actionRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.strikeout: actionRow.isHidden
                                    }

                                    IconButton {
                                        icon: "arrow-up"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 up").arg(root.actionLabel(actionRow.modelData))
                                        disabled: actionRow.index <= 0
                                        onClicked: root.moveAction(actionRow.modelData, -1)
                                    }

                                    IconButton {
                                        icon: "arrow-down"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 down").arg(root.actionLabel(actionRow.modelData))
                                        disabled: actionRow.index >= root.orderedActions.length - 1
                                        onClicked: root.moveAction(actionRow.modelData, 1)
                                    }

                                    StyledSwitch {
                                        checked: !actionRow.isHidden
                                        enabled: actionRow.isHidden || root.visibleCount > 1
                                        Accessible.name: qsTr("Show %1 action").arg(root.actionLabel(actionRow.modelData))
                                        onToggled: root.setActionVisible(actionRow.modelData, checked)
                                    }
                                }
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
