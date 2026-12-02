pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "discoverhelpers.js" as DiscoverHelpers

Item {
    id: card

    required property var modelData
    required property int index

    property bool isSelected: false
    property bool isCurrent: false
    property bool isFavorite: false
    property bool isDownloading: false
    property bool carouselMode: true
    property real cardWidth: 360
    property real cardHeight: 202
    property real distanceFromFocus: 0

    readonly property bool isRemote: Boolean(modelData?.isRemote)
    readonly property bool hasSafeSourceUrl: isRemote && DiscoverHelpers.isSafeSourceUrl(modelData?.sourceUrl ?? "")
    readonly property string entryPath: modelData?.path ?? ""
    readonly property string entryName: modelData?.name ?? modelData?.title ?? ""
    readonly property string lowerPath: entryPath.toLowerCase()
    readonly property bool isVideoEntry: !isRemote && Images.isVideo(lowerPath)
    readonly property string videoPosterPath: isVideoEntry ? (Wallpapers.videoPosterMap[entryPath] ?? "") : ""
    property string proxiedThumbSource: ""
    readonly property string thumbSource: {
        if (isRemote)
            return proxiedThumbSource.startsWith("file://") ? proxiedThumbSource : "";
        if (!entryPath)
            return "";
        if (isVideoEntry)
            return videoPosterPath ? (videoPosterPath.startsWith("file://") ? videoPosterPath : `file://${videoPosterPath}`) : "";
        return entryPath.startsWith("file://") ? entryPath : `file://${entryPath}`;
    }
    readonly property real dpr: Math.max(1.0, QsWindow.window?.devicePixelRatio ?? 1.0)
    readonly property real absDistance: Math.abs(distanceFromFocus)
    readonly property real focusProximity: Math.max(0.0, 1.0 - Math.min(1.0, absDistance))
    readonly property real peripheralProximity: Math.max(0.0, 1.0 - Math.min(1.0, Math.max(0.0, absDistance - 1.0)))
    readonly property real depthOpacity: carouselMode
        ? (absDistance <= 1.0 ? (0.86 + 0.14 * focusProximity) : (0.55 + 0.31 * peripheralProximity))
        : 1.0
    readonly property int visualCornerRadius: VisualTokens.cornerRadius
    readonly property bool canUseShader: GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Null
    readonly property bool useParallelogramShader: card.carouselMode && Choreography.morph
    readonly property bool shaderEffectActive: card.useParallelogramShader && card.canUseShader && shaderLoader.status === Loader.Ready && (!shaderLoader.item || shaderLoader.item.status !== ShaderEffect.Error)
    readonly property real skewFactor: 0.20
    readonly property real skewSlope: useParallelogramShader ? Math.max(-0.8, Math.min(0.8, skewFactor)) : 0.0
    readonly property real _cardBorderPx: isSelected ? Math.max(2.0, VisualTokens.strokeWidth + 0.3) : VisualTokens.borderWidth
    readonly property real _slantEdgeClearance: useParallelogramShader
        ? (_cardBorderPx * Math.sqrt(1 + skewSlope * skewSlope) + card.visualCornerRadius * 0.5)
        : 0.0

    function safeLeftInsetForSpan(yTop: real, yBottom: real): real {
        if (!card.useParallelogramShader)
            return Appearance.padding.normal;
        const k = card.skewSlope;
        const yt = Math.max(0, Math.min(card.cardHeight, yTop));
        const yb = Math.max(0, Math.min(card.cardHeight, yBottom));
        const leftTop = k >= 0 ? k * (card.cardHeight - yt) : (-k) * yt;
        const leftBot = k >= 0 ? k * (card.cardHeight - yb) : (-k) * yb;
        return Math.ceil(Math.max(leftTop, leftBot) + card._slantEdgeClearance + Appearance.padding.normal);
    }

    function safeRightInsetForSpan(yTop: real, yBottom: real): real {
        if (!card.useParallelogramShader)
            return Appearance.padding.normal;
        const k = card.skewSlope;
        const yt = Math.max(0, Math.min(card.cardHeight, yTop));
        const yb = Math.max(0, Math.min(card.cardHeight, yBottom));
        const rightTop = k >= 0 ? k * yt : (-k) * (card.cardHeight - yt);
        const rightBot = k >= 0 ? k * yb : (-k) * (card.cardHeight - yb);
        return Math.ceil(Math.max(rightTop, rightBot) + card._slantEdgeClearance + Appearance.padding.normal);
    }

    property bool suppressFocusReport: false
    property bool _shaderSettled: false

    signal activated(real originX, real originY)
    signal selectedRequested()
    signal favoriteToggled()

    function _refreshShaderCache(): void {
        if (!card.visible) {
            shaderSettleTimer.stop();
            _shaderSettled = true;
            return;
        }
        _shaderSettled = false;
        shaderSettleTimer.restart();
    }

    function _ensurePoster(): void {
        if (card.isVideoEntry && card.entryPath)
            Wallpapers.ensureVideoPoster(card.entryPath);
    }

    width: cardWidth
    height: cardHeight
    z: carouselMode ? (absDistance < 0.5 ? 10 : (absDistance < 1.5 ? 5 : 2)) : (hoverHandler.hovered ? 4 : 1)
    scale: carouselMode
        ? (absDistance <= 1.0 ? (0.86 + 0.30 * focusProximity) : (0.72 + 0.14 * peripheralProximity))
        : (hoverHandler.hovered ? 1.02 : 1.0)

    focus: true
    activeFocusOnTab: card.isSelected
    onActiveFocusChanged: {
        if (activeFocus && !card.suppressFocusReport)
            FocusMode.reportFocus(cardMouse.pressed);
    }
    onIsSelectedChanged: _refreshShaderCache()
    onThumbSourceChanged: _refreshShaderCache()
    onCardWidthChanged: _refreshShaderCache()
    onCardHeightChanged: _refreshShaderCache()
    onEntryPathChanged: _ensurePoster()
    onVisibleChanged: {
        if (!card.visible) {
            shaderSettleTimer.stop();
            _shaderSettled = true;
        } else {
            _refreshShaderCache();
        }
    }

    Component.onCompleted: {
        _ensurePoster();
        _refreshShaderCache();
    }

    Keys.onReturnPressed: event => {
        const pt = card.mapToItem(null, card.width * 0.5, card.height * 0.5);
        card.activated(pt.x, pt.y);
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        const pt = card.mapToItem(null, card.width * 0.5, card.height * 0.5);
        card.activated(pt.x, pt.y);
        event.accepted = true;
    }
    Keys.onSpacePressed: event => {
        const pt = card.mapToItem(null, card.width * 0.5, card.height * 0.5);
        card.activated(pt.x, pt.y);
        event.accepted = true;
    }

    Timer {
        id: shaderSettleTimer

        interval: 350
        repeat: false
        running: false
        onTriggered: card._shaderSettled = true
    }

    Connections {
        target: Signal
        function onPaletteRevisionChanged(): void {
            card._refreshShaderCache();
        }
    }

    Accessible.role: Accessible.Button
    Accessible.name: {
        const label = Strings.wallpaperDisplayName(entryName || entryPath);
        return isCurrent ? qsTr("%1, current wallpaper").arg(label) : label;
    }

    Behavior on scale {
        enabled: Choreography.animated
        MotionAnim {
            kind: "settleFast"
        }
    }

    transform: Translate {
        x: card.carouselMode && Choreography.spatial && card.absDistance > 1.0
            ? Math.max(-52, Math.min(52, (card.absDistance - 1.0) * (card.distanceFromFocus > 0 ? -52 : 52)))
            : 0
        y: card.carouselMode && Choreography.spatial
            ? Math.max(-22, Math.min(22, card.distanceFromFocus * -11))
            : 0
    }

    Rectangle {
        id: focusHalo

        anchors.fill: mediaFrame
        anchors.margins: -3
        radius: card.visualCornerRadius + 2
        color: "transparent"
        border.width: Math.max(1, VisualTokens.borderWidth + 1)
        border.color: Qt.alpha(Signal.palette.signal, 0.28 * Signal.glowIntensity * (0.5 + 0.5 * VisualTokens.crestContrast))
        visible: card.isSelected && card.carouselMode && !card.shaderEffectActive && Signal.glowIntensity > 0
        z: -1
    }

    ClippingRectangle {
        id: mediaFrame

        width: card.cardWidth
        height: card.cardHeight
        color: Signal.palette.panel
        radius: card.visualCornerRadius
        border.width: card.shaderEffectActive ? 0 : card._cardBorderPx
        border.color: card.isSelected ? Signal.palette.signal : (card.isCurrent ? Signal.palette.cue : (Signal.light ? Signal.palette.ruleStrong : VisualTokens.borderColor))

        // Fixed-size inner Image: width/height/sourceSize never animate during scroll,
        // preventing full-res decoding and SHA-256 disk churn while staying sharp at 1.16x center scale.
        Image {
            id: thumb

            width: card.cardWidth
            height: card.cardHeight
            source: card.thumbSource
            sourceSize: Qt.size(Math.round(card.cardWidth * 1.2 * card.dpr), Math.round(card.cardHeight * 1.2 * card.dpr))
            asynchronous: true
            cache: true
            fillMode: Image.PreserveAspectCrop
            smooth: true
            opacity: status === Image.Ready ? 1 : 0

            onStatusChanged: card._refreshShaderCache()

            Behavior on opacity {
                FadeAnim {}
            }
        }

        // Video or loading fallback inside the card frame.
        Item {
            anchors.fill: parent
            visible: thumb.status !== Image.Ready
            z: -1

            Column {
                anchors.centerIn: parent
                spacing: Appearance.spacing.small

                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: card.isVideoEntry ? "movie" : (thumb.status === Image.Error ? "photo-off" : "photo")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.extraLarge
                }

                StyledText {
                    visible: card.isVideoEntry
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("Video wallpaper")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }
        }

        // Flat-mode dim for non-selected carousel neighbors when morph or shader is off.
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Signal.palette.scrim, 0.28)
            visible: !card.shaderEffectActive && card.carouselMode && !card.isSelected
        }

        // Bottom metadata bar (title + resolution / attribution).
        Rectangle {
            id: metaBar

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: metaCol.implicitHeight + Appearance.padding.normal * 1.6

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: "transparent"
                }
                GradientStop {
                    position: 0.42
                    color: Qt.alpha(Signal.palette.ground, Signal.light ? 0.86 : 0.74)
                }
                GradientStop {
                    position: 1.0
                    color: Qt.alpha(Signal.palette.ground, Signal.light ? 0.97 : 0.93)
                }
            }

            Column {
                id: metaCol

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: card.safeLeftInsetForSpan(card.cardHeight - metaBar.height, card.cardHeight)
                anchors.rightMargin: card.safeRightInsetForSpan(card.cardHeight - metaBar.height, card.cardHeight)
                anchors.bottomMargin: Appearance.padding.normal
                spacing: 2

                StyledText {
                    width: parent.width
                    text: Strings.wallpaperDisplayName(card.entryName || card.entryPath)
                    color: card.isSelected ? Signal.palette.signal : Signal.palette.ink
                    font.pointSize: Appearance.font.size.small
                    font.weight: Appearance.font.weight.medium
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                }

                RowLayout {
                    width: parent.width
                    spacing: Appearance.spacing.small
                    visible: subtitleText.text.length > 0 || resolutionText.text.length > 0

                    StyledText {
                        id: subtitleText

                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: {
                            if (card.isRemote) {
                                const bits = [];
                                if (card.modelData?.source)
                                    bits.push(card.modelData.source);
                                if (card.modelData?.author)
                                    bits.push(card.modelData.author);
                                if (card.modelData?.license)
                                    bits.push(card.modelData.license);
                                return bits.join(" · ");
                            }
                            const res = Wallpapers.resolutionFor(card.entryPath);
                            if (res && res.width && res.height)
                                return `${res.width}×${res.height}`;
                            return "";
                        }
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    StyledText {
                        id: resolutionText

                        visible: text.length > 0
                        text: (card.isRemote && card.modelData?.width && card.modelData?.height)
                            ? `${card.modelData.width}×${card.modelData.height}`
                            : ""
                        mono: true
                        tabular: true
                        color: Signal.palette.inkMuted
                        font.pointSize: Appearance.font.size.small
                        maximumLineCount: 1
                    }
                }
            }
        }
    }

    // Single-pass SDF parallelogram mask when carousel + Choreography.morph are active.
    Loader {
        id: shaderLoader

        active: card.useParallelogramShader && card.canUseShader
        anchors.fill: mediaFrame

        sourceComponent: ShaderEffect {
            id: parallelogramFx

            visible: card.visible
            property var source: ShaderEffectSource {
                sourceItem: mediaFrame
                hideSource: card.useParallelogramShader && card.canUseShader && shaderLoader.status === Loader.Ready && parallelogramFx.status !== ShaderEffect.Error
                live: !card._shaderSettled ? card.visible : (card.visible && (thumb.status === Image.Loading || Signal.transitionActive || ChromaticPreview.applying))
                smooth: true
            }
            property color borderColor: card.isSelected
                ? Signal.palette.signal
                : (card.isCurrent ? Signal.palette.cue : Qt.alpha(VisualTokens.borderColor, Signal.light ? 0.92 : 0.78))
            property size size: Qt.size(mediaFrame.width, mediaFrame.height)
            property real skew: card.skewFactor
            property real cornerRadius: card.visualCornerRadius
            property real borderWidth: card._cardBorderPx
            property real dimAmount: card.isSelected ? 0.0 : 0.28

            fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/parallelogrammask.frag.qsb`)
        }
    }

    FocusRing {
        z: 6
        radius: card.visualCornerRadius + 2
    }

    HoverHandler {
        id: hoverHandler
    }

    MouseArea {
        id: cardMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor

        onPressedChanged: {
            if (pressed) {
                FocusMode.reportPointer();
                card.forceActiveFocus(Qt.MouseFocusReason);
            }
        }
        onClicked: mouse => {
            if (card.carouselMode && !card.isSelected) {
                card.selectedRequested();
                return;
            }
            const pt = card.mapToItem(null, mouse.x, mouse.y);
            card.activated(pt.x, pt.y);
        }
        onDoubleClicked: mouse => {
            const pt = card.mapToItem(null, mouse.x, mouse.y);
            card.activated(pt.x, pt.y);
        }
    }

    // Top-right corner badges: video marker, current indicator, remote download, attribution link, favorite heart.
    Row {
        id: badgeRow

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Appearance.padding.normal
        anchors.rightMargin: card.safeRightInsetForSpan(Appearance.padding.normal, Appearance.padding.normal + Math.max(26, height))
        spacing: Appearance.spacing.smaller
        z: 4

        StyledRect {
            visible: card.isVideoEntry
            width: 28
            height: 28
            radius: card.visualCornerRadius
            color: Qt.alpha(Signal.palette.panel, 0.90)
            border.width: VisualTokens.borderWidth
            border.color: VisualTokens.borderColor

            Glyph {
                id: videoBadgeGlyph

                anchors.centerIn: parent
                name: "movie"
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }

        StyledRect {
            visible: card.isCurrent
            width: 28
            height: 28
            radius: card.visualCornerRadius
            color: Signal.palette.signal

            Glyph {
                id: currentGlyph

                anchors.centerIn: parent
                name: "circle-check"
                color: Signal.palette.onSignal
                font.pointSize: Appearance.font.size.small
            }
        }

        StyledRect {
            visible: card.isRemote
            width: 28
            height: 28
            radius: card.visualCornerRadius
            color: card.isDownloading ? Signal.palette.cueWell : Qt.alpha(Signal.palette.panel, 0.90)
            border.width: VisualTokens.borderWidth
            border.color: card.isDownloading ? Signal.palette.cue : VisualTokens.borderColor

            Glyph {
                id: dlGlyph

                anchors.centerIn: parent
                name: card.isDownloading ? "refresh" : "download"
                color: card.isDownloading ? Signal.palette.onCueWell : Signal.palette.ink
                font.pointSize: Appearance.font.size.small
            }
        }

        IconButton {
            visible: card.hasSafeSourceUrl
            disabled: !card.hasSafeSourceUrl
            icon: "external-link"
            type: IconButton.Tonal
            implicitWidth: 28
            implicitHeight: 28
            padding: Appearance.padding.small
            font.pointSize: Appearance.font.size.small
            inactiveColour: Qt.alpha(Signal.palette.panel, 0.90)
            inactiveOnColour: Signal.palette.ink
            border.width: 1
            border.color: Signal.palette.rule
            accessibleName: qsTr("Open source page")
            stateLayer.focus: false
            stateLayer.activeFocusOnTab: card.isSelected && card.hasSafeSourceUrl
            onClicked: {
                const url = String(card.modelData?.sourceUrl ?? "");
                if (DiscoverHelpers.isSafeSourceUrl(url))
                    Quickshell.execDetached(["xdg-open", url]);
            }
        }

        StyledRect {
            visible: !card.isRemote
            width: Math.max(28, Math.max(24, favGlyph.implicitWidth + Appearance.padding.small * 2))
            height: Math.max(28, Math.max(24, favGlyph.implicitHeight + Appearance.padding.smaller * 2))
            radius: card.visualCornerRadius
            color: card.isFavorite ? Signal.palette.signalWell : Qt.alpha(Signal.palette.panel, 0.90)
            border.width: VisualTokens.borderWidth
            border.color: card.isFavorite ? Signal.palette.signal : VisualTokens.borderColor

            Accessible.role: Accessible.Button
            Accessible.name: card.isFavorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")

            Interactive {
                id: favInteractive

                radius: parent.radius
                disabled: card.isRemote
                focus: false
                color: card.isFavorite ? Signal.palette.signal : Signal.palette.ink
                activeFocusOnTab: card.isSelected && !card.isRemote

                function onClicked(): void {
                    card.favoriteToggled();
                }
            }

            Glyph {
                id: favGlyph

                anchors.centerIn: parent
                name: "heart"
                color: card.isFavorite ? Signal.palette.signal : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }
        }
    }
}
