import qs.components
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import QtQuick
import QtQuick.Layouts

// Weather module. Shows what the weather service has; with no location or
// no forecast it says so instead of drawing placeholder numbers. `strip`
// lays it out on one thin line (the console composition); full card mode
// showcases OrbitalClockWeather and real solar/wind/humidity metrics.
Item {
    id: root

    property bool strip: false
    readonly property bool live: Weather.ready

    implicitHeight: strip ? stripRow.implicitHeight : (root.live ? orbitalCard.implicitHeight : readout.implicitHeight)

    Component.onCompleted: Weather.refreshIfStale()

    RowLayout {
        id: stripRow

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: root.strip
        spacing: Appearance.spacing.normal

        Glyph {
            Layout.alignment: Qt.AlignVCenter
            name: Weather.icon
            color: Weather.lastError && !root.live ? Signal.palette.alert : root.live ? Signal.palette.cue : Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.large
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: root.live ? Weather.temp : "\u2014"
            color: root.live ? Signal.palette.ink : Signal.palette.inkMuted
            font.family: Appearance.font.family.display
            font.weight: Font.Medium
            font.pointSize: Appearance.font.size.larger
        }

        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: root.live ? Weather.description : Weather.lastError ? qsTr("Weather unavailable") : qsTr("Set a location in Settings")
            color: Signal.palette.inkMuted
            elide: Text.ElideRight
        }

        Row {
            visible: root.live
            Layout.alignment: Qt.AlignVCenter
            spacing: Appearance.spacing.normal

            StyledText {
                mono: true
                tabular: true
                text: `${Weather.humidity}%`
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                visible: Weather.windSpeed > 0
                mono: true
                tabular: true
                text: `${Math.round(Weather.windSpeed)} km/h`
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                mono: true
                tabular: true
                text: `${Weather.sunrise}–${Weather.sunset}`
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }
    }

    OrbitalClockWeather {
        id: orbitalCard

        visible: !root.strip && root.live
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        compact: true
        showClock: true
        showMetrics: true
    }

    RowLayout {
        id: readout

        visible: !root.strip && !root.live

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Appearance.spacing.large

        Glyph {
            Layout.alignment: Qt.AlignVCenter

            name: Weather.icon
            color: Weather.lastError && !root.live ? Signal.palette.alert : root.live ? Signal.palette.cue : Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.display * 0.8
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Appearance.spacing.small

            StyledText {
                text: root.live ? Weather.temp : "\u2014"
                color: root.live ? Signal.palette.ink : Signal.palette.inkMuted
                font.family: Appearance.font.family.display
                font.weight: Font.Medium
                font.pointSize: Appearance.font.size.extraLarge * 1.3
            }

            StyledText {
                Layout.fillWidth: true

                text: root.live ? Weather.description : Weather.lastError ? qsTr("Weather unavailable") : qsTr("Set a location in Settings")
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }
}
