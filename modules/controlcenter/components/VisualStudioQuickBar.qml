pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Quick-action strip for jumping directly to visual on-screen customization
// canvases (Desktop Studio, Screen & Panel Map, Bars & Modules).
Rectangle {
    id: root

    property var session: null
    property string currentPane: ""

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + Appearance.padding.normal * 2
    radius: VisualTokens.cardRadius
    color: Signal.layer(Signal.palette.panel, 1)
    border.width: VisualTokens.borderWidth
    border.color: VisualTokens.softBorderColor

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Appearance.padding.normal
        anchors.rightMargin: Appearance.padding.normal
        spacing: Appearance.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Customize directly on screen")
            font.pointSize: Appearance.font.size.smaller
            font.weight: Appearance.font.weight.medium
            color: Signal.palette.inkMuted
            elide: Text.ElideRight
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            IconTextButton {
                icon: "layout-grid"
                text: qsTr("Desktop Studio Canvas")
                type: IconTextButton.Tonal
                checked: Plugins.desktopEditing
                Accessible.name: qsTr("Open Desktop Studio Canvas to place and resize widgets on screen")
                onClicked: Plugins.setDesktopEditing(true)
            }

            IconTextButton {
                icon: "layout-dashboard"
                text: qsTr("Screen & Panel Map")
                type: IconTextButton.Tonal
                disabled: root.currentPane === "layout"
                Accessible.name: qsTr("Open Screen & Panel Map in Layout settings")
                onClicked: {
                    if (root.session)
                        root.session.navigateTo("layout", "");
                }
            }

            IconTextButton {
                icon: "layout-sidebar"
                text: qsTr("Bars & Modules")
                type: IconTextButton.Tonal
                disabled: root.currentPane === "taskbar"
                Accessible.name: qsTr("Open Bars & Modules settings")
                onClicked: {
                    if (root.session)
                        root.session.navigateTo("taskbar", "");
                }
            }
        }
    }
}
