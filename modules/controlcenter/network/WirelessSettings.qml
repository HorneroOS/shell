pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    height: implicitHeight

    required property Session session

    spacing: Appearance.spacing.normal

    SettingsHeader {
        icon: "wifi"
        title: qsTr("Network settings")
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("WiFi status")
        description: qsTr("General WiFi settings")
    }

    SectionContainer {
        ToggleRow {
            label: qsTr("WiFi enabled")
            checked: Network.wifiEnabled
            toggle.onToggled: {
                Network.enableWifi(checked);
            }
        }
    }

    SectionHeader {
        Layout.topMargin: Appearance.spacing.large
        title: qsTr("Network information")
        description: qsTr("Current network connection")
    }

    SectionContainer {
        contentSpacing: Appearance.spacing.small / 2

        PropertyRow {
            label: qsTr("Connected network")
            value: Network.active ? Network.active.ssid : qsTr("Not connected")
        }

        PropertyRow {
            showTopMargin: true
            label: qsTr("Signal strength")
            level: Network.active ? Network.active.strength / 100 : -1
            value: Network.active ? qsTr("%1%").arg(Network.active.strength) : ""
        }

        PropertyRow {
            showTopMargin: true
            label: qsTr("Security")
            value: Network.active ? (Network.active.isSecure ? qsTr("Secured") : qsTr("Open")) : ""
        }

        PropertyRow {
            showTopMargin: true
            label: qsTr("Frequency")
            value: Network.active ? qsTr("%1 MHz").arg(Network.active.frequency) : ""
        }
    }
}
