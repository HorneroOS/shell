pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Anchored bar popout for Experience mode (10 · EXPERIENCE): 05 · POWER-style
// five-mode segmented pill switcher that mutates Experience.set(id, "user")
// immediately, with one-click Revert and Settings link.
Item {
    id: root

    required property Item wrapper

    readonly property var modes: [
        { id: "focus", label: qsTr("Focus"), glyph: "circle-dot" },
        { id: "everyday", label: qsTr("Everyday"), glyph: "layout-dashboard" },
        { id: "signal", label: qsTr("Signal"), glyph: "wave-sine" },
        { id: "gaming", label: qsTr("Gaming"), glyph: "device-gamepad-2" },
        { id: "studio", label: qsTr("Studio"), glyph: "wave-square" }
    ]

    implicitWidth: 360
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Appearance.spacing.normal

        // Active mode readout card
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: summaryCol.implicitHeight + Appearance.padding.normal * 2
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 1
            border.color: Experience.mode === "everyday" ? Signal.palette.rule : Signal.palette.signal

            ColumnLayout {
                id: summaryCol

                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small / 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Glyph {
                        name: Experience.glyph
                        size: Appearance.font.size.large
                        color: Experience.mode === "everyday" ? Signal.palette.ink : Signal.palette.signal
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Experience.label
                        font.weight: Appearance.font.weight.strong
                        color: Signal.palette.ink
                        wrapMode: Text.WordWrap
                    }

                    StyledRect {
                        visible: Experience.autoSwitched
                        implicitWidth: autoLabel.implicitWidth + Appearance.padding.small * 2
                        implicitHeight: autoLabel.implicitHeight + 4
                        radius: Appearance.rounding.small
                        color: Signal.palette.signalWell
                        border.width: 1
                        border.color: Signal.palette.signal

                        StyledText {
                            id: autoLabel

                            anchors.centerIn: parent
                            mono: true
                            font.pointSize: Appearance.font.size.small
                            text: qsTr("AUTO")
                            color: Signal.palette.onSignalWell
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Experience.profile.description
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.inkMuted
                    wrapMode: Text.WordWrap
                }
            }
        }

        // 05 · POWER-style sliding segmented pill switcher
        StyledRect {
            id: modesWell

            Layout.fillWidth: true
            implicitHeight: modeRow.implicitHeight + Appearance.padding.small * 2
            color: Signal.tPalette.panel
            radius: Appearance.rounding.small
            border.width: 1
            border.color: Signal.palette.rule

            StyledRect {
                id: indicator

                color: Signal.palette.signal
                radius: Appearance.rounding.small
                state: Experience.mode

                states: [
                    State {
                        name: "focus"
                        Fill { item: modeFocus }
                    },
                    State {
                        name: "everyday"
                        Fill { item: modeEveryday }
                    },
                    State {
                        name: "signal"
                        Fill { item: modeSignal }
                    },
                    State {
                        name: "gaming"
                        Fill { item: modeGaming }
                    },
                    State {
                        name: "studio"
                        Fill { item: modeStudio }
                    }
                ]

                transitions: Transition {
                    AnchorAnimation {
                        duration: Choreography.medium
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Choreography.curves.standard
                    }
                }
            }

            RowLayout {
                id: modeRow

                anchors.fill: parent
                anchors.margins: Appearance.padding.small
                spacing: Appearance.spacing.smaller / 2

                ModeCell {
                    id: modeFocus
                    modeId: "focus"
                    label: qsTr("Focus")
                    glyph: "circle-dot"
                }

                ModeCell {
                    id: modeEveryday
                    modeId: "everyday"
                    label: qsTr("Everyday")
                    glyph: "layout-dashboard"
                }

                ModeCell {
                    id: modeSignal
                    modeId: "signal"
                    label: qsTr("Signal")
                    glyph: "wave-sine"
                }

                ModeCell {
                    id: modeGaming
                    modeId: "gaming"
                    label: qsTr("Gaming")
                    glyph: "device-gamepad-2"
                }

                ModeCell {
                    id: modeStudio
                    modeId: "studio"
                    label: qsTr("Studio")
                    glyph: "wave-square"
                }
            }
        }

        // Secondary footer: 1-click Revert + Settings deep link
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            IconTextButton {
                visible: Experience.previousMode !== Experience.mode
                icon: "history"
                text: qsTr("Revert to %1").arg(Experience.profileFor(Experience.previousMode)?.label ?? Experience.previousMode)
                type: IconTextButton.Tonal
                onClicked: Experience.revert()
            }

            Item {
                Layout.fillWidth: true
            }

            IconTextButton {
                icon: "settings"
                text: qsTr("Open settings")
                type: IconTextButton.Text
                onClicked: root.wrapper.detach("experience")
            }
        }
    }

    component Fill: AnchorChanges {
        required property Item item

        target: indicator
        anchors.left: item.left
        anchors.right: item.right
        anchors.top: item.top
        anchors.bottom: item.bottom
    }

    component ModeCell: TactileLayer {
        id: cell

        required property string modeId
        required property string label
        required property string glyph

        readonly property bool selected: Experience.mode === cell.modeId

        Layout.fillWidth: true
        implicitWidth: cellCol.implicitWidth + Appearance.padding.small
        implicitHeight: Math.max(44, cellCol.implicitHeight + Appearance.padding.small * 2)
        pressed: cellState.pressed
        hovered: cellState.containsMouse
        activeFocusOnTab: true
        accessibleRole: Accessible.RadioButton
        accessibleName: cell.label
        Accessible.checked: cell.selected

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }
        Keys.onTabPressed: event => FocusMode.handleTab(cell, event, false)
        Keys.onBacktabPressed: event => FocusMode.handleTab(cell, event, true)
        Keys.onReturnPressed: event => {
            Experience.set(cell.modeId, "user");
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            Experience.set(cell.modeId, "user");
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            Experience.set(cell.modeId, "user");
            event.accepted = true;
        }

        StateLayer {
            id: cellState

            radius: Appearance.rounding.small
            color: cell.selected ? Signal.palette.onSignal : Signal.palette.ink

            function onClicked(): void {
                Experience.set(cell.modeId, "user");
            }
        }

        ColumnLayout {
            id: cellCol

            anchors.centerIn: parent
            width: Math.max(0, parent.width - Appearance.padding.small)
            spacing: Appearance.spacing.small / 2

            Glyph {
                Layout.alignment: Qt.AlignHCenter
                name: cell.glyph
                size: Appearance.font.size.normal
                color: cell.selected ? Signal.palette.onSignal : Signal.palette.ink
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: cell.label
                font.pointSize: Math.max(7, Appearance.font.size.small - 1)
                font.weight: cell.selected ? Appearance.font.weight.medium : Appearance.font.weight.regular
                fontSizeMode: Text.HorizontalFit
                minimumPointSize: 6
                color: cell.selected ? Signal.palette.onSignal : Signal.palette.inkMuted
            }
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }
}
