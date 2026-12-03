pragma Singleton

import QtQuick
import qs.config
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    property alias enabled: props.enabled
    readonly property alias enabledSince: props.enabledSince

    function setKeepAwake(value: bool, persistConfig: bool): void {
        props.enabled = value;
        if (persistConfig && Config.general.idle.keepAwake !== value) {
            Config.general.idle.keepAwake = value;
            Config.save();
        }
    }

    onEnabledChanged: {
        if (enabled)
            props.enabledSince = new Date();
    }

    Component.onCompleted: {
        if (props.enabled && isNaN(props.enabledSince.getTime()))
            props.enabledSince = new Date();
    }

    Connections {
        target: Config.general.idle

        function onKeepAwakeChanged(): void {
            props.enabled = Config.general.idle.keepAwake;
        }
    }

    PersistentProperties {
        id: props

        property bool enabled: Config.general.idle.keepAwake
        property date enabledSince

        reloadableId: "idleInhibitor"
    }

    IdleInhibitor {
        enabled: props.enabled
        window: PanelWindow {
            visible: props.enabled
            implicitWidth: 1
            implicitHeight: 1
            exclusionMode: ExclusionMode.Ignore
            aboveWindows: false
            focusable: false
            color: "transparent"
            mask: Region {}
        }
    }

    IpcHandler {
        target: "idleInhibitor"

        function isEnabled(): bool {
            return props.enabled;
        }

        function toggle(): void {
            props.enabled = !props.enabled;
        }

        function enable(): void {
            props.enabled = true;
        }

        function disable(): void {
            props.enabled = false;
        }
    }
}
