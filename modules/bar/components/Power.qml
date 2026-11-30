import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick

Item {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    required property PersistentProperties visibilities

    implicitWidth: implicitHeight
    implicitHeight: Math.max(24, icon.implicitHeight + Appearance.padding.small * 2)

    Tooltip {
        target: root
        text: qsTr("Session menu")
    }

    Interactive {
        radius: Appearance.rounding.small
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Session menu")

        onClicked: root.visibilities.session = !root.visibilities.session
    }

    Glyph {
        id: icon

        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -1

        name: "power"
        color: root.tone.ink
        font.bold: true
        font.pointSize: Density.iconPt
    }
}
