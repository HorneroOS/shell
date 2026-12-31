import qs.config
import qs.modules.osd as Osd
import qs.modules.notifications as Notifications
import qs.modules.session as Session
import qs.modules.launcher as Launcher
import qs.modules.dashboard as Dashboard
import qs.modules.layoutpicker as LayoutPicker
import qs.modules.bar.popouts as BarPopouts
import qs.modules.utilities as Utilities
import qs.modules.utilities.toasts as Toasts
import qs.modules.sidebar as Sidebar
import Quickshell
import QtQuick

Item {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    required property Item bar

    readonly property alias osd: osd
    readonly property alias notifications: notifications
    readonly property alias session: session
    readonly property alias launcher: launcher
    readonly property alias dashboard: dashboard
    readonly property alias popouts: popouts
    readonly property alias utilities: utilities
    readonly property alias toasts: toasts
    readonly property alias sidebar: sidebar
    readonly property alias layoutPicker: layoutPicker

    // Floating bars must keep real distance from panels/widgets/edges:
    // the wrapper only reserves pill thickness, so panels add a generous
    // breathing gap on the bar edge (spacing.large + the built-in margin).
    readonly property real floatBreathing: Appearance.spacing.large

    anchors.fill: parent
    anchors.leftMargin: bar.marginLeft + (bar.openOn("left") ? root.floatBreathing : 0)
    anchors.rightMargin: bar.marginRight + (bar.openOn("right") ? root.floatBreathing : 0)
    anchors.topMargin: bar.marginTop + (bar.openOn("top") ? root.floatBreathing : 0)
    anchors.bottomMargin: bar.marginBottom + (bar.openOn("bottom") ? root.floatBreathing : 0)

    Osd.Wrapper {
        id: osd
        objectName: "osd"

        readonly property string edge: Config.osd.edge === "left" ? "left" : "right"
        readonly property string align: ["top", "bottom"].includes(Config.osd.align) ? Config.osd.align : "center"

        clip: (edge === "right" && (session.width > 0 || (Config.sidebar.edge !== "left" && sidebar.width > 0)))
            || (edge === "left" && Config.sidebar.edge === "left" && sidebar.width > 0)
        screen: root.screen
        visibilities: root.visibilities

        // User placement along the vertical edge (Config.osd.edge + Config.osd.align).
        anchors.verticalCenter: align === "center" ? parent.verticalCenter : undefined
        anchors.top: align === "top" ? parent.top : undefined
        anchors.bottom: align === "bottom" ? parent.bottom : undefined
        anchors.topMargin: align === "top" ? Appearance.spacing.large : 0
        anchors.bottomMargin: align === "bottom" ? Appearance.spacing.large : 0
        anchors.right: edge === "right" ? parent.right : undefined
        anchors.left: edge === "left" ? parent.left : undefined
        anchors.rightMargin: edge === "right" ? (session.width + (Config.sidebar.edge === "left" ? 0 : sidebar.width)) : 0
        anchors.leftMargin: edge === "left" ? (Config.sidebar.edge === "left" ? sidebar.width : 0) : 0
    }

    Notifications.Wrapper {
        id: notifications
        objectName: "notifications"

        visibilities: root.visibilities
        panels: root

        // User placement along the horizontal edge (Config.notifs.edge + Config.notifs.align).
        readonly property string edge: Config.notifs.edge === "bottom" ? "bottom" : "top"
        readonly property string align: ["left", "center"].includes(Config.notifs.align) ? Config.notifs.align : "right"
        anchors.top: edge === "top" ? parent.top : undefined
        anchors.bottom: edge === "bottom" ? parent.bottom : undefined
        anchors.right: align === "right" ? parent.right : undefined
        anchors.left: align === "left" ? parent.left : undefined
        anchors.horizontalCenter: align === "center" ? parent.horizontalCenter : undefined
    }

    Session.Wrapper {
        id: session
        objectName: "session"

        readonly property string align: ["top", "bottom"].includes(Config.session.align) ? Config.session.align : "center"

        clip: Config.sidebar.edge !== "left" && sidebar.width > 0
        visibilities: root.visibilities
        panels: root

        anchors.verticalCenter: align === "center" ? parent.verticalCenter : undefined
        anchors.top: align === "top" ? parent.top : undefined
        anchors.bottom: align === "bottom" ? parent.bottom : undefined
        anchors.topMargin: align === "top" ? Appearance.spacing.large : 0
        anchors.bottomMargin: align === "bottom" ? Appearance.spacing.large : 0
        anchors.right: parent.right
        anchors.rightMargin: Config.sidebar.edge === "left" ? 0 : sidebar.width
    }

    Launcher.Wrapper {
        id: launcher
        objectName: "launcher"

        screen: root.screen
        visibilities: root.visibilities
        panels: root

        // User placement (Config.launcher.edge + Config.launcher.align).
        readonly property string edge: ["top", "center"].includes(Config.launcher.edge) ? Config.launcher.edge : "bottom"
        readonly property string align: ["left", "right"].includes(Config.launcher.align) ? Config.launcher.align : "center"
        anchors.horizontalCenter: align === "center" ? parent.horizontalCenter : undefined
        anchors.left: align === "left" ? parent.left : undefined
        anchors.right: align === "right" ? parent.right : undefined
        anchors.leftMargin: align === "left" ? Appearance.spacing.large : 0
        anchors.rightMargin: align === "right" ? Appearance.spacing.large : 0
        anchors.bottom: edge === "bottom" ? parent.bottom : undefined
        anchors.top: edge === "top" ? parent.top : undefined
        anchors.verticalCenter: edge === "center" ? parent.verticalCenter : undefined
    }

    Dashboard.Wrapper {
        id: dashboard
        objectName: "dashboard"

        visibilities: root.visibilities

        // User placement along the top edge (Config.dashboard.align).
        readonly property string align: ["left", "right"].includes(Config.dashboard.align) ? Config.dashboard.align : "center"
        anchors.horizontalCenter: align === "center" ? parent.horizontalCenter : undefined
        anchors.left: align === "left" ? parent.left : undefined
        anchors.right: align === "right" ? parent.right : undefined
        anchors.leftMargin: align === "left" ? Appearance.spacing.large : 0
        anchors.rightMargin: align === "right" ? Appearance.spacing.large : 0
        anchors.top: parent.top
    }

    // Bar popouts place themselves with the shared solver
    // (components/placement): this panel only tells the surface where the
    // screen and the bars are, in its own coordinates.
    BarPopouts.Wrapper {
        id: popouts
        objectName: "popouts"

        screen: root.screen
        // Attached popouts grow out of their bar (machined fillet). Keyed on
        // the owning bar's edge, which is known before placement: reading
        // the solved `edge` here made the fillet a dependent of
        // `placement` while it was being evaluated (binding loop on
        // "placement" at startup). An attached popout's anchor edge is
        // always its bar's edge, so the radius is the same.
        fillet: root.bar.filletOn(popouts.ownerEdge)
        filletRule: root.bar.filletRule(popouts.ownerEdge)
        bounds: Qt.rect(-root.x, -root.y, root.parent?.width ?? 0, root.parent?.height ?? 0)
        reserved: ({
                top: root.bar.marginTop,
                bottom: root.bar.marginBottom,
                left: root.bar.marginLeft,
                right: root.bar.marginRight
            })
    }

    Utilities.Wrapper {
        id: utilities
        objectName: "utilities"

        readonly property string align: Config.utilities.align === "left" ? "left" : "right"

        visibilities: root.visibilities
        sidebar: sidebar
        popouts: popouts

        anchors.bottom: parent.bottom
        anchors.right: align === "right" ? parent.right : undefined
        anchors.left: align === "left" ? parent.left : undefined
    }

    Toasts.Toasts {
        id: toasts

        readonly property string corner: ["bottom-left", "top-right", "top-left"].includes(Config.utilities.toastCorner) ? Config.utilities.toastCorner : "bottom-right"
        readonly property bool bottomCorner: corner === "bottom-right" || corner === "bottom-left"
        readonly property bool rightCorner: corner === "bottom-right" || corner === "top-right"
        readonly property bool sharesUtilCorner: bottomCorner && ((rightCorner && Config.utilities.align !== "left") || (!rightCorner && Config.utilities.align === "left"))
        readonly property bool sharesSidebarEdge: (rightCorner && Config.sidebar.edge !== "left") || (!rightCorner && Config.sidebar.edge === "left")

        anchors.bottom: bottomCorner ? (sharesUtilCorner && !(sidebar.visible && sharesSidebarEdge) ? utilities.top : parent.bottom) : undefined
        anchors.top: bottomCorner ? undefined : parent.top
        anchors.right: rightCorner ? (sharesSidebarEdge ? sidebar.left : parent.right) : undefined
        anchors.left: rightCorner ? undefined : (sharesSidebarEdge ? sidebar.right : parent.left)
        anchors.margins: Appearance.padding.normal
    }

    Sidebar.Wrapper {
        id: sidebar
        objectName: "sidebar"

        readonly property string edge: Config.sidebar.edge === "left" ? "left" : "right"
        readonly property bool sharesUtilitiesSide: (edge === "left") === (Config.utilities.align === "left")

        visibilities: root.visibilities
        panels: root

        anchors.top: Config.notifs.edge === "bottom" ? parent.top : notifications.bottom
        anchors.bottom: sharesUtilitiesSide ? utilities.top : parent.bottom
        anchors.right: edge === "right" ? parent.right : undefined
        anchors.left: edge === "left" ? parent.left : undefined
    }

    LayoutPicker.Wrapper {
        id: layoutPicker
        objectName: "layoutPicker"

        visibilities: root.visibilities
        panels: root

        anchors.centerIn: parent
    }
}
