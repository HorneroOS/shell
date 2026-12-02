pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// "Trace" face for the active workspace (bar.workspaces.face === "trace").
// Draws a continuous 1 px telemetry hairline rail across the workspace strip
// with crisp occupied ticks and a spring-travelling luminous Signal active node.
// Zero idle cost: no timers, no infinite animations, no shaders; all motion
// stops while hidden and snaps cleanly under reduced motion.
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

    readonly property bool springMotion: Choreography.morph && root.visible
    readonly property bool quickMotion: !Choreography.morph && Choreography.animated && !Appearance.anim.reduced && root.visible

    readonly property Item target: currentWsIdx >= 0 && workspaces.count > 0 ? workspaces.itemAt(currentWsIdx) : null

    property Item landing: null
    property real fromStart: 0
    property real fromEnd: 0
    property real pStart: 1
    property real pEnd: 1
    property int dir: 1

    readonly property real toStart: landing ? (vertical ? landing.y : landing.x) : 0
    readonly property real toEnd: toStart + (landing?.size ?? 0)
    readonly property real startEdge: fromStart + (toStart - fromStart) * pStart
    readonly property real endEdge: fromEnd + (toEnd - fromEnd) * pEnd
    readonly property real length: Math.max(0, endEdge - startEdge)
    readonly property real restLength: toEnd - toStart

    function _stopMotion(): void {
        leadSpring.stop();
        trailSpring.stop();
        quickAnim.stop();
    }

    function retarget(): void {
        if (!root.target)
            return;
        if (!root.landing || Appearance.anim.reduced || !root.visible || (!root.springMotion && !root.quickMotion)) {
            _stopMotion();
            root.landing = root.target;
            root.fromStart = root.toStart;
            root.fromEnd = root.toEnd;
            root.pStart = 1;
            root.pEnd = 1;
            return;
        }
        const s = root.startEdge;
        const e = root.endEdge;
        _stopMotion();
        root.fromStart = s;
        root.fromEnd = e;
        root.pStart = 0;
        root.pEnd = 0;
        root.landing = root.target;
        root.dir = (root.toStart + root.toEnd) >= (s + e) ? 1 : -1;
        if (root.springMotion) {
            const forward = root.dir > 0;
            leadSpring.property = forward ? "pEnd" : "pStart";
            trailSpring.property = forward ? "pStart" : "pEnd";
            leadSpring.start();
            trailSpring.start();
        } else {
            quickAnim.start();
        }
    }

    onTargetChanged: retarget()
    Component.onCompleted: retarget()
    onVisibleChanged: {
        if (!visible)
            _stopMotion();
        else
            retarget();
    }

    x: vertical ? 0 : startEdge + cells.x
    y: vertical ? startEdge + cells.y : 0
    implicitWidth: vertical ? root.crossSize - root.inset * 2 : length
    implicitHeight: vertical ? length : root.crossSize - root.inset * 2
    radius: Appearance.rounding.small
    color: root.clear ? "transparent" : (root.receded ? Qt.alpha(Signal.palette.raised, 0.45) : Qt.tint(Signal.palette.raised, Qt.alpha(root.tone.signal, 0.2)))

    SpringAnimation {
        id: leadSpring

        target: root
        property: "pEnd"
        to: 1
        spring: 4.8
        damping: 0.62
        epsilon: 0.005
    }

    SpringAnimation {
        id: trailSpring

        target: root
        property: "pStart"
        to: 1
        spring: 3.4
        damping: 0.66
        epsilon: 0.005
    }

    ParallelAnimation {
        id: quickAnim

        NumberAnimation {
            target: root
            property: "pStart"
            to: 1
            duration: Choreography.quick
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.standard
        }

        NumberAnimation {
            target: root
            property: "pEnd"
            to: 1
            duration: Choreography.quick
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Choreography.curves.standard
        }
    }

    // Continuous telemetry hairline rail spanning all workspace cells.
    Item {
        id: railScope

        readonly property real railPos: root.vertical
            ? (root.edge === "right" ? root.tickGap + 1 : root.width - root.tickGap - 2)
            : (root.edge === "bottom" ? root.tickGap + 1 : root.height - root.tickGap - 2)

        x: root.vertical ? 0 : (root.cells.x - root.x)
        y: root.vertical ? (root.cells.y - root.y) : 0
        width: root.vertical ? root.width : root.cells.width
        height: root.vertical ? root.cells.height : root.height
        z: 1

        Rectangle {
            x: root.vertical ? railScope.railPos : 2
            y: root.vertical ? 2 : railScope.railPos
            width: root.vertical ? 1 : Math.max(0, railScope.width - 4)
            height: root.vertical ? Math.max(0, railScope.height - 4) : 1
            color: Qt.alpha(root.tone.ruleStrong, 0.55)
        }

        Repeater {
            model: root.workspaces.count

            Rectangle {
                required property int index
                readonly property Item cell: root.workspaces.itemAt(index)

                visible: !!cell && cell.visible && (cell.isOccupied || cell.isUrgent) && !cell.isActive
                x: root.vertical ? Math.round(railScope.railPos - 1) : Math.round((cell?.x ?? 0) + (cell?.width ?? 0) * 0.5 - 1.5)
                y: root.vertical ? Math.round((cell?.y ?? 0) + (cell?.height ?? 0) * 0.5 - 1.5) : Math.round(railScope.railPos - 1)
                width: 3
                height: 3
                radius: 1 // fixed: 3 px telemetry occupied node marker
                color: cell?.isUrgent ? root.tone.alert : root.tone.inkMuted
            }
        }
    }

    // Luminous Signal active node riding along the telemetry rail.
    Rectangle {
        id: traceNode

        visible: !!root.target
        readonly property real nodeSpan: root.clear ? root.restLength : Math.max(8, Math.round(root.restLength * 0.48))
        readonly property real nodeCenterOffset: Math.max(0, (root.length - nodeSpan) * 0.5)

        width: root.vertical ? 4 : nodeSpan
        height: root.vertical ? nodeSpan : 4
        x: root.vertical ? (root.edge === "right" ? root.tickGap : root.width - 4 - root.tickGap) : Math.round(nodeCenterOffset)
        y: root.vertical ? Math.round(nodeCenterOffset) : (root.edge === "bottom" ? root.tickGap : root.height - 4 - root.tickGap)
        radius: 2 // fixed: 4 px trace telemetry node pill
        color: root.receded ? root.tone.inkMuted : root.tone.signal
        z: 2

        Behavior on color {
            CAnim {}
        }
    }
}
