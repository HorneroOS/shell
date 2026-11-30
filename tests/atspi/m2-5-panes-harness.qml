import qs.modules.controlcenter
import qs.modules.controlcenter.capture
import qs.modules.controlcenter.launcher
import qs.modules.controlcenter.agents
import qs.modules.controlcenter.extensions
import qs.modules.dashboard
import Quickshell
import QtQuick
import QtQuick.Layouts

// Runtime AT-SPI coverage for the M2.5 panes (CapturePane, LauncherPane,
// AgentCenterPane, ExtensionsPane, and Dashboard Performance).
// run-m2-5-probe.sh supplies isolated XDG directories and a read-only
// horneroctl fixture; this harness never mutates session or user state.
ShellRoot {
    id: appRoot

    Session {
        id: session
        root: appRoot
        active: "capture"
    }

    PanelWindow {
        anchors {
            top: true
            left: true
        }
        implicitWidth: 1360
        implicitHeight: 860
        color: "#14141f"

        GridLayout {
            anchors.fill: parent
            anchors.margins: 8
            columns: 3
            columnSpacing: 8
            rowSpacing: 8

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                CapturePane {
                    anchors.fill: parent
                    session: session
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                LauncherPane {
                    anchors.fill: parent
                    session: session
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                AgentCenterPane {
                    anchors.fill: parent
                    session: session
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                ExtensionsPane {
                    anchors.fill: parent
                    session: session
                }
            }

            Item {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.fillHeight: true

                Performance {
                    anchors.fill: parent
                }
            }
        }
    }

    Timer {
        interval: 90000
        running: true
        onTriggered: Qt.quit()
    }
}
