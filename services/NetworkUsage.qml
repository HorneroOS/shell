pragma Singleton

import qs.config

import Quickshell
import Quickshell.Io

import QtQuick

Singleton {
    id: root

    property int refCount: 0

    // Emitted after each rate sample (PluginKit Telemetry history).
    signal sampled

    // Current speeds in bytes per second
    readonly property real downloadSpeed: _downloadSpeed
    readonly property real uploadSpeed: _uploadSpeed

    // Total bytes transferred since tracking started
    readonly property real downloadTotal: _downloadTotal
    readonly property real uploadTotal: _uploadTotal

    // History of speeds for sparkline (most recent at end)
    readonly property var downloadHistory: _downloadHistory
    readonly property var uploadHistory: _uploadHistory
    readonly property int historyLength: 30

    // Private properties
    property real _downloadSpeed: 0
    property real _uploadSpeed: 0
    property real _downloadTotal: 0
    property real _uploadTotal: 0
    property var _downloadHistory: []
    property var _uploadHistory: []

    // Previous per-interface readings: { [iface]: { rx, tx } }
    property var _prevByIface: ({})
    property real _prevTimestamp: 0
    property bool _initialized: false

    function formatBytes(bytes: real): var {
        // Handle negative or invalid values
        if (bytes < 0 || isNaN(bytes) || !isFinite(bytes)) {
            return {
                value: 0,
                unit: "B/s"
            };
        }

        if (bytes < 1024) {
            return {
                value: bytes,
                unit: "B/s"
            };
        } else if (bytes < 1024 * 1024) {
            return {
                value: bytes / 1024,
                unit: "KB/s"
            };
        } else if (bytes < 1024 * 1024 * 1024) {
            return {
                value: bytes / (1024 * 1024),
                unit: "MB/s"
            };
        } else {
            return {
                value: bytes / (1024 * 1024 * 1024),
                unit: "GB/s"
            };
        }
    }

    function formatBytesTotal(bytes: real): var {
        // Handle negative or invalid values
        if (bytes < 0 || isNaN(bytes) || !isFinite(bytes)) {
            return {
                value: 0,
                unit: "B"
            };
        }

        if (bytes < 1024) {
            return {
                value: bytes,
                unit: "B"
            };
        } else if (bytes < 1024 * 1024) {
            return {
                value: bytes / 1024,
                unit: "KB"
            };
        } else if (bytes < 1024 * 1024 * 1024) {
            return {
                value: bytes / (1024 * 1024),
                unit: "MB"
            };
        } else {
            return {
                value: bytes / (1024 * 1024 * 1024),
                unit: "GB"
            };
        }
    }

    function parseNetDev(content: string): var {
        const lines = String(content || "").split("\n");
        const byIface = ({});

        for (let i = 2; i < lines.length; i++) {
            const line = lines[i].trim();
            if (!line)
                continue;

            const colonIdx = line.indexOf(":");
            if (colonIdx <= 0)
                continue;

            const iface = line.slice(0, colonIdx).trim();
            // Skip loopback interface
            if (!iface || iface === "lo")
                continue;

            const fields = line.slice(colonIdx + 1).trim().split(/\s+/);
            if (fields.length < 9)
                continue;

            const rxBytes = Number(fields[0]);
            const txBytes = Number(fields[8]);
            if (!isFinite(rxBytes) || rxBytes < 0 || !isFinite(txBytes) || txBytes < 0)
                continue;

            byIface[iface] = {
                rx: rxBytes,
                tx: txBytes
            };
        }

        return byIface;
    }

    function _counterDelta(prev: real, cur: real): real {
        if (!isFinite(cur) || cur < 0)
            return 0;
        if (!isFinite(prev) || prev < 0)
            return 0;
        if (cur >= prev)
            return cur - prev;
        // Only treat a drop as a genuine 64-bit counter wrap when prev > 2^62 and cur < 2^60.
        // Any other decrease on an existing interface is a counter reset (e.g. driver/link reset).
        const twoPow62 = Math.pow(2, 62);
        const twoPow60 = Math.pow(2, 60);
        if (prev > twoPow62 && cur < twoPow60)
            return (Math.pow(2, 64) - prev) + cur;
        return cur;
    }

    function applySample(content: string, nowMs: real): void {
        if (!content)
            return;

        const data = root.parseNetDev(content);
        const now = (typeof nowMs === "number" && isFinite(nowMs)) ? nowMs : Date.now();

        if (!root._initialized) {
            root._prevByIface = data;
            root._prevTimestamp = now;
            root._initialized = true;
            return;
        }

        let rxDeltaSum = 0;
        let txDeltaSum = 0;
        const ifaces = Object.keys(data);
        for (let i = 0; i < ifaces.length; i++) {
            const iface = ifaces[i];
            const cur = data[iface];
            // Newly hotplugged interface: baseline at delta = 0 so pre-existing boot counters do not spike.
            if (!Object.prototype.hasOwnProperty.call(root._prevByIface, iface))
                continue;
            const prev = root._prevByIface[iface];
            rxDeltaSum += root._counterDelta(prev.rx, cur.rx);
            txDeltaSum += root._counterDelta(prev.tx, cur.tx);
        }

        root._downloadTotal += rxDeltaSum;
        root._uploadTotal += txDeltaSum;

        const timeDelta = (now - root._prevTimestamp) / 1000; // seconds
        if (timeDelta > 0) {
            root._downloadSpeed = rxDeltaSum / timeDelta;
            root._uploadSpeed = txDeltaSum / timeDelta;

            const maxHistory = root.historyLength + 1;

            if (root._downloadSpeed >= 0 && isFinite(root._downloadSpeed)) {
                let newDownHist = root._downloadHistory.slice();
                newDownHist.push(root._downloadSpeed);
                if (newDownHist.length > maxHistory) {
                    newDownHist.shift();
                }
                root._downloadHistory = newDownHist;
            }

            if (root._uploadSpeed >= 0 && isFinite(root._uploadSpeed)) {
                let newUpHist = root._uploadHistory.slice();
                newUpHist.push(root._uploadSpeed);
                if (newUpHist.length > maxHistory) {
                    newUpHist.shift();
                }
                root._uploadHistory = newUpHist;
            }
            root.sampled();
        }

        root._prevByIface = data;
        root._prevTimestamp = now;
    }

    FileView {
        id: netDevFile
        path: "/proc/net/dev"
        printErrors: false
    }

    Timer {
        interval: Experience.telemetryIntervalMs
        running: root.refCount > 0 && !Experience.telemetryPaused
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            netDevFile.reload();
            root.applySample(netDevFile.text(), Date.now());
        }
    }
}
