import qs.components
import qs.services
import qs.config
import qs.modules.osd as Osd
import qs.modules.notifications as Notifications
import qs.modules.session as Session
import qs.modules.launcher as Launcher
import qs.modules.dashboard as Dashboard
import qs.modules.utilities as Utilities
import qs.modules.sidebar as Sidebar
import QtQuick
import QtQuick.Shapes

Shape {
    id: root

    required property Panels panels
    required property Item bar

    // Same coordinate space as Panels (including the breathing gap next to
    // floating/clear bars): every background is drawn at its wrapper's
    // panel coordinates, so any offset here misplaces all panel shapes.
    anchors.fill: parent
    anchors.leftMargin: panels.anchors.leftMargin
    anchors.rightMargin: panels.anchors.rightMargin
    anchors.topMargin: panels.anchors.topMargin
    anchors.bottomMargin: panels.anchors.bottomMargin
    preferredRendererType: Shape.CurveRenderer

    Osd.Background {
        wrapper: root.panels.osd
        edge: Config.osd.edge === "left" ? "left" : "right"
        // Only against the frame: next to an open session or sidebar on the
        // same edge the neighbour's own outline would cross the fillet.
        fillet: edge === "left"
            ? ((Config.sidebar.edge === "left" && root.panels.sidebar.width > 0) ? 0 : root.bar.filletOn("left"))
            : ((root.panels.session.width > 0 || (Config.sidebar.edge !== "left" && root.panels.sidebar.width > 0)) ? 0 : root.bar.filletOn("right"))
        rule: root.bar.filletRule(edge)

        startX: edge === "left"
            ? (Config.sidebar.edge === "left" ? root.panels.sidebar.width : 0)
            : (root.width - root.panels.session.width - (Config.sidebar.edge === "left" ? 0 : root.panels.sidebar.width))
        startY: wrapper.y - rounding
    }

    Notifications.Background {
        wrapper: root.panels.notifications
        sidebar: sidebar

        startX: root.width
        startY: 0
    }

    Session.Background {
        wrapper: root.panels.session
        fillet: (Config.sidebar.edge !== "left" && root.panels.sidebar.width > 0) ? 0 : root.bar.filletOn("right")
        rule: root.bar.filletRule("right")

        startX: root.width - (Config.sidebar.edge === "left" ? 0 : root.panels.sidebar.width)
        startY: wrapper.y - rounding
    }

    Launcher.Background {
        wrapper: root.panels.launcher
        edge: ["top", "center"].includes(Config.launcher.edge) ? Config.launcher.edge : "bottom"
        fillet: edge === "center" ? 0 : root.bar.filletOn(edge)
        rule: edge === "center" ? 0 : root.bar.filletRule(edge)

        // Track the wrapper's outer edge: identical to the panel edge when the
        // bar is attached, stops at the wrapper when the bar floats, and
        // follows Config.launcher.align (left / center / right) cleanly.
        startX: wrapper.x - rounding
        startY: edge === "bottom" ? (wrapper.y + wrapper.height) : wrapper.y
    }

    Dashboard.Background {
        wrapper: root.panels.dashboard
        fillet: root.bar.filletOn("top")
        rule: root.bar.filletRule("top")

        startX: wrapper.x - rounding
        startY: wrapper.y
    }

    Utilities.Background {
        wrapper: root.panels.utilities
        sidebar: sidebar
        align: Config.utilities.align === "left" ? "left" : "right"
        fillet: root.bar.filletOn("bottom")
        rule: root.bar.filletRule("bottom")
        // The vertical-edge junction is shared with the sidebar while it is open on the same side.
        filletEnd: ((align === "left") === (Config.sidebar.edge === "left") && root.panels.sidebar.width > 0) ? 0 : root.bar.filletOn(align)
        ruleEnd: root.bar.filletRule(align)

        startX: align === "left" ? 0 : root.width
        startY: wrapper.y + wrapper.height
    }

    Sidebar.Background {
        id: sidebar

        wrapper: root.panels.sidebar
        panels: root.panels
        edge: Config.sidebar.edge === "left" ? "left" : "right"
        fillet: root.bar.filletOn(edge)
        rule: root.bar.filletRule(edge)

        startX: edge === "left" ? 0 : root.width
        startY: wrapper.y
    }
}
