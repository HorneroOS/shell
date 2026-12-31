pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import Hornero
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    property var props: null
    property bool compact: false
    property int _localMinutes: 0
    property int _localRemaining: 0

    readonly property int durationMinutes: root.props ? root.props.caffeineMinutes : root._localMinutes
    readonly property int remainingSeconds: root.props ? root.props.caffeineRemaining : root._localRemaining
    readonly property bool isTimed: IdleInhibitor.enabled && durationMinutes > 0 && remainingSeconds > 0

    function _setCaffeine(mins: int, secs: int): void {
        if (root.props) {
            root.props.caffeineMinutes = mins;
            root.props.caffeineRemaining = secs;
        } else {
            root._localMinutes = mins;
            root._localRemaining = secs;
        }
    }

    function selectDuration(mins: int): void {
        if (mins <= 0) {
            root._setCaffeine(0, 0);
            IdleInhibitor.enabled = true;
        } else {
            root._setCaffeine(mins, mins * 60);
            IdleInhibitor.enabled = true;
        }
    }

    function formatRemaining(totalSec: int): string {
        const s = Math.max(0, totalSec);
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const rem = s % 60;
        if (h > 0)
            return `${h}:${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
        return `${String(m).padStart(2, "0")}:${String(rem).padStart(2, "0")}`;
    }

    Layout.fillWidth: true
    implicitHeight: layout.implicitHeight + (IdleInhibitor.enabled ? activeChip.implicitHeight + activeChip.anchors.topMargin : 0) + (root.compact ? Appearance.padding.normal : Appearance.padding.large) * 2

    radius: Appearance.rounding.small
    color: Signal.palette.panel
    border.width: 1
    border.color: Signal.palette.rule
    clip: true

    // Fallback timer only when instantiated standalone without Wrapper.props.
    // Runs ONLY while timed caffeine is active (0% idle CPU otherwise).
    Timer {
        interval: 1000
        repeat: true
        running: !root.props && IdleInhibitor.enabled && root._localMinutes > 0 && root._localRemaining > 0
        onTriggered: {
            if (root._localRemaining > 1) {
                root._localRemaining -= 1;
            } else {
                root._localRemaining = 0;
                root._localMinutes = 0;
                IdleInhibitor.enabled = false;
                Toaster.toast(qsTr("Keep awake ended"), qsTr("Timed caffeine expired; normal power management restored."), "coffee", Toast.Info);
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.compact ? Appearance.padding.normal : Appearance.padding.large
        spacing: root.compact ? Appearance.spacing.smaller : Appearance.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            StyledRect {
                implicitWidth: implicitHeight
                implicitHeight: icon.implicitHeight + Appearance.padding.smaller * 2

                radius: Appearance.rounding.small
                color: IdleInhibitor.enabled ? Signal.palette.signalWell : Signal.palette.sunken
                border.width: 1
                border.color: IdleInhibitor.enabled ? Signal.palette.signal : Signal.palette.rule

                Glyph {
                    id: icon

                    anchors.centerIn: parent
                    name: "coffee"
                    color: IdleInhibitor.enabled ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                    font.pointSize: Appearance.font.size.large
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Keep awake")
                    font.pointSize: Appearance.font.size.normal
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.isTimed
                        ? qsTr("Timed · %1 left").arg(root.formatRemaining(root.remainingSeconds))
                        : IdleInhibitor.enabled ? qsTr("Preventing sleep mode") : qsTr("Normal power management")
                    color: Signal.palette.inkMuted
                    tabular: true
                    font.pointSize: Appearance.font.size.small
                    elide: Text.ElideRight
                }
            }

            StyledSwitch {
                Accessible.name: qsTr("Keep awake")
                checked: IdleInhibitor.enabled
                onToggled: {
                    IdleInhibitor.setKeepAwake(checked, true);
                    if (!checked)
                        root._setCaffeine(0, 0);
                }
            }
        }

        // Timed Caffeine duration chips (∞, 30m, 1h, 2h)
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small / 2

            Repeater {
                model: [
                    { mins: 0, label: "\u221e", name: qsTr("Keep awake indefinitely") },
                    { mins: 30, label: qsTr("30m"), name: qsTr("Keep awake for 30 minutes") },
                    { mins: 60, label: qsTr("1h"), name: qsTr("Keep awake for 1 hour") },
                    { mins: 120, label: qsTr("2h"), name: qsTr("Keep awake for 2 hours") }
                ]

                delegate: TextButton {
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: Math.max(24, label.implicitHeight + verticalPadding * 2)
                    type: TextButton.Tonal
                    toggle: true
                    checked: IdleInhibitor.enabled && root.durationMinutes === modelData.mins
                    text: modelData.label
                    Accessible.name: modelData.name
                    horizontalPadding: Appearance.padding.small
                    verticalPadding: Appearance.padding.smaller / 2
                    font.family: Appearance.font.family.mono
                    font.pointSize: Appearance.font.size.small
                    onClicked: root.selectDuration(modelData.mins)
                }
            }
        }
    }

    Loader {
        id: activeChip

        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.topMargin: Appearance.spacing.larger
        anchors.bottomMargin: IdleInhibitor.enabled ? Appearance.padding.large : -implicitHeight
        anchors.leftMargin: Appearance.padding.large

        opacity: IdleInhibitor.enabled ? 1 : 0
        scale: (IdleInhibitor.enabled || !Choreography.morph) ? 1 : 0.5

        Component.onCompleted: active = Qt.binding(() => opacity > 0)

        sourceComponent: StyledRect {
            implicitWidth: activeText.implicitWidth + Appearance.padding.normal * 2
            implicitHeight: activeText.implicitHeight + Appearance.padding.small * 2

            radius: Appearance.rounding.small
            color: Signal.palette.signal

            StyledText {
                id: activeText

                anchors.centerIn: parent
                text: root.isTimed
                    ? qsTr("Ends in %1").arg(root.formatRemaining(root.remainingSeconds))
                    : qsTr("Active since %1").arg(Qt.formatTime(IdleInhibitor.enabledSince, Config.services.useTwelveHourClock ? "hh:mm a" : "hh:mm"))
                color: Signal.palette.onSignal
                tabular: true
                font.pointSize: Math.round(Appearance.font.size.small * 0.9)
            }
        }

        Behavior on anchors.bottomMargin {
            enabled: Choreography.animated
            MotionAnim {
                kind: "settle"
            }
        }

        Behavior on opacity {
            FadeAnim {}
        }

        Behavior on scale {
            enabled: Choreography.morph
            MotionAnim {
                kind: "standard"
            }
        }
    }

    Behavior on implicitHeight {
        enabled: Choreography.animated
        MotionAnim {
            kind: "settle"
        }
    }
}
