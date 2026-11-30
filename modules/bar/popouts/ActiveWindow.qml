import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.config
import Quickshell.Widgets
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Item wrapper

    implicitWidth: Compositor.activeWindow ? child.implicitWidth : 0
    implicitHeight: child.implicitHeight

    Column {
        id: child

        anchors.centerIn: parent
        spacing: Appearance.spacing.normal

        RowLayout {
            id: detailsRow

            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Appearance.spacing.normal

            IconImage {
                id: icon

                Layout.alignment: Qt.AlignVCenter
                implicitSize: details.implicitHeight
                source: Icons.getAppIcon(Compositor.activeWindowAppId, "image-missing")
            }

            ColumnLayout {
                id: details

                spacing: 0
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: Compositor.activeWindowTitle
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Compositor.activeWindowAppId
                    color: Signal.palette.inkMuted
                    elide: Text.ElideRight
                }
            }

            Item {
                visible: Compositor.supports("nativeWindowThumbnails")
                implicitWidth: Math.max(24, expandIcon.implicitHeight + Appearance.padding.small * 2)
                implicitHeight: Math.max(24, expandIcon.implicitHeight + Appearance.padding.small * 2)

                Layout.alignment: Qt.AlignVCenter

                Interactive {
                    radius: Appearance.rounding.normal
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Window details")

                    function onClicked(): void {
                        root.wrapper.detach("winfo");
                    }
                }

                Glyph {
                    id: expandIcon

                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: font.pointSize * 0.05

                    name: "chevron-right"

                    font.pointSize: Appearance.font.size.large
                }
            }
        }

        ClippingWrapperRectangle {
            visible: Compositor.supports("nativeWindowThumbnails")
            color: "transparent"
            radius: Appearance.rounding.small

            ScreencopyView {
                id: preview

                captureSource: Compositor.activeWindowWayland
                live: visible

                constraintSize.width: Config.bar.sizes.windowPreviewSize
                constraintSize.height: Config.bar.sizes.windowPreviewSize
            }
        }
    }
}
