pragma ComponentBehavior: Bound

import "../dashboardcustomize.js" as DashboardCustomize
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services as Services
import qs.config
import qs.modules.instruments as Instruments
import Quickshell
import QtQuick
import QtQuick.Layouts

// Customizable home tile grid for Dash.qml: preserves Signal Bezel frames
// while allowing per-tile visibility, span ("compact" | "standard" | "wide"),
// pointer drag-reorder, and accessible button reordering.
ColumnLayout {
    id: root

    required property PersistentProperties visibilities
    required property PersistentProperties state
    required property FileDialog facePicker
    required property string composition
    property bool customizing: false
    property real dashScale: Math.max(0.75, Math.min(1.35, Config.dashboard.scale))
    property int paneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * dashScale)
    readonly property int gridColumns: Math.max(2, Math.min(4, Config.dashboard.columns))
    readonly property real colUnitWidth: Math.max(200, Math.round((paneWidth - Appearance.spacing.normal * (gridColumns - 1)) / gridColumns))

    readonly property var visibleIds: DashboardCustomize.resolvedTileIds(root.composition, Config.dashboard.tileOrder, Config.dashboard.hiddenTiles)
    readonly property var hiddenIds: DashboardCustomize.hiddenTileIds(root.composition, Config.dashboard.tileOrder, Config.dashboard.hiddenTiles)
    readonly property bool hasHiddenQuickActions: Config.dashboard.hiddenTiles.includes("quickActions")
    readonly property bool hasAnyCustomization: DashboardCustomize.hasCustomTiles(Config.dashboard.tileOrder, Config.dashboard.hiddenTiles, Config.dashboard.tileSpans)
        || Config.dashboard.tabOrder.length > 0
        || Config.dashboard.hiddenTabs.length > 0

    property string draggingTileId: ""
    property string dropTargetTileId: ""

    spacing: Appearance.spacing.normal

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

    function moveTile(tileId: string, delta: int): void {
        Config.dashboard.tileOrder = DashboardCustomize.moveTile(Config.dashboard.tileOrder, root.composition, tileId, delta);
        Config.save();
    }

    function moveTileTo(fromId: string, toId: string): void {
        if (!fromId || !toId || fromId === toId)
            return;
        Config.dashboard.tileOrder = DashboardCustomize.moveTileTo(Config.dashboard.tileOrder, root.composition, fromId, toId);
        Config.save();
    }

    function setTileSpan(tileId: string, span: string): void {
        Config.dashboard.tileSpans = DashboardCustomize.setTileSpan(Config.dashboard.tileSpans, tileId, span);
        Config.save();
    }

    function setTileHidden(tileId: string, hidden: bool): void {
        Config.dashboard.hiddenTiles = DashboardCustomize.setTileHidden(Config.dashboard.hiddenTiles, tileId, hidden);
        Config.save();
    }

    function resetPreset(): void {
        Config.dashboard.hiddenTiles = [];
        Config.dashboard.tileSpans = ({});
        Config.dashboard.tileOrder = [];
        Config.dashboard.tabOrder = [];
        Config.dashboard.hiddenTabs = [];
        Config.save();
    }

    function updateDropTarget(globalPt: point): void {
        const local = tileGrid.mapFromItem(null, globalPt.x, globalPt.y);
        for (let i = 0; i < tileRepeater.count; i++) {
            const item = tileRepeater.itemAt(i);
            if (!item)
                continue;
            if (local.x >= item.x && local.x <= item.x + item.width && local.y >= item.y && local.y <= item.y + item.height) {
                root.dropTargetTileId = item.tileId;
                return;
            }
        }
        root.dropTargetTileId = "";
    }

    // Customization summary strip (hidden tiles restore + Reset to preset)
    StyledRect {
        Layout.fillWidth: true
        visible: root.customizing
        implicitHeight: barRow.implicitHeight + Appearance.padding.normal * 2
        radius: Appearance.rounding.small
        color: Services.Signal.palette.sunken
        border.width: 1
        border.color: Services.Signal.palette.rule

        Flow {
            id: barRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("Home tiles")
                mono: true
                color: Services.Signal.palette.signal
                font.pointSize: Appearance.font.size.small
            }

            Repeater {
                model: root.hiddenIds

                TextButton {
                    required property string modelData

                    text: "+ " + root.tileLabel(modelData)
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: Appearance.padding.smaller / 2
                    font.pointSize: Appearance.font.size.small
                    Accessible.name: qsTr("Show %1 tile").arg(root.tileLabel(modelData))
                    onClicked: root.setTileHidden(modelData, false)
                }
            }

            TextButton {
                text: root.hasHiddenQuickActions ? ("+ " + qsTr("Quick actions")) : ("× " + qsTr("Quick actions"))
                type: TextButton.Tonal
                toggle: true
                checked: !root.hasHiddenQuickActions
                horizontalPadding: Appearance.padding.small
                verticalPadding: Appearance.padding.smaller / 2
                font.pointSize: Appearance.font.size.small
                Accessible.name: root.hasHiddenQuickActions ? qsTr("Show Quick actions in Station tile") : qsTr("Hide Quick actions in Station tile")
                onClicked: root.setTileHidden("quickActions", !root.hasHiddenQuickActions)
            }

            TextButton {
                visible: root.hasAnyCustomization
                text: qsTr("Reset to preset")
                type: TextButton.Text
                horizontalPadding: Appearance.padding.small
                verticalPadding: Appearance.padding.smaller / 2
                font.pointSize: Appearance.font.size.small
                Accessible.name: qsTr("Reset dashboard tiles and tabs to preset")
                onClicked: root.resetPreset()
            }
        }
    }

    StyledRect {
        Layout.fillWidth: true
        visible: root.visibleIds.length === 0
        implicitHeight: emptyText.implicitHeight + Appearance.padding.large * 2
        radius: Appearance.rounding.small
        color: Services.Signal.palette.panel
        border.width: 1
        border.color: Services.Signal.palette.rule

        StyledText {
            id: emptyText

            anchors.centerIn: parent
            text: qsTr("All home tiles are hidden. Restore one above or reset to preset.")
            color: Services.Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }
    }

    GridLayout {
        id: tileGrid

        Layout.fillWidth: true
        visible: root.visibleIds.length > 0
        columns: root.gridColumns
        rowSpacing: Appearance.spacing.normal
        columnSpacing: Appearance.spacing.normal

        Repeater {
            id: tileRepeater

            model: root.visibleIds

            delegate: Item {
                id: slot

                required property string modelData
                required property int index

                readonly property string tileId: modelData
                readonly property string span: DashboardCustomize.spanFor(tileId, Config.dashboard.tileSpans, root.composition)
                readonly property int colSpan: Math.min(DashboardCustomize.columnSpanFor(span), root.gridColumns)
                readonly property real baseWidth: span === "compact"
                    ? Math.round(root.colUnitWidth * 0.8)
                    : span === "wide"
                        ? Math.round(root.colUnitWidth * colSpan + Appearance.spacing.normal * (colSpan - 1))
                        : root.colUnitWidth
                readonly property bool isDragging: root.draggingTileId === tileId
                readonly property bool isDropTarget: root.dropTargetTileId === tileId && root.draggingTileId !== "" && root.draggingTileId !== tileId

                Layout.columnSpan: colSpan
                Layout.preferredWidth: baseWidth
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitWidth: baseWidth
                implicitHeight: tileColumn.implicitHeight
                opacity: isDragging ? 0.6 : 1.0

                ColumnLayout {
                    id: tileColumn

                    anchors.fill: parent
                    spacing: Appearance.spacing.smaller

                    // Direct-manipulation bar when customizing
                    StyledRect {
                        Layout.fillWidth: true
                        visible: root.customizing
                        implicitHeight: ctrlRow.implicitHeight + Appearance.padding.smaller * 2
                        radius: Appearance.rounding.small
                        color: slot.isDropTarget ? Services.Signal.palette.signalWell : Services.Signal.palette.sunken
                        border.width: 1
                        border.color: slot.isDropTarget ? Services.Signal.palette.signal : Services.Signal.palette.rule

                        RowLayout {
                            id: ctrlRow

                            anchors.fill: parent
                            anchors.margins: Appearance.padding.smaller
                            spacing: Appearance.spacing.smaller / 2

                            Item {
                                id: dragHandle

                                implicitWidth: gripGlyph.implicitWidth + Appearance.padding.smaller
                                implicitHeight: Math.max(24, gripGlyph.implicitHeight)

                                Glyph {
                                    id: gripGlyph

                                    anchors.centerIn: parent
                                    name: "grip-vertical"
                                    color: dragMouse.pressed ? Services.Signal.palette.signal : Services.Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.normal
                                }

                                MouseArea {
                                    id: dragMouse

                                    anchors.fill: parent
                                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                    preventStealing: true

                                    onPressed: mouse => {
                                        root.draggingTileId = slot.tileId;
                                        root.updateDropTarget(dragHandle.mapToItem(null, mouse.x, mouse.y));
                                    }
                                    onPositionChanged: mouse => {
                                        if (pressed)
                                            root.updateDropTarget(dragHandle.mapToItem(null, mouse.x, mouse.y));
                                    }
                                    onReleased: {
                                        if (root.draggingTileId && root.dropTargetTileId && root.draggingTileId !== root.dropTargetTileId)
                                            root.moveTileTo(root.draggingTileId, root.dropTargetTileId);
                                        root.draggingTileId = "";
                                        root.dropTargetTileId = "";
                                    }
                                    onCanceled: {
                                        root.draggingTileId = "";
                                        root.dropTargetTileId = "";
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.tileLabel(slot.tileId)
                                mono: true
                                elide: Text.ElideRight
                                font.pointSize: Appearance.font.size.small
                                color: Services.Signal.palette.ink
                            }

                            IconButton {
                                icon: "arrow-up"
                                type: IconButton.Text
                                accessibleName: qsTr("Move %1 earlier").arg(root.tileLabel(slot.tileId))
                                disabled: slot.index <= 0
                                implicitWidth: 24
                                implicitHeight: 24
                                font.pointSize: Appearance.font.size.small
                                onClicked: root.moveTile(slot.tileId, -1)
                            }

                            IconButton {
                                icon: "arrow-down"
                                type: IconButton.Text
                                accessibleName: qsTr("Move %1 later").arg(root.tileLabel(slot.tileId))
                                disabled: slot.index >= root.visibleIds.length - 1
                                implicitWidth: 24
                                implicitHeight: 24
                                font.pointSize: Appearance.font.size.small
                                onClicked: root.moveTile(slot.tileId, 1)
                            }

                            Repeater {
                                model: [
                                    { id: "compact", label: qsTr("S"), full: qsTr("Compact") },
                                    { id: "standard", label: qsTr("M"), full: qsTr("Standard") },
                                    { id: "wide", label: qsTr("W"), full: qsTr("Wide") }
                                ]

                                TextButton {
                                    required property var modelData

                                    text: modelData.label
                                    type: TextButton.Tonal
                                    toggle: true
                                    checked: slot.span === modelData.id
                                    horizontalPadding: Appearance.padding.smaller
                                    verticalPadding: 2
                                    font.pointSize: Appearance.font.size.smaller
                                    Accessible.name: qsTr("%1 size: %2").arg(root.tileLabel(slot.tileId)).arg(modelData.full)
                                    onClicked: root.setTileSpan(slot.tileId, modelData.id)
                                }
                            }

                            IconButton {
                                icon: "eye-off"
                                type: IconButton.Text
                                accessibleName: qsTr("Hide %1 tile").arg(root.tileLabel(slot.tileId))
                                implicitWidth: 24
                                implicitHeight: 24
                                font.pointSize: Appearance.font.size.small
                                onClicked: root.setTileHidden(slot.tileId, true)
                            }
                        }
                    }

                    // Actual tile frame
                    Loader {
                        id: tileFrameLoader

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        sourceComponent: {
                            switch (slot.tileId) {
                            case "clock":
                                return clockFrame;
                            case "station":
                                return stationFrame;
                            case "media":
                                return mediaFrame;
                            case "calendar":
                                return calendarFrame;
                            case "resources":
                                return resourcesFrame;
                            case "weather":
                                return weatherFrame;
                            default:
                                return null;
                            }
                        }
                    }
                }

                Component {
                    id: clockFrame

                    Instruments.Frame {
                        implicitHeight: customDateTime.implicitHeight + headerHeight + padding
                        channel: "01"
                        title: qsTr("Clock")

                        DateTime {
                            id: customDateTime

                            anchors.fill: parent
                            graduations: root.composition === "console"
                        }
                    }
                }

                Component {
                    id: stationFrame

                    Instruments.Frame {
                        implicitHeight: customUser.implicitHeight + headerHeight + Appearance.padding.larger
                        channel: "02"
                        title: qsTr("Station")

                        User {
                            id: customUser

                            anchors.left: parent.left
                            anchors.right: parent.right
                            visibilities: root.visibilities
                            state: root.state
                            facePicker: root.facePicker
                        }
                    }
                }

                Component {
                    id: mediaFrame

                    Instruments.Frame {
                        implicitHeight: customMedia.implicitHeight + headerHeight + padding
                        channel: "03"
                        title: qsTr("Deck")
                        context: customMedia.hasPlayer ? Services.Players.getIdentity(customMedia.player) : qsTr("No player")

                        Media {
                            id: customMedia

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            layout: slot.span === "wide" ? "strip" : "tower"
                            visibilities: root.visibilities
                        }
                    }
                }

                Component {
                    id: calendarFrame

                    Instruments.Frame {
                        implicitHeight: customCalendar.implicitHeight + padding * 2
                        padding: Appearance.padding.larger

                        Calendar {
                            id: customCalendar

                            anchors.left: parent.left
                            anchors.right: parent.right
                            state: root.state
                            showAgenda: true
                        }
                    }
                }

                Component {
                    id: resourcesFrame

                    Instruments.Frame {
                        implicitHeight: customResources.implicitHeight + headerHeight + padding
                        channel: "04"
                        title: qsTr("Resources")
                        context: customResources.windowLabel

                        Resources {
                            id: customResources

                            anchors.left: parent.left
                            anchors.right: parent.right
                        }
                    }
                }

                Component {
                    id: weatherFrame

                    Instruments.Frame {
                        implicitHeight: (slot.span === "wide" ? stripWeatherRow.implicitHeight : fullWeather.implicitHeight) + (slot.span === "wide" ? padding * 2 : headerHeight + padding)
                        padding: Appearance.padding.larger
                        channel: slot.span === "wide" ? "" : "05"
                        title: slot.span === "wide" ? "" : qsTr("Weather")
                        context: slot.span !== "wide" && Services.Weather.ready ? Services.Weather.city : ""

                        RowLayout {
                            id: stripWeatherRow

                            anchors.fill: parent
                            visible: slot.span === "wide"
                            spacing: Appearance.spacing.normal

                            Instruments.Eyebrow {
                                Layout.alignment: Qt.AlignVCenter
                                channel: "05"
                                label: qsTr("Weather")
                            }

                            Weather {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                strip: true
                            }

                            Instruments.Eyebrow {
                                Layout.alignment: Qt.AlignVCenter
                                visible: Services.Weather.ready
                                label: Services.Weather.ready ? Services.Weather.city : ""
                            }
                        }

                        Weather {
                            id: fullWeather

                            anchors.fill: parent
                            visible: slot.span !== "wide"
                        }
                    }
                }
            }
        }
    }
}
