pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import QtQuick

Item {
    id: root

    required property ShellScreen screen
    required property var visibilities
    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    readonly property bool isTargetScreen: Compositor.isScreenFocused(root.screen)
        || (!Quickshell.screens.some(s => Compositor.isScreenFocused(s)) && Quickshell.screens[0] === root.screen)
    readonly property bool shouldBeActive: visibilities.osd && Config.osd.enabled && !(visibilities.utilities && Config.utilities.enabled)

    property real volume
    property bool muted
    property real sourceVolume
    property bool sourceMuted
    property real brightness

    // Which channel changed last: "out", "mic" or "bri" (Content draws
    // only this one).
    property string channel: "out"

    function show(channel: string): void {
        root.channel = channel;
        visibilities.osd = true;
        timer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        brightness = root.monitor?.brightness ?? 0;
    }

    function _syncRetained(): void {
        if (!shouldBeActive && width <= 0 && content.opacity <= 0)
            content.retained = false;
    }

    visible: width > 0 || content.opacity > 0
    implicitWidth: 0

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            content.retained = true;
        else
            _syncRetained();
    }
    onWidthChanged: _syncRetained()
    implicitHeight: content.implicitHeight

    states: State {
        name: "visible"
        when: root.shouldBeActive

        PropertyChanges {
            root.implicitWidth: content.implicitWidth
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            MotionAnim {
                target: root
                property: "implicitWidth"
                kind: "settle"
            }
        },
        Transition {
            from: "visible"
            to: ""

            MotionAnim {
                target: root
                property: "implicitWidth"
                kind: "exit"
                speed: "brief"
            }
        }
    ]

    Connections {
        target: Audio

        function onMutedChanged(): void {
            if (root.isTargetScreen) {
                if (Config.osd.enableVolume)
                    root.show("out");
            }
            root.muted = Audio.muted;
        }

        function onVolumeChanged(): void {
            if (root.isTargetScreen) {
                if (Config.osd.enableVolume)
                    root.show("out");
            }
            root.volume = Audio.volume;
        }

        function onSourceMutedChanged(): void {
            if (root.isTargetScreen) {
                if (Config.osd.enableMicrophone)
                    root.show("mic");
            }
            root.sourceMuted = Audio.sourceMuted;
        }

        function onSourceVolumeChanged(): void {
            if (root.isTargetScreen) {
                if (Config.osd.enableMicrophone)
                    root.show("mic");
            }
            root.sourceVolume = Audio.sourceVolume;
        }
    }

    Connections {
        target: root.monitor

        function onBrightnessChanged(): void {
            if (Config.osd.enableBrightness)
                root.show("bri");
            root.brightness = root.monitor?.brightness ?? 0;
        }
    }

    Timer {
        id: timer

        interval: Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.visibilities.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: Config.osd.edge === "left" ? undefined : parent.left
        anchors.right: Config.osd.edge === "left" ? parent.right : undefined

        // Spring pop-in animation on the content (scale gated on Choreography.morph)
        opacity: root.shouldBeActive ? 1 : 0
        scale: Choreography.morph ? (root.shouldBeActive ? 1 : 0.9) : 1.0
        onOpacityChanged: root._syncRetained()

        // Opacity never overshoots (§11): enter on open, exit on close.
        Behavior on opacity {
            NumberAnimation {
                duration: root.shouldBeActive ? Choreography.fadeIn : Choreography.fade
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.shouldBeActive ? Choreography.curves.enter : Choreography.curves.exit
            }
        }

        Behavior on scale {
            enabled: Choreography.morph
            MotionAnim {
                kind: "settleFast"
            }
        }

        // Kept alive until the collapse animation reaches zero width. Written
        // imperatively: binding `active` to `root.visible` (width > 0) closes
        // a loop through implicitWidth -> content.implicitWidth -> active.
        property bool retained: false
        active: root.shouldBeActive || retained

        sourceComponent: Content {
            monitor: root.monitor
            visibilities: root.visibilities
            volume: root.volume
            muted: root.muted
            sourceVolume: root.sourceVolume
            sourceMuted: root.sourceMuted
            brightness: root.brightness
            channel: root.channel
        }
    }
}
