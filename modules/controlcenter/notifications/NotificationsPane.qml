pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Session session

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

                RowLayout {
                    spacing: Appearance.spacing.normal

                    PaneHeader {
                        paneId: "notifications"
                    }

                    StyledRect {
                        visible: Notifs.notClosed.length > 0
                        radius: Appearance.rounding.small
                        color: Signal.palette.signal
                        implicitWidth: Math.max(implicitHeight, badgeText.implicitWidth + Appearance.padding.smaller * 2)
                        implicitHeight: badgeText.implicitHeight + Appearance.padding.smaller

                        StyledText {
                            id: badgeText

                            anchors.centerIn: parent
                            text: Notifs.notClosed.length
                            color: Signal.palette.onSignal
                            font.pointSize: Appearance.font.size.smaller
                            font.weight: Appearance.font.weight.strong
                        }
                    }
                }

                // ── Do Not Disturb ───────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Do Not Disturb")

                    ColumnLayout {
                        id: dndCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Do not disturb")
                            checked: Notifs.dnd
                            onToggled: checked => {
                                Notifs.dnd = checked;
                            }
                        }
                    }
                }

                // ── Behavior ─────────────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Behavior")

                    ColumnLayout {
                        id: behaviorCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Auto-expire notifications")
                            checked: Config.notifs.expire
                            onToggled: checked => {
                                Config.notifs.expire = checked;
                                Config.save();
                            }
                        }

                        SliderInput {
                            Layout.fillWidth: true

                            label: qsTr("Expire after")
                            value: Config.notifs.defaultExpireTimeout
                            from: 1000
                            to: 30000
                            stepSize: 500
                            suffix: "ms"
                            validator: IntValidator {
                                bottom: 1000
                                top: 30000
                            }
                            formatValueFunction: val => Math.round(val).toString()
                            parseValueFunction: text => parseInt(text)
                            onValueModified: val => {
                                Config.notifs.defaultExpireTimeout = Math.round(val);
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Timeout line")
                            checked: Config.notifs.timeoutTick
                            onToggled: checked => {
                                Config.notifs.timeoutTick = checked;
                                Config.save();
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("A thin amber line on each popup that runs down with its timeout and stops while you point at the card. Urgent notifications stay until you dismiss them, so they have none.")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                                wrapMode: Text.WordWrap
                            }

                            TextButton {
                                text: qsTr("Reset")
                                type: TextButton.Text
                                visible: !Config.notifs.timeoutTick
                                Accessible.name: qsTr("Reset %1 to default").arg(qsTr("Timeout line"))
                                onClicked: {
                                    Config.notifs.timeoutTick = true;
                                    Config.save();
                                }
                            }
                        }

                        SwitchRow {
                            label: qsTr("Open on click")
                            checked: Config.notifs.actionOnClick
                            onToggled: checked => {
                                Config.notifs.actionOnClick = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Open notifications expanded")
                            checked: Config.notifs.openExpanded
                            onToggled: checked => {
                                Config.notifs.openExpanded = checked;
                                Config.save();
                            }
                        }

                        SizeSlider {
                            target: Config.notifs
                            key: "clearThreshold"
                            label: qsTr("Swipe-to-clear threshold")
                            from: 0.1
                            to: 0.8
                            defaultValue: 0.3
                            stepSize: 0.05
                            decimals: 2
                            suffix: ""
                        }

                        SwitchRow {
                            label: qsTr("Notification centre enabled")
                            checked: Config.sidebar.enabled
                            onToggled: checked => {
                                Config.sidebar.enabled = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Show notification centre on edge hover")
                            checked: Config.sidebar.showOnHover
                            onToggled: checked => {
                                Config.sidebar.showOnHover = checked;
                                Config.save();
                            }
                        }

                        SizeSlider {
                            target: Config.sidebar
                            key: "hoverIntentMs"
                            label: qsTr("Notification centre hover delay")
                            from: 0
                            to: 1000
                            defaultValue: 240
                            stepSize: 20
                            suffix: "ms"
                        }

                        SizeSlider {
                            target: Config.sidebar
                            key: "dragThreshold"
                            label: qsTr("Notification centre drag threshold")
                            from: 10
                            to: 200
                            defaultValue: 80
                            stepSize: 5
                            suffix: "px"
                        }
                    }
                }

                // ── Placement ───────────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Placement")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        ChoiceRow {
                            target: Config.notifs
                            key: "edge"
                            label: qsTr("Popup edge")
                            defaultValue: "top"
                            options: [
                                {
                                    id: "top",
                                    label: qsTr("Top")
                                },
                                {
                                    id: "bottom",
                                    label: qsTr("Bottom")
                                }
                            ]
                        }

                        ChoiceRow {
                            target: Config.notifs
                            key: "align"
                            label: qsTr("Popup position along the edge")
                            defaultValue: "right"
                            options: [
                                {
                                    id: "left",
                                    label: qsTr("Left")
                                },
                                {
                                    id: "center",
                                    label: qsTr("Centre")
                                },
                                {
                                    id: "right",
                                    label: qsTr("Right")
                                }
                            ]
                        }

                        ChoiceRow {
                            target: Config.sidebar
                            key: "edge"
                            label: qsTr("Notification centre edge")
                            defaultValue: "right"
                            options: [
                                {
                                    id: "left",
                                    label: qsTr("Left")
                                },
                                {
                                    id: "right",
                                    label: qsTr("Right")
                                }
                            ]
                        }
                    }
                }

                // ── Sizes ───────────────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Sizes")

                    ColumnLayout {
                        id: sizesCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.notifs.sizes
                            key: "width"
                            label: qsTr("Notification width")
                            from: 280
                            to: 640
                            defaultValue: 400
                            stepSize: 10
                        }

                        SizeSlider {
                            target: Config.notifs.sizes
                            key: "image"
                            label: qsTr("Notification image")
                            from: 24
                            to: 96
                            defaultValue: 41
                            stepSize: 1
                        }

                        SizeSlider {
                            target: Config.notifs.sizes
                            key: "badge"
                            label: qsTr("Notification app badge")
                            from: 12
                            to: 40
                            defaultValue: 20
                            stepSize: 1
                        }

                        SizeSlider {
                            target: Config.sidebar.sizes
                            key: "width"
                            label: qsTr("Notification centre width")
                            from: 320
                            to: 720
                            defaultValue: 430
                            stepSize: 10
                        }

                        SizeSlider {
                            target: Config.notifs
                            key: "groupPreviewNum"
                            label: qsTr("Notifications shown per group")
                            from: 1
                            to: 8
                            defaultValue: 3
                            stepSize: 1
                            suffix: ""
                        }

                        SizeSlider {
                            target: Config.notifs
                            key: "expandThreshold"
                            label: qsTr("Expand long notifications after")
                            from: 5
                            to: 80
                            defaultValue: 20
                            stepSize: 1
                            suffix: "px"
                        }

                        SizeSlider {
                            target: Config.utilities
                            key: "maxToasts"
                            label: qsTr("Toasts on screen at once")
                            from: 1
                            to: 8
                            defaultValue: 4
                            stepSize: 1
                            suffix: ""
                        }

                        SizeSlider {
                            target: Config.utilities.sizes
                            key: "toastWidth"
                            label: qsTr("Toast width")
                            from: 280
                            to: 640
                            defaultValue: 430
                            stepSize: 10
                        }
                    }
                }

                SoundsPanel {}

                // ── Lock screen ────────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Lock screen")

                    ColumnLayout {
                        id: lockCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Hide notifications on lock screen")
                            checked: Config.lock.hideNotifs
                            onToggled: checked => {
                                Config.lock.hideNotifs = checked;
                                Config.save();
                            }
                        }
                    }
                }

                // ── Toast events ─────────────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Toast events")

                    ColumnLayout {
                        id: toastsCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Charging changed")
                            checked: Config.utilities.toasts.chargingChanged
                            onToggled: checked => {
                                Config.utilities.toasts.chargingChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Audio output changed")
                            checked: Config.utilities.toasts.audioOutputChanged
                            onToggled: checked => {
                                Config.utilities.toasts.audioOutputChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Audio input changed")
                            checked: Config.utilities.toasts.audioInputChanged
                            onToggled: checked => {
                                Config.utilities.toasts.audioInputChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Keyboard layout changed")
                            checked: Config.utilities.toasts.kbLayoutChanged
                            onToggled: checked => {
                                Config.utilities.toasts.kbLayoutChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Caps Lock changed")
                            checked: Config.utilities.toasts.capsLockChanged
                            onToggled: checked => {
                                Config.utilities.toasts.capsLockChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Num Lock changed")
                            checked: Config.utilities.toasts.numLockChanged
                            onToggled: checked => {
                                Config.utilities.toasts.numLockChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("VPN changed")
                            checked: Config.utilities.toasts.vpnChanged
                            onToggled: checked => {
                                Config.utilities.toasts.vpnChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Experience mode changed")
                            checked: Config.experience.toasts
                            onToggled: checked => {
                                Config.experience.toasts = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Do not disturb changed")
                            checked: Config.utilities.toasts.dndChanged
                            onToggled: checked => {
                                Config.utilities.toasts.dndChanged = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Now playing")
                            checked: Config.utilities.toasts.nowPlaying
                            onToggled: checked => {
                                Config.utilities.toasts.nowPlaying = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Config loaded")
                            checked: Config.utilities.toasts.configLoaded
                            onToggled: checked => {
                                Config.utilities.toasts.configLoaded = checked;
                                Config.save();
                            }
                        }
                    }
                }

                // ── Recent notifications ──────────────────────────────────────
                ChannelPanel {
                    title: qsTr("Recent notifications")

                    ColumnLayout {
                        id: historyCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        RowLayout {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Recent")
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.medium
                            }

                            TextButton {
                                visible: Notifs.notClosed.length > 0
                                text: qsTr("Clear all")
                                type: TextButton.Tonal
                                onClicked: {
                                    for (const n of Notifs.notClosed)
                                        n.closed = true;
                                }
                            }
                        }

                        StyledText {
                            visible: Notifs.notClosed.length === 0
                            text: qsTr("No pending notifications")
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Repeater {
                            model: Notifs.notClosed.slice(0, 5)

                            StyledRect {
                                id: notifCard

                                required property var modelData

                                Layout.fillWidth: true
                                radius: Appearance.rounding.small
                                color: Signal.layer(Signal.palette.raised, 1)
                                implicitHeight: notifRow.implicitHeight + Appearance.padding.normal * 2

                                RowLayout {
                                    id: notifRow

                                    anchors.fill: parent
                                    anchors.margins: Appearance.padding.normal
                                    spacing: Appearance.spacing.normal

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: notifCard.modelData.summary || notifCard.modelData.appName || ""
                                            font.pointSize: Appearance.font.size.small
                                            font.weight: Appearance.font.weight.strong
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            visible: text !== ""
                                            Layout.fillWidth: true
                                            text: notifCard.modelData.body || ""
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.smaller
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    TextButton {
                                        text: qsTr("Dismiss")
                                        onClicked: notifCard.modelData.closed = true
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
