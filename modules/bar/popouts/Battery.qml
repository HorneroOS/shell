pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    spacing: Appearance.spacing.normal
    width: Config.bar.sizes.batteryWidth

    // Charge ring, telemetry and time left as a gauge (see BatteryGauge.qml).
    BatteryGauge {
        visible: UPower.displayDevice.isLaptopBattery
        Layout.fillWidth: true
    }

    // Two lines that wrap inside the card: the old single "No battery
    // detected · Power profile: Balanced" line was wider than the card and
    // was cut off at its edge (shell#513).
    StyledText {
        visible: !UPower.displayDevice.isLaptopBattery
        Layout.fillWidth: true
        text: qsTr("No battery detected")
        color: Signal.palette.inkMuted
        wrapMode: Text.Wrap
    }

    StyledText {
        visible: !UPower.displayDevice.isLaptopBattery
        Layout.fillWidth: true
        text: qsTr("Power profile: %1").arg(PowerProfile.toString(PowerProfiles.profile))
        color: Signal.palette.inkMuted
        wrapMode: Text.Wrap
    }

    Loader {
        Layout.alignment: Qt.AlignHCenter
        active: PowerProfiles.degradationReason !== PerformanceDegradationReason.None
        Layout.preferredHeight: active ? (item?.implicitHeight ?? 0) : 0

        sourceComponent: StyledRect {
            implicitWidth: child.implicitWidth + Appearance.padding.normal * 2
            implicitHeight: child.implicitHeight + Appearance.padding.smaller * 2

            color: Signal.palette.alert
            radius: Appearance.rounding.small

            Column {
                id: child

                anchors.centerIn: parent

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Appearance.spacing.small

                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -font.pointSize / 10

                        name: "alert-triangle"
                        color: Signal.palette.onAlert
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Performance Degraded")
                        color: Signal.palette.onAlert
                        font.family: Appearance.font.family.mono
                        font.weight: Appearance.font.weight.medium
                    }

                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -font.pointSize / 10

                        name: "alert-triangle"
                        color: Signal.palette.onAlert
                    }
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter

                    text: qsTr("Reason: %1").arg(PerformanceDegradationReason.toString(PowerProfiles.degradationReason))
                    color: Signal.palette.onAlert
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        StyledText {
            visible: UPower.displayDevice.isLaptopBattery
            Layout.alignment: Qt.AlignHCenter
            mono: true
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            text: qsTr("Profile: %1").arg(PowerProfile.toString(PowerProfiles.profile))
        }

        StyledRect {
            id: profiles

            property string current: {
                const p = PowerProfiles.profile;
                if (p === PowerProfile.PowerSaver)
                    return saver.icon;
                if (p === PowerProfile.Performance)
                    return perf.icon;
                return balance.icon;
            }

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: saver.implicitHeight + balance.implicitHeight + perf.implicitHeight + Appearance.padding.normal * 2 + Appearance.spacing.large * 2
            implicitHeight: Math.max(saver.implicitHeight, balance.implicitHeight, perf.implicitHeight) + Appearance.padding.small * 2

            color: Signal.tPalette.panel
            radius: Appearance.rounding.small

            StyledRect {
                id: indicator

                color: Signal.palette.signal
                radius: Appearance.rounding.small
                state: profiles.current

                states: [
                    State {
                        name: saver.icon

                        Fill {
                            item: saver
                        }
                    },
                    State {
                        name: balance.icon

                        Fill {
                            item: balance
                        }
                    },
                    State {
                        name: perf.icon

                        Fill {
                            item: perf
                        }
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

            Profile {
                id: saver

                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Appearance.padding.small

                profile: PowerProfile.PowerSaver
                icon: "leaf"
                accessibleName: qsTr("Power saver profile")
            }

            Profile {
                id: balance

                anchors.centerIn: parent

                profile: PowerProfile.Balanced
                icon: "scale"
                accessibleName: qsTr("Balanced power profile")
            }

            Profile {
                id: perf

                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Appearance.padding.small

                profile: PowerProfile.Performance
                icon: "rocket"
                accessibleName: qsTr("Performance power profile")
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

    component Profile: TactileLayer {
        id: profItem

        required property string icon
        required property int profile

        implicitWidth: iconGlyph.implicitHeight + Appearance.padding.small * 2
        implicitHeight: iconGlyph.implicitHeight + Appearance.padding.small * 2
        pressed: profStateLayer.pressed
        hovered: profStateLayer.containsMouse
        activeFocusOnTab: true
        accessibleRole: Accessible.RadioButton
        Accessible.checked: PowerProfiles.profile === profItem.profile

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }
        Keys.onTabPressed: event => FocusMode.handleTab(profItem, event, false)
        Keys.onBacktabPressed: event => FocusMode.handleTab(profItem, event, true)
        Keys.onReturnPressed: event => {
            PowerProfiles.profile = profItem.profile;
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            PowerProfiles.profile = profItem.profile;
            event.accepted = true;
        }

        StateLayer {
            id: profStateLayer

            radius: Appearance.rounding.small
            color: profiles.current === profItem.icon ? Signal.palette.onSignal : Signal.palette.ink

            function onClicked(): void {
                PowerProfiles.profile = profItem.profile;
            }
        }

        Glyph {
            id: iconGlyph

            anchors.centerIn: parent

            name: profItem.icon
            font.pointSize: Appearance.font.size.large
            color: profiles.current === profItem.icon ? Signal.palette.onSignal : Signal.palette.ink
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }
}
