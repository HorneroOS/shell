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

    property bool closeArmed: false

    readonly property bool hasActions: !!Compositor.activeWindow
        && (Compositor.supports("windowFloatingToggle") || Compositor.supports("fullscreen") || Compositor.supports("windowClose"))

    implicitWidth: Compositor.activeWindow ? child.implicitWidth : 0
    implicitHeight: child.implicitHeight

    onVisibleChanged: {
        if (!visible) {
            closeArmTimer.stop();
            closeArmed = false;
        }
    }

    Connections {
        target: Compositor

        function onActiveWindowChanged(): void {
            closeArmTimer.stop();
            root.closeArmed = false;
        }
    }

    Timer {
        id: closeArmTimer

        interval: 4000
        repeat: false
        onTriggered: root.closeArmed = false
    }

    Column {
        id: child

        anchors.centerIn: parent
        width: Math.max(280, Compositor.supports("nativeWindowThumbnails") ? Config.bar.sizes.windowPreviewSize : 280, actionsRow.implicitWidth)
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
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Compositor.activeWindowAppId
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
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

        RowLayout {
            id: actionsRow

            visible: root.hasActions
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: Appearance.spacing.small

            IconTextButton {
                visible: Compositor.supports("windowFloatingToggle")
                Layout.fillWidth: true
                icon: "picture-in-picture-on"
                text: qsTr("Float")
                type: IconTextButton.Tonal
                onClicked: Compositor.toggleWindowFloating(Compositor.activeWindow)
            }

            IconTextButton {
                visible: Compositor.supports("fullscreen")
                Layout.fillWidth: true
                icon: "maximize"
                text: qsTr("Fullscreen")
                type: IconTextButton.Tonal
                onClicked: Compositor.toggleFullscreen()
            }

            IconTextButton {
                visible: Compositor.supports("windowClose")
                Layout.fillWidth: true
                icon: root.closeArmed ? "alert-triangle" : "x"
                text: root.closeArmed ? qsTr("Confirm close") : qsTr("Close")
                type: IconTextButton.Tonal
                inactiveColour: root.closeArmed ? Signal.palette.alertWell : Signal.palette.cueWell
                inactiveOnColour: root.closeArmed ? Signal.palette.onAlertWell : Signal.palette.onCueWell
                onClicked: {
                    if (!root.closeArmed) {
                        root.closeArmed = true;
                        closeArmTimer.restart();
                        return;
                    }
                    closeArmTimer.stop();
                    root.closeArmed = false;
                    Compositor.closeWindowFor(Compositor.activeWindow);
                    root.wrapper.close();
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
