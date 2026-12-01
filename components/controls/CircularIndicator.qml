import ".."
import qs.components.motion
import qs.services
import qs.config
import Hornero.Internal
import QtQuick
import QtQuick.Templates

BusyIndicator {
    id: root

    enum AnimType {
        Advance = 0,
        Retreat
    }

    enum AnimState {
        Stopped,
        Running,
        Completing
    }

    property real implicitSize: Appearance.font.size.normal * 3
    property real strokeWidth: Appearance.padding.small * 0.8
    property color fgColour: Signal.palette.signal
    property color bgColour: Signal.palette.cueWell

    property alias type: manager.indeterminateAnimationType
    readonly property alias progress: manager.progress

    property real internalStrokeWidth: strokeWidth
    property int animState

    padding: 0
    implicitWidth: implicitSize
    implicitHeight: implicitSize

    Component.onCompleted: {
        if (running) {
            running = false;
            running = true;
        }
    }

    onRunningChanged: {
        if (running) {
            completeAnim.stop();
            manager.completeEndProgress = 0;
            animState = CircularIndicator.Running;
        } else {
            if (animState == CircularIndicator.Running) {
                animState = CircularIndicator.Completing;
                // Started explicitly, not via a `running:` binding on
                // animState: onFinished flips animState to Stopped, and
                // a binding that starts the animation from the very
                // property its own finish handler mutates is reported
                // as a binding loop (seen with a 0 effective duration).
                // An explicitly started animation also keeps running
                // while the indicator is invisible, so Completing
                // always reaches Stopped instead of leaving a frozen
                // arc painted when the indicator becomes visible again.
                completeAnim.restart();
            }
        }
    }

    states: State {
        name: "stopped"
        when: !root.running

        PropertyChanges {
            root.opacity: 0
            root.internalStrokeWidth: root.strokeWidth / 3
        }
    }

    transitions: Transition {
        Anim {
            properties: "opacity,internalStrokeWidth"
            duration: Choreography.effectiveDuration(manager.completeEndDuration)
        }
    }

    contentItem: CircularProgress {
        anchors.fill: parent
        strokeWidth: root.internalStrokeWidth
        fgColour: root.fgColour
        bgColour: root.bgColour
        padding: root.padding
        rotation: manager.rotation
        startAngle: manager.startFraction * 360
        value: manager.endFraction - manager.startFraction
    }

    CircularIndicatorManager {
        id: manager
    }

    NumberAnimation {
        running: root.visible && root.animState !== CircularIndicator.Stopped && !Choreography.reducedMotion
        loops: Animation.Infinite
        target: manager
        property: "progress"
        from: 0
        to: 1
        // Never a 0 duration: an infinite animation at 0 freezes on
        // its first frame instead of spinning (duration scale 0).
        duration: Math.max(1, Choreography.effectiveDuration(manager.duration))
    }

    NumberAnimation {
        id: completeAnim

        target: manager
        property: "completeEndProgress"
        from: 0
        to: 1
        // Never a 0 duration (reduced/off levels): a 0-duration
        // animation finishes synchronously inside the state change
        // that started it, which Qt reports as a binding loop and
        // can leave the arc frozen at its completing fraction.
        duration: Math.max(1, Choreography.effectiveDuration(manager.completeEndDuration))
        onFinished: {
            if (root.animState === CircularIndicator.Completing)
                root.animState = CircularIndicator.Stopped;
        }
    }
}
