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

    property string screenName: QsWindow.window?.screen?.name ?? ""
    property string source: Wallpapers.wallpaperForScreen(screenName)
    property var current: null
    property var pending: null
    property var activeTransition: null
    property var outgoingItem: null
    property string _loadedSource: ""
    property string _pendingSource: ""
    property bool completed: false
    property bool _destroyed: false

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
        case "iris":
            return 5;
        case "wipe":
            return 6;
        case "zoom":
            return 7;
        case "curtain":
            return 8;
        case "fade-black":
            return 9;
        case "circular":
        default:
            return 0;
        }
    }

    function _resolveOrigin(): var {
        const mode = Config.background.wallpaperTransitionOrigin;
        if (mode === "center")
            return { x: 0.5, y: 0.5 };
        if (mode === "thumbnail") {
            if (Date.now() - Wallpapers.transitionOriginSetAt < 3000)
                return { x: Wallpapers.transitionOriginX, y: Wallpapers.transitionOriginY };
            return { x: 0.5, y: 0.5 };
        }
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
        if (root._destroyed || !path)
            return null;
        if (Images.isVideo(String(path).toLowerCase()))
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

    function _rejectPendingItem(item: var, reason: string): void {
        console.warn(reason, item?.path ?? _pendingSource);
        if (root.pending === item) {
            root.pending = null;
            root._pendingSource = "";
        }
        Qt.callLater(() => {
            if (root && !root._destroyed)
                root._destroyLayerItem(item);
        });
    }

    function _finishTransition(expectedFx = undefined): void {
        if (expectedFx !== undefined && root.activeTransition !== expectedFx)
            return;
        if (activeTransition) {
            const oldFx = activeTransition;
            activeTransition = null;
            if (typeof oldFx.stopTransition === "function")
                oldFx.stopTransition();
            oldFx.visible = false;
            oldFx.destroy();
        }
        if (outgoingItem && outgoingItem !== current) {
            const oldOut = outgoingItem;
            outgoingItem = null;
            _destroyLayerItem(oldOut);
        } else {
            outgoingItem = null;
        }
        if (current) {
            current.z = 0;
            current.opacity = 1;
        }
    }

    readonly property int effectiveRevealMs: {
        if (Appearance.anim.reduced || Appearance.anim.wallpaperRevealMs <= 0)
            return 0;
        const cfgMs = Config.background?.wallpaperTransitionMs;
        if (typeof cfgMs === "number" && cfgMs >= 0 && cfgMs !== 650)
            return Math.round(cfgMs * Config.appearance.anim.durations.scale);
        return Appearance.anim.wallpaperRevealMs;
    }

    function _beginTransition(nextItem: var): void {
        if (root._destroyed || !nextItem)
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

        const revealMs = root.effectiveRevealMs;
        const useReducedFade = Appearance.anim.reduced
            || Appearance.anim.motionProfile === "performance"
            || revealMs <= 0;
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
        const isLiveSrc = Images.isVideo(String(oldItem.path).toLowerCase()) || Images.isAnimatedImage(oldItem.path);
        const isLiveDst = Images.isVideo(String(nextItem.path).toLowerCase()) || Images.isAnimatedImage(nextItem.path);
        // Keep static source textures frozen during Signal palette tweens so
        // dynamic theming and GPU reveal never contend for FBO updates.
        const themeTweening = Signal.transitionActive || ChromaticPreview.applying;
        // Freeze-frame anti-flicker: hold oldItem frozen & visible on top (z: 1)
        // while nextItem sits ready behind (z: 0, opacity: 1) so ShaderEffectSource
        // captures both FBOs cleanly before revealing the shader transition.
        outgoingItem = oldItem;
        oldItem.z = 1;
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
            revealMs: revealMs,
            useEnterCurve: root.transitionModeIndex === 3 || root.transitionModeIndex === 7 || root.transitionModeIndex === 9
        });
    }

    function _loadSource(nextSource: string): void {
        if (root._destroyed)
            return;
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
        if (item)
            item.z = -1;
        pending = item;
        if (item && item.isReady)
            _beginTransition(item);
        else if (item && item.isFailed)
            _rejectPendingItem(item, "Wallpaper: failed to load media");
    }

    onSourceChanged: {
        if (completed && !root._destroyed)
            _loadSource(source);
    }

    Component.onCompleted: {
        completed = true;
        if (source) {
            Qt.callLater(() => {
                if (root && !root._destroyed && source && !current && !pending)
                    _loadSource(source);
            });
        }
    }

    Component.onDestruction: {
        _destroyed = true;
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
    // Freeze-frame anti-flicker: keeps outgoing frame visible while both
    // ShaderEffectSource textures settle for up to 2 rendered frames, then
    // locks static textures (`live: false`) and runs the GPU reveal.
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

            property bool _stopped: false
            property bool _settling: true
            property bool frameReady: false
            property int _settleFrames: 0

            property real progress: 0.0
            readonly property real aspect: width > 0 && height > 0 ? width / height : 1.0
            readonly property real feather: transitionMode === 3 ? 0.0 : (transitionMode === 4 || transitionMode === 6 || transitionMode === 8) ? 0.03 : 0.08
            readonly property real mode: transitionMode

            property var fromTex: ShaderEffectSource {
                sourceItem: fx._stopped ? null : fx.fromItem
                hideSource: fx.frameReady
                live: !fx._stopped && (!fx.frameReady || fx.liveFrom)
                smooth: true
            }

            property var toTex: ShaderEffectSource {
                sourceItem: fx._stopped ? null : fx.toItem
                hideSource: fx.frameReady
                live: !fx._stopped && (!fx.frameReady || fx.liveTo)
                smooth: true
            }

            anchors.fill: parent
            z: 5
            opacity: fx.frameReady ? 1 : 0
            fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/wallpapertransition.frag.qsb`)

            function stopTransition(): void {
                fx._stopped = true;
                fx._settling = false;
                settleSafety.stop();
                revealAnim.stop();
                fromTex.live = false;
                toTex.live = false;
                fromTex.sourceItem = null;
                toTex.sourceItem = null;
            }

            FrameAnimation {
                id: settleFrames

                running: fx._settling && !fx._stopped && !Appearance.anim.reduced
                onTriggered: {
                    fx._settleFrames += 1;
                    if (fx._settleFrames >= 2) {
                        fx._settling = false;
                        fx.frameReady = true;
                    }
                }
            }

            Timer {
                id: settleSafety

                interval: 80
                repeat: false
                running: fx._settling && !fx._stopped
                onTriggered: {
                    if (!fx._stopped && !fx.frameReady) {
                        fx._settling = false;
                        fx.frameReady = true;
                    }
                }
            }

            NumberAnimation {
                id: revealAnim

                target: fx
                property: "progress"
                from: 0.0
                to: 1.0
                duration: Math.max(1, fx.revealMs)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: fx.useEnterCurve ? Appearance.anim.curves.enter : Appearance.anim.curves.sweep
                running: fx.frameReady && !fx._stopped
                onFinished: root._finishTransition(fx)
            }
        }
    }

    // ── Reduced-motion 90 ms fade (no ShaderEffect) ─────────────────────
    Component {
        id: reducedFadeComp

        Item {
            id: fadeHolder

            required property Item targetItem

            function stopTransition(): void {
                fadeAnim.stop();
            }

            NumberAnimation {
                id: fadeAnim

                target: fadeHolder.targetItem
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: Appearance.anim.durations.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.anim.curves.enter
                running: true
                onFinished: root._finishTransition(fadeHolder)
            }
        }
    }

    // ── Video wallpaper (mp4/mkv/webm/avi/mov) ──────────────────────────
    Component {
        id: videoComp

        Item {
            id: vidRoot

            property string path
            property int retryCount: 0
            readonly property int maxRetries: 2
            property bool codecFailed: false
            property string errorMessage: ""
            readonly property bool isReady: !codecFailed && (player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia || player.mediaStatus === MediaPlayer.BufferingMedia || player.playbackState === MediaPlayer.PlayingState || player.playbackState === MediaPlayer.PausedState)
            readonly property bool isFailed: codecFailed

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
                            return true;

                        if (Wallpapers.sessionLocked)
                            return true;

                        if (Config.background.video.pauseOnGameMode && Experience.gaming)
                            return true;

                        if (Config.background.video.batteryLimitEnabled && Config.background.video.batteryLimit > 0 && UPower.displayDevice && UPower.displayDevice.isPresent && UPower.displayDevice.isLaptopBattery) {
                            if (UPower.displayDevice.state === UPowerDeviceState.Discharging && (UPower.displayDevice.percentage * 100) <= Config.background.video.batteryLimit)
                                return true;
                        }

                        const screen = QsWindow.window?.screen;
                        if (Config.background.video.pauseOnFullscreen && (screen ? Compositor.hasFullscreenOnScreen(screen) : Compositor.hasFullscreenOnFocusedOutput()))
                            return true;

                        const pauseOnOccluded = Wallpapers.slideshowLoaded
                            ? Wallpapers.videoPauseOnOccluded
                            : (Config.background?.video?.pauseOnOccluded ?? Wallpapers.videoPauseOnOccluded);
                        if (pauseOnOccluded && screen && Compositor.connected && !Compositor.hasOnlyFloatingWindowsOnScreen(screen))
                            return true;

                        return false;
                    } catch (e) {
                        return false;
                    }
                }

                onIsCoveredChanged: {
                    if (isCovered)
                        player.pause();
                    else if (root.current === vidRoot && !vidRoot.codecFailed)
                        player.play();
                }

                onErrorOccurred: (error, errorString) => {
                    if (error !== MediaPlayer.NoError && vidRoot.path) {
                        if (vidRoot.retryCount < vidRoot.maxRetries) {
                            vidRoot.retryCount += 1;
                            const p = vidRoot.path;
                            vidRoot.path = "";
                            Qt.callLater(() => {
                                if (root && !root._destroyed && vidRoot && !vidRoot.codecFailed) {
                                    vidRoot.path = p;
                                    if (!player.isCovered)
                                        player.play();
                                }
                            });
                            return;
                        }
                        vidRoot.codecFailed = true;
                        vidRoot.errorMessage = errorString || qsTr("Video wallpaper unavailable");
                        player.stop();
                        player.source = "";
                        console.warn("Wallpaper: video playback failed after retries:", vidRoot.path, vidRoot.errorMessage);
                        if (root.pending === vidRoot) {
                            root.pending = null;
                            root._pendingSource = "";
                            Qt.callLater(() => {
                                if (root && !root._destroyed)
                                    root._destroyLayerItem(vidRoot);
                            });
                        }
                    }
                }

                Component.onCompleted: {
                    play();
                    if (isCovered) {
                        Qt.callLater(() => {
                            if (vidRoot && isCovered)
                                pause();
                        });
                    }
                }

                onPlaybackStateChanged: {
                    if (playbackState === MediaPlayer.PlayingState && root.pending === vidRoot)
                        root._beginTransition(vidRoot);
                }

                onMediaStatusChanged: {
                    if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia) {
                        vidRoot.retryCount = 0;
                        vidRoot.codecFailed = false;
                        vidRoot.errorMessage = "";
                        if (root.pending === vidRoot)
                            root._beginTransition(vidRoot);
                    }
                }
            }

            VideoOutput {
                id: videoOutput

                anchors.fill: parent
                fillMode: root.videoFill
            }

            Rectangle {
                anchors.fill: parent
                visible: vidRoot.codecFailed
                color: Signal.palette.base

                StyledText {
                    anchors.centerIn: parent
                    text: vidRoot.errorMessage || qsTr("Video wallpaper unavailable")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.normal
                }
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
            readonly property bool isReady: status === Image.Ready && path !== "" && implicitWidth > 0 && implicitHeight > 0
            readonly property bool isFailed: status === Image.Error || (status === Image.Ready && path !== "" && (implicitWidth <= 0 || implicitHeight <= 0))

            function releaseMedia(): void {
                animImg.source = "";
            }

            anchors.fill: parent
            asynchronous: true
            cache: false
            fillMode: root.imageFill
            source: path ? path : ""
            playing: true
            opacity: 0

            onIsReadyChanged: {
                if (isReady && root.pending === animImg)
                    root._beginTransition(animImg);
            }
            onIsFailedChanged: {
                if (isFailed && root.pending === animImg)
                    root._rejectPendingItem(animImg, "Wallpaper: failed to load animated image");
            }
            onStatusChanged: {
                if (root.pending !== animImg)
                    return;
                if (animImg.isReady) {
                    root._beginTransition(animImg);
                } else if (animImg.isFailed) {
                    root._rejectPendingItem(animImg, "Wallpaper: failed to load animated image");
                }
            }
        }
    }

    // ── Static image wallpaper ──────────────────────────────────────────
    Component {
        id: imgComp

        CachingImage {
            id: img

            readonly property bool isReady: status === Image.Ready && implicitWidth > 0 && implicitHeight > 0
            readonly property bool isFailed: status === Image.Error || (status === Image.Ready && (implicitWidth <= 0 || implicitHeight <= 0))

            function releaseMedia(): void {
                img.path = "";
                img.source = "";
            }

            anchors.fill: parent
            cache: false
            fillMode: root.imageFill
            opacity: 0

            onIsReadyChanged: {
                if (isReady && root.pending === img)
                    root._beginTransition(img);
            }
            onIsFailedChanged: {
                if (isFailed && root.pending === img)
                    root._rejectPendingItem(img, "Wallpaper: failed to load image");
            }
            onStatusChanged: {
                if (root.pending !== img)
                    return;
                if (img.isReady) {
                    root._beginTransition(img);
                } else if (img.isFailed) {
                    root._rejectPendingItem(img, "Wallpaper: failed to load image");
                }
            }
        }
    }
}
