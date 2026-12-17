pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

ColumnLayout {
    id: root

    required property Item wrapper

    property string connectingToSsid: ""
    property string view: "wireless" // "wireless" or "ethernet"
    property var passwordNetwork: null
    property bool showPasswordDialog: false

    readonly property var sortedNetworks: [...Network.networks].sort((a, b) => {
        if (a.active !== b.active)
            return b.active - a.active;
        return b.strength - a.strength;
    })
    readonly property int activeSignal: (Network.wifiEnabled && Network.active) ? Math.max(0, Math.min(100, Network.active.strength)) : 0
    property real shownSignal: activeSignal
    readonly property var radarNodes: {
        if (root.view !== "wireless" || !Network.wifiEnabled)
            return [];
        const list = root.sortedNetworks.slice(0, 6);
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const ap = list[i];
            const angle = (i * 60 + 18) % 360;
            const norm = Math.max(0, Math.min(1, ap.strength / 100));
            const distance = ap.active ? 0.30 : Math.max(0.28, Math.min(0.92, 0.94 - norm * 0.60));
            out.push({
                angle: angle,
                distance: distance,
                active: ap.active,
                color: ap.active ? Signal.palette.signal : (ap.strength >= 60 ? Signal.palette.phosphor : Signal.palette.cue),
                label: ap.ssid,
                ap: ap
            });
        }
        return out;
    }

    function bandLabel(freqMhz: int): string {
        if (freqMhz >= 5900)
            return "6 GHz";
        if (freqMhz >= 4900)
            return "5 GHz";
        if (freqMhz > 0)
            return "2.4 GHz";
        return "";
    }

    function activateNetwork(ap: var): void {
        if (!ap || !Network.wifiEnabled)
            return;
        if (ap.active) {
            Network.disconnectFromNetwork();
            return;
        }
        root.connectingToSsid = ap.ssid;
        NetworkConnection.handleConnect(ap, null, network => {
            // Password is required - show password dialog
            root.passwordNetwork = network;
            root.showPasswordDialog = true;
            root.wrapper.currentName = "wirelesspassword";
        });
    }

    Behavior on shownSignal {
        enabled: Choreography.animated
        MotionAnim {
            kind: "standard"
            speed: "medium"
        }
    }

    // Rack rhythm: rows inside one popout module sit 8 apart.
    spacing: Appearance.spacing.smaller
    implicitWidth: Math.max(296, Config.bar.sizes.networkWidth)

    // Wireless section
    StyledText {
        visible: root.view === "wireless"
        Layout.preferredHeight: visible ? implicitHeight : 0
        Layout.topMargin: visible ? Appearance.padding.normal : 0
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("Wireless")
        font.weight: Appearance.font.weight.medium
    }

    // Signal radial connection header (wireless).
    StyledRect {
        visible: root.view === "wireless"
        Layout.preferredHeight: visible ? wirelessHeaderRow.implicitHeight + Appearance.padding.normal * 2 : 0
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        radius: Appearance.rounding.normal
        color: Signal.palette.sunken
        border.width: 1
        border.color: (Network.wifiEnabled && Network.active) ? Qt.alpha(Signal.palette.signal, 0.45) : Signal.palette.rule

        RowLayout {
            id: wirelessHeaderRow

            anchors.fill: parent
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.normal

            Item {
                Layout.preferredWidth: 88
                Layout.preferredHeight: 88

                RadarOrbit {
                    anchors.fill: parent
                    scanning: root.visible && root.view === "wireless" && Network.wifiEnabled && Network.scanning && !Appearance.anim.reduced && Choreography.ambientIntensity > 0
                    nodes: root.radarNodes
                    ringCount: 3
                    accessibleName: qsTr("Wi-Fi signal radar")
                    onNodeClicked: (_index, node) => {
                        if (node?.ap)
                            root.activateNetwork(node.ap);
                    }
                }

                // Real signal strength radial arc around the center badge.
                Shape {
                    id: signalShape

                    anchors.fill: parent
                    visible: Network.wifiEnabled && Network.active !== null
                    preferredRendererType: Shape.CurveRenderer
                    asynchronous: true

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Signal.palette.signal
                        strokeWidth: 2.5
                        capStyle: ShapePath.RoundCap

                        PathAngleArc {
                            centerX: signalShape.width / 2
                            centerY: signalShape.height / 2
                            radiusX: 22
                            radiusY: 22
                            startAngle: -90
                            sweepAngle: 360 * (root.shownSignal / 100)
                        }
                    }
                }

                StyledRect {
                    anchors.centerIn: parent
                    width: 34
                    height: 34
                    radius: width / 2
                    color: (Network.wifiEnabled && Network.active) ? Signal.palette.signalWell : Signal.palette.panel
                    border.width: 1
                    border.color: (Network.wifiEnabled && Network.active) ? Signal.palette.signal : Signal.palette.ruleStrong

                    Glyph {
                        anchors.centerIn: parent
                        name: !Network.wifiEnabled ? "wifi-off" : Network.active ? Icons.getNetworkIcon(Network.active.strength) : (Network.scanning ? "radar" : "wifi")
                        color: (Network.wifiEnabled && Network.active) ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                        size: Appearance.font.size.normal
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                StyledText {
                    Layout.fillWidth: true
                    text: !Network.wifiEnabled ? qsTr("Wi-Fi is off") : (Network.active ? Network.active.ssid : (Network.scanning ? qsTr("Scanning networks…") : qsTr("Not connected")))
                    font.weight: Appearance.font.weight.medium
                    color: (Network.wifiEnabled && Network.active) ? Signal.palette.ink : Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                RowLayout {
                    visible: Network.wifiEnabled && Network.active !== null
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    AnimatedNumber {
                        value: root.activeSignal
                        suffix: "%"
                        mono: true
                        tabular: true
                        pointSize: Appearance.font.size.small
                        fontWeight: Appearance.font.weight.strong
                        color: root.activeSignal >= 60 ? Signal.palette.phosphor : root.activeSignal >= 30 ? Signal.palette.signal : Signal.palette.alert
                    }

                    StyledText {
                        visible: root.bandLabel(Network.active?.frequency ?? 0).length > 0
                        mono: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkMuted
                        text: root.bandLabel(Network.active?.frequency ?? 0)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        mono: true
                        font.pointSize: Appearance.font.size.small
                        color: Signal.palette.inkFaint
                        text: Network.active?.isSecure ? (Network.active.security || qsTr("Secured")) : qsTr("Open")
                        wrapMode: Text.Wrap
                    }
                }

                StyledText {
                    visible: !Network.wifiEnabled || Network.active === null
                    Layout.fillWidth: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkFaint
                    text: !Network.wifiEnabled ? qsTr("Enable Wi-Fi to scan") : (Network.scanning ? qsTr("Listening for access points") : qsTr("Select a network below"))
                    wrapMode: Text.Wrap
                }

                TactileLayer {
                    id: wifiQuickDiscBtn

                    Layout.topMargin: Appearance.spacing.small / 2
                    visible: Network.wifiEnabled && Network.active !== null
                    interactive: true
                    enabled: visible
                    activeFocusOnTab: visible && enabled
                    accessibleName: Network.active ? qsTr("Disconnect from %1").arg(Network.active.ssid) : ""
                    implicitWidth: wifiDiscRow.implicitWidth + Appearance.padding.normal * 2
                    implicitHeight: Math.max(24, wifiDiscRow.implicitHeight + Appearance.padding.small * 2)
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(wifiQuickDiscBtn, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(wifiQuickDiscBtn, event, true)
                    Keys.onReturnPressed: event => {
                        wifiQuickDiscBtn.clicked();
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        wifiQuickDiscBtn.clicked();
                        event.accepted = true;
                    }
                    onClicked: Network.disconnectFromNetwork()

                    StyledRect {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: Signal.palette.raised
                        border.width: 1
                        border.color: Signal.palette.rule

                        RowLayout {
                            id: wifiDiscRow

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
        visible: root.view === "wireless"
        Layout.preferredHeight: visible ? implicitHeight : 0
        label: qsTr("Enabled")
        checked: Network.wifiEnabled
        toggle.onToggled: Network.enableWifi(checked)
    }

    StyledText {
        visible: root.view === "wireless"
        Layout.preferredHeight: visible ? implicitHeight : 0
        Layout.topMargin: visible ? Appearance.spacing.small : 0
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("%1 networks available").arg(Network.networks.length)
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.small
    }

    Flickable {
        id: networkListFlick

        visible: root.view === "wireless"
        Layout.fillWidth: true
        Layout.preferredHeight: visible ? Math.min(networkListColumn.implicitHeight, 280) : 0
        contentWidth: width
        contentHeight: networkListColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: networkListColumn

            width: networkListFlick.width
            spacing: Appearance.spacing.smaller

            Repeater {
                model: ScriptModel {
                    values: root.sortedNetworks
                }

        RowLayout {
            id: networkItem

            required property Network.AccessPoint modelData
            readonly property bool isConnecting: root.connectingToSsid === modelData.ssid
            readonly property bool loading: networkItem.isConnecting

            visible: root.view === "wireless"
            Layout.preferredHeight: visible ? implicitHeight : 0
            Layout.fillWidth: true
            Layout.rightMargin: Appearance.padding.small
            spacing: Appearance.spacing.small

            Glyph {
                name: Icons.getNetworkIcon(networkItem.modelData.strength)
                color: networkItem.modelData.active ? Signal.palette.signal : Signal.palette.inkMuted
            }

            Glyph {
                visible: networkItem.modelData.isSecure
                name: "lock"
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                Layout.leftMargin: Appearance.spacing.small / 2
                Layout.rightMargin: Appearance.spacing.small / 2
                Layout.fillWidth: true
                text: networkItem.modelData.ssid
                wrapMode: Text.Wrap
                font.weight: networkItem.modelData.active ? Appearance.font.weight.medium : Appearance.font.weight.regular
                color: networkItem.modelData.active ? Signal.palette.signal : Signal.palette.ink
            }

            StyledText {
                mono: true
                tabular: true
                font.pointSize: Appearance.font.size.small
                color: networkItem.modelData.active ? Signal.palette.signal : Signal.palette.inkFaint
                text: `${networkItem.modelData.strength}%`
            }

            TactileLayer {
                id: netActionTactile

                implicitWidth: netConnectRect.implicitWidth
                implicitHeight: netConnectRect.implicitHeight
                pressed: netStateLayer.pressed
                hovered: netStateLayer.containsMouse
                enabled: !networkItem.loading && Network.wifiEnabled
                activeFocusOnTab: root.view === "wireless" && enabled
                accessibleName: networkItem.modelData.active ? qsTr("Disconnect from %1").arg(networkItem.modelData.ssid) : qsTr("Connect to %1").arg(networkItem.modelData.ssid)
                onActiveFocusChanged: {
                    if (activeFocus)
                        FocusMode.reportFocus(false);
                }
                Keys.onTabPressed: event => FocusMode.handleTab(netActionTactile, event, false)
                Keys.onBacktabPressed: event => FocusMode.handleTab(netActionTactile, event, true)
                Keys.onReturnPressed: event => {
                    root.activateNetwork(networkItem.modelData);
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    root.activateNetwork(networkItem.modelData);
                    event.accepted = true;
                }

                StyledRect {
                    id: netConnectRect

                    implicitWidth: implicitHeight
                    implicitHeight: Math.max(24, wirelessConnectIcon.implicitHeight + Appearance.padding.small)

                    radius: Appearance.rounding.small
                    color: Qt.alpha(Signal.palette.signal, networkItem.modelData.active ? 1 : 0)

                    CircularIndicator {
                        anchors.fill: parent
                        visible: networkItem.loading
                        running: networkItem.loading
                    }

                    StateLayer {
                        id: netStateLayer

                        color: networkItem.modelData.active ? Signal.palette.onSignal : Signal.palette.ink
                        disabled: networkItem.loading || !Network.wifiEnabled

                        function onClicked(): void {
                            root.activateNetwork(networkItem.modelData);
                        }
                    }

                    Glyph {
                        id: wirelessConnectIcon

                        anchors.centerIn: parent
                        animate: true
                        name: networkItem.modelData.active ? "link-off" : "link"
                        color: networkItem.modelData.active ? Signal.palette.onSignal : Signal.palette.ink

                        opacity: networkItem.loading ? 0 : 1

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
        }
            }
        }
    }

    TactileLayer {
        id: rescanTactile

        visible: root.view === "wireless"
        implicitWidth: rescanBtn.implicitWidth + Appearance.padding.normal * 2
        implicitHeight: rescanSurface.implicitHeight
        Layout.preferredHeight: visible ? rescanSurface.implicitHeight : 0
        Layout.topMargin: visible ? Appearance.spacing.small : 0
        Layout.fillWidth: true
        pressed: rescanStateLayer.pressed
        hovered: rescanStateLayer.containsMouse
        enabled: !Network.scanning && Network.wifiEnabled
        activeFocusOnTab: visible && enabled
        accessibleName: qsTr("Rescan networks")
        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }
        Keys.onTabPressed: event => FocusMode.handleTab(rescanTactile, event, false)
        Keys.onBacktabPressed: event => FocusMode.handleTab(rescanTactile, event, true)
        Keys.onReturnPressed: event => {
            if (enabled)
                Network.rescanWifi();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            if (enabled)
                Network.rescanWifi();
            event.accepted = true;
        }

        StyledRect {
            id: rescanSurface

            anchors.fill: parent
            implicitHeight: rescanBtn.implicitHeight + Appearance.padding.small * 2

            radius: Appearance.rounding.small
            color: Signal.palette.signalWell

            StateLayer {
                id: rescanStateLayer

                color: Signal.palette.onSignalWell
                disabled: Network.scanning || !Network.wifiEnabled

                function onClicked(): void {
                    Network.rescanWifi();
                }
            }

            RowLayout {
                id: rescanBtn

                anchors.centerIn: parent
                spacing: Appearance.spacing.small

                CircularIndicator {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    strokeWidth: Appearance.padding.small / 2
                    bgColour: "transparent"
                    implicitSize: 14
                    // The rescan spinner only ever paints while a scan is
                    // really running, and only here inside the Rescan
                    // button: a completing arc must not linger in the
                    // popout after Network.scanning drops.
                    visible: Network.scanning
                    running: Network.scanning
                }

                Glyph {
                    id: scanIcon

                    visible: !Network.scanning
                    Layout.topMargin: Math.round(fontInfo.pointSize * 0.0575)
                    animate: true
                    name: "wifi"
                    color: Signal.palette.onSignalWell
                }

                StyledText {
                    Layout.topMargin: -Math.round(scanIcon.fontInfo.pointSize * 0.0575)
                    text: Network.scanning ? qsTr("Scanning networks…") : qsTr("Rescan networks")
                    color: Signal.palette.onSignalWell
                }
            }
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }

    // Ethernet section
    StyledText {
        visible: root.view === "ethernet"
        Layout.preferredHeight: visible ? implicitHeight : 0
        Layout.topMargin: visible ? Appearance.padding.normal : 0
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("Ethernet")
        font.weight: Appearance.font.weight.medium
    }

    StyledRect {
        visible: root.view === "ethernet"
        Layout.preferredHeight: visible ? ethHeaderRow.implicitHeight + Appearance.padding.normal * 2 : 0
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        radius: Appearance.rounding.normal
        color: Signal.palette.sunken
        border.width: 1
        border.color: Network.activeEthernet ? Qt.alpha(Signal.palette.phosphor, 0.45) : Signal.palette.rule

        RowLayout {
            id: ethHeaderRow

            anchors.fill: parent
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.normal

            StyledRect {
                width: 44
                height: 44
                radius: width / 2
                color: Network.activeEthernet ? Signal.palette.phosphorWell : Signal.palette.panel
                border.width: 1
                border.color: Network.activeEthernet ? Signal.palette.phosphor : Signal.palette.ruleStrong

                Glyph {
                    anchors.centerIn: parent
                    name: Network.activeEthernet ? "plug-connected" : "plug-off"
                    color: Network.activeEthernet ? Signal.palette.onPhosphorWell : Signal.palette.inkMuted
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small / 2

                StyledText {
                    Layout.fillWidth: true
                    text: Network.activeEthernet ? (Network.activeEthernet.interface || qsTr("Ethernet")) : qsTr("Ethernet disconnected")
                    font.weight: Appearance.font.weight.medium
                    color: Network.activeEthernet ? Signal.palette.ink : Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    font.pointSize: Appearance.font.size.small
                    color: Network.activeEthernet ? Signal.palette.phosphor : Signal.palette.inkFaint
                    text: {
                        if (!Network.activeEthernet)
                            return qsTr("No active wired link");
                        const speed = Network.activeEthernet?.speed || Network.ethernetDeviceDetails?.speed || "";
                        return speed ? qsTr("Connected · %1").arg(speed) : qsTr("Connected");
                    }
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    StyledText {
        visible: root.view === "ethernet"
        Layout.preferredHeight: visible ? implicitHeight : 0
        Layout.topMargin: visible ? Appearance.spacing.small : 0
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("%1 devices available").arg(Network.ethernetDevices.length)
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.small
    }

    Repeater {
        visible: root.view === "ethernet"
        model: ScriptModel {
            values: [...Network.ethernetDevices].sort((a, b) => {
                if (a.connected !== b.connected)
                    return b.connected - a.connected;
                return (a.interface || "").localeCompare(b.interface || "");
            }).slice(0, 8)
        }

        RowLayout {
            id: ethernetItem

            required property var modelData
            readonly property bool loading: false

            function toggleConnection(): void {
                if (ethernetItem.loading)
                    return;
                if (ethernetItem.modelData.connected && ethernetItem.modelData.connection) {
                    Network.disconnectEthernet(ethernetItem.modelData.connection, () => {});
                } else {
                    Network.connectEthernet(ethernetItem.modelData.connection || "", ethernetItem.modelData.interface || "", () => {});
                }
            }

            visible: root.view === "ethernet"
            Layout.preferredHeight: visible ? implicitHeight : 0
            Layout.fillWidth: true
            Layout.rightMargin: Appearance.padding.small
            spacing: Appearance.spacing.small

            Glyph {
                name: "plug-connected"
                color: ethernetItem.modelData.connected ? Signal.palette.signal : Signal.palette.inkMuted
            }

            StyledText {
                Layout.leftMargin: Appearance.spacing.small / 2
                Layout.rightMargin: Appearance.spacing.small / 2
                Layout.fillWidth: true
                text: ethernetItem.modelData.interface || qsTr("Unknown")
                wrapMode: Text.Wrap
                font.weight: ethernetItem.modelData.connected ? Appearance.font.weight.medium : Appearance.font.weight.regular
                color: ethernetItem.modelData.connected ? Signal.palette.signal : Signal.palette.ink
            }

            TactileLayer {
                id: ethActionTactile

                implicitWidth: ethConnectRect.implicitWidth
                implicitHeight: ethConnectRect.implicitHeight
                pressed: ethStateLayer.pressed
                hovered: ethStateLayer.containsMouse
                enabled: !ethernetItem.loading
                activeFocusOnTab: root.view === "ethernet" && enabled
                accessibleName: ethernetItem.modelData.connected ? qsTr("Disconnect %1").arg(ethernetItem.modelData.interface || qsTr("Ethernet")) : qsTr("Connect %1").arg(ethernetItem.modelData.interface || qsTr("Ethernet"))
                onActiveFocusChanged: {
                    if (activeFocus)
                        FocusMode.reportFocus(false);
                }
                Keys.onTabPressed: event => FocusMode.handleTab(ethActionTactile, event, false)
                Keys.onBacktabPressed: event => FocusMode.handleTab(ethActionTactile, event, true)
                Keys.onReturnPressed: event => {
                    ethernetItem.toggleConnection();
                    event.accepted = true;
                }
                Keys.onSpacePressed: event => {
                    ethernetItem.toggleConnection();
                    event.accepted = true;
                }

                StyledRect {
                    id: ethConnectRect

                    implicitWidth: implicitHeight
                    implicitHeight: Math.max(24, connectIcon.implicitHeight + Appearance.padding.small)

                    radius: Appearance.rounding.small
                    color: Qt.alpha(Signal.palette.signal, ethernetItem.modelData.connected ? 1 : 0)

                    CircularIndicator {
                        anchors.fill: parent
                        visible: ethernetItem.loading
                        running: ethernetItem.loading
                    }

                    StateLayer {
                        id: ethStateLayer

                        color: ethernetItem.modelData.connected ? Signal.palette.onSignal : Signal.palette.ink
                        disabled: ethernetItem.loading

                        function onClicked(): void {
                            ethernetItem.toggleConnection();
                        }
                    }

                    Glyph {
                        id: connectIcon

                        anchors.centerIn: parent
                        animate: true
                        name: ethernetItem.modelData.connected ? "link-off" : "link"
                        color: ethernetItem.modelData.connected ? Signal.palette.onSignal : Signal.palette.ink

                        opacity: ethernetItem.loading ? 0 : 1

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
        }
    }

    Connections {
        target: Network

        function onActiveChanged(): void {
            if (Network.active && root.connectingToSsid === Network.active.ssid) {
                root.connectingToSsid = "";
                // Close password dialog if we successfully connected
                if (root.showPasswordDialog && root.passwordNetwork && Network.active.ssid === root.passwordNetwork.ssid) {
                    root.showPasswordDialog = false;
                    root.passwordNetwork = null;
                    if (root.wrapper.currentName === "wirelesspassword") {
                        root.wrapper.currentName = "network";
                    }
                }
            }
        }

        function onConnectionFailed(ssid: string): void {
            if (root.connectingToSsid === ssid || root.connectingToSsid !== "")
                root.connectingToSsid = "";
        }
    }

    Connections {
        target: root.wrapper
        function onCurrentNameChanged(): void {
            // Clear password network when leaving password dialog
            if (root.wrapper.currentName !== "wirelesspassword" && root.showPasswordDialog) {
                root.showPasswordDialog = false;
                root.passwordNetwork = null;
            }
        }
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
