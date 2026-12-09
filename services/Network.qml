pragma Singleton

import Hornero.Internal
import Quickshell
import Quickshell.Networking
import QtQml
import QtQuick

Singleton {
    id: root

    // Native networking combining Quickshell.Networking (>= 0.3) with direct
    // Qt6 D-Bus NetworkManager integration (Hornero.Internal.NetworkManagerBackend)
    // for saved profiles, PSK/SAE authentication, locale-independent NM state/reason
    // handling, and IPv4/gateway/DNS/MAC/speed metadata — with zero `nmcli` CLI calls.
    NetworkManagerBackend {
        id: nmBackend

        onNetworksChanged: Qt.callLater(root.syncNetworks)
        onConnectionCompleted: (ssid, success, needsPassword, error) => {
            const pending = root.pendingConnection;
            root.pendingConnection = null;
            if (!success && !needsPassword && error && error.length > 0)
                root.connectionFailed(ssid);

            if (pending && pending.callback && pending.ssid.toLowerCase().trim() === ssid.toLowerCase().trim()) {
                pending.callback({
                    success: success,
                    needsPassword: needsPassword,
                    error: error
                });
            }
            Qt.callLater(root.syncNetworks);
        }
        onEthernetActionCompleted: success => {
            const pending = root._pendingEthernetCallback;
            root._pendingEthernetCallback = null;
            if (pending)
                pending({ success: success });
        }
    }

    property var _pendingEthernetCallback: null

    readonly property bool nativeAvailable: Networking.backend !== NetworkBackendType.None
    readonly property var nativeDevices: nativeAvailable ? Networking.devices.values : []
    readonly property var nativeWifiDevices: nativeDevices.filter(d => d && d.type === DeviceType.Wifi)
    readonly property var nativeWiredDevices: nativeDevices.filter(d => d && d.type === DeviceType.Wired)
    readonly property var primaryWifiDevice: nativeWifiDevices.find(d => d.connected) ?? nativeWifiDevices[0] ?? null

    Component.onCompleted: {
        nmBackend.refresh();
        Qt.callLater(root.syncNetworks);
    }

    onNativeAvailableChanged: Qt.callLater(root.syncNetworks)
    onNativeWifiDevicesChanged: Qt.callLater(root.syncNetworks)

    readonly property list<AccessPoint> networks: []
    readonly property AccessPoint active: networks.find(n => n.active) ?? null
    readonly property bool wifiEnabled: nativeAvailable ? Networking.wifiEnabled : nmBackend.wifiEnabled
    readonly property bool scanning: nativeAvailable ? (nativeWifiDevices.some(d => d && d.scannerEnabled) || nmBackend.scanning) : nmBackend.scanning

    readonly property list<string> savedConnections: nmBackend.savedConnections
    readonly property list<string> savedConnectionSsids: nmBackend.savedConnectionSsids

    readonly property list<var> ethernetDevices: {
        const dbusEth = nmBackend.ethernetDevices ?? [];
        if (!root.nativeAvailable)
            return dbusEth;

        const dbusByIface = new Map();
        for (const d of dbusEth) {
            if (d && d.interface)
                dbusByIface.set(d.interface, d);
        }

        return root.nativeWiredDevices.map(d => {
            const iface = d.name ?? "";
            const meta = dbusByIface.get(iface);
            return {
                interface: iface,
                type: "ethernet",
                state: ConnectionState.toString(d.state),
                connection: meta?.connection || d.network?.name || "",
                connected: !!d.connected,
                ipAddress: meta?.ipAddress ?? "",
                gateway: meta?.gateway ?? "",
                dns: meta?.dns ?? [],
                subnet: meta?.subnet ?? "",
                macAddress: d.address || meta?.macAddress || "",
                speed: d.linkSpeed > 0 ? `${d.linkSpeed} Mb/s` : (meta?.speed ?? ""),
                hasLink: !!d.hasLink
            };
        });
    }
    readonly property var activeEthernet: ethernetDevices.find(d => d.connected) ?? null
    readonly property int ethernetDeviceCount: ethernetDevices.length
    property bool ethernetProcessRunning: false
    property var ethernetDeviceDetails: null
    property var wirelessDeviceDetails: null

    function nativeStrength(raw: real): int {
        const n = Number(raw);
        if (!isFinite(n) || n <= 0)
            return 0;
        return n > 1 ? Math.round(n) : Math.round(n * 100);
    }

    function nativeSecurity(sec: var): string {
        if (sec === undefined || sec === null || sec === WifiSecurityType.Open)
            return "";
        if (sec === WifiSecurityType.Unknown)
            return "Secured";
        return WifiSecurityType.toString(sec);
    }

    function enableWifi(enabled: bool): void {
        if (root.nativeAvailable)
            Networking.wifiEnabled = enabled;
        else
            nmBackend.setWifiEnabled(enabled);
    }

    function toggleWifi(callback): void {
        const target = !root.wifiEnabled;
        if (root.nativeAvailable)
            Networking.wifiEnabled = target;
        else
            nmBackend.setWifiEnabled(target);

        if (callback)
            callback({ success: true });
    }

    function rescanWifi(): void {
        if (root.nativeAvailable && root.nativeWifiDevices.length > 0) {
            for (const dev of root.nativeWifiDevices) {
                if (dev)
                    dev.scannerEnabled = true;
            }
            scanStopTimer.restart();
        }
        nmBackend.rescanWifi();
    }

    Timer {
        id: scanStopTimer

        interval: 10000
        repeat: false
        onTriggered: {
            for (const dev of root.nativeWifiDevices) {
                if (dev && dev.scannerEnabled)
                    dev.scannerEnabled = false;
            }
        }
    }

    property var pendingConnection: null
    signal connectionFailed(string ssid)

    function findNativeNetwork(ssid: string): var {
        if (!ssid)
            return null;
        const ap = root.networks.find(n => n.ssid === ssid && n.nativeNetwork);
        return ap ? ap.nativeNetwork : null;
    }

    function connectToNetwork(ssid: string, password: string, bssid: string, callback): void {
        const hasPassword = password !== undefined && password !== null && password.length > 0;
        const hasBssid = bssid !== undefined && bssid !== null && bssid.length > 0;
        if (root.nativeAvailable && !hasPassword && !hasBssid && !callback) {
            const nativeNet = root.findNativeNetwork(ssid);
            if (nativeNet && nativeNet.known) {
                nativeNet.connect();
                return;
            }
        }

        root.pendingConnection = {
            ssid: ssid,
            bssid: hasBssid ? bssid : "",
            callback: callback ?? null
        };
        nmBackend.connectToNetwork(ssid, password || "", hasBssid ? bssid : "");
    }

    function connectToNetworkWithPasswordCheck(ssid: string, isSecure: bool, callback, bssid: string): void {
        const ap = root.networks.find(n => n.ssid === ssid);
        const isOwe = ap && ap.security === "OWE";
        if (isSecure && !isOwe && !root.hasSavedProfile(ssid)) {
            root.pendingConnection = null;
            if (callback) {
                callback({
                    success: false,
                    needsPassword: true,
                    error: ""
                });
            }
            return;
        }
        root.connectToNetwork(ssid, "", bssid || "", callback);
    }

    function disconnectFromNetwork(): void {
        if (root.nativeAvailable && root.active?.nativeNetwork) {
            root.active.nativeNetwork.disconnect();
            return;
        }
        nmBackend.disconnectWifi();
    }

    function forgetNetwork(ssid: string): void {
        if (root.nativeAvailable) {
            const nativeNet = root.findNativeNetwork(ssid);
            if (nativeNet && nativeNet.known)
                nativeNet.forget();
        }
        nmBackend.forgetNetwork(ssid);
    }

    function loadSavedConnections(callback): void {
        nmBackend.loadSavedConnections();
        if (callback)
            callback(root.savedConnections);
    }

    Instantiator {
        model: root.nativeAvailable ? root.nativeWifiDevices : []

        delegate: QtObject {
            required property var modelData
            readonly property var nets: modelData?.networks?.values ?? []

            onNetsChanged: Qt.callLater(root.syncNetworks)
        }
    }

    function syncNetworks(): void {
        const dbusBySsid = new Map();
        for (const dn of (nmBackend.networks ?? [])) {
            if (dn && dn.ssid)
                dbusBySsid.set(dn.ssid, dn);
        }

        const nativeBySsid = new Map();
        if (root.nativeAvailable) {
            for (const dev of root.nativeWifiDevices) {
                if (!dev || !dev.networks)
                    continue;
                for (const net of dev.networks.values) {
                    if (!net || !net.name || net.name.length === 0)
                        continue;
                    const existing = nativeBySsid.get(net.name);
                    if (!existing) {
                        nativeBySsid.set(net.name, net);
                    } else if (net.connected && !existing.connected) {
                        nativeBySsid.set(net.name, net);
                    } else if (!net.connected && !existing.connected && net.signalStrength > existing.signalStrength) {
                        nativeBySsid.set(net.name, net);
                    }
                }
            }
        }

        const mergedSsids = new Set([...dbusBySsid.keys(), ...nativeBySsid.keys()]);
        const rNetworks = root.networks;
        const existingMap = new Map();
        for (const rn of rNetworks) {
            existingMap.set(rn.ssid, rn);
        }

        for (const [ssid, network] of existingMap) {
            if (!mergedSsids.has(ssid)) {
                const index = rNetworks.indexOf(network);
                if (index >= 0) {
                    rNetworks.splice(index, 1);
                    network.destroy();
                }
            }
        }

        for (const ssid of mergedSsids) {
            const nativeNet = nativeBySsid.get(ssid) ?? null;
            const dbusMeta = dbusBySsid.get(ssid) ?? null;
            const ipcMeta = dbusMeta ?? ({
                ssid: ssid,
                bssid: "",
                strength: nativeNet ? root.nativeStrength(nativeNet.signalStrength) : 0,
                frequency: 0,
                active: nativeNet ? !!nativeNet.connected : false,
                security: nativeNet ? root.nativeSecurity(nativeNet.security) : ""
            });

            const existing = existingMap.get(ssid);
            if (existing) {
                existing.nativeNetwork = nativeNet;
                existing.lastIpcObject = ipcMeta;
            } else {
                rNetworks.push(apComp.createObject(root, {
                    nativeNetwork: nativeNet,
                    lastIpcObject: ipcMeta
                }));
            }
        }
    }

    component AccessPoint: QtObject {
        id: ap

        required property var lastIpcObject
        property var nativeNetwork: null
        readonly property string ssid: nativeNetwork ? (nativeNetwork.name ?? "") : (lastIpcObject?.ssid ?? "")
        readonly property string bssid: lastIpcObject?.bssid ?? ""
        readonly property int strength: nativeNetwork ? root.nativeStrength(nativeNetwork.signalStrength) : (lastIpcObject?.strength ?? 0)
        readonly property int frequency: lastIpcObject?.frequency ?? 0
        readonly property bool active: nativeNetwork ? !!nativeNetwork.connected : !!(lastIpcObject?.active)
        readonly property string security: nativeNetwork ? root.nativeSecurity(nativeNetwork.security) : (lastIpcObject?.security ?? "")
        readonly property bool known: nativeNetwork ? !!nativeNetwork.known : !!(lastIpcObject?.known)
        readonly property bool isSecure: security.length > 0

        readonly property Connections nativeEvents: Connections {
            target: ap.nativeNetwork

            function onConnectionFailed(reason: int): void {
                root.connectionFailed(ap.ssid);
            }
        }
    }

    Component {
        id: apComp
        AccessPoint {}
    }

    function hasSavedProfile(ssid: string): bool {
        if (!ssid || ssid.length === 0)
            return false;
        if (root.nativeAvailable) {
            const ssidLower = ssid.toLowerCase().trim();
            if (root.networks.some(ap => ap.ssid && ap.ssid.toLowerCase().trim() === ssidLower && ap.known))
                return true;
        }
        return nmBackend.hasSavedProfile(ssid);
    }

    function getWifiStatus(callback): void {
        nmBackend.refresh();
        if (callback)
            callback(root.wifiEnabled);
    }

    function getEthernetDevices(): void {
        nmBackend.refresh();
    }

    function connectEthernet(connectionName: string, interfaceName: string, callback): void {
        root._pendingEthernetCallback = callback ?? null;
        nmBackend.connectEthernet(connectionName || "", interfaceName || "");
    }

    function disconnectEthernet(connectionName: string, callback): void {
        root._pendingEthernetCallback = callback ?? null;
        const dev = root.ethernetDevices.find(d => d && d.connection === connectionName);
        nmBackend.disconnectEthernet(connectionName || "", dev?.interface || "");
        Qt.callLater(() => {
            root.ethernetDeviceDetails = null;
        });
    }

    function getEthernetDeviceDetails(interfaceName: string, callback): void {
        const details = nmBackend.getDeviceDetails(interfaceName || "", true);
        root.ethernetDeviceDetails = details;
        if (callback)
            callback(details);
    }

    function getWirelessDeviceDetails(interfaceName: string, callback): void {
        const details = nmBackend.getDeviceDetails(interfaceName || "", false);
        root.wirelessDeviceDetails = details;
        if (callback)
            callback(details);
    }

    function updateEthernetDeviceDetails(interfaceName: string): void {
        root.getEthernetDeviceDetails(interfaceName, null);
    }

    function updateWirelessDeviceDetails(): void {
        root.getWirelessDeviceDetails("", null);
    }

    function cidrToSubnetMask(cidr: string): string {
        const cidrNum = parseInt(cidr, 10);
        if (isNaN(cidrNum) || cidrNum < 0 || cidrNum > 32)
            return "";
        const mask = (0xffffffff << (32 - cidrNum)) >>> 0;
        return [(mask >>> 24) & 0xff, (mask >>> 16) & 0xff, (mask >>> 8) & 0xff, mask & 0xff].join(".");
    }
}
