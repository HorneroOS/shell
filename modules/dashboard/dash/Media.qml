pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.widgets
import qs.services
import qs.config
import qs.modules.companion
import qs.modules.instruments as Instruments
import Hornero.Internal
import Hornero.Services
import Quickshell
import QtQuick
import QtQuick.Layouts

// Media deck (Signal Bezel; Caelestia-recovery item 5, re-implemented as a
// cassette deck / mixer channel). A sunken square cover well (supporting
// optional rotating VinylDisc or CrossfadeImage cover art) flanked by the
// stereo spectrum: the left channel grows out to the left, the right channel
// to the right, lowest band at the bottom, 3 px `phosphor` segments, the hot
// zone in `signal` amber and an amber peak-hold tick per band. Below:
// identity, transport, and a tape-counter timecode over the segmented seek
// meter. Reads the active MPRIS player only.
//
// With no player the deck says NO SIGNAL, the columns stay dark and Javi
// dozes in the well (needs the mascot; dashboard.media.javi). Nothing
// moves while idle: the spectrum sleeps and the sampler is released.
//
// `layout`: "strip" (one row, the classic home grid) or "tower" (tall hero
// cell of the console composition).
Item {
    id: root

    required property PersistentProperties visibilities
    property string layout: "strip"
    property bool lyricsOpen: false
    property bool _lyricsLeaseHeld: false

    readonly property bool tower: layout === "tower"
    readonly property var player: Players.active
    readonly property bool hasPlayer: !!player
    readonly property bool playing: hasPlayer && (player.isPlaying ?? false)
    readonly property bool timed: hasPlayer && (player.length ?? -1) > 0
    readonly property real progress: timed ? Math.max(0, Math.min(1, player.position / player.length)) : 0
    readonly property var media: Config.dashboard.media
    // The spectrum is motion: it is drawn only when motion is not off.
    readonly property bool spectrumOn: media.spectrum && Choreography.animated
    readonly property int bands: Math.max(8, Math.min(24, media.bands))
    readonly property bool dozing: !hasPlayer && media.javi && Atmosphere.mascot
    readonly property bool _lyricsNeeded: root.visible && root.visibilities.dashboard && root.tower && root.lyricsOpen && root.hasPlayer

    function _syncLyricsLease(): void {
        if (root._lyricsNeeded && !root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = true;
            Lyrics.acquire();
        } else if (!root._lyricsNeeded && root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = false;
            Lyrics.release();
        }
    }

    function timecode(seconds: real): string {
        if (!(seconds >= 0))
            return "--:--";
        const hours = Math.floor(seconds / 3600);
        const mins = Math.floor((seconds % 3600) / 60).toString().padStart(2, "0");
        const secs = Math.floor(seconds % 60).toString().padStart(2, "0");
        return hours > 0 ? `${hours}:${mins}:${secs}` : `${mins}:${secs}`;
    }

    implicitWidth: tower ? 300 : 640
    implicitHeight: tower ? towerLayout.implicitHeight : 60

    on_LyricsNeededChanged: root._syncLyricsLease()
    Component.onCompleted: root._syncLyricsLease()
    Component.onDestruction: {
        if (root._lyricsLeaseHeld) {
            root._lyricsLeaseHeld = false;
            Lyrics.release();
        }
    }

    Timer {
        running: root.playing && root.visibilities.dashboard
        interval: Config.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: {
            root.player?.positionChanged();
            if (root._lyricsLeaseHeld)
                Lyrics.refreshPosition();
        }
    }

    // Sample stereo audio only while visible, playing, spectrum is enabled, and motion is not reduced.
    Instantiator {
        active: root.visible && root.playing && root.spectrumOn && root.visibilities.dashboard && !Appearance.anim.reduced
        delegate: ServiceRef {
            service: root.playing && root.spectrumOn && root.visibilities.dashboard ? Audio.cavaStereo : null
        }
    }

    // --- strip: one row ------------------------------------------------------
    RowLayout {
        anchors.fill: parent
        visible: !root.tower
        spacing: Appearance.spacing.normal

        DeckWell {
            Layout.preferredHeight: 56
            Layout.preferredWidth: implicitWidth
            Layout.alignment: Qt.AlignVCenter
            cover: 56
            column: 36
        }

        Identity {
            Layout.fillWidth: false
            Layout.preferredWidth: 240
            Layout.alignment: Qt.AlignVCenter
        }

        TransportRow {
            Layout.alignment: Qt.AlignVCenter
        }

        SeekBlock {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
        }
    }

    // --- tower: tall hero ----------------------------------------------------
    ColumnLayout {
        id: towerLayout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        visible: root.tower
        spacing: Appearance.spacing.normal

        DeckWell {
            readonly property real side: Math.max(40, Math.round(towerLayout.width * 0.17))

            Layout.fillWidth: true
            Layout.preferredHeight: cover
            column: side
            cover: Math.min(184, Math.max(96, towerLayout.width - 2 * side - 2 * Appearance.spacing.small))
        }

        Identity {
            Layout.fillWidth: true
        }

        SeekBlock {
            Layout.fillWidth: true
        }

        TransportRow {
            Layout.alignment: Qt.AlignHCenter
        }

        Instruments.Well {
            id: towerLyricsWell

            visible: root.tower && root.lyricsOpen && root.hasPlayer
            Layout.fillWidth: true
            Layout.preferredHeight: 112
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Appearance.padding.small
                spacing: Appearance.spacing.smaller

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.smaller

                    Instruments.Eyebrow {
                        label: qsTr("Lyrics")
                        color: Signal.palette.ink
                    }

                    Item {
                        Layout.fillWidth: true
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

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    StyledText {
                        anchors.centerIn: parent
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        visible: Lyrics.status === "loading"
                        text: qsTr("Loading lyrics…")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                    }

                    ListView {
                        id: towerLyricsList

                        anchors.fill: parent
                        visible: Lyrics.status === "synced"
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: Lyrics.lines

                        Connections {
                            target: Lyrics

                            function onCurrentLineIndexChanged(): void {
                                const idx = Lyrics.currentLineIndex;
                                if (idx >= 0 && !towerLyricsList.dragging && !towerLyricsList.moving)
                                    towerLyricsList.positionViewAtIndex(idx, ListView.Center);
                            }
                        }

                        delegate: StyledText {
                            required property int index
                            required property var modelData

                            readonly property bool isActive: index === Lyrics.currentLineIndex
                            readonly property bool isPast: Lyrics.currentLineIndex >= 0 && index < Lyrics.currentLineIndex

                            width: towerLyricsList.width
                            text: (modelData?.text ?? "") || "·"
                            wrapMode: Text.WordWrap
                            font.pointSize: Appearance.font.size.small
                            font.weight: isActive ? Font.DemiBold : Font.Normal
                            color: isActive ? Signal.palette.signal : (isPast ? Signal.palette.inkMuted : Signal.palette.ink)
                        }
                    }

                    Flickable {
                        id: towerPlainLyrics

                        anchors.fill: parent
                        visible: Lyrics.status === "plain"
                        clip: true
                        contentWidth: width
                        contentHeight: towerPlainText.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        StyledText {
                            id: towerPlainText

                            width: towerPlainLyrics.width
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
                        spacing: Appearance.spacing.smaller

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: Lyrics.lastError || (Lyrics.onlineFallbackEnabled ? qsTr("No lyrics found") : qsTr("No local lyrics found"))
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

    // Cover well with the L/R spectrum columns on either side.
    component DeckWell: Item {
        id: well

        required property real cover
        required property real column

        implicitWidth: cover + 2 * column + 2 * Appearance.spacing.small
        implicitHeight: cover

        Instruments.Spectrum {
            id: leftColumn

            anchors.right: coverWell.left
            anchors.rightMargin: Appearance.spacing.small
            anchors.verticalCenter: coverWell.verticalCenter
            width: well.column
            height: well.cover

            visible: root.spectrumOn
            values: Audio.cavaStereo.values
            sliceStart: 0
            sliceLength: root.bands
            active: root.playing
            direction: SpectrumMeter.Left
            reversed: true
            offColor: Signal.palette.rule
            peakHold: root.media.peakHold
            bandGap: root.tower ? 2 : 1
            Accessible.name: qsTr("Left channel spectrum")
        }

        Instruments.Well {
            id: coverWell

            anchors.centerIn: parent
            width: well.cover
            height: well.cover
            clip: true

            CrossfadeImage {
                id: art

                anchors.fill: parent
                anchors.margins: 1

                visible: root.hasPlayer && !Config.dashboard.vinylMode && status === Image.Ready
                source: root.player?.trackArtUrl ?? "" // qmllint disable incompatible-type
                sourceSize: Qt.size(Math.max(64, width * 2), Math.max(64, height * 2))
                Accessible.ignored: true
            }

            VinylDisc {
                anchors.fill: parent
                anchors.margins: Appearance.padding.small / 2
                visible: root.hasPlayer && Config.dashboard.vinylMode
                source: root.player?.trackArtUrl ?? "" // qmllint disable incompatible-type
                playing: root.playing && root.visibilities.dashboard
                spinEnabled: Config.dashboard.vinylMode
                accessibleName: qsTr("Album disc")
            }

            Glyph {
                anchors.centerIn: parent

                visible: root.hasPlayer && !Config.dashboard.vinylMode && !art.visible
                name: "playlist"
                color: Signal.palette.inkMuted
                font.pointSize: root.tower ? Appearance.font.size.extraLarge : Appearance.font.size.large
            }

            // No player: a dark well that says so, Javi asleep in it.
            Column {
                anchors.centerIn: parent

                visible: !root.hasPlayer
                spacing: root.tower ? Appearance.spacing.small : 0

                Image {
                    anchors.horizontalCenter: parent.horizontalCenter

                    visible: root.dozing
                    width: root.tower ? Math.round(well.cover * 0.5) : Math.round(well.cover * 0.62)
                    height: width
                    source: root.dozing ? Companion.resolve(CompanionStore.effectiveSkin, "sleep").file : ""
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    Accessible.ignored: true
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter

                    visible: root.tower
                    mono: true
                    text: qsTr("NO SIGNAL")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                    font.letterSpacing: Appearance.font.size.small * 0.12
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("No signal: nothing is playing")
                }
            }
        }

        Instruments.Spectrum {
            anchors.left: coverWell.right
            anchors.leftMargin: Appearance.spacing.small
            anchors.verticalCenter: coverWell.verticalCenter
            width: well.column
            height: well.cover

            visible: root.spectrumOn
            values: Audio.cavaStereo.values
            sliceStart: root.bands
            sliceLength: root.bands
            active: root.playing
            direction: SpectrumMeter.Right
            reversed: true
            offColor: Signal.palette.rule
            peakHold: root.media.peakHold
            bandGap: leftColumn.bandGap
            Accessible.name: qsTr("Right channel spectrum")
        }
    }

    component Identity: ColumnLayout {
        spacing: 2

        StyledText {
            Layout.fillWidth: true

            text: root.hasPlayer ? ((root.player.trackTitle ?? "") || qsTr("Unknown title")) : qsTr("Nothing playing")
            color: Signal.palette.ink
            font.pointSize: root.tower ? Appearance.font.size.larger : Appearance.font.size.normal
            font.weight: Font.Medium
            elide: Text.ElideRight
            horizontalAlignment: root.tower ? Text.AlignHCenter : Text.AlignLeft
        }

        StyledText {
            Layout.fillWidth: true

            text: root.hasPlayer ? ((root.player.trackArtist ?? "") || qsTr("Unknown artist")) : qsTr("Start playback in any media app to control it here.")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.small
            elide: Text.ElideRight
            wrapMode: root.tower && !root.hasPlayer ? Text.WordWrap : Text.NoWrap
            horizontalAlignment: root.tower ? Text.AlignHCenter : Text.AlignLeft
        }

        // The player, or NO SIGNAL on the strip (the tower says it in the well).
        Instruments.Eyebrow {
            Layout.fillWidth: true

            visible: root.hasPlayer || !root.tower
            label: root.hasPlayer ? Players.getIdentity(root.player) + (root.player.isPlaying ? "" : " · " + qsTr("paused")) : qsTr("NO SIGNAL")
            horizontalAlignment: root.tower ? Text.AlignHCenter : Text.AlignLeft
        }
    }

    component TransportRow: RowLayout {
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

        Transport {
            visible: root.hasPlayer
            glyph: Config.dashboard.vinylMode ? "photo" : "circle-dot"
            name: Config.dashboard.vinylMode ? qsTr("Switch to square album art") : qsTr("Switch to vinyl disc mode")
            usable: true
            lit: Config.dashboard.vinylMode

            function onClicked(): void {
                Config.dashboard.vinylMode = !Config.dashboard.vinylMode;
                Config.save();
            }
        }

        Transport {
            visible: root.hasPlayer && Players.list.length > 1
            glyph: "arrows-exchange"
            name: qsTr("Switch media player")
            usable: Players.list.length > 1

            function onClicked(): void {
                const list = Players.list;
                if (list.length < 2)
                    return;
                const idx = list.indexOf(Players.active);
                Players.manualActive = list[(idx + 1 + list.length) % list.length];
            }
        }

        Transport {
            visible: root.tower && root.hasPlayer
            glyph: "file-text"
            name: root.lyricsOpen ? qsTr("Hide lyrics") : qsTr("Show lyrics")
            usable: true
            lit: root.lyricsOpen

            function onClicked(): void {
                root.lyricsOpen = !root.lyricsOpen;
            }
        }
    }

    // Tape counter over the Signal waveform seekbar.
    component SeekBlock: ColumnLayout {
        spacing: 6

        TapeCounter {
            Layout.alignment: root.tower ? Qt.AlignHCenter : Qt.AlignLeft
        }

        Item {
            id: meterBox

            Layout.fillWidth: true
            implicitHeight: 16

            SignalSeekBar {
                id: deckSeek

                anchors.fill: parent
                stepSize: 0.02
                playing: root.playing && root.visibilities.dashboard
                available: root.timed
                value: root.progress
                valueText: root.timecode(deckSeek.value * (root.player?.length ?? 0))
                enabled: root.timed && (root.player?.canSeek ?? false) && (root.player?.positionSupported ?? false)
                accessibleName: qsTr("Playback position")
                onMoved: v => {
                    const active = Players.active;
                    if (active?.canSeek && active?.positionSupported && active.length > 0) {
                        const target = Math.max(0, Math.min(1, v)) * active.length;
                        active.position = target;
                        Lyrics.previewPosition(target);
                    }
                }
            }
        }
    }

    // A tape-deck counter window: sunken, Plex Mono tabular digits, the
    // position in `ink` and the length in `inkMuted` ("03:14 / 05:02").
    component TapeCounter: Instruments.Well {
        id: counter

        readonly property string position: root.timecode(root.timed ? root.player.position : -1)
        readonly property string length: root.timecode(root.timed ? root.player.length : -1)

        implicitWidth: counterRow.implicitWidth + 12
        implicitHeight: counterRow.implicitHeight + 4

        Accessible.role: Accessible.StaticText
        Accessible.name: root.timed ? qsTr("Position %1 of %2").arg(counter.position).arg(counter.length) : qsTr("No position")

        Row {
            id: counterRow

            anchors.centerIn: parent
            spacing: 4

            StyledText {
                mono: true
                text: counter.position
                color: root.timed ? Signal.palette.ink : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                font.features: {
                    "tnum": 1
                }
                Accessible.ignored: true
            }

            StyledText {
                mono: true
                text: "/"
                color: Signal.palette.inkFaint
                font.pointSize: Appearance.font.size.small
                Accessible.ignored: true
            }

            StyledText {
                mono: true
                text: counter.length
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
                font.features: {
                    "tnum": 1
                }
                Accessible.ignored: true
            }
        }
    }

    component Transport: TactileLayer {
        id: btn

        required property string glyph
        required property string name
        required property bool usable
        property bool lit: false

        function onClicked(): void {
        }

        implicitWidth: 36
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
