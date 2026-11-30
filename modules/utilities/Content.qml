pragma ComponentBehavior: Bound

import "cards"
import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property var props
    required property var visibilities
    required property Item popouts
    property var wrapper: null

    readonly property bool isPinned: root.props?.pinned === true
    readonly property bool isCollapsed: root.props?.collapsed === true
    readonly property string activeTab: root.props?.activeTab || "controls"

    function _selectTab(tab: string): void {
        if (root.wrapper && typeof root.wrapper.setActiveTab === "function")
            root.wrapper.setActiveTab(tab);
        else if (root.props)
            root.props.activeTab = tab;
        if (root.isCollapsed)
            root._toggleCollapsed(false);
    }

    function _toggleCollapsed(next: bool): void {
        if (root.wrapper && typeof root.wrapper.setCollapsed === "function")
            root.wrapper.setCollapsed(next);
        else if (root.props)
            root.props.collapsed = next;
    }

    function _togglePinned(next: bool): void {
        if (root.wrapper && typeof root.wrapper.setPinned === "function")
            root.wrapper.setPinned(next);
        else if (root.props)
            root.props.pinned = next;
    }

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    // Focusable root for S4 keyboard navigation. Escape delivery
    // comes from the HyprlandFocusGrab, not Qt item focus (INTERACTION.md).
    focus: true

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Appearance.spacing.normal

        // Signal Bezel Deck Header: channel tabs + collapse + pin.
        StyledRect {
            id: deckHeader

            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight + Appearance.padding.smaller * 2

            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: headerRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.smaller
                spacing: Appearance.spacing.smaller

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small / 2

                    Accessible.role: Accessible.PageTabList
                    Accessible.name: qsTr("Quick actions sections")

                    Repeater {
                        model: [
                            { id: "controls", label: qsTr("Controls") },
                            { id: "tools", label: qsTr("Tools") },
                            { id: "window", label: qsTr("Window") }
                        ]

                        delegate: StyledRect {
                            id: tabBtn

                            required property var modelData
                            readonly property bool selected: root.activeTab === modelData.id

                            Layout.fillWidth: true
                            implicitWidth: tabLabel.implicitWidth + Appearance.padding.normal * 2
                            implicitHeight: Math.max(28, tabLabel.implicitHeight + Appearance.padding.smaller * 2)

                            radius: Appearance.rounding.small
                            color: selected ? Signal.palette.signalWell : "transparent"

                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.label
                            Accessible.selected: tabBtn.selected

                            Interactive {
                                radius: Appearance.rounding.small
                                color: tabBtn.selected ? Signal.palette.onSignalWell : Signal.palette.ink

                                function onClicked(): void {
                                    root._selectTab(tabBtn.modelData.id);
                                }
                            }

                            StyledText {
                                id: tabLabel

                                anchors.centerIn: parent
                                mono: true
                                text: tabBtn.modelData.label
                                color: tabBtn.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                                font.capitalization: Font.AllUppercase
                                font.letterSpacing: Appearance.font.size.small * 0.08
                            }

                            OnAirBar {
                                edge: "bottom"
                                active: tabBtn.selected
                            }
                        }
                    }
                }

                IconButton {
                    id: collapseBtn

                    icon: root.isCollapsed ? "chevron-up" : "chevron-down"
                    accessibleName: root.isCollapsed ? qsTr("Expand quick actions deck") : qsTr("Collapse quick actions deck")
                    type: IconButton.Text
                    implicitWidth: Math.max(28, implicitHeight)
                    implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                    font.pointSize: Appearance.font.size.normal
                    onClicked: root._toggleCollapsed(!root.isCollapsed)
                }

                IconButton {
                    id: pinBtn

                    icon: root.isPinned ? "pinned" : "pin"
                    accessibleName: root.isPinned ? qsTr("Unpin quick actions deck") : qsTr("Pin quick actions deck")
                    toggle: true
                    checked: root.isPinned
                    inactiveColour: Signal.palette.panel
                    implicitWidth: Math.max(28, implicitHeight)
                    implicitHeight: Math.max(28, label.implicitHeight + padding * 2)
                    font.pointSize: Appearance.font.size.normal
                    onClicked: root._togglePinned(!root.isPinned)
                }
            }
        }

        ColumnLayout {
            id: controlsTab

            Layout.fillWidth: true
            visible: !root.isCollapsed && root.activeTab === "controls"
            spacing: Appearance.spacing.normal

            IdleInhibit {
                props: root.props
            }

            NightLightQuickCard {}

            Record {
                props: root.props
                visibilities: root.visibilities
                z: 1
            }

            Toggles {
                visibilities: root.visibilities
                popouts: root.popouts
            }
        }

        ColumnLayout {
            id: toolsTab

            Layout.fillWidth: true
            visible: !root.isCollapsed && root.activeTab === "tools"
            spacing: Appearance.spacing.normal

            QuickCalcCard {}

            TimerNotesCard {
                props: root.props
            }
        }

        ColumnLayout {
            id: windowTab

            Layout.fillWidth: true
            visible: !root.isCollapsed && root.activeTab === "window"
            spacing: Appearance.spacing.normal

            QuickWindowCard {}
        }
    }

    RecordingDeleteModal {
        props: root.props
    }
}
