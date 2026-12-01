import qs.components.widgets
import QtQuick
import QtQuick.Window
import Quickshell

// Minimal RadarOrbit scene: the real widget, scanning, with nodes.
// Prints one RADAROK line; any QML warning lands on stderr/stdout.
ShellRoot {
    id: shell

    Window {
        visible: true
        width: 320
        height: 320
        color: "#10131a"

        RadarOrbit {
            id: radar

            anchors.centerIn: parent
            width: 200
            height: 200
            scanning: true
            nodes: [
                {angle: 30, distance: 0.5, active: true, label: "alpha"},
                {angle: 140, distance: 0.8, label: "beta"},
                {angle: 260, distance: 0.35, label: "gamma"}
            ]
        }
    }

    Timer {
        interval: 1200
        running: true
        onTriggered: {
            console.info("RADAROK " + JSON.stringify({w: radar.width, h: radar.height}));
            Qt.quit();
        }
    }

    Timer {
        interval: 20000
        running: true
        onTriggered: {
            console.warn("RADAROK timeout");
            Qt.quit();
        }
    }
}
