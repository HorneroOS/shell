pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.config
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Reusable grid of shell layout presets with mini previews.
// Hosts: layoutpicker modal (drawers), controlcenter layout pane
// (the dashboard Layout tab was removed by ADR 003).
// Data comes from `horneroctl shell preset list --full` (enriched JSON:
// name, display, description, lineage, position, style, active, plus the `bars` topology the previews draw);
// applying a preset deep-merges into shell.json and live-reloads
// (no shell restart needed). When horneroctl is missing or the list fails,
// the grid falls back to the empty state with the store path hint below;
// a `current` pointer naming an unknown preset resolves to no selection
// rather than a wrong badge.
Item {
    id: root

    // Keyboard navigation (arrow keys + Enter). Enable only when the host
    // gives this grid exclusive key focus (e.g. the modal picker).
    property bool keyboardNav: false
    property bool hostFocused: false
    // Offer "Applied · Undo" (services/Undo.qml) after a preset applies. The
    // Control Center turns this on; the modal picker has no strip to show it.
    property bool offerUndo: false

    property var presets: []
    property string currentName: ""
    property int focusIndex: 0
    // Width the host can give the grid (0 = unconstrained modal): columns
    // follow it so Settings > Layout and the modal picker both fit.
    property real availableWidth: 0

    readonly property int cardWidth: 212
    readonly property int count: presets.length
    // The preset the catalogue marks active (or null when none matches).
    readonly property var currentPreset: presets.find(p => p.name === currentName) ?? null
    readonly property int columns: {
        const maxCols = availableWidth > 0 ? Math.floor((availableWidth + Appearance.spacing.normal) / (cardWidth + Appearance.spacing.normal)) : (count > 12 ? 5 : 4);
        return Math.max(1, Math.min(maxCols, Math.max(count, 1)));
    }

    // Glyph per preset id. The shell owns its own iconography: the CLI's
    // legacy icon fields are ignored, and unknown (user) presets fall back
    // to the generic layout glyph.
    readonly property var presetGlyphs: ({
            "classic-bottom": "layout-bottombar",
            "classic-top": "layout-navbar",
            "cockpit": "layout-rows",
            "cockpit-clear": "blur",
            "cozy-minimal": "minimize",
            "dock-bottom": "layout-bottombar",
            "floating-island": "app-window",
            "gaming": "device-gamepad-2",
            "horizon": "layout-rows",
            "hornero-left": "layout-sidebar",
            "hornero-right": "layout-sidebar-right",
            "islands": "layout-columns",
            "minimal-left": "layout-sidebar",
            "minimal-top": "minimize",
            "productivity": "briefcase",
            "studio": "music"
        })

    function glyphFor(p: var): string {
        return root.presetGlyphs[p.name] ?? "layout-dashboard";
    }

    // Edge names and bar names as whole phrases, so each language can word
    // them naturally (docs/I18N.md).
    function edgeName(edge: string): string {
        return ({
                top: qsTr("top", "screen edge"),
                bottom: qsTr("bottom", "screen edge"),
                left: qsTr("left", "screen edge"),
                right: qsTr("right", "screen edge")
            })[edge] ?? edge;
    }

    function barName(edge: string): string {
        return ({
                top: qsTr("Top bar"),
                bottom: qsTr("Bottom bar"),
                left: qsTr("Left rail"),
                right: qsTr("Right rail")
            })[edge] ?? qsTr("%1 bar").arg(edge);
    }

    // Human topology summary for a card ("Two bars · top + bottom").
    function topologyLabel(p: var): string {
        const bars = Array.from(p.bars ?? []);
        const cap = s => s.charAt(0).toUpperCase() + s.slice(1);
        if (bars.length === 0) {
            const edge = p.position ?? p.edge;
            if (!edge)
                return qsTr("Topology preview unavailable");
            return root.barName(edge);
        }
        const clear = bars.every(b => b.backdrop === "clear") ? qsTr(" · clear") : bars.some(b => b.backdrop === "clear") ? qsTr(" · mixed") : "";
        if (bars.length > 1)
            return cap(bars.map(b => root.edgeName(b.edge)).join(" + ")) + clear;
        const b = bars[0];
        if (b.style === "dock")
            return qsTr("Dock · %1").arg(root.edgeName(b.edge)) + clear;
        if (b.style === "islands")
            return qsTr("Islands · %1").arg(root.edgeName(b.edge)) + clear;
        if (b.style === "floating")
            return qsTr("Floating · %1").arg(root.edgeName(b.edge)) + clear;
        return root.barName(b.edge) + clear;
    }

    implicitWidth: grid.implicitWidth
    implicitHeight: grid.implicitHeight

    function reload(): void {
        listProc.running = true;
    }

    // Applying goes through the PresetApply singleton (safety copy, one job
    // at a time, newest wins, Undo that survives this grid being unloaded).
    // The grid shows the choice at once and re-lists from disk when the job
    // finishes, which also corrects the marker after a failure.
    function apply(name: string): void {
        if (name === "")
            return;
        const p = root.presets.find(x => x.name === name);
        root.currentName = name;
        PresetApply.apply(name, p ? p.display : name, root.offerUndo);
    }

    Connections {
        target: PresetApply

        function onFinished(ok: bool, name: string): void {
            root.reload();
        }
    }

    function applyFocused(): void {
        const p = root.presets[root.focusIndex];
        if (p)
            root.apply(p.name);
    }

    function focusCurrentPreset(): void {
        if (!root.keyboardNav)
            return;
        const index = root.presets.findIndex(p => p.name === root.currentName);
        if (index >= 0) {
            root.focusIndex = index;
            // Applying a layout live-rebuilds the bars. Quickshell may move
            // active focus during that reload, so restore it to the picker
            // after the current event and binding updates have settled.
            Qt.callLater(() => {
                if (root.keyboardNav)
                    root.forceActiveFocus();
            });
        }
    }

    onKeyboardNavChanged: focusCurrentPreset()
    onCurrentNameChanged: focusCurrentPreset()

    Component.onCompleted: reload()

    Process {
        id: listProc

        command: ["horneroctl", "shell", "preset", "list", "--full"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text);
                    if (!Array.isArray(list))
                        throw new Error("expected a JSON array");
                    root.presets = list;
                    const active = list.find(p => p.active);
                    // Fallback chain: an unknown active pointer (stale
                    // state file, uninstalled preset) selects nothing
                    // instead of badgeing the wrong card.
                    root.currentName = active ? active.name : "";
                    // The list refresh completes after the apply process; by
                    // then the live shell reload may have taken focus again.
                    root.focusCurrentPreset();
                    if (!active)
                        console.warn("[layoutpicker] No active preset in list; selection cleared");
                } catch (e) {
                    console.warn("[layoutpicker] Failed to parse preset list:", e);
                    root.presets = [];
                    root.currentName = "";
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0 || exitStatus !== 0) {
                console.warn("[layoutpicker] horneroctl preset list failed (exit", exitCode + "); empty state shown");
                root.presets = [];
                root.currentName = "";
            }
        }
    }

    focus: root.keyboardNav

    Keys.onLeftPressed: {
        if (root.count > 0)
            root.focusIndex = (root.focusIndex - 1 + root.count) % root.count;
    }
    Keys.onRightPressed: {
        if (root.count > 0)
            root.focusIndex = (root.focusIndex + 1) % root.count;
    }
    Keys.onUpPressed: {
        if (root.count > 0)
            root.focusIndex = (root.focusIndex - root.columns + root.count) % root.count;
    }
    Keys.onDownPressed: {
        if (root.count > 0)
            root.focusIndex = (root.focusIndex + root.columns) % root.count;
    }
    Keys.onTabPressed: event => {
        if (root.activeFocus)
            FocusMode.handleTab(root, event, false);
        else
            event.accepted = false;
    }
    Keys.onBacktabPressed: event => {
        if (root.activeFocus)
            FocusMode.handleTab(root, event, true);
        else
            event.accepted = false;
    }
    Keys.onReturnPressed: root.applyFocused()
    Keys.onEnterPressed: root.applyFocused()

    GridLayout {
        id: grid

        anchors.centerIn: parent
        columns: root.columns
        rowSpacing: Appearance.spacing.normal
        columnSpacing: Appearance.spacing.normal

        Repeater {
            model: root.presets

            delegate: StyledRect {
                id: card

                required property var modelData
                required property int index

                readonly property bool isActive: modelData.name === root.currentName
                readonly property bool isFocused: root.keyboardNav && (root.activeFocus || root.hostFocused) && index === root.focusIndex

                implicitWidth: root.cardWidth
                implicitHeight: 226
                radius: Appearance.rounding.small
                color: isActive ? Signal.palette.signalWell : Signal.layer(Signal.palette.raised, 1)
                border.color: isFocused ? Signal.palette.focus : isActive ? Signal.palette.signal : Signal.palette.rule
                border.width: isFocused || isActive ? 2 : 1

                FileView {
                    id: specFile

                    readonly property var spec: {
                        if (path === "")
                            return [];
                        try {
                            return JSON.parse(text()).bar.bars;
                        } catch (e) {
                            return [];
                        }
                    }

                    path: root.presetGlyphs[card.modelData.name] ? Qt.resolvedUrl(`${Quickshell.shellDir}/presets/${card.modelData.name}.json`) : ""
                }

                Behavior on color {
                    CAnim {}
                }

                Behavior on border.color {
                    CAnim {}
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    LayoutPreview {
                        Layout.alignment: Qt.AlignHCenter
                        bars: card.modelData.bars ?? []
                        // Real geometry and components from the shipped preset
                        // JSON; user presets fall back to the CLI's counts.
                        specs: specFile.spec
                        highlighted: card.isActive || card.isFocused

                        // Current layout badge on the preview corner
                        StyledRect {
                            visible: card.isActive
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 4
                            implicitWidth: currentIcon.implicitWidth + 4
                            implicitHeight: currentIcon.implicitHeight + 4
                            radius: Appearance.rounding.small
                            color: Signal.palette.signal

                            Glyph {
                                id: currentIcon

                                anchors.centerIn: parent
                                name: "check"
                                color: Signal.palette.onSignal
                                font.pointSize: Appearance.font.size.small
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small

                        Glyph {
                            name: root.glyphFor(card.modelData)
                            color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: card.modelData.display
                                font.pointSize: Appearance.font.size.normal
                                font.weight: card.isActive ? Font.Medium : Font.Normal
                                color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.ink
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.topologyLabel(card.modelData)
                                font.pointSize: Appearance.font.size.smaller
                                color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                elide: Text.ElideRight
                            }

                            // Credit for presets derived from other projects.
                            StyledText {
                                Layout.fillWidth: true
                                visible: (card.modelData.lineage ?? "").length > 0
                                text: qsTr("After %1").arg(card.modelData.lineage ?? "")
                                font.pointSize: Appearance.font.size.small
                                color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.inkMuted
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                            }
                        }
                    }

                    Item {
                        Layout.fillHeight: true
                    }
                }

                Accessible.role: Accessible.Button
                Accessible.name: card.modelData.display
                Accessible.description: root.topologyLabel(card.modelData) + ((card.modelData.lineage ?? "").length > 0 ? ". " + qsTr("After %1").arg(card.modelData.lineage) : "") + (card.isActive ? ". " + qsTr("Current layout") : "")

                StateLayer {
                    radius: card.radius
                    onClicked: {
                        root.focusIndex = card.index;
                        root.apply(card.modelData.name);
                    }
                }
            }
        }
    }

    // Empty state
    StyledText {
        anchors.centerIn: parent
        visible: root.count === 0
        // Presets are package data with user overrides in the Hornero XDG tree.
        text: qsTr("No presets found — check ~/.local/share/hornero/shell-presets")
        color: Signal.palette.inkMuted
    }
}
