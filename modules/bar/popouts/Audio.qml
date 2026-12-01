pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    id: root

    required property var wrapper

    property int activeTab: 0 // 0: Outputs, 1: Inputs, 2: Apps
    property bool manualSliderMode: false
    readonly property bool autoSliderFallback: Choreography.reducedMotion || Appearance.anim.motionProfile === "performance"
    readonly property bool sliderMode: root.autoSliderFallback || root.manualSliderMode
    readonly property bool amplified: Audio.volume > 1.005

    property bool eqProbed: false
    property bool eqAvailable: false
    property bool eqActive: false
    property bool eqBypassed: false
    property string eqPreset: ""

    implicitWidth: Math.max(320, layout.implicitWidth + Appearance.padding.normal * 2)
    implicitHeight: layout.implicitHeight + Appearance.padding.normal * 2

    function _parseBool(value: var): bool {
        return value === true || String(value).toLowerCase() === "true";
    }

    function probeEqStatus(): void {
        if (eqProbeProc.running)
            return;
        eqProbeProc.running = true;
    }

    Component.onCompleted: {
        root.probeEqStatus();
        if (!Experience.studioAudioProbed)
            Experience.probeStudioAudio();
    }

    onVisibleChanged: {
        if (root.visible)
            root.probeEqStatus();
    }

    Process {
        id: eqProbeProc

        command: ["horneroctl", "--json", "audio", "eq", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.eqProbed = true;
                try {
                    const res = JSON.parse(text);
                    if (res && res.ok === true && res.data) {
                        const d = res.data;
                        const active = root._parseBool(d.active) || root._parseBool(d.enabled);
                        const studioBypass = Experience.studio || root._parseBool(d.studio_bypass);
                        root.eqAvailable = true;
                        root.eqActive = active;
                        root.eqBypassed = studioBypass || !active;
                        root.eqPreset = String(d.preset ?? "");
                        return;
                    }
                } catch (e) {}
                root.eqAvailable = false;
                root.eqActive = false;
                root.eqBypassed = Experience.studio;
                root.eqPreset = "";
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0 && !root.eqProbed) {
                root.eqProbed = true;
                root.eqAvailable = false;
                root.eqActive = false;
                root.eqBypassed = Experience.studio;
                root.eqPreset = "";
            }
        }
    }

    // A device's own name: PipeWire nodes sometimes carry no description.
    function deviceName(node: PwNode): string {
        return node.description || node.nickname || node.name || qsTr("Unnamed device");
    }

    function setNodeVolume(node: PwNode, newVolume: real): void {
        if (node?.ready && node?.audio) {
            node.audio.muted = false;
            node.audio.volume = Math.max(0, Math.min(Config.services.maxVolume, newVolume));
        }
    }

    function toggleNodeMute(node: PwNode): void {
        if (node?.ready && node?.audio)
            node.audio.muted = !node.audio.muted;
    }

    ButtonGroup {
        id: sinks
    }

    ButtonGroup {
        id: sources
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Appearance.padding.normal
        spacing: Appearance.spacing.normal

        // Master output hero: LiquidGauge (with precision slider fallback/toggle).
        StyledRect {
            visible: Audio.sink !== null
            Layout.fillWidth: true
            implicitHeight: heroLayout.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.normal
            color: Signal.palette.sunken
            border.width: 1
            border.color: root.amplified && !Audio.muted ? Signal.palette.signal : Signal.palette.rule

            ColumnLayout {
                id: heroLayout

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.normal

                    LiquidGauge {
                        id: masterLiquid

                        visible: !root.sliderMode
                        Layout.preferredWidth: 72
                        Layout.preferredHeight: 72
                        value: Math.max(0, Math.min(1, Audio.volume))
                        muted: Audio.muted
                        stepSize: Config.services.audioIncrement
                        showReadout: !root.amplified || Audio.muted
                        fillColor: Audio.muted ? Signal.palette.inkFaint : (root.amplified ? Signal.palette.alert : Signal.palette.signal)
                        crestColor: Audio.muted ? Signal.palette.inkMuted : Signal.palette.glow
                        accessibleName: root.amplified && !Audio.muted ? qsTr("Master volume (%1%, amplified)").arg(Math.round(Audio.volume * 100)) : qsTr("Master volume")
                        onValueModified: newValue => Audio.setVolume(newValue)
                        onMuteToggled: {
                            if (Audio.sink?.audio)
                                Audio.sink.audio.muted = !Audio.sink.audio.muted;
                        }

                        StyledRect {
                            anchors.centerIn: parent
                            visible: root.amplified && !Audio.muted
                            implicitWidth: ampReadoutText.implicitWidth + Appearance.padding.small * 2
                            implicitHeight: ampReadoutText.implicitHeight + 4
                            radius: Appearance.rounding.small
                            color: Signal.palette.alert
                            border.width: 1
                            border.color: Signal.palette.ruleStrong

                            StyledText {
                                id: ampReadoutText

                                anchors.centerIn: parent
                                text: `${Math.round(Audio.volume * 100)}%`
                                tabular: true
                                mono: true
                                font.pointSize: Appearance.font.size.small
                                font.weight: Appearance.font.weight.strong
                                color: Signal.palette.onAlert
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small / 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: Audio.sink ? root.deviceName(Audio.sink) : qsTr("No output device")
                                font.weight: Appearance.font.weight.medium
                                color: Signal.palette.ink
                                wrapMode: Text.Wrap
                            }

                            // Compact toggle between LiquidGauge and precision StyledSlider.
                            TactileLayer {
                                id: modeToggleBtn

                                visible: !root.autoSliderFallback
                                implicitWidth: Math.max(24, modeGlyph.implicitHeight + Appearance.padding.small * 2)
                                implicitHeight: implicitWidth
                                pressed: modeStateLayer.pressed
                                hovered: modeStateLayer.containsMouse
                                activeFocusOnTab: visible
                                accessibleName: root.sliderMode ? qsTr("Use liquid volume gauge") : qsTr("Use precision volume slider")
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        FocusMode.reportFocus(false);
                                }
                                Keys.onTabPressed: event => FocusMode.handleTab(modeToggleBtn, event, false)
                                Keys.onBacktabPressed: event => FocusMode.handleTab(modeToggleBtn, event, true)
                                Keys.onReturnPressed: event => {
                                    root.manualSliderMode = !root.manualSliderMode;
                                    event.accepted = true;
                                }
                                Keys.onSpacePressed: event => {
                                    root.manualSliderMode = !root.manualSliderMode;
                                    event.accepted = true;
                                }

                                StyledRect {
                                    anchors.fill: parent
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.raised
                                    border.width: 1
                                    border.color: Signal.palette.rule

                                    StateLayer {
                                        id: modeStateLayer

                                        radius: Appearance.rounding.small
                                        color: Signal.palette.ink

                                        function onClicked(): void {
                                            root.manualSliderMode = !root.manualSliderMode;
                                        }
                                    }

                                    Glyph {
                                        id: modeGlyph

                                        anchors.centerIn: parent
                                        name: root.sliderMode ? "wave-sine" : "adjustments-horizontal"
                                        size: Appearance.font.size.small
                                        color: Signal.palette.inkMuted
                                    }
                                }

                                FocusRing {
                                    radius: Appearance.rounding.small
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            TactileLayer {
                                id: masterMuteBtn

                                implicitWidth: Math.max(24, muteGlyph.implicitHeight + Appearance.padding.small * 2)
                                implicitHeight: implicitWidth
                                pressed: muteStateLayer.pressed
                                hovered: muteStateLayer.containsMouse
                                activeFocusOnTab: true
                                accessibleName: Audio.muted ? qsTr("Unmute master volume") : qsTr("Mute master volume")
                                onActiveFocusChanged: {
                                    if (activeFocus)
                                        FocusMode.reportFocus(false);
                                }
                                Keys.onTabPressed: event => FocusMode.handleTab(masterMuteBtn, event, false)
                                Keys.onBacktabPressed: event => FocusMode.handleTab(masterMuteBtn, event, true)
                                Keys.onReturnPressed: event => {
                                    root.toggleNodeMute(Audio.sink);
                                    event.accepted = true;
                                }
                                Keys.onSpacePressed: event => {
                                    root.toggleNodeMute(Audio.sink);
                                    event.accepted = true;
                                }

                                StyledRect {
                                    anchors.fill: parent
                                    radius: Appearance.rounding.small
                                    color: Audio.muted ? Signal.palette.alertWell : Signal.palette.panel
                                    border.width: 1
                                    border.color: Audio.muted ? Signal.palette.alert : Signal.palette.rule

                                    StateLayer {
                                        id: muteStateLayer

                                        radius: Appearance.rounding.small
                                        color: Audio.muted ? Signal.palette.onAlertWell : Signal.palette.ink

                                        function onClicked(): void {
                                            root.toggleNodeMute(Audio.sink);
                                        }
                                    }

                                    Glyph {
                                        id: muteGlyph

                                        anchors.centerIn: parent
                                        name: Icons.getVolumeIcon(Audio.volume, Audio.muted)
                                        size: Appearance.font.size.small
                                        color: Audio.muted ? Signal.palette.alert : Signal.palette.signal
                                    }
                                }

                                FocusRing {
                                    radius: Appearance.rounding.small
                                }
                            }

                            AnimatedNumber {
                                visible: !Audio.muted && root.sliderMode
                                value: Math.round(Audio.volume * 100)
                                suffix: "%"
                                tabular: true
                                mono: true
                                animateOnMount: false
                                pointSize: Appearance.font.size.normal
                                fontWeight: Appearance.font.weight.strong
                                color: root.amplified ? Signal.palette.alert : Signal.palette.ink
                            }

                            StyledText {
                                visible: Audio.muted && root.sliderMode
                                mono: true
                                font.pointSize: Appearance.font.size.normal
                                font.weight: Appearance.font.weight.strong
                                color: Signal.palette.alert
                                text: qsTr("Muted")
                            }

                            StyledRect {
                                visible: root.amplified && !Audio.muted
                                implicitWidth: ampLabel.implicitWidth + Appearance.padding.small * 2
                                implicitHeight: ampLabel.implicitHeight + Appearance.padding.small / 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.signalWell
                                border.width: 1
                                border.color: Signal.palette.signal

                                StyledText {
                                    id: ampLabel

                                    anchors.centerIn: parent
                                    mono: true
                                    tabular: true
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.onSignalWell
                                    text: qsTr("+%1%").arg(Math.round((Audio.volume - 1) * 100))
                                }
                            }
                        }
                    }
                }

                // Precision horizontal slider (shown automatically under Reduced Motion /
                // Performance profile, or when toggled by the user).
                CustomMouseArea {
                    visible: root.sliderMode
                    Layout.fillWidth: true
                    implicitHeight: Appearance.padding.normal * 3

                    onWheel: event => {
                        if (event.angleDelta.y > 0)
                            Audio.incrementVolume();
                        else if (event.angleDelta.y < 0)
                            Audio.decrementVolume();
                    }

                    StyledSlider {
                        accessibleName: qsTr("Volume")
                        anchors.left: parent.left
                        anchors.right: parent.right
                        implicitHeight: parent.implicitHeight
                        from: 0
                        to: Math.max(1, Config.services.maxVolume)
                        value: Audio.volume
                        onMoved: Audio.setVolume(value)

                        Behavior on value {
                            enabled: Choreography.animated
                            MotionAnim {
                                kind: "standard"
                                speed: "quick"
                            }
                        }
                    }
                }

                // Live Studio / PipeWire EQ status pill (opens Control Center Audio/EQ).
                TactileLayer {
                    id: dspStatusPill

                    Layout.fillWidth: true
                    implicitWidth: 0
                    implicitHeight: Math.max(24, dspStatusRow.implicitHeight + Appearance.padding.small)
                    pressed: dspStateLayer.pressed
                    hovered: dspStateLayer.containsMouse
                    activeFocusOnTab: true
                    accessibleName: qsTr("Open audio and equalizer settings")
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(dspStatusPill, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(dspStatusPill, event, true)
                    Keys.onReturnPressed: event => {
                        root.wrapper.detach("audio");
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        root.wrapper.detach("audio");
                        event.accepted = true;
                    }

                    StyledRect {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: Experience.studio ? Signal.palette.signalWell : (root.eqAvailable && !root.eqBypassed ? Signal.palette.phosphorWell : Signal.palette.panel)
                        border.width: 1
                        border.color: Experience.studio ? Signal.palette.signal : (root.eqAvailable && !root.eqBypassed ? Signal.palette.phosphor : Signal.palette.rule)

                        StateLayer {
                            id: dspStateLayer

                            radius: Appearance.rounding.small
                            color: Experience.studio ? Signal.palette.onSignalWell : (root.eqAvailable && !root.eqBypassed ? Signal.palette.onPhosphorWell : Signal.palette.ink)

                            function onClicked(): void {
                                root.wrapper.detach("audio");
                            }
                        }

                        RowLayout {
                            id: dspStatusRow

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Appearance.padding.small
                            anchors.rightMargin: Appearance.padding.small
                            spacing: Appearance.spacing.small

                            Glyph {
                                name: Experience.studio ? "wave-square" : "adjustments-horizontal"
                                size: Appearance.font.size.small
                                color: Experience.studio ? Signal.palette.onSignalWell : (root.eqAvailable && !root.eqBypassed ? Signal.palette.onPhosphorWell : Signal.palette.inkMuted)
                            }

                            StyledText {
                                Layout.fillWidth: true
                                mono: true
                                font.pointSize: Appearance.font.size.small
                                wrapMode: Text.Wrap
                                color: Experience.studio ? Signal.palette.onSignalWell : (root.eqAvailable && !root.eqBypassed ? Signal.palette.onPhosphorWell : Signal.palette.inkMuted)
                                text: {
                                    if (Experience.studio)
                                        return qsTr("Studio · EQ bypassed");
                                    if (root.eqAvailable)
                                        return root.eqBypassed ? qsTr("EQ: Bypassed") : qsTr("EQ: %1").arg(root.eqPreset || qsTr("Active"));
                                    return qsTr("Standard · Direct PipeWire");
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

        // Coherent multi-tab switcher inside the same surface (Outputs | Inputs | Apps).
        SegmentedControl {
            Layout.fillWidth: true
            accessibleName: qsTr("Audio mixer tabs")
            currentIndex: root.activeTab
            model: [
                qsTr("Outputs"),
                qsTr("Inputs"),
                Audio.streams.length > 0 ? qsTr("Apps (%1)").arg(Audio.streams.length) : qsTr("Apps")
            ]
            onActivated: index => root.activeTab = index
        }

        Item {
            id: tabStack

            readonly property Item activePage: root.activeTab === 0 ? outputsTab : root.activeTab === 1 ? inputsTab : appsTab

            Layout.fillWidth: true
            implicitHeight: activePage ? activePage.implicitHeight : 0
            clip: true

            Behavior on implicitHeight {
                enabled: Choreography.animated
                MotionAnim {
                    kind: "standard"
                    speed: "quick"
                }
            }

            // Tab 0: Outputs (sinks + default selector + per-sink volume/mute).
            ColumnLayout {
                id: outputsTab

                readonly property bool active: root.activeTab === 0

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.small
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !outputsTab.active
                    }
                }

                Repeater {
                    model: Audio.sinks

                    MixerNodeRow {
                        required property PwNode modelData

                        node: modelData
                        group: sinks
                        selected: Audio.sink?.id === modelData.id
                        label: root.deviceName(modelData)
                        glyph: Icons.getVolumeIcon(modelData?.audio?.volume ?? 0, !!modelData?.audio?.muted)
                        sliderAccessibleName: qsTr("Volume for %1").arg(root.deviceName(modelData))
                        muteAccessibleName: qsTr("Mute %1").arg(root.deviceName(modelData))
                        onSelectDefault: Audio.setAudioSink(modelData)
                        onVolumeMoved: v => root.setNodeVolume(modelData, v)
                        onMuteClicked: root.toggleNodeMute(modelData)
                    }
                }

                // Empty state (shell#582): a heading is never followed by nothing.
                StyledText {
                    visible: Audio.sinks.length === 0
                    Layout.fillWidth: true
                    text: qsTr("No output device")
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }
            }

            // Tab 1: Inputs (sources + default selector + mic volume/mute).
            ColumnLayout {
                id: inputsTab

                readonly property bool active: root.activeTab === 1

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.small
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !inputsTab.active
                    }
                }

                Repeater {
                    model: Audio.sources

                    MixerNodeRow {
                        required property PwNode modelData

                        node: modelData
                        group: sources
                        selected: Audio.source?.id === modelData.id
                        label: root.deviceName(modelData)
                        glyph: modelData?.audio?.muted ? "microphone-off" : "microphone"
                        sliderAccessibleName: qsTr("Volume for %1").arg(root.deviceName(modelData))
                        muteAccessibleName: qsTr("Mute %1").arg(root.deviceName(modelData))
                        onSelectDefault: Audio.setAudioSource(modelData)
                        onVolumeMoved: v => root.setNodeVolume(modelData, v)
                        onMuteClicked: root.toggleNodeMute(modelData)
                    }
                }

                StyledText {
                    visible: Audio.sources.length === 0
                    Layout.fillWidth: true
                    text: qsTr("No input device")
                    color: Signal.palette.inkMuted
                    wrapMode: Text.Wrap
                }
            }

            // Tab 2: Applications (real PipeWire streams).
            ColumnLayout {
                id: appsTab

                readonly property bool active: root.activeTab === 2

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: Appearance.spacing.small
                opacity: active ? 1 : 0
                visible: opacity > 0
                enabled: active

                Behavior on opacity {
                    FadeAnim {
                        leaving: !appsTab.active
                    }
                }

                Repeater {
                    model: Audio.streams

                    MixerNodeRow {
                        required property PwNode modelData

                        node: modelData
                        selectable: false
                        selected: false
                        label: Audio.getStreamName(modelData)
                        glyph: Audio.getStreamMuted(modelData) ? "volume-off" : "apps"
                        sliderAccessibleName: qsTr("Volume for %1").arg(Audio.getStreamName(modelData))
                        muteAccessibleName: qsTr("Mute %1").arg(Audio.getStreamName(modelData))
                        onVolumeMoved: v => Audio.setStreamVolume(modelData, v)
                        onMuteClicked: Audio.setStreamMuted(modelData, !Audio.getStreamMuted(modelData))
                    }
                }

                StyledRect {
                    visible: Audio.streams.length === 0
                    Layout.fillWidth: true
                    implicitHeight: emptyAppsRow.implicitHeight + Appearance.padding.normal * 2
                    radius: Appearance.rounding.small
                    color: Signal.palette.sunken
                    border.width: 1
                    border.color: Signal.palette.rule

                    RowLayout {
                        id: emptyAppsRow

                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.small

                        Glyph {
                            name: "music-off"
                            color: Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("No applications playing audio")
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }

        IconTextButton {
            Layout.fillWidth: true
            Layout.topMargin: Appearance.spacing.small
            inactiveColour: Signal.palette.signalWell
            inactiveOnColour: Signal.palette.onSignalWell
            verticalPadding: Appearance.padding.small
            text: qsTr("Open settings")
            icon: "settings"

            onClicked: root.wrapper.detach("audio")
        }
    }

    component MixerNodeRow: StyledRect {
        id: nodeRow

        required property PwNode node
        required property string label
        required property string glyph
        required property string sliderAccessibleName
        required property string muteAccessibleName
        property ButtonGroup group: null
        property bool selectable: true
        property bool selected: false

        readonly property real nodeVolume: node?.audio?.volume ?? 0
        readonly property bool nodeMuted: !!node?.audio?.muted

        signal selectDefault
        signal volumeMoved(real newValue)
        signal muteClicked

        Layout.fillWidth: true
        implicitHeight: rowCol.implicitHeight + Appearance.padding.small * 2
        radius: Appearance.rounding.small
        color: nodeRow.selected ? Signal.palette.panel : Signal.palette.sunken
        border.width: 1
        border.color: nodeRow.selected ? Qt.alpha(Signal.palette.signal, 0.55) : Signal.palette.rule

        ColumnLayout {
            id: rowCol

            anchors.fill: parent
            anchors.margins: Appearance.padding.small
            spacing: Appearance.spacing.small / 2

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                StyledRadioButton {
                    visible: nodeRow.selectable
                    Layout.fillWidth: true
                    ButtonGroup.group: nodeRow.group
                    checked: nodeRow.selected
                    text: nodeRow.label
                    onClicked: nodeRow.selectDefault()
                }

                StyledText {
                    visible: !nodeRow.selectable
                    Layout.fillWidth: true
                    text: nodeRow.label
                    font.weight: Appearance.font.weight.medium
                    color: Signal.palette.ink
                    wrapMode: Text.Wrap
                }

                StyledText {
                    mono: true
                    tabular: true
                    font.pointSize: Appearance.font.size.small
                    color: nodeRow.nodeMuted ? Signal.palette.alert : Signal.palette.inkMuted
                    text: nodeRow.nodeMuted ? qsTr("Mute") : `${Math.round(nodeRow.nodeVolume * 100)}%`
                }

                TactileLayer {
                    id: rowMuteTactile

                    implicitWidth: Math.max(24, rowMuteIcon.implicitHeight + Appearance.padding.small * 2)
                    implicitHeight: implicitWidth
                    pressed: rowMuteState.pressed
                    hovered: rowMuteState.containsMouse
                    activeFocusOnTab: nodeRow.enabled
                    accessibleName: nodeRow.muteAccessibleName
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(rowMuteTactile, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(rowMuteTactile, event, true)
                    Keys.onReturnPressed: event => {
                        nodeRow.muteClicked();
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        nodeRow.muteClicked();
                        event.accepted = true;
                    }

                    StyledRect {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: nodeRow.nodeMuted ? Signal.palette.alertWell : "transparent"

                        StateLayer {
                            id: rowMuteState

                            radius: Appearance.rounding.small
                            color: nodeRow.nodeMuted ? Signal.palette.onAlertWell : Signal.palette.ink

                            function onClicked(): void {
                                nodeRow.muteClicked();
                            }
                        }

                        Glyph {
                            id: rowMuteIcon

                            anchors.centerIn: parent
                            name: nodeRow.glyph
                            size: Appearance.font.size.small
                            color: nodeRow.nodeMuted ? Signal.palette.alert : Signal.palette.inkMuted
                        }
                    }

                    FocusRing {
                        radius: Appearance.rounding.small
                    }
                }
            }

            StyledSlider {
                Layout.fillWidth: true
                implicitHeight: Appearance.padding.normal * 2
                accessibleName: nodeRow.sliderAccessibleName
                enabled: !!(nodeRow.node?.ready && nodeRow.node?.audio)
                from: 0
                to: Math.max(1, Config.services.maxVolume)
                value: nodeRow.nodeVolume
                onMoved: nodeRow.volumeMoved(value)
            }
        }
    }
}
