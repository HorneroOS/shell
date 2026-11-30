pragma ComponentBehavior: Bound

import ".."
import "../components"
import "../../../services/profiles.js" as Profiles
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import Quickshell.Io
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

// Control Center › Audio. One column, three channels: Output, Input and
// Applications. Every number is read from the PipeWire service through
// the Audio singleton; with no default device the level rows say
// "unavailable". The meters show the set level of each node, not a live
// signal peak.
Item {
    id: root

    required property Session session

    anchors.fill: parent

    property bool routingAvailable: false
    property bool routingBusy: false
    property var routingStreams: []
    property var routingSinks: []
    property var zeroVolumeStreams: []
    property string routingError: ""

    // Audio Equalizer (PipeWire DSP / EasyEffects) state — distinct from Spectrum Visualizer.
    readonly property var eqFrequencies: ["32Hz", "64Hz", "125Hz", "250Hz", "500Hz", "1kHz", "2kHz", "4kHz", "8kHz", "16kHz"]
    readonly property var eqPresets: ({
        "Flat": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        "Warm": [3.0, 2.5, 1.5, 0.5, 0, -0.5, -1.0, -1.5, -2.0, -2.0],
        "Vocal": [-2.0, -1.5, 0, 1.5, 3.0, 3.5, 2.5, 1.0, 0, -1.0],
        "Bass Boost": [5.0, 4.5, 3.0, 1.5, 0, 0, 0, 0, 0, 0],
        "Studio Monitor": [0.5, 0.5, 0, 0, 0, 0, 0.5, 0.5, 0, 0],
        "Late Night": [-3.0, -1.5, 0.5, 1.5, 2.0, 1.5, 1.0, 0, -1.5, -2.5]
    })
    readonly property var eqPresetNames: ["Flat", "Warm", "Vocal", "Bass Boost", "Studio Monitor", "Late Night"]

    property string eqBackend: "none" // horneroctl | easyeffects | pipewire-filter-chain | none
    readonly property bool eqAvailable: root.eqBackend !== "none"
    property bool eqBypass: Experience.studio
    property bool eqStudioGuarded: Experience.studio
    property string eqActivePreset: "Flat"
    property var eqBands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real eqPreampDb: 0.0
    property bool eqSafetyCap: true
    property real eqBalance: 0.0 // -1.0 Left .. +1.0 Right
    property bool eqMono: false
    property string eqStatusText: ""

    readonly property real eqMaxBoostDb: {
        let peak = 0;
        for (let i = 0; i < root.eqBands.length; i++) {
            if (root.eqBands[i] > peak)
                peak = root.eqBands[i];
        }
        return peak;
    }
    readonly property real eqEffectivePreampDb: root.eqSafetyCap
        ? Math.min(root.eqPreampDb, -root.eqMaxBoostDb)
        : root.eqPreampDb
    readonly property bool eqEffectiveBypass: root.eqBypass || root.eqStudioGuarded

    function probeEqBackend(): void {
        if (eqProbeProc.running)
            return;
        eqProbeProc.out = "";
        eqProbeProc.command = [
            "sh", "-c",
            'if command -v horneroctl >/dev/null 2>&1 && horneroctl --json audio eq status >/dev/null 2>&1; then '
            + '  echo "horneroctl"; horneroctl --json audio eq status 2>/dev/null || true; '
            + 'elif command -v easyeffects >/dev/null 2>&1; then '
            + '  echo "easyeffects"; '
            + 'elif command -v pw-cli >/dev/null 2>&1 && (systemctl --user is-active filter-chain >/dev/null 2>&1 || [ -d "$HOME/.config/pipewire/filter-chain.conf.d" ]); then '
            + '  echo "pipewire-filter-chain"; '
            + 'else echo "none"; fi'
        ];
        eqProbeProc.running = true;
    }

    function applyEqPreset(name: string): void {
        const vals = root.eqPresets[name];
        if (!vals)
            return;
        root.eqActivePreset = name;
        root.eqBands = vals.slice();
        if (root.eqStudioGuarded)
            root.eqStatusText = qsTr("Preset %1 staged (Studio Pro-Audio bypass guard active).").arg(name);
        root.scheduleEqApply();
    }

    function setEqBand(index: int, valueDb: real): void {
        if (index < 0 || index >= root.eqBands.length)
            return;
        const clamped = Math.max(-12.0, Math.min(12.0, Math.round(valueDb * 2) / 2));
        const next = root.eqBands.slice();
        next[index] = clamped;
        root.eqBands = next;
        root.eqActivePreset = "Custom";
        root.scheduleEqApply();
    }

    function resetEq(): void {
        root.eqActivePreset = "Flat";
        root.eqBands = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        root.eqPreampDb = 0.0;
        root.eqSafetyCap = true;
        root.eqBalance = 0.0;
        root.eqMono = false;
        root.eqBypass = Experience.studio;
        root.eqStudioGuarded = Experience.studio;
        root.eqStatusText = qsTr("Equalizer reset to Flat.");
        root.scheduleEqApply();
    }

    function scheduleEqApply(): void {
        if (root.eqAvailable)
            eqApplyDebounce.restart();
    }

    function applyEqNow(): void {
        if (!root.eqAvailable || eqApplyProc.running)
            return;
        const bandsStr = root.eqBands.map(v => v.toFixed(1)).join(",");
        if (root.eqBackend === "horneroctl") {
            eqApplyProc.command = [
                "horneroctl", "--json", "audio", "eq", "apply",
                "--preset", root.eqActivePreset,
                "--bands", bandsStr,
                "--preamp", root.eqEffectivePreampDb.toFixed(1),
                "--balance", root.eqBalance.toFixed(2),
                "--mono", root.eqMono ? "true" : "false",
                "--bypass", root.eqEffectiveBypass ? "true" : "false",
                "--yes"
            ];
        } else if (root.eqBackend === "easyeffects") {
            eqApplyProc.command = [
                "easyeffects", "-b", root.eqEffectiveBypass ? "1" : "2"
            ];
        } else {
            eqApplyProc.command = [
                "pw-metadata", "-n", "settings", "0", "hornero.eq.bypass",
                root.eqEffectiveBypass ? "1" : "0"
            ];
        }
        eqApplyProc.running = true;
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
            root.eqStudioGuarded = Experience.studio;
            if (Experience.studio)
                root.eqBypass = true;
            root.scheduleEqApply();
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

    Timer {
        id: eqApplyDebounce

        interval: 150
        repeat: false
        onTriggered: root.applyEqNow()
    }

    Process {
        id: eqProbeProc

        property string out: ""

        stdout: StdioCollector {
            onStreamFinished: eqProbeProc.out = text
        }
        onExited: {
            const lines = eqProbeProc.out.trim().split(/\r?\n/);
            const backend = (lines[0] || "none").trim();
            root.eqBackend = backend;
            if (backend === "horneroctl" && lines.length > 1) {
                try {
                    const payload = JSON.parse(lines.slice(1).join("\n"));
                    const d = payload.data ?? {};
                    if (Array.isArray(d.bands) && d.bands.length === 10)
                        root.eqBands = d.bands.map(Number);
                    if (typeof d.preset === "string" && d.preset)
                        root.eqActivePreset = d.preset;
                    if (typeof d.preamp_db === "number")
                        root.eqPreampDb = d.preamp_db;
                    if (typeof d.balance === "number")
                        root.eqBalance = d.balance;
                    if (typeof d.mono === "boolean")
                        root.eqMono = d.mono;
                    if (typeof d.bypass === "boolean" && !root.eqStudioGuarded)
                        root.eqBypass = d.bypass;
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: eqApplyProc

        onExited: exitCode => {
            if (exitCode !== 0)
                root.eqStatusText = qsTr("DSP apply failed (exit %1).").arg(exitCode);
            else
                root.eqStatusText = root.eqEffectiveBypass ? qsTr("DSP Equalizer bypassed.") : qsTr("DSP Equalizer active (%1).").arg(root.eqActivePreset);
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

                ChannelPanel {
                    title: qsTr("Output")
                    readoutAvailable: Audio.sink !== null
                    readout: Audio.sink ? qsTr("%1 devices").arg(Audio.sinks.length) : ""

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
                    title: qsTr("Input")
                    readoutAvailable: Audio.source !== null
                    readout: Audio.source ? qsTr("%1 devices").arg(Audio.sources.length) : ""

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
                    title: qsTr("Applications")
                    readout: Audio.streams.length > 0 ? qsTr("%1 playing").arg(Audio.streams.length) : ""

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
                    title: qsTr("Audio Equalizer (PipeWire DSP)")
                    readoutAvailable: root.eqAvailable
                    readout: !root.eqAvailable
                        ? ""
                        : (root.eqEffectiveBypass ? qsTr("BYPASS") : `${root.eqActivePreset} · ${root.eqEffectivePreampDb.toFixed(1)} dB`)

                    // Explicit Studio Pro-Audio Bypass Guard banner.
                    SettingRow {
                        visible: Experience.studio
                        label: qsTr("Studio Pro-Audio Bypass Guard")
                        description: root.eqStudioGuarded
                            ? qsTr("Studio low-latency mode is active. DSP equalization is bypassed to keep studio monitors uncolored.")
                            : qsTr("Studio mode is active with bypass guard overridden — monitor coloration may occur.")

                        ToggleButton {
                            toggled: root.eqStudioGuarded
                            label: root.eqStudioGuarded ? qsTr("Guard active") : qsTr("Override")
                            accent: "signal"
                            onClicked: {
                                root.eqStudioGuarded = !root.eqStudioGuarded;
                                if (root.eqStudioGuarded)
                                    root.eqBypass = true;
                                root.scheduleEqApply();
                            }
                        }
                    }

                    // Honest unavailable banner when neither PipeWire filter-chain, EasyEffects, nor horneroctl eq exists.
                    SettingRow {
                        visible: !root.eqAvailable
                        label: qsTr("DSP backend unavailable")
                        description: qsTr("No PipeWire filter-chain, EasyEffects, or horneroctl audio eq backend was detected. Install EasyEffects or update horneroctl to enable live EQ processing.")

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
                            toggled: root.eqEffectiveBypass
                            label: qsTr("Bypass")
                            accent: "alert"
                            disabled: root.eqStudioGuarded
                            onClicked: {
                                root.eqBypass = !root.eqBypass;
                                root.scheduleEqApply();
                            }
                        }

                        TextButton {
                            text: qsTr("Reset")
                            Accessible.name: qsTr("Reset equalizer to Flat")
                            type: TextButton.Tonal
                            onClicked: root.resetEq()
                        }
                    }

                    SettingRow {
                        label: qsTr("Presets")
                        description: qsTr("Active curve: %1").arg(root.eqActivePreset)

                        below: Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.eqPresetNames

                                delegate: ToggleButton {
                                    required property string modelData

                                    toggled: root.eqActivePreset === modelData
                                    label: modelData
                                    accent: "signal"
                                    horizontalPadding: Appearance.padding.normal
                                    verticalPadding: Appearance.padding.smaller
                                    onClicked: root.applyEqPreset(modelData)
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
                                    opacity: root.eqEffectiveBypass ? 0.55 : 1.0

                                    StyledText {
                                        Layout.preferredWidth: 52
                                        mono: true
                                        text: root.eqFrequencies[bandRow.index]
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                    }

                                    StyledSlider {
                                        Layout.fillWidth: true
                                        from: -12.0
                                        to: 12.0
                                        stepSize: 0.5
                                        value: bandRow.gainDb
                                        enabled: root.eqAvailable && !root.eqEffectiveBypass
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
                        label: qsTr("Preamp & safety headroom")
                        description: root.eqSafetyCap
                            ? qsTr("Safety cap active: preamp clamped to %1 dB to prevent clipping on +%2 dB boost.").arg(root.eqEffectivePreampDb.toFixed(1)).arg(root.eqMaxBoostDb.toFixed(1))
                            : qsTr("Manual preamp gain: %1 dB (safety headroom cap off).").arg(root.eqEffectivePreampDb.toFixed(1))

                        StyledSwitch {
                            checked: root.eqSafetyCap
                            Accessible.name: qsTr("Preamp gain safety cap")
                            onToggled: {
                                root.eqSafetyCap = checked;
                                root.scheduleEqApply();
                            }
                        }

                        below: RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.normal

                            StyledText {
                                mono: true
                                text: qsTr("Preamp")
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.inkMuted
                            }

                            StyledSlider {
                                Layout.fillWidth: true
                                from: -12.0
                                to: 6.0
                                stepSize: 0.5
                                value: root.eqPreampDb
                                enabled: root.eqAvailable && !root.eqEffectiveBypass
                                accessibleName: qsTr("Equalizer preamp gain")
                                onMoved: {
                                    root.eqPreampDb = Math.round(value * 2) / 2;
                                    root.scheduleEqApply();
                                }
                            }

                            StyledText {
                                Layout.preferredWidth: 58
                                horizontalAlignment: Text.AlignRight
                                mono: true
                                text: (root.eqEffectivePreampDb >= 0 ? "+" : "") + root.eqEffectivePreampDb.toFixed(1) + " dB"
                                font.pointSize: Appearance.font.size.small
                            }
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
                            disabled: !root.eqAvailable
                            onClicked: {
                                root.eqMono = !root.eqMono;
                                root.scheduleEqApply();
                            }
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
                                from: -1.0
                                to: 1.0
                                stepSize: 0.05
                                value: root.eqBalance
                                enabled: root.eqAvailable && !root.eqMono
                                accessibleName: qsTr("Stereo balance")
                                onMoved: {
                                    root.eqBalance = Math.round(value * 20) / 20;
                                    root.scheduleEqApply();
                                }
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
