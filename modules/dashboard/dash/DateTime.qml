import qs.components
import qs.components.controls
import qs.components.widgets
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Clock module: Plex Sans Condensed Medium numerals (the lock-screen
// face, signal-visual-language §4.1), date in Plex Mono. The separator is
// a static colon — nothing blinks. `graduations` adds a seconds ruler
// under the date (console composition): 60 hairline ticks, every fifth
// taller, the elapsed ones in `signal` amber. It steps once per second;
// nothing sweeps. Optionally switches to the OrbitalClockWeather view
// when Config.dashboard.orbitalWeather is enabled.
Item {
    id: root

    property bool graduations: false
    property bool orbitalExpanded: false
    readonly property var nextEv: CalendarEvents.hasEvents ? CalendarEvents.nextEvent() : null

    implicitHeight: root.orbitalExpanded ? orbital.implicitHeight : face.implicitHeight

    Column {
        id: face

        visible: !root.orbitalExpanded
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Appearance.spacing.small

        RowLayout {
            width: parent.width
            spacing: Appearance.spacing.small

            Row {
                spacing: 2

                StyledText {
                    text: Time.hourStr
                    font.family: Appearance.font.family.display
                    font.weight: Font.Medium
                    font.pointSize: Appearance.font.size.display * 0.85
                    font.letterSpacing: -Appearance.font.size.display * 0.85 * 0.015
                    font.features: {
                        "tnum": 1
                    }
                }

                StyledText {
                    text: ":"
                    color: Signal.palette.inkMuted
                    font.family: Appearance.font.family.display
                    font.weight: Font.Medium
                    font.pointSize: Appearance.font.size.display * 0.85
                    font.letterSpacing: -Appearance.font.size.display * 0.85 * 0.015
                }

                StyledText {
                    text: Time.minuteStr
                    font.family: Appearance.font.family.display
                    font.weight: Font.Medium
                    font.pointSize: Appearance.font.size.display * 0.85
                    font.letterSpacing: -Appearance.font.size.display * 0.85 * 0.015
                    font.features: {
                        "tnum": 1
                    }
                }

                StyledText {
                    anchors.baseline: parent.children[0].baseline
                    visible: Config.services.useTwelveHourClock
                    leftPadding: Appearance.spacing.small
                    mono: true
                    text: Time.amPmStr
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                }
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                visible: Config.dashboard.orbitalWeather && Weather.ready
                type: TextButton.Tonal
                text: qsTr("Orbit")
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                Accessible.name: qsTr("Open orbital clock and hourly weather")
                onClicked: root.orbitalExpanded = true
            }
        }

        StyledText {
            mono: true
            text: Time.format("dddd d MMMM yyyy")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
        }

        Row {
            visible: Weather.ready
            spacing: Appearance.spacing.normal

            Row {
                spacing: 4

                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "sun"
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    mono: true
                    tabular: true
                    text: Weather.sunrise
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }

            Row {
                spacing: 4

                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "sunset"
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    mono: true
                    tabular: true
                    text: Weather.sunset
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }
        }

        Row {
            visible: root.graduations
            spacing: 2
            height: 8
            Accessible.ignored: true

            Repeater {
                model: root.graduations ? 60 : 0

                Rectangle {
                    required property int index

                    anchors.bottom: parent.bottom
                    width: 2
                    height: index % 5 === 0 ? 8 : 4
                    color: index <= Time.seconds ? Signal.palette.signal : Signal.palette.rule
                }
            }
        }

        StyledRect {
            id: nextUpChip

            readonly property var ev: root.nextEv
            readonly property string timeLabel: {
                if (!ev)
                    return "";
                if (ev.allDay)
                    return qsTr("All day");
                const start = new Date(ev.startMs);
                const now = new Date();
                const sameDay = start.getFullYear() === now.getFullYear() && start.getMonth() === now.getMonth() && start.getDate() === now.getDate();
                const timePart = Qt.formatDateTime(start, Config.services.useTwelveHourClock ? "h:mm A" : "HH:mm");
                return sameDay ? timePart : `${Time.formatDate(start, "ddd")} ${timePart}`;
            }

            visible: CalendarEvents.hasEvents && ev !== null
            width: parent.width
            implicitHeight: nextUpRow.implicitHeight + 8
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            Accessible.role: Accessible.StaticText
            Accessible.name: ev ? qsTr("Next up: %1, %2").arg(timeLabel).arg(ev.title) : ""

            RowLayout {
                id: nextUpRow

                anchors.fill: parent
                anchors.leftMargin: Appearance.padding.small
                anchors.rightMargin: Appearance.padding.small
                spacing: Appearance.spacing.small

                Rectangle {
                    width: 3
                    height: 14
                    radius: width / 2
                    color: nextUpChip.ev?.calendarColor || Signal.palette.signal
                }

                StyledText {
                    mono: true
                    text: qsTr("Next up")
                    font.pointSize: Appearance.font.size.smaller
                    font.capitalization: Font.AllUppercase
                    color: Signal.palette.inkMuted
                }

                StyledText {
                    mono: true
                    tabular: true
                    text: nextUpChip.timeLabel
                    font.pointSize: Appearance.font.size.smaller
                    color: Signal.palette.signal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: nextUpChip.ev?.title ?? ""
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.ink
                    elide: Text.ElideRight
                }
            }
        }
    }

    ColumnLayout {
        id: orbital

        visible: root.orbitalExpanded
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                type: TextButton.Text
                text: qsTr("Compact")
                horizontalPadding: Appearance.padding.small
                verticalPadding: 2
                Accessible.name: qsTr("Return to compact clock")
                onClicked: root.orbitalExpanded = false
            }
        }

        OrbitalClockWeather {
            Layout.fillWidth: true
            compact: true
            showClock: true
            showMetrics: false
        }
    }
}
