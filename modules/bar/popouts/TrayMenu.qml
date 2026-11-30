pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls

StackView {
    id: root

    required property Item popouts
    required property QsMenuHandle trayItem

    implicitWidth: currentItem?.implicitWidth ?? 0
    implicitHeight: currentItem?.implicitHeight ?? 0

    initialItem: SubMenu {
        handle: root.trayItem
    }

    pushEnter: NoAnim {}
    pushExit: NoAnim {}
    popEnter: NoAnim {}
    popExit: NoAnim {}

    component NoAnim: Transition {
        NumberAnimation {
            duration: 0
        }
    }

    component SubMenu: Column {
        id: menu

        required property QsMenuHandle handle
        property bool isSubMenu
        property bool shown

        padding: Appearance.padding.smaller
        spacing: Appearance.spacing.small

        // Submenus cross-fade; the surface frame morphs to their size.
        // Content is never scaled (visual language §11.1).
        opacity: shown ? 1 : 0

        Component.onCompleted: shown = true
        StackView.onActivating: shown = true
        StackView.onDeactivating: shown = false
        StackView.onRemoved: destroy()

        Behavior on opacity {
            FadeAnim {}
        }

        QsMenuOpener {
            id: menuOpener

            menu: menu.handle
        }

        Repeater {
            model: menuOpener.children

            StyledRect {
                id: item

                required property QsMenuEntry modelData
                readonly property bool hasEntry: modelData !== null
                readonly property bool isSeparator: modelData?.isSeparator ?? false
                readonly property bool isEnabled: modelData?.enabled ?? false
                readonly property bool hasChildren: modelData?.hasChildren ?? false
                readonly property string iconName: modelData?.icon ?? ""

                implicitWidth: Config.bar.sizes.trayMenuWidth
                implicitHeight: !hasEntry ? 0 : isSeparator ? 1 : children.implicitHeight
                visible: hasEntry

                radius: Appearance.rounding.small
                color: isSeparator ? Signal.palette.rule : "transparent"

                Loader {
                    id: children

                    anchors.left: parent.left
                    anchors.right: parent.right

                    active: item.hasEntry && !item.isSeparator

                    sourceComponent: Item {
                        implicitHeight: Math.max(24, label.implicitHeight + Appearance.padding.small)

                        Interactive {
                            anchors.margins: -Appearance.padding.small / 2
                            anchors.leftMargin: -Appearance.padding.smaller
                            anchors.rightMargin: -Appearance.padding.smaller

                            radius: item.radius
                            disabled: !item.isEnabled
                            Accessible.role: Accessible.MenuItem
                            Accessible.name: item.modelData?.text ?? ""

                            function onClicked(): void {
                                if (!item.hasEntry || !item.isEnabled)
                                    return;
                                const entry = item.modelData;
                                if (item.hasChildren)
                                    root.push(subMenuComp.createObject(null, {
                                        handle: entry,
                                        isSubMenu: true
                                    }));
                                else {
                                    item.modelData.triggered();
                                    root.popouts.hasCurrent = false;
                                }
                            }
                        }

                        Loader {
                            id: icon

                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left

                            active: item.iconName !== ""

                            sourceComponent: IconImage {
                                implicitSize: label.implicitHeight

                                // Menu entry icons are arbitrary app-provided
                                // names; fall back instead of rendering a
                                // broken placeholder when the theme lacks them.
                                source: item.iconName.includes("?fallback=") || item.iconName.startsWith("file:") ? item.iconName : `${item.iconName}?fallback=image-missing`
                            }
                        }

                        StyledText {
                            id: label

                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: icon.right
                            anchors.leftMargin: icon.active ? Appearance.spacing.smaller : 0

                            text: labelMetrics.elidedText
                            color: item.isEnabled ? Signal.palette.ink : Signal.palette.inkMuted
                        }

                        TextMetrics {
                            id: labelMetrics

                            text: item.modelData?.text ?? ""
                            font.pointSize: label.font.pointSize
                            font.family: label.font.family

                            elide: Text.ElideRight
                            elideWidth: Config.bar.sizes.trayMenuWidth - (icon.active ? icon.implicitWidth + label.anchors.leftMargin : 0) - (expand.active ? expand.implicitWidth + Appearance.spacing.normal : 0)
                        }

                        Loader {
                            id: expand

                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right

                            active: item.hasChildren

                            sourceComponent: Glyph {
                                name: "chevron-right"
                                color: item.isEnabled ? Signal.palette.ink : Signal.palette.inkMuted
                            }
                        }
                    }
                }
            }
        }

        Loader {
            active: menu.isSubMenu

            sourceComponent: Item {
                implicitWidth: Math.max(24, back.implicitWidth)
                implicitHeight: Math.max(24, back.implicitHeight + Appearance.padding.small) + Appearance.spacing.small / 2

                Item {
                    anchors.bottom: parent.bottom
                    implicitWidth: Math.max(24, back.implicitWidth)
                    implicitHeight: Math.max(24, back.implicitHeight + Appearance.padding.small)

                    StyledRect {
                        anchors.fill: parent
                        anchors.margins: -Appearance.padding.small / 2
                        anchors.leftMargin: -Appearance.padding.smaller
                        anchors.rightMargin: -Appearance.padding.smaller * 2

                        radius: Appearance.rounding.small
                        color: Signal.palette.cueWell

                        Interactive {
                            radius: parent.radius
                            color: Signal.palette.onCueWell
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Back")

                            function onClicked(): void {
                                root.pop();
                            }
                        }
                    }

                    Row {
                        id: back

                        anchors.verticalCenter: parent.verticalCenter

                        Glyph {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "chevron-left"
                            color: Signal.palette.onCueWell
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Back")
                            color: Signal.palette.onCueWell
                        }
                    }
                }
            }
        }
    }

    Component {
        id: subMenuComp

        SubMenu {}
    }
}
