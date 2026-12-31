pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.modules.instruments as Instruments
import Hornero.Services
import Quickshell
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Media tab (Signal Bezel): the playback strip at full size. Cover well
// (supporting rotating VinylDisc or CrossfadeImage square art), identity,
// transport, a segmented seek meter with timecode, and a spectrum well
// drawn from real PipeWire/Cava audio (bar or radial arc mode). With no
// player the deck says so, disables its controls and draws an empty spectrum.
Item {
    id: root

    required property PersistentProperties visibilities

    property string spectrumMode: "bars" // "bars" | "radial"
    property bool showLyrics: true
    property bool _lyricsLeaseHeld: false

    readonly property var player: Players.active
    readonly property bool hasPlayer: !!player
    readonly property bool playing: hasPlayer && (player.isPlaying ?? false)
    readonly property bool timed: hasPlayer && (player.length ?? -1) > 0
    readonly property real progress: timed ? Math.max(0, Math.min(1, player.position / player.length)) : 0
    readonly property bool spectrumActive: root.visible && root.playing && root.visibilities.dashboard && !Appearance.anim.reduced
    readonly property bool _lyricsNeeded: root.visible && root.visibilities.dashboard && root.showLyrics && root.hasPlayer

    function _syncLyricsLease(): void {
        if (root._lyricsNeeded && !root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = true;
            Lyrics.acquire();
        } else if (!root._lyricsNeeded && root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = false;
            Lyrics.release();
        }
    }

    function lyricsSourceLabel(src: string): string {
        if (src === "local")
            return qsTr("Local");
        if (src === "cache")
            return qsTr("Cache");
        if (src === "lrclib")
            return qsTr("LRCLIB");
        return "";
    }

    function timecode(seconds: real): string {
        if (!(seconds >= 0))
            return "—:——";
        const hours = Math.floor(seconds / 3600);
        const mins = Math.floor((seconds % 3600) / 60);
        const secs = Math.floor(seconds % 60).toString().padStart(2, "0");
        return hours > 0 ? `${hours}:${mins.toString().padStart(2, "0")}:${secs}` : `${mins}:${secs}`;
    }

    property int paneWidth: Math.round(Math.max(720, Math.min(1400, Config.dashboard.paneWidth)) * Math.max(0.75, Math.min(1.35, Config.dashboard.scale)))

    implicitWidth: paneWidth
    implicitHeight: frame.implicitHeight

    on_LyricsNeededChanged: root._syncLyricsLease()
    Component.onCompleted: root._syncLyricsLease()
    Component.onDestruction: {
        if (root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = false;
            Lyrics.release();
        }
    }

    Timer {
        running: root.hasPlayer && (root.player.isPlaying ?? false) && root.visibilities.dashboard
        interval: Config.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: {
            root.player?.positionChanged();
            if (root._lyricsLeaseHeld)
                Lyrics.refreshPosition();
        }
    }

    // Sample audio only while visible, playing, dashboard is open, and motion is not reduced.
    Instantiator {
        active: root.visible && root.playing && root.visibilities.dashboard && !Appearance.anim.reduced
        delegate: ServiceRef {
            service: root.playing && root.visibilities.dashboard ? Audio.cava : null
        }
    }

    Instruments.Frame {
        id: frame

        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: headerHeight + (root.hasPlayer ? deck.implicitHeight : idle.implicitHeight) + 16
        channel: "01"
        title: qsTr("Playback")
        context: root.hasPlayer ? Players.getIdentity(root.player) : qsTr("No player")

        // No player: one honest line instead of an empty deck.
        RowLayout {
            id: idle

            anchors.left: parent.left
            anchors.right: parent.right
            visible: !root.hasPlayer
            spacing: Appearance.spacing.normal

            Glyph {
                name: "music-off"
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.larger
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Nothing playing. Start a player and its controls appear here.")
                color: Signal.palette.inkMuted
                elide: Text.ElideRight
            }
        }

        RowLayout {
            id: deck

            visible: root.hasPlayer
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Appearance.spacing.large

            Instruments.Well {
                id: coverWell

                Layout.preferredWidth: 176
                Layout.preferredHeight: 176
                Layout.alignment: Qt.AlignTop
                clip: true

                Glyph {
                    anchors.centerIn: parent

                    visible: !Config.dashboard.vinylMode && squareArt.status !== Image.Ready
                    name: root.hasPlayer ? "playlist" : "music-off"
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.extraLarge
                }

                CrossfadeImage {
                    id: squareArt

                    anchors.fill: parent
                    anchors.margins: 1
                    visible: root.hasPlayer && !Config.dashboard.vinylMode
                    source: root.player?.trackArtUrl ?? "" // qmllint disable incompatible-type
                    sourceSize: Qt.size(Math.max(64, width * 2), Math.max(64, height * 2))
                }

                VinylDisc {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.small
                    visible: root.hasPlayer && Config.dashboard.vinylMode
                    source: root.player?.trackArtUrl ?? "" // qmllint disable incompatible-type
                    playing: root.playing && root.visibilities.dashboard
                    spinEnabled: Config.dashboard.vinylMode
                    accessibleName: qsTr("Album disc")
                }

                // Subtle inline vinyl / square cover art mode toggle.
                TactileLayer {
                    id: vinylToggleBtn

                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Appearance.padding.small
                    implicitWidth: Math.max(24, vinylGlyph.implicitHeight + Appearance.padding.small * 2)
                    implicitHeight: implicitWidth
                    pressed: vinylStateLayer.pressed
                    hovered: vinylStateLayer.containsMouse
                    activeFocusOnTab: root.hasPlayer
                    accessibleName: Config.dashboard.vinylMode ? qsTr("Switch to square album art") : qsTr("Switch to vinyl disc mode")
                    onActiveFocusChanged: {
                        if (activeFocus)
                            FocusMode.reportFocus(false);
                    }
                    Keys.onTabPressed: event => FocusMode.handleTab(vinylToggleBtn, event, false)
                    Keys.onBacktabPressed: event => FocusMode.handleTab(vinylToggleBtn, event, true)
                    Keys.onReturnPressed: event => {
                        Config.dashboard.vinylMode = !Config.dashboard.vinylMode;
                        Config.save();
                        event.accepted = true;
                    }
                    Keys.onSpacePressed: event => {
                        Config.dashboard.vinylMode = !Config.dashboard.vinylMode;
                        Config.save();
                        event.accepted = true;
                    }

                    StyledRect {
                        anchors.fill: parent
                        radius: Appearance.rounding.small
                        color: Qt.alpha(Signal.palette.ground, 0.82)
                        border.width: 1
                        border.color: Config.dashboard.vinylMode ? Signal.palette.signal : Signal.palette.rule

                        StateLayer {
                            id: vinylStateLayer

                            radius: Appearance.rounding.small
                            color: Signal.palette.ink

                            function onClicked(): void {
                                Config.dashboard.vinylMode = !Config.dashboard.vinylMode;
                                Config.save();
                            }
                        }

                        Glyph {
                            id: vinylGlyph

                            anchors.centerIn: parent
                            name: Config.dashboard.vinylMode ? "photo" : "circle-dot"
                            size: Appearance.font.size.small
                            color: Config.dashboard.vinylMode ? Signal.palette.signal : Signal.palette.inkMuted
                        }
                    }

                    FocusRing {
                        radius: Appearance.rounding.small
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: Appearance.spacing.small

                StyledText {
                    Layout.fillWidth: true

                    text: root.hasPlayer ? ((root.player.trackTitle ?? "") || qsTr("Unknown title")) : qsTr("Nothing playing")
                    color: Signal.palette.ink
                    font.pointSize: Appearance.font.size.large
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true

                    text: root.hasPlayer ? ((root.player.trackArtist ?? "") || qsTr("Unknown artist")) : qsTr("Start playback in any media app to control it here.")
                    color: Signal.palette.inkMuted
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true

                    visible: root.hasPlayer && !!root.player.trackAlbum
                    text: root.player?.trackAlbum ?? ""
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                    elide: Text.ElideRight
                }

                RowLayout {
                    Layout.topMargin: Appearance.spacing.small
                    spacing: 4

                    Transport {
                        glyph: "player-skip-back"
                        name: qsTr("Previous track")
                        usable: root.player?.canGoPrevious ?? false

                        function onClicked(): void {
                            root.player?.previous();
                        }
                    }

                    Transport {
                        glyph: root.player?.isPlaying ? "player-pause" : "player-play"
                        name: root.player?.isPlaying ? qsTr("Pause") : qsTr("Play")
                        usable: root.player?.canTogglePlaying ?? false
                        lit: root.player?.isPlaying ?? false

                        function onClicked(): void {
                            root.player?.togglePlaying();
                        }
                    }

                    Transport {
                        glyph: "player-skip-forward"
                        name: qsTr("Next track")
                        usable: root.player?.canGoNext ?? false

                        function onClicked(): void {
                            root.player?.next();
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "file-text"
                        implicitWidth: Math.max(28, label.implicitHeight + padding * 2)
                        implicitHeight: implicitWidth
                        accessibleName: root.showLyrics ? qsTr("Hide lyrics") : qsTr("Show lyrics")
                        inactiveOnColour: root.showLyrics ? Signal.palette.signal : Signal.palette.inkMuted
                        onClicked: root.showLyrics = !root.showLyrics
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: root.spectrumMode === "bars" ? "radar" : "chart-bar"
                        accessibleName: root.spectrumMode === "bars" ? qsTr("Switch to radial spectrum") : qsTr("Switch to bar spectrum")
                        inactiveOnColour: Signal.palette.inkMuted
                        onClicked: root.spectrumMode = (root.spectrumMode === "bars" ? "radial" : "bars")
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "arrow-bar-up"
                        accessibleName: qsTr("Raise player")
                        inactiveOnColour: Signal.palette.cue
                        disabled: !root.player?.canRaise
                        onClicked: {
                            root.player?.raise();
                            root.visibilities.dashboard = false;
                        }
                    }

                    SplitButton {
                        id: playerSelector

                        disabled: !Players.list.length
                        active: menuItems.find(m => m.modelData === Players.active) ?? menuItems[0] ?? null
                        menu.onItemSelected: item => Players.manualActive = (item as PlayerItem).modelData

                        menuItems: playerList.instances
                        fallbackIcon: "music-off"
                        fallbackText: qsTr("No players")

                        label.Layout.maximumWidth: 120
                        label.elide: Text.ElideRight

                        stateLayer.disabled: true
                        menuOnTop: true

                        Variants {
                            id: playerList

                            model: Players.list

                            PlayerItem {}
                        }
                    }

                    IconButton {
                        type: IconButton.Text
                        icon: "trash"
                        accessibleName: qsTr("Quit player")
                        inactiveOnColour: Signal.palette.alert
                        disabled: !root.player?.canQuit
                        onClicked: root.player?.quit()
                    }
                }

                // Seek: a Signal waveform seekbar you can click, drag or step.
                Item {
                    id: seekBox

                    Layout.fillWidth: true
                    implicitHeight: 16

                    SignalSeekBar {
                        id: seek

                        anchors.fill: parent
                        stepSize: 0.02
                        playing: root.playing && root.visibilities.dashboard
                        available: root.timed
                        accessibleName: qsTr("Playback position")
                        valueText: root.timecode(seek.value * (root.player?.length ?? 0))
                        enabled: root.timed && (root.player.canSeek ?? false) && (root.player.positionSupported ?? false)
                        value: root.progress
                        onMoved: v => {
                            const active = Players.active;
                            if (active?.canSeek && active?.positionSupported && active.length > 0) {
                                const target = Math.max(0, Math.min(1, v)) * active.length;
                                active.position = target;
                                Lyrics.previewPosition(target);
                            }
                        }
                    }

                    CustomMouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton

                        function onWheel(event: WheelEvent) {
                            const active = Players.active;
                            if (!active?.canSeek || !active?.positionSupported)
                                return;

                            event.accepted = true;
                            seek.nudge();
                            const delta = event.angleDelta.y > 0 ? 10 : -10;
                            Qt.callLater(() => {
                                const target = Math.max(0, Math.min(active.length, active.position + delta));
                                active.position = target;
                                Lyrics.previewPosition(target);
                            });
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    StyledText {
                        mono: true
                        text: root.timecode(root.timed ? root.player.position : -1)
                        font.pointSize: Appearance.font.size.small
                        font.features: {
                            "tnum": 1
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    StyledText {
                        mono: true
                        text: root.timecode(root.timed ? root.player.length : -1)
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        font.features: {
                            "tnum": 1
                        }
                    }
                }

                // Spectrum: one column of 3 px segments per cava band, or radial arc mode,
                // driven by real PipeWire/Cava data and sleeping when paused/hidden.
                Instruments.Well {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56
                    clip: true

                    Instruments.Spectrum {
                        anchors.fill: parent
                        anchors.margins: 6
                        visible: root.spectrumMode === "bars"

                        values: Audio.cava.values
                        active: root.spectrumActive
                        offColor: Signal.palette.rule
                        hotThreshold: 2
                        peakHold: false
                        segment: 3
                        segmentGap: 2
                        bandGap: 2
                    }

                    // Radial/arc spectrum mode backed by real Audio.cava.values.
                    Item {
                        anchors.fill: parent
                        anchors.margins: 4
                        visible: root.spectrumMode === "radial"

                        readonly property var bands: Audio.cava.values ?? []
                        readonly property int count: Math.min(24, bands.length)

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            asynchronous: true

                            ShapePath {
                                strokeWidth: 1
                                strokeColor: Signal.palette.rule
                                fillColor: "transparent"

                                PathAngleArc {
                                    centerX: width / 2
                                    centerY: height - 4
                                    radiusX: Math.max(12, Math.min(width * 0.42, height - 10))
                                    radiusY: Math.max(12, Math.min(width * 0.42, height - 10))
                                    startAngle: 180
                                    sweepAngle: 180
                                }
                            }
                        }

                        Repeater {
                            model: parent.count

                            Item {
                                id: radialTick

                                required property int index
                                readonly property real raw: root.spectrumActive ? Math.max(0, Math.min(1, (Audio.cava.values[index] ?? 0))) : 0
                                readonly property real baseR: Math.max(12, Math.min(parent.width * 0.24, parent.height - 16))
                                readonly property real len: 4 + raw * Math.max(8, parent.height - baseR - 6)
                                readonly property real angleRad: Math.PI + (index / Math.max(1, parent.count - 1)) * Math.PI

                                x: parent.width / 2 + Math.cos(angleRad) * baseR
                                y: (parent.height - 4) + Math.sin(angleRad) * baseR

                                Rectangle {
                                    width: 3
                                    height: radialTick.len
                                    radius: Math.min(1, Appearance.rounding.small)
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.top
                                    transformOrigin: Item.Bottom
                                    rotation: (radialTick.angleRad * 180 / Math.PI) + 90
                                    color: radialTick.raw > 0.72 ? Signal.palette.signal : (radialTick.raw > 0.05 ? Signal.palette.phosphor : Signal.palette.rule)
                                }
                            }
                        }
                    }
                }
            }

            Instruments.Well {
                id: lyricsWell

                visible: root.showLyrics && root.hasPlayer
                Layout.preferredWidth: 280
                Layout.fillHeight: true
                Layout.minimumHeight: 176
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.smaller

                        Instruments.Eyebrow {
                            label: qsTr("Lyrics")
                            color: Signal.palette.ink
                        }

                        StyledText {
                            visible: Lyrics.source !== "none"
                            mono: true
                            text: root.lyricsSourceLabel(Lyrics.source)
                            color: Lyrics.synced ? Signal.palette.signal : Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        IconButton {
                            type: IconButton.Text
                            icon: "refresh"
                            implicitWidth: Math.max(24, label.implicitHeight + padding * 2)
                            implicitHeight: implicitWidth
                            accessibleName: qsTr("Refresh lyrics")
                            inactiveOnColour: Signal.palette.inkMuted
                            onClicked: Lyrics.refresh()
                        }

                        IconButton {
                            type: IconButton.Text
                            icon: Lyrics.onlineFallbackEnabled ? "world" : "cloud-off"
                            implicitWidth: Math.max(24, label.implicitHeight + padding * 2)
                            implicitHeight: implicitWidth
                            accessibleName: Lyrics.onlineFallbackEnabled ? qsTr("Disable online lyrics lookup") : qsTr("Enable online lyrics lookup")
                            inactiveOnColour: Lyrics.onlineFallbackEnabled ? Signal.palette.signal : Signal.palette.inkMuted
                            Accessible.checkable: true
                            Accessible.checked: Lyrics.onlineFallbackEnabled
                            onClicked: Lyrics.setOnlineFallbackEnabled(!Lyrics.onlineFallbackEnabled)
                        }
                    }

                    Hairline {
                        Layout.fillWidth: true
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        StyledText {
                            anchors.centerIn: parent
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: Lyrics.status === "loading"
                            text: qsTr("Loading lyrics…")
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.small
                        }

                        ListView {
                            id: lyricsList

                            anchors.fill: parent
                            visible: Lyrics.status === "synced"
                            clip: true
                            spacing: Appearance.spacing.smaller
                            boundsBehavior: Flickable.StopAtBounds
                            model: Lyrics.lines

                            Connections {
                                target: Lyrics

                                function onCurrentLineIndexChanged(): void {
                                    const idx = Lyrics.currentLineIndex;
                                    if (idx >= 0 && !lyricsList.dragging && !lyricsList.moving)
                                        lyricsList.positionViewAtIndex(idx, ListView.Center);
                                }
                            }

                            delegate: StyledText {
                                required property int index
                                required property var modelData

                                readonly property bool isActive: index === Lyrics.currentLineIndex
                                readonly property bool isPast: Lyrics.currentLineIndex >= 0 && index < Lyrics.currentLineIndex

                                width: lyricsList.width
                                text: (modelData?.text ?? "") || "·"
                                wrapMode: Text.WordWrap
                                font.pointSize: Appearance.font.size.small
                                font.weight: isActive ? Font.DemiBold : Font.Normal
                                color: isActive ? Signal.palette.signal : (isPast ? Signal.palette.inkMuted : Signal.palette.ink)
                            }
                        }

                        Flickable {
                            id: plainLyricsView

                            anchors.fill: parent
                            visible: Lyrics.status === "plain"
                            clip: true
                            contentWidth: width
                            contentHeight: plainLyricsText.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds

                            StyledText {
                                id: plainLyricsText

                                width: plainLyricsView.width
                                text: Lyrics.plainText
                                wrapMode: Text.WordWrap
                                font.pointSize: Appearance.font.size.small
                                color: Signal.palette.ink
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width
                            visible: Lyrics.status === "unavailable" || Lyrics.status === "idle"
                            spacing: Appearance.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: Lyrics.lastError || (Lyrics.onlineFallbackEnabled ? qsTr("No lyrics found for this track.") : qsTr("No local lyrics found. Online lookup is off."))
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.small
                            }

                            TextButton {
                                Layout.alignment: Qt.AlignHCenter
                                text: Lyrics.onlineFallbackEnabled ? qsTr("Retry") : qsTr("Enable online lookup")
                                Accessible.name: Lyrics.onlineFallbackEnabled ? qsTr("Retry lyrics lookup") : qsTr("Enable online lyrics lookup")
                                type: TextButton.Tonal
                                onClicked: {
                                    if (Lyrics.onlineFallbackEnabled)
                                        Lyrics.refresh();
                                    else
                                        Lyrics.setOnlineFallbackEnabled(true);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component PlayerItem: MenuItem {
        required property MprisPlayer modelData

        icon: modelData === Players.active ? "check" : ""
        text: Players.getIdentity(modelData)
        activeIcon: "gif"
    }

    component Transport: TactileLayer {
        id: btn

        required property string glyph
        required property string name
        required property bool usable
        property bool lit: false

        function onClicked(): void {
        }

        implicitWidth: 40
        implicitHeight: 36
        enabled: btn.usable
        pressed: btnState.pressed
        hovered: btnState.containsMouse
        accessibleName: btn.name
        activeFocusOnTab: btn.usable
        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(btnState.pressed);
        }
        Keys.onTabPressed: event => FocusMode.handleTab(btn, event, false)
        Keys.onBacktabPressed: event => FocusMode.handleTab(btn, event, true)
        Keys.onReturnPressed: event => {
            if (btn.usable) {
                btn.onClicked();
                event.accepted = true;
            }
        }
        Keys.onSpacePressed: event => {
            if (btn.usable) {
                btn.onClicked();
                event.accepted = true;
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Appearance.rounding.small
            color: btn.lit ? Signal.palette.signalWell : Signal.palette.lifted
            border.width: 1
            border.color: btn.lit ? Signal.palette.signal : Signal.palette.rule
            opacity: btn.usable ? 1 : 0.5

            StateLayer {
                id: btnState

                disabled: !btn.usable
                radius: parent.radius
                color: btn.lit ? Signal.palette.onSignalWell : Signal.palette.ink

                function onClicked(): void {
                    btn.onClicked();
                }
            }

            Glyph {
                anchors.centerIn: parent

                name: btn.glyph
                color: btn.lit ? Signal.palette.onSignalWell : btn.usable ? Signal.palette.ink : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.large
            }
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }
}
