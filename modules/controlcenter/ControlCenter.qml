pragma ComponentBehavior: Bound

import qs.components
import qs.components.atmosphere
import qs.components.controls
import qs.services
import qs.config
import qs.modules.launcher.services
import "components"
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property ShellScreen screen
    readonly property int rounding: floating ? 0 : Appearance.rounding.small

    property alias floating: session.floating
    property alias active: session.active
    property alias navExpanded: session.navExpanded
    property alias searchOpen: session.searchOpen

    readonly property Session session: Session {
        id: session

        root: root
    }

    implicitWidth: implicitHeight * Config.controlCenter.sizes.ratio
    implicitHeight: screen.height * Config.controlCenter.sizes.heightMult

    StyledRect {
        anchors.fill: parent
        radius: root.rounding
        color: Signal.surface(Signal.palette.base, "controlcenter")
    }

    GridLayout {
        anchors.fill: parent

        rowSpacing: 0
        columnSpacing: 0
        rows: root.floating ? 2 : 1
        columns: 2

        Loader {
            Layout.fillWidth: true
            Layout.columnSpan: 2

            active: root.floating
            visible: active

            sourceComponent: WindowTitle {
                screen: root.screen
                session: root.session
            }
        }

        StyledRect {
            Layout.fillHeight: true

            topLeftRadius: root.rounding
            bottomLeftRadius: root.rounding
            implicitWidth: navRail.implicitWidth
            color: Signal.surface(Signal.palette.panel, "controlcenter")

            CustomMouseArea {
                anchors.fill: parent

                function onWheel(event: WheelEvent): void {
                    // Prevent tab switching during initial opening animation to avoid blank pages
                    if (!panes.initialOpeningComplete) {
                        return;
                    }

                    if (event.angleDelta.y < 0)
                        root.session.activeIndex = Math.min(root.session.activeIndex + 1, root.session.panes.length - 1);
                    else if (event.angleDelta.y > 0)
                        root.session.activeIndex = Math.max(root.session.activeIndex - 1, 0);
                }
            }

            AtmosphereTexture {
                topLeftRadius: root.rounding
                topRightRadius: 0
                bottomLeftRadius: root.rounding
                bottomRightRadius: 0
            }

            NavRail {
                id: navRail

                screen: root.screen
                session: root.session
                initialOpeningComplete: root.initialOpeningComplete
            }

            AtmosphereLayer {
                lampOrigin: "topLeft"
                lampReach: 1.1
                vignette: false
                topLeftRadius: root.rounding
                topRightRadius: 0
                bottomLeftRadius: root.rounding
                bottomRightRadius: 0
            }
        }

        Panes {
            id: panes

            Layout.fillWidth: true
            Layout.fillHeight: true

            topRightRadius: root.rounding
            bottomRightRadius: root.rounding
            session: root.session
        }
    }

    SettingsSearch {
        session: root.session
    }

    // The one "Applied · Undo" strip for every setting (docs/CONTROL-CENTER-APPLY.md).
    UndoStrip {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Appearance.padding.large
        z: 10
    }

    readonly property bool initialOpeningComplete: panes.initialOpeningComplete
}
