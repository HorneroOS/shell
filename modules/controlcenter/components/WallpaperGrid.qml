pragma ComponentBehavior: Bound

import ".."
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import Hornero.Models
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Session session
    required property var previewController

    property string wallpaperScopeDir: ""
    property bool showAllWallpapers: false
    property bool wallpaperUsesCurrentThemeFallback: false
    property bool wallpaperUsesSharedFallback: false
    signal toggleShowAllRequested()

    readonly property string scopeBasePath: wallpaperScopeDir ? `${Paths.pictures}/Wallpapers/${wallpaperScopeDir}` : ""
    readonly property string scopeUserPath: wallpaperScopeDir ? `${Paths.wallsdir}/${wallpaperScopeDir}` : ""
    readonly property string scopeDataPath: wallpaperScopeDir ? `${Paths.data}/wallpapers/${wallpaperScopeDir}` : ""
    readonly property string scopeSystemPath: wallpaperScopeDir ? `${Paths.systemWallsdir}/${wallpaperScopeDir}` : ""
    readonly property var filteredEntries: {
        let entries = Wallpapers.list;
        const filter = Wallpapers.colorFilter;
        if (filter) {
            entries = entries.filter(entry => {
                const name = (entry?.name || entry?.relativePath || "").toLowerCase();
                return name.includes(filter);
            });
        }
        return entries;
    }
    readonly property var scopedEntries: {
        const entries = filteredEntries;
        if (!wallpaperScopeDir)
            return entries;
        const pics = scopeBasePath;
        const user = scopeUserPath;
        const data = scopeDataPath;
        return entries.filter(entry => {
            const p = entry?.path ?? "";
            return p.startsWith(`${pics}/`) || p === pics
                || p.startsWith(`${user}/`) || p === user
                || p.startsWith(`${data}/`) || p === data
                || p.startsWith(`${scopeSystemPath}/`) || p === scopeSystemPath
                || p.includes(`/Wallpapers/${wallpaperScopeDir}/`)
                || p.includes(`/wallpapers/${wallpaperScopeDir}/`);
        });
    }
    readonly property var displayModel: (showAllWallpapers || !wallpaperScopeDir) ? filteredEntries : scopedEntries

    readonly property int minCellWidth: 200 + Appearance.spacing.normal

    implicitWidth: grid.implicitWidth
    implicitHeight: scopeHeader.visible ? scopeHeader.implicitHeight + grid.implicitHeight : grid.implicitHeight

    anchors.fill: parent

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            id: scopeHeader

            Layout.fillWidth: true
            visible: wallpaperScopeDir !== ""
            spacing: Appearance.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: showAllWallpapers
                    ? qsTr("All wallpapers")
                    : qsTr("Theme wallpapers: %1").arg(wallpaperScopeDir)
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
            }

            TextButton {
                text: showAllWallpapers ? qsTr("Show theme only") : qsTr("Show all")
                onClicked: root.toggleShowAllRequested()
            }
        }

        GridView {
            id: grid

            Layout.fillWidth: true
            Layout.fillHeight: true

            readonly property int columnsCount: Math.max(1, Math.floor(width / root.minCellWidth))
            property string pendingPreviewPath: ""
            property string pendingPreviewName: ""

            cellWidth: width / columnsCount
            cellHeight: 140 + Appearance.spacing.normal

            model: root.displayModel

            clip: true

            StyledText {
                anchors.centerIn: parent
                visible: grid.count === 0
                text: root.wallpaperUsesCurrentThemeFallback
                    ? qsTr("No bundled wallpapers. Using your current wallpaper for preview.")
                    : root.wallpaperScopeDir && !root.showAllWallpapers
                        ? qsTr("No wallpapers found for this theme")
                        : qsTr("No wallpapers found")
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
            }

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: grid
            }

            Timer {
                id: previewDebounce
                interval: 120
                onTriggered: {
                    if (grid.pendingPreviewPath && root.previewController.hoverPreviewEnabled !== false)
                        root.previewController.startWallpaperPreview(grid.pendingPreviewPath, grid.pendingPreviewName);
                }
            }

            delegate: Item {
                id: gridDelegate

                required property var modelData
                required property int index

                width: grid.cellWidth
                height: grid.cellHeight

                readonly property string entryPath: modelData?.path ?? ""
                readonly property bool isVideoEntry: entryPath !== "" && Images.isVideo(entryPath.toLowerCase())
                readonly property string videoPosterPath: isVideoEntry ? (Wallpapers.videoPosterMap[entryPath] ?? "") : ""
                readonly property string previewImagePath: isVideoEntry ? videoPosterPath : entryPath
                readonly property bool isCurrent: modelData && modelData.path === root.previewController.pendingWallpaperPath

                function _ensurePoster(): void {
                    if (isVideoEntry && entryPath)
                        Wallpapers.ensureVideoPoster(entryPath);
                }

                Component.onCompleted: _ensurePoster()
                onEntryPathChanged: _ensurePoster()

                Accessible.role: Accessible.Button
                Accessible.name: modelData ? (isCurrent ? qsTr("%1, current").arg(Strings.wallpaperDisplayName(modelData.name)) : Strings.wallpaperDisplayName(modelData.name)) : ""
        readonly property real itemMargin: Appearance.spacing.normal / 2
        readonly property real itemRadius: Appearance.rounding.small

        Interactive {
            anchors.fill: parent
            anchors.leftMargin: itemMargin
            anchors.rightMargin: itemMargin
            anchors.topMargin: itemMargin
            anchors.bottomMargin: itemMargin
            radius: itemRadius

            function onClicked(): void {
                root.previewController.startWallpaperPreview(modelData.path, modelData.name);
                root.previewController.stageWallpaperApply(modelData.path);
                root.previewController.commitPending();
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            hoverEnabled: true
            onEntered: {
                grid.pendingPreviewPath = modelData.path;
                grid.pendingPreviewName = modelData.name;
                previewDebounce.restart();
            }
            onExited: {
                grid.pendingPreviewPath = "";
                grid.pendingPreviewName = "";
                previewDebounce.stop();
                // Back to what is applied (Appearance's "Now using").
                if (typeof root.previewController.endPreviewFor === "function")
                    root.previewController.endPreviewFor("wallpaper");
            }
        }

        StyledClippingRect {
            id: image

            anchors.fill: parent
            anchors.leftMargin: itemMargin
            anchors.rightMargin: itemMargin
            anchors.topMargin: itemMargin
            anchors.bottomMargin: itemMargin
            color: Signal.tPalette.panel
            radius: itemRadius
            antialiasing: true
            layer.enabled: true
            layer.smooth: true

            CachingImage {
                id: cachingImage

                path: gridDelegate.previewImagePath
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                cache: true
                visible: opacity > 0
                antialiasing: true
                smooth: true
                sourceSize: Qt.size(width, height)

                opacity: status === Image.Ready ? 1 : 0

                Behavior on opacity {
                    FadeAnim {}
                }
            }

            // Fallback if CachingImage fails to load
            Image {
                id: fallbackImage

                anchors.fill: parent
                source: fallbackTimer.triggered && cachingImage.status !== Image.Ready ? gridDelegate.previewImagePath : ""
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                cache: true
                visible: opacity > 0
                antialiasing: true
                smooth: true
                sourceSize: Qt.size(width, height)

                opacity: status === Image.Ready && cachingImage.status !== Image.Ready ? 1 : 0

                Behavior on opacity {
                    FadeAnim {}
                }
            }

            Timer {
                id: fallbackTimer

                property bool triggered: false
                interval: 800
                running: gridDelegate.previewImagePath !== "" && (cachingImage.status === Image.Loading || cachingImage.status === Image.Null)
                onTriggered: triggered = true
            }

            Column {
                anchors.centerIn: parent
                visible: gridDelegate.isVideoEntry && cachingImage.status !== Image.Ready && fallbackImage.status !== Image.Ready
                spacing: Appearance.spacing.smaller

                Glyph {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "movie"
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.extraLarge
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("Video")
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }

            StyledRect {
                visible: gridDelegate.isVideoEntry
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: Appearance.padding.small
                width: videoGridGlyph.implicitWidth + Appearance.padding.small * 2
                height: videoGridGlyph.implicitHeight + Appearance.padding.smaller * 2
                radius: Appearance.rounding.small
                color: Qt.alpha(Signal.palette.panel, 0.90)
                border.width: 1
                border.color: Signal.palette.rule

                Glyph {
                    id: videoGridGlyph

                    anchors.centerIn: parent
                    name: "movie"
                    color: Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.small
                }
            }

            // Gradient overlay for filename
            Rectangle {
                id: filenameOverlay

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom

                implicitHeight: filenameText.implicitHeight + Appearance.padding.normal * 1.5
                radius: 0

                gradient: Gradient {
                    GradientStop {
                        position: 0.0
                        color: Qt.rgba(Signal.palette.base.r, Signal.palette.base.g, Signal.palette.base.b, 0)
                    }
                    GradientStop {
                        position: 0.3
                        color: Qt.rgba(Signal.palette.base.r, Signal.palette.base.g, Signal.palette.base.b, 0.7)
                    }
                    GradientStop {
                        position: 0.6
                        color: Qt.rgba(Signal.palette.base.r, Signal.palette.base.g, Signal.palette.base.b, 0.9)
                    }
                    GradientStop {
                        position: 1.0
                        color: Qt.rgba(Signal.palette.base.r, Signal.palette.base.g, Signal.palette.base.b, 0.95)
                    }
                }

                opacity: 0

                Behavior on opacity {
                    FadeAnim {}
                }

                Component.onCompleted: {
                    opacity = 1;
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: itemMargin
            anchors.rightMargin: itemMargin
            anchors.topMargin: itemMargin
            anchors.bottomMargin: itemMargin
            color: "transparent"
            radius: itemRadius + border.width
            border.width: isCurrent ? 2 : 0
            border.color: Signal.palette.signal
            antialiasing: true
            smooth: true

            Behavior on border.width {
                enabled: !Appearance.anim.reduced
                NumberAnimation {
                    duration: Choreography.brief
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.enter
                }
            }

            Glyph {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Appearance.padding.small

                visible: isCurrent
                // Same selection mark as every Appearance chooser.
                name: Config.appearance.cozyChips ? "heart" : "circle-check"
                color: Signal.palette.signal
                font.pointSize: Appearance.font.size.large
            }
        }

        StyledText {
            id: filenameText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Appearance.padding.normal + Appearance.spacing.normal / 2
            anchors.rightMargin: Appearance.padding.normal + Appearance.spacing.normal / 2
            anchors.bottomMargin: Appearance.padding.normal

            text: Strings.wallpaperDisplayName(modelData.name)
            font.pointSize: Appearance.font.size.smaller
            font.weight: Appearance.font.weight.medium
            color: isCurrent ? Signal.palette.signal : Signal.palette.ink
            elide: Text.ElideMiddle
            maximumLineCount: 1
            horizontalAlignment: Text.AlignHCenter

            opacity: 0

            Behavior on opacity {
                FadeAnim {}
            }

            Component.onCompleted: {
                opacity = 1;
            }
        }
            }
        }
    }

    Component.onDestruction: root.previewController.clearPreviewFor("wallpaper")
}
