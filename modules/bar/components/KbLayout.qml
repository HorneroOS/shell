import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Active keyboard layout indicator. Click or hover opens layout switcher.
Item {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    property bool vertical

    signal popoutRequested(string how)

    implicitWidth: Math.max(24, layout.implicitWidth)
    implicitHeight: Math.max(24, layout.implicitHeight)

    Interactive {
        radius: Appearance.rounding.small
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Keyboard layout %1").arg(Compositor.keyboardLayoutName)
        Accessible.description: qsTr("Opens keyboard layout switcher")
        onClicked: root.popoutRequested(FocusMode.keyboard ? "keyboard" : "click")
    }

    Tooltip {
        target: root
        text: qsTr("Keyboard layout: %1").arg(Compositor.keyboardLayoutName || Compositor.keyboardLayoutShort)
    }

    GridLayout {
        id: layout

        anchors.centerIn: parent
        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rowSpacing: 0
        columnSpacing: Appearance.spacing.smaller / 2

        Glyph {
            Layout.alignment: Qt.AlignCenter
            name: "keyboard"
            color: root.tone.ink
            font.pointSize: Density.iconPt
        }

        BarText {
            Layout.alignment: Qt.AlignCenter
            verticalAlignment: Text.AlignVCenter
            role: "label"
            text: Density.clean ? Compositor.keyboardLayoutShort.toLowerCase() : Compositor.keyboardLayoutShort
            color: root.tone.ink
            font.capitalization: Density.clean ? Font.MixedCase : Font.AllUppercase
            font.weight: root.tone.weight > Font.Normal ? Math.max(Density.textWeight, root.tone.weight) : Density.textWeight
        }
    }
}
