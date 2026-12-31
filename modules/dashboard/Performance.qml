pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.misc
import qs.components.motion
import qs.components.widgets
import qs.config
import qs.services
import qs.modules.instruments as Instruments

// Performance tab (Signal Bezel): instruments, not gauges. A CPU
// oscilloscope with per-core columns, a GPU trace, used/total partitions
// with dimension lines for memory and every disk, network traces, a
// battery meter, and AnimatedBarChart + AnimatedNumber insights across
// selectable local in-memory windows. Missing sensors (GPU/VRAM/battery)
// show an explicit Unavailable state, never fabricated values.
Item {
    id: root

    readonly property bool anyCpu: Config.dashboard.performance.showCpu
    readonly property bool anyGpu: Config.dashboard.performance.showGpu && SystemUsage.gpuType !== "NONE"
    readonly property bool anyMem: Config.dashboard.performance.showMemory
    readonly property bool anyStorage: Config.dashboard.performance.showStorage
    readonly property bool anyNet: Config.dashboard.performance.showNetwork
    readonly property bool anyBattery: UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
    readonly property bool hasLeft: anyCpu || anyGpu || Config.dashboard.performance.showGpu
    readonly property bool hasRight: anyMem || anyStorage || anyNet || anyBattery || Config.dashboard.performance.showBattery
    readonly property real liveWatts: {
        const uWatts = Math.abs(UPower.displayDevice.changeRate ?? 0);
        if (isFinite(uWatts) && uWatts > 0)
            return uWatts;
        return SystemUsage.powerAvailable ? SystemUsage.powerWatts : 0;
    }
    readonly property bool hasPowerSensor: root.liveWatts > 0 || SystemUsage.powerAvailable
    readonly property string powerProfileLabel: {
        if (PowerProfiles.profile === PowerProfile.PowerSaver)
            return qsTr("Power Saver");
        if (PowerProfiles.profile === PowerProfile.Performance)
            return qsTr("Performance");
        if (PowerProfiles.profile === PowerProfile.Balanced)
            return qsTr("Balanced");
        return qsTr("Unavailable");
    }
    readonly property var insightsWeeklyBars: {
        const totals = WorkstationInsights.weeklyTotals || [];
        return totals.map(d => {
            const raw = String(d.date || "");
            const dt = /^\d{4}-\d{2}-\d{2}$/.test(raw) ? new Date(raw + "T12:00:00") : null;
            const weekday = (dt && !isNaN(dt.getTime())) ? Time.formatDate(dt, "ddd").slice(0, 3) : raw.slice(5);
            return {
                label: raw.slice(5),
                shortLabel: weekday,
                value: Math.round(((Number(d.totalSeconds) || 0) / 60) * 10) / 10
            };
        });
    }
    readonly property real heatmapPeak: {
        const matrix = WorkstationInsights.dayHourHeatmap || [];
        let peak = 0;
        for (let r = 0; r < matrix.length; r++) {
            const row = matrix[r] || [];
            for (let c = 0; c < row.length; c++) {
                const v = Number(row[c]) || 0;
                if (v > peak)
                    peak = v;
            }
        }
        return peak;
    }

    function fmtDuration(seconds: int): string {
        const s = Math.max(0, Math.round(seconds || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        if (h > 0)
            return qsTr("%1h %2m").arg(h).arg(m);
        if (m > 0)
            return qsTr("%1m").arg(m);
        return qsTr("%1s").arg(s);
    }

    // View mode ("live" | "bars") and local in-memory window size (15 | 30 | 60 samples)
    property string viewMode: "live"
    property int sampleWindow: 30
    readonly property int windowSeconds: Math.round(root.sampleWindow * Experience.telemetryIntervalMs / 1000)

    // Local in-memory sample rings (zero cloud calls, zero fabricated metrics)
    property var _cpuRing: []
    property var _gpuRing: []
    property var _memRing: []

    readonly property var cpuWindowSamples: root._sliceTail(root._cpuRing, root.sampleWindow)
    readonly property var gpuWindowSamples: root._sliceTail(root._gpuRing, root.sampleWindow)
    readonly property var memWindowSamples: root._sliceTail(root._memRing, root.sampleWindow)
    readonly property var netDownWindowSamples: root._sliceTail(NetworkUsage.downloadHistory, root.sampleWindow)
    readonly property var netUpWindowSamples: root._sliceTail(NetworkUsage.uploadHistory, root.sampleWindow)

    function _sliceTail(arr: var, count: int): var {
        if (!arr || arr.length === 0)
            return [];
        const list = Array.from(arr);
        if (list.length <= count)
            return list;
        return list.slice(list.length - count);
    }

    function _appendRing(arr: var, val: real, cap: int): var {
        const next = Array.isArray(arr) ? arr.slice() : [];
        next.push(isFinite(val) ? Math.max(0, val) : 0);
        if (next.length > cap)
            next.shift();
        return next;
    }

    function toChartBars(samples: var, maxBars: int, scale: real): var {
        if (!samples || samples.length === 0)
            return [];
        const src = Array.from(samples);
        const take = Math.min(src.length, maxBars);
        const tail = src.slice(src.length - take);
        return tail.map((v, idx) => ({
                    label: idx === tail.length - 1 ? qsTr("Now") : `-${tail.length - 1 - idx}`,
                    value: Math.round(v * scale * 10) / 10
                }));
    }

    function displayTemp(temp: real): string {
        return String(Math.round(Config.services.useFahrenheitPerformance ? temp * 1.8 + 32 : temp));
    }

    function fmtKib(kib: real): string {
        const f = SystemUsage.formatKib(kib);
        return `${f.value.toFixed(f.value >= 100 ? 0 : 1)} ${f.unit}`;
    }

    function rate(bytes: real): string {
        const f = NetworkUsage.formatBytes(bytes ?? 0);
        return f ? `${f.value.toFixed(1)} ${f.unit}` : "\u2014";
    }

    property real maxHeight: Math.max(360, Screen.height - 220)
    property int paneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * Math.max(0.75, Math.min(1.35, Config.dashboard.scale)))

    implicitWidth: paneWidth
    implicitHeight: (hasLeft || hasRight) ? Math.min(mainCol.implicitHeight, root.maxHeight) : placeholder.implicitHeight

    Ref {
        service: SystemUsage
    }

    Ref {
        service: NetworkUsage
    }

    Instruments.TraceBuffer {
        id: cpuBuffer

        length: 60
    }

    Instruments.TraceBuffer {
        id: gpuBuffer

        length: 60
    }

    Connections {
        target: SystemUsage

        function onSampled(): void {
            cpuBuffer.sample(SystemUsage.cpuPerc);
            root._cpuRing = root._appendRing(root._cpuRing, SystemUsage.cpuPerc, 60);
            root._memRing = root._appendRing(root._memRing, SystemUsage.memPerc, 60);
            if (root.anyGpu) {
                gpuBuffer.sample(SystemUsage.gpuPerc);
                root._gpuRing = root._appendRing(root._gpuRing, SystemUsage.gpuPerc, 60);
            }
        }
    }

    // Hardware names are long: drop the vendor, trademark marks and the
    // trailing core-count/"Processor" words so the model stays readable.
    function shortName(name: string): string {
        const s = String(name).replace(/\((R|TM|tm|r)\)/g, "").replace(/\s+\d+-(Core Processor)?$/i, "").replace(/\s+Processor$/i, "").replace(/^(AMD|Intel|NVIDIA)\s+/i, "").replace(/\s+/g, " ").trim();
        return s === "" ? String(name) : s;
    }

    Instruments.Frame {
        id: placeholder

        anchors.horizontalCenter: parent.horizontalCenter
        visible: !root.hasLeft && !root.hasRight
        implicitWidth: 420
        implicitHeight: 132
        title: qsTr("Performance")

        ColumnLayout {
            anchors.fill: parent
            spacing: Appearance.spacing.small

            StyledText {
                text: qsTr("No instruments enabled")
                font.pointSize: Appearance.font.size.large
            }

            StyledText {
                Layout.fillWidth: true

                text: qsTr("Turn instruments on under Settings, Dashboard.")
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
            }
        }
    }

    StyledFlickable {
        id: perfFlick

        anchors.fill: parent
        visible: root.hasLeft || root.hasRight
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: mainCol.implicitHeight
        clip: true

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: perfFlick
        }

        ColumnLayout {
            id: mainCol

            width: perfFlick.width - (perfFlick.contentHeight > perfFlick.height ? Appearance.padding.small : 0)
            spacing: Appearance.spacing.small

        // Insights toolbar: view mode (Live Traces / Recent Bars) + local sample window
        Instruments.Frame {
            Layout.fillWidth: true
            implicitHeight: toolbarRow.implicitHeight + padding * 2
            padding: Appearance.padding.normal

            RowLayout {
                id: toolbarRow

                anchors.fill: parent
                spacing: Appearance.spacing.normal

                Instruments.Eyebrow {
                    channel: "00"
                    label: qsTr("Workstation Insights")
                }

                StyledText {
                    mono: true
                    tabular: true
                    text: qsTr("%1 samples buffered").arg(root._cpuRing.length)
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }

                Item {
                    Layout.fillWidth: true
                }

                SegmentedControl {
                    accessibleName: qsTr("Telemetry view mode")
                    model: [qsTr("Live"), qsTr("Recent bars")]
                    currentIndex: root.viewMode === "bars" ? 1 : 0
                    onActivated: idx => root.viewMode = idx === 1 ? "bars" : "live"
                }

                SegmentedControl {
                    accessibleName: qsTr("Sample window")
                    model: [qsTr("15s"), qsTr("30s"), qsTr("60s")]
                    currentIndex: root.sampleWindow === 15 ? 0 : root.sampleWindow === 60 ? 2 : 1
                    onActivated: idx => root.sampleWindow = idx === 0 ? 15 : idx === 2 ? 60 : 30
                }
            }
        }

        RowLayout {
            id: content

            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Behavior on opacity {
                MotionAnim {
                    kind: "enter"
                    speed: "quick"
                }
            }

            ColumnLayout {
                readonly property int leftColW: Math.max(400, Math.round(root.paneWidth * 0.56))
                Layout.minimumWidth: leftColW
                Layout.preferredWidth: leftColW
                Layout.maximumWidth: leftColW
                Layout.fillHeight: true
                visible: root.hasLeft
                spacing: Appearance.spacing.small

                // CPU
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: root.anyCpu
                    // The last frame of each column absorbs spare height so both
                    // columns end on the same line.
                    Layout.fillHeight: !root.anyGpu
                    implicitHeight: headerHeight + cpuBody.implicitHeight + 16
                    channel: "01"
                    title: SystemUsage.cpuName ? qsTr("CPU · %1").arg(root.shortName(SystemUsage.cpuName)) : qsTr("CPU")
                    context: qsTr("%1 s window").arg(root.windowSeconds)

                    ColumnLayout {
                        id: cpuBody

                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.normal

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Instruments.Eyebrow {
                                    label: root.viewMode === "bars" ? qsTr("Recent CPU load · %") : qsTr("Load · 25 %/div")
                                }

                                Instruments.ScopeTrace {
                                    visible: root.viewMode === "live"
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 120

                                    samples: cpuBuffer.samples
                                    persistence: cpuBuffer.persistence
                                    window: Math.min(cpuBuffer.length, root.sampleWindow)
                                    secondsPerSample: Experience.telemetryIntervalMs / 1000
                                    glow: Experience.glow
                                    scanlines: Experience.scanlines

                                    Accessible.role: Accessible.StaticText
                                    Accessible.name: qsTr("CPU load trace, %1 seconds, now %2%").arg(root.windowSeconds).arg(Math.round(SystemUsage.cpuPerc * 100))
                                }

                                AnimatedBarChart {
                                    visible: root.viewMode === "bars"
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 120
                                    values: root.toChartBars(root.cpuWindowSamples, 18, 100)
                                    maxValue: 100
                                    unit: "%"
                                    emptyText: qsTr("Collecting samples…")
                                    accessibleName: qsTr("Recent CPU utilization chart")
                                }
                            }

                            ColumnLayout {
                                Layout.alignment: Qt.AlignTop
                                Layout.preferredWidth: 128
                                spacing: Appearance.spacing.small

                                Instruments.Well {
                                    Layout.fillWidth: true
                                    implicitHeight: cpuUsageCol.implicitHeight + 12

                                    Column {
                                        id: cpuUsageCol

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.margins: 10
                                        spacing: 2

                                        Instruments.Eyebrow {
                                            label: qsTr("Usage")
                                        }

                                        AnimatedNumber {
                                            value: Math.round(SystemUsage.cpuPerc * 100)
                                            suffix: "%"
                                            mono: true
                                            tabular: true
                                            pointSize: Appearance.font.size.extraLarge * 0.85
                                            fontWeight: Appearance.font.weight.medium
                                            color: SystemUsage.cpuPerc > 0.85 ? Signal.palette.alert : Signal.palette.ink
                                        }
                                    }
                                }

                                Instruments.Well {
                                    Layout.fillWidth: true
                                    implicitHeight: cpuTempCol.implicitHeight + 12

                                    Column {
                                        id: cpuTempCol

                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.margins: 10
                                        spacing: 2

                                        Instruments.Eyebrow {
                                            label: qsTr("Temp")
                                        }

                                        AnimatedNumber {
                                            visible: SystemUsage.cpuTempAvailable
                                            value: Config.services.useFahrenheitPerformance ? SystemUsage.cpuTemp * 1.8 + 32 : SystemUsage.cpuTemp
                                            suffix: Config.services.useFahrenheitPerformance ? "°F" : "°C"
                                            mono: true
                                            tabular: true
                                            pointSize: Appearance.font.size.extraLarge * 0.85
                                            fontWeight: Appearance.font.weight.medium
                                            color: SystemUsage.cpuTemp > 85 ? Signal.palette.alert : Signal.palette.ink
                                        }

                                        StyledText {
                                            visible: !SystemUsage.cpuTempAvailable
                                            mono: true
                                            text: qsTr("Unavailable")
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.small
                                        }
                                    }
                                }
                            }
                        }

                        // One vertical meter per core, in /proc/stat order (or AnimatedBarChart in bars mode)
                        ColumnLayout {
                            id: coresColumn

                            Layout.fillWidth: true
                            visible: SystemUsage.cpuCores.length > 0
                            spacing: 6

                            Instruments.Eyebrow {
                                label: qsTr("Cores · %1").arg(SystemUsage.cpuCores.length)
                            }

                            Row {
                                id: coresRow

                                readonly property int coreCount: SystemUsage.cpuCores.length
                                readonly property real availWidth: coresColumn.width > 0 ? coresColumn.width : 528
                                readonly property bool compactCores: coreCount > 24 || (coreCount * 16 + Math.max(0, coreCount - 1) * 6) > availWidth
                                readonly property real coreGap: compactCores ? Math.max(1, Math.min(6, Math.floor((availWidth / Math.max(1, coreCount)) * 0.25))) : 6
                                readonly property real coreBarWidth: compactCores ? Math.max(2, Math.min(14, Math.floor((availWidth - Math.max(0, coreCount - 1) * coreGap) / Math.max(1, coreCount)))) : 14
                                readonly property int labelStep: compactCores ? Math.max(4, Math.ceil(28 / Math.max(1, coreBarWidth + coreGap))) : 1

                                Layout.fillWidth: true
                                visible: root.viewMode === "live"
                                spacing: coreGap

                                Repeater {
                                    model: SystemUsage.cpuCores

                                    Column {
                                        id: core

                                        required property real modelData
                                        required property int index

                                        readonly property bool showLabel: !coresRow.compactCores || core.index % coresRow.labelStep === 0 || (core.index === coresRow.coreCount - 1 && (core.index % coresRow.labelStep) * (coresRow.coreBarWidth + coresRow.coreGap) >= coreLabel.implicitWidth + Math.max(6, coresRow.coreGap + 4))

                                        width: coresRow.compactCores ? coresRow.coreBarWidth : Math.max(coresRow.coreBarWidth, coreLabel.implicitWidth)
                                        spacing: 4

                                        Accessible.role: Accessible.ProgressBar
                                        Accessible.name: qsTr("Core %1 %2%").arg(core.index).arg(Math.round(core.modelData * 100))

                                        Instruments.SegmentMeter {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            vertical: true
                                            count: 12
                                            segmentWidth: 3
                                            segmentLength: coresRow.coreBarWidth
                                            gap: 2
                                            value: core.modelData
                                        }

                                        StyledText {
                                            id: coreLabel

                                            anchors.horizontalCenter: parent.horizontalCenter
                                            visible: core.showLabel
                                            mono: true
                                            text: core.index
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.small
                                            Accessible.ignored: true
                                        }
                                    }
                                }
                            }

                            AnimatedBarChart {
                                visible: root.viewMode === "bars"
                                Layout.fillWidth: true
                                Layout.preferredHeight: 80
                                values: SystemUsage.cpuCores.map((v, idx) => ({
                                            label: `C${idx}`,
                                            value: Math.round(v * 100)
                                        }))
                                maxValue: 100
                                unit: "%"
                                barColor: Signal.palette.cue
                                accessibleName: qsTr("Per-core CPU utilization")
                            }
                        }
                    }
                }

                // GPU (live when present, explicit Unavailable when absent)
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: Config.dashboard.performance.showGpu
                    Layout.fillHeight: true
                    implicitHeight: headerHeight + (root.anyGpu ? gpuBody.implicitHeight : gpuUnavailable.implicitHeight) + 16
                    channel: "02"
                    title: root.anyGpu && SystemUsage.gpuName ? qsTr("GPU · %1").arg(root.shortName(SystemUsage.gpuName)) : qsTr("GPU")
                    context: root.anyGpu ? qsTr("%1 s window").arg(root.windowSeconds) : qsTr("unavailable")
                    contextColor: root.anyGpu ? Signal.palette.inkMuted : Signal.palette.inkMuted

                    StyledText {
                        id: gpuUnavailable

                        visible: !root.anyGpu
                        anchors.left: parent.left
                        anchors.right: parent.right
                        text: qsTr("GPU & VRAM telemetry unavailable on this system.")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        id: gpuBody

                        visible: root.anyGpu
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.normal

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Instruments.Eyebrow {
                                label: root.viewMode === "bars" ? qsTr("Recent GPU load · %") : qsTr("Load · 25 %/div")
                            }

                            Instruments.ScopeTrace {
                                visible: root.viewMode === "live"
                                Layout.fillWidth: true
                                Layout.preferredHeight: 80

                                samples: gpuBuffer.samples
                                persistence: gpuBuffer.persistence
                                window: Math.min(gpuBuffer.length, root.sampleWindow)
                                secondsPerSample: Experience.telemetryIntervalMs / 1000
                                traceColor: Signal.palette.cue
                                scanlines: Experience.scanlines

                                Accessible.role: Accessible.StaticText
                                Accessible.name: qsTr("GPU load trace, %1 seconds, now %2%").arg(root.windowSeconds).arg(Math.round(SystemUsage.gpuPerc * 100))
                            }

                            AnimatedBarChart {
                                visible: root.viewMode === "bars"
                                Layout.fillWidth: true
                                Layout.preferredHeight: 80
                                values: root.toChartBars(root.gpuWindowSamples, 18, 100)
                                maxValue: 100
                                unit: "%"
                                barColor: Signal.palette.cue
                                emptyText: qsTr("Collecting GPU samples…")
                                accessibleName: qsTr("Recent GPU utilization chart")
                            }
                        }

                        ColumnLayout {
                            Layout.alignment: Qt.AlignTop
                            Layout.minimumWidth: 144
                            Layout.preferredWidth: 144
                            Layout.maximumWidth: 144
                            spacing: Appearance.spacing.small

                            Instruments.Well {
                                Layout.fillWidth: true
                                implicitHeight: gpuUsageCol.implicitHeight + 12

                                Column {
                                    id: gpuUsageCol

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 10
                                    spacing: 2

                                    Instruments.Eyebrow {
                                        label: qsTr("Usage")
                                    }

                                    AnimatedNumber {
                                        value: Math.round(SystemUsage.gpuPerc * 100)
                                        suffix: "%"
                                        mono: true
                                        tabular: true
                                        pointSize: Appearance.font.size.extraLarge * 0.85
                                        fontWeight: Appearance.font.weight.medium
                                        color: Signal.palette.ink
                                    }
                                }
                            }

                            Instruments.Readout {
                                Layout.fillWidth: true

                                label: qsTr("Temp · VRAM")
                                value: SystemUsage.gpuTempAvailable ? root.displayTemp(SystemUsage.gpuTemp) : (SystemUsage.vramAvailable ? root.fmtKib(SystemUsage.vramUsed) : "")
                                unit: SystemUsage.gpuTempAvailable ? (Config.services.useFahrenheitPerformance ? "°F" : "°C") : ""
                                detail: SystemUsage.gpuTempAvailable && SystemUsage.vramAvailable ? root.fmtKib(SystemUsage.vramUsed) : ""
                                valueSize: (!SystemUsage.gpuTempAvailable && SystemUsage.vramAvailable) ? Appearance.font.size.large : Appearance.font.size.extraLarge * 0.85
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.hasRight
                spacing: Appearance.spacing.small

                // Memory
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: root.anyMem
                    Layout.fillHeight: !root.anyStorage && !root.anyNet && !root.anyBattery
                    implicitHeight: headerHeight + memBody.implicitHeight + 16
                    channel: "03"
                    title: qsTr("Memory")
                    context: SystemUsage.memTotal > 0 ? root.fmtKib(SystemUsage.memTotal) : "\u2014"

                    ColumnLayout {
                        id: memBody

                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.small

                        Accessible.role: Accessible.ProgressBar
                        Accessible.name: qsTr("Memory %1%").arg(Math.round(SystemUsage.memPerc * 100))

                        Instruments.Partition {
                            visible: root.viewMode === "live"
                            Layout.fillWidth: true

                            total: SystemUsage.memTotal
                            used: SystemUsage.memUsed
                            usedLabel: qsTr("%1 used").arg(root.fmtKib(SystemUsage.memUsed))
                        }

                        SignalHistoryGraph {
                            visible: root.viewMode === "live"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 48

                            samples: root.memWindowSamples
                            window: root.sampleWindow
                            maxValue: 1.0
                            lineColor: Signal.palette.signal
                            accessibleName: qsTr("Memory %1%").arg(Math.round(SystemUsage.memPerc * 100))
                        }

                        AnimatedBarChart {
                            visible: root.viewMode === "bars"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 72
                            values: root.toChartBars(root.memWindowSamples, 14, 100)
                            maxValue: 100
                            unit: "%"
                            emptyText: qsTr("Collecting memory samples…")
                            accessibleName: qsTr("Recent memory usage chart")
                        }

                        RowLayout {
                            Layout.fillWidth: true

                            AnimatedNumber {
                                visible: SystemUsage.memTotal > 0
                                value: Math.round(SystemUsage.memPerc * 100)
                                suffix: qsTr("% in use")
                                mono: true
                                tabular: true
                                pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }

                            StyledText {
                                visible: SystemUsage.memTotal <= 0
                                mono: true
                                text: "\u2014"
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            StyledText {
                                mono: true
                                text: SystemUsage.vramAvailable ? qsTr("VRAM: %1 / %2").arg(root.fmtKib(SystemUsage.vramUsed)).arg(root.fmtKib(SystemUsage.vramTotal)) : qsTr("VRAM: Unavailable")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }
                        }
                    }
                }

                // Storage
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: root.anyStorage
                    Layout.fillHeight: !root.anyNet && !root.anyBattery
                    implicitHeight: headerHeight + diskBody.implicitHeight + 16
                    channel: "04"
                    title: qsTr("Storage")
                    context: SystemUsage.disks.length === 1 ? qsTr("1 disk") : qsTr("%1 disks").arg(SystemUsage.disks.length)

                    ColumnLayout {
                        id: diskBody

                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.normal

                        StyledText {
                            visible: SystemUsage.disks.length === 0
                            text: qsTr("No mounted disks reported")
                            color: Signal.palette.inkMuted
                        }

                        AnimatedBarChart {
                            visible: root.viewMode === "bars" && SystemUsage.disks.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 76
                            values: SystemUsage.disks.map(d => ({
                                        label: d.mount,
                                        value: Math.round((d.perc ?? 0) * 100)
                                    }))
                            maxValue: 100
                            unit: "%"
                            accessibleName: qsTr("Disk usage distribution")
                        }

                        Repeater {
                            model: root.viewMode === "live" ? SystemUsage.disks : []

                            ColumnLayout {
                                id: disk

                                required property var modelData

                                Layout.fillWidth: true
                                spacing: 6

                                Accessible.role: Accessible.ProgressBar
                                Accessible.name: qsTr("%1 %2%").arg(disk.modelData.mount).arg(Math.round(disk.modelData.perc * 100))

                                Instruments.Eyebrow {
                                    Layout.fillWidth: true

                                    label: `${disk.modelData.mount} · ${root.fmtKib(disk.modelData.total)}`
                                }

                                Instruments.Partition {
                                    Layout.fillWidth: true

                                    total: disk.modelData.total
                                    used: disk.modelData.used
                                    usedLabel: qsTr("%1 used").arg(root.fmtKib(disk.modelData.used))
                                }
                            }
                        }
                    }
                }

                // Network
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: root.anyNet
                    Layout.fillHeight: !root.anyBattery
                    implicitHeight: headerHeight + netBody.implicitHeight + 16
                    channel: "05"
                    title: qsTr("Network")
                    context: qsTr("%1 samples").arg(root.netDownWindowSamples.length)

                    ColumnLayout {
                        id: netBody

                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.normal

                        Channel {
                            visible: root.viewMode === "live"
                            label: qsTr("Down")
                            history: root.netDownWindowSamples
                            speed: NetworkUsage.downloadSpeed
                        }

                        Channel {
                            visible: root.viewMode === "live"
                            label: qsTr("Up")
                            history: root.netUpWindowSamples
                            speed: NetworkUsage.uploadSpeed
                        }

                        AnimatedBarChart {
                            visible: root.viewMode === "bars"
                            Layout.fillWidth: true
                            Layout.preferredHeight: 84
                            values: root.toChartBars(root.netDownWindowSamples, 14, 1 / 1024)
                            unit: " KB/s"
                            barColor: Signal.palette.cue
                            emptyText: qsTr("Waiting for network samples…")
                            accessibleName: qsTr("Recent download throughput chart")
                        }
                    }
                }

                // Battery / Power (real battery & wattage when present, explicit Unavailable when absent)
                Instruments.Frame {
                    Layout.fillWidth: true

                    visible: Config.dashboard.performance.showBattery
                    Layout.fillHeight: true
                    implicitHeight: headerHeight + powerBody.implicitHeight + 16
                    channel: "06"
                    title: root.anyBattery ? qsTr("Battery & Power") : qsTr("Power")
                    context: !root.anyBattery && !root.hasPowerSensor ? qsTr("unavailable") : root.anyBattery ? (UPower.displayDevice.state === UPowerDeviceState.Charging ? qsTr("charging") : UPower.displayDevice.state === UPowerDeviceState.FullyCharged ? qsTr("full") : (root.hasPowerSensor ? `${root.liveWatts.toFixed(1)} W` : "")) : `${root.liveWatts.toFixed(1)} W`
                    contextColor: root.anyBattery && UPower.displayDevice.state === UPowerDeviceState.Charging ? Signal.palette.phosphor : Signal.palette.inkMuted

                    ColumnLayout {
                        id: powerBody

                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: Appearance.spacing.small

                        StyledText {
                            id: batteryUnavailable

                            visible: !root.anyBattery && !root.hasPowerSensor
                            Layout.fillWidth: true
                            text: qsTr("Battery / power sensor unavailable on this workstation.")
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                            wrapMode: Text.WordWrap
                        }

                        RowLayout {
                            id: batteryBody

                            visible: root.anyBattery
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            Accessible.role: Accessible.ProgressBar
                            Accessible.name: qsTr("Battery %1%").arg(Math.round(UPower.displayDevice.percentage * 100))

                            Item {
                                id: batteryBox

                                Layout.fillWidth: true
                                implicitHeight: 12

                                Instruments.SegmentMeter {
                                    count: Math.max(8, Math.floor((batteryBox.width + 2) / 5))
                                    segmentWidth: 3
                                    segmentLength: 12
                                    gap: 2
                                    value: UPower.displayDevice.percentage
                                    // Low charge is the only state worth amber.
                                    onColor: UPower.displayDevice.percentage < 0.2 ? Signal.palette.signal : Signal.palette.ink
                                }
                            }

                            AnimatedNumber {
                                Layout.preferredWidth: 48
                                value: Math.round(UPower.displayDevice.percentage * 100)
                                suffix: "%"
                                mono: true
                                tabular: true
                                pointSize: Appearance.font.size.small
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            StyledText {
                                mono: true
                                tabular: true
                                text: root.hasPowerSensor ? qsTr("Draw: %1 W").arg(root.liveWatts.toFixed(1)) : qsTr("Draw: \u2014")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            StyledText {
                                mono: true
                                text: qsTr("Profile: %1").arg(root.powerProfileLabel)
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }
                        }
                    }
                }
            }
        }

        // Channel 07: Local-first Workstation Insights & Screen Time
        Instruments.Frame {
            Layout.fillWidth: true
            implicitHeight: headerHeight + insightsBody.implicitHeight + 16
            channel: "07"
            title: qsTr("Workstation Insights")
            context: !WorkstationInsights.enabled ? qsTr("opt-in disabled") : WorkstationInsights.privateSession ? qsTr("private") : WorkstationInsights.paused ? qsTr("paused") : qsTr("local-only")
            contextColor: WorkstationInsights.recordingActive ? Signal.palette.phosphor : Signal.palette.inkMuted

            ColumnLayout {
                id: insightsBody

                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Appearance.spacing.normal

                RowLayout {
                    visible: !WorkstationInsights.enabled
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.normal

                    StyledText {
                        Layout.fillWidth: true
                        text: WorkstationInsights.collectionDisclosure
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        wrapMode: Text.WordWrap
                    }

                    TextButton {
                        text: qsTr("Enable Insights")
                        Accessible.name: qsTr("Enable local Workstation Insights")
                        onClicked: WorkstationInsights.setEnabled(true)
                    }
                }

                ColumnLayout {
                    visible: WorkstationInsights.enabled
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.normal

                        StyledText {
                            mono: true
                            tabular: true
                            text: qsTr("Today: %1").arg(root.fmtDuration(WorkstationInsights.todayTotalSeconds))
                            font.pointSize: Appearance.font.size.small
                            font.weight: Appearance.font.weight.medium
                        }

                        StyledText {
                            mono: true
                            tabular: true
                            text: qsTr("7d Avg: %1").arg(root.fmtDuration(WorkstationInsights.averageDailySeconds))
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            mono: true
                            tabular: true
                            text: qsTr("Δ Prev: %1%2").arg(WorkstationInsights.deltaVsPreviousDay >= 0 ? "+" : "-").arg(root.fmtDuration(Math.abs(WorkstationInsights.deltaVsPreviousDay)))
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        StyledText {
                            mono: true
                            tabular: true
                            text: qsTr("Agent: %1").arg(root.fmtDuration(WorkstationInsights.agentActivitySeconds))
                            color: Signal.palette.cue
                            font.pointSize: Appearance.font.size.small
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        ToggleButton {
                            label: WorkstationInsights.paused ? qsTr("Resume") : qsTr("Pause")
                            icon: WorkstationInsights.paused ? "player-play" : "player-pause"
                            toggled: WorkstationInsights.paused
                            verticalPadding: Appearance.padding.smaller
                            horizontalPadding: Appearance.padding.normal
                            onClicked: WorkstationInsights.paused ? WorkstationInsights.resume() : WorkstationInsights.pause()
                        }

                        ToggleButton {
                            label: qsTr("Private")
                            icon: "eye-off"
                            toggled: WorkstationInsights.privateSession
                            verticalPadding: Appearance.padding.smaller
                            horizontalPadding: Appearance.padding.normal
                            onClicked: WorkstationInsights.setPrivateSession(!WorkstationInsights.privateSession)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.normal

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Instruments.Eyebrow {
                                label: qsTr("7-day activity · min")
                            }

                            AnimatedBarChart {
                                showLabels: true
                                Layout.fillWidth: true
                                Layout.preferredHeight: 92
                                values: root.insightsWeeklyBars
                                unit: "m"
                                emptyText: qsTr("No recorded days yet")
                                accessibleName: qsTr("7-day workstation insights activity chart")
                            }

                            Instruments.Eyebrow {
                                label: qsTr("7×24 activity heatmap")
                            }

                            Column {
                                id: heatmapGrid

                                Layout.fillWidth: true
                                spacing: 2
                                Accessible.role: Accessible.StaticText
                                Accessible.name: qsTr("7 by 24 hour workstation activity heatmap")

                                Repeater {
                                    model: WorkstationInsights.dayHourHeatmap

                                    Row {
                                        id: heatRow

                                        required property var modelData
                                        required property int index

                                        spacing: 2

                                        Repeater {
                                            model: heatRow.modelData || []

                                            Rectangle {
                                                required property real modelData

                                                readonly property real intensity: root.heatmapPeak > 0 ? Math.max(0, Math.min(1, modelData / root.heatmapPeak)) : 0

                                                width: 14
                                                height: 6
                                                radius: 1 // fixed: 1px heatmap cell corner, not a theme corner
                                                color: modelData <= 0 ? Signal.palette.sunken : Qt.alpha(Signal.palette.signal, 0.25 + 0.75 * intensity)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.preferredWidth: 380
                            Layout.alignment: Qt.AlignTop
                            spacing: 6

                            Instruments.Eyebrow {
                                label: qsTr("Top apps · 7d")
                            }

                            StyledText {
                                visible: (WorkstationInsights.topApps || []).length === 0
                                text: qsTr("No app activity recorded in the last 7 days.")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                                wrapMode: Text.WordWrap
                            }

                            Repeater {
                                model: (WorkstationInsights.topApps || []).slice(0, 4)

                                RowLayout {
                                    id: topAppRow

                                    required property var modelData
                                    readonly property int limitMin: Number(WorkstationInsights.appLimits[modelData.appId] || 0)

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.smaller

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: topAppRow.modelData.appId
                                        elide: Text.ElideRight
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    StyledText {
                                        mono: true
                                        tabular: true
                                        text: root.fmtDuration(topAppRow.modelData.totalSeconds)
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.small
                                    }

                                    TextButton {
                                        text: topAppRow.limitMin > 0 ? qsTr("%1m").arg(topAppRow.limitMin) : qsTr("Limit")
                                        type: topAppRow.limitMin > 0 ? TextButton.Filled : TextButton.Tonal
                                        Accessible.name: topAppRow.limitMin > 0 ? qsTr("Remove %1 minute limit for %2").arg(topAppRow.limitMin).arg(topAppRow.modelData.appId) : qsTr("Set 60 minute daily limit for %1").arg(topAppRow.modelData.appId)
                                        onClicked: topAppRow.limitMin > 0 ? WorkstationInsights.removeAppLimit(topAppRow.modelData.appId) : WorkstationInsights.setAppLimit(topAppRow.modelData.appId, 60)
                                    }

                                    TextButton {
                                        text: qsTr("Exclude")
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Exclude %1 from insights").arg(topAppRow.modelData.appId)
                                        onClicked: WorkstationInsights.excludeApp(topAppRow.modelData.appId)
                                    }

                                    TextButton {
                                        text: qsTr("Delete")
                                        type: TextButton.Text
                                        Accessible.name: qsTr("Delete recorded history for %1").arg(topAppRow.modelData.appId)
                                        onClicked: WorkstationInsights.deleteAppHistory(topAppRow.modelData.appId)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    }

    // One network direction: eyebrow + current rate, trace beneath. The
    // trace autoscales to its own peak (floor 1 KiB/s) so quiet links stay
    // legible; the scale is stated in the eyebrow.
    component Channel: ColumnLayout {
        id: ch

        required property string label
        required property var history
        required property real speed
        readonly property real peak: Math.max(1024, ...ch.history)

        Layout.fillWidth: true
        spacing: 6

        RowLayout {
            Layout.fillWidth: true

            Instruments.Eyebrow {
                label: ch.label
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                mono: true
                text: root.rate(ch.speed)
                font.pointSize: Appearance.font.size.small
            }
        }

        SignalHistoryGraph {
            Layout.fillWidth: true
            Layout.preferredHeight: 44

            samples: ch.history
            window: Math.max(2, root.sampleWindow)
            maxValue: ch.peak
            lineColor: Signal.palette.cue
            accessibleName: qsTr("%1 rate trace, now %2, scale %3").arg(ch.label).arg(root.rate(ch.speed)).arg(root.rate(ch.peak))
        }

        StyledText {
            mono: true
            text: qsTr("scale 0–%1").arg(root.rate(ch.peak))
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
        }
    }
}
