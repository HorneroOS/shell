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
// bar edges and all 7 edge panels (Dashboard, Notifications, OSD, Session,
// Sidebar, Utilities, Launcher), letting the user reposition key slots or jump
// straight to any panel's Control Center pane.
SectionContainer {
    id: root

    readonly property var activeBars: Config.bar.barsFor(Screen?.name ?? "")
    readonly property bool hasTopBar: activeBars.some(b => b.edge === "top")
    readonly property bool hasBottomBar: activeBars.some(b => b.edge === "bottom")
    readonly property bool hasLeftBar: activeBars.some(b => b.edge === "left")
    readonly property bool hasRightBar: activeBars.some(b => b.edge === "right")

    readonly property string dashboardAlign: ["left", "right"].includes(Config.dashboard.align) ? Config.dashboard.align : "center"
    readonly property string launcherEdge: ["top", "center"].includes(Config.launcher.edge) ? Config.launcher.edge : "bottom"
    readonly property string launcherAlign: ["left", "right"].includes(Config.launcher.align) ? Config.launcher.align : "center"
    readonly property string notifsEdge: Config.notifs.edge === "bottom" ? "bottom" : "top"
    readonly property string notifsAlign: ["left", "center"].includes(Config.notifs.align) ? Config.notifs.align : "right"
    readonly property string osdEdge: Config.osd.edge === "left" ? "left" : "right"
    readonly property string osdAlign: ["top", "bottom"].includes(Config.osd.align) ? Config.osd.align : "center"
    readonly property string sessionAlign: ["top", "bottom"].includes(Config.session.align) ? Config.session.align : "center"
    readonly property string sidebarEdge: Config.sidebar.edge === "left" ? "left" : "right"
    readonly property string utilitiesAlign: Config.utilities.align === "left" ? "left" : "right"

    readonly property var panelBadges: [
        {
            id: "dashboard",
            label: qsTr("Dashboard"),
            icon: "dashboard",
            pane: "dashboard",
            enabled: Config.dashboard.enabled,
            placement: `top · ${root.dashboardAlign}`
        },
        {
            id: "notifications",
            label: qsTr("Notifications"),
            icon: "bell",
            pane: "notifications",
            enabled: true,
            placement: `${root.notifsEdge} · ${root.notifsAlign}`
        },
        {
            id: "osd",
            label: qsTr("OSD"),
            icon: "adjustments-horizontal",
            pane: "osd",
            enabled: Config.osd.enabled,
            placement: `${root.osdEdge} · ${root.osdAlign}`
        },
        {
            id: "session",
            label: qsTr("Session"),
            icon: "logout",
            pane: "session",
            enabled: Config.session.enabled,
            placement: `right · ${root.sessionAlign}`
        },
        {
            id: "sidebar",
            label: qsTr("Sidebar"),
            icon: "layout-sidebar",
            pane: "notifications",
            enabled: Config.sidebar.enabled,
            placement: root.sidebarEdge
        },
        {
            id: "utilities",
            label: qsTr("Utilities"),
            icon: "bolt",
            pane: "utilities",
            enabled: Config.utilities.enabled,
            placement: `bottom · ${root.utilitiesAlign}`
        },
        {
            id: "launcher",
            label: qsTr("Launcher"),
            icon: "apps",
            pane: "launcher",
            enabled: Config.launcher.enabled,
            placement: `${root.launcherEdge} · ${root.launcherAlign}`
        }
    ]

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

    function openPane(paneId: string, section: string): void {
        let p = root.parent;
        while (p) {
            if ("session" in p && p.session && typeof p.session.navigateTo === "function") {
                p.session.navigateTo(paneId, section);
                return;
            }
            p = p.parent;
        }
        ShellActions.openControlCenter(paneId, section);
    }

    function openBarSettings(edge: string): void {
        const screenName = Screen?.name ?? "";
        root.openPane("taskbar", `bar:${screenName}:${edge}`);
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
        text: qsTr("Click any slot on the miniature screen to position Notifications, OSD, and Launcher. Click an edge rail or panel badge to open its settings.")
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

            readonly property real targetW: Math.min(480, Math.max(304, monitorStage.width))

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

                // Subtle center reference
                StyledText {
                    anchors.centerIn: parent
                    mono: true
                    text: qsTr("BARS: %1").arg(root.barSummary().toUpperCase())
                    color: Signal.palette.inkMuted
                    opacity: 0.55
                    font.pointSize: Appearance.font.size.smaller
                }

                // Live miniature panel badges placed on their configured edges
                MiniPanelBadge {
                    visible: Config.dashboard.enabled
                    label: qsTr("Dashboard")
                    accessibleName: qsTr("Open Dashboard settings")
                    anchors.top: parent.top
                    anchors.topMargin: 32
                    anchors.left: root.dashboardAlign === "left" ? parent.left : undefined
                    anchors.right: root.dashboardAlign === "right" ? parent.right : undefined
                    anchors.horizontalCenter: root.dashboardAlign === "center" ? parent.horizontalCenter : undefined
                    onActivated: root.openPane("dashboard", "")
                }

                MiniPanelBadge {
                    visible: Config.sidebar.enabled
                    label: qsTr("Sidebar")
                    accessibleName: qsTr("Open Notification centre settings")
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -18
                    anchors.left: root.sidebarEdge === "left" ? parent.left : undefined
                    anchors.right: root.sidebarEdge === "right" ? parent.right : undefined
                    anchors.leftMargin: root.sidebarEdge === "left" && root.osdEdge === "left" ? 72 : 0
                    anchors.rightMargin: root.sidebarEdge === "right" && root.osdEdge === "right" ? 72 : 0
                    onActivated: root.openPane("notifications", "")
                }

                MiniPanelBadge {
                    visible: Config.session.enabled
                    label: qsTr("Session")
                    accessibleName: qsTr("Open Session settings")
                    anchors.right: parent.right
                    anchors.rightMargin: root.osdEdge === "right" ? 72 : 0
                    anchors.top: root.sessionAlign === "top" ? parent.top : undefined
                    anchors.bottom: root.sessionAlign === "bottom" ? parent.bottom : undefined
                    anchors.verticalCenter: root.sessionAlign === "center" ? parent.verticalCenter : undefined
                    anchors.topMargin: root.sessionAlign === "top" ? 32 : 0
                    anchors.bottomMargin: root.sessionAlign === "bottom" ? 32 : 0
                    anchors.verticalCenterOffset: root.sessionAlign === "center" ? 18 : 0
                    onActivated: root.openPane("session", "")
                }

                MiniPanelBadge {
                    visible: Config.utilities.enabled
                    label: qsTr("Utilities")
                    accessibleName: qsTr("Open Utilities settings")
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 32
                    anchors.left: root.utilitiesAlign === "left" ? parent.left : undefined
                    anchors.right: root.utilitiesAlign === "right" ? parent.right : undefined
                    anchors.leftMargin: root.utilitiesAlign === "left" && root.osdEdge === "left" ? 72 : 0
                    anchors.rightMargin: root.utilitiesAlign === "right" && root.osdEdge === "right" ? 72 : 0
                    onActivated: root.openPane("utilities", "")
                }

                // Top edge: Notifications (Left / Center / Right)
                RowLayout {
                    id: notifsRow

                    anchors.top: parent.top
                    anchors.left: root.osdEdge === "left" ? osdCol.right : parent.left
                    anchors.leftMargin: root.osdEdge === "left" ? Appearance.spacing.small : 0
                    anchors.right: root.osdEdge === "right" ? osdCol.left : parent.right
                    anchors.rightMargin: root.osdEdge === "right" ? Appearance.spacing.small : 0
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
                            implicitHeight: 26
                            title: qsTr("Notif")
                            slotLabel: modelData.label
                            active: root.notifsAlign === modelData.id
                            accessibleName: qsTr("Notifications placement: %1").arg(modelData.label)
                            onActivated: root.setNotifsAlign(modelData.id)
                        }
                    }
                }

                // Vertical edge: OSD (Top / Center / Bottom)
                ColumnLayout {
                    id: osdCol

                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: root.osdEdge === "right" ? parent.right : undefined
                    anchors.left: root.osdEdge === "left" ? parent.left : undefined
                    width: 66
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
                    anchors.left: root.osdEdge === "left" ? osdCol.right : parent.left
                    anchors.leftMargin: root.osdEdge === "left" ? Appearance.spacing.small : 0
                    anchors.right: root.osdEdge === "right" ? osdCol.left : parent.right
                    anchors.rightMargin: root.osdEdge === "right" ? Appearance.spacing.small : 0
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
                            implicitHeight: 26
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

    // All 7 panels quick-jump badges with live placement readout
    Flow {
        Layout.fillWidth: true
        spacing: Appearance.spacing.small

        Repeater {
            model: root.panelBadges

            StyledRect {
                id: badge

                required property var modelData

                implicitWidth: badgeRow.implicitWidth + Appearance.padding.normal * 2
                implicitHeight: badgeRow.implicitHeight + Appearance.padding.smaller * 2
                radius: Appearance.rounding.small
                color: badgeHit.containsMouse ? Signal.palette.signalWell : Signal.palette.panel
                border.width: 1
                border.color: badgeHit.containsMouse ? Signal.palette.signal : Signal.palette.rule
                opacity: modelData.enabled ? 1.0 : 0.55
                activeFocusOnTab: true

                Accessible.role: Accessible.Button
                Accessible.name: qsTr("%1 (%2) — open settings").arg(modelData.label).arg(modelData.placement)
                Accessible.onPressAction: root.openPane(badge.modelData.pane, "")

                Keys.onReturnPressed: root.openPane(badge.modelData.pane, "")
                Keys.onEnterPressed: root.openPane(badge.modelData.pane, "")
                Keys.onSpacePressed: root.openPane(badge.modelData.pane, "")

                onActiveFocusChanged: {
                    if (activeFocus)
                        FocusMode.reportFocus(false);
                }

                FocusRing {
                    radius: Appearance.rounding.small + 2
                }

                Interactive {
                    id: badgeHit

                    radius: Appearance.rounding.small
                    color: badgeHit.containsMouse ? Signal.palette.onSignalWell : Signal.palette.ink

                    function onClicked(): void {
                        root.openPane(badge.modelData.pane, "");
                    }
                }

                Row {
                    id: badgeRow

                    anchors.centerIn: parent
                    spacing: Appearance.spacing.small

                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        name: badge.modelData.icon
                        font.pointSize: Appearance.font.size.small
                        color: badgeHit.containsMouse ? Signal.palette.onSignalWell : Signal.palette.signal
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: badge.modelData.label
                        font.pointSize: Appearance.font.size.small
                        font.weight: Font.Medium
                        color: badgeHit.containsMouse ? Signal.palette.onSignalWell : Signal.palette.ink
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        mono: true
                        text: badge.modelData.placement
                        font.pointSize: Appearance.font.size.smaller
                        color: badgeHit.containsMouse ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                    }
                }
            }
        }
    }

    component MiniPanelBadge: StyledRect {
        id: mini

        required property string label
        required property string accessibleName
        signal activated

        implicitWidth: miniLbl.implicitWidth + 12
        implicitHeight: 20
        radius: Appearance.rounding.small
        color: miniHit.containsMouse ? Signal.palette.cueWell : Signal.palette.raised
        border.width: 1
        border.color: miniHit.containsMouse ? Signal.palette.cue : Signal.palette.ruleStrong
        activeFocusOnTab: true

        Accessible.role: Accessible.Button
        Accessible.name: mini.accessibleName
        Accessible.onPressAction: mini.activated()

        Keys.onReturnPressed: mini.activated()
        Keys.onEnterPressed: mini.activated()
        Keys.onSpacePressed: mini.activated()

        onActiveFocusChanged: {
            if (activeFocus)
                FocusMode.reportFocus(false);
        }

        FocusRing {
            radius: Appearance.rounding.small + 2
        }

        Interactive {
            id: miniHit

            radius: Appearance.rounding.small
            color: miniHit.containsMouse ? Signal.palette.onCueWell : Signal.palette.ink

            function onClicked(): void {
                mini.activated();
            }
        }

        StyledText {
            id: miniLbl

            anchors.centerIn: parent
            mono: true
            text: mini.label
            font.pointSize: Appearance.font.size.smaller
            color: miniHit.containsMouse ? Signal.palette.onCueWell : Signal.palette.ink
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
