pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// "Cockpit" face for the active workspace (bar.workspaces.face === "cockpit").
// Crisp bracketed aerospace instrumentation reticle hugging the active cell
// with smooth spring transition. Zero idle cost, no shaders, no timers.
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

    readonly property color reticleColor: root.receded ? root.tone.inkMuted : root.tone.signal
    readonly property int armLen: Math.max(4, Math.min(7, Math.floor(Math.min(width, height) * 0.28)))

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
    radius: Appearance.rounding.small
    color: root.clear ? "transparent" : (root.receded ? Qt.alpha(Signal.palette.raised, 0.45) : Qt.tint(Signal.palette.raised, Qt.alpha(root.tone.signal, 0.14)))

    SpringAnimation {
        id: startSpring

        target: root
        property: "pStart"
        to: 1
        spring: 5.2
        damping: 0.68
        epsilon: 0.005
    }

    SpringAnimation {
        id: endSpring

        target: root
        property: "pEnd"
        to: 1
        spring: 5.2
        damping: 0.68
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

    // Top-left reticle corner
    Item {
        anchors.fill: parent
        visible: !!root.target

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            width: root.armLen
            height: 2
            color: root.reticleColor
        }
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            width: 2
            height: root.armLen
            color: root.reticleColor
        }

        // Top-right reticle corner
        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            width: root.armLen
            height: 2
            color: root.reticleColor
        }
        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            width: 2
            height: root.armLen
            color: root.reticleColor
        }

        // Bottom-left reticle corner
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: root.armLen
            height: 2
            color: root.reticleColor
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 2
            height: root.armLen
            color: root.reticleColor
        }

        // Bottom-right reticle corner
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: root.armLen
            height: 2
            color: root.reticleColor
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: 2
            height: root.armLen
            color: root.reticleColor
        }
    }
}
