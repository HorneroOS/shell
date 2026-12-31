pragma ComponentBehavior: Bound

import qs.components.controls
import qs.components.effects
import qs.services
import qs.config
import qs.utils
import Quickshell.Services.SystemTray
import QtQuick

Item {
    id: root

    required property SystemTrayItem modelData
    // Region tone (Tray.qml): tray icons take the ink of their region.
    property var tone: ClearInk.neutral
    readonly property int iconPx: Config.bar.tray.iconSize > 0
        ? Math.max(12, Math.min(36, Config.bar.tray.iconSize))
        : Density.iconPx
    readonly property int trayMenuIndex: [...(SystemTray.items?.values ?? [])].indexOf(root.modelData)

    implicitWidth: Math.max(24, root.iconPx)
    implicitHeight: Math.max(24, root.iconPx)

    Tooltip {
        target: root
        text: root.modelData.tooltipTitle || root.modelData.title || root.modelData.id
    }

    Interactive {
        radius: Appearance.rounding.small
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        Accessible.role: Accessible.Button
        Accessible.name: root.modelData.title || root.modelData.id

        onClicked: event => {
            if (event && event.button === Qt.RightButton)
                root.modelData.secondaryActivate();
            else
                root.modelData.activate();
        }
    }

    ColouredIcon {
        id: icon

        anchors.centerIn: parent
        implicitSize: root.iconPx
        source: Icons.getTrayIcon(root.modelData.id, root.modelData.icon)
        colour: root.tone.ink
        layer.enabled: Config.bar.tray.recolour
    }
}
