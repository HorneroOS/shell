pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.utils
import Quickshell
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

    implicitWidth: Math.max(320, layout.implicitWidth + Appearance.padding.normal * 2)
    implicitHeight: layout.implicitHeight + Appearance.padding.normal * 2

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
                        showReadout: true
                        fillColor: Audio.muted ? Signal.palette.inkFaint : (root.amplified ? Signal.palette.alert : Signal.palette.signal)
                        crestColor: Audio.muted ? Signal.palette.inkMuted : Signal.palette.glow
                        accessibleName: qsTr("Master volume")
                        onValueModified: newValue => Audio.setVolume(newValue)
                        onMuteToggled: {
                            if (Audio.sink?.audio)
                                Audio.sink.audio.muted = !Audio.sink.audio.muted;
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
                                implicitWidth: modeGlyph.implicitHeight + Appearance.padding.small * 2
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

                                implicitWidth: muteGlyph.implicitHeight + Appearance.padding.small * 2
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
                                visible: !Audio.muted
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
                                visible: Audio.muted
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

        // Tab 0: Outputs (sinks + default selector + per-sink volume/mute).
        ColumnLayout {
            visible: root.activeTab === 0
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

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
            visible: root.activeTab === 1
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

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
            visible: root.activeTab === 2
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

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

                    implicitWidth: rowMuteIcon.implicitHeight + Appearance.padding.small * 2
                    implicitHeight: implicitWidth
                    pressed: rowMuteState.pressed
                    hovered: rowMuteState.containsMouse
                    activeFocusOnTab: nodeRow.visible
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
