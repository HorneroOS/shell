import ".."
import "../components"
import qs.components
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Dashboard home composition (dashboard.composition). The open dashboard
// follows the choice live; Reset returns to "console".
SectionContainer {
    id: root

    Layout.fillWidth: true
    alignTop: true

    Eyebrow {
        label: qsTr("Layout")
        color: Signal.palette.ink
    }

    ChoiceRow {
        target: Config.dashboard
        key: "align"
        label: qsTr("Position along the top edge")
        defaultValue: "center"
        options: [
            {
                "id": "left",
                "label": qsTr("Left")
            },
            {
                "id": "center",
                "label": qsTr("Centre")
            },
            {
                "id": "right",
                "label": qsTr("Right")
            }
        ]
    }

    SizeSlider {
        target: Config.dashboard
        key: "scale"
        label: qsTr("Dashboard scale")
        from: 0.75
        to: 1.35
        defaultValue: 1.0
        stepSize: 0.05
        decimals: 2
        suffix: "×"
    }

    SizeSlider {
        target: Config.dashboard
        key: "paneWidth"
        label: qsTr("Pane width")
        from: 720
        to: 1400
        defaultValue: 968
        stepSize: 16
        suffix: "px"
    }

    SizeSlider {
        target: Config.dashboard
        key: "columns"
        label: qsTr("Tile grid columns")
        from: 2
        to: 4
        defaultValue: 3
        stepSize: 1
        suffix: ""
    }

    ChoiceRow {
        target: Config.dashboard
        key: "composition"
        label: qsTr("Home composition")
        defaultValue: "console"
        options: [
            {
                "id": "console",
                "label": qsTr("Console")
            },
            {
                "id": "classic",
                "label": qsTr("Classic")
            },
            {
                "id": "compact",
                "label": qsTr("Compact")
            }
        ]
    }

    StyledText {
        Layout.fillWidth: true
        text: Config.dashboard.composition === "classic" ? qsTr("An even grid: station, clock and weather on top, calendar and resources below, the media deck as a strip at the bottom.") : Config.dashboard.composition === "compact" ? qsTr("The even grid without the media deck, for a shorter dashboard.") : qsTr("A broadcast console: the clock with a seconds ruler, the media deck as the tall hero on the right, and a thin weather strip.")
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }
}
