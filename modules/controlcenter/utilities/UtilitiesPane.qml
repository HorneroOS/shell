pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../../utilities/utilitiescustomize.js" as UtilitiesCustomize
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.config
import qs.services
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Utilities: Quick Settings drawer behavior, placement,
// tabs, cards, quick toggles, capture strip, and toast stack corner.
Item {
    id: root

    required property Session session

    readonly property var orderedTabs: UtilitiesCustomize.orderedTabs(Config.utilities.tabOrder)
    readonly property var visibleTabs: UtilitiesCustomize.visibleTabs(Config.utilities.tabOrder, Config.utilities.hiddenTabs)
    readonly property var orderedCards: UtilitiesCustomize.orderedAllCards(Config.utilities.cardOrder)
    readonly property var orderedToggles: UtilitiesCustomize.orderedToggles(Config.utilities.toggleOrder)
    readonly property bool hasCustomLayout: UtilitiesCustomize.hasCustomization(
        Config.utilities.cardOrder,
        Config.utilities.cardDensity,
        Config.utilities.hiddenCards,
        Config.utilities.toggleSpans,
        Config.utilities.toggleOrder,
        Config.utilities.hiddenToggles,
        Config.utilities.tabOrder,
        Config.utilities.hiddenTabs
    )

    function tabLabel(tabId: string): string {
        switch (tabId) {
        case "controls":
            return qsTr("Controls");
        case "tools":
            return qsTr("Tools");
        case "window":
            return qsTr("Window");
        default:
            return tabId;
        }
    }

    function cardLabel(cardId: string): string {
        switch (cardId) {
        case "idleInhibit":
            return qsTr("Keep awake");
        case "nightLight":
            return qsTr("Night light");
        case "record":
            return qsTr("Screen recorder");
        case "toggles":
            return qsTr("Quick toggles");
        case "quickCalc":
            return qsTr("Quick calc & units");
        case "timerNotes":
            return qsTr("Timer & notes");
        case "quickWindow":
            return qsTr("Focused window");
        default:
            return cardId;
        }
    }

    function toggleLabel(toggleId: string): string {
        switch (toggleId) {
        case "wifi":
            return qsTr("Wi-Fi");
        case "bluetooth":
            return qsTr("Bluetooth");
        case "microphone":
            return qsTr("Microphone");
        case "networkSettings":
            return qsTr("Network settings");
        case "gaming":
            return qsTr("Gaming mode");
        case "dnd":
            return qsTr("Do not disturb");
        case "vpn":
            return qsTr("VPN");
        default:
            return toggleId;
        }
    }

    function resetAllLayout(): void {
        Config.utilities.cardOrder = [];
        Config.utilities.cardDensity = ({});
        Config.utilities.hiddenCards = [];
        Config.utilities.toggleSpans = ({});
        Config.utilities.toggleOrder = UtilitiesCustomize.DEFAULT_TOGGLE_ORDER.slice();
        Config.utilities.hiddenToggles = [];
        Config.utilities.tabOrder = UtilitiesCustomize.DEFAULT_TAB_ORDER.slice();
        Config.utilities.hiddenTabs = [];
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
                    paneId: "utilities"
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Customize the Quick Settings / Utilities drawer, its tabs, cards, quick toggles, capture strip, and toast stack corner.")
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }

                ChannelPanel {
                    title: qsTr("Drawer & placement")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SwitchRow {
                            label: qsTr("Utilities drawer enabled")
                            checked: Config.utilities.enabled
                            onToggled: checked => {
                                Config.utilities.enabled = checked;
                                Config.save();
                            }
                        }

                        SwitchRow {
                            label: qsTr("Open on bottom-edge hover")
                            checked: Config.utilities.showOnHover
                            onToggled: checked => {
                                Config.utilities.showOnHover = checked;
                                Config.save();
                            }
                        }

                        SizeSlider {
                            target: Config.utilities.sizes
                            key: "width"
                            label: qsTr("Drawer width")
                            from: 320
                            to: 640
                            defaultValue: 430
                            stepSize: 10
                        }

                        ChoiceRow {
                            target: Config.utilities
                            key: "align"
                            label: qsTr("Drawer corner on bottom edge")
                            defaultValue: "right"
                            options: [
                                { id: "left", label: qsTr("Bottom left") },
                                { id: "right", label: qsTr("Bottom right") }
                            ]
                        }

                        ChoiceRow {
                            target: Config.utilities
                            key: "toastCorner"
                            label: qsTr("Toast notifications corner")
                            defaultValue: "bottom-right"
                            options: [
                                { id: "top-left", label: qsTr("Top left") },
                                { id: "top-right", label: qsTr("Top right") },
                                { id: "bottom-left", label: qsTr("Bottom left") },
                                { id: "bottom-right", label: qsTr("Bottom right") }
                            ]
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Quick toggles & capture")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        SizeSlider {
                            target: Config.utilities
                            key: "toggleColumns"
                            label: qsTr("Quick toggle columns")
                            from: 2
                            to: 6
                            defaultValue: 4
                            stepSize: 1
                            suffix: ""
                        }

                        SwitchRow {
                            label: qsTr("Show capture strip (Screenshot, OCR, Color)")
                            checked: Config.utilities.showCaptureStrip
                            onToggled: checked => {
                                Config.utilities.showCaptureStrip = checked;
                                Config.save();
                            }
                        }

                        Repeater {
                            model: root.orderedToggles

                            StyledRect {
                                id: toggleRow

                                required property string modelData
                                required property int index

                                readonly property bool isHidden: (Config.utilities.hiddenToggles ?? []).includes(modelData)
                                readonly property int span: UtilitiesCustomize.toggleSpanFor(modelData, Config.utilities.toggleSpans)

                                Layout.fillWidth: true
                                implicitHeight: toggleRowLayout.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken

                                RowLayout {
                                    id: toggleRowLayout

                                    anchors.fill: parent
                                    anchors.leftMargin: Appearance.padding.normal
                                    anchors.rightMargin: Appearance.padding.small
                                    spacing: Appearance.spacing.small

                                    Glyph {
                                        name: UtilitiesCustomize.TOGGLE_CATALOG[toggleRow.modelData]?.icon ?? "bolt"
                                        color: toggleRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.pointSize: Appearance.font.size.normal
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.toggleLabel(toggleRow.modelData)
                                        color: toggleRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.strikeout: toggleRow.isHidden
                                    }

                                    Repeater {
                                        model: [1, 2]

                                        TextButton {
                                            required property int modelData

                                            text: modelData === 2 ? "2×" : "1×"
                                            type: TextButton.Tonal
                                            toggle: true
                                            checked: toggleRow.span === modelData
                                            horizontalPadding: Appearance.padding.small
                                            verticalPadding: 2
                                            font.pointSize: Appearance.font.size.smaller
                                            Accessible.name: qsTr("%1 span %2x").arg(root.toggleLabel(toggleRow.modelData)).arg(modelData)
                                            onClicked: {
                                                Config.utilities.toggleSpans = UtilitiesCustomize.setToggleSpan(Config.utilities.toggleSpans, toggleRow.modelData, modelData);
                                                Config.save();
                                            }
                                        }
                                    }

                                    IconButton {
                                        icon: "arrow-up"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 toggle up").arg(root.toggleLabel(toggleRow.modelData))
                                        disabled: toggleRow.index <= 0
                                        onClicked: {
                                            Config.utilities.toggleOrder = UtilitiesCustomize.moveToggle(Config.utilities.toggleOrder, toggleRow.modelData, -1);
                                            Config.save();
                                        }
                                    }

                                    IconButton {
                                        icon: "arrow-down"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 toggle down").arg(root.toggleLabel(toggleRow.modelData))
                                        disabled: toggleRow.index >= root.orderedToggles.length - 1
                                        onClicked: {
                                            Config.utilities.toggleOrder = UtilitiesCustomize.moveToggle(Config.utilities.toggleOrder, toggleRow.modelData, 1);
                                            Config.save();
                                        }
                                    }

                                    StyledSwitch {
                                        checked: !toggleRow.isHidden
                                        Accessible.name: qsTr("Show %1 toggle").arg(root.toggleLabel(toggleRow.modelData))
                                        onToggled: {
                                            Config.utilities.hiddenToggles = UtilitiesCustomize.setToggleHidden(Config.utilities.hiddenToggles, toggleRow.modelData, !checked);
                                            Config.save();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ChannelPanel {
                    title: qsTr("Tabs & cards")

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.margins: Appearance.padding.large
                        spacing: Appearance.spacing.small

                        RowLayout {
                            Layout.fillWidth: true

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Drawer tabs")
                                font.pointSize: Appearance.font.size.small
                                font.weight: Font.Medium
                                color: Signal.palette.ink
                            }

                            TextButton {
                                text: qsTr("Reset layout")
                                type: TextButton.Text
                                visible: root.hasCustomLayout
                                Accessible.name: qsTr("Reset utilities tabs, cards, and toggles to defaults")
                                onClicked: root.resetAllLayout()
                            }
                        }

                        Repeater {
                            model: root.orderedTabs

                            StyledRect {
                                id: tabRow

                                required property string modelData
                                required property int index

                                readonly property bool isHidden: (Config.utilities.hiddenTabs ?? []).includes(modelData)

                                Layout.fillWidth: true
                                implicitHeight: tabRowLayout.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken

                                RowLayout {
                                    id: tabRowLayout

                                    anchors.fill: parent
                                    anchors.leftMargin: Appearance.padding.normal
                                    anchors.rightMargin: Appearance.padding.small
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.tabLabel(tabRow.modelData)
                                        color: tabRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.strikeout: tabRow.isHidden
                                    }

                                    IconButton {
                                        icon: "arrow-up"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 tab earlier").arg(root.tabLabel(tabRow.modelData))
                                        disabled: tabRow.index <= 0
                                        onClicked: {
                                            Config.utilities.tabOrder = UtilitiesCustomize.moveTab(Config.utilities.tabOrder, tabRow.modelData, -1);
                                            Config.save();
                                        }
                                    }

                                    IconButton {
                                        icon: "arrow-down"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 tab later").arg(root.tabLabel(tabRow.modelData))
                                        disabled: tabRow.index >= root.orderedTabs.length - 1
                                        onClicked: {
                                            Config.utilities.tabOrder = UtilitiesCustomize.moveTab(Config.utilities.tabOrder, tabRow.modelData, 1);
                                            Config.save();
                                        }
                                    }

                                    StyledSwitch {
                                        checked: !tabRow.isHidden
                                        enabled: tabRow.isHidden || root.visibleTabs.length > 1
                                        Accessible.name: qsTr("Show %1 tab").arg(root.tabLabel(tabRow.modelData))
                                        onToggled: {
                                            Config.utilities.hiddenTabs = UtilitiesCustomize.setTabHidden(Config.utilities.tabOrder, Config.utilities.hiddenTabs, tabRow.modelData, !checked);
                                            Config.save();
                                        }
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.topMargin: Appearance.spacing.small
                            text: qsTr("Cards")
                            font.pointSize: Appearance.font.size.small
                            font.weight: Font.Medium
                            color: Signal.palette.ink
                        }

                        Repeater {
                            model: root.orderedCards

                            StyledRect {
                                id: cardRow

                                required property string modelData
                                required property int index

                                readonly property var meta: UtilitiesCustomize.CARD_CATALOG[modelData]
                                readonly property string tabId: meta?.tab ?? "controls"
                                readonly property bool isHidden: (Config.utilities.hiddenCards ?? []).includes(modelData)
                                readonly property string density: UtilitiesCustomize.densityFor(modelData, Config.utilities.cardDensity)

                                Layout.fillWidth: true
                                implicitHeight: cardRowLayout.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken

                                RowLayout {
                                    id: cardRowLayout

                                    anchors.fill: parent
                                    anchors.leftMargin: Appearance.padding.normal
                                    anchors.rightMargin: Appearance.padding.small
                                    spacing: Appearance.spacing.small

                                    Glyph {
                                        name: cardRow.meta?.icon ?? "apps"
                                        color: cardRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.pointSize: Appearance.font.size.normal
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: `${root.cardLabel(cardRow.modelData)} · ${root.tabLabel(cardRow.tabId)}`
                                        color: cardRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                                        font.strikeout: cardRow.isHidden
                                        elide: Text.ElideRight
                                    }

                                    Repeater {
                                        model: [
                                            { id: "normal", label: qsTr("Normal") },
                                            { id: "compact", label: qsTr("Compact") },
                                            { id: "collapsed", label: qsTr("Collapsed") }
                                        ]

                                        TextButton {
                                            required property var modelData

                                            text: modelData.label
                                            type: TextButton.Tonal
                                            toggle: true
                                            checked: cardRow.density === modelData.id
                                            horizontalPadding: Appearance.padding.small
                                            verticalPadding: 2
                                            font.pointSize: Appearance.font.size.smaller
                                            Accessible.name: qsTr("%1 density: %2").arg(root.cardLabel(cardRow.modelData)).arg(modelData.label)
                                            onClicked: {
                                                Config.utilities.cardDensity = UtilitiesCustomize.setCardDensity(Config.utilities.cardDensity, cardRow.modelData, modelData.id);
                                                Config.save();
                                            }
                                        }
                                    }

                                    IconButton {
                                        icon: "arrow-up"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 card up").arg(root.cardLabel(cardRow.modelData))
                                        onClicked: {
                                            Config.utilities.cardOrder = UtilitiesCustomize.moveCardInTab(Config.utilities.cardOrder, Config.utilities.hiddenCards, cardRow.tabId, cardRow.modelData, -1);
                                            Config.save();
                                        }
                                    }

                                    IconButton {
                                        icon: "arrow-down"
                                        type: IconButton.Text
                                        accessibleName: qsTr("Move %1 card down").arg(root.cardLabel(cardRow.modelData))
                                        onClicked: {
                                            Config.utilities.cardOrder = UtilitiesCustomize.moveCardInTab(Config.utilities.cardOrder, Config.utilities.hiddenCards, cardRow.tabId, cardRow.modelData, 1);
                                            Config.save();
                                        }
                                    }

                                    StyledSwitch {
                                        checked: !cardRow.isHidden
                                        Accessible.name: qsTr("Show %1 card").arg(root.cardLabel(cardRow.modelData))
                                        onToggled: {
                                            Config.utilities.hiddenCards = UtilitiesCustomize.setCardHidden(Config.utilities.hiddenCards, cardRow.modelData, !checked);
                                            Config.save();
                                        }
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
