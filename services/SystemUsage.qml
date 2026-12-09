pragma Singleton

import Hornero.Internal
import qs.config
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    SystemTelemetry {
        id: telemetry
    }

    Component.onCompleted: {
        if (!Config.services.gpuType) {
            if (telemetry.hasNvidiaSmi())
                nvidiaGpuCheck.running = true;
            else
                root.autoGpuType = telemetry.hasDrmBusyPercent() ? "GENERIC" : "NONE";
        }
    }

    // CPU properties
    property string cpuName: ""
    property real cpuPerc
    property real cpuTemp
    // Sensor availability: false until a real reading arrives, so
    // consumers show "unavailable" instead of a fabricated 0.
    property bool cpuTempAvailable: false
    property bool gpuTempAvailable: false
    readonly property bool gpuAvailable: gpuType !== "NONE"

    // Emitted after each /proc/stat sample (PluginKit Telemetry history).
    signal sampled

    // GPU properties
    readonly property string gpuType: Config.services.gpuType.toUpperCase() || autoGpuType
    property string autoGpuType: "NONE"
    property string gpuName: ""
    property real gpuPerc
    property real gpuTemp
    property real vramUsed: 0
    property real vramTotal: 0
    readonly property real vramPerc: vramTotal > 0 ? Math.max(0, Math.min(1, vramUsed / vramTotal)) : 0
    readonly property bool vramAvailable: vramTotal > 0

    // Power wattage properties (Watts, from sysfs power_supply / hwmon)
    property real powerWatts: 0
    property bool powerAvailable: false

    // Memory properties
    property real memUsed
    property real memTotal
    readonly property real memPerc: memTotal > 0 ? memUsed / memTotal : 0

    // Uptime in seconds from /proc/uptime
    property real uptimeSeconds: 0

    // Storage properties (aggregated)
    readonly property real storagePerc: {
        let totalUsed = 0;
        let totalSize = 0;
        for (const disk of disks) {
            totalUsed += disk.used;
            totalSize += disk.total;
        }
        return totalSize > 0 ? totalUsed / totalSize : 0;
    }

    // Individual disks: Array of { mount, used, total, free, perc }
    property var disks: []

    property real lastCpuIdle
    property real lastCpuTotal
    // Per-core load 0..1 in /proc/stat order (cpu0, cpu1, ...).
    property var cpuCores: []
    property var _lastCoreIdle: []
    property var _lastCoreTotal: []

    property int refCount

    function cleanCpuName(name: string): string {
        return name.replace(/\(R\)/gi, "").replace(/\(TM\)/gi, "").replace(/CPU/gi, "").replace(/\d+th Gen /gi, "").replace(/\d+nd Gen /gi, "").replace(/\d+rd Gen /gi, "").replace(/\d+st Gen /gi, "").replace(/Core /gi, "").replace(/Processor/gi, "").replace(/\s+/g, " ").trim();
    }

    function cleanGpuName(name: string): string {
        return name.replace(/NVIDIA GeForce /gi, "").replace(/NVIDIA /gi, "").replace(/AMD Radeon /gi, "").replace(/AMD /gi, "").replace(/Intel /gi, "").replace(/\(R\)/gi, "").replace(/\(TM\)/gi, "").replace(/Graphics/gi, "").replace(/\s+/g, " ").trim();
    }

    function formatKib(kib: real): var {
        const mib = 1024;
        const gib = 1024 ** 2;
        const tib = 1024 ** 3;

        if (kib >= tib)
            return {
                value: kib / tib,
                unit: "TiB"
            };
        if (kib >= gib)
            return {
                value: kib / gib,
                unit: "GiB"
            };
        if (kib >= mib)
            return {
                value: kib / mib,
                unit: "MiB"
            };
        return {
            value: kib,
            unit: "KiB"
        };
    }

    // Tiered refresh (shell#651). Cheap proc reads (/proc/stat and
    // /proc/meminfo, two FileViews) follow the experience cadence (1 Hz
    // everyday, 2 Hz signal, paused under fullscreen when the mode asks).
    // Native C++ sysfs/statvfs telemetry probes (GPU/VRAM, hwmon sensors,
    // power_supply/hwmon, mounted disks, and opt-in NVIDIA fallback) run on
    // their own slower budget. Both budgets are user settings (Control Center
    // > Dashboard) and never run faster than the cadence.
    readonly property int sensorIntervalMs: Math.max(Experience.telemetryIntervalMs, Config.dashboard.sensorUpdateInterval)
    readonly property int diskIntervalMs: Math.max(root.sensorIntervalMs, Config.dashboard.diskUpdateInterval)
    property double _lastSensorsAt: 0
    property double _lastDisksAt: 0

    // True when `lastAt` is a full interval (minus half a tick of timer
    // jitter) behind `now`.
    function due(lastAt: real, now: real, intervalMs: int): bool {
        return now - lastAt >= intervalMs - Experience.telemetryIntervalMs / 2;
    }

    Timer {
        running: root.refCount > 0 && !Experience.telemetryPaused
        interval: Experience.telemetryIntervalMs
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            stat.reload();
            meminfo.reload();
            uptimeFile.reload();
            const now = Date.now();
            if (root.due(root._lastSensorsAt, now, root.sensorIntervalMs)) {
                root._lastSensorsAt = now;
                root.probeGpu();
                root.probeSensors();
                root.probePower();
            }
            if (root.due(root._lastDisksAt, now, root.diskIntervalMs)) {
                root._lastDisksAt = now;
                root.probeDisks();
            }
        }
    }

    function probeDisks(): void {
        const next = telemetry.sampleDisks();
        // Same array contents: keep the old one so nothing bound
        // to `disks` (storage meters, PluginKit) re-evaluates.
        if (JSON.stringify(next) !== JSON.stringify(root.disks))
            root.disks = next;
    }

    function probeGpu(): void {
        if (root.gpuType === "NVIDIA") {
            nvidiaGpuUsage.running = true;
            return;
        }
        if (root.gpuType === "GENERIC") {
            const g = telemetry.sampleGenericGpu();
            root.gpuPerc = g.gpuPerc ?? 0;
            root.vramUsed = g.vramUsed ?? 0;
            root.vramTotal = g.vramTotal ?? 0;
            return;
        }
        root.gpuPerc = 0;
        root.gpuTemp = 0;
        root.gpuTempAvailable = false;
        root.vramUsed = 0;
        root.vramTotal = 0;
    }

    function probeSensors(): void {
        const s = telemetry.sampleSensors(root.gpuType);
        root.cpuTemp = s.cpuTemp ?? 0;
        root.cpuTempAvailable = !!s.cpuTempAvailable;
        if (root.gpuType === "GENERIC") {
            root.gpuTemp = s.gpuTemp ?? 0;
            root.gpuTempAvailable = !!s.gpuTempAvailable;
        }
    }

    function probePower(): void {
        const p = telemetry.samplePower();
        root.powerWatts = p.powerWatts ?? 0;
        root.powerAvailable = !!p.powerAvailable;
    }

    // One-time CPU info detection (name)
    FileView {
        id: cpuinfoInit

        path: "/proc/cpuinfo"
        onLoaded: {
            const nameMatch = text().match(/model name\s*:\s*(.+)/);
            if (nameMatch)
                root.cpuName = root.cleanCpuName(nameMatch[1]);
        }
    }

    FileView {
        id: uptimeFile

        path: "/proc/uptime"
        onLoaded: {
            const raw = text().trim().split(/\s+/)[0];
            const parsed = parseFloat(raw);
            if (isFinite(parsed) && parsed >= 0)
                root.uptimeSeconds = parsed;
        }
    }

    FileView {
        id: stat

        path: "/proc/stat"
        onLoaded: {
            const data = text().match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/);
            if (data) {
                const stats = data.slice(1).map(n => parseInt(n, 10));
                const total = stats.reduce((a, b) => a + b, 0);
                const idle = stats[3] + (stats[4] ?? 0);

                const totalDiff = total - root.lastCpuTotal;
                const idleDiff = idle - root.lastCpuIdle;
                root.cpuPerc = totalDiff > 0 ? (1 - idleDiff / totalDiff) : 0;

                root.lastCpuTotal = total;
                root.lastCpuIdle = idle;
                root.sampled();
            }
            const cores = [];
            const idles = [];
            const totals = [];
            const coreRe = /^cpu(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/gm;
            let m;
            while ((m = coreRe.exec(text())) !== null) {
                const i = idles.length;
                const v = m.slice(2).map(n => parseInt(n, 10));
                const t = v.reduce((a, b) => a + b, 0);
                const id = v[3] + v[4];
                const dt = t - (root._lastCoreTotal[i] ?? 0);
                const di = id - (root._lastCoreIdle[i] ?? 0);
                cores.push(dt > 0 && root._lastCoreTotal.length > i ? Math.max(0, Math.min(1, 1 - di / dt)) : 0);
                idles.push(id);
                totals.push(t);
            }
            root._lastCoreIdle = idles;
            root._lastCoreTotal = totals;
            root.cpuCores = cores;
        }
    }

    FileView {
        id: meminfo

        path: "/proc/meminfo"
        onLoaded: {
            const data = text();
            root.memTotal = parseInt(data.match(/MemTotal: *(\d+)/)[1], 10) || 1;
            root.memUsed = (root.memTotal - parseInt(data.match(/MemAvailable: *(\d+)/)[1], 10)) || 0;
        }
    }

    // GPU name detection (one-time)
    Process {
        id: gpuNameDetect

        running: true
        command: ["sh", "-c", "nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null || lspci 2>/dev/null | grep -i 'vga\\|3d\\|display' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const output = text.trim();
                if (!output)
                    return;

                // Check if it's from nvidia-smi (clean GPU name)
                if (output.toLowerCase().includes("nvidia") || output.toLowerCase().includes("geforce") || output.toLowerCase().includes("rtx") || output.toLowerCase().includes("gtx")) {
                    root.gpuName = root.cleanGpuName(output);
                } else {
                    // Parse lspci output: extract name from brackets or after colon
                    const bracketMatch = output.match(/\[([^\]]+)\]/);
                    if (bracketMatch) {
                        root.gpuName = root.cleanGpuName(bracketMatch[1]);
                    } else {
                        const colonMatch = output.match(/:\s*(.+)/);
                        if (colonMatch)
                            root.gpuName = root.cleanGpuName(colonMatch[1]);
                    }
                }
            }
        }
    }

    // Opt-in NVIDIA verification only when `nvidia-smi` executable is present.
    Process {
        id: nvidiaGpuCheck

        command: ["nvidia-smi", "-L"]
        onExited: exitCode => {
            if (exitCode === 0)
                root.autoGpuType = "NVIDIA";
            else
                root.autoGpuType = telemetry.hasDrmBusyPercent() ? "GENERIC" : "NONE";
        }
    }

    // Opt-in proprietary NVIDIA GPU telemetry probe (AMD/Intel use native sysfs via SystemTelemetry).
    Process {
        id: nvidiaGpuUsage

        command: ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total", "--format=csv,noheader,nounits"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.trim().length > 0);
                let uSum = 0;
                let uCount = 0;
                let tSum = 0;
                let tCount = 0;
                let vUsed = 0;
                let vTotal = 0;
                for (const line of lines) {
                    const parts = line.split(",").map(s => s.trim());
                    const u = parseFloat(parts[0]);
                    const t = parseFloat(parts[1]);
                    const mu = parseFloat(parts[2]);
                    const mt = parseFloat(parts[3]);
                    if (isFinite(u)) {
                        uSum += u;
                        uCount++;
                    }
                    if (isFinite(t)) {
                        tSum += t;
                        tCount++;
                    }
                    if (isFinite(mu) && isFinite(mt) && mt > 0) {
                        vUsed += mu * 1024;
                        vTotal += mt * 1024;
                    }
                }
                root.gpuPerc = uCount > 0 ? uSum / uCount / 100 : 0;
                root.gpuTemp = tCount > 0 ? tSum / tCount : 0;
                root.gpuTempAvailable = tCount > 0;
                root.vramUsed = vTotal > 0 ? vUsed : 0;
                root.vramTotal = vTotal > 0 ? vTotal : 0;
            }
        }
    }
}
