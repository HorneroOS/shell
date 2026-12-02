pragma ComponentBehavior: Bound

import "../../../services/welcome_model.js" as WelcomeModel
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.motion
import qs.modules.companion
import qs.modules.welcome
import qs.modules.welcome as WelcomeModule
import qs.modules.welcome.components
import qs.services
import qs.config
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Mode B — Explore Hornero: permanent discovery hub with unified search
// across Features, Shortcuts, Hornero Apps, and Extensions, plus an
// optional unfinished-setup strip and strict typed deep links.
Item {
    id: root

    property bool windowActive: true

    property string query: ""
    property string selectedCategory: Welcome.exploreCategory || ""
    property string kindFilter: "all"
    property var featuresData: []
    property int activeExplorerIndex: 0
    property bool explorerOpen: true

    readonly property var explorerModules: [
        {
            id: "temporal",
            icon: "clock",
            title: qsTr("Calendar & Temporal Clock"),
            tag: qsTr("LIVING TIME"),
            summary: qsTr("Orbital hourly weather nodes around a crisp IBM Plex Mono clock, paired with an .ics agenda, animated calendar, and bar popouts."),
            cta: qsTr("Open Dashboard"),
            action: "drawer://dashboard"
        },
        {
            id: "audio",
            icon: "volume",
            title: qsTr("Liquid Audio & 10-Band EQ"),
            tag: qsTr("PIPEWIRE DSP"),
            summary: qsTr("Liquid gauges, live output/input routing, and a 10-band PipeWire equalizer with Studio Pro-Audio bypass protection."),
            cta: qsTr("Open Audio"),
            action: "controlCenter://audio"
        },
        {
            id: "workspaces",
            icon: "layout-dashboard",
            title: qsTr("Workspaces"),
            tag: qsTr("COMPOSITOR"),
            summary: qsTr("Needle-travel workspace rail with live window glyphs, special workspaces, and instant keyboard focus."),
            cta: qsTr("Open Dashboard"),
            action: "drawer://dashboard"
        },
        {
            id: "wallpapers",
            icon: "wallpaper",
            title: qsTr("Cinematic Wallpapers"),
            tag: qsTr("ATMOSPHERE"),
            summary: qsTr("Smooth crossfade transitions, Chromatic palette extraction, and curated Signal Day & Night scenes."),
            cta: qsTr("Open Appearance"),
            action: "controlCenter://appearance"
        },
        {
            id: "insights",
            icon: "activity",
            title: qsTr("Insights & Synced Lyrics"),
            tag: qsTr("TELEMETRY"),
            summary: qsTr("Local CPU, GPU, memory, and opt-in Workstation Insights charts alongside sidecar .lrc media lyrics."),
            cta: qsTr("Open Dashboard"),
            action: "drawer://dashboard"
        },
        {
            id: "signal",
            icon: "palette",
            title: qsTr("Light & Dark Signal Themes"),
            tag: qsTr("SIGNAL BEZEL"),
            summary: qsTr("High-legibility Day and Night palettes, density scales, and four calibrated motion profiles."),
            cta: qsTr("Open Themes"),
            action: "controlCenter://appearance"
        },
        {
            id: "companions",
            icon: "feather",
            title: qsTr("Companions"),
            tag: qsTr("JAVI · BITÍN · CAPI"),
            summary: qsTr("Meet Javi and data-only desktop companions — crisp pixel-art sprites, ambient presence, and quick actions."),
            cta: qsTr("Open Companion"),
            action: "controlCenter://companion"
        },
        {
            id: "apps",
            icon: "apps",
            title: qsTr("Hornero Apps & AI Agents"),
            tag: qsTr("SOFTWARE"),
            summary: qsTr("Verified packages, Flatpaks, isolated Web Apps, and local AI runtimes with transparent provenance."),
            cta: qsTr("Open Hornero Apps"),
            action: "apps://ai"
        },
        {
            id: "launcher",
            icon: "search",
            title: qsTr("Launcher ?, Units & FX"),
            tag: qsTr("LAUNCHER"),
            summary: qsTr("Zero-leak ? web bangs, CSS px/rem conversions, physical units, and cached currency math in one bar."),
            cta: qsTr("Open Launcher"),
            action: "drawer://launcher"
        },
        {
            id: "capture",
            icon: "color-picker",
            title: qsTr("OCR & Color Picker"),
            tag: qsTr("AREAPICKER"),
            summary: qsTr("Copy on-screen text offline via Tesseract OCR or sample exact HEX colors directly from any region."),
            cta: qsTr("Open Capture"),
            action: "controlCenter://capture"
        }
    ]
    readonly property var activeExplorerModule: root.explorerModules[Math.max(0, Math.min(root.activeExplorerIndex, root.explorerModules.length - 1))]

    readonly property var categoryFilters: [
        { id: "", label: qsTr("All") },
        { id: "Appearance", label: qsTr("Appearance") },
        { id: "Desktop & Bars", label: qsTr("Desktop & Bars") },
        { id: "Apps & Packages", label: qsTr("Apps") },
        { id: "Profiles & Snapshots", label: qsTr("Profiles") },
        { id: "Create, Build & Play", label: qsTr("Workloads") },
        { id: "Javi & Companion", label: qsTr("Javi") },
        { id: "Extensions", label: qsTr("Extensions") },
        { id: "Keybinds & Navigation", label: qsTr("Keybinds") },
        { id: "Updates & Recovery", label: qsTr("Recovery") },
        { id: "Accessibility", label: qsTr("Accessibility") }
    ]

    readonly property var capabilitiesSnapshot: ({
            hyprland: Compositor.isHyprland,
            studioAudio: Experience.studioAudioAvailable,
            companion: WelcomeModule.State.mascotEnabled && CompanionStore.enabled,
            assistantGateway: AssistantRun.gateway && AssistantRun.gateway.enabled === true,
            btrfsSnapshots: TrustDiagnostics.btrfsReady,
            hasBattery: Actions.hasBattery
        })

    readonly property var shortcutSearchItems: {
        const list = ShortcutHints.entries || [];
        return list.slice(0, 60).map(e => ({
            id: e.id,
            label: WelcomeModel.describeShortcut(e),
            keys: WelcomeModel.formatShortcutKeys(e),
            group: "Shortcuts"
        }));
    }

    readonly property var visibleExtensionCatalogue: (Actions.extensionCatalogue || [])
        .filter(ext => Actions.hasBattery || !WelcomeModel.isBatteryOnlyExtension(ext))

    readonly property var unifiedResults: {
        const all = WelcomeModel.searchDiscovery(
            root.query,
            root.featuresData,
            root.shortcutSearchItems,
            Actions.catalogApps || [],
            root.visibleExtensionCatalogue,
            root.capabilitiesSnapshot
        );
        return all.filter(item => {
            if (root.kindFilter !== "all" && item.kind !== root.kindFilter)
                return false;
            if (root.selectedCategory !== "" && item.kind === "feature" && item.category !== root.selectedCategory)
                return false;
            return true;
        });
    }

    function localizedUnavailableReason(item: var): string {
        switch (item?.unavailableReasonKey || "") {
        case "hyprland":
            return qsTr("Hyprland session required");
        case "studioAudio":
            return qsTr("Studio low-latency audio not configured");
        case "companion":
            return qsTr("Javi companion is disabled");
        case "assistantGateway":
            return qsTr("Optional local Hermes assistant is not enabled");
        case "btrfsSnapshots":
            return qsTr("OS Btrfs snapshots are not configured on this disk");
        case "battery":
            return qsTr("No laptop battery detected on this device");
        default:
            return item?.unavailableReason || "";
        }
    }

    Component.onCompleted: {
        Actions.ensureCatalogApps();
        Actions.ensureExtensionsLoaded();
        if (Welcome.exploreSubView === "shortcuts")
            root.kindFilter = "shortcut";
    }

    function clearSearch(): bool {
        if (Welcome.exploreSubView !== "shortcuts" && discoverySearch.text !== "") {
            discoverySearch.clear();
            return true;
        }
        return false;
    }

    function focusSearch(): void {
        if (Welcome.exploreSubView === "shortcuts")
            shortcutsLoader.item?.focusSearch?.();
        else
            discoverySearch.forceActiveFocus();
    }

    Shortcut {
        sequences: ["Ctrl+F"]
        context: Qt.WindowShortcut
        onActivated: root.focusSearch()
    }

    Shortcut {
        enabled: !discoverySearch.activeFocus && !(shortcutsLoader.item?.searchFocused ?? false)
        sequences: ["/"]
        context: Qt.WindowShortcut
        onActivated: root.focusSearch()
    }

    FileView {
        path: Qt.resolvedUrl("../data/features.json")
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                root.featuresData = Array.isArray(parsed.features) ? parsed.features : [];
            } catch (e) {
                root.featuresData = [];
            }
        }
    }

    ColumnLayout {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Appearance.padding.large
        anchors.bottomMargin: Appearance.padding.large
        width: Math.max(320, Math.min(parent.width - Appearance.padding.large * 2, 1440))
        spacing: Appearance.spacing.normal

        // Header + Search + Shortcuts quick button
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("EXPLORE HORNERO")
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.signal
                }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Every capability, shortcut, and setting in one place")
                    font.pointSize: Appearance.font.size.large
                    font.weight: Appearance.font.weight.strong
                    elide: Text.ElideRight
                }
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                type: Welcome.exploreSubView === "shortcuts" ? TextButton.Filled : TextButton.Tonal
                text: Welcome.exploreSubView === "shortcuts" ? qsTr("Back to Hub") : qsTr("Full Shortcuts Sheet")
                onClicked: Welcome.exploreSubView = Welcome.exploreSubView === "shortcuts" ? "features" : "shortcuts"
            }
        }

        // Unfinished First Flight banner (never pushes, quietly invites)
        StyledRect {
            visible: !WelcomeModule.State.firstRunCompleted && Welcome.exploreSubView !== "shortcuts"
            Layout.fillWidth: true
            implicitHeight: resumeRow.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.cueWell
            border.width: 1
            border.color: Signal.palette.cue

            RowLayout {
                id: resumeRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.normal

                Glyph { name: "compass"; color: Signal.palette.onCueWell }

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Optional guided setup is paused at %1.").arg(WelcomeModule.State.lastVisitedScene)
                    color: Signal.palette.onCueWell
                    font.pointSize: Appearance.font.size.smaller
                }

                TextButton {
                    type: TextButton.Tonal
                    text: qsTr("Resume First Flight")
                    onClicked: Welcome.goToScene(WelcomeModule.State.lastVisitedScene || "arrival")
                }
            }
        }

        // Embedded ShortcutsView when user opens Full Shortcuts Sheet
        Loader {
            id: shortcutsLoader

            active: Welcome.exploreSubView === "shortcuts"
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: "ShortcutsView.qml"
        }

        // Main Discovery Hub
        ColumnLayout {
            visible: Welcome.exploreSubView !== "shortcuts"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Appearance.spacing.small

            // ── Interactive Animated Module Explorer ────────────────────────
            StyledRect {
                id: moduleExplorer

                Layout.fillWidth: true
                implicitHeight: explorerCol.implicitHeight + Appearance.padding.normal * 2
                radius: Appearance.rounding.small
                color: Signal.palette.panel
                border.width: 1
                border.color: Signal.palette.rule

                ColumnLayout {
                    id: explorerCol

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        StyledText {
                            text: qsTr("INTERACTIVE MODULE EXPLORER")
                            mono: true
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.signal
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        TextButton {
                            type: TextButton.Text
                            text: root.explorerOpen ? qsTr("Hide preview") : qsTr("Show preview")
                            horizontalPadding: Appearance.padding.small
                            verticalPadding: Appearance.padding.small
                            onClicked: root.explorerOpen = !root.explorerOpen
                        }
                    }

                    RowLayout {
                        visible: root.explorerOpen
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.normal

                        // Selectable module cards
                        Flow {
                            Layout.fillWidth: true
                            spacing: Appearance.spacing.small

                            Repeater {
                                model: root.explorerModules

                                delegate: Item {
                                    id: modChip

                                    required property int index
                                    required property var modelData

                                    readonly property bool selected: root.activeExplorerIndex === index

                                    implicitWidth: modChipRow.implicitWidth + Appearance.padding.normal * 2
                                    implicitHeight: Math.max(28, modChipRow.implicitHeight + Appearance.padding.small * 2)

                                    Accessible.role: Accessible.Button
                                    Accessible.name: modChip.modelData.title
                                    Accessible.checked: modChip.selected

                                    TactileLayer {
                                        width: modChip.width
                                        height: modChip.height
                                        implicitWidth: modChip.implicitWidth
                                        implicitHeight: modChip.implicitHeight
                                        interactive: false
                                        pressed: modChipInteractive.pressed
                                        hovered: modChipInteractive.containsMouse
                                        pressScale: 0.96

                                        StyledRect {
                                            width: modChip.width
                                            height: modChip.height
                                            radius: Appearance.rounding.small
                                            color: modChip.selected ? Signal.palette.signalWell : (modChipInteractive.containsMouse ? Signal.palette.raised : Signal.palette.sunken)
                                            border.width: 1
                                            border.color: modChip.selected ? Signal.palette.signal : Signal.palette.rule

                                            Behavior on color {
                                                CAnim {}
                                            }
                                        }

                                        Row {
                                            id: modChipRow

                                            anchors.centerIn: parent
                                            spacing: 6

                                            Glyph {
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: modChip.modelData.icon
                                                font.pointSize: Appearance.font.size.small
                                                color: modChip.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                            }

                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modChip.modelData.title
                                                font.pointSize: Appearance.font.size.small
                                                font.weight: modChip.selected ? Appearance.font.weight.strong : Appearance.font.weight.regular
                                                color: modChip.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                            }
                                        }
                                    }

                                    Interactive {
                                        id: modChipInteractive

                                        radius: Appearance.rounding.small
                                        color: modChip.selected ? Signal.palette.onSignalWell : Signal.palette.ink
                                        onClicked: root.activeExplorerIndex = modChip.index
                                    }
                                }
                            }
                        }

                        // Animated live mini-preview stage + safe Open / Try CTA
                        StyledRect {
                            id: previewStage

                            Layout.preferredWidth: 320
                            Layout.minimumWidth: 280
                            implicitHeight: stageCol.implicitHeight + Appearance.padding.normal * 2
                            radius: Appearance.rounding.small
                            color: Signal.palette.sunken
                            border.width: 1
                            border.color: Signal.palette.rule

                            property int step: 0
                            readonly property bool ambientActive: root.visible && root.windowActive && root.explorerOpen && !Choreography.reducedMotion && Choreography.ambientIntensity > 0 && Welcome.exploreSubView !== "shortcuts"

                            onAmbientActiveChanged: {
                                if (!ambientActive && (Choreography.reducedMotion || Choreography.ambientIntensity <= 0))
                                    step = 0;
                            }

                            onVisibleChanged: {
                                if (visible && ambientActive)
                                    step = (step + 1) % 4;
                                else if (Choreography.reducedMotion || Choreography.ambientIntensity <= 0)
                                    step = 0;
                            }

                            Timer {
                                interval: 1400
                                repeat: true
                                running: previewStage.ambientActive
                                onTriggered: previewStage.step = (previewStage.step + 1) % 4
                            }

                            ColumnLayout {
                                id: stageCol

                                anchors.fill: parent
                                anchors.margins: Appearance.padding.normal
                                spacing: Appearance.spacing.small

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    Glyph {
                                        name: root.activeExplorerModule.icon
                                        color: Signal.palette.signal
                                        font.pointSize: Appearance.font.size.large
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: root.activeExplorerModule.tag
                                        mono: true
                                        font.pointSize: Appearance.font.size.small
                                        color: Signal.palette.signal
                                    }
                                }

                                // Tailored Signal-Bezel miniature preview canvas per module
                                StyledRect {
                                    id: previewCanvas

                                    readonly property string modId: root.activeExplorerModule.id
                                    readonly property int stepIdx: previewStage.step

                                    Layout.fillWidth: true
                                    implicitHeight: 54
                                    radius: Appearance.rounding.small
                                    color: Signal.palette.base
                                    border.width: 1
                                    border.color: Signal.palette.rule
                                    clip: true

                                    // 1. Temporal: orbital weather node + tabular clock + .ics agenda chip
                                    RowLayout {
                                        visible: previewCanvas.modId === "temporal"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 10

                                        Item {
                                            Layout.preferredWidth: 36
                                            Layout.preferredHeight: 36

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: width / 2
                                                color: "transparent"
                                                border.width: 1
                                                border.color: Signal.palette.ruleStrong
                                            }

                                            Rectangle {
                                                readonly property real ang: (previewCanvas.stepIdx * Math.PI / 2) - Math.PI / 2
                                                width: 8
                                                height: 8
                                                radius: width / 2
                                                color: Signal.palette.signal
                                                x: 14 + Math.round(14 * Math.cos(ang))
                                                y: 14 + Math.round(14 * Math.sin(ang))

                                                Behavior on x {
                                                    enabled: Choreography.spatial
                                                    MotionAnim { kind: "settleFast" }
                                                }
                                                Behavior on y {
                                                    enabled: Choreography.spatial
                                                    MotionAnim { kind: "settleFast" }
                                                }
                                            }
                                        }

                                        StyledText {
                                            text: ["09:00", "12:30", "15:00", "18:30"][previewCanvas.stepIdx]
                                            mono: true
                                            font.weight: Appearance.font.weight.strong
                                            color: Signal.palette.ink
                                        }

                                        StyledRect {
                                            Layout.fillWidth: true
                                            implicitHeight: 24
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.cueWell
                                            border.width: 1
                                            border.color: Signal.palette.cue

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: qsTr(".ics · Sync")
                                                mono: true
                                                font.pointSize: Appearance.font.size.smaller
                                                color: Signal.palette.onCueWell
                                            }
                                        }
                                    }

                                    // 2. Audio: 10-band PipeWire EQ bars + dB readout
                                    RowLayout {
                                        visible: previewCanvas.modId === "audio"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        Row {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 34
                                            spacing: 4

                                            Repeater {
                                                model: 10

                                                Rectangle {
                                                    required property int index
                                                    readonly property real hRatio: 0.25 + 0.72 * Math.abs(Math.sin(previewCanvas.stepIdx * 0.9 + index * 0.55))

                                                    anchors.bottom: parent.bottom
                                                    width: 12
                                                    height: Math.max(6, Math.round(32 * hRatio))
                                                    radius: 2 // fixed: miniature preview bar end rounding, scaled with the fixed-size preview art, not a theme corner
                                                    color: index === (previewCanvas.stepIdx * 2 + 1) % 10 ? Signal.palette.signal : (index % 2 === 0 ? Signal.palette.cue : Signal.palette.ruleStrong)

                                                    Behavior on height {
                                                        enabled: Choreography.animated
                                                        MotionAnim { kind: "standard"; speed: "medium" }
                                                    }
                                                }
                                            }
                                        }

                                        StyledText {
                                            text: qsTr("EQ 10B")
                                            mono: true
                                            font.pointSize: Appearance.font.size.smaller
                                            color: Signal.palette.phosphor
                                        }
                                    }

                                    // 3. Workspaces: 5 numbered cells + sliding OnAirBar needle
                                    Item {
                                        visible: previewCanvas.modId === "workspaces"
                                        anchors.centerIn: parent
                                        width: wsRow.implicitWidth
                                        height: 30

                                        StyledRect {
                                            id: wsNeedle

                                            readonly property int targetIdx: previewCanvas.stepIdx % 5
                                            x: targetIdx * 34
                                            y: 0
                                            width: 28
                                            height: 28
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.signalWell
                                            border.width: 1
                                            border.color: Signal.palette.signal

                                            Behavior on x {
                                                enabled: Choreography.spatial
                                                MotionAnim { kind: "settle" }
                                            }
                                        }

                                        Row {
                                            id: wsRow
                                            spacing: 6

                                            Repeater {
                                                model: 5

                                                Item {
                                                    required property int index
                                                    width: 28
                                                    height: 28

                                                    StyledText {
                                                        anchors.centerIn: parent
                                                        text: String(parent.index + 1)
                                                        mono: true
                                                        font.weight: Appearance.font.weight.strong
                                                        color: parent.index === (previewCanvas.stepIdx % 5) ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // 4. Wallpapers: diagonal swatch cards + circular reveal badge
                                    Row {
                                        visible: previewCanvas.modId === "wallpapers"
                                        anchors.centerIn: parent
                                        spacing: 8

                                        Repeater {
                                            model: [qsTr("Night"), qsTr("Sierra"), qsTr("Day")]

                                            StyledRect {
                                                required property int index
                                                required property string modelData
                                                readonly property bool activeCard: index === (previewCanvas.stepIdx % 3)

                                                width: activeCard ? 86 : 64
                                                height: 32
                                                radius: Appearance.rounding.small
                                                color: activeCard ? Signal.palette.signalWell : Signal.palette.panel
                                                border.width: 1
                                                border.color: activeCard ? Signal.palette.signal : Signal.palette.rule

                                                Behavior on width {
                                                    enabled: Choreography.spatial
                                                    MotionAnim { kind: "settleFast" }
                                                }
                                                Behavior on color {
                                                    CAnim {}
                                                }

                                                StyledText {
                                                    anchors.centerIn: parent
                                                    text: parent.modelData
                                                    mono: true
                                                    font.pointSize: Appearance.font.size.smaller
                                                    color: parent.activeCard ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                                }
                                            }
                                        }
                                    }

                                    // 5. Insights: telemetry bars + tabular load readout
                                    RowLayout {
                                        visible: previewCanvas.modId === "insights"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 10

                                        Row {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 34
                                            spacing: 6

                                            Repeater {
                                                model: 6

                                                Rectangle {
                                                    required property int index
                                                    readonly property real val: [0.35, 0.72, 0.54, 0.85, 0.45, 0.65][(index + previewCanvas.stepIdx) % 6]

                                                    anchors.bottom: parent.bottom
                                                    width: 16
                                                    height: Math.max(8, Math.round(32 * val))
                                                    radius: 2 // fixed: miniature preview bar end rounding, scaled with the fixed-size preview art, not a theme corner
                                                    color: index % 3 === 0 ? Signal.palette.signal : (index % 3 === 1 ? Signal.palette.phosphor : Signal.palette.cue)

                                                    Behavior on height {
                                                        enabled: Choreography.animated
                                                        MotionAnim { kind: "standard"; speed: "medium" }
                                                    }
                                                }
                                            }
                                        }

                                        StyledText {
                                            text: [qsTr("CPU 28%"), qsTr("CPU 42%"), qsTr("RAM 51%"), qsTr(".LRC ON")][previewCanvas.stepIdx]
                                            mono: true
                                            font.pointSize: Appearance.font.size.smaller
                                            color: Signal.palette.signal
                                        }
                                    }

                                    // 6. Signal: Day/Night split Signal Bezel swatch + active motion profile
                                    RowLayout {
                                        visible: previewCanvas.modId === "signal"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        StyledRect {
                                            Layout.preferredWidth: 74
                                            Layout.preferredHeight: 32
                                            radius: Appearance.rounding.small
                                            color: previewCanvas.stepIdx % 2 === 0 ? Signal.palette.panel : Signal.palette.inverse
                                            border.width: 1
                                            border.color: Signal.palette.ruleStrong

                                            Behavior on color { CAnim {} }

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: previewCanvas.stepIdx % 2 === 0 ? qsTr("SIGNAL") : qsTr("CERAMIC")
                                                mono: true
                                                font.pointSize: Appearance.font.size.smaller
                                                color: previewCanvas.stepIdx % 2 === 0 ? Signal.palette.ink : Signal.palette.onInverse
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: qsTr("Profile: %1").arg(Appearance.anim.motionProfile)
                                            mono: true
                                            font.pointSize: Appearance.font.size.smaller
                                            color: Signal.palette.inkMuted
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // 7. Companions: Javi/Bitín/Capi perch badge + stepping pose pill
                                    RowLayout {
                                        visible: previewCanvas.modId === "companions"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 10

                                        Glyph {
                                            name: "feather"
                                            color: Signal.palette.signal
                                            font.pointSize: Appearance.font.size.large
                                            transform: Translate {
                                                y: Choreography.spatial ? [0, -3, 0, 2][previewCanvas.stepIdx] : 0
                                            }
                                        }

                                        StyledRect {
                                            Layout.fillWidth: true
                                            implicitHeight: 26
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.panel
                                            border.width: 1
                                            border.color: Signal.palette.ruleStrong

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: [qsTr("Javi · Idle"), qsTr("Bitín · Greet"), qsTr("Capi · Rest"), qsTr("Pixel-Sharp")][previewCanvas.stepIdx]
                                                mono: true
                                                font.pointSize: Appearance.font.size.smaller
                                                color: Signal.palette.ink
                                            }
                                        }
                                    }

                                    // 8. Apps: provenance chips cycling focus
                                    Row {
                                        visible: previewCanvas.modId === "apps"
                                        anchors.centerIn: parent
                                        spacing: 8

                                        Repeater {
                                            model: [qsTr("Arch"), qsTr("Flatpak"), qsTr("AI Local")]

                                            StyledRect {
                                                required property int index
                                                required property string modelData
                                                readonly property bool lit: index === (previewCanvas.stepIdx % 3)

                                                width: 72
                                                height: 28
                                                radius: Appearance.rounding.small
                                                color: lit ? Signal.palette.phosphorWell : Signal.palette.panel
                                                border.width: 1
                                                border.color: lit ? Signal.palette.phosphor : Signal.palette.rule

                                                Behavior on color { CAnim {} }

                                                StyledText {
                                                    anchors.centerIn: parent
                                                    text: parent.modelData
                                                    mono: true
                                                    font.pointSize: Appearance.font.size.smaller
                                                    color: parent.lit ? Signal.palette.onPhosphorWell : Signal.palette.inkMuted
                                                }
                                            }
                                        }
                                    }

                                    // 9. Launcher: ?, CSS units & FX examples
                                    RowLayout {
                                        visible: previewCanvas.modId === "launcher"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        StyledRect {
                                            Layout.fillWidth: true
                                            implicitHeight: 28
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.panel
                                            border.width: 1
                                            border.color: Signal.palette.cue

                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.left: parent.left
                                                anchors.leftMargin: 8
                                                text: [qsTr("? arch pipewire"), qsTr("32 px to rem → 2 rem"), qsTr("10 km to mi → 6.21 mi"), qsTr("100 USD → ARS")][previewCanvas.stepIdx]
                                                mono: true
                                                font.pointSize: Appearance.font.size.smaller
                                                color: Signal.palette.ink
                                            }
                                        }
                                    }

                                    // 10. Capture: OCR & HEX color swatch reticle
                                    RowLayout {
                                        visible: previewCanvas.modId === "capture"
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 10

                                        StyledRect {
                                            Layout.preferredWidth: 26
                                            Layout.preferredHeight: 26
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.signal
                                            border.width: 1
                                            border.color: Signal.palette.ruleStrong
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: [qsTr("Screenshot Region"), qsTr("OCR · Copy Text"), qsTr("Color · HEX Sample"), qsTr("Local Tesseract")][previewCanvas.stepIdx]
                                            mono: true
                                            font.pointSize: Appearance.font.size.smaller
                                            color: Signal.palette.ink
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.activeExplorerModule.summary
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    Layout.fillWidth: true

                                    Item {
                                        Layout.fillWidth: true
                                    }

                                    TextButton {
                                        type: TextButton.Filled
                                        text: root.activeExplorerModule.cta
                                        horizontalPadding: Appearance.padding.normal
                                        verticalPadding: Appearance.padding.small
                                        onClicked: Actions.executeTypedAction(root.activeExplorerModule.action)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            SearchBar {
                id: discoverySearch

                Layout.fillWidth: true
                placeholderText: qsTr("Search features, settings, shortcuts, apps, or extensions…")
                onTextChanged: root.query = text
            }

            Flow {
                Layout.fillWidth: true
                spacing: Appearance.spacing.small

                Repeater {
                    model: root.categoryFilters

                    delegate: TextButton {
                        required property var modelData

                        type: root.selectedCategory === modelData.id ? TextButton.Filled : TextButton.Tonal
                        text: modelData.label
                        horizontalPadding: Appearance.padding.normal
                        verticalPadding: Appearance.padding.small
                        onClicked: {
                            root.kindFilter = "all";
                            root.selectedCategory = root.selectedCategory === modelData.id ? "" : modelData.id;
                        }
                    }
                }
            }

            StyledFlickable {
                id: resultsFlick

                Layout.fillWidth: true
                Layout.fillHeight: true
                flickableDirection: Flickable.VerticalFlick
                contentHeight: resultsFlow.implicitHeight

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: resultsFlick
                }

                Flow {
                    id: resultsFlow

                    readonly property int columnsCount: width >= 1060 ? 3 : 2

                    width: parent.width - Appearance.padding.small
                    spacing: Appearance.spacing.normal

                    Repeater {
                        model: root.unifiedResults

                        delegate: StyledRect {
                            id: resultCard

                            required property var modelData

                            width: Math.max(280, Math.floor((resultsFlow.width - Appearance.spacing.normal * (resultsFlow.columnsCount - 1)) / resultsFlow.columnsCount))
                            implicitHeight: cardInner.implicitHeight + Appearance.padding.normal * 2
                            radius: Appearance.rounding.small
                            color: Signal.palette.panel
                            border.width: 1
                            border.color: Signal.palette.rule

                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.title
                            Accessible.description: modelData.subtitle

                            Interactive {
                                onClicked: {
                                    if (resultCard.modelData.action)
                                        Actions.executeTypedAction(resultCard.modelData.action);
                                }
                            }

                            ColumnLayout {
                                id: cardInner

                                anchors.fill: parent
                                anchors.margins: Appearance.padding.normal
                                spacing: Appearance.spacing.small

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    Glyph {
                                        name: resultCard.modelData.icon || "compass"
                                        color: Signal.palette.signal
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: resultCard.modelData.title
                                        font.weight: Appearance.font.weight.strong
                                        elide: Text.ElideRight
                                    }

                                    AvailabilityPill {
                                        availability: resultCard.modelData.badge === "Installed" ? "supported" : resultCard.modelData.badge
                                        available: resultCard.modelData.available
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: resultCard.modelData.available
                                        ? resultCard.modelData.subtitle
                                        : qsTr("%1 (%2)").arg(resultCard.modelData.subtitle).arg(root.localizedUnavailableReason(resultCard.modelData))
                                    font.pointSize: Appearance.font.size.smaller
                                    color: Signal.palette.inkMuted
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    text: resultCard.modelData.category
                                    mono: true
                                    font.pointSize: Appearance.font.size.small
                                    color: Signal.palette.inkMuted
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
