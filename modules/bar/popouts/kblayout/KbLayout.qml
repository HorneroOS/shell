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

    StyledRect {
        id: activeRow

        visible: kb.activeLabel.length > 0
        Layout.fillWidth: true
        Layout.rightMargin: Appearance.padding.small
        implicitHeight: Math.max(24, activeRowLayout.implicitHeight + Appearance.padding.small * 2)
        radius: Appearance.rounding.small
        color: Signal.palette.signalWell
        border.width: 1
        border.color: Signal.palette.signal
        opacity: 1

        RowLayout {
            id: activeRowLayout

            anchors.fill: parent
            anchors.margins: Appearance.padding.small
            spacing: Appearance.spacing.small

            Glyph {
                name: "keyboard"
                color: Signal.palette.onSignalWell
            }

            StyledText {
                Layout.fillWidth: true
                text: kb.activeLabel
                wrapMode: Text.WordWrap
                font.weight: Appearance.font.weight.medium
                color: Signal.palette.onSignalWell
            }

            StyledText {
                mono: true
                font.pointSize: Appearance.font.size.small
                text: qsTr("ACTIVE")
                color: Signal.palette.onSignalWell
            }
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

        delegate: StyledRect {
            id: rowItem

            required property int layoutIndex
            required property string label

            width: list.width
            height: Math.max(24, Math.max(36, rowText.implicitHeight + Appearance.padding.small * 2))
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Signal.palette.rule

            readonly property bool isDisabled: !Compositor.isNiri && layoutIndex > 3

            Interactive {
                id: layer
                anchors.fill: parent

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
                wrapMode: Text.WordWrap
                opacity: 1.0
            }

            Tooltip {
                target: rowItem
                text: rowItem.isDisabled ? qsTr("This layout is beyond the four-layout limit of this compositor") : ""
            }
        }
    }
}
