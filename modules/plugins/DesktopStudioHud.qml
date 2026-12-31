pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import QtQuick
import QtQuick.Layouts

// Signal-styled Desktop Studio HUD.
// Always visible when Plugins.desktopEditing is true — including when the
// desktop currently has 0 widgets — providing "+ Add Widget", configurable grid
// step, visual grid overlay, independent guides toggle, global surface style,
// per-screen layout presets, auto-arrange, reset, 30-step undo/redo, and a
// contextual multi-select alignment/distribution/match-size bar.
Rectangle {
    id: root

    required property bool hasContent
    required property bool deckWanted
    required property int noRoomCount
    required property bool drawerOpen
    required property bool canUndo
    property bool canRedo: false
    property int selectedCount: 0
    property var presetNames: []
    required property real hostWidth

    signal toggleDrawerRequested
    signal autoArrangeRequested
    signal resetLayoutRequested
    signal undoRequested
    signal redoRequested
    signal doneRequested
    signal savePresetRequested(string name)
    signal applyPresetRequested(string name)
    signal deletePresetRequested(string name)
    signal alignRequested(string edge)
    signal distributeRequested(string axis)
    signal matchSizeRequested(string dim)
    signal clearSelectionRequested

    property bool presetsOpen: false
    property string presetDraft: ""

    onVisibleChanged: {
        if (!visible)
            root.presetsOpen = false;
    }

    readonly property var surfaceOrder: ["solid", "glass", "blur", "frosted", "clear"]
    readonly property var gridStepOrder: [0, 4, 8, 12, 16, 24]
    readonly property string surfaceLabel: {
        const s = Config.plugins.desktopSurfaceStyle;
        if (s === "glass")
            return qsTr("Glass");
        if (s === "blur")
            return qsTr("Blur");
        if (s === "frosted")
            return qsTr("Frosted");
        if (s === "clear")
            return qsTr("Clear");
        return qsTr("Solid");
    }
    readonly property string snapLabel: {
        if (!Config.plugins.desktopSnapGrid)
            return qsTr("Snap: Free");
        const g = Config.plugins.desktopGridSize;
        if (g === 8)
            return qsTr("Snap: 8px");
        return qsTr("Snap: %1px").arg(g);
    }
    readonly property string gridOverlayLabel: {
        if (!Config.plugins.desktopShowGrid)
            return qsTr("Grid: Off");
        return Config.plugins.desktopGridStyle === "lines" ? qsTr("Grid: Lines") : qsTr("Grid: Dots");
    }

    function cycleSurface(): void {
        const current = Config.plugins.desktopSurfaceStyle || "solid";
        const idx = root.surfaceOrder.indexOf(current);
        const next = root.surfaceOrder[(idx + 1) % root.surfaceOrder.length];
        Config.plugins.setDesktopSurfaceStyle(next);
    }

    function cycleGridStep(): void {
        const current = Config.plugins.desktopSnapGrid ? Config.plugins.desktopGridSize : 0;
        const idx = root.gridStepOrder.indexOf(current);
        const next = root.gridStepOrder[(idx + 1) % root.gridStepOrder.length];
        if (next === 0) {
            Config.plugins.setDesktopSnapGrid(false);
        } else {
            Config.plugins.setDesktopGridSize(next);
            Config.plugins.setDesktopSnapGrid(true);
        }
    }

    function cycleGridOverlay(): void {
        if (!Config.plugins.desktopShowGrid) {
            Config.plugins.setDesktopGridStyle("dots");
            Config.plugins.setDesktopShowGrid(true);
        } else if (Config.plugins.desktopGridStyle === "dots") {
            Config.plugins.setDesktopGridStyle("lines");
        } else {
            Config.plugins.setDesktopShowGrid(false);
        }
    }

    readonly property bool compactLayout: root.hostWidth < 1180

    width: Math.min(Math.max(260, root.hostWidth - Appearance.padding.normal * 2), hudContent.implicitWidth + Appearance.padding.larger * 2)
    height: hudContent.implicitHeight + Appearance.padding.normal * 2
    radius: Appearance.rounding.small
    color: Signal.palette.lifted
    border.width: 1
    border.color: Signal.palette.ruleStrong
    z: 2000

    Column {
        id: hudContent

        anchors.centerIn: parent
        width: Math.min(root.hostWidth - Appearance.padding.larger * 4, Math.max(toolbarFlow.implicitWidth, selectionRow.visible ? selectionRow.implicitWidth : 0, emptyHint.visible ? emptyHint.implicitWidth : 0))
        spacing: Appearance.spacing.smaller

        Flow {
            id: toolbarFlow

            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, implicitWidth)
            spacing: Appearance.spacing.small

            Rectangle {
                width: 2
                height: 24
                color: Signal.palette.cue
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                mono: true
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.08
                color: Signal.palette.ink
                text: qsTr("Desktop Studio")
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                visible: root.hasContent && root.hostWidth >= 1780
                text: qsTr("Arrows move · Alt free · Ctrl+Z undo · Esc done")
            }

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                visible: root.noRoomCount > 0
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.alert
                text: qsTr("%n hidden: no room", "", root.noRoomCount)
            }

            ToolbarButton {
                label: root.drawerOpen ? qsTr("Close drawer") : qsTr("+ Add Widget")
                active: root.drawerOpen
                onActivated: root.toggleDrawerRequested()
            }

            ToolbarButton {
                label: root.snapLabel
                active: Config.plugins.desktopSnapGrid
                onActivated: root.cycleGridStep()
            }

            ToolbarButton {
                label: root.gridOverlayLabel
                active: Config.plugins.desktopShowGrid
                onActivated: root.cycleGridOverlay()
            }

            ToolbarButton {
                label: Config.plugins.desktopSnapGuides ? qsTr("Guides: On") : qsTr("Guides: Off")
                active: Config.plugins.desktopSnapGuides
                onActivated: Config.plugins.setDesktopSnapGuides(!Config.plugins.desktopSnapGuides)
            }

            ToolbarButton {
                visible: !root.deckWanted
                enabled: !Config.appearance.highContrast
                label: qsTr("Surface: %1").arg(Config.appearance.highContrast ? qsTr("Solid") : root.surfaceLabel)
                onActivated: root.cycleSurface()
            }

            ToolbarButton {
                visible: !root.deckWanted
                label: qsTr("Presets")
                active: root.presetsOpen
                onActivated: root.presetsOpen = !root.presetsOpen
            }

            ToolbarButton {
                visible: root.hasContent && !root.compactLayout
                label: qsTr("Auto-arrange")
                onActivated: root.autoArrangeRequested()
            }

            ToolbarButton {
                visible: root.hasContent
                label: qsTr("Reset layout")
                onActivated: root.resetLayoutRequested()
            }

            ToolbarButton {
                visible: root.canUndo
                label: qsTr("Undo")
                onActivated: root.undoRequested()
            }

            ToolbarButton {
                visible: root.canRedo
                label: qsTr("Redo")
                onActivated: root.redoRequested()
            }

            ToolbarButton {
                label: qsTr("Done")
                primary: true
                onActivated: root.doneRequested()
            }
        }

        // Contextual multi-select alignment, distribution & match-size toolbar.
        Flow {
            id: selectionRow

            visible: root.selectedCount >= 2
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, implicitWidth)
            spacing: Appearance.spacing.smaller

            StyledText {
                height: 24
                verticalAlignment: Text.AlignVCenter
                mono: true
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.signal
                text: qsTr("%1 selected").arg(root.selectedCount)
            }

            ToolbarButton {
                label: qsTr("Left")
                onActivated: root.alignRequested("left")
            }

            ToolbarButton {
                label: qsTr("Center H")
                onActivated: root.alignRequested("hcenter")
            }

            ToolbarButton {
                label: qsTr("Right")
                onActivated: root.alignRequested("right")
            }

            ToolbarButton {
                label: qsTr("Top")
                onActivated: root.alignRequested("top")
            }

            ToolbarButton {
                label: qsTr("Center V")
                onActivated: root.alignRequested("vcenter")
            }

            ToolbarButton {
                label: qsTr("Bottom")
                onActivated: root.alignRequested("bottom")
            }

            ToolbarButton {
                visible: root.selectedCount >= 3
                label: qsTr("Distribute H")
                onActivated: root.distributeRequested("horizontal")
            }

            ToolbarButton {
                visible: root.selectedCount >= 3
                label: qsTr("Distribute V")
                onActivated: root.distributeRequested("vertical")
            }

            ToolbarButton {
                label: qsTr("Match W")
                onActivated: root.matchSizeRequested("width")
            }

            ToolbarButton {
                label: qsTr("Match H")
                onActivated: root.matchSizeRequested("height")
            }

            ToolbarButton {
                label: qsTr("Clear")
                onActivated: root.clearSelectionRequested()
            }
        }

        StyledText {
            id: emptyHint

            anchors.horizontalCenter: parent.horizontalCenter
            visible: !root.hasContent
            font.pointSize: Appearance.font.size.small
            color: Signal.palette.inkMuted
            text: qsTr("No widgets on this screen yet — click + Add Widget to start.")
        }
    }

    // Per-screen Layout Presets dropdown popover.
    Rectangle {
        id: presetsPopover

        visible: root.visible && root.presetsOpen && !root.deckWanted
        anchors.top: parent.bottom
        anchors.topMargin: Appearance.spacing.small
        anchors.horizontalCenter: parent.horizontalCenter
        width: 288
        height: presetsCol.implicitHeight + Appearance.padding.normal * 2
        radius: Appearance.rounding.normal
        color: Signal.palette.lifted
        border.width: 1
        border.color: Signal.palette.ruleStrong
        z: 2050

        ColumnLayout {
            id: presetsCol

            anchors.fill: parent
            anchors.margins: Appearance.padding.normal
            spacing: Appearance.spacing.small

            StyledText {
                mono: true
                font.pointSize: Appearance.font.size.small
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Appearance.font.size.small * 0.06
                color: Signal.palette.inkMuted
                text: qsTr("Screen layout presets")
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Appearance.spacing.smaller

                Rectangle {
                    Layout.fillWidth: true
                    height: 26
                    radius: Appearance.rounding.small
                    color: Signal.palette.panel
                    border.width: 1
                    border.color: presetInput.activeFocus ? Signal.palette.signal : Signal.palette.ruleStrong

                    TextInput {
                        id: presetInput

                        anchors.fill: parent
                        anchors.leftMargin: Appearance.padding.small
                        anchors.rightMargin: Appearance.padding.small
                        verticalAlignment: TextInput.AlignVCenter
                        color: Signal.palette.ink
                        selectionColor: Signal.palette.signal
                        selectedTextColor: Signal.palette.onSignal
                        font.family: Appearance.font.family.sans
                        font.pointSize: Appearance.font.size.small
                        clip: true
                        text: root.presetDraft
                        onTextChanged: root.presetDraft = text
                        Keys.onReturnPressed: event => {
                            if (Config.plugins.validLayoutPresetName(root.presetDraft)) {
                                root.savePresetRequested(root.presetDraft.trim());
                                root.presetDraft = "";
                                presetInput.text = "";
                            }
                            event.accepted = true;
                        }
                        Keys.onEscapePressed: event => {
                            root.presetsOpen = false;
                            event.accepted = true;
                        }

                        StyledText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: presetInput.text === ""
                            font.pointSize: Appearance.font.size.small
                            color: Signal.palette.inkFaint
                            text: qsTr("Save snapshot…")
                        }
                    }
                }

                ToolbarButton {
                    label: qsTr("Save")
                    primary: true
                    enabled: Config.plugins.validLayoutPresetName(root.presetDraft)
                    onActivated: {
                        root.savePresetRequested(root.presetDraft.trim());
                        root.presetDraft = "";
                        presetInput.text = "";
                    }
                }
            }

            Repeater {
                model: root.presetNames

                delegate: RowLayout {
                    required property string modelData

                    Layout.fillWidth: true
                    spacing: Appearance.spacing.smaller

                    ToolbarButton {
                        Layout.fillWidth: true
                        label: modelData
                        onActivated: {
                            root.applyPresetRequested(modelData);
                            root.presetsOpen = false;
                        }
                    }

                    ToolbarButton {
                        label: qsTr("Delete")
                        onActivated: root.deletePresetRequested(modelData)
                    }
                }
            }

            StyledText {
                visible: !Array.isArray(root.presetNames) || root.presetNames.length === 0
                font.pointSize: Appearance.font.size.small
                color: Signal.palette.inkMuted
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                text: qsTr("No saved presets for this screen yet.")
            }
        }
    }

    component ToolbarButton: Rectangle {
        id: button

        property string label: ""
        property bool primary: false
        property bool active: false

        signal activated

        width: Math.max(24, buttonLabel.implicitWidth + Appearance.padding.normal * 2)
        height: 24
        implicitWidth: width
        implicitHeight: 24
        radius: Appearance.rounding.small
        opacity: button.enabled ? 1 : 0.45
        color: button.primary || button.active ? Signal.palette.signal : buttonArea.containsMouse ? Signal.palette.raised : Signal.palette.panel
        border.width: button.primary || button.active ? 0 : 1
        border.color: Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            if (button.enabled)
                button.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: button.label
        Accessible.onPressAction: {
            if (button.enabled)
                button.activated();
        }

        StyledText {
            id: buttonLabel

            anchors.centerIn: parent
            font.pointSize: Appearance.font.size.small
            font.weight: button.primary || button.active ? Font.Medium : Font.Normal
            color: button.primary || button.active ? Signal.palette.onSignal : Signal.palette.ink
            text: button.label
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: button.radius + 2
            color: "transparent"
            border.width: 2
            border.color: Signal.palette.focus
            visible: button.activeFocus && FocusMode.keyboard
        }

        MouseArea {
            id: buttonArea

            anchors.fill: parent
            enabled: button.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.activated()
        }
    }
}
