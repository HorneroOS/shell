pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// "Cozy" face for the active workspace (bar.workspaces.face === "cozy").
// Warm rounded pill capsule with a soft tinted fill and subtle warm inner glow
// ring that glides organically between cells. Zero idle cost, no timers, no shaders.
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

    readonly property real toStart: landing ? (vertical ? landing.y : landing.x) : 0
    readonly property real toEnd: toStart + (landing?.size ?? 0)
    readonly property real startEdge: fromStart + (toStart - fromStart) * pStart
    readonly property real endEdge: fromEnd + (toEnd - fromEnd) * pEnd
    readonly property real length: Math.max(0, endEdge - startEdge)

    function _stopMotion(): void {
        startSpring.stop();
        endSpring.stop();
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
        if (root.springMotion) {
            startSpring.start();
            endSpring.start();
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
    radius: Math.min(width, height) / 2
    color: root.clear
        ? Qt.alpha(root.tone.signal, root.receded ? 0.14 : 0.24)
        : (root.receded ? Qt.alpha(Signal.palette.raised, 0.55) : Qt.tint(Signal.palette.raised, Qt.alpha(root.tone.signal, 0.28)))
    border.width: 1
    border.color: root.receded ? Qt.alpha(root.tone.inkMuted, 0.4) : Qt.alpha(root.tone.signal, 0.72)

    // Warm ceramic ember dot anchored on the content-facing edge.
    Rectangle {
        readonly property int dotSize: 4

        width: dotSize
        height: dotSize
        radius: dotSize / 2
        color: root.receded ? root.tone.inkMuted : root.tone.signal
        anchors.horizontalCenter: root.vertical ? undefined : parent.horizontalCenter
        anchors.verticalCenter: root.vertical ? parent.verticalCenter : undefined
        anchors.bottom: !root.vertical && root.edge === "top" ? parent.bottom : undefined
        anchors.top: !root.vertical && root.edge === "bottom" ? parent.top : undefined
        anchors.right: root.vertical && root.edge === "left" ? parent.right : undefined
        anchors.left: root.vertical && root.edge === "right" ? parent.left : undefined
        anchors.margins: 2
    }

    SpringAnimation {
        id: startSpring

        target: root
        property: "pStart"
        to: 1
        spring: 3.8
        damping: 0.62
        epsilon: 0.005
    }

    SpringAnimation {
        id: endSpring

        target: root
        property: "pEnd"
        to: 1
        spring: 3.2
        damping: 0.58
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
}
