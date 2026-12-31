pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../../dashboard/dashboardcustomize.js" as DashboardCustomize
import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Dashboard home tile & tab customization controls in Settings > Dashboard.
SectionContainer {
    id: root

    readonly property string composition: ["console", "classic", "compact"].includes(Config.dashboard.composition) ? Config.dashboard.composition : "console"
    readonly property var tileIds: DashboardCustomize.orderedTileIds(root.composition, Config.dashboard.tileOrder)
    readonly property var nativeTabs: [
        { key: "dash", label: qsTr("Dashboard") },
        { key: "media", label: qsTr("Media") },
        { key: "performance", label: qsTr("Performance") },
        { key: "weather", label: qsTr("Weather") },
        { key: "workspaces", label: qsTr("Workspaces") },
        { key: "extensions", label: qsTr("Extensions") }
    ]
    readonly property var orderedTabs: DashboardCustomize.orderedTabs(root.nativeTabs, [], [], Config.dashboard.tabOrder)
    readonly property var allTabKeys: orderedTabs.map(t => t.key)
    readonly property bool hasCustom: DashboardCustomize.hasCustomTiles(Config.dashboard.tileOrder, Config.dashboard.hiddenTiles, Config.dashboard.tileSpans)
        || Config.dashboard.tabOrder.length > 0
        || Config.dashboard.hiddenTabs.length > 0

    Layout.fillWidth: true
    alignTop: true

    function tileLabel(id: string): string {
        switch (id) {
        case "clock":
            return qsTr("Clock");
        case "station":
            return qsTr("Station");
        case "media":
            return qsTr("Deck");
        case "calendar":
            return qsTr("Calendar");
        case "resources":
            return qsTr("Resources");
        case "weather":
            return qsTr("Weather");
        default:
            return id;
        }
    }

    function resetToPreset(): void {
        Config.dashboard.hiddenTiles = [];
        Config.dashboard.tileSpans = ({});
        Config.dashboard.tileOrder = [];
        Config.dashboard.tabOrder = [];
        Config.dashboard.hiddenTabs = [];
        Config.save();
    }

    RowLayout {
        Layout.fillWidth: true

        Eyebrow {
            Layout.fillWidth: true
            label: qsTr("Tiles & tabs")
            color: Signal.palette.ink
        }

        TextButton {
            text: qsTr("Reset to preset")
            type: TextButton.Text
            visible: root.hasCustom
            Accessible.name: qsTr("Reset dashboard tiles and tabs to preset")
            onClicked: root.resetToPreset()
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Reorder, resize, or hide home tiles and dashboard tabs. You can also toggle Customize directly inside the Dashboard drawer.")
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }

    StyledText {
        text: qsTr("Home tiles")
        font.pointSize: Appearance.font.size.small
        font.weight: Font.Medium
        color: Signal.palette.ink
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.smaller

        Repeater {
            model: root.tileIds

            StyledRect {
                id: tileRow

                required property string modelData
                required property int index

                readonly property bool isHidden: Config.dashboard.hiddenTiles.includes(modelData)
                readonly property string span: DashboardCustomize.spanFor(modelData, Config.dashboard.tileSpans, root.composition)

                Layout.fillWidth: true
                implicitHeight: tileRowLayout.implicitHeight + Appearance.padding.small * 2
                radius: Appearance.rounding.small
                color: Signal.palette.sunken

                RowLayout {
                    id: tileRowLayout

                    anchors.fill: parent
                    anchors.leftMargin: Appearance.padding.normal
                    anchors.rightMargin: Appearance.padding.small
                    spacing: Appearance.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: root.tileLabel(tileRow.modelData)
                        color: tileRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                        font.strikeout: tileRow.isHidden
                    }

                    Repeater {
                        model: [
                            { id: "compact", label: qsTr("Compact") },
                            { id: "standard", label: qsTr("Standard") },
                            { id: "wide", label: qsTr("Wide") }
                        ]

                        TextButton {
                            required property var modelData

                            text: modelData.label
                            type: TextButton.Tonal
                            toggle: true
                            checked: tileRow.span === modelData.id
                            horizontalPadding: Appearance.padding.small
                            verticalPadding: 2
                            font.pointSize: Appearance.font.size.smaller
                            Accessible.name: qsTr("%1 span: %2").arg(root.tileLabel(tileRow.modelData)).arg(modelData.label)
                            onClicked: {
                                Config.dashboard.tileSpans = DashboardCustomize.setTileSpan(Config.dashboard.tileSpans, tileRow.modelData, modelData.id);
                                Config.save();
                            }
                        }
                    }

                    IconButton {
                        icon: "arrow-up"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 earlier").arg(root.tileLabel(tileRow.modelData))
                        disabled: tileRow.index <= 0
                        onClicked: {
                            Config.dashboard.tileOrder = DashboardCustomize.moveTile(Config.dashboard.tileOrder, root.composition, tileRow.modelData, -1);
                            Config.save();
                        }
                    }

                    IconButton {
                        icon: "arrow-down"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 later").arg(root.tileLabel(tileRow.modelData))
                        disabled: tileRow.index >= root.tileIds.length - 1
                        onClicked: {
                            Config.dashboard.tileOrder = DashboardCustomize.moveTile(Config.dashboard.tileOrder, root.composition, tileRow.modelData, 1);
                            Config.save();
                        }
                    }

                    StyledSwitch {
                        checked: !tileRow.isHidden
                        Accessible.name: qsTr("Show %1 tile").arg(root.tileLabel(tileRow.modelData))
                        onToggled: {
                            Config.dashboard.hiddenTiles = DashboardCustomize.setTileHidden(Config.dashboard.hiddenTiles, tileRow.modelData, !checked);
                            Config.save();
                        }
                    }
                }
            }
        }
    }

    StyledText {
        Layout.topMargin: Appearance.spacing.small
        text: qsTr("Dashboard tabs")
        font.pointSize: Appearance.font.size.small
        font.weight: Font.Medium
        color: Signal.palette.ink
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.smaller

        Repeater {
            model: root.orderedTabs

            StyledRect {
                id: tabRow

                required property var modelData
                required property int index

                readonly property bool isProtected: DashboardCustomize.isProtectedTab(modelData.key)
                readonly property bool isHidden: !isProtected && Config.dashboard.hiddenTabs.includes(modelData.key)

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
                        text: tabRow.modelData.label
                        color: tabRow.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                        font.strikeout: tabRow.isHidden
                    }

                    IconButton {
                        icon: "arrow-up"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 tab earlier").arg(tabRow.modelData.label)
                        disabled: tabRow.index <= 0
                        onClicked: {
                            Config.dashboard.tabOrder = DashboardCustomize.moveTab(root.allTabKeys, Config.dashboard.tabOrder, tabRow.modelData.key, -1);
                            Config.save();
                        }
                    }

                    IconButton {
                        icon: "arrow-down"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 tab later").arg(tabRow.modelData.label)
                        disabled: tabRow.index >= root.orderedTabs.length - 1
                        onClicked: {
                            Config.dashboard.tabOrder = DashboardCustomize.moveTab(root.allTabKeys, Config.dashboard.tabOrder, tabRow.modelData.key, 1);
                            Config.save();
                        }
                    }

                    StyledSwitch {
                        enabled: !tabRow.isProtected
                        checked: !tabRow.isHidden
                        Accessible.name: tabRow.isProtected
                            ? qsTr("Dashboard home tab is always visible")
                            : qsTr("Show %1 tab").arg(tabRow.modelData.label)
                        onToggled: {
                            Config.dashboard.hiddenTabs = DashboardCustomize.setTabHidden(Config.dashboard.hiddenTabs, tabRow.modelData.key, !checked);
                            Config.save();
                        }
                    }
                }
            }
        }
    }
}
