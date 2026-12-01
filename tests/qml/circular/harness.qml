import qs.components.controls
import qs.components.widgets
import QtQuick
import QtQuick.Window
import Quickshell

// Live-warning regressions: CircularIndicator must always reach
// Stopped (never a frozen completing arc, never a binding-loop
// warning) and VinylDisc grooves must not warn
// "Delegate must be of Item type". Prints one CIRCOK line.
ShellRoot {
    Window {
        visible: true
        width: 320
        height: 320
        color: "#10131a"

        CircularIndicator {
            id: ind
            anchors.centerIn: parent
            running: true
        }
        CircularIndicator {
            id: ind2
            anchors.left: parent.left
            anchors.top: parent.top
            running: true
        }
        VinylDisc {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 120
            height: 120
            playing: true
        }
    }
    Timer {
        interval: 700
        running: true
        onTriggered: {
            ind.running = false;
            ind2.visible = false;
            ind2.running = false;
        }
    }
    Timer {
        interval: 2600
        running: true
        onTriggered: {
            console.info("CIRCOK ind=" + ind.animState + " ind2=" + ind2.animState + " op=" + ind.opacity + " op2=" + ind2.opacity);
            Qt.quit();
        }
    }
}
