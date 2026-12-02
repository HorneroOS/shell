import qs.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Large readout (Signal Bezel §6.3): eyebrow above a `sunken` well with a
// Plex Sans Condensed number and a Plex Mono unit. `value` "" renders an
// em dash in `inkMuted` (unavailable source).
Column {
    id: root

    property string label: ""
    property string value: ""
    property string unit: ""
    property string detail: ""
    property color valueColor: Signal.palette.ink
    property real valueSize: Appearance.font.size.extraLarge * 0.85

    spacing: 6

    Accessible.role: Accessible.StaticText
    Accessible.name: label + ": " + (value !== "" ? value + " " + unit + (detail !== "" ? " " + detail : "") : qsTr("unavailable"))

    Eyebrow {
        label: root.label
    }

    Well {
        width: root.width > 0 ? root.width : implicitWidth
        implicitWidth: contentCol.implicitWidth + 20
        implicitHeight: contentCol.implicitHeight + 8

        Column {
            id: contentCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            RowLayout {
                id: row

                width: parent.width
                spacing: 4

                StyledText {
                    id: valText

                    text: root.value !== "" ? root.value : "—"
                    color: root.value !== "" ? root.valueColor : Signal.palette.inkMuted
                    font.family: Appearance.font.family.display
                    font.weight: Font.Medium
                    font.pointSize: root.valueSize
                    tabular: true
                    font.letterSpacing: -root.valueSize * 0.01
                    elide: Text.ElideRight
                    Layout.maximumWidth: parent.width
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBaseline
                    visible: root.value !== "" && root.unit !== ""
                    mono: true
                    text: root.unit
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }
            }

            StyledText {
                width: parent.width
                visible: root.detail !== ""
                mono: true
                tabular: true
                text: root.detail
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                elide: Text.ElideRight
            }
        }
    }
}
