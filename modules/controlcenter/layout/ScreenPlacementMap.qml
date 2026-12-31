pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.config
import qs.services
import Quickshell
import QtQuick
import QtQuick.Layouts

// Interactive 16:9 Screen Placement Map for LayoutPane.qml: visualizes active
// bar edges and lets the user click or keyboard-activate Launcher, Notifications,
// and OSD anchor slots directly on the miniature monitor.
SectionContainer {
    id: root

    readonly property var activeBars: Config.bar.barsFor(Screen?.name ?? "")
    readonly property bool hasTopBar: activeBars.some(b => b.edge === "top")
    readonly property bool hasBottomBar: activeBars.some(b => b.edge === "bottom")
    readonly property bool hasLeftBar: activeBars.some(b => b.edge === "left")
    readonly property bool hasRightBar: activeBars.some(b => b.edge === "right")

    readonly property string launcherAlign: ["left", "right"].includes(Config.launcher.align) ? Config.launcher.align : "center"
    readonly property string notifsAlign: ["left", "center"].includes(Config.notifs.align) ? Config.notifs.align : "right"
    readonly property string osdAlign: ["top", "bottom"].includes(Config.osd.align) ? Config.osd.align : "center"

    Layout.fillWidth: true
    alignTop: true

    function setLauncherAlign(align: string): void {
        Config.launcher.align = align;
        Config.save();
    }

    function setNotifsAlign(align: string): void {
        Config.notifs.align = align;
        Config.save();
    }

    function setOsdAlign(align: string): void {
        Config.osd.align = align;
        Config.save();
    }

    function barSummary(): string {
        const edges = root.activeBars.map(b => b.edge);
        return edges.length > 0 ? edges.join(", ") : qsTr("none");
    }

    function openBarSettings(edge: string): void {
        const screenName = Screen?.name ?? "";
        const section = `bar:${screenName}:${edge}`;
        let p = root.parent;
        while (p) {
            if ("session" in p && p.session && typeof p.session.navigateTo === "function") {
                p.session.navigateTo("taskbar", section);
                return;
            }
            p = p.parent;
        }
        ShellActions.openControlCenter("taskbar", section);
    }

    RowLayout {
        Layout.fillWidth: true

        Eyebrow {
            Layout.fillWidth: true
            label: qsTr("Screen placement map")
            color: Signal.palette.ink
        }

        StyledText {
            mono: true
            text: "16:9"
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Click any slot on the miniature screen to position Notifications, OSD, and Launcher. Click an edge rail to customize that bar.")
        font.pointSize: Appearance.font.size.small
        color: Signal.palette.inkMuted
        wrapMode: Text.WordWrap
    }

    // 16:9 miniature monitor frame
    Item {
        id: monitorStage

        Layout.fillWidth: true
        implicitHeight: monitorFrame.height

        StyledRect {
            id: monitorFrame

            readonly property real targetW: Math.min(448, Math.max(288, monitorStage.width))

            anchors.horizontalCenter: parent.horizontalCenter
            width: targetW
            height: Math.round(targetW * 9 / 16)
            radius: Appearance.rounding.small
            color: Signal.palette.sunken
            border.width: 2
            border.color: Signal.palette.ruleStrong

            // Live bar edge indicators (clickable to open Bars pane for that edge)
            Rectangle {
                id: topBarStrip
                visible: root.hasTopBar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 4
                height: 8
                radius: 2 // fixed: miniature 8px monitor schematic bar rail
                color: topBarHit.containsMouse ? Signal.palette.signal : Signal.palette.inkMuted
                opacity: topBarHit.containsMouse ? 1.0 : 0.75

                Interactive {
                    id: topBarHit
                    radius: 2 // fixed: miniature 8px monitor schematic bar rail
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Customize top bar")
                    function onClicked(): void {
                        root.openBarSettings("top");
                    }
                }

                Tooltip {
                    target: topBarStrip
                    text: qsTr("Customize top bar")
                }
            }

            Rectangle {
                id: bottomBarStrip
                visible: root.hasBottomBar
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 4
                height: 8
                radius: 2 // fixed: miniature 8px monitor schematic bar rail
                color: bottomBarHit.containsMouse ? Signal.palette.signal : Signal.palette.inkMuted
                opacity: bottomBarHit.containsMouse ? 1.0 : 0.75

                Interactive {
                    id: bottomBarHit
                    radius: 2 // fixed: miniature 8px monitor schematic bar rail
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Customize bottom bar")
                    function onClicked(): void {
                        root.openBarSettings("bottom");
                    }
                }

                Tooltip {
                    target: bottomBarStrip
                    text: qsTr("Customize bottom bar")
                }
            }

            Rectangle {
                id: leftBarStrip
                visible: root.hasLeftBar
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 4
                anchors.topMargin: root.hasTopBar ? 14 : 4
                anchors.bottomMargin: root.hasBottomBar ? 14 : 4
                width: 8
                radius: 2 // fixed: miniature 8px monitor schematic bar rail
                color: leftBarHit.containsMouse ? Signal.palette.signal : Signal.palette.inkMuted
                opacity: leftBarHit.containsMouse ? 1.0 : 0.75

                Interactive {
                    id: leftBarHit
                    radius: 2 // fixed: miniature 8px monitor schematic bar rail
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Customize left bar")
                    function onClicked(): void {
                        root.openBarSettings("left");
                    }
                }

                Tooltip {
                    target: leftBarStrip
                    text: qsTr("Customize left bar")
                }
            }

            Rectangle {
                id: rightBarStrip
                visible: root.hasRightBar
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 4
                anchors.topMargin: root.hasTopBar ? 14 : 4
                anchors.bottomMargin: root.hasBottomBar ? 14 : 4
                width: 8
                radius: 2 // fixed: miniature 8px monitor schematic bar rail
                color: rightBarHit.containsMouse ? Signal.palette.signal : Signal.palette.inkMuted
                opacity: rightBarHit.containsMouse ? 1.0 : 0.75

                Interactive {
                    id: rightBarHit
                    radius: 2 // fixed: miniature 8px monitor schematic bar rail
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Customize right bar")
                    function onClicked(): void {
                        root.openBarSettings("right");
                    }
                }

                Tooltip {
                    target: rightBarStrip
                    text: qsTr("Customize right bar")
                }
            }

            // Inner interactive surface inset inside bars
            Item {
                id: innerCanvas

                anchors.fill: parent
                anchors.leftMargin: root.hasLeftBar ? 18 : 10
                anchors.rightMargin: root.hasRightBar ? 18 : 10
                anchors.topMargin: root.hasTopBar ? 18 : 10
                anchors.bottomMargin: root.hasBottomBar ? 18 : 10

                // Subtle center crosshairs / wallpaper reference
                StyledText {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -24
                    mono: true
                    text: qsTr("BARS: %1").arg(root.barSummary().toUpperCase())
                    color: Signal.palette.inkMuted
                    opacity: 0.65
                    font.pointSize: Appearance.font.size.smaller
                }

                // Top edge: Notifications (Left / Center / Right)
                RowLayout {
                    id: notifsRow

                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: osdCol.left
                    anchors.rightMargin: Appearance.spacing.small
                    spacing: Appearance.spacing.smaller

                    Repeater {
                        model: [
                            { id: "left", label: qsTr("Left") },
                            { id: "center", label: qsTr("Center") },
                            { id: "right", label: qsTr("Right") }
                        ]

                        MapSlot {
                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: 28
                            title: qsTr("Notif")
                            slotLabel: modelData.label
                            active: root.notifsAlign === modelData.id
                            accessibleName: qsTr("Notifications placement: %1").arg(modelData.label)
                            onActivated: root.setNotifsAlign(modelData.id)
                        }
                    }
                }

                // Right edge: OSD (Top / Center / Bottom)
                ColumnLayout {
                    id: osdCol

                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 68
                    spacing: Appearance.spacing.smaller

                    Repeater {
                        model: [
                            { id: "top", label: qsTr("Top") },
                            { id: "center", label: qsTr("Center") },
                            { id: "bottom", label: qsTr("Bottom") }
                        ]

                        MapSlot {
                            required property var modelData

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            title: qsTr("OSD")
                            slotLabel: modelData.label
                            active: root.osdAlign === modelData.id
                            accessibleName: qsTr("OSD placement: %1").arg(modelData.label)
                            onActivated: root.setOsdAlign(modelData.id)
                        }
                    }
                }

                // Bottom edge: Launcher (Left / Center / Right)
                RowLayout {
                    id: launcherRow

                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: osdCol.left
                    anchors.rightMargin: Appearance.spacing.small
                    spacing: Appearance.spacing.smaller

                    Repeater {
                        model: [
                            { id: "left", label: qsTr("Left") },
                            { id: "center", label: qsTr("Center") },
                            { id: "right", label: qsTr("Right") }
                        ]

                        MapSlot {
                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: 28
                            title: qsTr("Launcher")
                            slotLabel: modelData.label
                            active: root.launcherAlign === modelData.id
                            accessibleName: qsTr("Launcher placement: %1").arg(modelData.label)
                            onActivated: root.setLauncherAlign(modelData.id)
                        }
                    }
                }
            }
        }
    }

    // Live placement summary readout
    Flow {
        Layout.fillWidth: true
        spacing: Appearance.spacing.normal

        StyledText {
            mono: true
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.inkMuted
            text: qsTr("Launcher: %1").arg(root.launcherAlign)
        }

        StyledText {
            mono: true
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.inkMuted
            text: qsTr("Notifications: %1").arg(root.notifsAlign)
        }

        StyledText {
            mono: true
            font.pointSize: Appearance.font.size.smaller
            color: Signal.palette.inkMuted
            text: qsTr("OSD: %1").arg(root.osdAlign)
        }
    }

    component MapSlot: StyledRect {
        id: slot

        required property string title
        required property string slotLabel
        required property bool active
        required property string accessibleName
        signal activated

        radius: Appearance.rounding.small
        color: slot.active ? Signal.palette.signalWell : Signal.palette.panel
        border.width: 1
        border.color: slot.active ? Signal.palette.signal : Signal.palette.rule
        activeFocusOnTab: true

        Accessible.role: Accessible.Button
        Accessible.name: slot.accessibleName
        Accessible.checked: slot.active
        Accessible.onPressAction: slot.activated()

        Keys.onReturnPressed: slot.activated()
        Keys.onEnterPressed: slot.activated()
        Keys.onSpacePressed: slot.activated()

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }

        FocusRing {
            radius: Appearance.rounding.small + 2
        }

        Interactive {
            radius: Appearance.rounding.small
            color: slot.active ? Signal.palette.onSignalWell : Signal.palette.ink

            function onClicked(): void {
                slot.activated();
            }
        }

        StyledText {
            anchors.centerIn: parent
            width: parent.width - 8
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            mono: true
            text: slot.active ? `${slot.title} · ${slot.slotLabel}` : slot.slotLabel
            color: slot.active ? Signal.palette.onSignalWell : Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
            font.weight: slot.active ? Font.Medium : Font.Normal
        }
    }
}
