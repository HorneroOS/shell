pragma ComponentBehavior: Bound

import qs.components
import qs.components.filedialog
import qs.config
import qs.utils
import Hornero
import Quickshell
import QtQuick

Item {
    id: root

    required property PersistentProperties visibilities
    readonly property PersistentProperties dashState: PersistentProperties {
        property int currentTab
        // Stable tab identity (shell#709): native key ("dash", "media",
        // ...) or a contributed page key "<pluginId>:<tabId>". The
        // integer above stays as the pre-PluginKit-5 mirror/fallback.
        property string currentTabKey: ""
        property date currentDate: new Date()

        reloadableId: "dashboardState"
    }
    readonly property FileDialog facePicker: FileDialog {
        title: qsTr("Select a profile picture")
        filterLabel: qsTr("Image files")
        filters: Images.validImageExtensions
        onAccepted: path => {
            if (CUtils.copyFile(Qt.resolvedUrl(path), Qt.resolvedUrl(`${Paths.home}/.face`)))
                Quickshell.execDetached(["notify-send", "-a", "hornero-shell", "-u", "low", "-h", `STRING:image-path:${path}`, "Profile picture changed", `Profile picture changed to ${Paths.shortenHome(path)}`]);
            else
                Quickshell.execDetached(["notify-send", "-a", "hornero-shell", "-u", "critical", "Unable to change profile picture", `Failed to change profile picture to ${Paths.shortenHome(path)}`]);
        }
    }

    readonly property real nonAnimHeight: state === "visible" ? (content.item?.nonAnimHeight ?? 0) : 0
    // Plain snapshot of the content height: PropertyChanges binds to this
    // instead of chasing content.implicitHeight directly (launcher pattern).
    property int contentHeight: 0
    // Cache last known loaded content width so closing/reopening never jumps
    // horizontally from a forced 720px placeholder; closed-trigger fallback
    // lives in Interactions.inTopPanel() when panel.width === 0.
    property real cachedContentWidth: 0

    visible: height > 0
    implicitHeight: 0
    implicitWidth: content.active && content.implicitWidth > 0 ? content.implicitWidth : root.cachedContentWidth

    states: State {
        name: "visible"
        when: root.visibilities.dashboard && Config.dashboard.enabled

        PropertyChanges {
            root.implicitHeight: root.contentHeight
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            Anim {
                target: root
                property: "implicitHeight"
                duration: Appearance.anim.durations.settle
                easing.bezierCurve: Appearance.anim.curves.settle
            }
        },
        Transition {
            from: "visible"
            to: ""

            Anim {
                target: root
                property: "implicitHeight"
                easing.bezierCurve: Appearance.anim.curves.standard
            }
        }
    ]

    Loader {
        id: content

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom

        visible: true
        active: (root.visibilities.dashboard && Config.dashboard.enabled) || root.visible

        onImplicitWidthChanged: {
            if (active && item && implicitWidth > 0)
                root.cachedContentWidth = implicitWidth;
        }

        sourceComponent: Content {
            visibilities: root.visibilities
            state: root.dashState
            facePicker: root.facePicker

            Component.onCompleted: root.contentHeight = Qt.binding(() => implicitHeight)
        }
    }
}
