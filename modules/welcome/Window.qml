pragma ComponentBehavior: Bound

import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.components.motion
import qs.modules.welcome
import qs.modules.welcome as WelcomeModule
import qs.modules.welcome.components
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

// Hornero Welcome 3-mode editorial window ("Signal Flight — Editorial Observatory").
// Hosts Mode 1 (First Flight, 9 lazy-loaded scenes), Mode 2 (Explore Hornero),
// and Mode 3 (What's New), with pause-when-hidden and full keyboard navigation.
FloatingWindow {
    id: win

    title: qsTr("Hornero Welcome")
    color: Signal.palette.base

    implicitWidth: 1080
    implicitHeight: 680
    minimumSize.width: 960
    minimumSize.height: 600
    visible: true

    readonly property bool windowActive: win.visible && Qt.application.state === Qt.ApplicationActive
    property bool _navReady: false

    readonly property var sceneFiles: ({
            "arrival": "scenes/ArrivalScene.qml",
            "personalize": "scenes/PersonalizeScene.qml",
            "workstation": "scenes/WorkstationScene.qml",
            "companion": "scenes/CompanionScene.qml",
            "practice": "scenes/PracticeScene.qml",
            "extensions": "scenes/ExtensionsScene.qml",
            "showcase": "scenes/ShowcaseScene.qml",
            "trust": "scenes/TrustScene.qml",
            "ready": "scenes/ReadyScene.qml"
        })

    readonly property string activeContentSource: {
        if (Welcome.mode === "explore")
            return "views/ExploreView.qml";
        if (Welcome.mode === "whats-new")
            return "views/WhatsNewView.qml";
        return win.sceneFiles[Welcome.currentScene] ?? "scenes/ArrivalScene.qml";
    }

    onVisibleChanged: {
        if (!visible && Welcome.opened)
            Welcome.close();
    }

    Behavior on color {
        CAnim {}
    }

    Shortcut {
        sequences: ["Escape"]
        context: Qt.WindowShortcut
        onActivated: {
            if (Welcome.leavePromptVisible) {
                Welcome.cancelPendingNavigation();
                return;
            }
            if (Welcome.mode === "first-flight" && WelcomeModule.PreviewTransaction.dirty) {
                WelcomeModule.PreviewTransaction.revert();
                return;
            }
            if (Welcome.mode === "explore") {
                if (sceneLoader.item?.clearSearch?.())
                    return;
                if (Welcome.exploreSubView === "shortcuts") {
                    Welcome.exploreSubView = "features";
                    return;
                }
            }
            Welcome.close();
        }
    }

    Shortcut {
        sequences: ["Ctrl+1"]
        context: Qt.WindowShortcut
        onActivated: Welcome.setMode("first-flight")
    }

    Shortcut {
        sequences: ["Ctrl+2"]
        context: Qt.WindowShortcut
        onActivated: Welcome.setMode("explore")
    }

    Shortcut {
        sequences: ["Ctrl+3"]
        context: Qt.WindowShortcut
        onActivated: Welcome.setMode("whats-new")
    }

    Shortcut {
        sequences: ["Alt+Left"]
        context: Qt.WindowShortcut
        onActivated: {
            if (Welcome.mode === "first-flight")
                Welcome.prevScene();
        }
    }

    Shortcut {
        sequences: ["Alt+Right"]
        context: Qt.WindowShortcut
        onActivated: {
            if (Welcome.mode === "first-flight")
                Welcome.nextScene();
        }
    }

    Component.onCompleted: {
        win._navReady = true;
    }

    Component.onDestruction: {
        if (WelcomeModule.PreviewTransaction.dirty)
            WelcomeModule.PreviewTransaction.revert();
    }

    // Root canvas explicitly tracks win.width x win.height so tiling/resizing
    // this FloatingWindow (e.g. Hyprland 2500x1580) always expands all chrome,
    // stages, and atmosphere layers beyond the initial 1080x680 implicit size.
    Item {
        id: windowRoot

        x: 0
        y: 0
        width: win.width > 0 ? win.width : win.implicitWidth
        height: win.height > 0 ? win.height : win.implicitHeight

        AtmosphereTexture {}

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            WelcomeChrome {
                id: chrome

                currentMode: Welcome.mode
                hasUnseenWhatsNew: WelcomeModule.State.hasUnseenRelease
            }

            // Lazy-loaded editorial stage with Signal motion tokens
            Item {
                id: stage

                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Loader {
                    id: sceneLoader

                    anchors.fill: parent
                    source: Qt.resolvedUrl(win.activeContentSource)
                    asynchronous: false

                    onLoaded: {
                        if (item && item.hasOwnProperty("windowActive"))
                            item.windowActive = Qt.binding(() => win.windowActive);
                        stageEnter.restart();
                    }
                }

                ParallelAnimation {
                    id: stageEnter

                    NumberAnimation {
                        target: sceneLoader
                        property: "opacity"
                        from: 0.0
                        to: 1.0
                        duration: Appearance.anim.reduced
                            ? Choreography.reducedFadeMs
                            : Math.max(Choreography.reducedFadeMs, Choreography.effectiveDuration(Choreography.standardMs, Appearance.anim.reduced))
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Choreography.curves.enter
                    }

                    NumberAnimation {
                        target: sceneLoader
                        property: "x"
                        from: Welcome.navDirection * Choreography.effectiveTravel(Choreography.sceneTravelPx, Appearance.anim.reduced)
                        to: 0
                        duration: Choreography.effectiveDuration(Choreography.sceneMs, Appearance.anim.reduced)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Choreography.curves.enter
                    }
                }
            }

            FlightRail {
                currentScene: Welcome.currentScene
                sceneIndex: Welcome.sceneIndex
            }
        }

        AtmosphereLayer {
            lampOrigin: "topRight"
            lampReach: 1.0
        }

        // Explicit Keep / Revert prompt when leaving builder scenes with unapplied changes
        Rectangle {
            id: leavePromptOverlay

            anchors.fill: parent
            visible: Welcome.leavePromptVisible
            color: Qt.alpha(Signal.palette.scrim, 0.52)
            z: 50

            MouseArea {
                anchors.fill: parent
                onClicked: Welcome.cancelPendingNavigation()
            }

            StyledRect {
                anchors.centerIn: parent
                width: Math.min(480, parent.width - Appearance.padding.large * 4)
                implicitHeight: promptCol.implicitHeight + Appearance.padding.large * 2
                radius: Appearance.personality.effectiveRounding.large
                color: Signal.palette.panel
                border.width: Appearance.personality.borderWidth
                border.color: Signal.palette.signal

                MouseArea {
                    anchors.fill: parent
                }

                ColumnLayout {
                    id: promptCol

                    anchors.fill: parent
                    anchors.margins: Appearance.padding.large
                    spacing: Appearance.spacing.normal

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        Glyph {
                            name: "palette"
                            color: Signal.palette.signal
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Keep your desktop preview?")
                            font.pointSize: Appearance.font.size.large
                            font.weight: Appearance.font.weight.strong
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: qsTr("You have unapplied changes in your live preview. Apply them to keep this look, or revert to restore your previous desktop.")
                        font.pointSize: Appearance.font.size.smaller
                        color: Signal.palette.inkMuted
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        TextButton {
                            type: TextButton.Text
                            text: qsTr("Stay")
                            onClicked: Welcome.cancelPendingNavigation()
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        TextButton {
                            type: TextButton.Tonal
                            text: qsTr("Revert & Continue")
                            onClicked: Welcome.revertAndContinue()
                        }

                        TextButton {
                            type: TextButton.Filled
                            text: qsTr("Apply & Keep")
                            onClicked: Welcome.keepAndContinue()
                        }
                    }
                }
            }
        }
    }

    // Hosted in WelcomeChrome's trailing slot so Close Welcome stays owned by Window.qml.
    IconButton {
        parent: chrome.trailingSlotTarget ?? windowRoot
        anchors.centerIn: parent
        implicitWidth: 32
        implicitHeight: 32
        width: 32
        height: 32
        type: IconButton.Text
        icon: "x"
        accessibleName: qsTr("Close Welcome")
        onClicked: Welcome.close()
    }
}
