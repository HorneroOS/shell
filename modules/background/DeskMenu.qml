pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import qs.modules.controlcenter
import qs.modules.apps
import Quickshell
import QtQuick
import QtQuick.Layouts

// Right-click context menu on the bare desktop wallpaper.
// Respects Experience.gaming, clamps inside screen bounds, closes on outside
// click or Escape, and provides full keyboard navigation (Up/Down/Enter/Esc).
Item {
    id: root

    required property real hostWidth
    required property real hostHeight
    property var lock: null
    property real minLeft: 0
    property real minTop: 0
    property real maxRight: hostWidth
    property real maxBottom: hostHeight

    property bool open: false
    property real anchorX: 0
    property real anchorY: 0
    property int currentIndex: 0

    readonly property var items: [
        {
            id: "edit",
            glyph: "layout-dashboard",
            label: qsTr("Edit desktop & widgets"),
            shortcut: ""
        },
        {
            id: "add-widget",
            glyph: "plus",
            label: qsTr("Add widget…"),
            shortcut: ""
        },
        {
            id: "wallpaper",
            glyph: "wallpaper",
            label: qsTr("Change wallpaper…"),
            shortcut: ""
        },
        {
            id: "appearance",
            glyph: "palette",
            label: qsTr("Appearance & Nests…"),
            shortcut: ""
        },
        {
            id: "apps",
            glyph: "apps",
            label: qsTr("Open Hornero Apps…"),
            shortcut: ""
        },
        {
            id: "control-center",
            glyph: "settings",
            label: qsTr("Control Center…"),
            shortcut: ""
        },
        {
            id: "lock",
            glyph: "lock",
            label: qsTr("Lock screen"),
            shortcut: ""
        }
    ]

    function showAt(px: real, py: real): void {
        if (Experience.gaming)
            return;
        root.anchorX = px;
        root.anchorY = py;
        root.currentIndex = 0;
        root.open = true;
        Qt.callLater(() => menuCard.forceActiveFocus());
    }

    function close(): void {
        root.open = false;
    }

    function activateItem(id: string): void {
        root.open = false;
        if (id === "edit") {
            Plugins.setDesktopEditing(true);
        } else if (id === "add-widget") {
            Plugins.openAddWidgetDrawer();
        } else if (id === "wallpaper") {
            Wallpapers.openGallery();
        } else if (id === "appearance") {
            WindowFactory.create(null, {
                pane: "appearance",
                section: "themes"
            });
        } else if (id === "apps") {
            AppsStore.open("discover");
        } else if (id === "control-center") {
            WindowFactory.create();
        } else if (id === "lock") {
            if (root.lock && typeof root.lock.requestLock === "function")
                root.lock.requestLock();
            else if (Config.session.commands.lock && Config.session.commands.lock.length > 0)
                Quickshell.execDetached(Config.session.commands.lock);
        }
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
        readonly property real minX: root.minLeft + Appearance.spacing.small
        readonly property real minY: root.minTop + Appearance.spacing.small
        readonly property real limX: Math.max(minX, root.maxRight - width - Appearance.spacing.small)
        readonly property real limY: Math.max(minY, root.maxBottom - height - Appearance.spacing.small)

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
        Accessible.name: qsTr("Desktop menu")

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Up) {
                root.currentIndex = (root.currentIndex - 1 + root.items.length) % root.items.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                root.currentIndex = (root.currentIndex + 1) % root.items.length;
                event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                root.currentIndex = 0;
                event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                root.currentIndex = root.items.length - 1;
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.activateItem(root.items[root.currentIndex].id);
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape) {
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
                model: root.items

                delegate: Rectangle {
                    id: row

                    required property var modelData
                    required property int index

                    readonly property bool selected: root.currentIndex === row.index || rowMouse.containsMouse

                    width: menuCol.width
                    height: 32
                    radius: Appearance.rounding.small
                    color: row.selected ? Signal.palette.raised : "transparent"

                    Accessible.role: Accessible.MenuItem
                    Accessible.name: row.modelData.label
                    Accessible.onPressAction: root.activateItem(row.modelData.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.normal
                        anchors.rightMargin: Appearance.padding.normal
                        spacing: Appearance.spacing.normal

                        Glyph {
                            name: row.modelData.glyph
                            size: Appearance.font.size.normal
                            color: row.index === 0 || row.index === 1 ? Signal.palette.signal : Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            color: Signal.palette.ink
                            font.pointSize: Appearance.font.size.normal
                            elide: Text.ElideRight
                            text: row.modelData.label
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
                        onEntered: root.currentIndex = row.index
                        onClicked: root.activateItem(row.modelData.id)
                    }
                }
            }
        }
    }
}
