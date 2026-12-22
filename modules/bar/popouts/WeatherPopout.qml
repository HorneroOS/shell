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

    property bool editingLocation: false

    implicitWidth: 360
    implicitHeight: col.implicitHeight

    function applyLocation(): void {
        const next = locationField.text.trim();
        if (next.length === 0)
            return;
        Config.services.weatherLocation = next;
        Config.save();
        Weather.reload();
        root.editingLocation = false;
    }

    Component.onCompleted: Weather.refreshIfStale()
    onVisibleChanged: {
        if (!visible)
            root.editingLocation = false;
    }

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
                        ? qsTr("Enter a city name or coordinates below to enable forecasts.")
                        : (Weather.loading ? qsTr("Fetching current conditions and hourly forecast…") : qsTr("Check your connection or try refreshing."))
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }
        }

        // Inline location setter (visible when unconfigured or editing)
        RowLayout {
            visible: !Weather.locationConfigured || root.editingLocation
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: Math.max(32, locationField.implicitHeight + Appearance.padding.small)
                radius: Appearance.rounding.small
                color: Signal.palette.sunken
                border.width: 1
                border.color: locationField.activeFocus ? Signal.palette.focus : Signal.palette.rule

                StyledTextField {
                    id: locationField

                    anchors.fill: parent
                    anchors.leftMargin: Appearance.padding.small
                    anchors.rightMargin: Appearance.padding.small
                    verticalAlignment: TextInput.AlignVCenter
                    placeholderText: qsTr("City or lat,lon")
                    text: Config.services.weatherLocation
                    Accessible.name: qsTr("Weather location")
                    onAccepted: root.applyLocation()
                }
            }

            TextButton {
                text: qsTr("Apply")
                disabled: locationField.text.trim().length === 0
                onClicked: root.applyLocation()
            }

            TextButton {
                visible: Weather.locationConfigured && root.editingLocation
                text: qsTr("Cancel")
                type: TextButton.Text
                onClicked: root.editingLocation = false
            }
        }

        // Temperature unit toggle (°C | °F) + quick actions
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            SegmentedControl {
                accessibleName: qsTr("Temperature unit")
                controlled: true
                model: [qsTr("°C"), qsTr("°F")]
                currentIndex: Config.services.useFahrenheit ? 1 : 0
                onActivated: index => {
                    const useF = index === 1;
                    if (Config.services.useFahrenheit !== useF) {
                        Config.services.useFahrenheit = useF;
                        Config.save();
                    }
                }
            }

            IconTextButton {
                visible: Weather.locationConfigured && !root.editingLocation
                icon: "map-pin"
                text: qsTr("City")
                type: IconTextButton.Tonal
                onClicked: {
                    locationField.text = Config.services.weatherLocation;
                    root.editingLocation = true;
                    locationField.forceActiveFocus();
                }
            }

            Item {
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

        StyledText {
            visible: Weather.ready
            Layout.fillWidth: true
            mono: true
            text: qsTr("Feels like %1").arg(Weather.feelsLike)
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            wrapMode: Text.WordWrap
        }
    }
}
