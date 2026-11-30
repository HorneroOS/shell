pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Bluetooth
import QtQuick
import QtQuick.Layouts
import "../../controlcenter/network"

ColumnLayout {
    id: root

    required property Item wrapper
    readonly property var adapter: Bluetooth.defaultAdapter ?? null
    readonly property bool hasAdapter: adapter !== null
    readonly property bool adapterEnabled: adapter?.enabled ?? false
    readonly property bool discovering: adapter?.discovering ?? false
    readonly property var sortedDevices: [...Bluetooth.devices.values].sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || (a.name || a.address || "").localeCompare(b.name || b.address || ""))
    readonly property BluetoothDevice primaryDevice: sortedDevices.find(d => d.connected) ?? null
    readonly property var radarNodes: {
        if (!root.adapterEnabled)
            return [];
        const list = root.sortedDevices.slice(0, 6);
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const dev = list[i];
            const angle = (i * 60 + 24) % 360;
            const distance = dev.connected ? 0.34 : dev.bonded ? 0.62 : 0.86;
            out.push({
                angle: angle,
                distance: distance,
                active: dev.connected,
                color: dev.connected ? Signal.palette.signal : (dev.bonded ? Signal.palette.cue : Signal.palette.inkMuted),
                label: dev.name || dev.address || qsTr("Unknown"),
                device: dev
            });
        }
        return out;
    }
    readonly property string deviceStatus: {
        if (!root.hasAdapter)
            return qsTr("No Bluetooth adapter found");
        if (!root.adapter.enabled)
            return qsTr("Turn on Bluetooth to find nearby devices");
        if (root.adapter.discovering)
            return qsTr("Looking for nearby devices…");
        const devices = Bluetooth.devices.values;
        if (devices.length > 0) {
            const connected = devices.filter(d => d.connected).length;
            if (connected > 0)
                return qsTr("%n device(s) available, %1 connected", "", devices.length).arg(connected);
            return qsTr("%n device(s) available", "", devices.length);
        }
        return qsTr("No nearby devices. Turn on Discovering to search.");
    }

    function toggleDeviceAction(dev: BluetoothDevice): void {
        if (!dev)
            return;
        // Unbonded devices must pair first; toggling
        // `connected` directly bypasses pairing (and its
        // passkey confirmation) in BlueZ.
        if (dev.state === BluetoothDeviceState.Connected)
            dev.connected = false;
        else if (dev.bonded)
            dev.connected = true;
        else
            dev.pair();
    }

    // Rack rhythm: rows inside one popout module sit 8 apart.
    spacing: Appearance.spacing.smaller
    implicitWidth: Math.max(296, Config.bar.sizes.networkWidth)

    StyledText {
        Layout.topMargin: Appearance.padding.normal
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("Bluetooth")
        font.weight: Appearance.font.weight.medium
    }

    // Concentric radar header (active whenever an adapter exists and is powered).
    StyledRect {
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        implicitHeight: radarHeaderRow.implicitHeight + Appearance.padding.normal * 2
        visible: root.adapterEnabled
        radius: Appearance.rounding.normal
        color: Signal.palette.sunken
        border.width: 1
        border.color: root.primaryDevice ? Qt.alpha(Signal.palette.signal, 0.45) : Signal.palette.rule

        RowLayout {
            id: radarHeaderRow

            anchors.fill: parent
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.normal

            Item {
                id: radarBox

                Layout.preferredWidth: 88
                Layout.preferredHeight: 88

                RadarOrbit {
                    id: radar

                    anchors.fill: parent
                    scanning: root.visible && root.discovering && !Appearance.anim.reduced
                    nodes: root.radarNodes
                    ringCount: 3
                    accessibleName: qsTr("Bluetooth proximity radar")
                    onNodeClicked: (_index, node) => {
                        if (node?.device)
                            root.toggleDeviceAction(node.device);
                    }
                }

                // Center primary connected device or adapter badge.
                StyledRect {
                    anchors.centerIn: parent
                    width: 34
                    height: 34
                    radius: Appearance.rounding.full
                    color: root.primaryDevice ? Signal.palette.signalWell : Signal.palette.panel
                    border.width: 1
                    border.color: root.primaryDevice ? Signal.palette.signal : Signal.palette.ruleStrong

                    Glyph {
                        anchors.centerIn: parent
                        name: root.primaryDevice ? Icons.getBluetoothIcon(root.primaryDevice.icon) : (root.discovering ? "radar" : "bluetooth")
                        color: root.primaryDevice ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                        size: Appearance.font.size.normal
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.primaryDevice ? (root.primaryDevice.name || root.primaryDevice.address || qsTr("Unknown")) : (root.discovering ? qsTr("Scanning spectrum…") : qsTr("Ready to pair"))
                    font.weight: Appearance.font.weight.medium
                    color: root.primaryDevice ? Signal.palette.ink : Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        mono: true
                        font.pointSize: Appearance.font.size.small
                        color: root.primaryDevice ? Signal.palette.signal : Signal.palette.inkFaint
                        text: root.primaryDevice ? qsTr("Connected") : (root.discovering ? qsTr("Discovering") : qsTr("Idle"))
                    }

                    RowLayout {
                        visible: !!(root.primaryDevice && root.primaryDevice.batteryAvailable)
                        spacing: Appearance.spacing.small / 2

                        Glyph {
                            name: "battery"
                            size: Appearance.font.size.small
                            color: (root.primaryDevice?.battery ?? 1) <= 0.2 ? Signal.palette.alert : Signal.palette.phosphor
                        }

                        AnimatedNumber {
                            value: Math.round((root.primaryDevice?.battery ?? 0) * 100)
                            suffix: "%"
                            mono: true
                            tabular: true
                            pointSize: Appearance.font.size.small
                            fontWeight: Appearance.font.weight.medium
                            color: (root.primaryDevice?.battery ?? 1) <= 0.2 ? Signal.palette.alert : Signal.palette.phosphor
                        }
                    }
                }

                TactileLayer {
                    id: quickDiscBtn

                    Layout.topMargin: Appearance.spacing.small / 2
                    visible: root.primaryDevice !== null
                    interactive: true
                    enabled: root.primaryDevice !== null && root.primaryDevice.state !== BluetoothDeviceState.Disconnecting
                    activeFocusOnTab: visible && enabled
                    accessibleName: root.primaryDevice ? qsTr("Disconnect %1").arg(root.primaryDevice.name || root.primaryDevice.address || qsTr("device")) : ""
                    implicitWidth: quickDiscRow.implicitWidth + Appearance.padding.normal * 2
                    implicitHeight: quickDiscRow.implicitHeight + Appearance.padding.small * 2
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(quickDiscBtn, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(quickDiscBtn, event, true)
                    Keys.onReturnPressed: event => {
                        quickDiscBtn.clicked();
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        quickDiscBtn.clicked();
                        event.accepted = true;
                    }
                    onClicked: {
                        if (root.primaryDevice)
                            root.primaryDevice.connected = false;
                    }

                    StyledRect {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: Signal.palette.raised
                        border.width: 1
                        border.color: Signal.palette.rule

                        RowLayout {
                            id: quickDiscRow

                            anchors.centerIn: parent
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: "link-off"
                                size: Appearance.font.size.small
                                color: Signal.palette.ink
                            }

                            StyledText {
                                text: qsTr("Disconnect")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.ink
                            }
                        }
                    }

                    FocusRing {
                        radius: Appearance.rounding.small
                    }
                }
            }
        }
    }

    Toggle {
        label: qsTr("Enabled")
        visible: root.hasAdapter
        checked: root.adapter?.enabled ?? false
        toggle.onToggled: {
            if (root.adapter)
                root.adapter.enabled = checked;
        }
    }

    Toggle {
        label: qsTr("Discovering")
        visible: root.hasAdapter
        checked: root.adapter?.discovering ?? false
        toggle.onToggled: {
            if (root.adapter)
                root.adapter.discovering = checked;
        }
    }

    StyledText {
        Layout.topMargin: Appearance.spacing.small
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        text: root.deviceStatus
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.small
        wrapMode: Text.WordWrap
    }

    Repeater {
        model: ScriptModel {
            values: root.sortedDevices.slice(0, 5)
        }

        RowLayout {
            id: device

            required property BluetoothDevice modelData
            readonly property bool loading: modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting

            Layout.fillWidth: true
            Layout.rightMargin: Appearance.padding.small
            spacing: Appearance.spacing.small

            Glyph {
                name: Icons.getBluetoothIcon(device.modelData.icon)
                color: device.modelData.connected ? Signal.palette.signal : Signal.palette.inkMuted
            }

            StyledText {
                Layout.leftMargin: Appearance.spacing.small / 2
                Layout.rightMargin: Appearance.spacing.small / 2
                Layout.fillWidth: true
                text: device.modelData.name || device.modelData.address || qsTr("Unknown")
                wrapMode: Text.Wrap
                color: device.modelData.connected ? Signal.palette.ink : Signal.palette.inkMuted
                font.weight: device.modelData.connected ? Appearance.font.weight.medium : Appearance.font.weight.regular
            }

            AnimatedNumber {
                visible: device.modelData.connected && device.modelData.batteryAvailable
                value: Math.round((device.modelData.battery ?? 0) * 100)
                suffix: "%"
                mono: true
                tabular: true
                pointSize: Appearance.font.size.small
                color: (device.modelData.battery ?? 1) <= 0.2 ? Signal.palette.alert : Signal.palette.inkMuted
            }

            TactileLayer {
                id: connectTactile

                implicitWidth: connectBtn.implicitWidth
                implicitHeight: connectBtn.implicitHeight
                pressed: connectStateLayer.pressed
                hovered: connectStateLayer.containsMouse
                enabled: !device.loading
                activeFocusOnTab: true
                accessibleName: device.modelData.connected ? qsTr("Disconnect %1").arg(device.modelData.name || device.modelData.address || qsTr("device")) : device.modelData.bonded ? qsTr("Connect %1").arg(device.modelData.name || device.modelData.address || qsTr("device")) : qsTr("Pair %1").arg(device.modelData.name || device.modelData.address || qsTr("device"))
                onActiveFocusChanged: {
                    if (activeFocus)
                        FocusMode.reportFocus(false);
                }
                Keys.onTabPressed: event => FocusMode.handleTab(connectTactile, event, false)
                Keys.onBacktabPressed: event => FocusMode.handleTab(connectTactile, event, true)
                Keys.onReturnPressed: event => {
                    root.toggleDeviceAction(device.modelData);
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    root.toggleDeviceAction(device.modelData);
                    event.accepted = true;
                }

                StyledRect {
                    id: connectBtn

                    implicitWidth: implicitHeight
                    implicitHeight: connectIcon.implicitHeight + Appearance.padding.small

                    radius: Appearance.rounding.small
                    color: Qt.alpha(Signal.palette.signal, device.modelData.state === BluetoothDeviceState.Connected ? 1 : 0)

                    CircularIndicator {
                        anchors.fill: parent
                        running: device.loading
                    }

                    StateLayer {
                        id: connectStateLayer

                        color: device.modelData.state === BluetoothDeviceState.Connected ? Signal.palette.onSignal : Signal.palette.ink
                        disabled: device.loading

                        function onClicked(): void {
                            // Unbonded devices must pair first; toggling
                            // `connected` directly bypasses pairing (and its
                            // passkey confirmation) in BlueZ.
                            if (device.modelData.state === BluetoothDeviceState.Connected)
                                device.modelData.connected = false;
                            else if (device.modelData.bonded)
                                device.modelData.connected = true;
                            else
                                device.modelData.pair();
                        }
                    }

                    Glyph {
                        id: connectIcon

                        anchors.centerIn: parent
                        animate: true
                        name: device.modelData.connected ? "link-off" : "link"
                        color: device.modelData.state === BluetoothDeviceState.Connected ? Signal.palette.onSignal : Signal.palette.ink

                        opacity: device.loading ? 0 : 1

                        Behavior on opacity {
                            MotionAnim {
                                kind: "enter"
                                speed: "quick"
                            }
                        }
                    }
                }

                FocusRing {
                    radius: Appearance.rounding.small
                }
            }

            Loader {
                active: device.modelData.bonded
                sourceComponent: TactileLayer {
                    id: forgetTactile

                    implicitWidth: connectBtn.implicitWidth
                    implicitHeight: connectBtn.implicitHeight
                    pressed: forgetStateLayer.pressed
                    hovered: forgetStateLayer.containsMouse
                    activeFocusOnTab: true
                    accessibleName: qsTr("Forget %1").arg(device.modelData.name || device.modelData.address || qsTr("device"))
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(forgetTactile, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(forgetTactile, event, true)
                    Keys.onReturnPressed: event => {
                        device.modelData.forget();
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        device.modelData.forget();
                        event.accepted = true;
                    }

                    StateLayer {
                        id: forgetStateLayer

                        radius: Appearance.rounding.small

                        function onClicked(): void {
                            device.modelData.forget();
                        }
                    }

                    Glyph {
                        anchors.centerIn: parent
                        name: "trash"
                    }

                    FocusRing {
                        radius: Appearance.rounding.small
                    }
                }
            }
        }
    }

    IconTextButton {
        Layout.fillWidth: true
        Layout.topMargin: Appearance.spacing.normal
        inactiveColour: Signal.palette.signalWell
        inactiveOnColour: Signal.palette.onSignalWell
        verticalPadding: Appearance.padding.small
        text: qsTr("Open settings")
        icon: "settings"

        onClicked: root.wrapper.detach("bluetooth")
    }

    component Toggle: RowLayout {
        required property string label
        property alias checked: toggle.checked
        property alias toggle: toggle

        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        spacing: Appearance.spacing.normal

        StyledText {
            Layout.fillWidth: true
            text: parent.label
        }

        StyledSwitch {
            id: toggle
        }
    }
}
