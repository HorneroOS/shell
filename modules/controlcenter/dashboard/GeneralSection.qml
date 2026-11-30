import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

SectionContainer {
    id: root

    required property var rootItem

    Layout.fillWidth: true
    alignTop: true

    Eyebrow {
        label: qsTr("General Settings")
        color: Signal.palette.ink
    }

    SwitchRow {
        label: qsTr("Enabled")
        checked: root.rootItem.enabled
        onToggled: checked => {
            root.rootItem.enabled = checked;
            root.rootItem.saveConfig();
        }
    }

    SwitchRow {
        label: qsTr("Show on hover")
        checked: root.rootItem.showOnHover
        onToggled: checked => {
            root.rootItem.showOnHover = checked;
            root.rootItem.saveConfig();
        }
    }

    SwitchRow {
        label: qsTr("Orbital clock & hourly weather")
        checked: root.rootItem.orbitalWeather
        onToggled: checked => {
            root.rootItem.orbitalWeather = checked;
            root.rootItem.saveConfig();
        }
    }

    SwitchRow {
        label: qsTr("12-hour clock (AM/PM)")
        checked: root.rootItem.useTwelveHourClock
        onToggled: checked => {
            root.rootItem.useTwelveHourClock = checked;
            root.rootItem.saveConfig();
        }
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small

        StyledText {
            text: qsTr("Temperature Units")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
        }

        SwitchRow {
            label: qsTr("Use Fahrenheit for weather")
            checked: root.rootItem.useFahrenheit
            onToggled: checked => {
                root.rootItem.useFahrenheit = checked;
                root.rootItem.saveConfig();
            }
        }

        SwitchRow {
            label: qsTr("Use Fahrenheit for performance")
            checked: root.rootItem.useFahrenheitPerformance
            onToggled: checked => {
                root.rootItem.useFahrenheitPerformance = checked;
                root.rootItem.saveConfig();
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            StyledText {
                text: qsTr("Weather location")
                font.pointSize: Appearance.font.size.normal
            }

            Item {
                Layout.fillWidth: true
            }

            StyledTextField {
                implicitWidth: 180
                placeholderText: qsTr("City or lat,lon")
                text: Config.services.weatherLocation
                onEditingFinished: {
                    const normalized = text.trim();
                    if (normalized !== Config.services.weatherLocation) {
                        Config.services.weatherLocation = normalized;
                        Config.save();
                    }
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        textFormat: Text.StyledText
        text: qsTr("Weather stays offline until you enter a location. City search and forecasts use Open-Meteo over HTTPS. When you enter coordinates, they are also sent to OpenStreetMap to find the city name. Clear the field to stop requests. <a href=\"https://www.openstreetmap.org/copyright\">© OpenStreetMap contributors</a>")
        wrapMode: Text.WordWrap
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        linkColor: Signal.palette.signal

        onLinkActivated: link => Quickshell.execDetached(["app2unit", "-O", "--", link])
    }

    StyledText {
        Layout.fillWidth: true
        visible: Weather.locationConfigured
        text: Weather.loading ? qsTr("Looking up weather…") : Weather.lastError || Weather.city
        wrapMode: Text.WordWrap
        color: Weather.lastError ? Signal.palette.alert : Signal.palette.inkMuted
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.normal

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Update interval")
            value: root.rootItem.updateInterval
            from: 100
            to: 10000
            stepSize: 100
            suffix: "ms"
            validator: IntValidator { bottom: 100; top: 10000 }
            formatValueFunction: (val) => Math.round(val).toString()
            parseValueFunction: (text) => parseInt(text)

            onValueModified: (newValue) => {
                root.rootItem.updateInterval = Math.round(newValue);
                root.rootItem.saveConfig();
            }
        }

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Sensor update interval")
            value: root.rootItem.sensorInterval
            from: 500
            to: 30000
            stepSize: 500
            suffix: "ms"
            validator: IntValidator { bottom: 500; top: 30000 }
            formatValueFunction: (val) => Math.round(val).toString()
            parseValueFunction: (text) => parseInt(text)

            onValueModified: (newValue) => {
                root.rootItem.sensorInterval = Math.round(newValue);
                root.rootItem.saveConfig();
            }
        }

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Disk usage update interval")
            value: root.rootItem.diskInterval
            from: 1000
            to: 300000
            stepSize: 1000
            suffix: "ms"
            validator: IntValidator { bottom: 1000; top: 300000 }
            formatValueFunction: (val) => Math.round(val).toString()
            parseValueFunction: (text) => parseInt(text)

            onValueModified: (newValue) => {
                root.rootItem.diskInterval = Math.round(newValue);
                root.rootItem.saveConfig();
            }
        }

        SliderInput {
            Layout.fillWidth: true

            label: qsTr("Drag threshold")
            value: root.rootItem.dragThreshold
            from: 0
            to: 100
            suffix: "px"
            validator: IntValidator { bottom: 0; top: 100 }
            formatValueFunction: (val) => Math.round(val).toString()
            parseValueFunction: (text) => parseInt(text)

            onValueModified: (newValue) => {
                root.rootItem.dragThreshold = Math.round(newValue);
                root.rootItem.saveConfig();
            }
        }
    }
}
