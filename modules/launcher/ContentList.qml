pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.components.atmosphere
import qs.components.controls
import qs.services
import qs.config
import qs.utils
import Quickshell
import QtQuick

Item {
    id: root

    required property var content
    required property PersistentProperties visibilities
    required property var panels
    required property real maxHeight
    required property StyledTextField search
    required property int padding
    required property int rounding

    function matchesAction(action: string): bool {
        const command = `${Config.launcher.actionPrefix}${action}`;
        return search.text === command || search.text.startsWith(`${command} `);
    }

    readonly property bool showThemesList: matchesAction("theme") || matchesAction("appearance")
    // Unified Wallpaper UX: `>wallpaper` routes via Providers to the single
    // flagship WallpaperGalleryWindow rather than the legacy inline ribbon.
    readonly property bool showWallpapers: false
    readonly property Item currentList: showWallpapers ? wallpaperList.item : appList.item

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom

    clip: true
    state: showWallpapers ? "wallpapers" : "apps"

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.implicitWidth: Config.launcher.sizes.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, appList.implicitHeight > 0 ? appList.implicitHeight : empty.implicitHeight)
                appList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "wallpapers"

            PropertyChanges {
                root.implicitWidth: Math.max(Config.launcher.sizes.itemWidth * 1.2, wallpaperList.implicitWidth)
                root.implicitHeight: Config.launcher.sizes.wallpaperHeight
                wallpaperList.active: true
            }
        }
    ]

    Behavior on state {
        SequentialAnimation {
            NumberAnimation {
                target: root
                property: "opacity"
                from: 1
                to: 0
                duration: Choreography.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Choreography.curves.exit
            }
            PropertyAction {}
            NumberAnimation {
                target: root
                property: "opacity"
                from: 0
                to: 1
                duration: Choreography.fadeIn
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Choreography.curves.enter
            }
        }
    }

    Loader {
        id: appList

        active: false

        anchors.fill: parent

        sourceComponent: AppList {
            search: root.search
            visibilities: root.visibilities
        }
    }

    Loader {
        id: wallpaperList

        active: false

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: WallpaperList {
            search: root.search
            visibilities: root.visibilities
            panels: root.panels
            content: root.content
        }
    }

    Row {
        id: empty

        readonly property bool shown: root.currentList?.count === 0

        opacity: shown ? 1 : 0
        visible: opacity > 0 || shown

        spacing: Appearance.spacing.normal
        padding: Appearance.padding.large

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter

        transform: Translate {
            y: empty.shown ? 0 : Choreography.effectiveTravel(4, false)

            Behavior on y {
                enabled: Choreography.travel
                MotionAnim {
                    kind: "enter"
                    speed: "brief"
                }
            }
        }

        readonly property bool plainSearch: root.state !== "wallpapers" && !root.showThemesList

        HorneroSprite {
            visible: empty.plainSearch && Atmosphere.mascot
            pixel: 3
            anchors.verticalCenter: parent.verticalCenter
        }

        Glyph {
            visible: !empty.plainSearch || !Atmosphere.mascot
            name: root.state === "wallpapers" ? "slideshow" : (root.showThemesList ? "palette" : "search")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: root.state === "wallpapers" ? qsTr("No wallpapers found") : (root.showThemesList ? qsTr("No themes found") : ((root.currentList?.fileStatus ?? "") !== "" ? root.currentList.fileStatus : Microcopy.line("launcher.empty")))
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.larger
                font.weight: Appearance.font.weight.medium
            }

            StyledText {
                text: root.state === "wallpapers" && Wallpapers.list.length === 0 ? qsTr("Try putting some wallpapers in %1").arg(Paths.shortenHome(Paths.wallsdir)) : (empty.plainSearch ? Microcopy.line("launcher.hint") : qsTr("Try searching for something else"))
                color: Signal.palette.inkMuted
                font.pointSize: Appearance.font.size.normal
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: empty.shown ? Choreography.fadeIn : Choreography.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: empty.shown ? Choreography.curves.enter : Choreography.curves.exit
            }
        }
    }

    // Result list size is size: settle (§11 table, launcher list height).
    Behavior on implicitWidth {
        enabled: root.visibilities.launcher

        MotionAnim {
            kind: "settle"
        }
    }

    Behavior on implicitHeight {
        enabled: root.visibilities.launcher

        MotionAnim {
            kind: "settle"
        }
    }
}
