import qs.components.controls
import qs.config
import qs.services
import qs.modules.bar.popouts as BarPopouts
import Quickshell
import QtQuick

CustomMouseArea {
    id: root

    required property ShellScreen screen
    required property BarPopouts.Wrapper popouts
    required property PersistentProperties visibilities
    required property Panels panels
    required property Item bar

    property point dragStart
    property bool dashboardShortcutActive
    property bool osdShortcutActive
    property bool utilitiesShortcutActive
    property bool sidebarShortcutActive
    // Keyboard intent (#84): the drawer may hold the keyboard. Set by
    // explicit opens and by a click inside a hover-opened drawer;
    // survives the shortcut->hover hand-off below and clears on close.
    property bool dashboardKeyboardIntent
    property bool utilitiesKeyboardIntent
    property bool sidebarKeyboardIntent
    // Previous hover-eval inside-state per auto drawer. Hover acts on
    // EDGES (enter opens, leave closes) so an explicit keyboard or
    // shortcut dismissal sticks while the mouse sits still inside the
    // area; only fresh hover intent reopens (docs/INTERACTION.md).
    property bool dashboardHoverInside
    property bool utilitiesHoverInside
    property bool sidebarHoverInside
    // Resize-hold & click-latch state: prevents hover-opened panels and
    // popouts from closing when a tab switch, click, or layout animation
    // resizes the surface out from under the pointer.
    property bool dashboardClickLatched: false
    property bool dashboardPointerVisitedAfterGrace: false
    property bool utilitiesClickLatched: false
    property bool utilitiesPointerVisitedAfterGrace: false
    property bool sidebarClickLatched: false
    property bool sidebarPointerVisitedAfterGrace: false
    property bool _sidebarRevealHovered: false
    property bool _sidebarOpeningByHover: false
    property bool _dashboardOpeningByHover: false
    property bool _utilitiesOpeningByHover: false
    property bool popoutsHoverInside: false
    property bool popoutsClickLatched: false
    property bool popoutsPointerVisitedAfterGrace: false
    property real _dashboardLastW: 0
    property real _dashboardLastH: 0
    property real _utilitiesLastW: 0
    property real _utilitiesLastH: 0
    property real _sidebarLastW: 0
    property real _sidebarLastH: 0
    property real _popoutsLastW: 0
    property real _popoutsLastH: 0
    property real _popoutsLastPrefW: 0
    property real _popoutsLastPrefH: 0
    property real _osdLastW: 0
    property real _osdLastH: 0

    // Passive pointer tracker independent of child MouseArea hover grabs.
    // Child MouseAreas inside Dashboard/Utilities/Sidebar/Popouts must never
    // steal hover from Interactions and trigger false pointer-leave oscillation.
    readonly property bool _pointerHovered: pointerTracker.hovered
    readonly property real _pointerX: pointerTracker.point.position.x
    readonly property real _pointerY: pointerTracker.point.position.y
    property bool _hasLastHoverPos: false
    property real _lastHoverX: -1
    property real _lastHoverY: -1

    HoverHandler {
        id: pointerTracker

        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onHoveredChanged: {
            if (hovered) {
                root._hasLastHoverPos = true;
                root._lastHoverX = point.position.x;
                root._lastHoverY = point.position.y;
                root._updateHoverAt(point.position.x, point.position.y);
            } else {
                root._hasLastHoverPos = false;
                root.handlePointerLeave();
            }
        }
        onPointChanged: {
            if (!hovered)
                return;
            if (root._hasLastHoverPos && Math.abs(point.position.x - root._lastHoverX) < 0.1 && Math.abs(point.position.y - root._lastHoverY) < 0.1)
                return;
            root._hasLastHoverPos = true;
            root._lastHoverX = point.position.x;
            root._lastHoverY = point.position.y;
            root._updateHoverAt(point.position.x, point.position.y);
        }
    }

    function isTextInputFocused(container: Item): bool {
        const active = root.Window.activeFocusItem;
        if (!active || !container || !FocusMode.contains(container, active))
            return false;
        return "readOnly" in active && "text" in active && active.readOnly === false;
    }

    function inOsdPanel(x: real, y: real): bool {
        return Config.osd.edge === "left" ? root.inLeftPanel(root.panels.osd, x, y) : root.inRightPanel(root.panels.osd, x, y);
    }

    function inSidebarPanel(x: real, y: real): bool {
        return Config.sidebar.edge === "left" ? root.inLeftPanel(root.panels.sidebar, x, y) : root.inRightPanel(root.panels.sidebar, x, y);
    }

    function inLauncherPanel(x: real, y: real): bool {
        const edge = Config.launcher.edge;
        if (edge === "top")
            return root.inTopPanel(root.panels.launcher, x, y);
        if (edge === "center")
            return root.panels.launcher.height > 0 && root.withinPanelWidth(root.panels.launcher, x, y) && root.withinPanelHeight(root.panels.launcher, x, y);
        return root.inBottomPanel(root.panels.launcher, x, y);
    }

    function _pointerInsideDashboard(): bool {
        return root._pointerHovered && Config.dashboard.showOnHover && !root.inBarArea(root._pointerX, root._pointerY) && root.inTopPanel(root.panels.dashboard, root._pointerX, root._pointerY);
    }

    function _pointerInsideUtilities(): bool {
        return root._pointerHovered && Config.utilities.showOnHover && !root.inBarArea(root._pointerX, root._pointerY) && root.inBottomPanel(root.panels.utilities, root._pointerX, root._pointerY);
    }

    function _pointerInsideOsd(): bool {
        if (!root._pointerHovered || root.inBarArea(root._pointerX, root._pointerY))
            return false;
        const sidebarOnSameEdge = (Config.sidebar.edge === "left") === (Config.osd.edge === "left");
        if (sidebarOnSameEdge && root.panels.sidebar.width > 0) {
            if (Config.osd.edge === "left" && root._pointerX <= root.panels.x + root.panels.sidebar.width)
                return false;
            if (Config.osd.edge !== "left" && root._pointerX >= root.width - root.panels.sidebar.width)
                return false;
        }
        return root.inOsdPanel(root._pointerX, root._pointerY);
    }

    function inSidebarRevealStrip(x: real, y: real): bool {
        if (!Config.sidebar.enabled || !Config.sidebar.showOnHover)
            return false;
        if (root.inBarArea(x, y))
            return false;
        // Top-corner window-close safe zone
        if (y < 96)
            return false;
        const isLeft = Config.sidebar.edge === "left";
        // Utilities and OSD hover zones take priority when sharing the same side
        if (((Config.utilities.align === "left") === isLeft) && root.inBottomPanel(root.panels.utilities, x, y))
            return false;
        const inOsd = Config.osd.edge === "left"
            ? root.inLeftPanel(root.panels.osd, x, y)
            : root.inRightPanel(root.panels.osd, x, y);
        if (((Config.osd.edge === "left") === isLeft) && (inOsd || root.withinPanelHeight(root.panels.osd, x, y)))
            return false;
        if (root.panels.sidebar.width > 0)
            return root.inSidebarPanel(x, y);
        const trigger = Math.max(Config.border.thickness, 6);
        if (isLeft) {
            const leftAnchor = root.panels.x + root.panels.sidebar.x;
            return x <= leftAnchor + trigger && root.withinPanelHeight(root.panels.sidebar, x, y);
        }
        const rightAnchor = root.panels.x + root.panels.sidebar.x;
        return x >= rightAnchor - trigger && root.withinPanelHeight(root.panels.sidebar, x, y);
    }

    function _pointerInSidebarRevealStrip(): bool {
        return root._pointerHovered && root.inSidebarRevealStrip(root._pointerX, root._pointerY);
    }

    function _pointerInsideSidebar(): bool {
        if (!root._pointerHovered || !Config.sidebar.showOnHover || root.inBarArea(root._pointerX, root._pointerY))
            return false;
        if (root.panels.sidebar.width > 0)
            return root.inSidebarPanel(root._pointerX, root._pointerY);
        return root.inSidebarRevealStrip(root._pointerX, root._pointerY);
    }

    function noteSidebarInteraction(): void {
        if (!root.visibilities.sidebar)
            return;
        root.sidebarKeyboardIntent = true;
        root.sidebarClickLatched = true;
        root.sidebarPointerVisitedAfterGrace = false;
        root.sidebarShortcutActive = false;
        sidebarLeaveTimer.stop();
        sidebarResizeGraceTimer.restart();
    }

    function noteSidebarResize(): void {
        if (!root.visibilities.sidebar)
            return;
        sidebarLeaveTimer.stop();
        if (root.sidebarClickLatched)
            root.sidebarPointerVisitedAfterGrace = false;
        sidebarResizeGraceTimer.restart();
    }

    function noteDashboardInteraction(): void {
        if (!root.visibilities.dashboard)
            return;
        root.dashboardKeyboardIntent = true;
        root.dashboardClickLatched = true;
        root.dashboardPointerVisitedAfterGrace = false;
        root.dashboardShortcutActive = false;
        dashboardLeaveTimer.stop();
        dashboardResizeGraceTimer.restart();
    }

    function noteDashboardResize(): void {
        if (!root.visibilities.dashboard)
            return;
        dashboardLeaveTimer.stop();
        dashboardResizeGraceTimer.restart();
    }

    function noteUtilitiesInteraction(): void {
        if (!root.visibilities.utilities)
            return;
        root.utilitiesKeyboardIntent = true;
        root.utilitiesClickLatched = true;
        root.utilitiesPointerVisitedAfterGrace = false;
        root.utilitiesShortcutActive = false;
        utilitiesLeaveTimer.stop();
        utilitiesResizeGraceTimer.restart();
    }

    function noteUtilitiesResize(): void {
        if (!root.visibilities.utilities)
            return;
        utilitiesLeaveTimer.stop();
        if (root.utilitiesClickLatched)
            root.utilitiesPointerVisitedAfterGrace = false;
        utilitiesResizeGraceTimer.restart();
    }

    function notePopoutInteraction(): void {
        if (!root.popouts.hasCurrent || root.popouts.isDetached)
            return;
        if (root.popouts.intent === "hover") {
            root.popouts.keyboardIntent = true;
            root.popoutsClickLatched = true;
        }
        root.popoutsPointerVisitedAfterGrace = false;
        popoutsResizeGraceTimer.restart();
        root.popouts.holdOpen();
    }

    function notePopoutResize(): void {
        if (!root.popouts.hasCurrent || root.popouts.isDetached)
            return;
        if (root.popoutsClickLatched)
            root.popoutsPointerVisitedAfterGrace = false;
        popoutsResizeGraceTimer.restart();
        root.popouts.holdOpen();
    }

    function _onDashboardGraceExpired(): void {
        if (!root.visibilities.dashboard || root.dashboardShortcutActive)
            return;
        if (root._pointerInsideDashboard()) {
            if (root.dashboardClickLatched)
                root.dashboardPointerVisitedAfterGrace = true;
            dashboardLeaveTimer.stop();
            return;
        }
        if (root.dashboardClickLatched && !root.dashboardPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.dashboard))
            return;
        dashboardLeaveTimer.restart();
    }

    function _commitDashboardHoverLeave(): void {
        if (!root.visibilities.dashboard || root.dashboardShortcutActive || dashboardResizeGraceTimer.running)
            return;
        if (root.dashboardClickLatched && !root.dashboardPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.dashboard))
            return;
        if (root._pointerInsideDashboard())
            return;
        root.visibilities.dashboard = false;
    }

    function _onUtilitiesGraceExpired(): void {
        if (!root.visibilities.utilities || root.utilitiesShortcutActive)
            return;
        if (root._pointerInsideUtilities()) {
            if (root.utilitiesClickLatched)
                root.utilitiesPointerVisitedAfterGrace = true;
            utilitiesLeaveTimer.stop();
            return;
        }
        if (root.utilitiesClickLatched && !root.utilitiesPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.utilities))
            return;
        utilitiesLeaveTimer.restart();
    }

    function _commitUtilitiesHoverLeave(): void {
        if (!root.visibilities.utilities || root.utilitiesShortcutActive || utilitiesResizeGraceTimer.running)
            return;
        if (root.utilitiesClickLatched && !root.utilitiesPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.utilities))
            return;
        if (root._pointerInsideUtilities())
            return;
        root.visibilities.utilities = false;
    }

    function _onPopoutGraceExpired(): void {
        if (!root.popouts.hasCurrent || root.popouts.isDetached)
            return;
        if (root.popouts.animating) {
            popoutsResizeGraceTimer.restart();
            root.popouts.holdOpen();
            return;
        }
        if (root._pointerHovered && !root.inBarArea(root._pointerX, root._pointerY) && root.inPopoutPanel(root._pointerX, root._pointerY)) {
            if (root.popoutsClickLatched)
                root.popoutsPointerVisitedAfterGrace = true;
            root.popouts.holdOpen();
            return;
        }
        if (root._pointerHovered && root.inBarArea(root._pointerX, root._pointerY)) {
            root.popouts.holdOpen();
            return;
        }
        if (root.popoutsClickLatched && !root.popoutsPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.popouts))
            return;
        if (!root.popouts.currentName.startsWith("traymenu") || (root.popouts.current?.depth ?? 0) <= 1) {
            if (root.popoutsClickLatched && root.popoutsPointerVisitedAfterGrace && root.popouts.intent === "hover") {
                root.popoutsClickLatched = false;
                root.popoutsPointerVisitedAfterGrace = false;
                root.popouts.keyboardIntent = false;
            }
            root.popouts.hoverLeave();
        }
    }

    function _onOsdGraceExpired(): void {
        if (!root.visibilities.osd || root.osdShortcutActive)
            return;
        if (root._pointerInsideOsd()) {
            osdLeaveTimer.stop();
            root.panels.osd.hovered = true;
            return;
        }
        osdLeaveTimer.restart();
    }

    function _commitOsdHoverLeave(): void {
        if (!root.visibilities.osd || root.osdShortcutActive || osdResizeGraceTimer.running)
            return;
        if (root._pointerInsideOsd())
            return;
        root.visibilities.osd = false;
        root.panels.osd.hovered = false;
    }

    function _updateOsdHover(showOsd: bool): void {
        if (!osdShortcutActive) {
            if (showOsd) {
                osdLeaveTimer.stop();
                visibilities.osd = true;
                root.panels.osd.hovered = true;
            } else if (visibilities.osd) {
                if (!osdResizeGraceTimer.running)
                    osdLeaveTimer.restart();
            } else {
                root.panels.osd.hovered = false;
            }
        } else if (showOsd) {
            // If hovering over OSD area while in shortcut mode, transition to hover control
            osdShortcutActive = false;
            osdLeaveTimer.stop();
            root.panels.osd.hovered = true;
        }
    }

    function _onSidebarGraceExpired(): void {
        if (!root.visibilities.sidebar || root.sidebarShortcutActive)
            return;
        if (root._pointerInsideSidebar()) {
            if (root.sidebarClickLatched)
                root.sidebarPointerVisitedAfterGrace = true;
            sidebarLeaveTimer.stop();
            return;
        }
        if (root.sidebarClickLatched && !root.sidebarPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.sidebar))
            return;
        sidebarLeaveTimer.restart();
    }

    function _commitSidebarHoverLeave(): void {
        if (!root.visibilities.sidebar || root.sidebarShortcutActive || sidebarResizeGraceTimer.running)
            return;
        if (root.sidebarClickLatched && !root.sidebarPointerVisitedAfterGrace)
            return;
        if (root.isTextInputFocused(root.panels.sidebar))
            return;
        if (root._pointerInsideSidebar())
            return;
        root.visibilities.sidebar = false;
    }

    function _stopAllHoverTimers(): void {
        dashboardResizeGraceTimer.stop();
        dashboardLeaveTimer.stop();
        utilitiesResizeGraceTimer.stop();
        utilitiesLeaveTimer.stop();
        sidebarHoverIntentTimer.stop();
        sidebarResizeGraceTimer.stop();
        sidebarLeaveTimer.stop();
        popoutsResizeGraceTimer.stop();
        osdResizeGraceTimer.stop();
        osdLeaveTimer.stop();
    }

    Component.onDestruction: _stopAllHoverTimers()

    // Whether a point is over the visible bar surface.
    function inBarArea(x: real, y: real): bool {
        return bar.containsVisualPoint(x, y);
    }

    // Hidden bars retain a configurable edge trigger decoupled from border thickness.
    function barRevealEdgeAt(x: real, y: real): string {
        const trigger = Math.max(2, Math.min(24, Config.bar.revealEdgePx));
        for (const spec of bar.specs) {
            switch (spec.edge) {
            case "right":
                if (x > width - trigger)
                    return "right";
                break;
            case "top":
                if (y < trigger)
                    return "top";
                break;
            case "bottom":
                if (y > height - trigger)
                    return "bottom";
                break;
            default:
                if (x < trigger)
                    return "left";
            }
        }
        return "";
    }

    function inBarRevealArea(x: real, y: real): bool {
        return barRevealEdgeAt(x, y) !== "";
    }

    // Whether a point is inside the popout panel growing from the bar's edge
    function inPopoutPanel(x: real, y: real): bool {
        if (!panels.popouts.visible)
            return false;
        switch (popouts.ownerEdge) {
        case "right":
            return inRightPanel(panels.popouts, x, y);
        case "top":
            return inTopPanel(panels.popouts, x, y);
        case "bottom":
            return inBottomPanel(panels.popouts, x, y);
        default:
            return inLeftPanel(panels.popouts, x, y);
        }
    }

    function withinPanelHeight(panel: Item, x: real, y: real): bool {
        const panelY = panels.y + panel.y;
        return y >= panelY - Config.border.rounding && y <= panelY + panel.height + Config.border.rounding;
    }

    function _closedPanelOriginX(panel: Item, effectiveWidth: real): real {
        if (panel === panels.dashboard) {
            if (Config.dashboard.align === "left")
                return panels.x + panel.x;
            if (Config.dashboard.align === "right")
                return panels.x + panel.x - effectiveWidth;
        }
        return panels.x + panel.x - effectiveWidth / 2;
    }

    function withinPanelWidth(panel: Item, x: real, y: real): bool {
        const effectiveWidth = panel.width > 0 ? panel.width : (panel === panels.dashboard ? 720 : 0);
        const panelX = panel.width > 0 ? (panels.x + panel.x) : _closedPanelOriginX(panel, effectiveWidth);
        return x >= panelX - Config.border.rounding && x <= panelX + effectiveWidth + Config.border.rounding;
    }

    function inLeftPanel(panel: Item, x: real, y: real): bool {
        return x < panels.x + panel.x + panel.width && withinPanelHeight(panel, x, y);
    }

    function inRightPanel(panel: Item, x: real, y: real): bool {
        return x > panels.x + panel.x && withinPanelHeight(panel, x, y);
    }

    function inTopPanel(panel: Item, x: real, y: real): bool {
        const effectiveWidth = panel.width > 0 ? panel.width : (panel === panels.dashboard ? 720 : 0);
        if (effectiveWidth <= 0)
            return false;
        const panelX = panel.width > 0 ? (panels.x + panel.x) : _closedPanelOriginX(panel, effectiveWidth);
        const effectiveBottom = panel.height > 0 ? (panels.y + panel.y + panel.height) : Math.max(panels.y + panel.y, 1);
        return y < effectiveBottom && x >= panelX - Config.border.rounding && x <= panelX + effectiveWidth + Config.border.rounding;
    }

    function inBottomPanel(panel: Item, x: real, y: real): bool {
        return y > panels.y + panel.y - Config.border.rounding && withinPanelWidth(panel, x, y);
    }

    function onWheel(event: WheelEvent): void {
        if (inBarArea(event.x, event.y)) {
            bar.handleWheel(event.x, event.y, event.angleDelta);
        }
    }

    anchors.fill: parent
    hoverEnabled: true

    onPressed: event => {
        dragStart = Qt.point(event.x, event.y);
        sidebarHoverIntentTimer.stop();
        // Clicking into a hover-opened drawer signals keyboard intent
        // (e.g. the workspace rename field) and engages the grab.
        if (!inBarArea(event.x, event.y)) {
            if (visibilities.dashboard && inTopPanel(panels.dashboard, event.x, event.y))
                root.noteDashboardInteraction();
            if (visibilities.utilities && inBottomPanel(panels.utilities, event.x, event.y))
                root.noteUtilitiesInteraction();
            if (visibilities.sidebar && inSidebarPanel(event.x, event.y))
                root.noteSidebarInteraction();
            if (popouts.hasCurrent && !popouts.isDetached && inPopoutPanel(event.x, event.y))
                root.notePopoutInteraction();
        }
        // Clicking outside a detached popout (and outside the bar) closes it
        if (popouts.isDetached && !inPopoutPanel(event.x, event.y) && !inBarArea(event.x, event.y))
            popouts.close();
    }
    function handlePointerLeave(): void {
        if (!osdShortcutActive) {
            root.panels.osd.hovered = false;
            if (visibilities.osd && !osdResizeGraceTimer.running)
                osdLeaveTimer.restart();
        }

        dashboardHoverInside = false;
        if (!dashboardShortcutActive && visibilities.dashboard) {
            if (!dashboardResizeGraceTimer.running && (!dashboardClickLatched || dashboardPointerVisitedAfterGrace) && !root.isTextInputFocused(panels.dashboard))
                dashboardLeaveTimer.restart();
        }

        utilitiesHoverInside = false;
        if (!utilitiesShortcutActive && visibilities.utilities) {
            if (!utilitiesResizeGraceTimer.running && (!utilitiesClickLatched || utilitiesPointerVisitedAfterGrace) && !root.isTextInputFocused(panels.utilities))
                utilitiesLeaveTimer.restart();
        }

        sidebarHoverIntentTimer.stop();
        sidebarHoverInside = false;
        _sidebarRevealHovered = false;
        if (!sidebarShortcutActive && visibilities.sidebar) {
            if (!sidebarResizeGraceTimer.running && (!sidebarClickLatched || sidebarPointerVisitedAfterGrace) && !root.isTextInputFocused(panels.sidebar))
                sidebarLeaveTimer.restart();
        }

        popoutsHoverInside = false;
        // Leaving the surface starts the close grace (RFC §4 rule 6);
        // an open tray submenu, active resize, or unvisited click-latch holds the popout.
        if (!popouts.currentName.startsWith("traymenu") || (popouts.current?.depth ?? 0) <= 1) {
            if (popoutsResizeGraceTimer.running || popouts.animating || (popoutsClickLatched && !popoutsPointerVisitedAfterGrace) || root.isTextInputFocused(panels.popouts)) {
                popouts.holdOpen();
            } else {
                if (popoutsClickLatched && popoutsPointerVisitedAfterGrace && popouts.intent === "hover") {
                    popoutsClickLatched = false;
                    popoutsPointerVisitedAfterGrace = false;
                    popouts.keyboardIntent = false;
                }
                popouts.hoverLeave();
                bar.closeTray();
            }
        }

        if (Config.bar.showOnHover && (!popouts.hasCurrent || (!popoutsResizeGraceTimer.running && !popouts.animating && !popoutsClickLatched))) {
            if ("hoveredEdge" in bar)
                bar.hoveredEdge = "";
            bar.isHovered = false;
        }
    }

    function _updateHoverAt(x: real, y: real): void {
        if (popouts.isDetached)
            return;

        // The visible bar wins over edge-panel hover regions: for top/bottom
        // bar layouts those regions would otherwise overlap the bar strip and
        // steal hover from bar popouts (audio, network, tray, ...).
        const inBar = inBarArea(x, y);
        const revealEdge = (!inBar && Config.bar.showOnHover) ? barRevealEdgeAt(x, y) : "";
        const inPopout = inPopoutPanel(x, y);

        // Show/clear bar hover state per edge, including when moving from a
        // bar onto another shell drawer inside this window.
        if (inBar) {
            if ("hoveredEdge" in bar && typeof bar.barAt === "function")
                bar.hoveredEdge = bar.barAt(x, y)?.position ?? "";
            if (!visibilities.bar && Config.bar.showOnHover)
                bar.isHovered = true;
        } else if (revealEdge !== "") {
            if ("hoveredEdge" in bar)
                bar.hoveredEdge = revealEdge;
            if (!visibilities.bar && Config.bar.showOnHover)
                bar.isHovered = true;
        } else if (!inPopout) {
            if ("hoveredEdge" in bar)
                bar.hoveredEdge = "";
            if (Config.bar.showOnHover && (!popouts.hasCurrent || (!popoutsResizeGraceTimer.running && !popouts.animating && !popoutsClickLatched)))
                bar.isHovered = false;
        }

        if (panels.sidebar.width === 0) {
            // Show osd on hover (bar area takes priority over edge panels)
            const showOsd = !inBar && inOsdPanel(x, y);
            _updateOsdHover(showOsd);

            // Smart edge hover intent for Sidebar (excluding top close zone, Utilities, OSD, Bar)
            if (!visibilities.sidebar) {
                const inReveal = !pressed && !sidebarShortcutActive && inSidebarRevealStrip(x, y);
                if (inReveal) {
                    if (!_sidebarRevealHovered && !sidebarHoverIntentTimer.running)
                        sidebarHoverIntentTimer.restart();
                } else {
                    sidebarHoverIntentTimer.stop();
                }
                _sidebarRevealHovered = inReveal;
            } else {
                sidebarHoverIntentTimer.stop();
            }
        } else {
            sidebarHoverIntentTimer.stop();
            _sidebarRevealHovered = false;
            const sidebarSameEdgeAsOsd = (Config.sidebar.edge === "left") === (Config.osd.edge === "left");
            const outOfSidebar = !sidebarSameEdgeAsOsd
                || (Config.sidebar.edge === "left" ? x > panels.x + panels.sidebar.width : x < width - panels.sidebar.width);
            // Show osd on hover (bar area takes priority over edge panels)
            const showOsd = !inBar && outOfSidebar && inOsdPanel(x, y);
            _updateOsdHover(showOsd);
        }

        // Hover hold / leave stability for Sidebar (mirrors Dashboard & Utilities)
        if (visibilities.sidebar) {
            const inSidebarArea = Config.sidebar.showOnHover && !inBar && (panels.sidebar.width > 0 ? inSidebarPanel(x, y) : inSidebarRevealStrip(x, y));
            if (!sidebarShortcutActive) {
                if (inSidebarArea) {
                    sidebarLeaveTimer.stop();
                    if (sidebarClickLatched && !sidebarResizeGraceTimer.running)
                        sidebarPointerVisitedAfterGrace = true;
                } else if (sidebarHoverInside || (sidebarClickLatched && sidebarPointerVisitedAfterGrace)) {
                    if (!sidebarResizeGraceTimer.running && !root.isTextInputFocused(panels.sidebar)) {
                        if (!sidebarClickLatched || sidebarPointerVisitedAfterGrace)
                            sidebarLeaveTimer.restart();
                    }
                }
            } else if (inSidebarArea) {
                sidebarShortcutActive = false;
            }
            sidebarHoverInside = inSidebarArea;
        } else {
            sidebarHoverInside = false;
        }

        // Show launcher on hover
        if (Config.launcher.showOnHover && Config.launcher.edge !== "center") {
            if (!visibilities.launcher && !inBar && inLauncherPanel(x, y))
                visibilities.launcher = true;
        }

        // Show dashboard on hover (bar area takes priority). Edge
        // triggered: only a fresh enter opens, only a leave closes, so
        // Escape/shortcut dismissal survives a parked mouse.
        const inDashboardArea = Config.dashboard.showOnHover && !inBar && inTopPanel(panels.dashboard, x, y);

        if (!dashboardShortcutActive) {
            if (inDashboardArea) {
                dashboardLeaveTimer.stop();
                if (dashboardClickLatched && !dashboardResizeGraceTimer.running)
                    dashboardPointerVisitedAfterGrace = true;
                if (!dashboardHoverInside) {
                    root._dashboardOpeningByHover = true;
                    visibilities.dashboard = true;
                }
            } else if (visibilities.dashboard && (dashboardHoverInside || dashboardClickLatched)) {
                const d = panels.dashboard;
                const farOutside = x < panels.x + d.x - 64 || x > panels.x + d.x + d.width + 64 || y > panels.y + d.y + Math.max(d.height, 260) + 64;
                if (dashboardClickLatched && farOutside) {
                    dashboardClickLatched = false;
                    dashboardPointerVisitedAfterGrace = false;
                }
                if (!dashboardResizeGraceTimer.running && !root.isTextInputFocused(panels.dashboard)) {
                    if (!dashboardClickLatched || dashboardPointerVisitedAfterGrace)
                        dashboardLeaveTimer.restart();
                }
            }
        } else if (inDashboardArea) {
            // If hovering over dashboard area while in shortcut mode, transition to hover control
            dashboardShortcutActive = false;
        }
        dashboardHoverInside = inDashboardArea;

        // Show utilities on hover (bar area takes priority). Edge
        // triggered like the dashboard above: explicit dismissal
        // survives a parked mouse; only fresh hover reopens.
        const inUtilitiesArea = Config.utilities.showOnHover && !inBar && inBottomPanel(panels.utilities, x, y);

        if (!utilitiesShortcutActive) {
            if (inUtilitiesArea) {
                utilitiesLeaveTimer.stop();
                if (utilitiesClickLatched && !utilitiesResizeGraceTimer.running)
                    utilitiesPointerVisitedAfterGrace = true;
                if (!utilitiesHoverInside) {
                    root._utilitiesOpeningByHover = true;
                    visibilities.utilities = true;
                }
            } else if (visibilities.utilities && (utilitiesHoverInside || (utilitiesClickLatched && utilitiesPointerVisitedAfterGrace))) {
                if (!utilitiesResizeGraceTimer.running && !root.isTextInputFocused(panels.utilities)) {
                    if (!utilitiesClickLatched || utilitiesPointerVisitedAfterGrace)
                        utilitiesLeaveTimer.restart();
                }
            }
        } else if (inUtilitiesArea) {
            // If hovering over utilities area while in shortcut mode, transition to hover control
            utilitiesShortcutActive = false;
        }
        utilitiesHoverInside = inUtilitiesArea;

        // Popouts on hover: the bar resolves the trigger (with the 120 ms
        // intent delay); inside the surface or the bridged gap the popout
        // holds; anywhere else the 240 ms close grace runs (unless actively
        // resizing or click-latched).
        if (inBarArea(x, y)) {
            if (popoutsClickLatched && popouts.intent === "hover" && !popoutsResizeGraceTimer.running && !popouts.animating) {
                popoutsClickLatched = false;
                popoutsPointerVisitedAfterGrace = false;
            }
            bar.checkPopout(x, y);
        } else if (inPopoutPanel(x, y)) {
            popoutsHoverInside = true;
            if (popoutsClickLatched && !popoutsResizeGraceTimer.running && !popouts.animating)
                popoutsPointerVisitedAfterGrace = true;
            popouts.holdOpen();
        } else if (!popouts.currentName.startsWith("traymenu") || (popouts.current?.depth ?? 0) <= 1) {
            popoutsHoverInside = false;
            if (popoutsResizeGraceTimer.running || popouts.animating || (popoutsClickLatched && !popoutsPointerVisitedAfterGrace) || root.isTextInputFocused(panels.popouts)) {
                popouts.holdOpen();
            } else {
                if (popoutsClickLatched && popoutsPointerVisitedAfterGrace && popouts.intent === "hover") {
                    popoutsClickLatched = false;
                    popoutsPointerVisitedAfterGrace = false;
                    popouts.keyboardIntent = false;
                }
                popouts.hoverLeave();
                bar.closeTray();
            }
        }
    }

    onPositionChanged: event => {
        if (popouts.isDetached || !pressed)
            return;

        const x = event.x;
        const y = event.y;
        const dragX = x - dragStart.x;
        const dragY = y - dragStart.y;

        // Show/hide bar on drag (cross-axis drag from the bar's edge)
        if (inBarArea(dragStart.x, dragStart.y) || (!bar.shouldBeVisible && inBarRevealArea(dragStart.x, dragStart.y))) {
            const dragEdge = (bar.barAt(dragStart.x, dragStart.y) ?? bar.primary)?.position ?? "left";
            const crossDrag = dragEdge === "left" ? dragX : dragEdge === "right" ? -dragX : dragEdge === "top" ? dragY : -dragY;
            if (crossDrag > Config.bar.dragThreshold)
                visibilities.bar = true;
            else if (crossDrag < -Config.bar.dragThreshold)
                visibilities.bar = false;
        }

        const sidebarIsLeft = Config.sidebar.edge === "left";
        const sidebarInwardDrag = sidebarIsLeft ? dragX : -dragX;

        if (panels.sidebar.width === 0) {
            const showSidebar = sidebarIsLeft
                ? dragStart.x < panels.x + panels.sidebar.x + Math.max(Config.border.thickness, 12)
                : dragStart.x > panels.x + panels.sidebar.x;

            // Show/hide session on drag
            if (inRightPanel(panels.session, dragStart.x, dragStart.y) && withinPanelHeight(panels.session, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    visibilities.session = true;
                else if (dragX > Config.session.dragThreshold)
                    visibilities.session = false;

                // Show sidebar on drag if in session area and session is nearly fully visible
                if (!sidebarIsLeft && showSidebar && panels.session.width >= panels.session.nonAnimWidth && dragX < -Config.sidebar.dragThreshold)
                    visibilities.sidebar = true;
            } else if (showSidebar && sidebarInwardDrag > Config.sidebar.dragThreshold) {
                // Show sidebar on drag if not in session area
                visibilities.sidebar = true;
            }
        } else {
            const outOfSidebar = sidebarIsLeft ? true : (x < width - panels.sidebar.width);

            // Show/hide session on drag
            if (outOfSidebar && inRightPanel(panels.session, dragStart.x, dragStart.y) && withinPanelHeight(panels.session, x, y)) {
                if (dragX < -Config.session.dragThreshold)
                    visibilities.session = true;
                else if (dragX > Config.session.dragThreshold)
                    visibilities.session = false;
            }

            // Hide sidebar on drag
            if (inSidebarPanel(dragStart.x, dragStart.y) && sidebarInwardDrag < -Config.sidebar.dragThreshold)
                visibilities.sidebar = false;
        }

        // Show/hide launcher on drag if hover is disabled
        if (!Config.launcher.showOnHover && Config.launcher.edge !== "center" && inLauncherPanel(dragStart.x, dragStart.y) && withinPanelWidth(panels.launcher, x, y)) {
            const openDrag = Config.launcher.edge === "top" ? dragY : -dragY;
            if (openDrag > Config.launcher.dragThreshold)
                visibilities.launcher = true;
            else if (openDrag < -Config.launcher.dragThreshold)
                visibilities.launcher = false;
        }

        // Show/hide dashboard on drag (for touchscreen devices)
        if (inTopPanel(panels.dashboard, dragStart.x, dragStart.y) && withinPanelWidth(panels.dashboard, x, y)) {
            if (dragY > Config.dashboard.dragThreshold)
                visibilities.dashboard = true;
            else if (dragY < -Config.dashboard.dragThreshold)
                visibilities.dashboard = false;
        }
    }

    // Passive pointer observer above panel controls: records clicks inside
    // hover-opened drawers/popouts even when child MouseAreas consume them.
    Item {
        anchors.fill: parent
        z: 999

        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: {
                if (!active)
                    return;
                const p = parent.mapToItem(root, point.position.x, point.position.y);
                if (!root.inBarArea(p.x, p.y)) {
                    if (root.visibilities.dashboard && root.inTopPanel(root.panels.dashboard, p.x, p.y))
                        root.noteDashboardInteraction();
                    if (root.visibilities.utilities && root.inBottomPanel(root.panels.utilities, p.x, p.y))
                        root.noteUtilitiesInteraction();
                    if (root.visibilities.sidebar && root.inSidebarPanel(p.x, p.y))
                        root.noteSidebarInteraction();
                    if (root.popouts.hasCurrent && !root.popouts.isDetached && root.inPopoutPanel(p.x, p.y))
                        root.notePopoutInteraction();
                }
            }
        }
    }

    // One-shot non-repeating timers (zero idle cost when closed).
    Timer {
        id: dashboardResizeGraceTimer

        repeat: false
        running: false
        interval: 500
        onTriggered: root._onDashboardGraceExpired()
    }

    Timer {
        id: dashboardLeaveTimer

        repeat: false
        running: false
        interval: 220
        onTriggered: root._commitDashboardHoverLeave()
    }

    Timer {
        id: utilitiesResizeGraceTimer

        repeat: false
        running: false
        interval: 500
        onTriggered: root._onUtilitiesGraceExpired()
    }

    Timer {
        id: utilitiesLeaveTimer

        repeat: false
        running: false
        interval: 220
        onTriggered: root._commitUtilitiesHoverLeave()
    }

    Timer {
        id: popoutsResizeGraceTimer

        repeat: false
        running: false
        interval: 500
        onTriggered: root._onPopoutGraceExpired()
    }

    Timer {
        id: osdResizeGraceTimer

        repeat: false
        running: false
        interval: 450
        onTriggered: root._onOsdGraceExpired()
    }

    Timer {
        id: osdLeaveTimer

        repeat: false
        running: false
        interval: 220
        onTriggered: root._commitOsdHoverLeave()
    }

    Timer {
        id: sidebarHoverIntentTimer

        repeat: false
        running: false
        interval: Math.max(0, Config.sidebar.hoverIntentMs)
        onTriggered: {
            if (!root.pressed && root._pointerInSidebarRevealStrip() && !root.visibilities.sidebar && Config.sidebar.enabled && Config.sidebar.showOnHover) {
                root._sidebarOpeningByHover = true;
                root.sidebarHoverInside = true;
                root.visibilities.sidebar = true;
            }
        }
    }

    Timer {
        id: sidebarResizeGraceTimer

        repeat: false
        running: false
        interval: 500
        onTriggered: root._onSidebarGraceExpired()
    }

    Timer {
        id: sidebarLeaveTimer

        repeat: false
        running: false
        interval: 260
        onTriggered: root._commitSidebarHoverLeave()
    }

    Connections {
        target: root.panels.sidebar
        ignoreUnknownSignals: true

        function onWidthChanged(): void {
            const w = root.panels.sidebar.width;
            if (Math.abs(w - root._sidebarLastW) >= 1) {
                root._sidebarLastW = w;
                root.noteSidebarResize();
            }
        }
        function onHeightChanged(): void {
            const h = root.panels.sidebar.height;
            if (Math.abs(h - root._sidebarLastH) >= 1) {
                root._sidebarLastH = h;
                root.noteSidebarResize();
            }
        }
    }

    Connections {
        target: root.panels.utilities
        ignoreUnknownSignals: true

        function onWidthChanged(): void {
            const w = root.panels.utilities.width;
            if (Math.abs(w - root._utilitiesLastW) >= 1) {
                root._utilitiesLastW = w;
                root.noteUtilitiesResize();
            }
        }
        function onHeightChanged(): void {
            const h = root.panels.utilities.height;
            if (Math.abs(h - root._utilitiesLastH) >= 1) {
                root._utilitiesLastH = h;
                root.noteUtilitiesResize();
            }
        }
        function onImplicitHeightChanged(): void {
            root.noteUtilitiesResize();
        }
        function onInteracted(): void {
            root.noteUtilitiesInteraction();
        }
    }

    Connections {
        target: root.panels.dashboard
        ignoreUnknownSignals: true

        function onWidthChanged(): void {
            const w = root.panels.dashboard.width;
            if (Math.abs(w - root._dashboardLastW) >= 1) {
                root._dashboardLastW = w;
                root.noteDashboardResize();
            }
        }
        function onHeightChanged(): void {
            const h = root.panels.dashboard.height;
            if (Math.abs(h - root._dashboardLastH) >= 1) {
                root._dashboardLastH = h;
                root.noteDashboardResize();
            }
        }
        function onImplicitWidthChanged(): void {
            root.noteDashboardResize();
        }
        function onImplicitHeightChanged(): void {
            root.noteDashboardResize();
        }
    }

    Connections {
        target: root.panels.dashboard?.dashState ?? null
        ignoreUnknownSignals: true

        function onCurrentTabChanged(): void {
            root.noteDashboardInteraction();
        }
        function onCurrentTabKeyChanged(): void {
            root.noteDashboardInteraction();
        }
    }

    Connections {
        target: root.panels.osd
        ignoreUnknownSignals: true

        function onWidthChanged(): void {
            const w = root.panels.osd.width;
            if (Math.abs(w - root._osdLastW) >= 1) {
                root._osdLastW = w;
                if (root.visibilities.osd) {
                    osdLeaveTimer.stop();
                    osdResizeGraceTimer.restart();
                }
            }
        }
        function onHeightChanged(): void {
            const h = root.panels.osd.height;
            if (Math.abs(h - root._osdLastH) >= 1) {
                root._osdLastH = h;
                if (root.visibilities.osd) {
                    osdLeaveTimer.stop();
                    osdResizeGraceTimer.restart();
                }
            }
        }
    }

    Connections {
        target: root.popouts
        ignoreUnknownSignals: true

        function onHasCurrentChanged(): void {
            if (root.popouts.hasCurrent) {
                root._popoutsLastW = root.popouts.width;
                root._popoutsLastH = root.popouts.height;
                root._popoutsLastPrefW = root.popouts.preferredWidth;
                root._popoutsLastPrefH = root.popouts.preferredHeight;
                root.notePopoutResize();
            } else {
                root.popoutsHoverInside = false;
                root.popoutsClickLatched = false;
                root.popoutsPointerVisitedAfterGrace = false;
                popoutsResizeGraceTimer.stop();
                if (!root._pointerHovered && Config.bar.showOnHover)
                    root.bar.isHovered = false;
            }
        }
        function onCurrentNameChanged(): void {
            if (root.popouts.hasCurrent)
                root.notePopoutResize();
        }
        function onWidthChanged(): void {
            const w = root.popouts.width;
            if (Math.abs(w - root._popoutsLastW) >= 1) {
                root._popoutsLastW = w;
                root.notePopoutResize();
            }
        }
        function onHeightChanged(): void {
            const h = root.popouts.height;
            if (Math.abs(h - root._popoutsLastH) >= 1) {
                root._popoutsLastH = h;
                root.notePopoutResize();
            }
        }
        function onPreferredWidthChanged(): void {
            const w = root.popouts.preferredWidth;
            if (Math.abs(w - root._popoutsLastPrefW) >= 1) {
                root._popoutsLastPrefW = w;
                root.notePopoutResize();
            }
        }
        function onPreferredHeightChanged(): void {
            const h = root.popouts.preferredHeight;
            if (Math.abs(h - root._popoutsLastPrefH) >= 1) {
                root._popoutsLastPrefH = h;
                root.notePopoutResize();
            }
        }
    }

    // Monitor individual visibility changes. mouseX/mouseY go stale once the
    // pointer leaves through a region outside the input mask, so a flag flip
    // only counts as hover when the pointer is actually over this surface.
    Connections {
        target: root.visibilities

        function onLauncherChanged() {
            // If launcher is hidden, clear shortcut flags for dashboard and OSD
            if (!root.visibilities.launcher) {
                root.dashboardShortcutActive = false;
                root.osdShortcutActive = false;
                root.utilitiesShortcutActive = false;

                // Also hide dashboard and OSD if they're not being hovered
                const inDashboardArea = root._pointerHovered && root.inTopPanel(root.panels.dashboard, root._pointerX, root._pointerY);
                const inOsdArea = root._pointerHovered && root.inOsdPanel(root._pointerX, root._pointerY);

                if (!inDashboardArea && !root.dashboardClickLatched && !dashboardResizeGraceTimer.running) {
                    root.visibilities.dashboard = false;
                }
                if (!inOsdArea && !osdResizeGraceTimer.running) {
                    root.visibilities.osd = false;
                    root.panels.osd.hovered = false;
                }
            }
        }

        function onDashboardChanged() {
            if (root.visibilities.dashboard) {
                const openedByHover = root._dashboardOpeningByHover;
                root._dashboardOpeningByHover = false;
                root.dashboardClickLatched = false;
                root.dashboardPointerVisitedAfterGrace = false;
                dashboardLeaveTimer.stop();
                root._dashboardLastW = root.panels.dashboard.width;
                root._dashboardLastH = root.panels.dashboard.height;
                dashboardResizeGraceTimer.restart();
                // Dashboard became visible, immediately check if this should be shortcut mode
                const inDashboardArea = openedByHover || (root._pointerHovered && root.inTopPanel(root.panels.dashboard, root._pointerX, root._pointerY));
                if (!inDashboardArea) {
                    root.dashboardShortcutActive = true;
                    root.dashboardKeyboardIntent = true;
                }
            } else {
                // Dashboard hidden, clear shortcut, latch, and intent flags
                root._dashboardOpeningByHover = false;
                root.dashboardShortcutActive = false;
                root.dashboardKeyboardIntent = false;
                root.dashboardClickLatched = false;
                root.dashboardPointerVisitedAfterGrace = false;
                dashboardResizeGraceTimer.stop();
                dashboardLeaveTimer.stop();
            }
        }

        function onOsdChanged() {
            if (root.visibilities.osd) {
                osdLeaveTimer.stop();
                root._osdLastW = root.panels.osd.width;
                root._osdLastH = root.panels.osd.height;
                osdResizeGraceTimer.restart();
                // OSD became visible, immediately check if this should be shortcut mode
                const inOsdArea = root._pointerHovered && root.inOsdPanel(root._pointerX, root._pointerY);
                if (!inOsdArea) {
                    root.osdShortcutActive = true;
                }
            } else {
                // OSD hidden, clear shortcut flag and timers
                root.osdShortcutActive = false;
                osdResizeGraceTimer.stop();
                osdLeaveTimer.stop();
            }
        }

        function onUtilitiesChanged() {
            if (root.visibilities.utilities) {
                const openedByHover = root._utilitiesOpeningByHover;
                root._utilitiesOpeningByHover = false;
                root.utilitiesClickLatched = false;
                root.utilitiesPointerVisitedAfterGrace = false;
                utilitiesLeaveTimer.stop();
                root._utilitiesLastW = root.panels.utilities.width;
                root._utilitiesLastH = root.panels.utilities.height;
                utilitiesResizeGraceTimer.restart();
                // Utilities became visible, immediately check if this should be shortcut mode
                const inUtilitiesArea = openedByHover || (root._pointerHovered && root.inBottomPanel(root.panels.utilities, root._pointerX, root._pointerY));
                if (!inUtilitiesArea) {
                    root.utilitiesShortcutActive = true;
                    root.utilitiesKeyboardIntent = true;
                }
            } else {
                // Utilities hidden, clear shortcut, latch, and intent flags
                root._utilitiesOpeningByHover = false;
                root.utilitiesShortcutActive = false;
                root.utilitiesKeyboardIntent = false;
                root.utilitiesClickLatched = false;
                root.utilitiesPointerVisitedAfterGrace = false;
                utilitiesResizeGraceTimer.stop();
                utilitiesLeaveTimer.stop();
            }
        }

        function onSidebarChanged() {
            if (root.visibilities.sidebar) {
                const openedByHover = root._sidebarOpeningByHover;
                root._sidebarOpeningByHover = false;
                root.sidebarClickLatched = false;
                root.sidebarPointerVisitedAfterGrace = false;
                sidebarLeaveTimer.stop();
                sidebarHoverIntentTimer.stop();
                root._sidebarLastW = root.panels.sidebar.width;
                root._sidebarLastH = root.panels.sidebar.height;
                sidebarResizeGraceTimer.restart();
                if (!openedByHover) {
                    root.sidebarShortcutActive = true;
                    root.sidebarKeyboardIntent = true;
                } else {
                    root.sidebarHoverInside = true;
                }
            } else {
                root._sidebarOpeningByHover = false;
                root.sidebarShortcutActive = false;
                root.sidebarKeyboardIntent = false;
                root.sidebarHoverInside = false;
                root.sidebarClickLatched = false;
                root.sidebarPointerVisitedAfterGrace = false;
                root._sidebarRevealHovered = root._pointerHovered && root.inSidebarRevealStrip(root._pointerX, root._pointerY);
                sidebarHoverIntentTimer.stop();
                sidebarResizeGraceTimer.stop();
                sidebarLeaveTimer.stop();
            }
        }
    }
}
