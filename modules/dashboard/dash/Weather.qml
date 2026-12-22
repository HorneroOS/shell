import "../../popoutlookup.js" as PopoutLookup
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import Quickshell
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

    function openWeatherConfig(): void {
        const focusedName = Compositor.focusedOutputName || Quickshell.screens[0]?.name || "";
        const targetScreen = Quickshell.screens.find(s => s.name === focusedName) ?? Quickshell.screens[0] ?? null;
        const barSet = targetScreen ? Visibilities.bars.get(targetScreen) : null;
        if (barSet && barSet.popouts) {
            const target = PopoutLookup.findPopoutAnchor(barSet, "weather");
            if (target) {
                const v = Visibilities.getForActive();
                if (v)
                    v.dashboard = false;
                barSet.popouts.openFor("weather", target.anchor, target.owner, "keyboard");
                return;
            }
        }
        ShellActions.run("settings");
    }

    implicitHeight: strip ? stripRow.implicitHeight : (root.live ? orbitalCard.implicitHeight : readout.implicitHeight)

    Component.onCompleted: Weather.refreshIfStale()

    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Weather summary")

    Interactive {
        visible: !root.live && !Weather.locationConfigured
        disabled: !visible
        z: 1
        radius: Appearance.rounding.small
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Configure weather location")
        onClicked: root.openWeatherConfig()
    }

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
            Accessible.role: Accessible.StaticText
            Accessible.name: root.live ? qsTr("Temperature %1").arg(Weather.temp) : qsTr("Temperature unavailable")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: root.live ? Weather.description : Weather.lastError ? qsTr("Weather unavailable") : qsTr("Set a location to enable forecasts")
            color: Signal.palette.inkMuted
            elide: Text.ElideRight
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }

        StyledRect {
            visible: root.live && Weather.cachedOffline
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: stripOfflineRow.implicitWidth + Appearance.padding.small * 2
            implicitHeight: stripOfflineRow.implicitHeight + 4
            radius: Appearance.rounding.small
            color: Signal.palette.alertWell
            border.width: 1
            border.color: Signal.palette.alert

            Accessible.role: Accessible.StaticText
            Accessible.name: qsTr("Cached · offline")

            Row {
                id: stripOfflineRow

                anchors.centerIn: parent
                spacing: 4

                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "cloud-off"
                    font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                    color: Signal.palette.onAlertWell
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    mono: true
                    text: qsTr("Cached · offline")
                    font.pointSize: Math.max(8, Appearance.font.size.small - 1)
                    color: Signal.palette.onAlertWell
                }
            }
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
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Humidity %1 percent").arg(Weather.humidity)
            }

            StyledText {
                visible: Weather.windSpeed > 0
                mono: true
                tabular: true
                text: Weather.formatWind(Weather.windSpeed)
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Wind %1").arg(Weather.formatWind(Weather.windSpeed))
            }

            StyledText {
                mono: true
                tabular: true
                text: `${Weather.sunrise}–${Weather.sunset}`
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Sunrise %1, sunset %2").arg(Weather.sunrise).arg(Weather.sunset)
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

                text: root.live ? Weather.description : Weather.lastError ? qsTr("Weather unavailable") : qsTr("Click to configure weather location")
                color: !root.live && !Weather.locationConfigured ? Signal.palette.signal : Signal.palette.inkMuted
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
    }
}
