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

                PaneHeader {
                    paneId: "osd"
                }

                ChannelPanel {
                    title: qsTr("Visibility")

                    ColumnLayout {
                        id: settingsCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Enabled")
                            checked: Config.osd.enabled
                            onToggled: checked => {
                                Config.osd.enabled = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Volume indicator")
                            checked: Config.osd.enableVolume
                            onToggled: checked => {
                                Config.osd.enableVolume = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Brightness indicator")
                            checked: Config.osd.enableBrightness
                            onToggled: checked => {
                                Config.osd.enableBrightness = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Microphone indicator")
                            checked: Config.osd.enableMicrophone
                            onToggled: checked => {
                                Config.osd.enableMicrophone = checked;
                                Config.save();
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Timing")

                    ColumnLayout {
                        id: timingCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.osd
                            key: "hideDelay"
                            label: qsTr("Hide after")
                            from: 500
                            to: 10000
                            defaultValue: 2000
                            stepSize: 100
                            suffix: "ms"
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Placement")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        ChoiceRow {
                            target: Config.osd
                            key: "edge"
                            label: qsTr("Screen edge")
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

                        ChoiceRow {
                            target: Config.osd
                            key: "align"
                            label: qsTr("Position along the edge")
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
                    }
                }

                ChannelPanel {
                    title: qsTr("Slider size")

                    ColumnLayout {
                        id: sizeCol

                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.osd.sizes
                            key: "sliderWidth"
                            label: qsTr("Width")
                            from: 20
                            to: 80
                            defaultValue: 30
                            stepSize: 2
                            suffix: "px"
                        }

                        SizeSlider {
                            target: Config.osd.sizes
                            key: "sliderHeight"
                            label: qsTr("Height")
                            from: 80
                            to: 300
                            defaultValue: 150
                            stepSize: 10
                            suffix: "px"
                        }
                    }
                }

                // Handle readout (Signal visual language §6.2): the value on
                // the slider handle while adjusting. Shared by every
                // segmented slider (OSD channels, the dashboard seek bar).
                ChannelPanel {
                    title: qsTr("Slider handle")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Show the value on the handle")
                            checked: Config.appearance.sliders.readout
                            onToggled: checked => {
                                Config.appearance.sliders.readout = checked;
                                Config.save();
                            }
                        }

                        SizeSlider {
                            target: Config.appearance.sliders
                            key: "readoutHold"
                            label: qsTr("Keep the value after scrolling")
                            from: 300
                            to: 3000
                            defaultValue: 900
                            stepSize: 100
                            suffix: "ms"
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("While you drag, scroll or step a segmented slider, its handle shows the number in mono; at rest it shows a glyph. The value label stays for screen readers.")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                                wrapMode: Text.WordWrap
                            }

                            TextButton {
                                text: qsTr("Reset")
                                type: TextButton.Text
                                visible: !Config.appearance.sliders.readout
                                Accessible.name: qsTr("Reset %1 to default").arg(qsTr("Show the value on the handle"))
                                onClicked: {
                                    Config.appearance.sliders.readout = true;
                                    Config.save();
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
