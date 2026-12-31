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

// Control Center › Lock screen: multi-layout composer, visual widgets,
// notification privacy, fingerprint unlock, and idle behaviour, bound
// directly to the shell config the lock surface actually reads.
Item {
    id: root

    required property Session session

    readonly property var layoutPresets: [
        {
            id: "signal-classic",
            label: qsTr("Signal Classic"),
            summary: qsTr("Centered clock & unlock card")
        },
        {
            id: "editorial-left",
            label: qsTr("Editorial Left"),
            summary: qsTr("Left display clock & divider")
        },
        {
            id: "minimal-center",
            label: qsTr("Minimal Center"),
            summary: qsTr("Clean clock & compact pill")
        },
        {
            id: "cinema-bottom",
            label: qsTr("Cinema Bottom"),
            summary: qsTr("Open stage, bottom anchors")
        },
        {
            id: "split-studio",
            label: qsTr("Split Studio"),
            summary: qsTr("Left telemetry rail & stage")
        }
    ]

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
                    paneId: "lockscreen"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("How HorneroOS looks and behaves while locked. Changes apply to the next lock.")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                ChannelPanel {
                    title: qsTr("Layout composer")
                    readout: {
                        const cur = Config.lock.layout || "signal-classic";
                        const found = root.layoutPresets.find(p => p.id === cur);
                        return found ? found.label : cur;
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.normal

                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.layoutPresets

                                StyledRect {
                                    id: presetCard

                                    required property var modelData
                                    readonly property bool selected: (Config.lock.layout || "signal-classic") === modelData.id

                                    width: Math.max(148, Math.min(184, (parent.width - Appearance.spacing.small * 2) / 3))
                                    implicitHeight: cardCol.implicitHeight + Appearance.padding.normal * 2
                                    radius: Appearance.rounding.small
                                    color: selected ? Signal.palette.signalWell : Signal.palette.sunken
                                    border.width: selected ? 2 : 1
                                    border.color: selected ? Signal.palette.signal : Signal.palette.rule

                                    Interactive {
                                        radius: parent.radius
                                        color: Signal.palette.ink
                                        Accessible.role: Accessible.Button
                                        Accessible.checked: presetCard.selected
                                        Accessible.name: qsTr("Lock layout: %1. %2").arg(presetCard.modelData.label).arg(presetCard.modelData.summary)
                                        onClicked: {
                                            Config.lock.layout = presetCard.modelData.id;
                                            Config.save();
                                        }
                                    }

                                    ColumnLayout {
                                        id: cardCol

                                        anchors.fill: parent
                                        anchors.margins: Appearance.padding.normal
                                        spacing: Appearance.spacing.small

                                        // Miniature live layout schematic preview
                                        StyledRect {
                                            id: previewScreen

                                            readonly property string layoutId: presetCard.modelData.id
                                            readonly property color clockTone: Signal.palette.ink
                                            readonly property color accentTone: Signal.palette.signal
                                            readonly property color cardTone: Signal.palette.lifted
                                            readonly property color mutedTone: Signal.palette.inkMuted

                                            Layout.fillWidth: true
                                            implicitHeight: 68
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.ground
                                            border.width: 1
                                            border.color: Signal.palette.rule
                                            clip: true

                                            // signal-classic schematic
                                            Item {
                                                anchors.fill: parent
                                                visible: previewScreen.layoutId === "signal-classic"

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 3

                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 28
                                                        height: 8
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.clockTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 12
                                                        height: 2
                                                        color: previewScreen.accentTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 44
                                                        height: 14
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.cardTone
                                                        border.width: 1
                                                        border.color: Signal.palette.rule
                                                    }
                                                }
                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 5
                                                    width: 18
                                                    height: 8
                                                    radius: Appearance.rounding.small
                                                    color: previewScreen.mutedTone
                                                    opacity: 0.45
                                                }
                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 5
                                                    width: 18
                                                    height: 8
                                                    radius: Appearance.rounding.small
                                                    color: previewScreen.mutedTone
                                                    opacity: 0.45
                                                }
                                            }

                                            // editorial-left schematic
                                            Item {
                                                anchors.fill: parent
                                                visible: previewScreen.layoutId === "editorial-left"

                                                Column {
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.leftMargin: 8
                                                    spacing: 3

                                                    Rectangle {
                                                        width: 32
                                                        height: 9
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.clockTone
                                                    }
                                                    Rectangle {
                                                        width: 14
                                                        height: 2
                                                        color: previewScreen.accentTone
                                                    }
                                                    Rectangle {
                                                        width: 26
                                                        height: 3
                                                        color: previewScreen.mutedTone
                                                        opacity: 0.7
                                                    }
                                                }
                                                Rectangle {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 1
                                                    height: 34
                                                    color: previewScreen.accentTone
                                                    opacity: 0.7
                                                }
                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.rightMargin: 8
                                                    width: 38
                                                    height: 16
                                                    radius: Appearance.rounding.small
                                                    color: previewScreen.cardTone
                                                    border.width: 1
                                                    border.color: Signal.palette.rule
                                                }
                                            }

                                            // minimal-center schematic
                                            Item {
                                                anchors.fill: parent
                                                visible: previewScreen.layoutId === "minimal-center"

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 4

                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 32
                                                        height: 10
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.clockTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 10
                                                        height: 2
                                                        color: previewScreen.accentTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 38
                                                        height: 10
                                                        radius: Appearance.rounding.full
                                                        color: previewScreen.cardTone
                                                        border.width: 1
                                                        border.color: Signal.palette.rule
                                                    }
                                                }
                                            }

                                            // cinema-bottom schematic
                                            Item {
                                                anchors.fill: parent
                                                visible: previewScreen.layoutId === "cinema-bottom"

                                                Column {
                                                    anchors.left: parent.left
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 6
                                                    spacing: 2

                                                    Rectangle {
                                                        width: 28
                                                        height: 8
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.clockTone
                                                    }
                                                    Rectangle {
                                                        width: 12
                                                        height: 2
                                                        color: previewScreen.accentTone
                                                    }
                                                }
                                                Rectangle {
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 6
                                                    width: 38
                                                    height: 14
                                                    radius: Appearance.rounding.small
                                                    color: previewScreen.cardTone
                                                    border.width: 1
                                                    border.color: Signal.palette.rule
                                                }
                                            }

                                            // split-studio schematic
                                            Item {
                                                anchors.fill: parent
                                                visible: previewScreen.layoutId === "split-studio"

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 5
                                                    width: 26
                                                    radius: Appearance.rounding.small
                                                    color: previewScreen.cardTone
                                                    border.width: 1
                                                    border.color: Signal.palette.rule
                                                }
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: 12
                                                    spacing: 3

                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 26
                                                        height: 8
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.clockTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 12
                                                        height: 2
                                                        color: previewScreen.accentTone
                                                    }
                                                    Rectangle {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        width: 36
                                                        height: 12
                                                        radius: Appearance.rounding.small
                                                        color: previewScreen.cardTone
                                                        border.width: 1
                                                        border.color: Signal.palette.rule
                                                    }
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: presetCard.modelData.label
                                            color: presetCard.selected ? Signal.palette.signal : Signal.palette.ink
                                            font.pointSize: Appearance.font.size.small
                                            font.weight: Appearance.font.weight.medium
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: presetCard.modelData.summary
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.smaller
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Appearance & widgets")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.lock
                            key: "clockScale"
                            label: qsTr("Clock scale")
                            from: 0.75
                            to: 1.5
                            defaultValue: 1.0
                            stepSize: 0.05
                            decimals: 2
                            suffix: "×"
                        }

                        SizeSlider {
                            target: Config.lock
                            key: "scrimOpacity"
                            label: qsTr("Background scrim opacity")
                            from: 0.0
                            to: 0.85
                            defaultValue: 0.45
                            stepSize: 0.05
                            decimals: 2
                            suffix: ""
                        }

                        SwitchRow {
                            label: qsTr("Blur lock screen wallpaper")
                            checked: Config.lock.blurWallpaper
                            onToggled: checked => {
                                Config.lock.blurWallpaper = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Show media controls")
                            checked: Config.lock.showMediaCard
                            onToggled: checked => {
                                Config.lock.showMediaCard = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Show weather")
                            checked: Config.lock.showWeather
                            onToggled: checked => {
                                Config.lock.showWeather = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Show system status badges")
                            checked: Config.lock.showSystemBadges
                            onToggled: checked => {
                                Config.lock.showSystemBadges = checked;
                                Config.save();
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Privacy & unlock")

                    ColumnLayout {
                        id: lockCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Hide notifications while locked")
                            checked: Config.lock.hideNotifs
                            onToggled: checked => {
                                Config.lock.hideNotifs = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Fingerprint unlock")
                            checked: Config.lock.enableFprint
                            onToggled: checked => {
                                Config.lock.enableFprint = checked;
                                Config.save();
                            }
                        }

                        SliderInput {
                            Layout.fillWidth: true

                            label: qsTr("Fingerprint attempts")
                            value: Config.lock.maxFprintTries
                            from: 1
                            to: 10
                            stepSize: 1
                            validator: IntValidator {
                                bottom: 1
                                top: 10
                            }
                            formatValueFunction: val => `${Math.round(val)}`
                            parseValueFunction: text => parseInt(text)
                            onValueModified: newValue => {
                                Config.lock.maxFprintTries = Math.round(newValue);
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Diagonal brand hairline")
                            checked: Config.lock.diagonalRule
                            onToggled: checked => {
                                Config.lock.diagonalRule = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("12-hour clock (AM/PM)")
                            checked: Config.services.useTwelveHourClock
                            onToggled: checked => {
                                Config.services.useTwelveHourClock = checked;
                                Config.save();
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Size")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.lock.sizes
                            key: "centerWidth"
                            label: qsTr("Lock panel width")
                            from: 400
                            to: 900
                            defaultValue: 600
                            stepSize: 10
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Idle & locking")

                    ColumnLayout {
                        id: idleCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Keep awake (prevent lock, screen off, and sleep)")
                            checked: IdleInhibitor.enabled
                            onToggled: checked => IdleInhibitor.setKeepAwake(checked, true)
                        }

                        SwitchRow {
                            label: qsTr("Lock before sleep")
                            checked: Config.general.idle.lockBeforeSleep
                            onToggled: checked => {
                                Config.general.idle.lockBeforeSleep = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Stay awake while audio plays")
                            checked: Config.general.idle.inhibitWhenAudio
                            onToggled: checked => {
                                Config.general.idle.inhibitWhenAudio = checked;
                                Config.save();
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Idle timeouts and battery warnings live in Control Center › Power.")
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                            wrapMode: Text.Wrap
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
