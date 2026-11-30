pragma ComponentBehavior: Bound

import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Notifs.Notif notif

    Layout.fillWidth: true
    implicitHeight: flickable.contentHeight

    layer.enabled: true
    layer.smooth: true
    layer.effect: OpacityMask {
        maskSource: gradientMask
    }

    Item {
        id: gradientMask

        anchors.fill: parent
        layer.enabled: true
        visible: false

        Rectangle {
            anchors.fill: parent

            gradient: Gradient {
                orientation: Gradient.Horizontal

                GradientStop {
                    position: 0
                    color: Qt.rgba(0, 0, 0, 0)
                }
                GradientStop {
                    position: 0.1
                    color: Qt.rgba(0, 0, 0, 1)
                }
                GradientStop {
                    position: 0.9
                    color: Qt.rgba(0, 0, 0, 1)
                }
                GradientStop {
                    position: 1
                    color: Qt.rgba(0, 0, 0, 0)
                }
            }
        }

        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left

            implicitWidth: parent.width / 2
            opacity: flickable.contentX > 0 ? 0 : 1

            Behavior on opacity {
                FadeAnim {
                    leaving: flickable.contentX > 0
                }
            }
        }

        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right

            implicitWidth: parent.width / 2
            opacity: flickable.contentX < flickable.contentWidth - parent.width ? 0 : 1

            Behavior on opacity {
                FadeAnim {
                    leaving: flickable.contentX < flickable.contentWidth - parent.width
                }
            }
        }
    }

    StyledFlickable {
        id: flickable

        anchors.fill: parent
        contentWidth: Math.max(width, actionList.implicitWidth)
        contentHeight: actionList.implicitHeight

        RowLayout {
            id: actionList

            anchors.fill: parent
            spacing: Appearance.spacing.small

            Repeater {
                model: [
                    {
                        isClose: true
                    },
                    ...root.notif.actions,
                    {
                        isCopy: true
                    }
                ]

                StyledRect {
                    id: action

                    required property var modelData
                    readonly property string actionLabel: {
                        if (action.modelData.isClose)
                            return qsTr("Close notification");
                        if (action.modelData.isCopy)
                            return qsTr("Copy notification body");
                        return action.modelData.text || action.modelData.identifier || qsTr("Action");
                    }

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    implicitWidth: Math.max(24, actionInner.implicitWidth + Appearance.padding.normal * 2)
                    implicitHeight: Math.max(24, actionInner.implicitHeight + Appearance.padding.small * 2)

                    Accessible.role: Accessible.Button
                    Accessible.name: action.actionLabel

                    // Fixed square cell in every state: no width or radius
                    // morph on press.
                    radius: Appearance.rounding.small
                    color: Signal.palette.lifted
                    border.width: 1
                    border.color: Signal.palette.rule

                    Timer {
                        id: copyTimer

                        interval: 3000
                        onTriggered: {
                            if (actionInner.item)
                                actionInner.item.name = "copy";
                        }
                    }

                    Interactive {
                        id: actionStateLayer

                        radius: Appearance.rounding.small
                        Accessible.role: Accessible.Button
                        Accessible.name: action.actionLabel

                        onClicked: {
                            if (action.modelData.isClose) {
                                root.notif.close();
                            } else if (action.modelData.isCopy) {
                                Quickshell.clipboardText = root.notif.body;
                                if (actionInner.item)
                                    actionInner.item.name = "check";
                                copyTimer.start();
                            } else if (action.modelData.invoke) {
                                action.modelData.invoke();
                            } else if (!root.notif.resident) {
                                root.notif.close();
                            }
                        }
                    }

                    Loader {
                        id: actionInner

                        anchors.centerIn: parent
                        sourceComponent: action.modelData.isClose || action.modelData.isCopy ? iconBtn : root.notif.hasActionIcons ? iconComp : textComp
                    }

                    Component {
                        id: iconBtn

                        Glyph {
                            animate: action.modelData.isCopy ?? false
                            name: action.modelData.isCopy ? "copy" : "x"
                            color: Signal.palette.ink
                        }
                    }

                    Component {
                        id: iconComp

                        IconImage {
                            source: Quickshell.iconPath(action.modelData.identifier)
                        }
                    }

                    Component {
                        id: textComp

                        StyledText {
                            text: action.modelData.text
                            color: Signal.palette.ink
                        }
                    }
                }
            }
        }
    }
}
