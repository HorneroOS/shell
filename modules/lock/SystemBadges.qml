pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import qs.utils
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

// Privacy-safe glanceable status badges for the lock screen.
// Gated on Config.lock.showSystemBadges; never reveals SSID names or notification text.
Flow {
    id: root

    readonly property bool hasBattery: Boolean(UPower.displayDevice && UPower.displayDevice.isPresent && UPower.displayDevice.isLaptopBattery)
    readonly property real batteryPct: hasBattery ? Math.round(UPower.displayDevice.percentage * 100) : 0
    readonly property bool batteryCharging: hasBattery && [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(UPower.displayDevice.state)
    readonly property bool hasNetwork: Boolean(Network.active || Network.activeEthernet)
    readonly property bool capsOn: Compositor.supports("lockStatus") && Compositor.capsLock
    readonly property bool anyVisible: root.hasBattery || root.capsOn || Config.lock.hideNotifs || true

    visible: Config.lock.showSystemBadges && anyVisible
    spacing: Appearance.spacing.small

    component BadgePill: StyledRect {
        id: pill

        property string iconName: ""
        property string labelText: ""
        property color accentColor: Signal.palette.ink
        property color borderTint: Signal.palette.rule

        implicitWidth: pillRow.implicitWidth + Appearance.padding.normal * 2
        implicitHeight: pillRow.implicitHeight + Appearance.padding.smaller * 2
        radius: Appearance.rounding.full
        color: Qt.alpha(Signal.palette.panel, 0.92)
        border.width: 1
        border.color: pill.borderTint

        RowLayout {
            id: pillRow

            anchors.centerIn: parent
            spacing: Appearance.spacing.smaller

            Glyph {
                name: pill.iconName
                color: pill.accentColor
                font.pointSize: Appearance.font.size.small
            }

            StyledText {
                text: pill.labelText
                color: Signal.palette.ink
                mono: true
                font.pointSize: Appearance.font.size.smaller
            }
        }
    }

    BadgePill {
        visible: root.capsOn
        iconName: "letter-case-upper"
        labelText: qsTr("CAPS")
        accentColor: Signal.palette.alert
        borderTint: Signal.palette.alert
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Caps Lock is on")
    }

    BadgePill {
        visible: root.hasBattery
        iconName: {
            if (root.batteryCharging)
                return "battery-charging";
            const p = root.batteryPct;
            return p > 75 ? "battery-4" : p > 50 ? "battery-3" : p > 25 ? "battery-2" : p > 10 ? "battery-1" : "battery";
        }
        labelText: `${root.batteryPct}%`
        accentColor: (!root.batteryCharging && root.batteryPct <= 20) ? Signal.palette.alert : Signal.palette.signal
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Battery %1%").arg(root.batteryPct)
    }

    BadgePill {
        iconName: Network.activeEthernet ? "network" : (Network.active ? Icons.getNetworkIcon(Network.active.strength ?? 0) : "wifi-off")
        labelText: root.hasNetwork ? qsTr("Online") : qsTr("Offline")
        accentColor: root.hasNetwork ? Signal.palette.signal : Signal.palette.inkMuted
        Accessible.role: Accessible.StaticText
        Accessible.name: root.hasNetwork ? qsTr("Network connected") : qsTr("Network offline")
    }

    BadgePill {
        visible: Config.lock.hideNotifs
        iconName: "shield-lock"
        labelText: qsTr("Private")
        accentColor: Signal.palette.inkMuted
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Notifications hidden while locked")
    }
}
