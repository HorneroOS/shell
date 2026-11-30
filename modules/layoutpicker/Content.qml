pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

// Modal layout picker: header + reusable preset grid + keyboard hints.
Item {
    id: root

    required property PersistentProperties visibilities

    implicitWidth: mainColumn.implicitWidth + Appearance.padding.large * 2
    implicitHeight: mainColumn.implicitHeight + Appearance.padding.large * 2

    focus: true
    // FocusMode.enter() seeds the first activeFocusOnTab item of the open
    // drawer: this root, so arrows/Enter reach the grid instead of staying
    // in another (hidden) drawer. Escape handled centrally
    // (Drawers.dismissTopmost).
    activeFocusOnTab: true
    Keys.forwardTo: [grid]
    Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)
    Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)

    // The picker only opens explicitly (shortcut, IPC, action), and while
    // the wrapper animates from 0x0 FocusMode.enter() finds nothing shown
    // yet: take the keyboard once created so arrows/Enter work at once.
    Component.onCompleted: Qt.callLater(() => root.forceActiveFocus(Qt.ActiveWindowFocusReason))

    StyledClippingRect {
        anchors.fill: parent
        color: Signal.surface(Signal.layer(Signal.palette.panel, 1), "layoutpicker")
        radius: Appearance.rounding.small

        ColumnLayout {
            id: mainColumn

            anchors.fill: parent
            anchors.margins: Appearance.padding.large
            spacing: Appearance.spacing.large

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.normal

                StyledRect {
                    implicitWidth: 44
                    implicitHeight: 44
                    radius: Appearance.rounding.small
                    color: Signal.layer(Signal.palette.signalWell, 2)

                    Glyph {
                        anchors.centerIn: parent
                        name: "layout-dashboard"
                        color: Signal.palette.onSignalWell
                        font.pointSize: Appearance.font.size.large
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    Eyebrow {
                        label: qsTr("Layout")
                    }

                    StyledText {
                        text: qsTr("Shell layout")
                        font.pointSize: Appearance.font.size.large
                        font.weight: Font.Medium
                        color: Signal.palette.ink
                    }

                    StyledText {
                        text: qsTr("Pick a bar arrangement — it applies instantly, no restart")
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                    }
                }

                IconButton {
                    icon: "x"
                    type: IconButton.Text
                    accessibleName: qsTr("Close layout picker")
                    onClicked: root.visibilities.layoutPicker = false
                }
            }

            PresetGrid {
                id: grid

                Layout.alignment: Qt.AlignHCenter
                keyboardNav: true
                hostFocused: root.activeFocus
            }

            ClearStyleRow {
                Layout.alignment: Qt.AlignHCenter
            }

            // Footer hint
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Arrow keys move, Enter applies, Esc closes")
                font.pointSize: Appearance.font.size.smaller
                color: Signal.palette.inkMuted
            }
        }
    }
}
