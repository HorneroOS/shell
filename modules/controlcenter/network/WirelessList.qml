pragma ComponentBehavior: Bound

import ".."
import "../components"
import "."
import qs.components
import qs.components.controls
import qs.components.containers
import qs.components.effects
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick
import QtQuick.Layouts

DeviceList {
    id: root

    required property Session session

    title: qsTr("Networks (%1)").arg(Network.networks.length)
    description: qsTr("All available WiFi networks")
    activeItem: session.network.active

    titleSuffix: Component {
        StyledText {
            visible: Network.scanning
            text: qsTr("Scanning...")
            color: Signal.palette.signal
            font.pointSize: Appearance.font.size.small
        }
    }

    model: ScriptModel {
        values: [...Network.networks].sort((a, b) => {
            if (a.active !== b.active)
                return b.active - a.active;
            return b.strength - a.strength;
        })
    }

    headerComponent: Component {
        RowLayout {
            spacing: Appearance.spacing.smaller

            Eyebrow {
                label: qsTr("Settings")
                color: Signal.palette.ink
            }

            Item {
                Layout.fillWidth: true
            }

            ToggleButton {
                toggled: Network.wifiEnabled
                icon: "wifi"
                accent: "phosphor"
                iconSize: Appearance.font.size.normal
                horizontalPadding: Appearance.padding.normal
                verticalPadding: Appearance.padding.smaller
                tooltip: qsTr("Toggle Wi-Fi")

                onClicked: {
                    Network.toggleWifi(null);
                }
            }

            ToggleButton {
                toggled: Network.scanning
                icon: "wifi"
                accent: "cue"
                iconSize: Appearance.font.size.normal
                horizontalPadding: Appearance.padding.normal
                verticalPadding: Appearance.padding.smaller
                tooltip: qsTr("Scan for networks")

                onClicked: {
                    Network.rescanWifi();
                }
            }

            ToggleButton {
                toggled: !root.session.network.active
                icon: "settings"
                accent: "signal"
                iconSize: Appearance.font.size.normal
                horizontalPadding: Appearance.padding.normal
                verticalPadding: Appearance.padding.smaller
                tooltip: qsTr("Wireless settings")

                onClicked: {
                    if (root.session.network.active)
                        root.session.network.active = null;
                    else {
                        root.session.network.active = root.view.model.get(0)?.modelData ?? null;
                    }
                }
            }
        }
    }

    delegate: Component {
        StyledRect {
            required property var modelData

            width: ListView.view ? ListView.view.width : undefined

            color: root.activeItem === modelData ? Signal.palette.signalWell : "transparent"
            radius: 0

            OnAirBar {
                edge: "left"
                active: root.activeItem === modelData
            }

            Accessible.role: Accessible.Button
            Accessible.name: (modelData.ssid || qsTr("Unknown")) + (modelData.active ? qsTr(", connected") : "")

            Interactive {
                function onClicked(): void {
                    root.session.network.active = modelData;
                    if (modelData && modelData.ssid) {
                        root.checkSavedProfileForNetwork(modelData.ssid);
                    }
                }
            }

            RowLayout {
                id: rowLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Appearance.padding.normal

                spacing: Appearance.spacing.normal

                StyledRect {
                    implicitWidth: implicitHeight
                    implicitHeight: icon.implicitHeight + Appearance.padding.normal * 2

                    radius: Appearance.rounding.small
                    color: modelData.active ? Signal.palette.signalWell : "transparent"

                    Glyph {
                        id: icon

                        anchors.centerIn: parent
                        name: Icons.getNetworkIcon(modelData.strength, modelData.isSecure)
                        font.pointSize: Appearance.font.size.large
                        color: modelData.active ? Signal.palette.onSignalWell : Signal.palette.ink
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true

                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        maximumLineCount: 1

                        text: modelData.ssid || qsTr("Unknown")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.smaller

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (modelData.active)
                                    return qsTr("Connected");
                                if (modelData.isSecure && modelData.security && modelData.security.length > 0) {
                                    return modelData.security;
                                }
                                if (modelData.isSecure)
                                    return qsTr("Secured");
                                return qsTr("Open");
                            }
                            color: modelData.active ? Signal.palette.signal : Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                            font.weight: modelData.active ? 500 : 400
                            elide: Text.ElideRight
                        }
                    }
                }

                ColumnLayout {
                    spacing: 2

                    SegmentMeter {
                        Layout.alignment: Qt.AlignRight
                        count: 5
                        segmentThickness: 5
                        segmentLength: 10
                        value: modelData.strength / 100
                        threshold: 1.1
                        accessibleName: qsTr("Signal of %1").arg(modelData.ssid || qsTr("Unknown"))
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignRight
                        mono: true
                        text: qsTr("%1 %").arg(modelData.strength)
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        Accessible.ignored: true
                    }
                }

                StyledRect {
                    implicitWidth: implicitHeight
                    implicitHeight: Math.max(24, connectIcon.implicitHeight + Appearance.padding.smaller * 2)

                    radius: Appearance.rounding.small
                    color: Qt.alpha(Signal.palette.signalWell, modelData.active ? 1 : 0)

                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.active ? qsTr("Disconnect") : qsTr("Connect")

                    Interactive {
                        function onClicked(): void {
                            if (modelData.active) {
                                Network.disconnectFromNetwork();
                            } else {
                                NetworkConnection.handleConnect(modelData, root.session, null);
                            }
                        }
                    }

                    Glyph {
                        id: connectIcon

                        anchors.centerIn: parent
                        name: modelData.active ? "link-off" : "link"
                        color: modelData.active ? Signal.palette.onSignalWell : Signal.palette.ink
                    }
                }
            }

            implicitHeight: rowLayout.implicitHeight + Appearance.padding.normal * 2
        }
    }

    onItemSelected: function (item) {
        session.network.active = item;
        if (item && item.ssid) {
            checkSavedProfileForNetwork(item.ssid);
        }
    }

    function checkSavedProfileForNetwork(ssid: string): void {
        if (ssid && ssid.length > 0) {
            Network.loadSavedConnections(() => {});
        }
    }
}
