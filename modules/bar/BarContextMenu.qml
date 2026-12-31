pragma ComponentBehavior: Bound

import "../controlcenter/taskbar/barorder.js" as BarOrder
import "../controlcenter/taskbar/bargeometry.js" as Geo
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

// Right-click context menu for any Bar instance.
// Allows jumping straight into Control Center for this bar/screen, hiding the
// clicked module, quick-adding modules/spacers/dividers, switching bar style
// or Solid/Clear backdrop, or opening the Layout Picker.
Item {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    required property real hostWidth
    required property real hostHeight

    property bool open: false
    property real anchorX: 0
    property real anchorY: 0
    property string targetEdge: ""
    property int targetBarIndex: 0
    property string targetGroup: ""
    property int targetEntryIndex: -1
    property string targetEntryId: ""
    property string activeSubmenu: "" // "" | "add" | "style"
    property int currentIndex: 0

    // Keep entry & style labels discoverable for lupdate in this context.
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
        QT_TR_NOOP("Javi Radio"),
        QT_TR_NOOP("Weather"),
        QT_TR_NOOP("Pinned apps"),
        QT_TR_NOOP("Quick actions"),
        QT_TR_NOOP("Battery"),
        QT_TR_NOOP("Power"),
        QT_TR_NOOP("Spacer"),
        QT_TR_NOOP("Divider"),
        QT_TR_NOOP("Attached"),
        QT_TR_NOOP("Inset"),
        QT_TR_NOOP("Floating"),
        QT_TR_NOOP("Islands"),
        QT_TR_NOOP("Dock")
    ]

    readonly property string screenName: screen?.name ?? ""
    readonly property bool hasScreenOverride: BarOrder.overrideScreens(Config.bar.perScreen).includes(root.screenName)
    readonly property string editScope: root.hasScreenOverride ? root.screenName : ""
    readonly property var scopeBars: BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.editScope)
    readonly property int resolvedBarIndex: {
        const idx = root.scopeBars.findIndex(b => b && b.edge === root.targetEdge);
        if (idx >= 0)
            return idx;
        return Math.max(0, Math.min(root.targetBarIndex, root.scopeBars.length - 1));
    }
    readonly property var currentBar: root.scopeBars[root.resolvedBarIndex] ?? null
    readonly property var addableIds: root.currentBar ? BarOrder.missingIds(root.scopeBars, root.resolvedBarIndex) : []
    readonly property bool canHideTarget: root.targetEntryId !== "" && root.targetGroup !== "" && root.targetEntryIndex >= 0
    readonly property string targetEntryLabel: root.targetEntryId !== "" ? qsTr(BarOrder.entryInfo(root.targetEntryId).label) : ""

    readonly property var mainItems: {
        const out = [
            {
                id: "customize",
                glyph: "settings",
                label: qsTr("Customize this bar…"),
                hasSubmenu: false
            }
        ];
        if (root.canHideTarget) {
            out.push({
                id: "hide",
                glyph: "eye-off",
                label: qsTr("Hide %1").arg(root.targetEntryLabel),
                hasSubmenu: false
            });
        }
        out.push(
            {
                id: "add",
                glyph: "plus",
                label: qsTr("Add module…"),
                hasSubmenu: true
            },
            {
                id: "style",
                glyph: "palette",
                label: qsTr("Bar style"),
                hasSubmenu: true
            },
            {
                id: "layout",
                glyph: "layout-dashboard",
                label: qsTr("Switch layout…"),
                hasSubmenu: false
            }
        );
        return out;
    }

    function commitBars(next: var): void {
        if (root.editScope === "")
            Config.bar.bars = next;
        else
            Config.bar.perScreen = BarOrder.withScreenBars(Config.bar.perScreen, root.editScope, next);
        Config.save();
    }

    function showForBar(edge: string, px: real, py: real, entryInfo: var): void {
        if (Experience.gaming)
            return;
        root.targetEdge = edge ?? "";
        const idx = root.scopeBars.findIndex(b => b && b.edge === root.targetEdge);
        root.targetBarIndex = idx >= 0 ? idx : 0;
        root.targetGroup = entryInfo?.group ?? "";
        root.targetEntryIndex = typeof entryInfo?.index === "number" ? entryInfo.index : -1;
        root.targetEntryId = entryInfo?.id ?? "";
        root.anchorX = px;
        root.anchorY = py;
        root.activeSubmenu = "";
        root.currentIndex = 0;
        root.open = true;
        Qt.callLater(() => menuCard.forceActiveFocus());
    }

    function close(): void {
        root.open = false;
        root.activeSubmenu = "";
    }

    function styleLabel(styleId: string): string {
        switch (styleId) {
        case "attached":
            return qsTr("Attached");
        case "inset":
            return qsTr("Inset");
        case "floating":
            return qsTr("Floating");
        case "islands":
            return qsTr("Islands");
        case "dock":
            return qsTr("Dock");
        default:
            return styleId;
        }
    }

    function activateMain(id: string): void {
        if (id === "customize") {
            const section = `bar:${root.screenName}:${root.targetEdge}`;
            root.close();
            ShellActions.openControlCenter("taskbar", section);
        } else if (id === "hide") {
            if (root.canHideTarget)
                root.commitBars(BarOrder.setEnabled(root.scopeBars, root.resolvedBarIndex, root.targetGroup, root.targetEntryIndex, false));
            root.close();
        } else if (id === "add") {
            root.activeSubmenu = root.activeSubmenu === "add" ? "" : "add";
        } else if (id === "style") {
            root.activeSubmenu = root.activeSubmenu === "style" ? "" : "style";
        } else if (id === "layout") {
            root.close();
            if (root.visibilities)
                root.visibilities.layoutPicker = true;
        }
    }

    function addModule(moduleId: string): void {
        const group = root.targetGroup || "end";
        root.commitBars(BarOrder.addEntry(root.scopeBars, root.resolvedBarIndex, group, moduleId));
        root.close();
    }

    function setStyle(styleId: string): void {
        root.commitBars(Geo.setBarField(root.scopeBars, root.resolvedBarIndex, "style", styleId));
        root.close();
    }

    function setBackdrop(backdrop: string): void {
        root.commitBars(Geo.setBarField(root.scopeBars, root.resolvedBarIndex, "backdrop", backdrop));
        root.close();
    }

    anchors.fill: parent
    visible: root.open && !Experience.gaming
    z: 3000

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.close()
    }

    Rectangle {
        id: menuCard

        readonly property int pad: Appearance.padding.normal
        readonly property real minX: Appearance.spacing.small
        readonly property real minY: Appearance.spacing.small
        readonly property real limX: Math.max(minX, root.hostWidth - width - Appearance.spacing.small)
        readonly property real limY: Math.max(minY, root.hostHeight - height - Appearance.spacing.small)

        x: Math.max(minX, Math.min(limX, Math.round(root.anchorX)))
        y: Math.max(minY, Math.min(limY, Math.round(root.anchorY)))
        width: 248
        height: menuCol.implicitHeight + pad * 2
        radius: Appearance.rounding.normal
        color: Signal.palette.lifted
        border.width: 1
        border.color: Signal.palette.ruleStrong
        focus: true

        Accessible.role: Accessible.PopupMenu
        Accessible.name: qsTr("Bar context menu")

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Up) {
                root.currentIndex = (root.currentIndex - 1 + root.mainItems.length) % root.mainItems.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                root.currentIndex = (root.currentIndex + 1) % root.mainItems.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                root.currentIndex = 0;
                event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                root.currentIndex = root.mainItems.length - 1;
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                const cur = root.mainItems[root.currentIndex];
                if (cur && cur.hasSubmenu) {
                    root.activeSubmenu = cur.id;
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Left) {
                if (root.activeSubmenu !== "") {
                    root.activeSubmenu = "";
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                const cur = root.mainItems[root.currentIndex];
                if (cur)
                    root.activateMain(cur.id);
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape) {
                if (root.activeSubmenu !== "")
                    root.activeSubmenu = "";
                else
                    root.close();
                event.accepted = true;
            }
        }

        Column {
            id: menuCol

            anchors.fill: parent
            anchors.margins: menuCard.pad
            spacing: 2

            Repeater {
                model: root.mainItems

                delegate: Rectangle {
                    id: row

                    required property var modelData
                    required property int index

                    readonly property bool selected: root.currentIndex === row.index || rowMouse.containsMouse || (row.modelData.hasSubmenu && root.activeSubmenu === row.modelData.id)

                    width: menuCol.width
                    height: 32
                    radius: Appearance.rounding.small
                    color: row.selected ? Signal.palette.raised : "transparent"

                    Accessible.role: Accessible.MenuItem
                    Accessible.name: row.modelData.label
                    Accessible.onPressAction: root.activateMain(row.modelData.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.normal
                        anchors.rightMargin: Appearance.padding.normal
                        spacing: Appearance.spacing.normal

                        Glyph {
                            name: row.modelData.glyph
                            size: Appearance.font.size.normal
                            color: row.modelData.id === "customize" ? Signal.palette.signal : Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            color: Signal.palette.ink
                            font.pointSize: Appearance.font.size.normal
                            elide: Text.ElideRight
                            text: row.modelData.label
                        }

                        Glyph {
                            visible: row.modelData.hasSubmenu
                            name: "chevron-right"
                            size: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                        }
                    }

                    FocusRing {
                        radius: row.radius
                        visible: menuCard.activeFocus && root.currentIndex === row.index && FocusMode.keyboard
                    }

                    MouseArea {
                        id: rowMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: {
                            root.currentIndex = row.index;
                            if (row.modelData.hasSubmenu)
                                root.activeSubmenu = row.modelData.id;
                            else
                                root.activeSubmenu = "";
                        }
                        onClicked: root.activateMain(row.modelData.id)
                    }
                }
            }
        }
    }

    // Submenu card for "Add module…" and "Bar style".
    Rectangle {
        id: submenuCard

        readonly property int pad: Appearance.padding.normal
        readonly property bool openRight: menuCard.x + menuCard.width + 6 + width <= root.hostWidth - Appearance.spacing.small
        readonly property real rawY: menuCard.y + (root.activeSubmenu === "style" ? 68 : 34)
        readonly property real maxY: Math.max(Appearance.spacing.small, root.hostHeight - height - Appearance.spacing.small)

        visible: root.open && root.activeSubmenu !== ""
        x: openRight ? menuCard.x + menuCard.width + 6 : Math.max(Appearance.spacing.small, menuCard.x - width - 6)
        y: Math.max(Appearance.spacing.small, Math.min(maxY, rawY))
        width: 224
        height: Math.min(root.hostHeight - Appearance.spacing.normal * 2, submenuFlick.contentHeight + pad * 2)
        radius: Appearance.rounding.normal
        color: Signal.palette.lifted
        border.width: 1
        border.color: Signal.palette.ruleStrong

        Accessible.role: Accessible.PopupMenu
        Accessible.name: root.activeSubmenu === "add" ? qsTr("Add module") : qsTr("Bar style")

        Flickable {
            id: submenuFlick

            anchors.fill: parent
            anchors.margins: submenuCard.pad
            contentWidth: width
            contentHeight: submenuCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: submenuCol

                width: submenuFlick.width
                spacing: 2

                // Add module submenu
                Repeater {
                    model: root.activeSubmenu === "add" ? root.addableIds : []

                    delegate: Rectangle {
                        id: addRow

                        required property string modelData
                        readonly property var info: BarOrder.entryInfo(modelData)

                        width: submenuCol.width
                        height: 30
                        radius: Appearance.rounding.small
                        color: addMouse.containsMouse ? Signal.palette.raised : "transparent"

                        Accessible.role: Accessible.MenuItem
                        Accessible.name: qsTr("Add %1").arg(qsTr(addRow.info.label))
                        Accessible.onPressAction: root.addModule(addRow.modelData)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Appearance.padding.normal
                            anchors.rightMargin: Appearance.padding.normal
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: addRow.info.icon
                                size: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr(addRow.info.label)
                                color: Signal.palette.ink
                                font.pointSize: Appearance.font.size.small
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: addMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.addModule(addRow.modelData)
                        }
                    }
                }

                // Style submenu: Attached, Inset, Floating, Islands, Dock
                Repeater {
                    model: root.activeSubmenu === "style" ? Geo.STYLES : []

                    delegate: Rectangle {
                        id: styleRow

                        required property string modelData
                        readonly property bool activeStyle: (root.currentBar?.style ?? "attached") === modelData

                        width: submenuCol.width
                        height: 30
                        radius: Appearance.rounding.small
                        color: styleMouse.containsMouse ? Signal.palette.raised : "transparent"

                        Accessible.role: Accessible.MenuItem
                        Accessible.name: root.styleLabel(styleRow.modelData)
                        Accessible.checked: styleRow.activeStyle
                        Accessible.onPressAction: root.setStyle(styleRow.modelData)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Appearance.padding.normal
                            anchors.rightMargin: Appearance.padding.normal
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: "check"
                                size: Appearance.font.size.small
                                color: styleRow.activeStyle ? Signal.palette.signal : "transparent"
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.styleLabel(styleRow.modelData)
                                color: styleRow.activeStyle ? Signal.palette.signal : Signal.palette.ink
                                font.pointSize: Appearance.font.size.small
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: styleMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setStyle(styleRow.modelData)
                        }
                    }
                }

                // Divider between style and backdrop toggle
                Rectangle {
                    visible: root.activeSubmenu === "style"
                    width: submenuCol.width
                    height: 1
                    color: Signal.palette.rule
                }

                // Solid / Clear backdrop toggle
                Repeater {
                    model: root.activeSubmenu === "style" ? Geo.BACKDROPS : []

                    delegate: Rectangle {
                        id: backdropRow

                        required property string modelData
                        readonly property bool activeBackdrop: (root.currentBar?.backdrop ?? "solid") === modelData
                        readonly property string labelText: modelData === "clear" ? qsTr("Clear backdrop") : qsTr("Solid backdrop")

                        width: submenuCol.width
                        height: 30
                        radius: Appearance.rounding.small
                        color: backdropMouse.containsMouse ? Signal.palette.raised : "transparent"

                        Accessible.role: Accessible.MenuItem
                        Accessible.name: backdropRow.labelText
                        Accessible.checked: backdropRow.activeBackdrop
                        Accessible.onPressAction: root.setBackdrop(backdropRow.modelData)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Appearance.padding.normal
                            anchors.rightMargin: Appearance.padding.normal
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: "check"
                                size: Appearance.font.size.small
                                color: backdropRow.activeBackdrop ? Signal.palette.signal : "transparent"
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: backdropRow.labelText
                                color: backdropRow.activeBackdrop ? Signal.palette.signal : Signal.palette.ink
                                font.pointSize: Appearance.font.size.small
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: backdropMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.setBackdrop(backdropRow.modelData)
                        }
                    }
                }
            }
        }
    }
}
