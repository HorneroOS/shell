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
    readonly property string entryPath: modelData?.path ?? ""
    readonly property string entryName: modelData?.name ?? modelData?.title ?? ""
    readonly property bool isVideoEntry: !isRemote && Images.isVideo(entryPath)
    readonly property string thumbSource: {
        if (isRemote)
            return modelData?.thumbUrl || modelData?.url || "";
        if (!entryPath || isVideoEntry)
            return "";
        return entryPath.startsWith("file://") ? entryPath : `file://${entryPath}`;
    }
    readonly property bool useParallelogramShader: card.carouselMode && Choreography.morph
    readonly property real skewFactor: 0.20

    signal activated(real originX, real originY)
    signal selectedRequested()
    signal favoriteToggled()

    width: cardWidth
    height: cardHeight
    z: isSelected ? 3 : 1
    scale: carouselMode ? (isSelected ? 1.0 : 0.76) : (hoverHandler.hovered ? 1.02 : 1.0)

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
        y: card.carouselMode && Choreography.spatial
            ? Math.max(-22, Math.min(22, card.distanceFromFocus * -11))
            : 0
    }

    ClippingRectangle {
        id: mediaFrame

        width: card.cardWidth
        height: card.cardHeight
        color: Signal.palette.panel
        radius: Appearance.rounding.small
        border.width: card.useParallelogramShader ? 0 : (card.isSelected ? 2 : 1)
        border.color: card.isSelected ? Signal.palette.signal : (card.isCurrent ? Signal.palette.cue : Signal.palette.rule)

        // Fixed-size inner Image: width/height/sourceSize never animate during scroll,
        // preventing full-res decoding and SHA-256 disk churn.
        Image {
            id: thumb

            width: card.cardWidth
            height: card.cardHeight
            source: card.thumbSource
            sourceSize: Qt.size(480, 270)
            asynchronous: true
            cache: true
            fillMode: Image.PreserveAspectCrop
            smooth: true
            opacity: status === Image.Ready ? 1 : 0

            Behavior on opacity {
                FadeAnim {}
            }
        }

        // Video or loading fallback inside the card frame.
        Item {
            anchors.fill: parent
            visible: card.isVideoEntry || thumb.status !== Image.Ready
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

        // Flat-mode dim for non-selected carousel neighbors when morph is off.
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Signal.palette.scrim, 0.28)
            visible: !card.useParallelogramShader && card.carouselMode && !card.isSelected
        }

        // Bottom metadata bar (title + resolution / attribution).
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: metaCol.implicitHeight + Appearance.padding.normal * 1.4

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: "transparent"
                }
                GradientStop {
                    position: 0.45
                    color: Qt.alpha(Signal.palette.ground, 0.72)
                }
                GradientStop {
                    position: 1.0
                    color: Qt.alpha(Signal.palette.ground, 0.92)
                }
            }

            Column {
                id: metaCol

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: card.useParallelogramShader ? Appearance.padding.large * 2 : Appearance.padding.normal
                anchors.rightMargin: card.useParallelogramShader ? Appearance.padding.large : Appearance.padding.normal
                anchors.bottomMargin: Appearance.padding.small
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
                    visible: subtitleText.text.length > 0

                    StyledText {
                        id: subtitleText

                        Layout.fillWidth: true
                        text: {
                            if (card.isRemote) {
                                const bits = [];
                                if (card.modelData?.author)
                                    bits.push(card.modelData.author);
                                if (card.modelData?.license)
                                    bits.push(card.modelData.license);
                                if (card.modelData?.width && card.modelData?.height)
                                    bits.push(`${card.modelData.width}×${card.modelData.height}`);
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
                }
            }
        }
    }

    // Single-pass SDF parallelogram mask when carousel + Choreography.morph are active.
    Loader {
        id: shaderLoader

        active: card.useParallelogramShader
        anchors.fill: mediaFrame

        sourceComponent: ShaderEffect {
            id: parallelogramFx

            property var source: ShaderEffectSource {
                sourceItem: mediaFrame
                hideSource: true
                live: true
                smooth: true
            }
            property color borderColor: card.isSelected
                ? Signal.palette.signal
                : (card.isCurrent ? Signal.palette.cue : Qt.alpha(Signal.palette.ruleStrong, 0.78))
            property size size: Qt.size(mediaFrame.width, mediaFrame.height)
            property real skew: card.skewFactor
            property real cornerRadius: Appearance.rounding.small
            property real borderWidth: card.isSelected ? 2.0 : 1.0
            property real dimAmount: card.isSelected ? 0.0 : 0.28

            fragmentShader: Qt.resolvedUrl(`${Quickshell.shellDir}/assets/shaders/parallelogrammask.frag.qsb`)
        }
    }

    HoverHandler {
        id: hoverHandler
    }

    MouseArea {
        id: cardMouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: card.Accessible.name

        onClicked: mouse => {
            const pt = card.mapToItem(null, mouse.x, mouse.y);
            card.activated(pt.x, pt.y);
        }
    }

    // Top-right corner badges: current indicator, remote download, favorite heart.
    Row {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Appearance.padding.small
        anchors.rightMargin: card.useParallelogramShader ? Appearance.padding.large * 1.4 : Appearance.padding.small
        spacing: Appearance.spacing.smaller
        z: 4

        StyledRect {
            visible: card.isCurrent
            width: currentGlyph.implicitWidth + Appearance.padding.small * 2
            height: currentGlyph.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.small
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
            width: dlGlyph.implicitWidth + Appearance.padding.small * 2
            height: dlGlyph.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.small
            color: card.isDownloading ? Signal.palette.cueWell : Qt.alpha(Signal.palette.panel, 0.9)
            border.width: 1
            border.color: card.isDownloading ? Signal.palette.cue : Signal.palette.rule

            Glyph {
                id: dlGlyph

                anchors.centerIn: parent
                name: card.isDownloading ? "refresh" : "download"
                color: card.isDownloading ? Signal.palette.onCueWell : Signal.palette.ink
                font.pointSize: Appearance.font.size.small
            }
        }

        StyledRect {
            visible: !card.isRemote
            width: favGlyph.implicitWidth + Appearance.padding.small * 2
            height: favGlyph.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.small
            color: card.isFavorite ? Signal.palette.signalWell : Qt.alpha(Signal.palette.panel, 0.85)
            border.width: 1
            border.color: card.isFavorite ? Signal.palette.signal : Signal.palette.rule

            Glyph {
                id: favGlyph

                anchors.centerIn: parent
                name: "heart"
                color: card.isFavorite ? Signal.palette.signal : Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.small
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: card.isFavorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                onClicked: mouse => {
                    mouse.accepted = true;
                    card.favoriteToggled();
                }
            }
        }
    }
}
