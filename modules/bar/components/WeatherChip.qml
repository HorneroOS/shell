import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Current weather next to the clock. Hidden until the
// weather service has data.
Item {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    property bool vertical
    property string density: "values"
    property var options: ({})
    readonly property bool compactMode: options?.compact === true

    signal popoutRequested(string how)

    visible: Weather.ready
    implicitWidth: visible ? Math.max(24, layout.implicitWidth) : 0
    implicitHeight: visible ? Math.max(24, layout.implicitHeight) : 0

    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: `${Weather.description} ${Weather.temp}`
    onActiveFocusChanged: {
        if (activeFocus)
            FocusMode.reportFocus(false);
    }
    Keys.onReturnPressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }
    Keys.onSpacePressed: event => {
        root.popoutRequested("keyboard");
        event.accepted = true;
    }

    Behavior on opacity {
        FadeAnim {
            leaving: !Weather.ready
        }
    }

    FocusRing {
        radius: Appearance.rounding.small
    }

    Tooltip {
        target: root
        text: `${Weather.description} · ${Weather.temp}`
    }

    TactileLayer {
        anchors.fill: parent
        implicitWidth: Math.max(24, layout.implicitWidth)
        implicitHeight: Math.max(24, layout.implicitHeight)
        interactive: root.visible
        pressScale: 0.96
        accessibleRole: Accessible.Button
        accessibleName: root.Accessible.name
        onClicked: root.popoutRequested("click")

        GridLayout {
            id: layout

            anchors.centerIn: parent
            flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rowSpacing: 0
            columnSpacing: Appearance.spacing.smaller / 2

            Glyph {
                Layout.alignment: Qt.AlignCenter
                name: Weather.icon
                color: root.tone.ink
                font.pointSize: Density.iconPt
            }

            BarText {
                Layout.alignment: Qt.AlignCenter
                verticalAlignment: Text.AlignVCenter
                visible: !root.compactMode && (root.density === "values" || root.vertical)
                text: Weather.temp
                color: root.tone.ink
                font.weight: root.tone.weight > Font.Normal ? Math.max(Density.textWeight, root.tone.weight) : Density.textWeight
            }
        }
    }
}
