pragma ComponentBehavior: Bound

import "barorder.js" as BarOrder
import qs.components
import qs.components.controls
import qs.config
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

// Bar section order editor for the Bars pane (shell#466). Edits the active
// layout: the bar set
// a preset wrote to bar.bars, or a screen's bar.perScreen override. Entries
// move within and across the start/center/end groups and can be hidden;
// per-entry options and unknown fields are kept, so the result stays a
// valid layout. Applying a preset replaces it, as before.
ColumnLayout {
    id: root

    // "" edits the global bar set; otherwise the override of that screen.
    // barorder.js stays plain JS (node-tested), so its entry labels and
    // group titles are marked here for lupdate; qsTr(label) below looks
    // them up in this context (docs/I18N.md).
    readonly property list<string> translatableLabels: [
        QT_TR_NOOP("Logo"),
        QT_TR_NOOP("Workspaces"),
        QT_TR_NOOP("Active window"),
        QT_TR_NOOP("System tray"),
        QT_TR_NOOP("Extensions"),
        QT_TR_NOOP("Clock"),
        QT_TR_NOOP("Status icons"),
        QT_TR_NOOP("Volume slider"),
        QT_TR_NOOP("Brightness slider"),
        QT_TR_NOOP("Media"),
        QT_TR_NOOP("Resources"),
        QT_TR_NOOP("Keyboard layout"),
        QT_TR_NOOP("Mode indicator"),
        QT_TR_NOOP("Weather"),
        QT_TR_NOOP("Pinned apps"),
        QT_TR_NOOP("Quick actions"),
        QT_TR_NOOP("Battery"),
        QT_TR_NOOP("Power"),
        QT_TR_NOOP("Top"),
        QT_TR_NOOP("Left"),
        QT_TR_NOOP("Bottom"),
        QT_TR_NOOP("Right"),
        QT_TR_NOOP("Middle"),
        QT_TR_NOOP("Center")
    ]
    property string scope: ""
    property int barIndex: 0
    property string dragGroup: ""
    property int dragIndex: -1
    property string dropGroup: ""
    property int dropIndex: -1

    readonly property var screens: BarOrder.overrideScreens(Config.bar.perScreen)
    readonly property var connectedScreens: {
        const out = [];
        const list = Quickshell.screens ?? [];
        for (let i = 0; i < list.length; i++) {
            const name = list[i]?.name ?? "";
            if (name && !out.includes(name))
                out.push(name);
        }
        for (const s of root.screens) {
            if (s && !out.includes(s))
                out.push(s);
        }
        for (const ex of BarOrder.toArray(Config.bar.excludedScreens)) {
            if (ex && !out.includes(ex))
                out.push(ex);
        }
        return out;
    }
    readonly property var bars: BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.scope)
    readonly property var bar: root.bars[Math.min(root.barIndex, root.bars.length - 1)] ?? null

    function commit(next: var): void {
        if (root.scope === "")
            Config.bar.bars = next;
        else
            Config.bar.perScreen = BarOrder.withScreenBars(Config.bar.perScreen, root.scope, next);
        Config.save();
    }

    function move(group: string, index: int, delta: int): void {
        root.commit(BarOrder.move(root.bars, root.barIndex, group, index, delta));
    }

    function moveTo(fromGroup: string, fromIndex: int, toGroup: string, toIndex: int): void {
        root.commit(BarOrder.moveTo(root.bars, root.barIndex, fromGroup, fromIndex, toGroup, toIndex));
    }

    function createOverride(screenName: string): void {
        Config.bar.perScreen = BarOrder.createScreenOverride(Config.bar.perScreen, screenName, Config.bar.bars);
        Config.save();
        root.scope = screenName;
    }

    function removeOverride(screenName: string): void {
        Config.bar.perScreen = BarOrder.removeScreenOverride(Config.bar.perScreen, screenName);
        Config.save();
        if (root.scope === screenName)
            root.scope = "";
    }

    function toggleExcluded(screenName: string, excluded: bool): void {
        Config.bar.excludedScreens = BarOrder.toggleExcludedScreen(Config.bar.excludedScreens, screenName, excluded);
        Config.save();
    }

    function updateDropTarget(globalPt: point): void {
        for (let gi = 0; gi < groupRepeater.count; gi++) {
            const card = groupRepeater.itemAt(gi);
            if (!card)
                continue;
            const ptInCard = card.mapFromItem(null, globalPt.x, globalPt.y);
            if (ptInCard.x < 0 || ptInCard.x > card.width || ptInCard.y < 0 || ptInCard.y > card.height)
                continue;
            root.dropGroup = card.modelData;
            const entriesRep = card.entriesRepeater;
            for (let ei = 0; ei < entriesRep.count; ei++) {
                const rowItem = entriesRep.itemAt(ei);
                if (!rowItem)
                    continue;
                const ptInRow = rowItem.mapFromItem(null, globalPt.x, globalPt.y);
                if (ptInRow.y >= 0 && ptInRow.y <= rowItem.height) {
                    root.dropIndex = ei;
                    return;
                }
            }
            root.dropIndex = card.entries.length;
            return;
        }
        root.dropGroup = "";
        root.dropIndex = -1;
    }

    function add(id: string): void {
        root.commit(BarOrder.addEntry(root.bars, root.barIndex, "end", id));
    }

    function setEnabled(group: string, index: int, enabled: bool): void {
        root.commit(BarOrder.setEnabled(root.bars, root.barIndex, group, index, enabled));
    }

    function edgeTitle(edge: string): string {
        return edge === "top" ? qsTr("Top bar") : edge === "bottom" ? qsTr("Bottom bar") : edge === "left" ? qsTr("Left bar") : qsTr("Right bar");
    }

    Layout.fillWidth: true
    spacing: Appearance.spacing.normal

    onScopeChanged: root.barIndex = 0

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Sections & order")
        font.pointSize: Appearance.font.size.normal
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Reorder or hide what each bar shows. Changes apply to the current layout right away; choosing another layout in Layout replaces them with that layout's order.")
        wrapMode: Text.WordWrap
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.smaller
    }

    // Per-monitor override & exclusion controls (multi-monitor management without JSON).
    StyledRect {
        Layout.fillWidth: true
        visible: root.connectedScreens.length > 0
        implicitHeight: monitorCol.implicitHeight + Appearance.padding.normal * 2
        radius: Appearance.rounding.small
        color: Signal.palette.sunken
        border.width: 1
        border.color: Signal.palette.rule

        ColumnLayout {
            id: monitorCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Monitors & per-screen overrides")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.smaller
            }

            Repeater {
                model: root.connectedScreens

                RowLayout {
                    id: monRow

                    required property string modelData
                    readonly property bool hasOverride: root.screens.includes(modelData)
                    readonly property bool isExcluded: BarOrder.isScreenExcluded(Config.bar.excludedScreens, modelData)

                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Glyph {
                        name: "device-desktop"
                        color: monRow.isExcluded ? Signal.palette.inkMuted : Signal.palette.signal
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: monRow.modelData
                        font.family: Appearance.font.family.mono
                        elide: Text.ElideRight
                        color: monRow.isExcluded ? Signal.palette.inkMuted : Signal.palette.ink
                    }

                    TextButton {
                        text: monRow.hasOverride ? qsTr("Remove override") : qsTr("Override monitor")
                        type: TextButton.Tonal
                        Accessible.name: monRow.hasOverride
                            ? qsTr("Remove per-screen bar override for %1").arg(monRow.modelData)
                            : qsTr("Create per-screen bar override for %1").arg(monRow.modelData)
                        onClicked: {
                            if (monRow.hasOverride)
                                root.removeOverride(monRow.modelData);
                            else
                                root.createOverride(monRow.modelData);
                        }
                    }

                    StyledText {
                        text: qsTr("Hide bars")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.smaller
                    }

                    StyledSwitch {
                        checked: monRow.isExcluded
                        Accessible.name: qsTr("Hide bars on monitor %1").arg(monRow.modelData)
                        onToggled: root.toggleExcluded(monRow.modelData, checked)
                    }
                }
            }
        }
    }

    // Scope: only shown when some screen has its own bar set.
    Flow {
        Layout.fillWidth: true
        visible: root.screens.length > 0
        spacing: Appearance.spacing.small

        TextButton {
            text: qsTr("All screens")
            toggle: true
            checked: root.scope === ""
            type: TextButton.Tonal
            onClicked: root.scope = ""
        }

        Repeater {
            model: root.screens

            TextButton {
                required property string modelData

                text: modelData
                toggle: true
                checked: root.scope === modelData
                type: TextButton.Tonal
                onClicked: root.scope = modelData
            }
        }

        TextButton {
            visible: root.scope !== ""
            text: qsTr("Remove override")
            type: TextButton.Text
            Accessible.name: qsTr("Remove override for %1").arg(root.scope)
            onClicked: root.removeOverride(root.scope)
        }
    }

    // One tab per bar of the layout.
    Flow {
        Layout.fillWidth: true
        visible: root.bars.length > 1
        spacing: Appearance.spacing.small

        Repeater {
            model: root.bars.length

            TextButton {
                required property int index

                text: root.edgeTitle(root.bars[index].edge)
                toggle: true
                checked: root.barIndex === index
                type: TextButton.Tonal
                onClicked: root.barIndex = index
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: root.bar === null
        text: qsTr("This layout has no bars.")
        color: Signal.palette.inkMuted
    }

    GridLayout {
        id: groupsGrid

        Layout.fillWidth: true
        visible: root.bar !== null
        columns: root.width > 760 ? 3 : 1
        columnSpacing: Appearance.spacing.normal
        rowSpacing: Appearance.spacing.normal

        Repeater {
            id: groupRepeater

            model: BarOrder.GROUPS

            StyledRect {
                id: groupCard

                required property string modelData
                readonly property var entries: root.bar ? root.bar.groups[groupCard.modelData] : []
                readonly property alias entriesRepeater: entryRepeater
                readonly property bool isDropGroup: root.dragGroup !== "" && root.dropGroup === groupCard.modelData

                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                implicitHeight: groupColumn.implicitHeight + Appearance.padding.large * 2
                radius: Appearance.rounding.small
                color: "transparent"
                border.width: groupCard.isDropGroup ? 2 : 1
                border.color: groupCard.isDropGroup ? Signal.palette.signal : Signal.palette.rule

                ColumnLayout {
                    id: groupColumn

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Appearance.padding.large
                    spacing: Appearance.spacing.small

                    StyledText {
                        text: qsTr(BarOrder.groupTitle(root.bar?.edge ?? "top", groupCard.modelData))
                        color: Signal.palette.signal
                        font.pointSize: Appearance.font.size.smaller
                        font.weight: Appearance.font.weight.strong
                    }

                    StyledText {
                        visible: groupCard.entries.length === 0
                        text: qsTr("Empty")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.smaller
                    }

                    Repeater {
                        id: entryRepeater

                        model: groupCard.entries.length

                        StyledRect {
                            id: entryRow

                            required property int index
                            readonly property var entry: groupCard.entries[index]
                            readonly property var info: BarOrder.entryInfo(entryRow.entry.id)
                            readonly property bool shown: entryRow.entry.enabled !== false
                            readonly property bool isDragging: root.dragGroup === groupCard.modelData && root.dragIndex === entryRow.index
                            readonly property bool isDropTarget: root.dragGroup !== "" && root.dropGroup === groupCard.modelData && root.dropIndex === entryRow.index && !isDragging

                            Layout.fillWidth: true
                            implicitHeight: entryLayout.implicitHeight + Appearance.padding.small * 2
                            radius: Appearance.rounding.small
                            color: isDropTarget ? Signal.palette.signalWell : Signal.palette.sunken
                            border.width: isDropTarget ? 1 : 0
                            border.color: Signal.palette.signal
                            opacity: isDragging ? 0.55 : 1.0

                            RowLayout {
                                id: entryLayout

                                anchors.fill: parent
                                anchors.leftMargin: Appearance.padding.smaller
                                anchors.rightMargin: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                Item {
                                    id: dragHandle

                                    implicitWidth: gripIcon.implicitWidth + Appearance.padding.smaller
                                    implicitHeight: Math.max(24, gripIcon.implicitHeight)

                                    Glyph {
                                        id: gripIcon

                                        anchors.centerIn: parent
                                        name: "grip-vertical"
                                        color: dragArea.pressed ? Signal.palette.signal : Signal.palette.inkMuted
                                    }

                                    MouseArea {
                                        id: dragArea

                                        anchors.fill: parent
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        preventStealing: true

                                        onPressed: mouse => {
                                            root.dragGroup = groupCard.modelData;
                                            root.dragIndex = entryRow.index;
                                            root.updateDropTarget(dragHandle.mapToItem(null, mouse.x, mouse.y));
                                        }
                                        onPositionChanged: mouse => {
                                            if (pressed)
                                                root.updateDropTarget(dragHandle.mapToItem(null, mouse.x, mouse.y));
                                        }
                                        onReleased: {
                                            if (root.dragGroup !== "" && root.dropGroup !== "" && root.dropIndex >= 0)
                                                root.moveTo(root.dragGroup, root.dragIndex, root.dropGroup, root.dropIndex);
                                            root.dragGroup = "";
                                            root.dragIndex = -1;
                                            root.dropGroup = "";
                                            root.dropIndex = -1;
                                        }
                                        onCanceled: {
                                            root.dragGroup = "";
                                            root.dragIndex = -1;
                                            root.dropGroup = "";
                                            root.dropIndex = -1;
                                        }
                                    }
                                }

                                Glyph {
                                    name: entryRow.info.icon
                                    color: entryRow.shown ? Signal.palette.ink : Signal.palette.ruleStrong
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: qsTr(entryRow.info.label)
                                    elide: Text.ElideRight
                                    color: entryRow.shown ? Signal.palette.ink : Signal.palette.ruleStrong
                                    font.strikeout: !entryRow.shown
                                }

                                IconButton {
                                    icon: "arrow-up"
                                    type: IconButton.Text
                                    accessibleName: qsTr("Move %1 earlier").arg(qsTr(entryRow.info.label))
                                    disabled: !BarOrder.canMove(root.bars, root.barIndex, groupCard.modelData, entryRow.index, -1)
                                    onClicked: root.move(groupCard.modelData, entryRow.index, -1)
                                }

                                IconButton {
                                    icon: "arrow-down"
                                    type: IconButton.Text
                                    accessibleName: qsTr("Move %1 later").arg(qsTr(entryRow.info.label))
                                    disabled: !BarOrder.canMove(root.bars, root.barIndex, groupCard.modelData, entryRow.index, 1)
                                    onClicked: root.move(groupCard.modelData, entryRow.index, 1)
                                }

                                StyledSwitch {
                                    checked: entryRow.shown
                                    Accessible.name: qsTr("Show %1").arg(qsTr(entryRow.info.label))
                                    onToggled: root.setEnabled(groupCard.modelData, entryRow.index, checked)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Sections this bar does not have yet; added at the end of the bar.
    StyledText {
        Layout.fillWidth: true
        Layout.topMargin: Appearance.spacing.small
        visible: root.bar !== null && addRepeater.count > 0
        text: qsTr("Add a section")
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.smaller
    }

    Flow {
        Layout.fillWidth: true
        visible: root.bar !== null && addRepeater.count > 0
        spacing: Appearance.spacing.small

        Repeater {
            id: addRepeater

            model: root.bar ? BarOrder.missingIds(root.bars, root.barIndex) : []

            TextButton {
                required property string modelData

                text: "+ " + qsTr(BarOrder.entryInfo(modelData).label)
                type: TextButton.Tonal
                Accessible.name: qsTr("Add %1 to the bar").arg(qsTr(BarOrder.entryInfo(modelData).label))
                onClicked: root.add(modelData)
            }
        }
    }
}
