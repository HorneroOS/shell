import qs.components
import qs.components.effects
import qs.components.images
import qs.components.motion
import qs.services
import qs.config
import qs.utils
import Hornero.Models
import Quickshell
import QtQuick

Item {
    id: root

    required property FileSystemEntry modelData
    required property PersistentProperties visibilities

    scale: Choreography.morph ? 0.92 : 1.0
    opacity: 0
    z: PathView.z ?? 0

    Component.onCompleted: {
        scale = Qt.binding(() => !Choreography.morph ? 1 : (PathView.isCurrentItem ? 1 : PathView.onPath ? 0.85 : 0.92));
        opacity = Qt.binding(() => PathView.onPath ? 1 : 0);
    }

    implicitWidth: image.width + Appearance.padding.larger * 2
    implicitHeight: image.height + label.height + Appearance.spacing.small / 2 + Appearance.padding.large + Appearance.padding.normal

    Accessible.role: Accessible.Button
    Accessible.name: Strings.wallpaperDisplayName(root.modelData.name)
    Accessible.onPressAction: {
        Wallpapers.setWallpaper(root.modelData.path);
        root.visibilities.launcher = false;
    }

    StateLayer {
        radius: Appearance.rounding.normal

        function onClicked(): void {
            Wallpapers.setWallpaper(root.modelData.path);
            root.visibilities.launcher = false;
        }
    }

    Elevation {
        anchors.fill: image
        radius: image.radius
        opacity: root.PathView.isCurrentItem ? 1 : 0
        level: 4

        Behavior on opacity {
            Anim {}
        }
    }

    StyledClippingRect {
        id: image

        anchors.horizontalCenter: parent.horizontalCenter
        y: Appearance.padding.large
        color: Signal.tPalette.panel
        radius: Appearance.rounding.normal

        implicitWidth: Config.launcher.sizes.wallpaperWidth
        implicitHeight: implicitWidth / 16 * 9

        Glyph {
            anchors.centerIn: parent
            name: "photo"
            color: Signal.tPalette.ruleStrong
            font.pointSize: Appearance.font.size.extraLarge * 2
            font.weight: Appearance.font.weight.strong
        }

        CachingImage {
            path: root.modelData.path
            smooth: !root.PathView.view.moving
            cache: true

            anchors.fill: parent
        }
    }

    StyledText {
        id: label

        anchors.top: image.bottom
        anchors.topMargin: Appearance.spacing.small / 2
        anchors.horizontalCenter: parent.horizontalCenter

        width: image.width - Appearance.padding.normal * 2
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideMiddle
        renderType: Text.QtRendering
        text: Strings.wallpaperDisplayName(root.modelData.name)
        font.pointSize: Appearance.font.size.normal
    }

    Behavior on scale {
        enabled: Choreography.morph
        MotionAnim {
            kind: "settleFast"
        }
    }

    Behavior on opacity {
        NumberAnimation {
            duration: Choreography.fadeIn
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.enter
        }
    }
}
