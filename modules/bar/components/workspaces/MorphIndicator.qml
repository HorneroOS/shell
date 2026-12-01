import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// Optional "Morph" face for the active workspace (bar.workspaces.face).
// Signal reading of the catalogue's MorphFace idea, clean-room: while the
// plate travels it stays a low-radius pill stretched across the passed
// cells; once it lands on exactly one cell its corners spring to a full
// capsule/circle. The spring is interruptible: a new target freezes the
// current edges and the current shapeBlend, then retargets from there,
// so rapid switches never snap or restart from a stale value.
//
// QML-only by design: the morph is a geometry + corner-radius
// interpolation over the existing PlateInk clip. A ShaderEffect would
// add a per-frame GPU pass and an offscreen surface for a shape the
// renderer already draws natively, so no GLSL is introduced.
//
// Motion profiles (Appearance.anim / Choreography):
//   full/standard (expressive, balanced): SpringAnimation 4.4/0.56.
//   performance: short NumberAnimation (Choreography.quick), no spring.
//   reduced / off (incl. system reduced motion): instant, no spatial morph.
// Zero idle: no timers, no infinite animations; every animation is
// started only by a workspace switch and stopped while hidden.
// Urgency never depends on this component: urgent cells keep their
// alert numeral, plate border and accessible name in Workspace/CellPlates.
StyledRect {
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
        let i = (activeWsId ?? 1) - 1;
        while (i < 0)
            i += Config.bar.workspaces.shown;
        return i % Config.bar.workspaces.shown;
    }

    readonly property bool morphSpring: Choreography.morph && root.visible
    readonly property bool morphShort: !Choreography.morph && Choreography.animated && !Appearance.anim.reduced && root.visible
    readonly property bool needleMorph: Config.bar.workspaces.activeTrail && Choreography.morph
    readonly property int leadDuration: needleMorph ? Choreography.settleFast : Choreography.medium
    readonly property int trailDuration: needleMorph ? Math.round(leadDuration * Math.max(1, Math.min(2.5, Config.bar.workspaces.trailRatio))) : leadDuration

    readonly property Item target: currentWsIdx >= 0 && workspaces.count > 0 ? workspaces.itemAt(currentWsIdx) : null

    property Item landing: null
    property real fromStart: 0
    property real fromEnd: 0
    property real pStart: 1
    property real pEnd: 1
    property int dir: 1

    // 0 = travelling pill, 1 = landed capsule/circle.
    property real shapeBlend: 1

    readonly property real toStart: landing ? (vertical ? landing.y : landing.x) : 0
    readonly property real toEnd: toStart + (landing?.size ?? 0)
    readonly property real startEdge: fromStart + (toStart - fromStart) * pStart
    readonly property real endEdge: fromEnd + (toEnd - fromEnd) * pEnd
    readonly property real length: Math.max(0, endEdge - startEdge)
    readonly property real restLength: toEnd - toStart
    readonly property real stretch: restLength > 0 ? Math.max(0, Math.min(1, (length - restLength) / restLength)) : 0

    function _setShape(targetBlend: real): void {
        shapeSpring.stop();
        shapeQuick.stop();
        if (!root.visible || Appearance.anim.reduced || (!root.morphSpring && !root.morphShort)) {
            root.shapeBlend = targetBlend;
            return;
        }
        if (root.morphSpring) {
            shapeSpring.to = targetBlend;
            shapeSpring.start();
        } else {
            shapeQuick.to = targetBlend;
            shapeQuick.start();
        }
    }

    function retarget(): void {
        if (!root.target)
            return;
        if (!root.landing || root.leadDuration <= 0 || !root.visible) {
            travel.stop();
            root.landing = root.target;
            root.fromStart = root.toStart;
            root.fromEnd = root.toEnd;
            root.pStart = 1;
            root.pEnd = 1;
            root._setShape(1);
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
        root.dir = (root.toStart + root.toEnd) >= (s + e) ? 1 : -1;
        const forward = root.dir > 0;
        startAnim.duration = forward ? root.trailDuration : root.leadDuration;
        endAnim.duration = forward ? root.leadDuration : root.trailDuration;
        const lead = Choreography.curves.settleFast;
        const trail = Choreography.curves.sweep;
        startAnim.easing.bezierCurve = !root.needleMorph ? Choreography.curves.standard : forward ? trail : lead;
        endAnim.easing.bezierCurve = !root.needleMorph ? Choreography.curves.standard : forward ? lead : trail;
        root._setShape(0);
        travel.start();
    }

    onTargetChanged: retarget()
    Component.onCompleted: retarget()
    onVisibleChanged: {
        if (!visible) {
            travel.stop();
            shapeSpring.stop();
            shapeQuick.stop();
        } else {
            retarget();
        }
    }

    x: vertical ? 0 : startEdge + cells.x
    y: vertical ? startEdge + cells.y : 0
    implicitWidth: vertical ? root.crossSize - root.inset * 2 : length
    implicitHeight: vertical ? length : root.crossSize - root.inset * 2
    radius: Appearance.rounding.small + Math.max(0, Math.min(width, height) / 2 - Appearance.rounding.small) * root.shapeBlend
    color: root.clear ? "transparent" : root.receded ? Signal.palette.raised : Qt.tint(Signal.palette.raised, Qt.alpha(root.tone.signal, 0.3))

    SpringAnimation {
        id: shapeSpring

        target: root
        property: "shapeBlend"
        spring: 4.4
        damping: 0.56
        epsilon: 0.01
    }

    NumberAnimation {
        id: shapeQuick

        target: root
        property: "shapeBlend"
        duration: Choreography.quick
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Choreography.curves.standard
    }

    ParallelAnimation {
        id: travel

        NumberAnimation {
            id: startAnim

            target: root
            property: "pStart"
            to: 1
            easing.type: Easing.BezierSpline
        }

        NumberAnimation {
            id: endAnim

            target: root
            property: "pEnd"
            to: 1
            easing.type: Easing.BezierSpline
        }

        onFinished: root._setShape(1)
    }

    Rectangle {
        id: tick

        readonly property real tickLength: root.clear ? root.restLength : Math.round(root.restLength / 2)
        readonly property real restPos: (root.length - tickLength) / 2
        readonly property real leadPos: root.dir > 0 ? root.length * 5 / 6 - tickLength / 2 : root.length / 6 - tickLength / 2
        readonly property real pos: Math.round(Math.max(0, Math.min(root.length - tickLength, restPos + (leadPos - restPos) * root.stretch)))

        width: root.vertical ? 2 : tickLength
        height: root.vertical ? tickLength : 2
        x: root.vertical ? (root.edge === "right" ? root.tickGap : root.width - 2 - root.tickGap) : pos
        y: root.vertical ? pos : (root.edge === "bottom" ? root.tickGap : root.height - 2 - root.tickGap)
        radius: 1 // fixed: 2 px tick end rounding, not a theme corner
        color: root.receded ? root.tone.inkMuted : root.tone.signal

        Behavior on color {
            CAnim {}
        }
    }
}
