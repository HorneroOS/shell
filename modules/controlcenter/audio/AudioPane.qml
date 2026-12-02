pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../../../services/profiles.js" as Profiles
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Audio. One column, four channels: Output, Input,
// Applications & Studio Routing, and PipeWire 10-band Equalizer. Every number
// is read from the PipeWire / horneroctl services; with no default device or
// DSP backend the panel readout says "unavailable".
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property string activeSection: "all" // all | output | input | apps | eq
    readonly property var sectionItems: [
        { id: "all", label: qsTr("All") },
        { id: "output", label: qsTr("Output") },
        { id: "input", label: qsTr("Input") },
        { id: "apps", label: qsTr("Apps") },
        { id: "eq", label: qsTr("Equalizer") }
    ]

    property bool routingAvailable: false
    property bool routingBusy: false
    property var routingStreams: []
    property var routingSinks: []
    property var zeroVolumeStreams: []
    property string routingError: ""

    // Audio Equalizer (PipeWire DSP / EasyEffects) state — distinct from Spectrum Visualizer.
    readonly property var eqFrequencies: ["32Hz", "64Hz", "125Hz", "250Hz", "500Hz", "1kHz", "2kHz", "4kHz", "8kHz", "16kHz"]
    readonly property var eqPresetCatalog: Profiles.AUDIO_EQ_PRESETS

    property string eqBackend: "none" // pipewire-filter-chain | pipewire-filter-chain+easyeffects | none
    readonly property bool eqAvailable: root.eqBackend !== "none"
    property bool eqEnabled: false
    property bool eqActive: false
    property bool eqDropinPresent: false
    property bool eqRestartRequired: false
    property bool eqStudioBypass: false
    property string eqStudioReason: ""
    property bool eqForced: false
    property string eqActivePreset: "flat"
    property var eqBands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real eqPreampDb: 0.0
    property real eqBalance: 0.0 // -1.0 Left .. +1.0 Right
    property bool eqMono: false
    property bool eqRestartingPipewire: false
    property string eqStatusText: ""
    property var _eqCommandQueue: []

    readonly property bool eqStudioGuarded: Experience.studio || root.eqStudioBypass || root.eqStudioReason.length > 0
    readonly property bool eqBypassed: !root.eqEnabled || (root.eqStudioGuarded && !root.eqForced)
    readonly property real eqAutoPreampDb: root.eqAvailable ? root.eqPreampDb : Profiles.computeAudioEqAutoPreampDb(root.eqBands)
    readonly property real eqMaxBoostDb: {
        let peak = 0;
        for (let i = 0; i < root.eqBands.length; i++) {
            if (root.eqBands[i] > peak)
                peak = root.eqBands[i];
        }
        return peak;
    }

    function eqPresetLabel(presetId: string): string {
        const key = String(presetId || "").trim().toLowerCase();
        if (key === "custom")
            return qsTr("Custom");
        for (let i = 0; i < root.eqPresetCatalog.length; i++) {
            if (root.eqPresetCatalog[i].id === key)
                return root.eqPresetCatalog[i].label;
        }
        return presetId || "Flat";
    }

    function applyEqStatusPayload(parsed: var): void {
        if (!parsed)
            return;
        if (!parsed.available) {
            root.eqBackend = "none";
            root.eqEnabled = false;
            root.eqActive = false;
            root.eqDropinPresent = false;
            root.eqRestartRequired = false;
            root.eqStudioBypass = false;
            root.eqStudioReason = "";
            root.eqForced = false;
            return;
        }
        root.eqBackend = parsed.backend || "pipewire-filter-chain";
        root.eqEnabled = !!parsed.enabled;
        root.eqActive = !!parsed.active;
        root.eqDropinPresent = !!parsed.dropinPresent;
        root.eqRestartRequired = !!parsed.restartRequired;
        root.eqStudioBypass = !!parsed.studioBypass;
        root.eqStudioReason = parsed.studioReason || "";
        root.eqForced = !!parsed.forced;
        root.eqActivePreset = parsed.preset || "flat";
        root.eqBands = Array.isArray(parsed.bands) && parsed.bands.length === 10
            ? parsed.bands.slice()
            : [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        root.eqPreampDb = typeof parsed.preampDb === "number" ? parsed.preampDb : Profiles.computeAudioEqAutoPreampDb(root.eqBands);
        root.eqBalance = typeof parsed.balance === "number" ? parsed.balance : 0.0;
        root.eqMono = !!parsed.mono;
    }

    function probeEqBackend(): void {
        if (eqProbeProc.running)
            return;
        eqProbeProc.out = "";
        eqProbeProc.command = ["horneroctl", "--json", "audio", "eq", "status"];
        eqProbeProc.running = true;
    }

    function _eqArgsWithPolicy(baseArgs: var, allowForce: bool): var {
        const argv = ["horneroctl", "--json", "audio", "eq"].concat(baseArgs);
        if (allowForce && root.eqForced)
            argv.push("--force");
        argv.push("--yes");
        return argv;
    }

    function _enqueueEqCommand(key: string, argv: var): void {
        if (!root.eqAvailable)
            return;
        const queue = root._eqCommandQueue.filter(item => item.key !== key);
        if (key === "preset" || key === "reset" || key === "disable") {
            // Preset/reset/disable supersedes any queued per-band edits.
            const pruned = queue.filter(item => !item.key.startsWith("set-band:"));
            pruned.push({ key: key, argv: argv });
            root._eqCommandQueue = pruned;
        } else {
            queue.push({ key: key, argv: argv });
            root._eqCommandQueue = queue;
        }
        root._flushEqQueue();
    }

    function _flushEqQueue(): void {
        if (!root.eqAvailable || eqApplyProc.running || root._eqCommandQueue.length === 0)
            return;
        const next = root._eqCommandQueue[0];
        root._eqCommandQueue = root._eqCommandQueue.slice(1);
        eqApplyProc.out = "";
        eqApplyProc.err = "";
        eqApplyProc.command = next.argv;
        eqApplyProc.running = true;
    }

    function applyEqPreset(presetId: string): void {
        let matched = null;
        for (let i = 0; i < root.eqPresetCatalog.length; i++) {
            if (root.eqPresetCatalog[i].id === presetId) {
                matched = root.eqPresetCatalog[i];
                break;
            }
        }
        if (!matched)
            return;
        root.eqActivePreset = matched.id;
        root.eqBands = matched.bands.slice();
        root.eqPreampDb = Profiles.computeAudioEqAutoPreampDb(root.eqBands);
        root.eqEnabled = true;
        if (root.eqStudioGuarded && !root.eqForced) {
            root.eqStatusText = qsTr("Studio Pro-Audio bypass guard active — click Override to apply %1.").arg(matched.label);
        }
        root._enqueueEqCommand("preset", root._eqArgsWithPolicy(["preset", matched.id], true));
    }

    function setEqBand(index: int, valueDb: real): void {
        if (index < 0 || index >= root.eqBands.length)
            return;
        const clamped = Math.max(-12.0, Math.min(12.0, Math.round(valueDb * 2) / 2));
        const next = root.eqBands.slice();
        next[index] = clamped;
        root.eqBands = next;
        root.eqPreampDb = Profiles.computeAudioEqAutoPreampDb(next);
        root.eqActivePreset = "custom";
        root.eqEnabled = true;
        root._enqueueEqCommand(`set-band:${index}`, root._eqArgsWithPolicy(["set-band", String(index), clamped.toFixed(1)], true));
    }

    function setEqBalance(val: real): void {
        const clamped = Math.max(-1.0, Math.min(1.0, Math.round(val * 20) / 20));
        root.eqBalance = clamped;
        root.eqEnabled = true;
        root._enqueueEqCommand("balance", root._eqArgsWithPolicy(["balance", clamped.toFixed(2)], true));
    }

    function setEqMono(enabled: bool): void {
        root.eqMono = !!enabled;
        root.eqEnabled = true;
        root._enqueueEqCommand("mono", root._eqArgsWithPolicy(["mono", root.eqMono ? "on" : "off"], true));
    }

    function toggleEqBypass(): void {
        if (!root.eqAvailable)
            return;
        if (root.eqEnabled) {
            root.eqEnabled = false;
            root._enqueueEqCommand("disable", root._eqArgsWithPolicy(["disable"], false));
        } else {
            root.eqEnabled = true;
            root._enqueueEqCommand("enable", root._eqArgsWithPolicy(["enable"], true));
        }
    }

    function toggleStudioOverride(): void {
        if (!root.eqAvailable)
            return;
        if (root.eqForced) {
            root.eqForced = false;
            root.eqEnabled = false;
            root._enqueueEqCommand("disable", root._eqArgsWithPolicy(["disable"], false));
        } else {
            root.eqForced = true;
            root.eqEnabled = true;
            root._enqueueEqCommand("enable", root._eqArgsWithPolicy(["enable"], true));
        }
    }

    function resetEq(): void {
        root.eqActivePreset = "flat";
        root.eqBands = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        root.eqPreampDb = 0.0;
        root.eqBalance = 0.0;
        root.eqMono = false;
        root.eqEnabled = false;
        root.eqForced = false;
        root.eqStatusText = qsTr("Equalizer reset to Flat.");
        root._enqueueEqCommand("reset", root._eqArgsWithPolicy(["reset"], false));
    }

    function restartPipewireServices(): void {
        if (pwRestartProc.running)
            return;
        root.eqRestartingPipewire = true;
        root.eqStatusText = qsTr("Restarting PipeWire services…");
        pwRestartProc.command = ["systemctl", "--user", "restart", "pipewire", "pipewire-pulse", "wireplumber"];
        pwRestartProc.running = true;
    }

    function refreshRouting(): void {
        if (routingProc.running)
            return;
        routingProc.command = ["horneroctl", "--json", "studio", "routing", "status"];
        routingProc.running = true;
    }

    function fixStreamVolume(streamId: string): void {
        if (root.routingBusy || routingMutProc.running || streamId.length === 0)
            return;
        root.routingBusy = true;
        root.routingError = "";
        routingMutProc.command = ["horneroctl", "--json", "studio", "routing", "fix-volume", streamId, "100", "--yes"];
        routingMutProc.running = true;
    }

    function moveStreamToSink(streamId: string, sinkName: string): void {
        if (root.routingBusy || routingMutProc.running || streamId.length === 0 || sinkName.length === 0)
            return;
        root.routingBusy = true;
        root.routingError = "";
        routingMutProc.command = ["horneroctl", "--json", "studio", "routing", "move-stream", streamId, sinkName, "--yes"];
        routingMutProc.running = true;
    }

    function sinkLabel(sinkName: string): string {
        for (let i = 0; i < root.routingSinks.length; i++) {
            const sk = root.routingSinks[i];
            if (sk.name === sinkName || sk.id === sinkName)
                return sk.description || sk.name || sinkName;
        }
        return sinkName.length > 0 ? sinkName : qsTr("Default");
    }

    Component.onCompleted: {
        root.refreshRouting();
        root.probeEqBackend();
    }

    Connections {
        target: Experience

        function onStudioChanged(): void {
            root.probeEqBackend();
        }
    }

    Connections {
        target: Audio

        function onStreamsChanged(): void {
            routingDebounce.restart();
        }
    }

    Timer {
        id: routingDebounce

        interval: 250
        repeat: false
        onTriggered: root.refreshRouting()
    }

    Process {
        id: eqProbeProc

        property string out: ""

        stdout: StdioCollector {
            onStreamFinished: eqProbeProc.out = text
        }
        onExited: exitCode => {
            const parsed = Profiles.parseAudioEqStatus(eqProbeProc.out);
            if (exitCode !== 0 && !parsed.available) {
                root.eqBackend = "none";
                root.eqStatusText = "";
                return;
            }
            root.applyEqStatusPayload(parsed);
        }
    }

    Process {
        id: eqApplyProc

        property string out: ""
        property string err: ""

        stdout: StdioCollector {
            onStreamFinished: eqApplyProc.out = text
        }
        stderr: StdioCollector {
            onStreamFinished: eqApplyProc.err = text
        }
        onExited: exitCode => {
            const parsed = Profiles.parseAudioEqStatus(eqApplyProc.out);
            if (parsed.errorCode === "studio-bypass") {
                root.applyEqStatusPayload(parsed);
                root.eqStudioBypass = true;
                root.eqForced = false;
                root.eqStatusText = parsed.error || qsTr("Studio Pro-Audio bypass guard refused coloration.");
            } else if (exitCode === 0 && parsed.ok) {
                root.applyEqStatusPayload(parsed);
                if (root.eqActive)
                    root.eqStatusText = qsTr("DSP Equalizer active (%1).").arg(root.eqPresetLabel(root.eqActivePreset));
                else if (root.eqRestartRequired && root.eqEnabled)
                    root.eqStatusText = qsTr("DSP configuration saved — restart PipeWire to activate.");
                else
                    root.eqStatusText = qsTr("DSP Equalizer bypassed.");
            } else {
                const errLine = eqApplyProc.err.trim().split("\n")[0];
                root.eqStatusText = parsed.error || errLine || qsTr("DSP apply failed (exit %1).").arg(exitCode);
            }
            root._flushEqQueue();
        }
    }

    Process {
        id: pwRestartProc

        onExited: exitCode => {
            root.eqRestartingPipewire = false;
            if (exitCode !== 0)
                root.eqStatusText = qsTr("PipeWire restart failed (exit %1).").arg(exitCode);
            else
                root.eqStatusText = qsTr("PipeWire services restarted.");
            root.probeEqBackend();
            root.refreshRouting();
        }
    }

    Process {
        id: routingProc

        stdout: StdioCollector {
            onStreamFinished: {
                const res = Profiles.parseRoutingStatus(text);
                root.routingAvailable = res.available;
                root.routingStreams = res.streams;
                root.routingSinks = res.sinks;
                root.zeroVolumeStreams = res.zeroVolumeStreams;
                if (res.available)
                    root.routingError = "";
            }
        }
        onExited: (exitCode, exitStatus) => {
            if ((exitCode !== 0 || exitStatus !== 0) && !root.routingAvailable) {
                root.routingStreams = [];
                root.routingSinks = [];
                root.zeroVolumeStreams = [];
            }
        }
    }

    Process {
        id: routingMutProc

        stdout: StdioCollector {
            onStreamFinished: {
                const res = Profiles.parseProfileApply(text);
                if (!res.ok)
                    root.routingError = res.error || qsTr("Routing update failed.");
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim().length > 0 && root.routingError.length === 0)
                    root.routingError = text.trim().split("\n")[0];
            }
        }
        onExited: (exitCode, exitStatus) => {
            root.routingBusy = false;
            if ((exitCode !== 0 || exitStatus !== 0) && root.routingError.length === 0)
                root.routingError = qsTr("Routing update failed (exit %1).").arg(exitCode);
            root.refreshRouting();
        }
    }

    ClippingRectangle {
        id: clipRect

        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal
        radius: border.innerRadius
        color: "transparent"

        StyledFlickable {
            id: flick

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large
            flickableDirection: Flickable.VerticalFlick
            contentHeight: contentLayout.height

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: flick
            }

            ColumnLayout {
                id: contentLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: implicitHeight
                spacing: Appearance.spacing.large

                PaneHeader {
                    paneId: "audio"
                }

                SegmentedControl {
                    id: sectionFilter

                    model: root.sectionItems
                    currentIndex: {
                        for (let i = 0; i < root.sectionItems.length; i++) {
                            if (root.sectionItems[i].id === root.activeSection)
                                return i;
                        }
                        return 0;
                    }
                    accessibleName: qsTr("Audio sections")
                    onActivated: index => {
                        const entry = root.sectionItems[index];
                        if (entry)
                            root.activeSection = entry.id;
                    }
                }

                ChannelPanel {
                    readonly property bool sectionShown: root.activeSection === "all" || root.activeSection === "output"

                    visible: opacity > 0.01
                    opacity: sectionShown ? 1 : 0
                    title: qsTr("Output")
                    readoutAvailable: Audio.sink !== null
                    readout: Audio.sink ? qsTr("%1 devices").arg(Audio.sinks.length) : ""

                    Behavior on opacity {
                        FadeAnim {}
                    }

                    StreamLevel {
                        name: Audio.sink?.description || qsTr("No output device")
                        glyph: "device-speaker"
                        available: !!Audio.sink?.audio
                        level: Audio.volume
                        muted: Audio.muted
                        sliderName: qsTr("Output volume")
                        muteName: qsTr("Mute output")
                        onLevelMoved: value => Audio.setVolume(value)
                        onMuteToggled: muted => {
                            if (Audio.sink?.audio)
                                Audio.sink.audio.muted = muted;
                        }
                    }

                    Repeater {
                        model: Audio.sinks

                        delegate: DeviceRow {
                            required property var modelData

                            label: modelData.description
                            detail: modelData.name
                            glyph: Audio.sink?.id === modelData.id ? "device-speaker" : "devices"
                            current: Audio.sink?.id === modelData.id
                            currentSpoken: qsTr(", current output")
                            onActivated: Audio.setAudioSink(modelData)
                        }
                    }

                    SettingRow {
                        visible: Audio.sinks.length === 0
                        label: qsTr("No output devices found")
                        description: qsTr("PipeWire reported no sinks. Check that PipeWire and WirePlumber are running.")
                    }
                }

                ChannelPanel {
                    readonly property bool sectionShown: root.activeSection === "all" || root.activeSection === "input"

                    visible: opacity > 0.01
                    opacity: sectionShown ? 1 : 0
                    title: qsTr("Input")
                    readoutAvailable: Audio.source !== null
                    readout: Audio.source ? qsTr("%1 devices").arg(Audio.sources.length) : ""

                    Behavior on opacity {
                        FadeAnim {}
                    }

                    StreamLevel {
                        name: Audio.source?.description || qsTr("No input device")
                        glyph: "microphone"
                        available: !!Audio.source?.audio
                        level: Audio.sourceVolume
                        muted: Audio.sourceMuted
                        sliderName: qsTr("Input volume")
                        muteName: qsTr("Mute input")
                        onLevelMoved: value => Audio.setSourceVolume(value)
                        onMuteToggled: muted => {
                            if (Audio.source?.audio)
                                Audio.source.audio.muted = muted;
                        }
                    }

                    Repeater {
                        model: Audio.sources

                        delegate: DeviceRow {
                            required property var modelData

                            label: modelData.description
                            detail: modelData.name
                            glyph: "microphone"
                            current: Audio.source?.id === modelData.id
                            currentSpoken: qsTr(", current input")
                            onActivated: Audio.setAudioSource(modelData)
                        }
                    }

                    SettingRow {
                        visible: Audio.sources.length === 0
                        label: qsTr("No input devices found")
                        description: qsTr("PipeWire reported no sources.")
                    }
                }

                ChannelPanel {
                    readonly property bool sectionShown: root.activeSection === "all" || root.activeSection === "apps"

                    visible: opacity > 0.01
                    opacity: sectionShown ? 1 : 0
                    title: qsTr("Applications")
                    readout: Audio.streams.length > 0 ? qsTr("%1 playing").arg(Audio.streams.length) : ""

                    Behavior on opacity {
                        FadeAnim {}
                    }

                    Repeater {
                        model: root.zeroVolumeStreams

                        delegate: SettingRow {
                            id: zeroVolRow

                            required property var modelData
                            readonly property string streamLabel: modelData.app_name || modelData.name || qsTr("Audio stream")

                            label: qsTr("%1 is at 0% volume").arg(streamLabel)
                            description: qsTr("Restore volume to 100% without changing mute state.")

                            StyledText {
                                text: qsTr("0% alert")
                                mono: true
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.signal
                            }

                            TextButton {
                                text: qsTr("Restore 100%")
                                Accessible.name: qsTr("Restore %1 volume to 100%").arg(zeroVolRow.streamLabel)
                                disabled: root.routingBusy
                                onClicked: root.fixStreamVolume(zeroVolRow.modelData.id)
                            }
                        }
                    }

                    Repeater {
                        model: Audio.streams

                        delegate: StreamLevel {
                            required property var modelData

                            name: Audio.getStreamName(modelData)
                            glyph: "apps"
                            available: !!modelData?.audio
                            level: Audio.getStreamVolume(modelData)
                            muted: Audio.getStreamMuted(modelData)
                            sliderName: qsTr("Volume for %1").arg(Audio.getStreamName(modelData))
                            muteName: qsTr("Mute %1").arg(Audio.getStreamName(modelData))
                            onLevelMoved: value => Audio.setStreamVolume(modelData, value)
                            onMuteToggled: muted => Audio.setStreamMuted(modelData, muted)
                        }
                    }

                    Repeater {
                        model: (root.routingAvailable && root.routingSinks.length > 1) ? root.routingStreams : []

                        delegate: SettingRow {
                            id: streamRouteRow

                            required property var modelData
                            readonly property string streamLabel: modelData.app_name || modelData.name || streamRouteRow.modelData.id

                            label: qsTr("Route %1").arg(streamLabel)
                            description: qsTr("Current output: %1").arg(root.sinkLabel(modelData.sink))

                            below: Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                Repeater {
                                    model: root.routingSinks

                                    delegate: ToggleButton {
                                        required property var modelData

                                        readonly property string targetSink: modelData.name || modelData.id
                                        readonly property bool isCurrentSink: streamRouteRow.modelData.sink === targetSink

                                        toggled: isCurrentSink
                                        label: modelData.description || targetSink
                                        accent: "signal"
                                        horizontalPadding: Appearance.padding.normal
                                        verticalPadding: Appearance.padding.smaller
                                        disabled: root.routingBusy || isCurrentSink
                                        onClicked: root.moveStreamToSink(streamRouteRow.modelData.id, targetSink)
                                    }
                                }
                            }
                        }
                    }

                    SettingRow {
                        visible: Audio.streams.length === 0 && root.routingStreams.length === 0
                        label: qsTr("No applications currently playing audio")
                    }

                    SettingRow {
                        label: qsTr("Stream routing")
                        description: root.routingError.length > 0
                            ? root.routingError
                            : (root.routingAvailable
                                ? qsTr("Route active streams between headphones and virtual Studio sinks.")
                                : qsTr("Live stream routing is unavailable (is horneroctl updated?)."))

                        TextButton {
                            text: qsTr("Refresh")
                            Accessible.name: qsTr("Refresh audio stream routing")
                            type: TextButton.Tonal
                            disabled: root.routingBusy
                            onClicked: root.refreshRouting()
                        }
                    }
                }

                ChannelPanel {
                    readonly property bool sectionShown: root.activeSection === "all" || root.activeSection === "eq"

                    visible: opacity > 0.01
                    opacity: sectionShown ? 1 : 0
                    title: qsTr("Audio Equalizer (PipeWire DSP)")
                    readoutAvailable: root.eqAvailable
                    readout: !root.eqAvailable
                        ? ""
                        : (root.eqStudioBypass && !root.eqForced
                            ? qsTr("STUDIO BYPASS")
                            : (!root.eqEnabled
                                ? qsTr("BYPASS")
                                : `${root.eqPresetLabel(root.eqActivePreset)} · ${root.eqAutoPreampDb.toFixed(1)} dB`))

                    Behavior on opacity {
                        FadeAnim {}
                    }

                    // Explicit Studio Pro-Audio Bypass Guard banner.
                    SettingRow {
                        visible: root.eqStudioGuarded || root.eqForced
                        label: qsTr("Studio Pro-Audio Bypass Guard")
                        description: root.eqForced
                            ? qsTr("Studio mode is active with bypass guard overridden (--force) — monitor coloration may occur.")
                            : (root.eqStudioReason.length > 0
                                ? root.eqStudioReason
                                : qsTr("Studio low-latency mode is active. DSP equalization is bypassed to keep studio monitors uncolored."))

                        ToggleButton {
                            toggled: root.eqForced
                            label: root.eqForced ? qsTr("Override active") : qsTr("Override")
                            accent: "signal"
                            disabled: !root.eqAvailable
                            onClicked: root.toggleStudioOverride()
                        }
                    }

                    // Explicit PipeWire service restart row when 99-hornero-eq.conf needs daemon reload.
                    SettingRow {
                        visible: root.eqAvailable && root.eqRestartRequired && !root.eqStudioBypass
                        label: qsTr("PipeWire restart required")
                        description: qsTr("99-hornero-eq.conf is staged. Restart PipeWire user services to load the 10-band filter-chain.")

                        TextButton {
                            text: root.eqRestartingPipewire ? qsTr("Restarting…") : qsTr("Restart PipeWire")
                            Accessible.name: qsTr("Restart PipeWire audio services")
                            type: TextButton.Tonal
                            disabled: root.eqRestartingPipewire
                            onClicked: root.restartPipewireServices()
                        }
                    }

                    // Honest unavailable banner when horneroctl audio eq backend is absent.
                    SettingRow {
                        visible: !root.eqAvailable
                        label: qsTr("DSP backend unavailable")
                        description: qsTr("No PipeWire filter-chain, EasyEffects, or horneroctl audio eq backend was detected. Update horneroctl to enable live EQ processing.")

                        TextButton {
                            text: qsTr("Probe")
                            Accessible.name: qsTr("Probe DSP equalizer backend")
                            type: TextButton.Tonal
                            onClicked: root.probeEqBackend()
                        }
                    }

                    SettingRow {
                        label: qsTr("Equalizer & Spectrum separation")
                        description: root.eqStatusText.length > 0
                            ? root.eqStatusText
                            : qsTr("10-band PipeWire DSP / EasyEffects stage (independent of the read-only Spectrum Visualizer).")

                        ToggleButton {
                            toggled: root.eqBypassed
                            label: qsTr("Bypass")
                            accent: "alert"
                            disabled: !root.eqAvailable || (root.eqStudioGuarded && !root.eqForced)
                            onClicked: root.toggleEqBypass()
                        }

                        TextButton {
                            text: qsTr("Reset")
                            Accessible.name: qsTr("Reset equalizer to Flat")
                            type: TextButton.Tonal
                            disabled: !root.eqAvailable
                            onClicked: root.resetEq()
                        }
                    }

                    SettingRow {
                        label: qsTr("Presets")
                        description: qsTr("Active curve: %1").arg(root.eqPresetLabel(root.eqActivePreset))

                        below: Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.eqPresetCatalog

                                delegate: ToggleButton {
                                    required property var modelData

                                    toggled: root.eqActivePreset === modelData.id
                                    label: modelData.label
                                    accent: "signal"
                                    horizontalPadding: Appearance.padding.normal
                                    verticalPadding: Appearance.padding.smaller
                                    disabled: !root.eqAvailable
                                    onClicked: root.applyEqPreset(modelData.id)
                                }
                            }
                        }
                    }

                    SettingRow {
                        label: qsTr("10-band EQ (32Hz – 16kHz)")
                        description: qsTr("Range -12.0 dB to +12.0 dB per ISO octave band.")

                        below: ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.smaller

                            Repeater {
                                model: root.eqFrequencies.length

                                delegate: RowLayout {
                                    id: bandRow

                                    required property int index
                                    readonly property real gainDb: root.eqBands[index] ?? 0

                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.normal
                                    opacity: root.eqBypassed ? 0.55 : 1.0

                                    StyledText {
                                        Layout.preferredWidth: 52
                                        mono: true
                                        text: root.eqFrequencies[bandRow.index]
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                    }

                                    StyledSlider {
                                        Layout.fillWidth: true
                                        implicitHeight: Appearance.padding.normal * 3
                                        from: -12.0
                                        to: 12.0
                                        stepSize: 0.5
                                        value: bandRow.gainDb
                                        enabled: root.eqAvailable && (!root.eqStudioGuarded || root.eqForced)
                                        accessibleName: qsTr("%1 equalizer band").arg(root.eqFrequencies[bandRow.index])
                                        onMoved: root.setEqBand(bandRow.index, value)
                                    }

                                    StyledText {
                                        Layout.preferredWidth: 58
                                        horizontalAlignment: Text.AlignRight
                                        mono: true
                                        text: (bandRow.gainDb >= 0 ? "+" : "") + bandRow.gainDb.toFixed(1) + " dB"
                                        font.pointSize: Appearance.font.size.small
                                        color: bandRow.gainDb === 0 ? Signal.palette.inkMuted : Signal.palette.ink
                                    }
                                }
                            }
                        }
                    }

                    SettingRow {
                        label: qsTr("Automatic preamp headroom")
                        description: root.eqAvailable
                            ? qsTr("Auto-computed to prevent clipping on +%1 dB peak boost.").arg(root.eqMaxBoostDb.toFixed(1))
                            : qsTr("Auto-computed by horneroctl from peak positive band gain.")

                        StyledText {
                            mono: true
                            tabular: true
                            text: root.eqAvailable
                                ? ((root.eqAutoPreampDb >= 0 ? "+" : "") + root.eqAutoPreampDb.toFixed(1) + " dB")
                                : "—"
                            font.pointSize: Appearance.font.size.small
                            color: root.eqAvailable ? Signal.palette.ink : Signal.palette.inkMuted
                        }
                    }

                    SettingRow {
                        label: qsTr("Stereo balance & mono fold-down")
                        description: root.eqMono
                            ? qsTr("Mono output enabled (L+R summed).")
                            : (Math.abs(root.eqBalance) < 0.01
                                ? qsTr("Balance centered.")
                                : (root.eqBalance < 0
                                    ? qsTr("Shifted %1% left.").arg(Math.round(-root.eqBalance * 100))
                                    : qsTr("Shifted %1% right.").arg(Math.round(root.eqBalance * 100))))

                        ToggleButton {
                            toggled: root.eqMono
                            label: qsTr("Mono")
                            accent: "signal"
                            disabled: !root.eqAvailable || (root.eqStudioGuarded && !root.eqForced)
                            onClicked: root.setEqMono(!root.eqMono)
                        }

                        below: RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            StyledText {
                                mono: true
                                text: qsTr("L")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }

                            StyledSlider {
                                Layout.fillWidth: true
                                implicitHeight: Appearance.padding.normal * 3
                                from: -1.0
                                to: 1.0
                                stepSize: 0.05
                                value: root.eqBalance
                                enabled: root.eqAvailable && !root.eqMono && (!root.eqStudioGuarded || root.eqForced)
                                accessibleName: qsTr("Stereo balance")
                                onMoved: root.setEqBalance(value)
                            }

                            StyledText {
                                mono: true
                                text: qsTr("R")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }
                        }
                    }
                }
            }
        }
    }

    InnerBorder {
        id: border

        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }
}
