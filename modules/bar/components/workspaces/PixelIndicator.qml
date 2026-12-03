pragma ComponentBehavior: Bound

import Quickshell
import qs.components
import qs.components.motion
import qs.services
import qs.config
import QtQuick

// "Pixel" face for the active workspace (bar.workspaces.face === "pixel").
// Retro stepped arcade frame with 0 px corners, 2 px crisp border, and a
// stepped corner pixel pip that snaps cleanly between cells. Zero idle cost.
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
        : Choreography.quick

    readonly property Item target: currentWsIdx >= 0 && workspaces.count > 0 ? workspaces.itemAt(currentWsIdx) : null

    property Item landing: null
    property real fromStart: 0
    property real fromEnd: 0
    property real pStart: 1
    property real pEnd: 1

    readonly property real toStart: landing ? (vertical ? landing.y : landing.x) : 0
    readonly property real toEnd: toStart + (landing?.size ?? 0)
    // Quantize travel to 2 px pixel steps during movement for crisp arcade feel.
    readonly property real startEdge: Math.round((fromStart + (toStart - fromStart) * pStart) / 2) * 2
    readonly property real endEdge: Math.round((fromEnd + (toEnd - fromEnd) * pEnd) / 2) * 2
    readonly property real length: Math.max(0, endEdge - startEdge)

    readonly property color pixelAccent: root.receded ? root.tone.inkMuted : root.tone.signal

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
    radius: 0 // fixed: pixel arcade corners
    antialiasing: false
    color: root.clear ? "transparent" : (root.receded ? Qt.alpha(Signal.palette.raised, 0.45) : Qt.tint(Signal.palette.raised, Qt.alpha(root.pixelAccent, 0.22)))
    border.width: 2
    border.color: root.pixelAccent

    // Stepped 3x3 arcade corner pixel highlight.
    Rectangle {
        x: 2
        y: 2
        width: 3
        height: 3
        radius: 0 // fixed: pixel arcade pip
        antialiasing: false
        color: root.pixelAccent
    }

    Rectangle {
        x: parent.width - 5
        y: parent.height - 5
        width: 3
        height: 3
        radius: 0 // fixed: pixel arcade pip
        antialiasing: false
        color: root.pixelAccent
    }

    ParallelAnimation {
        id: travel

        NumberAnimation {
            id: startAnim

            target: root
            property: "pStart"
            to: 1
            easing.type: Easing.Linear
        }

        NumberAnimation {
            id: endAnim

            target: root
            property: "pEnd"
            to: 1
            easing.type: Easing.Linear
        }
    }
}
