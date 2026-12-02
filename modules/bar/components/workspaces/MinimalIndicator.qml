pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// "Minimal" face for the active workspace (bar.workspaces.face === "minimal").
// Ultra-clean high-contrast precision bar along the content edge with subtle
// occupied dot markers. Zero idle cost, no timers, no shaders.
Rectangle {
    id: root

    property var tone: ClearInk.neutral
    property bool clear: false
    property bool receded: false

    required property ShellScreen screen

    property int inset: 0
    property int crossSize: Density.inner
    readonly property int tickGap: clear ? 0 : 2

    required property var activeWsId
    required property Repeater workspaces
    required property Item cells

    property bool vertical: Config.bar.isVerticalFor(screen.name)
    property string edge: Config.bar.positionFor(screen.name)

    readonly property int currentWsIdx: {
        if (Compositor.isNiri) {
            for (let i = 0; i < workspaces.count; i++) {
                if (workspaces.itemAt(i)?.ws === activeWsId)
                    return i;
            }
            return -1;
        }
        if (activeWsId === null || activeWsId === undefined)
            return -1;
        let i = activeWsId - 1;
        while (i < 0)
            i += Config.bar.workspaces.shown;
        return i % Config.bar.workspaces.shown;
    }

    readonly property int moveDuration: (!root.visible || Appearance.anim.reduced || !Choreography.animated)
        ? 0
        : (Choreography.morph ? Choreography.settleFast : Choreography.quick)

    readonly property Item target: currentWsIdx >= 0 && workspaces.count > 0 ? workspaces.itemAt(currentWsIdx) : null

    property Item landing: null
    property real fromStart: 0
    property real fromEnd: 0
    property real pStart: 1
    property real pEnd: 1

    readonly property real toStart: landing ? (vertical ? landing.y : landing.x) : 0
    readonly property real toEnd: toStart + (landing?.size ?? 0)
    readonly property real startEdge: fromStart + (toStart - fromStart) * pStart
    readonly property real endEdge: fromEnd + (toEnd - fromEnd) * pEnd
    readonly property real length: Math.max(0, endEdge - startEdge)
    readonly property real restLength: toEnd - toStart

    function retarget(): void {
        if (!root.target)
            return;
        if (!root.landing || root.moveDuration <= 0) {
            travel.stop();
            root.landing = root.target;
            root.fromStart = root.toStart;
            root.fromEnd = root.toEnd;
            root.pStart = 1;
            root.pEnd = 1;
            return;
        }
        const s = root.startEdge;
        const e = root.endEdge;
        travel.stop();
        root.fromStart = s;
        root.fromEnd = e;
        root.pStart = 0;
        root.pEnd = 0;
        root.landing = root.target;
        startAnim.duration = root.moveDuration;
        endAnim.duration = root.moveDuration;
        travel.start();
    }

    onTargetChanged: retarget()
    Component.onCompleted: retarget()
    onVisibleChanged: {
        if (!visible)
            travel.stop();
        else
            retarget();
    }

    x: vertical ? 0 : startEdge + cells.x
    y: vertical ? startEdge + cells.y : 0
    implicitWidth: vertical ? root.crossSize - root.inset * 2 : length
    implicitHeight: vertical ? length : root.crossSize - root.inset * 2
    radius: Appearance.rounding.small
    color: root.clear ? "transparent" : (root.receded ? Qt.alpha(Signal.palette.raised, 0.35) : Qt.alpha(Signal.palette.raised, 0.55))

    ParallelAnimation {
        id: travel

        NumberAnimation {
            id: startAnim

            target: root
            property: "pStart"
            to: 1
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.settleFast
        }

        NumberAnimation {
            id: endAnim

            target: root
            property: "pEnd"
            to: 1
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.settleFast
        }
    }

    // Occupied inactive dot markers along the content-facing edge.
    Item {
        id: dotScope

        readonly property real dotEdgePos: root.vertical
            ? (root.edge === "right" ? root.tickGap : root.width - 3 - root.tickGap)
            : (root.edge === "bottom" ? root.tickGap : root.height - 3 - root.tickGap)

        x: root.vertical ? 0 : (root.cells.x - root.x)
        y: root.vertical ? (root.cells.y - root.y) : 0
        width: root.vertical ? root.width : root.cells.width
        height: root.vertical ? root.cells.height : root.height

        Repeater {
            model: root.workspaces.count

            Rectangle {
                required property int index
                readonly property Item cell: root.workspaces.itemAt(index)

                visible: !!cell && cell.visible && (cell.isOccupied || cell.isUrgent) && !cell.isActive
                x: root.vertical ? Math.round(dotScope.dotEdgePos) : Math.round((cell?.x ?? 0) + (cell?.width ?? 0) * 0.5 - 1.5)
                y: root.vertical ? Math.round((cell?.y ?? 0) + (cell?.height ?? 0) * 0.5 - 1.5) : Math.round(dotScope.dotEdgePos)
                width: 3
                height: 3
                radius: 1.5 // fixed: 3 px precision dot marker
                color: cell?.isUrgent ? root.tone.alert : root.tone.inkMuted
            }
        }
    }

    // Expanding precision marker on the active workspace cell.
    Rectangle {
        id: marker

        visible: !!root.target
        readonly property real markerLen: root.clear ? root.restLength : Math.max(8, Math.round(root.restLength * 0.62))
        readonly property real centerOffset: Math.max(0, (root.length - markerLen) * 0.5)

        width: root.vertical ? 2 : markerLen
        height: root.vertical ? markerLen : 2
        x: root.vertical ? (root.edge === "right" ? root.tickGap : root.width - 2 - root.tickGap) : Math.round(centerOffset)
        y: root.vertical ? Math.round(centerOffset) : (root.edge === "bottom" ? root.tickGap : root.height - 2 - root.tickGap)
        radius: 1 // fixed: 2 px precision marker rounding
        color: root.receded ? root.tone.inkMuted : root.tone.signal

        Behavior on color {
            CAnim {}
        }
    }
}
