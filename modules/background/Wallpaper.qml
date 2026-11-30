pragma ComponentBehavior: Bound

import qs.components
import qs.components.images
import qs.components.filedialog
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick
import QtMultimedia
import Quickshell.Services.UPower

Item {
    id: root

    readonly property string screenName: QsWindow.window?.screen?.name ?? ""
    property string source: Wallpapers.wallpaperFor(screenName)
    property var current: null
    property var pending: null
    property var activeTransition: null
    property var outgoingItem: null
    property string _loadedSource: ""
    property string _pendingSource: ""
    property bool completed: false

    // User choice (Appearance > Background): crop (factory), fit, stretch, center.
    readonly property string fit: ["crop", "fit", "stretch", "center"].includes(Config.background.wallpaperFit) ? Config.background.wallpaperFit : "crop"
    readonly property int imageFill: fit === "fit" ? Image.PreserveAspectFit : fit === "stretch" ? Image.Stretch : fit === "center" ? Image.Pad : Image.PreserveAspectCrop
    // VideoOutput has no Pad mode; centre plays as fit.
    readonly property int videoFill: fit === "stretch" ? VideoOutput.Stretch : fit === "crop" ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit

    readonly property int transitionModeIndex: {
        switch (Config.background.wallpaperTransition) {
        case "diagonal":
            return 1;
        case "aperture":
            return 2;
        case "crossfade":
            return 3;
        case "scanline":
            return 4;
        case "circular":
        default:
            return 0;
        }
    }

    function _resolveOrigin(): var {
        const mode = Config.background.wallpaperTransitionOrigin;
        if (mode === "center")
            return { x: 0.5, y: 0.5 };
        if (mode === "thumbnail")
            return { x: Wallpapers.transitionOriginX, y: Wallpapers.transitionOriginY };
        // "cursor": prefer explicit normalized origin when recently set (gallery / pointer click),
        // otherwise sample the passive desktop HoverHandler when available.
        if (Date.now() - Wallpapers.transitionOriginSetAt < 3000)
            return { x: Wallpapers.transitionOriginX, y: Wallpapers.transitionOriginY };
        if (cursorTracker.hovered && root.width > 0 && root.height > 0) {
            return {
                x: Math.max(0.0, Math.min(1.0, cursorTracker.point.position.x / root.width)),
                y: Math.max(0.0, Math.min(1.0, cursorTracker.point.position.y / root.height))
            };
        }
        return { x: 0.5, y: 0.5 };
    }

    function _createLayerItem(path: string): var {
        if (!path)
            return null;
        if (Images.isVideo(path))
            return videoComp.createObject(root, { path: path });
        if (Images.isAnimatedImage(path))
            return animatedImgComp.createObject(root, { path: path });
        return imgComp.createObject(root, { path: path });
    }

    function _destroyLayerItem(item: var): void {
        if (!item)
            return;
        if (typeof item.releaseMedia === "function")
            item.releaseMedia();
        item.destroy();
    }

    function _finishTransition(): void {
        if (activeTransition) {
            activeTransition.destroy();
            activeTransition = null;
        }
        if (outgoingItem) {
            _destroyLayerItem(outgoingItem);
            outgoingItem = null;
        }
        if (current) {
            current.z = 0;
            current.opacity = 1;
        }
    }

    function _beginTransition(nextItem: var): void {
        if (!nextItem)
            return;
        // First wallpaper load on startup: settle directly with no transition shader.
        if (!current) {
            current = nextItem;
            current.z = 0;
            current.opacity = 1;
            _loadedSource = _pendingSource;
            pending = null;
            _pendingSource = "";
            return;
        }

        // Collapse any active transition before starting a new one.
        if (activeTransition || outgoingItem)
            _finishTransition();

        const oldItem = current;
        current = nextItem;
        _loadedSource = _pendingSource;
        pending = null;
        _pendingSource = "";

        const useReducedFade = Appearance.anim.reduced || Appearance.anim.wallpaperRevealMs <= 0;
        if (useReducedFade) {
            outgoingItem = oldItem;
            oldItem.z = 0;
            oldItem.opacity = 1;
            nextItem.z = 1;
            nextItem.opacity = 0;
            activeTransition = reducedFadeComp.createObject(root, {
                targetItem: nextItem
            });
            return;
        }

        const origin = _resolveOrigin();
        const isLiveSrc = Images.isVideo(oldItem.path) || Images.isAnimatedImage(oldItem.path);
        const isLiveDst = Images.isVideo(nextItem.path) || Images.isAnimatedImage(nextItem.path);
        // Keep static source textures frozen during Signal palette tweens so
        // dynamic theming and GPU reveal never contend for FBO updates.
        const themeTweening = Signal.transitionActive || ChromaticPreview.applying;
        outgoingItem = oldItem;
        oldItem.z = 0;
        oldItem.opacity = 1;
        nextItem.z = 0;
        nextItem.opacity = 1;

        activeTransition = shaderTransitionComp.createObject(root, {
            fromItem: oldItem,
            toItem: nextItem,
            liveFrom: isLiveSrc && !themeTweening,
            liveTo: isLiveDst && !themeTweening,
            transitionMode: root.transitionModeIndex,
            originX: origin.x,
            originY: origin.y,
            revealMs: Appearance.anim.wallpaperRevealMs,
            useEnterCurve: root.transitionModeIndex === 3
        });
    }

    function _loadSource(nextSource: string): void {
        if (!nextSource) {
            _finishTransition();
            if (pending) {
                _destroyLayerItem(pending);
                pending = null;
            }
            if (current) {
                _destroyLayerItem(current);
                current = null;
            }
            _loadedSource = "";
            _pendingSource = "";
            return;
        }

        if (nextSource === _loadedSource && !pending)
            return;
        if (nextSource === _pendingSource && pending)
            return;

        if (pending) {
            _destroyLayerItem(pending);
            pending = null;
        }

        _pendingSource = nextSource;
        const item = _createLayerItem(nextSource);
        pending = item;
        if (item && item.isReady)
            _beginTransition(item);
    }

    onSourceChanged: {
        if (completed)
            _loadSource(source);
    }

    Component.onCompleted: {
        completed = true;
        if (source) {
            Qt.callLater(() => {
                if (source && !current && !pending)
                    _loadSource(source);
            });
        }
    }

    Component.onDestruction: {
        _finishTransition();
        if (pending) {
            _destroyLayerItem(pending);
            pending = null;
        }
        if (current) {
            _destroyLayerItem(current);
            current = null;
        }
    }

    HoverHandler {
        id: cursorTracker
    }

    // No wallpaper set: prompt the user
    Loader {
        anchors.fill: parent
        active: root.completed && !root.source

        sourceComponent: StyledRect {
            color: Signal.palette.base

            StyledRect {
                anchors.centerIn: parent
                width: Math.max(0, Math.min(420, parent.width - Appearance.padding.large * 2))
                implicitHeight: emptyContent.implicitHeight + Appearance.padding.large * 2
                radius: Appearance.rounding.small
                color: Signal.palette.panel
                border.width: 1
                border.color: Signal.palette.rule

                Column {
                    id: emptyContent

                    anchors.centerIn: parent
                    width: parent.width - Appearance.padding.large * 2
                    spacing: Appearance.spacing.normal

                    Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: "wallpaper"
                        color: Signal.palette.signal
                        font.pointSize: 40
                    }

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("Choose a wallpaper")
                        color: Signal.palette.ink
                        font.pointSize: Appearance.font.size.large
                        font.bold: true
                    }

                    StyledText {
                        width: parent.width
                        text: qsTr("Pick an image or video for your desktop background.")
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                    }

                    StyledRect {
                        anchors.horizontalCenter: parent.horizontalCenter
                        implicitWidth: selectWallText.implicitWidth + Appearance.padding.large * 2
                        implicitHeight: selectWallText.implicitHeight + Appearance.padding.small * 2

                        radius: Appearance.rounding.small
                        color: Signal.palette.signal

                        FileDialog {
                            id: dialog

                            title: qsTr("Select a wallpaper")
                            filterLabel: qsTr("Image & video files")
                            filters: Images.validWallpaperExtensions
                            onAccepted: path => Wallpapers.setWallpaper(path)
                        }

                        StateLayer {
                            radius: parent.radius
                            color: Signal.palette.onSignal
                            Accessible.name: qsTr("Choose wallpaper")

                            function onClicked(): void {
                                dialog.open();
                            }
                        }

                        StyledText {
                            id: selectWallText

                            anchors.centerIn: parent

                            text: qsTr("Browse wallpapers")
                            color: Signal.palette.onSignal
                            font.pointSize: Appearance.font.size.normal
                        }
                    }
                }
            }
        }
    }

    // ── Single-pass GPU wallpaper transition overlay (destroyed on finish) ──
    Component {
        id: shaderTransitionComp

        ShaderEffect {
            id: fx

            required property Item fromItem
            required property Item toItem
            property bool liveFrom: false
            property bool liveTo: false
            property int transitionMode: 0
            property real originX: 0.5
            property real originY: 0.5
            property int revealMs: 600
            property bool useEnterCurve: false

            property real progress: 0.0
            readonly property real aspect: width > 0 && height > 0 ? width / height : 1.0
            readonly property real feather: transitionMode === 3 ? 0.0 : transitionMode === 4 ? 0.04 : 0.08
            readonly property real mode: transitionMode

            property var fromTex: ShaderEffectSource {
                sourceItem: fx.fromItem
                hideSource: true
                live: fx.liveFrom
                smooth: true
            }

            property var toTex: ShaderEffectSource {
                sourceItem: fx.toItem
                hideSource: true
                live: fx.liveTo
                smooth: true
            }

            anchors.fill: parent
            z: 5
            fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/wallpapertransition.frag.qsb`)

            NumberAnimation {
                id: revealAnim

                target: fx
                property: "progress"
                from: 0.0
                to: 1.0
                duration: Math.max(1, fx.revealMs)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: fx.useEnterCurve ? Appearance.anim.curves.enter : Appearance.anim.curves.sweep
                running: true
                onFinished: root._finishTransition()
            }
        }
    }

    // ── Reduced-motion 90 ms fade (no ShaderEffect) ─────────────────────
    Component {
        id: reducedFadeComp

        Item {
            id: fadeHolder

            required property Item targetItem

            NumberAnimation {
                target: fadeHolder.targetItem
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: Appearance.anim.durations.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.anim.curves.enter
                running: true
                onFinished: root._finishTransition()
            }
        }
    }

    // ── Video wallpaper (mp4/mkv/webm/avi/mov) ──────────────────────────
    Component {
        id: videoComp

        Item {
            id: vidRoot

            property string path
            readonly property bool isReady: player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia || player.mediaStatus === MediaPlayer.BufferingMedia || player.playbackState === MediaPlayer.PlayingState || player.playbackState === MediaPlayer.PausedState

            function releaseMedia(): void {
                player.stop();
                player.source = "";
            }

            anchors.fill: parent
            opacity: 0

            onIsReadyChanged: {
                if (isReady && root.pending === vidRoot)
                    root._beginTransition(vidRoot);
            }

            MediaPlayer {
                id: player

                source: vidRoot.path ? `file://${vidRoot.path}` : ""
                videoOutput: videoOutput
                audioOutput: null
                loops: MediaPlayer.Infinite

                readonly property bool isCovered: {
                    try {
                        if (!Config.background.video.enabled)
                            return false;

                        if (Config.background.video.pauseOnGameMode && Experience.gaming)
                            return true;

                        if (Config.background.video.batteryLimitEnabled && Config.background.video.batteryLimit > 0 && UPower.displayDevice && UPower.displayDevice.isPresent && UPower.displayDevice.isLaptopBattery) {
                            if (UPower.displayDevice.state === UPowerDeviceState.Discharging && (UPower.displayDevice.percentage * 100) <= Config.background.video.batteryLimit)
                                return true;
                        }

                        if (Config.background.video.pauseOnFullscreen && Compositor.hasFullscreenOnFocusedOutput()) {
                            const winClass = Compositor.activeWindowAppId.toLowerCase();
                            const browsers = ["firefox", "brave", "chromium", "chrome", "zen", "thorium", "vivaldi", "opera", "floorp", "waterfox", "librewolf", "edge"];
                            if (browsers.some(b => winClass.includes(b)))
                                return false;
                            return true;
                        }

                        return false;
                    } catch (e) {
                        return false;
                    }
                }

                onIsCoveredChanged: {
                    if (isCovered)
                        player.pause();
                    else if (root.current === vidRoot)
                        player.play();
                }

                onErrorOccurred: (error, errorString) => {
                    if (error !== MediaPlayer.NoError && vidRoot.path) {
                        const p = vidRoot.path;
                        vidRoot.path = "";
                        Qt.callLater(() => {
                            vidRoot.path = p;
                            if (!player.isCovered)
                                player.play();
                        });
                    }
                }

                Component.onCompleted: {
                    play();
                    if (isCovered) {
                        Qt.callLater(() => {
                            if (isCovered)
                                pause();
                        });
                    }
                }

                onPlaybackStateChanged: {
                    if (playbackState === MediaPlayer.PlayingState && root.pending === vidRoot)
                        root._beginTransition(vidRoot);
                }

                onMediaStatusChanged: {
                    if ((mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) && root.pending === vidRoot)
                        root._beginTransition(vidRoot);
                }
            }

            VideoOutput {
                id: videoOutput

                anchors.fill: parent
                fillMode: root.videoFill
            }
        }
    }

    // ── Animated image wallpaper (gif/apng) ─────────────────────────────
    // AnimatedImage plays the frames via QMovie; CachingImage would pin a
    // single cached frame and plain Image would only show the first one.
    Component {
        id: animatedImgComp

        AnimatedImage {
            id: animImg

            property string path
            readonly property bool isReady: status === Image.Ready && path !== ""

            function releaseMedia(): void {
                animImg.source = "";
            }

            anchors.fill: parent
            asynchronous: true
            fillMode: root.imageFill
            source: path ? path : ""
            playing: true
            opacity: 0

            onStatusChanged: {
                if (status === Image.Ready && root.pending === animImg)
                    root._beginTransition(animImg);
                else if (status === Image.Error && root.pending === animImg)
                    root._beginTransition(animImg);
            }
        }
    }

    // ── Static image wallpaper ──────────────────────────────────────────
    Component {
        id: imgComp

        CachingImage {
            id: img

            readonly property bool isReady: status === Image.Ready

            function releaseMedia(): void {
                img.source = "";
            }

            anchors.fill: parent
            fillMode: root.imageFill
            opacity: 0

            onStatusChanged: {
                if (status === Image.Ready && root.pending === img)
                    root._beginTransition(img);
                else if (status === Image.Error && root.pending === img)
                    root._beginTransition(img);
            }
        }
    }
}
