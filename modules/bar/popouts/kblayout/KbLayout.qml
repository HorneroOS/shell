pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import qs.utils

import "."

ColumnLayout {
    id: root

    required property Item wrapper

    spacing: Appearance.spacing.small
    width: Config.bar.sizes.kbLayoutWidth

    KbLayoutModel {
        id: kb
    }

    function refresh() {
        kb.refresh();
    }
    Component.onCompleted: kb.start()

    StyledText {
        Layout.topMargin: Appearance.padding.normal
        Layout.rightMargin: Appearance.padding.small
        text: qsTr("Keyboard Layouts")
        font.weight: Appearance.font.weight.medium
    }

    ListView {
        id: list
        model: kb.visibleModel

        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        Layout.topMargin: Appearance.spacing.small

        clip: true
        interactive: true
        implicitHeight: Math.min(contentHeight, 320)
        visible: kb.visibleModel.count > 0
        spacing: Appearance.spacing.small

        add: Transition {
            FadeAnim {
                from: 0
                to: 1
            }
            MotionAnim {
                property: "y"
                kind: "enter"
                speed: "brief"
            }
        }
        remove: Transition {
            FadeAnim {
                leaving: true
                to: 0
            }
        }
        move: Transition {
            MotionAnim {
                property: "y"
                kind: "enter"
                speed: "brief"
            }
        }
        displaced: Transition {
            MotionAnim {
                property: "y"
                kind: "enter"
                speed: "brief"
            }
        }

        delegate: Item {
            id: rowItem

            required property int layoutIndex
            required property string label

            width: list.width
            height: Math.max(24, Math.max(36, rowText.implicitHeight + Appearance.padding.small * 2))

            readonly property bool isDisabled: !Compositor.isNiri && layoutIndex > 3

            Interactive {
                id: layer
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: Math.max(24, parent.height - 4)

                radius: Appearance.rounding.small
                disabled: rowItem.isDisabled
                Accessible.role: Accessible.Button
                Accessible.name: rowItem.isDisabled ? qsTr("%1 (unavailable)").arg(rowItem.label) : rowItem.label

                function onClicked(): void {
                    if (!rowItem.isDisabled)
                        kb.switchTo(rowItem.layoutIndex);
                }
            }

            StyledText {
                id: rowText
                anchors.verticalCenter: layer.verticalCenter
                anchors.left: layer.left
                anchors.right: layer.right
                anchors.leftMargin: Appearance.padding.small
                anchors.rightMargin: Appearance.padding.small
                text: rowItem.label
                color: rowItem.isDisabled ? Signal.palette.inkMuted : Signal.palette.ink
                elide: Text.ElideRight
                opacity: 1.0
            }

            Tooltip {
                target: rowItem
                text: rowItem.isDisabled ? qsTr("This layout is beyond the four-layout limit of this compositor") : ""
            }
        }
    }

    Rectangle {
        visible: kb.activeLabel.length > 0
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        Layout.topMargin: Appearance.spacing.small

        height: 1
        color: Signal.palette.ruleStrong
    }

    RowLayout {
        id: activeRow

        visible: kb.activeLabel.length > 0
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        Layout.topMargin: Appearance.spacing.small
        spacing: Appearance.spacing.small

        opacity: 1

        Glyph {
            name: "keyboard"
            color: Signal.palette.signal
        }

        StyledText {
            Layout.fillWidth: true
            text: kb.activeLabel
            elide: Text.ElideRight
            font.weight: Appearance.font.weight.medium
            color: Signal.palette.signal
        }

        Connections {
            target: kb
            function onActiveLabelChanged() {
                if (!activeRow.visible)
                    return;
                popIn.restart();
            }
        }

        SequentialAnimation {
            id: popIn
            running: false

            FadeAnim {
                target: activeRow
                leaving: true
                to: 0.0
            }

            FadeAnim {
                target: activeRow
                to: 1.0
            }
        }
    }
}
