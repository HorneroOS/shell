pragma ComponentBehavior: Bound

import "dashboardcustomize.js" as DashboardCustomize
import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Inline tab order and visibility editor shown in Dashboard when Customize is active.
StyledRect {
    id: root

    required property var allTabs

    readonly property var orderedTabs: DashboardCustomize.orderedTabs(root.allTabs, [], [], Config.dashboard.tabOrder)
    readonly property var allKeys: orderedTabs.map(t => t.key)

    function labelFor(item: var): string {
        switch (item.key) {
        case "dash":
            return qsTr("Dashboard");
        case "media":
            return qsTr("Media");
        case "performance":
            return qsTr("Performance");
        case "weather":
            return qsTr("Weather");
        case "workspaces":
            return qsTr("Workspaces");
        case "extensions":
            return qsTr("Extensions");
        default:
            return item.label;
        }
    }

    function moveTab(key: string, delta: int): void {
        Config.dashboard.tabOrder = DashboardCustomize.moveTab(root.allKeys, Config.dashboard.tabOrder, key, delta);
        Config.save();
    }

    function toggleTabHidden(key: string): void {
        if (DashboardCustomize.isProtectedTab(key))
            return;
        const currentlyHidden = Config.dashboard.hiddenTabs.includes(key);
        Config.dashboard.hiddenTabs = DashboardCustomize.setTabHidden(Config.dashboard.hiddenTabs, key, !currentlyHidden);
        Config.save();
    }

    function resetAll(): void {
        Config.dashboard.hiddenTiles = [];
        Config.dashboard.tileSpans = ({});
        Config.dashboard.tileOrder = [];
        Config.dashboard.tabOrder = [];
        Config.dashboard.hiddenTabs = [];
        Config.save();
    }

    implicitHeight: layout.implicitHeight + Appearance.padding.normal * 2
    radius: Appearance.rounding.small
    color: Signal.palette.sunken
    border.width: 1
    border.color: Signal.palette.rule

    Flow {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Appearance.padding.normal
        spacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Tabs")
            mono: true
            color: Signal.palette.signal
            font.pointSize: Appearance.font.size.small
        }

        Repeater {
            model: root.orderedTabs

            StyledRect {
                id: chip

                required property var modelData
                required property int index

                readonly property bool isProtected: DashboardCustomize.isProtectedTab(modelData.key)
                readonly property bool isHidden: !isProtected && Config.dashboard.hiddenTabs.includes(modelData.key)

                implicitWidth: chipRow.implicitWidth + Appearance.padding.small * 2
                implicitHeight: chipRow.implicitHeight + Appearance.padding.smaller
                radius: Appearance.rounding.small
                color: isHidden ? Signal.palette.base : Signal.palette.panel
                border.width: 1
                border.color: isHidden ? Signal.palette.rule : Signal.palette.ruleStrong
                opacity: isHidden ? 0.65 : 1.0

                RowLayout {
                    id: chipRow

                    anchors.centerIn: parent
                    spacing: 2

                    IconButton {
                        icon: "chevron-left"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 tab earlier").arg(root.labelFor(chip.modelData))
                        disabled: chip.index <= 0
                        implicitWidth: 22
                        implicitHeight: 22
                        font.pointSize: Appearance.font.size.smaller
                        onClicked: root.moveTab(chip.modelData.key, -1)
                    }

                    StyledText {
                        text: root.labelFor(chip.modelData)
                        font.pointSize: Appearance.font.size.small
                        font.strikeout: chip.isHidden
                        color: chip.isHidden ? Signal.palette.inkMuted : Signal.palette.ink
                    }

                    IconButton {
                        icon: "chevron-right"
                        type: IconButton.Text
                        accessibleName: qsTr("Move %1 tab later").arg(root.labelFor(chip.modelData))
                        disabled: chip.index >= root.orderedTabs.length - 1
                        implicitWidth: 22
                        implicitHeight: 22
                        font.pointSize: Appearance.font.size.smaller
                        onClicked: root.moveTab(chip.modelData.key, 1)
                    }

                    IconButton {
                        visible: !chip.isProtected
                        icon: chip.isHidden ? "eye-off" : "eye"
                        type: IconButton.Text
                        accessibleName: chip.isHidden
                            ? qsTr("Show %1 tab").arg(root.labelFor(chip.modelData))
                            : qsTr("Hide %1 tab").arg(root.labelFor(chip.modelData))
                        implicitWidth: 22
                        implicitHeight: 22
                        font.pointSize: Appearance.font.size.smaller
                        onClicked: root.toggleTabHidden(chip.modelData.key)
                    }
                }
            }
        }

        TextButton {
            text: qsTr("Reset to preset")
            type: TextButton.Text
            horizontalPadding: Appearance.padding.small
            verticalPadding: 2
            font.pointSize: Appearance.font.size.small
            visible: Config.dashboard.tabOrder.length > 0 || Config.dashboard.hiddenTabs.length > 0
                || Config.dashboard.tileOrder.length > 0 || Config.dashboard.hiddenTiles.length > 0
                || Object.keys(Config.dashboard.tileSpans).length > 0
            onClicked: root.resetAll()
        }
    }
}
