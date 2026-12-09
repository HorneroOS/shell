pragma ComponentBehavior: Bound

import ".."
import "../components"
import "."
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import qs.utils
import QtQuick
import QtQuick.Layouts

DeviceDetails {
    id: root

    required property Session session
    readonly property var network: root.session.network.active

    device: network

    Component.onCompleted: {
        updateDeviceDetails();
        checkSavedProfile();
    }

    onNetworkChanged: {
        connectionUpdateTimer.stop();
        if (root.visible && network && network.ssid) {
            const isActive = network.active || (Network.active && Network.active.ssid === network.ssid);
            if (isActive && !Network.wirelessDeviceDetails)
                connectionUpdateTimer.start();
        }
        updateDeviceDetails();
        checkSavedProfile();
    }

    function checkSavedProfile(): void {
        if (network && network.ssid) {
            Network.loadSavedConnections(() => {});
        }
    }

    Connections {
        target: Network
        function onActiveChanged() {
            updateDeviceDetails();
        }
        function onWirelessDeviceDetailsChanged() {
            if (network && network.ssid) {
                const isActive = network.active || (Network.active && Network.active.ssid === network.ssid);
                if (isActive && Network.wirelessDeviceDetails && Network.wirelessDeviceDetails !== null) {
                    connectionUpdateTimer.stop();
                }
            }
        }
    }

    Timer {
        id: connectionUpdateTimer
        interval: 500
        repeat: true
        running: root.visible && !!(network && network.ssid && (network.active || (Network.active && Network.active.ssid === network.ssid)) && !Network.wirelessDeviceDetails)
        onTriggered: {
            if (network) {
                const isActive = network.active || (Network.active && Network.active.ssid === network.ssid);
                if (isActive) {
                    if (!Network.wirelessDeviceDetails || Network.wirelessDeviceDetails === null) {
                        Network.getWirelessDeviceDetails("", () => {});
                    } else {
                        connectionUpdateTimer.stop();
                    }
                } else {
                    if (Network.wirelessDeviceDetails !== null) {
                        Network.wirelessDeviceDetails = null;
                    }
                    connectionUpdateTimer.stop();
                }
            } else {
                connectionUpdateTimer.stop();
            }
        }
    }

    function updateDeviceDetails(): void {
        if (network && network.ssid) {
            const isActive = network.active || (Network.active && Network.active.ssid === network.ssid);
            if (isActive) {
                Network.getWirelessDeviceDetails("");
            } else {
                Network.wirelessDeviceDetails = null;
            }
        } else {
            Network.wirelessDeviceDetails = null;
        }
    }

    headerComponent: Component {
        ConnectionHeader {
            icon: root.network?.isSecure ? "lock" : "wifi"
            title: root.network?.ssid ?? qsTr("Unknown")
        }
    }

    sections: [
        Component {
            ColumnLayout {
                spacing: Appearance.spacing.normal

                SectionHeader {
                    title: qsTr("Connection status")
                    description: qsTr("Connection settings for this network")
                }

                SectionContainer {
                    ToggleRow {
                        label: qsTr("Connected")
                        checked: root.network?.active ?? false
                        toggle.onToggled: {
                            if (checked) {
                                NetworkConnection.handleConnect(root.network, root.session, null);
                            } else {
                                Network.disconnectFromNetwork();
                            }
                        }
                    }

                    TextButton {
                        Layout.fillWidth: true
                        Layout.topMargin: Appearance.spacing.normal
                        Layout.minimumHeight: Appearance.font.size.normal + Appearance.padding.normal * 2
                        visible: {
                            if (!root.network || !root.network.ssid) {
                                return false;
                            }
                            return Network.hasSavedProfile(root.network.ssid);
                        }
                        inactiveColour: Signal.palette.signalWell
                        inactiveOnColour: Signal.palette.onSignalWell
                        text: qsTr("Forget Network")

                        onClicked: {
                            if (root.network && root.network.ssid) {
                                if (root.network.active) {
                                    Network.disconnectFromNetwork();
                                }
                                Network.forgetNetwork(root.network.ssid);
                            }
                        }
                    }
                }
            }
        },
        Component {
            ColumnLayout {
                spacing: Appearance.spacing.normal

                SectionHeader {
                    title: qsTr("Network properties")
                    description: qsTr("Additional information")
                }

                SectionContainer {
                    contentSpacing: Appearance.spacing.small / 2

                    PropertyRow {
                        label: qsTr("SSID")
                        value: root.network?.ssid ?? qsTr("Unknown")
                    }

                    PropertyRow {
                        showTopMargin: true
                        label: qsTr("BSSID")
                        value: root.network?.bssid ?? qsTr("Unknown")
                    }

                    PropertyRow {
                        showTopMargin: true
                        label: qsTr("Signal strength")
                        level: root.network ? root.network.strength / 100 : -1
                        value: root.network ? qsTr("%1%").arg(root.network.strength) : ""
                    }

                    PropertyRow {
                        showTopMargin: true
                        label: qsTr("Frequency")
                        value: root.network ? qsTr("%1 MHz").arg(root.network.frequency) : ""
                    }

                    PropertyRow {
                        showTopMargin: true
                        label: qsTr("Security")
                        value: root.network ? (root.network.isSecure ? root.network.security : qsTr("Open")) : ""
                    }
                }
            }
        },
        Component {
            ColumnLayout {
                spacing: Appearance.spacing.normal

                SectionHeader {
                    title: qsTr("Connection information")
                    description: qsTr("Network connection details")
                }

                SectionContainer {
                    ConnectionInfoSection {
                        deviceDetails: Network.wirelessDeviceDetails
                    }
                }
            }
        }
    ]
}
