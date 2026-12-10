pragma ComponentBehavior: Bound

import ".."
import "../../components"
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

CollapsibleSection {
    id: root

    required property var rootPane

    title: qsTr("Fonts")
    showBackground: true

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Font size scale")
            value: rootPane.fontSizeScale
            from: 0.7
            to: 1.5
            decimals: 2
            suffix: "×"
            validator: DoubleValidator {
                bottom: 0.7
                top: 1.5
            }

            onValueModified: newValue => {
                rootPane.fontSizeScale = newValue;
                rootPane.saveConfig();
            }
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced font families")
        summary: qsTr("Choose custom sans-serif, monospace, and display typefaces")
        session: root.rootPane?.session ?? null
        sectionId: "fonts-advanced"

        CollapsibleSection {
            id: monoFontSection
            title: qsTr("Monospace font family")
            expanded: false
            showBackground: true
            nested: true

            Loader {
                Layout.fillWidth: true
                Layout.preferredHeight: item ? Math.min(item.contentHeight, 300) : 0
                active: monoFontSection.expanded

                sourceComponent: StyledListView {
                    id: monoFontList
                    property alias contentHeight: monoFontList.contentHeight

                    clip: true
                    spacing: Appearance.spacing.small / 2
                    model: Qt.fontFamilies()

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: monoFontList
                    }

                    delegate: StyledRect {
                        required property string modelData
                        required property int index

                        width: ListView.view.width

                        readonly property bool isCurrent: modelData === rootPane.fontFamilyMono
                        color: Qt.alpha(Signal.tPalette.panel, isCurrent ? Signal.tPalette.panel.a : 0)
                        radius: Appearance.rounding.small
                        border.width: isCurrent ? 1 : 0
                        border.color: Signal.palette.signal

                        Accessible.role: Accessible.Button
                        Accessible.name: isCurrent ? qsTr("%1, current").arg(modelData) : modelData

                        Interactive {
                            function onClicked(): void {
                                rootPane.fontFamilyMono = modelData;
                                rootPane.saveConfig();
                                rootPane.syncDesktopFonts();
                            }
                        }

                        ColumnLayout {
                            id: fontFamilyMonoRow

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Appearance.padding.normal

                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.normal

                                StyledText {
                                    text: modelData
                                    font.pointSize: Appearance.font.size.normal
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Loader {
                                    active: isCurrent

                                    sourceComponent: Glyph {
                                        name: "check"
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.large
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "fn main() { println!(\"hello\"); } // 0x1A2B"
                                font.family: modelData
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                elide: Text.ElideRight
                            }
                        }

                        implicitHeight: fontFamilyMonoRow.implicitHeight + Appearance.padding.normal * 2
                    }
                }
            }
        }

        CollapsibleSection {
            id: sansFontSection
            title: qsTr("Sans-serif font family")
            expanded: false
            showBackground: true
            nested: true

            Loader {
                Layout.fillWidth: true
                Layout.preferredHeight: item ? Math.min(item.contentHeight, 300) : 0
                active: sansFontSection.expanded

                sourceComponent: StyledListView {
                    id: sansFontList
                    property alias contentHeight: sansFontList.contentHeight

                    clip: true
                    spacing: Appearance.spacing.small / 2
                    model: Qt.fontFamilies()

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: sansFontList
                    }

                    delegate: StyledRect {
                        required property string modelData
                        required property int index

                        width: ListView.view.width

                        readonly property bool isCurrent: modelData === rootPane.fontFamilySans
                        color: Qt.alpha(Signal.tPalette.panel, isCurrent ? Signal.tPalette.panel.a : 0)
                        radius: Appearance.rounding.small
                        border.width: isCurrent ? 1 : 0
                        border.color: Signal.palette.signal

                        Accessible.role: Accessible.Button
                        Accessible.name: isCurrent ? qsTr("%1, current").arg(modelData) : modelData

                        Interactive {
                            function onClicked(): void {
                                rootPane.fontFamilySans = modelData;
                                rootPane.saveConfig();
                                rootPane.syncDesktopFonts();
                            }
                        }

                        ColumnLayout {
                            id: fontFamilySansRow

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Appearance.padding.normal

                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.normal

                                StyledText {
                                    text: modelData
                                    font.pointSize: Appearance.font.size.normal
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Loader {
                                    active: isCurrent

                                    sourceComponent: Glyph {
                                        name: "check"
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.large
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "The quick brown fox · 0123 ABC"
                                font.family: modelData
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                elide: Text.ElideRight
                            }
                        }

                        implicitHeight: fontFamilySansRow.implicitHeight + Appearance.padding.normal * 2
                    }
                }
            }
        }

        CollapsibleSection {
            id: displayFontSection
            title: qsTr("Display font family")
            expanded: false
            showBackground: true
            nested: true

            Loader {
                Layout.fillWidth: true
                Layout.preferredHeight: item ? Math.min(item.contentHeight, 300) : 0
                active: displayFontSection.expanded

                sourceComponent: StyledListView {
                    id: clockFontList
                    property alias contentHeight: clockFontList.contentHeight

                    clip: true
                    spacing: Appearance.spacing.small / 2
                    model: Qt.fontFamilies()

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: clockFontList
                    }

                    delegate: StyledRect {
                        required property string modelData
                        required property int index

                        width: ListView.view.width

                        readonly property bool isCurrent: modelData === rootPane.fontFamilyDisplay
                        color: Qt.alpha(Signal.tPalette.panel, isCurrent ? Signal.tPalette.panel.a : 0)
                        radius: Appearance.rounding.small
                        border.width: isCurrent ? 1 : 0
                        border.color: Signal.palette.signal

                        Accessible.role: Accessible.Button
                        Accessible.name: isCurrent ? qsTr("%1, current").arg(modelData) : modelData

                        Interactive {
                            function onClicked(): void {
                                rootPane.fontFamilyDisplay = modelData;
                                rootPane.saveConfig();
                            }
                        }

                        ColumnLayout {
                            id: fontFamilyDisplayRow

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Appearance.padding.normal

                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.normal

                                StyledText {
                                    text: modelData
                                    font.pointSize: Appearance.font.size.normal
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                Loader {
                                    active: isCurrent

                                    sourceComponent: Glyph {
                                        name: "check"
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.large
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: "12:34 · Thursday 13 Aug"
                                font.family: modelData
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                                elide: Text.ElideRight
                            }
                        }

                        implicitHeight: fontFamilyDisplayRow.implicitHeight + Appearance.padding.normal * 2
                    }
                }
            }
        }
    }
}
