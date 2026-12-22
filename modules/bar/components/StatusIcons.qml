pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.services
import qs.utils
import qs.components.controls
import qs.config
import qs.modules.plugins
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    // Region tone: the plain Signal palette, or per-region ink on Cockpit Clear.
    property var tone: ClearInk.neutral

    required property ShellScreen screen
    // Bar edge, for the per-bar overflow key (shell#531).
    property string barEdge: ""

    property color colour: root.tone.ink
    readonly property alias items: iconGrid
    // Orientation of the owning bar (set by Bar.qml); defaults to the
    // primary bar for standalone use.
    property bool vertical: Config.bar.isVerticalFor(screen?.name ?? "")
    // Clear bars draw no chips: the cluster sits on the wallpaper like the
    // rest of the bar (set by Bar.qml).
    property bool clear: false

    signal popoutRequested(string name, Item anchor)

    color: clear ? "transparent" : Signal.tPalette.panel
    radius: Appearance.rounding.small

    // Island cross-axis size (Density.chip): the cell size, shrunk so the
    // island keeps its inset from the bar edge. Set by Bar.qml.
    property int cross: Density.inner

    implicitWidth: vertical ? cross : iconGrid.implicitWidth + Appearance.padding.smaller * 2
    implicitHeight: vertical ? iconGrid.implicitHeight + Appearance.padding.smaller * 2 - (Config.bar.status.showLockStatus && Compositor.supports("lockStatus") && !Compositor.capsLock && !Compositor.numLock ? iconGrid.rowSpacing : 0) : cross

    GridLayout {
        id: iconGrid

        anchors.centerIn: parent

        flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rows: root.vertical ? -1 : 1
        columns: root.vertical ? 1 : -1
        rowSpacing: Appearance.spacing.small
        columnSpacing: Appearance.spacing.small

        // Lock keys status
        WrappedLoader {
            id: lockStatusLoader

            name: "lockstatus"
            active: Config.bar.status.showLockStatus && Compositor.supports("lockStatus")

            Tooltip {
                target: lockStatusLoader
                text: lockStatusLoader.active
                    ? qsTr("Caps Lock: %1 · Num Lock: %2").arg(Compositor.capsLock ? qsTr("On") : qsTr("Off")).arg(Compositor.numLock ? qsTr("On") : qsTr("Off"))
                    : ""
            }

            sourceComponent: GridLayout {
                flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
                rows: root.vertical ? -1 : 1
                columns: root.vertical ? 1 : -1
                rowSpacing: 0
                columnSpacing: 0

                Item {
                    implicitWidth: root.vertical ? capslockIcon.implicitWidth : (Compositor.capsLock ? capslockIcon.implicitWidth : 0)
                    implicitHeight: root.vertical ? (Compositor.capsLock ? capslockIcon.implicitHeight : 0) : capslockIcon.implicitHeight

                    Glyph {
                        size: Density.iconPt
                        id: capslockIcon

                        anchors.centerIn: parent

                        scale: Choreography.spatial ? (Compositor.capsLock ? 1 : 0.5) : 1
                        opacity: Compositor.capsLock ? 1 : 0

                        name: "letter-case-upper"
                        color: root.colour

                        Behavior on opacity {
                            FadeAnim {
                                leaving: !Compositor.capsLock
                            }
                        }

                        Behavior on scale {
                            enabled: Choreography.spatial
                            MotionAnim {}
                        }
                    }

                    Behavior on implicitWidth {
                        MotionAnim {}
                    }

                    Behavior on implicitHeight {
                        MotionAnim {}
                    }
                }

                Item {
                    Layout.topMargin: root.vertical && Compositor.capsLock && Compositor.numLock ? iconGrid.rowSpacing : 0
                    Layout.leftMargin: !root.vertical && Compositor.capsLock && Compositor.numLock ? iconGrid.columnSpacing : 0

                    implicitWidth: root.vertical ? numlockIcon.implicitWidth : (Compositor.numLock ? numlockIcon.implicitWidth : 0)
                    implicitHeight: root.vertical ? (Compositor.numLock ? numlockIcon.implicitHeight : 0) : numlockIcon.implicitHeight

                    Glyph {
                        size: Density.iconPt
                        id: numlockIcon

                        anchors.centerIn: parent

                        scale: Choreography.spatial ? (Compositor.numLock ? 1 : 0.5) : 1
                        opacity: Compositor.numLock ? 1 : 0

                        name: "square-number-1"
                        color: root.colour

                        Behavior on opacity {
                            FadeAnim {
                                leaving: !Compositor.numLock
                            }
                        }

                        Behavior on scale {
                            enabled: Choreography.spatial
                            MotionAnim {}
                        }
                    }

                    Behavior on implicitWidth {
                        MotionAnim {}
                    }

                    Behavior on implicitHeight {
                        MotionAnim {}
                    }
                }
            }
        }

        // Niri exposes portal screencast sessions through its event stream.
        // Keep the indicator generic: do not reveal the captured target or
        // the application that opened the session.
        Item {
            id: screencastIndicator

            visible: Compositor.hasScreencastSession
            implicitWidth: visible ? icon.implicitWidth : 0
            implicitHeight: visible ? icon.implicitHeight : 0
            Layout.alignment: Qt.AlignCenter

            Accessible.role: Accessible.StaticText
            Accessible.name: Compositor.hasActiveScreencast
                ? qsTr("Screen capture is active")
                : qsTr("Screen capture session is paused")

            Glyph {
                size: Density.iconPt
                id: icon

                anchors.centerIn: parent
                name: "video"
                color: Compositor.hasActiveScreencast
                    ? root.tone.alert
                    : root.tone.inkMuted
                Accessible.ignored: true
            }

            Tooltip {
                target: screencastIndicator
                text: Compositor.hasActiveScreencast
                    ? qsTr("A screen capture is active")
                    : qsTr("A screen capture session is paused")
            }
        }

        // Audio icon
        PopoutTrigger {
            name: "audio"
            audioTab: 0
            accessibleLabel: qsTr("Volume controls")
            tooltipText: Audio.muted ? qsTr("Audio: Muted") : qsTr("Audio: %1%").arg(Math.round(Audio.volume * 100))
            active: Config.bar.status.showAudio

            sourceComponent: Glyph {
                size: Density.iconPt
                animate: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                name: Icons.getVolumeIcon(Audio.volume, Audio.muted)
                color: root.colour
            }
        }

        // Microphone icon
        PopoutTrigger {
            name: "audio"
            audioTab: 1
            accessibleLabel: qsTr("Microphone controls")
            tooltipText: Audio.sourceMuted ? qsTr("Microphone: Muted") : qsTr("Microphone: %1%").arg(Math.round(Audio.sourceVolume * 100))
            active: Config.bar.status.showMicrophone

            sourceComponent: Glyph {
                size: Density.iconPt
                animate: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                name: Icons.getMicVolumeIcon(Audio.sourceVolume, Audio.sourceMuted)
                color: root.colour
            }
        }

        // Keyboard layout icon
        PopoutTrigger {
            name: "kblayout"
            accessibleLabel: qsTr("Keyboard layout controls")
            tooltipText: qsTr("Keyboard layout: %1").arg(Compositor.keyboardLayoutName || Compositor.keyboardLayoutShort)
            active: Config.bar.status.showKbLayout && Compositor.supports("keyboardLayoutSwitch")

            sourceComponent: Item {
                implicitWidth: kbLabel.implicitWidth
                implicitHeight: Math.max(Density.iconPx, kbLabel.implicitHeight)

                BarText {
                    id: kbLabel

                    anchors.centerIn: parent
                    verticalAlignment: Text.AlignVCenter
                    role: "label"
                    animate: true
                    text: Density.clean ? Compositor.keyboardLayoutShort.toLowerCase() : Compositor.keyboardLayoutShort
                    color: root.colour
                }
            }
        }

        // Network icon
        PopoutTrigger {
            name: "network"
            accessibleLabel: qsTr("Network controls")
            tooltipText: Network.active ? qsTr("Wi-Fi: %1").arg(Network.active.ssid || qsTr("Connected")) : qsTr("Wi-Fi: Disconnected")
            active: Config.bar.status.showNetwork && (!Network.activeEthernet || Config.bar.status.showWifi)

            sourceComponent: Glyph {
                size: Density.iconPt
                animate: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                name: Network.active ? Icons.getNetworkIcon(Network.active.strength ?? 0) : "wifi-off"
                color: root.colour
            }
        }

        // Ethernet icon
        PopoutTrigger {
            name: "ethernet"
            accessibleLabel: qsTr("Ethernet controls")
            tooltipText: qsTr("Ethernet: Connected")
            active: Config.bar.status.showNetwork && Network.activeEthernet

            sourceComponent: Glyph {
                size: Density.iconPt
                animate: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                name: "plug-connected"
                color: root.colour
            }
        }

        // Bluetooth section
        PopoutTrigger {
            Layout.preferredHeight: root.vertical ? implicitHeight : -1
            Layout.preferredWidth: root.vertical ? -1 : implicitWidth

            name: "bluetooth"
            accessibleLabel: qsTr("Bluetooth controls")
            tooltipText: {
                if (!Bluetooth.defaultAdapter?.enabled)
                    return qsTr("Bluetooth: Off");
                const connected = Bluetooth.devices.values.filter(d => d.connected).length;
                return connected > 0 ? qsTr("Bluetooth: %1 connected").arg(connected) : qsTr("Bluetooth: On");
            }
            active: Config.bar.status.showBluetooth

            sourceComponent: Item {
                implicitWidth: btGrid.implicitWidth
                implicitHeight: btGrid.implicitHeight

                GridLayout {
                    id: btGrid

                    anchors.centerIn: parent
                    flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
                    rows: root.vertical ? -1 : 1
                    columns: root.vertical ? 1 : -1
                    rowSpacing: Appearance.spacing.smaller / 2
                    columnSpacing: Appearance.spacing.smaller / 2

                    // Bluetooth icon
                    Glyph {
                        size: Density.iconPt
                        animate: true
                        name: {
                            if (!Bluetooth.defaultAdapter?.enabled)
                                return "bluetooth-off";
                            if (Bluetooth.devices.values.some(d => d.connected))
                                return "bluetooth-connected";
                            return "bluetooth";
                        }
                        color: root.colour
                    }

                    // Connected bluetooth devices
                    Repeater {
                        model: ScriptModel {
                            values: Bluetooth.devices.values.filter(d => d.state !== BluetoothDeviceState.Disconnected)
                        }

                        Glyph {
                            size: Density.iconPt
                            id: device

                            required property BluetoothDevice modelData

                            animate: true
                            name: Icons.getBluetoothIcon(modelData?.icon)
                            color: root.colour

                            SequentialAnimation on opacity {
                                running: root.visible && visible && Choreography.animated && !Choreography.reducedMotion && device.modelData?.state !== BluetoothDeviceState.Connected
                                alwaysRunToEnd: true
                                loops: Animation.Infinite

                                NumberAnimation {
                                    from: 1
                                    to: 0
                                    duration: Choreography.fade
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Choreography.curves.exit
                                }
                                NumberAnimation {
                                    from: 0
                                    to: 1
                                    duration: Choreography.fadeIn
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: Choreography.curves.enter
                                }
                            }
                        }
                    }
                }
            }

            Behavior on Layout.preferredHeight {
                MotionAnim {}
            }
        }

        // Battery icon
        PopoutTrigger {
            name: "battery"
            accessibleLabel: qsTr("Power controls")
            tooltipText: UPower.displayDevice.isLaptopBattery
                ? qsTr("Battery: %1%").arg(Math.round(UPower.displayDevice.percentage * 100))
                : qsTr("Power profile")
            active: Config.bar.status.showBattery

            sourceComponent: Glyph {
                size: Density.iconPt
                animate: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                name: {
                    if (!UPower.displayDevice.isLaptopBattery) {
                        if (PowerProfiles.profile === PowerProfile.PowerSaver)
                            return "leaf";
                        if (PowerProfiles.profile === PowerProfile.Performance)
                            return "rocket";
                        return "scale";
                    }

                    const perc = UPower.displayDevice.percentage;
                    const charging = [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(UPower.displayDevice.state);
                    if (perc === 1)
                        return charging ? "battery-charging" : "battery-4";
                    if (charging)
                        return "battery-charging";
                    return perc > 0.75 ? "battery-4" : perc > 0.5 ? "battery-3" : perc > 0.25 ? "battery-2" : perc > 0.1 ? "battery-1" : "battery";
                }
                color: !UPower.onBattery || UPower.displayDevice.percentage > 0.2 ? root.colour : root.tone.alert
            }
        }

        // Extension indicators that join this island (shell#439): same
        // icon colour and size as the native items around them.
        PluginBarWidgets {
            vertical: root.vertical
            section: "status"
            iconColour: root.colour
            textColour: root.colour
            iconSize: Density.iconPt
            textSize: Density.textPt
            microSize: Density.microPt
            textFamily: Density.dataFamily
            textWeight: Density.textWeight
            thickness: Density.inner
            screenName: root.screen?.name ?? ""
            barEdge: root.barEdge
        }
    }

    component WrappedLoader: Loader {
        required property string name

        Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
        visible: active
    }

    // Keep the bar's pointer-driven hit test as the single hover owner while
    // exposing these same popouts to keyboard and assistive technology.
    component PopoutTrigger: Item {
        id: trigger

        required property string name
        required property string accessibleLabel
        property int audioTab: 0
        property bool active: true
        property Component sourceComponent: null
        property string tooltipText: ""
        readonly property alias item: loader.item

        Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
        visible: active
        implicitWidth: Math.max(24, loader.implicitWidth)
        implicitHeight: Math.max(24, loader.implicitHeight)
        focus: active
        activeFocusOnTab: active
        Accessible.role: Accessible.Button
        Accessible.name: accessibleLabel

        Loader {
            id: loader

            anchors.centerIn: parent
            active: trigger.active
            sourceComponent: trigger.sourceComponent
        }

        Tooltip {
            target: trigger
            text: trigger.active ? trigger.tooltipText : ""
        }

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }

        Keys.onReturnPressed: event => {
            root.popoutRequested(name, this);
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            root.popoutRequested(name, this);
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            root.popoutRequested(name, this);
            event.accepted = true;
        }

        FocusRing {
            radius: Appearance.rounding.small
        }
    }
}
