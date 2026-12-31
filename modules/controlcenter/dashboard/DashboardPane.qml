pragma ComponentBehavior: Bound

import ".."
import "../components"
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Session session

    // General Settings
    property bool enabled: Config.dashboard.enabled ?? true
    property bool showOnHover: Config.dashboard.showOnHover ?? true
    property int updateInterval: Config.dashboard.resourceUpdateInterval ?? 1000
    property int sensorInterval: Config.dashboard.sensorUpdateInterval ?? 2000
    property int diskInterval: Config.dashboard.diskUpdateInterval ?? 30000
    property int dragThreshold: Config.dashboard.dragThreshold ?? 50

    // Performance Resources
    property bool showBattery: Config.dashboard.performance.showBattery ?? false
    property bool showGpu: Config.dashboard.performance.showGpu ?? true
    property bool showCpu: Config.dashboard.performance.showCpu ?? true
    property bool showMemory: Config.dashboard.performance.showMemory ?? true
    property bool showStorage: Config.dashboard.performance.showStorage ?? true
    property bool showNetwork: Config.dashboard.performance.showNetwork ?? true
    property bool useFahrenheit: Config.services.useFahrenheit ?? false
    property bool useFahrenheitPerformance: Config.services.useFahrenheitPerformance ?? false
    property bool useTwelveHourClock: Config.services.useTwelveHourClock ?? false
    property bool orbitalWeather: Config.dashboard.orbitalWeather ?? true

    anchors.fill: parent

    function saveConfig() {
        Config.dashboard.enabled = root.enabled;
        Config.dashboard.showOnHover = root.showOnHover;
        Config.dashboard.orbitalWeather = root.orbitalWeather;
        Config.dashboard.resourceUpdateInterval = root.updateInterval;
        Config.dashboard.sensorUpdateInterval = root.sensorInterval;
        Config.dashboard.diskUpdateInterval = root.diskInterval;
        Config.dashboard.dragThreshold = root.dragThreshold;
        Config.dashboard.performance.showBattery = root.showBattery;
        Config.dashboard.performance.showGpu = root.showGpu;
        Config.dashboard.performance.showCpu = root.showCpu;
        Config.dashboard.performance.showMemory = root.showMemory;
        Config.dashboard.performance.showStorage = root.showStorage;
        Config.dashboard.performance.showNetwork = root.showNetwork;
        Config.services.useFahrenheit = root.useFahrenheit;
        Config.services.useFahrenheitPerformance = root.useFahrenheitPerformance;
        Config.services.useTwelveHourClock = root.useTwelveHourClock;
        // Note: sizes properties are readonly and cannot be modified
        Config.save();
    }

    ClippingRectangle {
        id: dashboardClippingRect
        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal

        radius: dashboardBorder.innerRadius
        color: "transparent"

        Loader {
            id: dashboardLoader

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large

            sourceComponent: dashboardContentComponent
        }
    }

    InnerBorder {
        id: dashboardBorder
        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }

    Component {
        id: dashboardContentComponent

        StyledFlickable {
            id: dashboardFlickable
            flickableDirection: Flickable.VerticalFlick
            contentHeight: dashboardLayout.height

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: dashboardFlickable
            }

            ColumnLayout {
                id: dashboardLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: implicitHeight

                spacing: Appearance.spacing.normal

                RowLayout {
                    spacing: Appearance.spacing.smaller

                    PaneHeader {
                        paneId: "dashboard"
                    }
                }

                // General Settings Section
                GeneralSection {
                    rootItem: root
                }

                // Home composition (dashboard.composition)
                CompositionSection {}

                // Home tile & tab customization
                CustomizationSection {}

                // Media deck (dashboard.media)
                MediaDeckSection {}

                // Workspaces tab (dashboard.workspaces)
                WorkspacesSection {}

                // Performance Resources Section
                PerformanceSection {
                    rootItem: root
                }
            }
        }
    }
}
