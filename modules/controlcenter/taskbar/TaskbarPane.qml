pragma ComponentBehavior: Bound

import ".."
import "../components"
import "."
import "barorder.js" as BarOrder
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.containers
import qs.services
import qs.config
import qs.utils
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property Session session

    // Shared multi-bar scope & selection lifted here so BarOrderEditor and
    // BarGeometryEditor always edit the exact same screen scope and bar.
    property string activeScope: ""
    property int activeBarIndex: 0

    readonly property var overrideScreens: BarOrder.overrideScreens(Config.bar.perScreen)
    readonly property var activeScopeBars: BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.activeScope)
    readonly property int safeBarIndex: root.activeScopeBars.length > 0 ? Math.max(0, Math.min(root.activeBarIndex, root.activeScopeBars.length - 1)) : 0
    readonly property var freeEdges: BarOrder.availableEdges(root.activeScopeBars)

    function edgeTitle(edge: string): string {
        return edge === "top" ? qsTr("Top bar") : edge === "bottom" ? qsTr("Bottom bar") : edge === "left" ? qsTr("Left bar") : qsTr("Right bar");
    }

    function commitScopeBars(next: var): void {
        if (root.activeScope === "")
            Config.bar.bars = next;
        else
            Config.bar.perScreen = BarOrder.withScreenBars(Config.bar.perScreen, root.activeScope, next);
        Config.save();
    }

    function addBarForActiveScope(edge: string): void {
        const next = BarOrder.addBar(root.activeScopeBars, edge);
        if (next.length > root.activeScopeBars.length) {
            root.commitScopeBars(next);
            root.activeBarIndex = next.length - 1;
        }
    }

    function removeActiveBar(): void {
        if (root.activeScopeBars.length <= 1)
            return;
        const next = BarOrder.removeBar(root.activeScopeBars, root.safeBarIndex);
        root.commitScopeBars(next);
        root.activeBarIndex = Math.max(0, Math.min(root.safeBarIndex, next.length - 1));
    }

    function applyRequestedSection(req: string): void {
        const raw = String(req ?? "").trim();
        if (!raw.startsWith("bar:"))
            return;
        const parts = raw.split(":");
        const screenName = parts.length >= 2 ? parts[1] : "";
        const edge = parts.length >= 3 ? parts[2] : "";
        const hasOverride = screenName !== "" && root.overrideScreens.includes(screenName);
        root.activeScope = hasOverride ? screenName : "";
        const list = BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.activeScope);
        const idx = edge !== "" ? list.findIndex(b => b && b.edge === edge) : 0;
        root.activeBarIndex = idx >= 0 ? idx : 0;
        if (root.session.requestedSection === raw)
            root.session.requestedSection = "";
    }

    onActiveScopeChanged: {
        const list = BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.activeScope);
        if (root.activeBarIndex >= list.length)
            root.activeBarIndex = 0;
    }

    Component.onCompleted: {
        if (root.session && root.session.active === "taskbar" && root.session.requestedSection)
            root.applyRequestedSection(root.session.requestedSection);
    }

    Connections {
        target: root.session

        function onRequestedSectionChanged(): void {
            if (root.session.active === "taskbar" && root.session.requestedSection)
                root.applyRequestedSection(root.session.requestedSection);
        }

        function onActiveChanged(): void {
            if (root.session.active === "taskbar" && root.session.requestedSection)
                root.applyRequestedSection(root.session.requestedSection);
        }
    }

    property bool clockShowIcon: Config.bar.clock.showIcon ?? true
    property bool persistent: Config.bar.persistent ?? true
    property bool showOnHover: Config.bar.showOnHover ?? true
    property int dragThreshold: Config.bar.dragThreshold ?? 20
    property bool showAudio: Config.bar.status.showAudio ?? true
    property bool showMicrophone: Config.bar.status.showMicrophone ?? true
    property bool showKbLayout: Config.bar.status.showKbLayout ?? false
    property bool showNetwork: Config.bar.status.showNetwork ?? true
    property bool showWifi: Config.bar.status.showWifi ?? true
    property bool showBluetooth: Config.bar.status.showBluetooth ?? true
    property bool showBattery: Config.bar.status.showBattery ?? true
    property bool showLockStatus: Config.bar.status.showLockStatus ?? true
    property bool trayBackground: Config.bar.tray.background ?? false
    property bool trayCompact: Config.bar.tray.compact ?? false
    property bool trayRecolour: Config.bar.tray.recolour ?? false
    property bool extensionsBackground: Config.bar.extensions.background ?? false
    property bool extensionsCompact: Config.bar.extensions.compact ?? false
    property bool extensionsRecolour: Config.bar.extensions.recolour ?? false
    property int workspacesShown: Config.bar.workspaces.shown ?? 5
    property bool workspacesActiveIndicator: Config.bar.workspaces.activeIndicator ?? true
    property bool workspacesOccupiedBg: Config.bar.workspaces.occupiedBg ?? false
    property bool workspacesShowWindows: Config.bar.workspaces.showWindows ?? false
    property bool workspacesPerMonitor: Config.bar.workspaces.perMonitorWorkspaces ?? true
    property bool scrollWorkspaces: Config.bar.scrollActions.workspaces ?? true
    property bool scrollVolume: Config.bar.scrollActions.volume ?? true
    property bool scrollBrightness: Config.bar.scrollActions.brightness ?? true
    property bool popoutActiveWindow: Config.bar.popouts.activeWindow ?? true
    property bool popoutTray: Config.bar.popouts.tray ?? true
    property bool popoutStatusIcons: Config.bar.popouts.statusIcons ?? true

    anchors.fill: parent

    function saveConfig() {
        Config.bar.clock.showIcon = root.clockShowIcon;
        Config.bar.persistent = root.persistent;
        Config.bar.showOnHover = root.showOnHover;
        Config.bar.dragThreshold = root.dragThreshold;
        Config.bar.status.showAudio = root.showAudio;
        Config.bar.status.showMicrophone = root.showMicrophone;
        Config.bar.status.showKbLayout = root.showKbLayout;
        Config.bar.status.showNetwork = root.showNetwork;
        Config.bar.status.showWifi = root.showWifi;
        Config.bar.status.showBluetooth = root.showBluetooth;
        Config.bar.status.showBattery = root.showBattery;
        Config.bar.status.showLockStatus = root.showLockStatus;
        Config.bar.tray.background = root.trayBackground;
        Config.bar.tray.compact = root.trayCompact;
        Config.bar.tray.recolour = root.trayRecolour;
        Config.bar.extensions.background = root.extensionsBackground;
        Config.bar.extensions.compact = root.extensionsCompact;
        Config.bar.extensions.recolour = root.extensionsRecolour;
        Config.bar.workspaces.shown = root.workspacesShown;
        Config.bar.workspaces.activeIndicator = root.workspacesActiveIndicator;
        Config.bar.workspaces.occupiedBg = root.workspacesOccupiedBg;
        Config.bar.workspaces.showWindows = root.workspacesShowWindows;
        Config.bar.workspaces.perMonitorWorkspaces = root.workspacesPerMonitor;
        Config.bar.scrollActions.workspaces = root.scrollWorkspaces;
        Config.bar.scrollActions.volume = root.scrollVolume;
        Config.bar.scrollActions.brightness = root.scrollBrightness;
        Config.bar.popouts.activeWindow = root.popoutActiveWindow;
        Config.bar.popouts.tray = root.popoutTray;
        Config.bar.popouts.statusIcons = root.popoutStatusIcons;

        Config.save();
    }

    ClippingRectangle {
        id: taskbarClippingRect
        anchors.fill: parent
        anchors.margins: Appearance.padding.normal
        anchors.leftMargin: 0
        anchors.rightMargin: Appearance.padding.normal

        radius: taskbarBorder.innerRadius
        color: "transparent"

        Loader {
            id: taskbarLoader

            anchors.fill: parent
            anchors.margins: Appearance.padding.large + Appearance.padding.normal
            anchors.leftMargin: Appearance.padding.large
            anchors.rightMargin: Appearance.padding.large

            sourceComponent: taskbarContentComponent
        }
    }

    InnerBorder {
        id: taskbarBorder
        leftThickness: 0
        rightThickness: Appearance.padding.normal
    }

    Component {
        id: taskbarContentComponent

        StyledFlickable {
            id: sidebarFlickable
            flickableDirection: Flickable.VerticalFlick
            contentHeight: sidebarLayout.height

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: sidebarFlickable
            }

            ColumnLayout {
                id: sidebarLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: implicitHeight

                spacing: Appearance.spacing.normal

                RowLayout {
                    spacing: Appearance.spacing.smaller

                    PaneHeader {
                        paneId: "taskbar"
                    }
                }

                // Bars edit the live arrangement. Say which catalogue preset it
                // came from so a change here is understood as customising it.
                Well {
                    Layout.fillWidth: true
                    implicitHeight: presetRow.implicitHeight + Appearance.padding.normal * 2

                    ActivePreset {
                        id: activePreset
                    }

                    RowLayout {
                        id: presetRow

                        anchors.fill: parent
                        anchors.margins: Appearance.padding.normal
                        spacing: Appearance.spacing.normal

                        Eyebrow {
                            label: qsTr("Layout preset")
                        }

                        StyledText {
                            Layout.fillWidth: true
                            mono: true
                            text: !activePreset.available ? qsTr("Catalogue unavailable") : activePreset.preset ? activePreset.preset.display : qsTr("Custom arrangement")
                            font.pointSize: Appearance.font.size.smaller
                            elide: Text.ElideRight
                        }

                        TextButton {
                            type: TextButton.Text
                            text: qsTr("Change layout")
                            Accessible.name: qsTr("Open Layout settings")
                            onClicked: root.session.navigateTo("layout", "")
                        }
                    }
                }

                // Shared multi-bar scope selector + Add/Remove bar strip so
                // BarOrderEditor and BarGeometryEditor always stay in sync.
                SectionContainer {
                    Layout.fillWidth: true
                    alignTop: true

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        Eyebrow {
                            Layout.fillWidth: true
                            label: qsTr("Active bar & screen scope")
                            color: Signal.palette.ink
                        }

                        StyledText {
                            mono: true
                            color: Signal.palette.inkMuted
                            font.pointSize: Appearance.font.size.smaller
                            text: qsTr("%1 / 4 bars").arg(root.activeScopeBars.length)
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        visible: root.overrideScreens.length > 0
                        spacing: Appearance.spacing.small

                        TextButton {
                            text: qsTr("All screens")
                            toggle: true
                            checked: root.activeScope === ""
                            type: TextButton.Tonal
                            onClicked: root.activeScope = ""
                        }

                        Repeater {
                            model: root.overrideScreens

                            TextButton {
                                required property string modelData

                                text: modelData
                                toggle: true
                                checked: root.activeScope === modelData
                                type: TextButton.Tonal
                                onClicked: root.activeScope = modelData
                            }
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        Repeater {
                            model: root.activeScopeBars.length

                            TextButton {
                                required property int index

                                text: root.edgeTitle(root.activeScopeBars[index]?.edge ?? "")
                                toggle: true
                                checked: root.safeBarIndex === index
                                type: TextButton.Tonal
                                onClicked: root.activeBarIndex = index
                            }
                        }

                        Repeater {
                            model: root.freeEdges

                            TextButton {
                                required property string modelData

                                text: "+ " + root.edgeTitle(modelData)
                                type: TextButton.Text
                                Accessible.name: qsTr("Add %1").arg(root.edgeTitle(modelData))
                                onClicked: root.addBarForActiveScope(modelData)
                            }
                        }

                        TextButton {
                            id: removeBarBtn

                            text: qsTr("Remove bar")
                            type: TextButton.Text
                            disabled: root.activeScopeBars.length <= 1
                            Accessible.name: qsTr("Remove selected bar")
                            onClicked: root.removeActiveBar()

                            Tooltip {
                                target: removeBarBtn
                                text: root.activeScopeBars.length <= 1 ? qsTr("At least one bar must remain") : qsTr("Remove the selected bar")
                            }
                        }
                    }
                }

                SectionContainer {
                    Layout.fillWidth: true
                    alignTop: true

                    BarOrderEditor {
                        Layout.fillWidth: true
                        scope: root.activeScope
                        barIndex: root.safeBarIndex
                        externalBarSelector: true
                        onScopeRequested: nextScope => root.activeScope = nextScope
                        onBarIndexRequested: nextIndex => root.activeBarIndex = nextIndex
                    }
                }

                AdvancedDisclosure {
                    Layout.fillWidth: true
                    session: root.session
                    sectionId: "bar-geometry"
                    title: qsTr("Advanced bar geometry")
                    summary: qsTr("Height, outer margins, backdrop, auto-hide, opacity, borders, and edge thickness.")

                    SectionContainer {
                        Layout.fillWidth: true
                        alignTop: true

                        BarGeometryEditor {
                            Layout.fillWidth: true
                            scope: root.activeScope
                            barIndex: root.safeBarIndex
                            externalBarSelector: true
                            presetName: activePreset.preset?.name ?? ""
                        }
                    }
                }

                PopoutSizes {
                    session: root.session
                }

                SectionContainer {
                    Layout.fillWidth: true
                    alignTop: true

                    Eyebrow {
                        label: qsTr("Status Icons")
                        color: Signal.palette.ink
                    }

                    ConnectedButtonGroup {
                        rootItem: root

                        options: [
                            {
                                label: qsTr("Speakers"),
                                propertyName: "showAudio",
                                onToggled: function (checked) {
                                    root.showAudio = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Microphone"),
                                propertyName: "showMicrophone",
                                onToggled: function (checked) {
                                    root.showMicrophone = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Keyboard"),
                                propertyName: "showKbLayout",
                                onToggled: function (checked) {
                                    root.showKbLayout = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Network"),
                                propertyName: "showNetwork",
                                onToggled: function (checked) {
                                    root.showNetwork = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Wifi"),
                                propertyName: "showWifi",
                                onToggled: function (checked) {
                                    root.showWifi = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Bluetooth"),
                                propertyName: "showBluetooth",
                                onToggled: function (checked) {
                                    root.showBluetooth = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Battery"),
                                propertyName: "showBattery",
                                onToggled: function (checked) {
                                    root.showBattery = checked;
                                    root.saveConfig();
                                }
                            },
                            {
                                label: qsTr("Capslock"),
                                propertyName: "showLockStatus",
                                onToggled: function (checked) {
                                    root.showLockStatus = checked;
                                    root.saveConfig();
                                }
                            }
                        ]
                    }
                }

                RowLayout {
                    id: mainRowLayout
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.normal

                    ColumnLayout {
                        id: leftColumnLayout
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Appearance.spacing.normal

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Workspaces")
                                color: Signal.palette.ink
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: workspacesShownRow.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: "transparent"
                                border.width: 1
                                border.color: Signal.palette.rule

                                Behavior on implicitHeight {
                                    Anim {}
                                }

                                RowLayout {
                                    id: workspacesShownRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.normal

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Shown")
                                    }

                                    CustomSpinBox {
                                        min: 1
                                        max: 20
                                        value: root.workspacesShown
                                        onValueModified: value => {
                                            root.workspacesShown = value;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: workspacesActiveIndicatorRow.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: "transparent"
                                border.width: 1
                                border.color: Signal.palette.rule

                                Behavior on implicitHeight {
                                    Anim {}
                                }

                                RowLayout {
                                    id: workspacesActiveIndicatorRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.normal

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Active indicator")
                                    }

                                    StyledSwitch {
                                        checked: root.workspacesActiveIndicator
                                        onToggled: {
                                            root.workspacesActiveIndicator = checked;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: workspacesOccupiedBgRow.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: "transparent"
                                border.width: 1
                                border.color: Signal.palette.rule

                                Behavior on implicitHeight {
                                    Anim {}
                                }

                                RowLayout {
                                    id: workspacesOccupiedBgRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.normal

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Occupied background")
                                    }

                                    StyledSwitch {
                                        checked: root.workspacesOccupiedBg
                                        onToggled: {
                                            root.workspacesOccupiedBg = checked;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: workspacesShowWindowsRow.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: "transparent"
                                border.width: 1
                                border.color: Signal.palette.rule

                                Behavior on implicitHeight {
                                    Anim {}
                                }

                                RowLayout {
                                    id: workspacesShowWindowsRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.normal

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Show windows")
                                    }

                                    StyledSwitch {
                                        checked: root.workspacesShowWindows
                                        onToggled: {
                                            root.workspacesShowWindows = checked;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: workspacesPerMonitorRow.implicitHeight + Appearance.padding.large * 2
                                radius: Appearance.rounding.small
                                color: "transparent"
                                border.width: 1
                                border.color: Signal.palette.rule

                                Behavior on implicitHeight {
                                    Anim {}
                                }

                                RowLayout {
                                    id: workspacesPerMonitorRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: Appearance.padding.large
                                    spacing: Appearance.spacing.normal

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: qsTr("Per monitor workspaces")
                                    }

                                    StyledSwitch {
                                        checked: root.workspacesPerMonitor
                                        onToggled: {
                                            root.workspacesPerMonitor = checked;
                                            root.saveConfig();
                                        }
                                    }
                                }
                            }

                            // Workspace face (bar.workspaces.face): Plate (default),
                            // Morph, Trace, Cockpit, or Minimal.
                            Flow {
                                Layout.fillWidth: true
                                spacing: Appearance.spacing.small

                                StyledText {
                                    text: qsTr("Workspace indicator")
                                    font.pointSize: Appearance.font.size.normal
                                }

                                Repeater {
                                    model: [
                                        {
                                            id: "plate",
                                            label: qsTr("Plate")
                                        },
                                        {
                                            id: "morph",
                                            label: qsTr("Morph")
                                        },
                                        {
                                            id: "trace",
                                            label: qsTr("Trace")
                                        },
                                        {
                                            id: "cockpit",
                                            label: qsTr("Cockpit")
                                        },
                                        {
                                            id: "minimal",
                                            label: qsTr("Minimal")
                                        },
                                        {
                                            id: "cozy",
                                            label: qsTr("Cozy")
                                        },
                                        {
                                            id: "pixel",
                                            label: qsTr("Pixel")
                                        }
                                    ]

                                    TextButton {
                                        required property var modelData

                                        text: modelData.label
                                        toggle: true
                                        checked: Config.bar.workspaces.face === modelData.id
                                        type: TextButton.Tonal
                                        Accessible.name: qsTr("Workspace indicator: %1").arg(modelData.label)
                                        onClicked: {
                                            Config.bar.workspaces.face = modelData.id;
                                            Config.save();
                                        }
                                    }
                                }
                            }

                            AdvancedDisclosure {
                                Layout.fillWidth: true
                                session: root.session
                                sectionId: "workspaces-advanced"
                                title: qsTr("Advanced workspace indicator motion")
                                summary: qsTr("Needle stretch animation and trail ratio.")

                                // Needle travel (bar.workspaces.activeTrail): the
                                // active plate stretches toward the target, then
                                // lands as one cell. Instant under reduced motion.
                                SwitchRow {
                                    label: qsTr("Needle travel")
                                    checked: Config.bar.workspaces.activeTrail
                                    onToggled: checked => {
                                        Config.bar.workspaces.activeTrail = checked;
                                        Config.save();
                                    }
                                }

                                SizeSlider {
                                    visible: Config.bar.workspaces.activeTrail
                                    target: Config.bar.workspaces
                                    key: "trailRatio"
                                    label: qsTr("Needle trail ratio")
                                    from: 1
                                    to: 2.5
                                    stepSize: 0.1
                                    decimals: 1
                                    suffix: "×"
                                    defaultValue: 1.6
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show empty workspaces")
                                checked: Config.bar.workspaces.showUnoccupied
                                onToggled: checked => {
                                    Config.bar.workspaces.showUnoccupied = checked;
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show active workspace only")
                                checked: Config.bar.workspaces.activeOnly
                                onToggled: checked => {
                                    Config.bar.workspaces.activeOnly = checked;
                                    Config.save();
                                }
                            }

                            // Broken-dimension-line mark where shown numbers skip.
                            SwitchRow {
                                label: qsTr("Gap breaks")
                                checked: Config.bar.workspaces.gapBreaks
                                onToggled: checked => {
                                    Config.bar.workspaces.gapBreaks = checked;
                                    Config.save();
                                }
                            }

                            StyledText {
                                text: qsTr("Workspace name capitalisation")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.smaller
                            }

                            SegmentedControl {
                                accessibleName: qsTr("Workspace name capitalisation")
                                model: [qsTr("Preserve"), qsTr("Upper"), qsTr("Lower")]
                                currentIndex: Config.bar.workspaces.capitalisation === "upper" ? 1 : Config.bar.workspaces.capitalisation === "lower" ? 2 : 0
                                onActivated: index => {
                                    Config.bar.workspaces.capitalisation = index === 1 ? "upper" : index === 2 ? "lower" : "preserve";
                                    Config.save();
                                }
                            }

                            AdvancedDisclosure {
                                Layout.fillWidth: true
                                session: root.session
                                sectionId: "workspaces-labels"
                                title: qsTr("Custom workspace labels")
                                summary: qsTr("Override default numerals with custom glyphs or symbols.")

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Appearance.spacing.small

                                    StyledText {
                                        text: qsTr("Empty workspace label")
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.smaller
                                    }

                                    StyledRect {
                                        Layout.fillWidth: true
                                        implicitHeight: wsLabelField.implicitHeight + Appearance.padding.small * 2
                                        radius: Appearance.rounding.small
                                        color: Signal.palette.sunken
                                        border.width: 1
                                        border.color: Signal.palette.rule

                                        StyledTextField {
                                            id: wsLabelField
                                            anchors.fill: parent
                                            anchors.margins: Appearance.padding.small
                                            text: Config.bar.workspaces.label
                                            placeholderText: qsTr("Default (workspace number)")
                                            Accessible.name: qsTr("Empty workspace label")
                                            onEditingFinished: {
                                                Config.bar.workspaces.label = text;
                                                Config.save();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: qsTr("Occupied workspace label")
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.smaller
                                    }

                                    StyledRect {
                                        Layout.fillWidth: true
                                        implicitHeight: wsOccupiedLabelField.implicitHeight + Appearance.padding.small * 2
                                        radius: Appearance.rounding.small
                                        color: Signal.palette.sunken
                                        border.width: 1
                                        border.color: Signal.palette.rule

                                        StyledTextField {
                                            id: wsOccupiedLabelField
                                            anchors.fill: parent
                                            anchors.margins: Appearance.padding.small
                                            text: Config.bar.workspaces.occupiedLabel
                                            placeholderText: qsTr("Default")
                                            Accessible.name: qsTr("Occupied workspace label")
                                            onEditingFinished: {
                                                Config.bar.workspaces.occupiedLabel = text;
                                                Config.save();
                                            }
                                        }
                                    }

                                    StyledText {
                                        text: qsTr("Active workspace label")
                                        color: Signal.palette.inkMuted
                                        font.pointSize: Appearance.font.size.smaller
                                    }

                                    StyledRect {
                                        Layout.fillWidth: true
                                        implicitHeight: wsActiveLabelField.implicitHeight + Appearance.padding.small * 2
                                        radius: Appearance.rounding.small
                                        color: Signal.palette.sunken
                                        border.width: 1
                                        border.color: Signal.palette.rule

                                        StyledTextField {
                                            id: wsActiveLabelField
                                            anchors.fill: parent
                                            anchors.margins: Appearance.padding.small
                                            text: Config.bar.workspaces.activeLabel
                                            placeholderText: qsTr("Default")
                                            Accessible.name: qsTr("Active workspace label")
                                            onEditingFinished: {
                                                Config.bar.workspaces.activeLabel = text;
                                                Config.save();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Scroll Actions")
                                color: Signal.palette.ink
                            }

                            ConnectedButtonGroup {
                                rootItem: root

                                options: [
                                    {
                                        label: qsTr("Workspaces"),
                                        propertyName: "scrollWorkspaces",
                                        onToggled: function (checked) {
                                            root.scrollWorkspaces = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Volume"),
                                        propertyName: "scrollVolume",
                                        onToggled: function (checked) {
                                            root.scrollVolume = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Brightness"),
                                        propertyName: "scrollBrightness",
                                        onToggled: function (checked) {
                                            root.scrollBrightness = checked;
                                            root.saveConfig();
                                        }
                                    }
                                ]
                            }
                        }
                    }

                    ColumnLayout {
                        id: middleColumnLayout
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Appearance.spacing.normal

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Clock")
                                color: Signal.palette.ink
                            }

                            SwitchRow {
                                label: qsTr("Show clock icon")
                                checked: root.clockShowIcon
                                onToggled: checked => {
                                    root.clockShowIcon = checked;
                                    root.saveConfig();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show date")
                                checked: Config.bar.clock.showDate
                                onToggled: checked => {
                                    Config.bar.clock.showDate = checked;
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show seconds")
                                checked: Config.bar.clock.showSeconds
                                onToggled: checked => {
                                    Config.bar.clock.showSeconds = checked;
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Clock background chip")
                                checked: Config.bar.clock.background
                                onToggled: checked => {
                                    Config.bar.clock.background = checked;
                                    Config.save();
                                }
                            }

                            StyledText {
                                text: qsTr("Date format")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.smaller
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: globalDateFmtField.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken
                                border.width: 1
                                border.color: Signal.palette.rule

                                StyledTextField {
                                    id: globalDateFmtField
                                    anchors.fill: parent
                                    anchors.margins: Appearance.padding.small
                                    text: Config.bar.clock.dateFormat
                                    placeholderText: "ddd d MMM"
                                    Accessible.name: qsTr("Clock date format")
                                    onEditingFinished: {
                                        const v = text.trim();
                                        Config.bar.clock.dateFormat = v.length > 0 ? v : "ddd d MMM";
                                        Config.save();
                                    }
                                }
                            }
                        }

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Active Window")
                                color: Signal.palette.ink
                            }

                            SwitchRow {
                                label: qsTr("Compact title (app name)")
                                checked: Config.bar.activeWindow.compact
                                onToggled: checked => {
                                    Config.bar.activeWindow.compact = checked;
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show application icon")
                                checked: Config.bar.activeWindow.showIcon
                                onToggled: checked => {
                                    Config.bar.activeWindow.showIcon = checked;
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Invert vertical title rotation")
                                checked: Config.bar.activeWindow.inverted
                                onToggled: checked => {
                                    Config.bar.activeWindow.inverted = checked;
                                    Config.save();
                                }
                            }

                            SpinBoxRow {
                                label: qsTr("Max title width (px, 0 = unlimited)")
                                value: Config.bar.activeWindow.maxWidth
                                min: 0
                                max: 800
                                step: 20
                                onValueModified: value => {
                                    Config.bar.activeWindow.maxWidth = value > 0 ? Math.max(120, Math.min(800, Math.round(value))) : 0;
                                    Config.save();
                                }
                            }
                        }

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Bar Behavior")
                                color: Signal.palette.ink
                            }

                            StyledText {
                                text: qsTr("Launcher mark")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.smaller
                            }

                            SegmentedControl {
                                accessibleName: qsTr("Bar launcher mark")
                                model: [qsTr("Hornero"), qsTr("Distro")]
                                currentIndex: Config.bar.mark === "distro" ? 1 : 0
                                onActivated: index => {
                                    Config.bar.mark = index === 1 ? "distro" : "hornero";
                                    Config.save();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Persistent")
                                checked: root.persistent
                                onToggled: checked => {
                                    root.persistent = checked;
                                    root.saveConfig();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Show on hover")
                                checked: root.showOnHover
                                onToggled: checked => {
                                    root.showOnHover = checked;
                                    root.saveConfig();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Hide middle section on empty desktop")
                                checked: Config.bar.hideMiddleOnDesktop
                                onToggled: checked => {
                                    Config.bar.hideMiddleOnDesktop = checked;
                                    Config.save();
                                }
                            }

                            AdvancedDisclosure {
                                Layout.fillWidth: true
                                session: root.session
                                sectionId: "bar-drag-threshold"
                                title: qsTr("Advanced gesture threshold")
                                summary: qsTr("Minimum drag distance before panel gestures trigger.")

                                SliderInput {
                                    Layout.fillWidth: true

                                    label: qsTr("Drag threshold")
                                    value: root.dragThreshold
                                    from: 0
                                    to: 100
                                    suffix: "px"
                                    validator: IntValidator {
                                        bottom: 0
                                        top: 100
                                    }
                                    formatValueFunction: val => Math.round(val).toString()
                                    parseValueFunction: text => parseInt(text)

                                    onValueModified: newValue => {
                                        root.dragThreshold = Math.round(newValue);
                                        root.saveConfig();
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        id: rightColumnLayout
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Appearance.spacing.normal

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Popouts")
                                color: Signal.palette.ink
                            }

                            SwitchRow {
                                label: qsTr("Active window")
                                checked: root.popoutActiveWindow
                                onToggled: checked => {
                                    root.popoutActiveWindow = checked;
                                    root.saveConfig();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Tray")
                                checked: root.popoutTray
                                onToggled: checked => {
                                    root.popoutTray = checked;
                                    root.saveConfig();
                                }
                            }

                            SwitchRow {
                                label: qsTr("Status icons")
                                checked: root.popoutStatusIcons
                                onToggled: checked => {
                                    root.popoutStatusIcons = checked;
                                    root.saveConfig();
                                }
                            }
                        }

                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Tray Settings")
                                color: Signal.palette.ink
                            }

                            ConnectedButtonGroup {
                                rootItem: root

                                options: [
                                    {
                                        label: qsTr("Background"),
                                        propertyName: "trayBackground",
                                        onToggled: function (checked) {
                                            root.trayBackground = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Compact"),
                                        propertyName: "trayCompact",
                                        onToggled: function (checked) {
                                            root.trayCompact = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Recolour"),
                                        propertyName: "trayRecolour",
                                        onToggled: function (checked) {
                                            root.trayRecolour = checked;
                                            root.saveConfig();
                                        }
                                    }
                                ]
                            }

                            SpinBoxRow {
                                label: qsTr("Tray icon size (px, 0 = auto)")
                                value: Config.bar.tray.iconSize
                                min: 0
                                max: 36
                                step: 1
                                onValueModified: value => {
                                    Config.bar.tray.iconSize = value > 0 ? Math.max(12, Math.min(36, Math.round(value))) : 0;
                                    Config.save();
                                }
                            }

                            StyledText {
                                text: qsTr("Hidden tray icons (comma-separated IDs)")
                                color: Signal.palette.inkMuted
                                font.pointSize: Appearance.font.size.smaller
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                implicitHeight: hiddenTrayField.implicitHeight + Appearance.padding.small * 2
                                radius: Appearance.rounding.small
                                color: Signal.palette.sunken
                                border.width: 1
                                border.color: Signal.palette.rule

                                StyledTextField {
                                    id: hiddenTrayField
                                    anchors.fill: parent
                                    anchors.margins: Appearance.padding.small
                                    text: Config.bar.toArray(Config.bar.tray.hiddenIcons).join(", ")
                                    placeholderText: qsTr("e.g. discord, steam")
                                    Accessible.name: qsTr("Hidden tray icon IDs")
                                    onEditingFinished: {
                                        Config.bar.tray.hiddenIcons = text.split(",").map(s => s.trim()).filter(s => s.length > 0);
                                        Config.save();
                                    }
                                }
                            }
                        }

                        // Extensions island (shell#441): configured like the tray.
                        SectionContainer {
                            Layout.fillWidth: true
                            alignTop: true

                            Eyebrow {
                                label: qsTr("Extensions Settings")
                                color: Signal.palette.ink
                            }

                            ConnectedButtonGroup {
                                rootItem: root

                                options: [
                                    {
                                        label: qsTr("Background"),
                                        propertyName: "extensionsBackground",
                                        onToggled: function (checked) {
                                            root.extensionsBackground = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Compact"),
                                        propertyName: "extensionsCompact",
                                        onToggled: function (checked) {
                                            root.extensionsCompact = checked;
                                            root.saveConfig();
                                        }
                                    },
                                    {
                                        label: qsTr("Recolour"),
                                        propertyName: "extensionsRecolour",
                                        onToggled: function (checked) {
                                            root.extensionsRecolour = checked;
                                            root.saveConfig();
                                        }
                                    }
                                ]
                            }

                            AdvancedDisclosure {
                                Layout.fillWidth: true
                                session: root.session
                                sectionId: "extensions-sizing"
                                title: qsTr("Advanced indicator sizing & budgets")
                                summary: qsTr("Maximum indicator width and space limits before items overflow.")

                                SizeSlider {
                                    target: Config.bar.extensions
                                    key: "itemMaxWidth"
                                    label: qsTr("Widest indicator")
                                    from: 60
                                    to: 320
                                    defaultValue: 160
                                    stepSize: 10
                                    suffix: "px"
                                }

                                SizeSlider {
                                    target: Config.bar.extensions
                                    key: "sectionBudget"
                                    label: qsTr("Room per island before indicators move to Extensions")
                                    from: 8
                                    to: 40
                                    defaultValue: 18
                                    stepSize: 1
                                    suffix: "%"
                                }

                                SizeSlider {
                                    target: Config.bar.extensions
                                    key: "islandBudget"
                                    label: qsTr("Room for the Extensions island before it collapses")
                                    from: 15
                                    to: 60
                                    defaultValue: 40
                                    stepSize: 1
                                    suffix: "%"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
