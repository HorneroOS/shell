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

    property string fontQuery: ""
    property bool monoOnly: false

    readonly property var factory: ({
            "sans": "IBM Plex Sans",
            "mono": "IBM Plex Mono",
            "display": "IBM Plex Sans Condensed",
            "sizeScale": 1.0,
            "weightShift": 0
        })

    readonly property bool isFactory: rootPane.fontFamilySans === root.factory.sans
        && rootPane.fontFamilyMono === root.factory.mono
        && rootPane.fontFamilyDisplay === root.factory.display
        && Math.abs(rootPane.fontSizeScale - root.factory.sizeScale) < 0.005
        && Config.appearance.font.weight.shift === root.factory.weightShift

    function isMonospaceName(name: string): bool {
        const n = (name || "").toLowerCase();
        return /\b(mono|code|console|terminal|courier|fixed|hack|fira code|jetbrains|iosevka|cascadia|victor|fantasque|meslo|inconsolata|anonymous|menlo|consolas|dejavu sans mono|liberation mono|ubuntu mono|noto sans mono|ibm plex mono|source code|droid sans mono|space mono|roboto mono|geist mono|commit mono|maple mono|berkeley mono|monaspace|mononoki|agave|profont|terminus)\b/.test(n) || n.indexOf("mono") !== -1;
    }

    readonly property var allFontFamilies: Qt.fontFamilies()
    readonly property var filteredFamilies: {
        const q = root.fontQuery.trim().toLowerCase();
        const mono = root.monoOnly;
        return root.allFontFamilies.filter(f => {
            if (mono && !root.isMonospaceName(f))
                return false;
            if (q && f.toLowerCase().indexOf(q) === -1)
                return false;
            return true;
        });
    }

    function resetFonts(): void {
        Undo.offerValues("fonts-reset", qsTr("Fonts reset to factory"), [
            {
                "obj": Config.appearance.font.family,
                "keys": ["sans", "mono", "display"]
            },
            {
                "obj": Config.appearance.font.size,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.font.weight,
                "keys": ["shift"]
            }
        ], qsTr("Undo restores your font families, size scale, and text weight shift."));
        rootPane.fontFamilySans = root.factory.sans;
        rootPane.fontFamilyMono = root.factory.mono;
        rootPane.fontFamilyDisplay = root.factory.display;
        rootPane.fontSizeScale = root.factory.sizeScale;
        Config.appearance.font.weight.shift = root.factory.weightShift;
        rootPane.saveConfig();
        Qt.callLater(() => rootPane.syncDesktopFonts());
    }

    title: qsTr("Fonts")
    showBackground: true

    // Live typography specimen card using active display, sans, and mono
    // families along with live font size scale and weight shift.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: specimenCol.implicitHeight + Appearance.padding.normal * 2
        radius: VisualTokens.cardRadius
        color: Signal.layer(Signal.palette.panel, 1)
        border.width: VisualTokens.borderWidth
        border.color: VisualTokens.softBorderColor

        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Live typography preview: %1 display, %2 sans, %3 monospace").arg(rootPane.fontFamilyDisplay).arg(rootPane.fontFamilySans).arg(rootPane.fontFamilyMono)

        ColumnLayout {
            id: specimenCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small / 2

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Typography specimen")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Hornero Signal · 14:32")
                font.family: rootPane.fontFamilyDisplay
                font.pointSize: Appearance.font.size.large
                font.weight: Appearance.font.weight.strong
                color: Signal.palette.ink
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("The quick brown fox jumps over the lazy dog · 0123456789")
                font.family: rootPane.fontFamilySans
                font.pointSize: Appearance.font.size.normal
                font.weight: Appearance.font.weight.regular
                color: Signal.palette.ink
                wrapMode: Text.WordWrap
            }

            StyledText {
                Layout.fillWidth: true
                text: "fn sync(scale: f32) -> i32 { 0x1A2B }"
                font.family: rootPane.fontFamilyMono
                font.pointSize: Appearance.font.size.small
                font.weight: Appearance.font.weight.medium
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
            }
        }
    }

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

        SizeSlider {
            target: Config.appearance.font.weight
            key: "shift"
            label: qsTr("Text weight shift")
            from: -200
            to: 200
            defaultValue: 0
            stepSize: 100
            suffix: ""
        }

        TextButton {
            text: qsTr("Reset fonts")
            type: TextButton.Tonal
            disabled: root.isFactory
            Accessible.name: qsTr("Reset font families, font size scale, and text weight shift to factory defaults")
            onClicked: root.resetFonts()
        }
    }

    AdvancedDisclosure {
        title: qsTr("Advanced font families")
        summary: qsTr("Choose custom sans-serif, monospace, and display typefaces")
        session: root.rootPane?.session ?? null
        sectionId: "fonts-advanced"

        SectionContainer {
            contentSpacing: Appearance.spacing.small

            SearchBar {
                Layout.fillWidth: true
                placeholderText: qsTr("Search font families…")
                Accessible.name: qsTr("Search font families")
                onTextChanged: root.fontQuery = text
            }

            SwitchRow {
                label: qsTr("Monospace only")
                checked: root.monoOnly
                onToggled: checked => root.monoOnly = checked
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.fontQuery.length > 0 || root.monoOnly
                text: qsTr("%n matching font(s)", "", root.filteredFamilies.length)
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
            }
        }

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
                    model: root.filteredFamilies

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
                    model: root.filteredFamilies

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
                    model: root.filteredFamilies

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
