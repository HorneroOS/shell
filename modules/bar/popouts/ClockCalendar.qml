pragma ComponentBehavior: Bound

import "../../dashboard/dash" as Dash
import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.services
import QtQuick
import QtQuick.Layouts

// Anchored bar popout for Clock & Calendar: crisp IBM Plex Mono clock face,
// animated Calendar with directional month navigation and tactile day selection,
// plus a quick link to open the Dashboard.
Item {
    id: root

    required property Item wrapper

    implicitWidth: 288
    implicitHeight: col.implicitHeight

    QtObject {
        id: calState

        property date currentDate: new Date()
    }

    ColumnLayout {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.normal

        // Central IBM Plex Mono time & date header
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: clockRow.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: clockRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.smaller / 2

                    Row {
                        spacing: Appearance.spacing.smaller / 2

                        StyledText {
                            mono: true
                            tabular: true
                            text: `${Time.hourStr}:${Time.minuteStr}`
                            font.pointSize: Appearance.font.size.extraLarge
                            font.weight: Appearance.font.weight.strong
                            color: Signal.palette.ink
                        }

                        StyledText {
                            anchors.baseline: parent.children[0].baseline
                            mono: true
                            tabular: true
                            text: `:${String(Time.seconds).padStart(2, "0")}`
                            font.pointSize: Appearance.font.size.normal
                            color: Signal.palette.signal
                        }

                        StyledText {
                            visible: Config.services.useTwelveHourClock && Time.amPmStr !== ""
                            anchors.baseline: parent.children[0].baseline
                            leftPadding: Appearance.padding.small / 2
                            mono: true
                            text: Time.amPmStr
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkMuted
                        }
                    }

                    StyledText {
                        mono: true
                        text: Time.format("dddd, d MMMM yyyy").toUpperCase()
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
        }

        Dash.Calendar {
            id: calendar

            Layout.fillWidth: true
            state: calState
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                mono: true
                text: calendar.selectedDate.toLocaleDateString(Qt.locale(), "ddd d MMM yyyy")
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
            }

            IconTextButton {
                icon: "dashboard"
                text: qsTr("Dashboard")
                type: IconTextButton.Tonal
                onClicked: {
                    const v = Visibilities.getForActive();
                    if (v)
                        v.dashboard = true;
                    root.wrapper.close();
                }
            }
        }
    }
}
