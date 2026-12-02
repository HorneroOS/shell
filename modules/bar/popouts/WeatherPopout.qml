pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.config
import qs.services
import QtQuick
import QtQuick.Layouts

// Anchored bar popout for Weather: OrbitalClockWeather hourly forecast +
// real current metrics (feels like, humidity, wind, sunrise/sunset) and
// explicit Refresh / Dashboard actions.
Item {
    id: root

    required property Item wrapper

    implicitWidth: 360
    implicitHeight: col.implicitHeight

    Component.onCompleted: Weather.refreshIfStale()

    ColumnLayout {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.normal

        OrbitalClockWeather {
            visible: Weather.ready
            Layout.fillWidth: true
            compact: true
            showClock: true
            showMetrics: true
            showCityHeader: false
        }

        // Honest not-ready state when no location, loading, or error
        StyledRect {
            visible: !Weather.ready
            Layout.fillWidth: true
            implicitHeight: emptyCol.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Weather.lastError ? Signal.palette.alert : Signal.palette.rule

            ColumnLayout {
                id: emptyCol

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Glyph {
                        name: Weather.lastError ? "cloud-off" : "cloud-exclamation"
                        color: Weather.lastError ? Signal.palette.alert : Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.large
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Weather.description
                        font.weight: Appearance.font.weight.medium
                        color: Signal.palette.ink
                        wrapMode: Text.WordWrap
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: !Weather.locationConfigured
                        ? qsTr("Choose a city in Settings, Dashboard to enable forecasts.")
                        : (Weather.loading ? qsTr("Fetching current conditions and hourly forecast…") : qsTr("Check your connection or try refreshing."))
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                visible: Weather.ready
                mono: true
                text: qsTr("Feels like %1").arg(Weather.feelsLike)
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
            }

            Item {
                visible: !Weather.ready
                Layout.fillWidth: true
            }

            IconTextButton {
                icon: "refresh"
                text: Weather.loading ? qsTr("Updating…") : qsTr("Refresh")
                type: IconTextButton.Tonal
                enabled: !Weather.loading && Weather.locationConfigured
                opacity: enabled ? 1.0 : 0.5
                onClicked: Weather.reload()
            }

            IconTextButton {
                icon: "dashboard"
                text: qsTr("Dashboard")
                type: IconTextButton.Text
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
