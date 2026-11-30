pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

Item {
    id: toolbar

    property bool gridMode: false
    property string sourceTab: "local" // "local" | "favorites" | "discover"
    property string searchQuery: ""
    property bool searchExpanded: false
    property bool colorExpanded: false
    property string resolutionFilter: "all" // "all" | "1080p" | "4k"
    property string targetMonitor: "" // "" = all monitors, else screen.name
    property string discoverSource: "wikimedia" // "wikimedia" | "wallhaven"
    property bool discoverLoading: false
    property string discoverError: ""
    property bool discoverHasResults: false
    property real maxToolbarWidth: 1120

    signal toggleViewModeRequested()
    signal sourceTabSelected(string tab)
    signal searchSubmitted(string query)
    signal randomRequested()
    signal slideshowToggled()
    signal cycleMonitorRequested()
    signal cycleResolutionRequested()
    signal cycleTransitionRequested()
    signal cycleDiscoverSourceRequested()
    signal retryDiscoverRequested()

    function focusSearchInput(): void {
        toolbar.searchExpanded = true;
        Qt.callLater(() => {
            searchInput.forceActiveFocus();
            searchInput.selectAll();
        });
    }

    function collapseSearch(): void {
        toolbar.searchExpanded = false;
        toolbar.searchQuery = "";
        searchInput.text = "";
    }

    readonly property var colorSwatches: [
        { id: "red", name: qsTr("Red"), hex: "#E53935" },
        { id: "orange", name: qsTr("Orange"), hex: "#FB8C00" },
        { id: "yellow", name: qsTr("Yellow"), hex: "#FDD835" },
        { id: "green", name: qsTr("Green"), hex: "#4CAF50" },
        { id: "blue", name: qsTr("Blue"), hex: "#2196F3" },
        { id: "purple", name: qsTr("Purple"), hex: "#9C27B0" },
        { id: "pink", name: qsTr("Pink"), hex: "#EC407A" },
        { id: "white", name: qsTr("White"), hex: "#FFFFFF" },
        { id: "black", name: qsTr("Black"), hex: "#1A1A1A" }
    ]

    readonly property var discoverSuggestions: [
        qsTr("Patagonia mountains at dawn"),
        qsTr("Buenos Aires retrofuturism"),
        qsTr("Minimal landscapes"),
        qsTr("Light desktop wallpapers")
    ]

    readonly property string transitionLabel: {
        switch (Config.background.wallpaperTransition) {
        case "diagonal":
            return qsTr("Diagonal");
        case "aperture":
            return qsTr("Aperture");
        case "crossfade":
            return qsTr("Crossfade");
        case "scanline":
            return qsTr("Scanline");
        default:
            return qsTr("Circular");
        }
    }

    readonly property string resolutionLabel: {
        if (resolutionFilter === "4k")
            return qsTr("4K+");
        if (resolutionFilter === "1080p")
            return qsTr("1080p+");
        return qsTr("All res");
    }

    readonly property string monitorLabel: targetMonitor ? targetMonitor : qsTr("All monitors")

    implicitWidth: mainCol.implicitWidth
    implicitHeight: mainCol.implicitHeight

    ColumnLayout {
        id: mainCol

        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Appearance.spacing.small

        // Primary compact Signal Bezel bar: dynamically expands/contracts only active controls.
        StyledRect {
            id: bezel

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Math.min(toolbar.maxToolbarWidth, barRow.implicitWidth + Appearance.padding.normal * 2)
            implicitHeight: barRow.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.normal
            color: Qt.alpha(Signal.palette.panel, 0.94)
            border.width: 1
            border.color: Signal.palette.ruleStrong
            clip: true

            Behavior on implicitWidth {
                enabled: Choreography.animated
                MotionAnim {
                    kind: "settleFast"
                }
            }

            RowLayout {
                id: barRow

                anchors.centerIn: parent
                spacing: Appearance.spacing.small

                // 1. Mode toggle: Carousel / Grid
                IconTextButton {
                    id: modeBtn

                    icon: toolbar.gridMode ? "layout-columns" : "layout-grid"
                    text: toolbar.gridMode ? qsTr("Carousel") : qsTr("Grid")
                    type: IconTextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: toolbar.gridMode ? qsTr("Switch to diagonal carousel view") : qsTr("Switch to grid view")
                    onClicked: toolbar.toggleViewModeRequested()
                }

                Rectangle {
                    width: 1
                    Layout.preferredHeight: 20
                    color: Signal.palette.rule
                }

                // 2. Source tabs: Local | Favorites | Discover
                RowLayout {
                    spacing: Appearance.spacing.small

                    Repeater {
                        model: [
                            { id: "local", label: qsTr("Local"), icon: "folder" },
                            { id: "favorites", label: qsTr("Favorites"), icon: "heart" },
                            { id: "discover", label: qsTr("Discover"), icon: "world" }
                        ]

                        IconTextButton {
                            required property var modelData

                            readonly property bool activeTab: toolbar.sourceTab === modelData.id

                            icon: modelData.icon
                            text: modelData.id === "favorites" && Wallpapers.favorites.length > 0
                                ? `${modelData.label} (${Wallpapers.favorites.length})`
                                : modelData.label
                            toggle: true
                            checked: activeTab
                            type: activeTab ? IconTextButton.Filled : IconTextButton.Text
                            horizontalPadding: Appearance.padding.normal
                            verticalPadding: Appearance.padding.small
                            Accessible.name: qsTr("Source: %1").arg(modelData.label)
                            onClicked: toolbar.sourceTabSelected(modelData.id)
                        }
                    }
                }

                Rectangle {
                    width: 1
                    Layout.preferredHeight: 20
                    color: Signal.palette.rule
                }

                // 3. Expandable Search input (0 px when collapsed)
                IconButton {
                    id: searchToggleBtn

                    icon: "search"
                    toggle: true
                    checked: toolbar.searchExpanded || toolbar.searchQuery.length > 0
                    type: IconButton.Tonal
                    accessibleName: qsTr("Toggle wallpaper search")
                    onClicked: {
                        if (toolbar.searchExpanded && toolbar.searchQuery === "") {
                            toolbar.searchExpanded = false;
                        } else {
                            toolbar.focusSearchInput();
                        }
                    }
                }

                StyledRect {
                    id: searchBox

                    readonly property bool openBox: toolbar.searchExpanded || toolbar.sourceTab === "discover"

                    visible: width > 1
                    implicitWidth: openBox ? 210 : 0
                    implicitHeight: 30
                    radius: Appearance.rounding.small
                    color: Signal.palette.base
                    border.width: searchInput.activeFocus ? 1 : 0
                    border.color: Signal.palette.signal
                    clip: true

                    Behavior on implicitWidth {
                        enabled: Choreography.animated
                        MotionAnim {
                            kind: "settleFast"
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.small
                        anchors.rightMargin: Appearance.padding.small
                        spacing: Appearance.spacing.small

                        StyledTextField {
                            id: searchInput

                            Layout.fillWidth: true
                            placeholderText: toolbar.sourceTab === "discover"
                                ? qsTr("Search Wikimedia / Wallhaven…")
                                : qsTr("Filter wallpapers…")
                            text: toolbar.searchQuery
                            onTextChanged: {
                                if (toolbar.searchQuery !== text)
                                    toolbar.searchQuery = text;
                            }
                            onAccepted: {
                                if (toolbar.sourceTab === "discover")
                                    toolbar.searchSubmitted(text);
                            }
                        }

                        IconButton {
                            visible: searchInput.text.length > 0
                            icon: "x"
                            type: IconButton.Text
                            accessibleName: qsTr("Clear search")
                            onClicked: toolbar.collapseSearch()
                        }
                    }
                }

                // 4. Expandable Color swatches (0 px when collapsed)
                IconButton {
                    id: colorToggleBtn

                    icon: "palette"
                    toggle: true
                    checked: toolbar.colorExpanded || Wallpapers.colorFilter !== ""
                    type: IconButton.Tonal
                    accessibleName: qsTr("Toggle color filter")
                    onClicked: toolbar.colorExpanded = !toolbar.colorExpanded
                }

                Item {
                    id: colorDrawer

                    visible: width > 1
                    implicitWidth: toolbar.colorExpanded ? colorRow.implicitWidth + Appearance.padding.small : 0
                    implicitHeight: 28
                    clip: true

                    Behavior on implicitWidth {
                        enabled: Choreography.animated
                        MotionAnim {
                            kind: "settleFast"
                        }
                    }

                    Row {
                        id: colorRow

                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Appearance.spacing.small

                        Repeater {
                            model: toolbar.colorSwatches

                            StyledRect {
                                id: swatch

                                required property var modelData

                                width: 24
                                height: 24
                                radius: Appearance.rounding.full
                                color: modelData.hex
                                border.width: Wallpapers.colorFilter === modelData.id ? 2 : 1
                                border.color: Wallpapers.colorFilter === modelData.id ? Signal.palette.signal : Signal.palette.ruleStrong
                                anchors.verticalCenter: parent.verticalCenter

                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Color filter: %1").arg(modelData.name)

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    Accessible.role: Accessible.Button
                                    Accessible.name: swatch.Accessible.name
                                    onClicked: {
                                        Wallpapers.colorFilter = Wallpapers.colorFilter === swatch.modelData.id
                                            ? ""
                                            : swatch.modelData.id;
                                    }
                                }
                            }
                        }

                        IconButton {
                            visible: Wallpapers.colorFilter !== ""
                            icon: "x"
                            type: IconButton.Text
                            accessibleName: qsTr("Clear color filter")
                            onClicked: Wallpapers.colorFilter = ""
                        }
                    }
                }

                // 5. Resolution filter cycle (All | 1080p+ | 4K+)
                TextButton {
                    text: toolbar.resolutionLabel
                    type: toolbar.resolutionFilter !== "all" ? TextButton.Filled : TextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Resolution filter: %1").arg(toolbar.resolutionLabel)
                    onClicked: toolbar.cycleResolutionRequested()
                }

                Rectangle {
                    width: 1
                    Layout.preferredHeight: 20
                    color: Signal.palette.rule
                }

                // 6. Random + Slideshow + Per-monitor + Transition style
                IconButton {
                    id: randomBtn

                    icon: "sparkles"
                    type: IconButton.Tonal
                    accessibleName: qsTr("Random wallpaper")
                    onClicked: toolbar.randomRequested()

                    Tooltip {
                        target: randomBtn
                        text: qsTr("Random wallpaper (R)")
                    }
                }

                IconButton {
                    id: slideshowBtn

                    icon: Wallpapers.slideshowEnabled ? "player-pause" : "player-play"
                    toggle: true
                    checked: Wallpapers.slideshowEnabled
                    type: Wallpapers.slideshowEnabled ? IconButton.Filled : IconButton.Tonal
                    accessibleName: Wallpapers.slideshowEnabled ? qsTr("Pause wallpaper slideshow") : qsTr("Start wallpaper slideshow")
                    onClicked: toolbar.slideshowToggled()

                    Tooltip {
                        target: slideshowBtn
                        text: Wallpapers.slideshowEnabled ? qsTr("Slideshow active") : qsTr("Start slideshow")
                    }
                }

                IconTextButton {
                    id: monitorBtn

                    icon: "device-desktop"
                    text: toolbar.monitorLabel
                    type: toolbar.targetMonitor !== "" ? IconTextButton.Filled : IconTextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Target display: %1").arg(toolbar.monitorLabel)
                    onClicked: toolbar.cycleMonitorRequested()
                }

                IconTextButton {
                    id: transitionBtn

                    icon: "adjustments"
                    text: toolbar.transitionLabel
                    type: IconTextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Wallpaper transition style: %1").arg(toolbar.transitionLabel)
                    onClicked: toolbar.cycleTransitionRequested()
                }
            }
        }

        // Contextual Discover sub-bar: visible ONLY when sourceTab === "discover".
        StyledRect {
            id: discoverBar

            visible: toolbar.sourceTab === "discover"
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Math.min(toolbar.maxToolbarWidth, discoverRow.implicitWidth + Appearance.padding.normal * 2)
            implicitHeight: discoverRow.implicitHeight + Appearance.padding.smaller * 2
            radius: Appearance.rounding.normal
            color: Qt.alpha(Signal.palette.panel, 0.92)
            border.width: 1
            border.color: Signal.palette.rule

            RowLayout {
                id: discoverRow

                anchors.centerIn: parent
                spacing: Appearance.spacing.small

                TextButton {
                    text: toolbar.discoverSource === "wallhaven" ? qsTr("Source: Wallhaven") : qsTr("Source: Wikimedia")
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Cycle remote discovery source")
                    onClicked: toolbar.cycleDiscoverSourceRequested()
                }

                IconTextButton {
                    icon: toolbar.discoverLoading ? "refresh" : "search"
                    text: toolbar.discoverLoading ? qsTr("Searching…") : qsTr("Search")
                    type: IconTextButton.Filled
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Run remote wallpaper search")
                    onClicked: toolbar.searchSubmitted(toolbar.searchQuery)
                }

                Repeater {
                    model: (!toolbar.discoverHasResults && !toolbar.discoverLoading && toolbar.discoverError === "") ? toolbar.discoverSuggestions : []

                    TextButton {
                        required property string modelData

                        text: modelData
                        type: TextButton.Text
                        horizontalPadding: Appearance.padding.small
                        verticalPadding: Appearance.padding.small
                        Accessible.name: qsTr("Try query: %1").arg(modelData)
                        onClicked: {
                            toolbar.searchQuery = modelData;
                            searchInput.text = modelData;
                            toolbar.searchSubmitted(modelData);
                        }
                    }
                }

                StyledText {
                    visible: toolbar.discoverError !== ""
                    text: toolbar.discoverError
                    color: Signal.palette.alert
                    font.pointSize: Appearance.font.size.small
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    Layout.maximumWidth: 360
                }

                TextButton {
                    visible: toolbar.discoverError !== ""
                    text: qsTr("Retry")
                    type: TextButton.Tonal
                    horizontalPadding: Appearance.padding.normal
                    verticalPadding: Appearance.padding.small
                    Accessible.name: qsTr("Retry remote search")
                    onClicked: toolbar.retryDiscoverRequested()
                }
            }
        }
    }
}
