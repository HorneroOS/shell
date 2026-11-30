pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import qs.utils
import Quickshell.Bluetooth
import QtQuick
import QtQuick.Layouts

StyledFlickable {
    id: root

    required property Session session
    readonly property BluetoothDevice device: session.bt.active
    readonly property string audioProfileLabel: {
        const addr = (device?.address ?? "").replace(/:/g, "_").toUpperCase();
        if (!addr || !device?.connected)
            return qsTr("Unavailable");
        let hasSink = false;
        let hasSource = false;
        for (let i = 0; i < Audio.sinks.length; i++) {
            const name = String(Audio.sinks[i]?.name ?? "").toUpperCase();
            if (name.indexOf(addr) >= 0)
                hasSink = true;
        }
        for (let i = 0; i < Audio.sources.length; i++) {
            const name = String(Audio.sources[i]?.name ?? "").toUpperCase();
            if (name.indexOf(addr) >= 0)
                hasSource = true;
        }
        if (hasSink && hasSource)
            return qsTr("A2DP + HFP/HSP");
        if (hasSink)
            return qsTr("A2DP (Playback)");
        if (hasSource)
            return qsTr("HFP/HSP (Call)");
        return qsTr("Unavailable");
    }

    flickableDirection: Flickable.VerticalFlick
    contentHeight: detailsWrapper.height

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    Item {
        id: detailsWrapper

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        implicitHeight: details.implicitHeight
        height: implicitHeight

        DeviceDetails {
            id: details

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top

            session: root.session
            device: root.device

            headerComponent: Component {
                SettingsHeader {
                    icon: Icons.getBluetoothIcon(root.device?.icon ?? "")
                    title: root.device?.name ?? ""
                }
            }

            sections: [
                Component {
                    ColumnLayout {
                        spacing: Appearance.spacing.normal

                        Eyebrow {
                            Layout.topMargin: Appearance.spacing.large
                            label: qsTr("Connection status")
                            color: Signal.palette.ink
                        }

                        StyledText {
                            text: qsTr("Connection settings for this device")
                            color: Signal.palette.inkMuted
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.session.bt.lastError !== ""
                            wrapMode: Text.WordWrap
                            text: root.session.bt.lastError
                            color: Signal.palette.alert
                        }

                        StyledRect {
                            Layout.fillWidth: true
                            implicitHeight: deviceStatus.implicitHeight + Appearance.padding.large * 2

                            radius: Appearance.rounding.small
                            color: "transparent"
                            border.width: 1
                            border.color: Signal.palette.rule

                            ColumnLayout {
                                id: deviceStatus

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Appearance.padding.large

                                spacing: Appearance.spacing.larger

                                Toggle {
                                    label: qsTr("Connected")
                                    checked: root.device?.connected ?? false
                                    toggle.onToggled: checked ? root.session.bt.connectDevice(root.device) : root.session.bt.disconnectDevice(root.device)
                                }

                                Toggle {
                                    label: qsTr("Paired")
                                    checked: root.device?.paired ?? false
                                    toggle.onToggled: {
                                        if (!root.device)
                                            return;
                                        if (root.device.paired)
                                            root.session.bt.forgetDevice(root.device);
                                        else
                                            root.session.bt.pairDevice(root.device);
                                    }
                                }

                                Toggle {
                                    label: qsTr("Blocked")
                                    checked: root.device?.blocked ?? false
                                    toggle.onToggled: {
                                        if (root.device)
                                            root.device.blocked = checked;
                                    }
                                }
                            }
                        }
                    }
                },
                Component {
                    ColumnLayout {
                        spacing: Appearance.spacing.normal

                        Eyebrow {
                            Layout.topMargin: Appearance.spacing.large
                            label: qsTr("Device properties")
                            color: Signal.palette.ink
                        }

                        StyledText {
                            text: qsTr("Additional settings")
                            color: Signal.palette.inkMuted
                        }

                        StyledRect {
                            Layout.fillWidth: true
                            implicitHeight: deviceProps.implicitHeight + Appearance.padding.large * 2

                            radius: Appearance.rounding.small
                            color: "transparent"
                            border.width: 1
                            border.color: Signal.palette.rule

                            ColumnLayout {
                                id: deviceProps

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Appearance.padding.large

                                spacing: Appearance.spacing.larger

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    Item {
                                        id: renameDevice

                                        Layout.fillWidth: true
                                        Layout.rightMargin: Appearance.spacing.small

                                        implicitHeight: renameLabel.implicitHeight + deviceNameEdit.implicitHeight

                                        states: State {
                                            name: "editingDeviceName"
                                            when: root.session.bt.editingDeviceName

                                            AnchorChanges {
                                                target: deviceNameEdit
                                                anchors.top: renameDevice.top
                                            }
                                            PropertyChanges {
                                                renameDevice.implicitHeight: deviceNameEdit.implicitHeight
                                                renameLabel.opacity: 0
                                                deviceNameEdit.padding: Appearance.padding.normal
                                            }
                                        }

                                        transitions: Transition {
                                            AnchorAnimation {
                                                duration: Appearance.anim.durations.medium
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: Appearance.anim.curves.standard
                                            }
                                            Anim {
                                                properties: "implicitHeight,opacity,padding"
                                            }
                                        }

                                        StyledText {
                                            id: renameLabel

                                            anchors.left: parent.left

                                            text: qsTr("Device name")
                                            color: Signal.palette.inkMuted
                                            font.pointSize: Appearance.font.size.small
                                        }

                                        StyledTextField {
                                            id: deviceNameEdit

                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: renameLabel.bottom
                                            anchors.leftMargin: root.session.bt.editingDeviceName ? 0 : -Appearance.padding.normal

                                            text: root.device?.name ?? ""
                                            readOnly: !root.session.bt.editingDeviceName
                                            onAccepted: {
                                                root.session.bt.editingDeviceName = false;
                                                if (root.device)
                                                    root.device.name = text;
                                            }

                                            leftPadding: Appearance.padding.normal
                                            rightPadding: Appearance.padding.normal

                                            background: StyledRect {
                                                radius: Appearance.rounding.small
                                                border.width: 2
                                                border.color: Signal.palette.signal
                                                opacity: root.session.bt.editingDeviceName ? 1 : 0

                                                Behavior on border.color {
                                                    CAnim {}
                                                }

                                                Behavior on opacity {
                                                    Anim {}
                                                }
                                            }

                                            Behavior on anchors.leftMargin {
                                                Anim {}
                                            }
                                        }
                                    }

                                    StyledRect {
                                        implicitWidth: implicitHeight
                                        implicitHeight: Math.max(24, cancelEditIcon.implicitHeight + Appearance.padding.smaller * 2)

                                        radius: Appearance.rounding.small
                                        color: Signal.palette.signalWell
                                        opacity: root.session.bt.editingDeviceName ? 1 : 0
                                        scale: root.session.bt.editingDeviceName ? 1 : 0.5

                                        Accessible.role: Accessible.Button
                                        Accessible.name: qsTr("Cancel device rename")

                                        Interactive {
                                            color: Signal.palette.onSignalWell
                                            disabled: !root.session.bt.editingDeviceName

                                            function onClicked(): void {
                                                root.session.bt.editingDeviceName = false;
                                                deviceNameEdit.text = Qt.binding(() => root.device?.name ?? "");
                                            }
                                        }

                                        Glyph {
                                            id: cancelEditIcon

                                            anchors.centerIn: parent
                                            animate: true
                                            name: "cancel"
                                            color: Signal.palette.onSignalWell
                                        }

                                        Behavior on opacity {
                                            Anim {}
                                        }

                                        Behavior on scale {
                                            Anim {
                                                duration: Appearance.anim.durations.settleFast
                                                easing.bezierCurve: Appearance.anim.curves.settleFast
                                            }
                                        }
                                    }

                                    StyledRect {
                                        implicitWidth: implicitHeight
                                        implicitHeight: Math.max(24, editIcon.implicitHeight + Appearance.padding.smaller * 2)

                                        radius: root.session.bt.editingDeviceName ? Appearance.rounding.small : implicitHeight / 2 * Math.min(1, Appearance.rounding.scale)
                                        color: Qt.alpha(Signal.palette.signal, root.session.bt.editingDeviceName ? 1 : 0)

                                        Accessible.role: Accessible.Button
                                        Accessible.name: root.session.bt.editingDeviceName ? qsTr("Save device name") : qsTr("Edit device name")

                                        Interactive {
                                            color: root.session.bt.editingDeviceName ? Signal.palette.onSignal : Signal.palette.ink

                                            function onClicked(): void {
                                                root.session.bt.editingDeviceName = !root.session.bt.editingDeviceName;
                                                if (root.session.bt.editingDeviceName)
                                                    deviceNameEdit.forceActiveFocus();
                                                else
                                                    deviceNameEdit.accepted();
                                            }
                                        }

                                        Glyph {
                                            id: editIcon

                                            anchors.centerIn: parent
                                            animate: true
                                            name: root.session.bt.editingDeviceName ? "circle-check" : "edit"
                                            color: root.session.bt.editingDeviceName ? Signal.palette.onSignal : Signal.palette.ink
                                        }

                                        Behavior on radius {
                                            Anim {}
                                        }
                                    }
                                }

                                Toggle {
                                    label: qsTr("Trusted")
                                    checked: root.device?.trusted ?? false
                                    toggle.onToggled: root.session.bt.setTrusted(root.device, checked)
                                }

                                Toggle {
                                    label: qsTr("Wake allowed")
                                    checked: root.device?.wakeAllowed ?? false
                                    toggle.onToggled: {
                                        if (root.device)
                                            root.device.wakeAllowed = checked;
                                    }
                                }
                            }
                        }
                    }
                },
                Component {
                    ColumnLayout {
                        spacing: Appearance.spacing.normal

                        Eyebrow {
                            Layout.topMargin: Appearance.spacing.large
                            label: qsTr("Device information")
                            color: Signal.palette.ink
                        }

                        StyledText {
                            text: qsTr("Information about this device")
                            color: Signal.palette.inkMuted
                        }

                        StyledRect {
                            Layout.fillWidth: true
                            implicitHeight: deviceInfo.implicitHeight + Appearance.padding.large * 2

                            radius: Appearance.rounding.small
                            color: "transparent"
                            border.width: 1
                            border.color: Signal.palette.rule

                            ColumnLayout {
                                id: deviceInfo

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Appearance.padding.large

                                spacing: Appearance.spacing.small / 2

                                StyledText {
                                    text: root.device?.batteryAvailable ? qsTr("Device battery (%1%)").arg(Math.round(root.device.battery * 100)) : qsTr("Battery unavailable")
                                }

                                RowLayout {
                                    id: batteryPercent
                                    Layout.topMargin: Appearance.spacing.small / 2
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Appearance.padding.smaller
                                    spacing: Appearance.spacing.small / 2

                                    StyledRect {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: Appearance.rounding.small
                                        color: Signal.palette.signalWell

                                        StyledRect {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            anchors.margins: parent.height * 0.25

                                            implicitWidth: root.device?.batteryAvailable ? batteryPercent.width * root.device.battery : 0
                                            radius: Appearance.rounding.small
                                            color: Signal.palette.signal
                                        }
                                    }
                                }

                                StyledText {
                                    Layout.topMargin: Appearance.spacing.normal
                                    text: qsTr("Dbus path")
                                }

                                StyledText {
                                    text: root.device?.dbusPath ?? ""
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }

                                StyledText {
                                    Layout.topMargin: Appearance.spacing.normal
                                    text: qsTr("MAC address")
                                }

                                StyledText {
                                    text: root.device?.address ?? ""
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }

                                StyledText {
                                    Layout.topMargin: Appearance.spacing.normal
                                    text: qsTr("Bonded")
                                }

                                StyledText {
                                    text: root.device?.bonded ? qsTr("Yes") : qsTr("No")
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }

                                StyledText {
                                    Layout.topMargin: Appearance.spacing.normal
                                    text: qsTr("System name")
                                }

                                StyledText {
                                    text: root.device?.deviceName ?? ""
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }

                                StyledText {
                                    Layout.topMargin: Appearance.spacing.normal
                                    text: qsTr("Audio profile")
                                }

                                StyledText {
                                    text: root.audioProfileLabel
                                    color: Signal.palette.inkMuted
                                    font.pointSize: Appearance.font.size.small
                                }
                            }
                        }
                    }
                }
            ]
        }
    }

    ColumnLayout {
        anchors.right: fabRoot.right
        anchors.bottom: fabRoot.top
        anchors.bottomMargin: Appearance.padding.normal

        Repeater {
            id: fabMenu

            model: ListModel {
                ListElement {
                    name: "trust"
                    icon: "heart-handshake"
                }
                ListElement {
                    name: "block"
                    icon: "ban"
                }
                ListElement {
                    name: "pair"
                    icon: "device-gamepad-2"
                }
                ListElement {
                    name: "connect"
                    icon: "bluetooth-connected"
                }
            }

            StyledClippingRect {
                id: fabMenuItem

                required property var modelData
                required property int index

                Layout.alignment: Qt.AlignRight

                implicitHeight: fabMenuItemInner.implicitHeight + Appearance.padding.larger * 2

                radius: Appearance.rounding.small
                color: Signal.palette.signalWell

                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Bluetooth action: %1").arg(fabMenuItem.modelData.name)

                opacity: 0

                states: State {
                    name: "visible"
                    when: root.session.bt.fabMenuOpen

                    PropertyChanges {
                        fabMenuItem.implicitWidth: fabMenuItemInner.implicitWidth + Appearance.padding.large * 2
                        fabMenuItem.opacity: 1
                        fabMenuItemInner.opacity: 1
                    }
                }

                transitions: [
                    Transition {
                        to: "visible"

                        SequentialAnimation {
                            PauseAnimation {
                                duration: (fabMenu.count - 1 - fabMenuItem.index) * Appearance.anim.durations.short / 8
                            }
                            ParallelAnimation {
                                Anim {
                                    property: "implicitWidth"
                                    duration: Appearance.anim.durations.settleFast
                                    easing.bezierCurve: Appearance.anim.curves.settleFast
                                }
                                Anim {
                                    property: "opacity"
                                    duration: Appearance.anim.durations.short
                                }
                            }
                        }
                    },
                    Transition {
                        from: "visible"

                        SequentialAnimation {
                            PauseAnimation {
                                duration: fabMenuItem.index * Appearance.anim.durations.short / 8
                            }
                            ParallelAnimation {
                                Anim {
                                    property: "implicitWidth"
                                    duration: Appearance.anim.durations.settleFast
                                    easing.bezierCurve: Appearance.anim.curves.settleFast
                                }
                                Anim {
                                    property: "opacity"
                                    duration: Appearance.anim.durations.short
                                }
                            }
                        }
                    }
                ]

                Interactive {
                    // These menu actions remain in the scene while the FAB
                    // collapses. Keep them out of the tab chain and reject
                    // stale keyboard activation once the menu is closed.
                    disabled: !root.session.bt.fabMenuOpen

                    function onClicked(): void {
                        if (!root.session.bt.fabMenuOpen)
                            return;

                        fabState.forceActiveFocus();
                        root.session.bt.fabMenuOpen = false;

                        if (!root.device)
                            return;
                        const name = fabMenuItem.modelData.name;
                        if (name === "pair") {
                            if (root.device.paired)
                                root.session.bt.forgetDevice(root.device);
                            else
                                root.session.bt.pairDevice(root.device);
                        } else if (name === "connect") {
                            if (root.device.connected)
                                root.session.bt.disconnectDevice(root.device);
                            else
                                root.session.bt.connectDevice(root.device);
                        } else if (name === "trust") {
                            root.session.bt.setTrusted(root.device, !root.device.trusted);
                        } else if (name === "block") {
                            root.device.blocked = !root.device.blocked;
                        }
                    }
                }

                RowLayout {
                    id: fabMenuItemInner

                    anchors.centerIn: parent
                    spacing: Appearance.spacing.normal
                    opacity: 0

                    Glyph {
                        name: fabMenuItem.modelData.icon
                        color: Signal.palette.onSignalWell
                    }

                    StyledText {
                        animate: true
                        text: (root.device && root.device[`${fabMenuItem.modelData.name}ed`] ? fabMenuItem.modelData.name === "connect" ? "dis" : "un" : "") + fabMenuItem.modelData.name
                        color: Signal.palette.onSignalWell
                        font.capitalization: Font.Capitalize
                        Layout.preferredWidth: implicitWidth

                        Behavior on Layout.preferredWidth {
                            Anim {
                                duration: Appearance.anim.durations.short
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: fabRoot

        x: root.contentX + root.width - width
        y: root.contentY + root.height - height
        width: 64
        height: 64
        z: 10000

        StyledRect {
            id: fabBg

            anchors.right: parent.right
            anchors.top: parent.top

            implicitWidth: 64
            implicitHeight: 64

            radius: Appearance.rounding.small
            color: root.session.bt.fabMenuOpen ? Signal.palette.signal : Signal.palette.signalWell

            Accessible.role: Accessible.Button
            Accessible.name: root.session.bt.fabMenuOpen ? qsTr("Close Bluetooth quick actions") : qsTr("Bluetooth quick actions")

            states: State {
                name: "expanded"
                when: root.session.bt.fabMenuOpen

                PropertyChanges {
                    fabBg.implicitWidth: 48
                    fabBg.implicitHeight: 48
                    fabBg.radius: 48 / 2
                    fab.font.pointSize: Appearance.font.size.larger
                }
            }

            transitions: Transition {
                Anim {
                    properties: "implicitWidth,implicitHeight"
                    duration: Appearance.anim.durations.settleFast
                    easing.bezierCurve: Appearance.anim.curves.settleFast
                }
                Anim {
                    properties: "radius,font.pointSize"
                }
            }

            Elevation {
                anchors.fill: parent
                radius: parent.radius
                z: -1
                level: fabState.containsMouse && !fabState.pressed ? 4 : 3
            }

            Interactive {
                id: fabState

                color: root.session.bt.fabMenuOpen ? Signal.palette.onSignal : Signal.palette.onSignalWell

                function onClicked(): void {
                    root.session.bt.fabMenuOpen = !root.session.bt.fabMenuOpen;
                }
            }

            Glyph {
                id: fab

                anchors.centerIn: parent
                animate: true
                name: root.session.bt.fabMenuOpen ? "x" : "settings"
                color: root.session.bt.fabMenuOpen ? Signal.palette.onSignal : Signal.palette.onSignalWell
                font.pointSize: Appearance.font.size.large
            }
        }
    }

    component Toggle: RowLayout {
        required property string label
        property alias checked: toggle.checked
        property alias toggle: toggle

        Layout.fillWidth: true
        spacing: Appearance.spacing.normal

        StyledText {
            Layout.fillWidth: true
            text: parent.label
        }

        StyledSwitch {
            id: toggle

            cLayer: 2
        }
    }
}
