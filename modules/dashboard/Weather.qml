pragma ComponentBehavior: Bound

import "weather"
import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services
import qs.config
import qs.modules.instruments as Instruments
import Quickshell
import QtQuick
import QtQuick.Layouts

// Weather tab (Signal Bezel): current conditions as readouts, the next 24
// hours as a chart (with accessible tabular fallback), then a seven-day row
// of fixed cells. Every state is a plain statement — no location, loading,
// error — never a placeholder forecast and no skeleton pulse.
Item {
    id: root

    property int paneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * Math.max(0.75, Math.min(1.35, Config.dashboard.scale)))

    implicitWidth: paneWidth
    implicitHeight: Weather.ready ? layout.implicitHeight : notice.implicitHeight

    // Stale data stays on screen while a background refresh runs.
    readonly property bool isLoading: Weather.locationConfigured && !Weather.ready && (Weather.loading || !Weather.lastError)
    readonly property bool isError: Weather.locationConfigured && !Weather.loading && !!Weather.lastError && !Weather.ready

    function parseDate(raw: string): date {
        if (typeof raw === "string" && /^\d{4}-\d{2}-\d{2}$/.test(raw))
            return new Date(raw + "T12:00:00");
        return new Date(raw);
    }

    Component.onCompleted: Weather.refreshIfStale()

    Accessible.role: Accessible.Grouping
    Accessible.name: qsTr("Weather dashboard")

    // Not-ready states share one frame.
    Instruments.Frame {
        id: notice

        anchors.left: parent.left
        anchors.right: parent.right
        visible: !Weather.ready
        implicitHeight: headerHeight + noticeBody.implicitHeight + 16
        channel: "01"
        title: qsTr("Weather")
        context: root.isLoading ? qsTr("loading") : root.isError ? qsTr("error") : qsTr("no location")
        contextColor: root.isError ? Signal.palette.alert : Signal.palette.inkMuted

        Accessible.role: Accessible.StaticText
        Accessible.name: `${noticeHeading.text}. ${noticeDetail.text}`

        RowLayout {
            id: noticeBody

            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Appearance.spacing.large

            Glyph {
                name: root.isError ? "cloud-off" : "cloud-exclamation"
                color: root.isError ? Signal.palette.alert : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.display * 0.8
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledText {
                    id: noticeHeading

                    text: root.isLoading ? qsTr("Loading forecast") : root.isError ? (Weather.lastError || qsTr("Weather unavailable")) : qsTr("Set a location")
                    font.pointSize: Appearance.font.size.large
                }

                StyledText {
                    id: noticeDetail

                    Layout.fillWidth: true

                    text: root.isLoading ? qsTr("Waiting for the weather service.") : root.isError ? qsTr("Check the network connection, or choose another city in Settings, Dashboard.") : qsTr("Choose a city in Settings, Dashboard. Weather is off until then.")
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        visible: Weather.ready
        spacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Instruments.Frame {
                Layout.preferredWidth: 356
                Layout.fillHeight: true
                implicitHeight: headerHeight + orbitBody.implicitHeight + 16
                channel: "01"
                title: qsTr("Now")
                context: Weather.city

                OrbitalClockWeather {
                    id: orbitBody

                    anchors.left: parent.left
                    anchors.right: parent.right
                    compact: true
                    showClock: true
                    showMetrics: false
                    showCityHeader: false
                }
            }

            Instruments.Frame {
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: headerHeight + condCol.implicitHeight + 16
                channel: "02"
                title: qsTr("Conditions")
                context: Time.format("ddd d MMM")

                ColumnLayout {
                    id: condCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: Appearance.spacing.small

                    StyledRect {
                        visible: Weather.cachedOffline
                        Layout.fillWidth: true
                        implicitHeight: offlineRow.implicitHeight + Appearance.padding.small * 2
                        radius: Appearance.rounding.small
                        color: Signal.palette.alertWell
                        border.width: 1
                        border.color: Signal.palette.alert

                        Accessible.role: Accessible.StaticText
                        Accessible.name: qsTr("Cached · offline")

                        RowLayout {
                            id: offlineRow

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Appearance.padding.small
                            anchors.rightMargin: Appearance.padding.small
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: "cloud-off"
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.onAlertWell
                            }

                            StyledText {
                                Layout.fillWidth: true
                                mono: true
                                text: qsTr("Cached · offline")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.onAlertWell
                            }
                        }
                    }

                    GridLayout {
                        id: condBody

                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: Appearance.spacing.normal
                        rowSpacing: Appearance.spacing.normal

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Humidity")
                            value: String(Weather.humidity)
                            unit: "%"
                        }

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Feels like")
                            value: Weather.feelsLike
                        }

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Wind")
                            value: Weather.windSpeed > 0 ? String(Config.services.useFahrenheit ? Math.round(Weather.windSpeed * 0.621371) : Math.round(Weather.windSpeed)) : ""
                            unit: Weather.windUnit
                        }

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Sunrise")
                            value: Weather.sunrise
                        }

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Sunset")
                            value: Weather.sunset
                        }

                        Instruments.Readout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            label: qsTr("Condition")
                            value: Weather.description
                        }
                    }
                }
            }
        }

        Instruments.Frame {
            Layout.fillWidth: true
            visible: Weather.hourlyForecast && Weather.hourlyForecast.length > 1
            implicitHeight: headerHeight + hourlyHost.implicitHeight + 16
            channel: "03"
            title: qsTr("Hourly forecast")
            context: qsTr("next 24 h")

            ColumnLayout {
                id: hourlyHost

                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Appearance.spacing.small

                RowLayout {
                    id: hourlyControlsRow

                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        mono: true
                        text: hourlyModeSwitch.currentIndex === 0 ? qsTr("24-hour temperature curve") : qsTr("24-hour forecast table")
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                        Accessible.role: Accessible.StaticText
                        Accessible.name: text
                    }

                    SegmentedControl {
                        id: hourlyModeSwitch

                        model: [qsTr("Chart"), qsTr("Table")]
                        currentIndex: 0
                        accessibleName: qsTr("Hourly forecast view")
                    }
                }

                HourlyChart {
                    id: hourly

                    visible: hourlyModeSwitch.currentIndex === 0
                    Layout.fillWidth: true
                    entries: Weather.hourlyForecast ? Weather.hourlyForecast.slice(0, 24) : []
                }

                StyledRect {
                    visible: hourlyModeSwitch.currentIndex === 1
                    Layout.fillWidth: true
                    implicitHeight: hourlyTableCol.implicitHeight + Appearance.padding.small * 2
                    radius: Appearance.rounding.small
                    color: Signal.palette.sunken
                    border.width: 1
                    border.color: Signal.palette.rule

                    ColumnLayout {
                        id: hourlyTableCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Appearance.padding.small
                        spacing: Appearance.spacing.smaller

                        RowLayout {
                            id: hourlyTableHeader

                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.preferredWidth: 72
                                mono: true
                                text: qsTr("Time")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.fillWidth: true
                                mono: true
                                text: qsTr("Condition")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.preferredWidth: 68
                                horizontalAlignment: Text.AlignRight
                                mono: true
                                text: qsTr("Temp")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.preferredWidth: 68
                                horizontalAlignment: Text.AlignRight
                                mono: true
                                text: qsTr("Precip")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.preferredWidth: 96
                                horizontalAlignment: Text.AlignRight
                                mono: true
                                text: qsTr("Wind")
                                font.pointSize: Appearance.font.size.smaller
                                color: Signal.palette.inkMuted
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: Signal.palette.rule
                        }

                        ListView {
                            id: hourlyTableList

                            Layout.fillWidth: true
                            implicitHeight: Math.min(contentHeight, 220)
                            clip: true
                            spacing: 2
                            model: hourly.entries

                            Accessible.role: Accessible.List
                            Accessible.name: qsTr("Hourly forecast table")

                            delegate: StyledRect {
                                id: tableEntry

                                required property int index
                                required property var modelData

                                readonly property string timeStr: hourly.hourLabel(modelData, index)
                                readonly property string condStr: Weather.getWeatherCondition(modelData.weatherCode)
                                readonly property string tempStr: {
                                    const t = Config.services.useFahrenheit ? modelData.tempF : modelData.tempC;
                                    return t !== undefined && t !== null ? (Math.round(Number(t)) + (Config.services.useFahrenheit ? "°F" : "°C")) : "\u2014";
                                }
                                readonly property string precipStr: modelData.precipProb !== undefined && modelData.precipProb !== null ? `${Math.round(Number(modelData.precipProb))}%` : "\u2014"
                                readonly property string windStr: {
                                    if (modelData.windSpeed === undefined || modelData.windSpeed === null)
                                        return "\u2014";
                                    const w = Number(modelData.windSpeed);
                                    if (w <= 0)
                                        return `0 ${Weather.windUnit}`;
                                    return Weather.formatWind(w);
                                }

                                width: ListView.view.width
                                implicitHeight: tableEntryLayout.implicitHeight + 8
                                radius: Appearance.rounding.small
                                color: tableEntry.index === 0 ? Signal.palette.raised : "transparent"

                                Accessible.role: Accessible.ListItem
                                Accessible.name: qsTr("%1, %2, %3, precipitation %4, wind %5").arg(tableEntry.timeStr).arg(tableEntry.condStr).arg(tableEntry.tempStr).arg(tableEntry.precipStr).arg(tableEntry.windStr)

                                RowLayout {
                                    id: tableEntryLayout

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: Appearance.padding.small
                                    anchors.rightMargin: Appearance.padding.small
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        Layout.preferredWidth: 72
                                        mono: true
                                        tabular: true
                                        text: tableEntry.timeStr
                                        font.pointSize: Appearance.font.size.small
                                        font.weight: tableEntry.index === 0 ? Appearance.font.weight.strong : Appearance.font.weight.regular
                                        color: tableEntry.index === 0 ? Signal.palette.signal : Signal.palette.ink
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Appearance.spacing.small

                                        Glyph {
                                            name: tableEntry.modelData.icon ?? "cloud"
                                            font.pointSize: Appearance.font.size.normal
                                            color: Signal.palette.cue
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: tableEntry.condStr
                                            font.pointSize: Appearance.font.size.small
                                            color: Signal.palette.ink
                                            elide: Text.ElideRight
                                        }
                                    }

                                    StyledText {
                                        Layout.preferredWidth: 68
                                        horizontalAlignment: Text.AlignRight
                                        mono: true
                                        tabular: true
                                        text: tableEntry.tempStr
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.ink
                                    }

                                    StyledText {
                                        Layout.preferredWidth: 68
                                        horizontalAlignment: Text.AlignRight
                                        mono: true
                                        tabular: true
                                        text: tableEntry.precipStr
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.cue
                                    }

                                    StyledText {
                                        Layout.preferredWidth: 96
                                        horizontalAlignment: Text.AlignRight
                                        mono: true
                                        tabular: true
                                        text: tableEntry.windStr
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Instruments.Frame {
            Layout.fillWidth: true
            visible: forecastRepeater.count > 0
            implicitHeight: headerHeight + forecastRow.implicitHeight + 16
            channel: "04"
            title: qsTr("7-day forecast")

            RowLayout {
                id: forecastRow

                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Appearance.spacing.small

                Repeater {
                    id: forecastRepeater

                    model: Weather.forecast

                    Rectangle {
                        id: forecastItem

                        required property int index
                        required property var modelData

                        readonly property string dayName: forecastItem.index === 0 ? qsTr("Today") : Time.formatDate(root.parseDate(forecastItem.modelData.date), "ddd")
                        readonly property string dateName: Time.formatDate(root.parseDate(forecastItem.modelData.date), "MMM d")
                        readonly property string tempRange: Config.services.useFahrenheit ? forecastItem.modelData.maxTempF + "° / " + forecastItem.modelData.minTempF + "°" : forecastItem.modelData.maxTempC + "° / " + forecastItem.modelData.minTempC + "°"

                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: forecastItemColumn.implicitHeight + Appearance.padding.normal * 2

                        radius: Appearance.rounding.small
                        color: forecastItem.index === 0 ? Signal.palette.raised : "transparent"
                        border.width: 1
                        border.color: Signal.palette.rule

                        Accessible.role: Accessible.StaticText
                        Accessible.name: `${forecastItem.dayName} ${forecastItem.dateName}, ${Weather.getWeatherCondition(forecastItem.modelData.weatherCode)}, ${forecastItem.tempRange}`

                        // Today is marked by fill and the on-air bar, not
                        // by colour alone.
                        OnAirBar {
                            edge: "top"
                            active: forecastItem.index === 0
                        }

                        ColumnLayout {
                            id: forecastItemColumn

                            anchors.centerIn: parent
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                mono: true
                                text: forecastItem.dayName
                                font.pointSize: Appearance.font.size.small
                                font.capitalization: Font.AllUppercase
                                font.letterSpacing: Appearance.font.size.small * 0.08
                                color: forecastItem.index === 0 ? Signal.palette.ink : Signal.palette.inkMuted
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: forecastItem.dateName
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }

                            Glyph {
                                Layout.alignment: Qt.AlignHCenter
                                name: forecastItem.modelData.icon
                                font.pointSize: Appearance.font.size.extraLarge
                                color: Signal.palette.cue
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                mono: true
                                text: forecastItem.tempRange
                                font.pointSize: Appearance.font.size.small
                            }
                        }
                    }
                }
            }
        }

        // Data attribution (required by the Open-Meteo and OpenStreetMap
        // licences) as a quiet footer. StyledText, not MarkdownText: Qt
        // ignores linkColor for Markdown, which rendered default-blue links.
        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Appearance.spacing.small
            textFormat: Text.StyledText
            text: qsTr("Weather: <a href=\"https://open-meteo.com/\">Open-Meteo</a> · Geocoding: <a href=\"https://www.openstreetmap.org/copyright\">© OpenStreetMap contributors</a>")
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            linkColor: Signal.palette.inkMuted
            onLinkActivated: link => Quickshell.execDetached(["app2unit", "-O", "--", link])
        }
    }
}
