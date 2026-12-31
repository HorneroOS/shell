pragma ComponentBehavior: Bound

import "barorder.js" as BarOrder
import "bargeometry.js" as Geo
import qs.components
import qs.components.controls
import qs.config
import qs.services
import qs.modules.layoutpicker
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Bar size and shape controls for the Bars pane. Every value a layout
// ships is a default, not a verdict: thickness, margin, style, density,
// backdrop, reservation, auto-hide, opacity, border, separators, padding, and
// edge per bar, plus the cell size, content scale, reveal timing, density,
// radius, gap and padding for all bars. Edits follow `scope` (global or a
// per-screen override).
ColumnLayout {
    id: root

    // The active catalogue preset name ("" when the layout is custom).
    property string presetName: ""
    property string scope: ""
    property int barIndex: 0
    property bool externalBarSelector: false

    readonly property var bars: BarOrder.barsForScope(Config.bar.bars, Config.bar.perScreen, root.scope)
    readonly property int safeBarIndex: root.bars.length > 0 ? Math.max(0, Math.min(root.barIndex, root.bars.length - 1)) : 0
    readonly property var bar: root.bars[root.safeBarIndex] ?? null
    readonly property var occupiedEdges: root.bars.map(b => b.edge)
    readonly property var preset: presetFile.preset
    readonly property var presetGlobals: Geo.presetGlobals(root.preset)

    function edgeTitle(edge: string): string {
        return edge === "top" ? qsTr("Top bar") : edge === "bottom" ? qsTr("Bottom bar") : edge === "left" ? qsTr("Left bar") : qsTr("Right bar");
    }

    function commitBars(next: var): void {
        if (root.scope === "")
            Config.bar.bars = next;
        else
            Config.bar.perScreen = BarOrder.withScreenBars(Config.bar.perScreen, root.scope, next);
        Config.save();
    }

    function setField(field: string, value: var): void {
        root.commitBars(Geo.setBarField(root.bars, root.safeBarIndex, field, value));
    }

    function resetBar(): void {
        Undo.offerValues("bar-reset", qsTr("Bar reset to the layout default"), [
            {
                "obj": Config.bar,
                "keys": [root.scope === "" ? "bars" : "perScreen"]
            }
        ], qsTr("Undo brings back this bar's thickness, gap, style and density."));
        root.commitBars(Geo.resetBar(root.bars, root.safeBarIndex, root.preset));
    }

    function setSize(name: string, value: real): void {
        Config.bar.sizes[name] = Geo.clamp(name, value);
        Config.save();
    }

    function setActiveInset(value: real): void {
        Config.bar.workspaces.activeInset = Geo.clamp("activeInset", value);
        Config.save();
    }

    function setWorkspaceField(name: string, value: real): void {
        Config.bar.workspaces[name] = Geo.clamp(name, value);
        Config.save();
    }

    function setScale(group: string, value: real): void {
        Config.appearance[group].scale = Geo.clamp(group + "Scale", value);
        Config.save();
    }

    function resetGlobals(): void {
        const g = root.presetGlobals;
        Undo.offerValues("bar-sizes-reset", qsTr("Sizes reset to the layout default"), [
            {
                "obj": Config.bar.sizes,
                "keys": ["innerWidth", "islandInset", "contentScale", "iconScale", "textScale", "itemSpacing", "textWeight", "densityScale", "autoDensity"]
            },
            {
                "obj": Config.bar.workspaces,
                "keys": ["activeInset"]
            },
            {
                "obj": Config.bar,
                "keys": ["typeface"]
            },
            {
                "obj": Config.appearance.rounding,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.spacing,
                "keys": ["scale"]
            },
            {
                "obj": Config.appearance.padding,
                "keys": ["scale"]
            }
        ], qsTr("Undo brings back your cell size, scales, text face, radius, gap and padding."));

        Config.bar.sizes.innerWidth = g.innerWidth;
        Config.bar.sizes.islandInset = g.islandInset;
        Config.bar.workspaces.activeInset = g.activeInset;
        Config.bar.workspaces.glyphScale = g.glyphScale;
        Config.bar.workspaces.maxWindowIcons = g.maxWindowIcons;
        Config.bar.sizes.contentScale = g.contentScale;
        Config.bar.sizes.iconScale = g.iconScale;
        Config.bar.sizes.textScale = g.textScale;
        Config.bar.sizes.itemSpacing = g.itemSpacing;
        Config.bar.sizes.textWeight = g.textWeight;
        Config.bar.typeface = g.typeface;
        Config.bar.sizes.densityScale = g.densityScale;
        Config.bar.sizes.autoDensity = true;
        Config.appearance.rounding.scale = g.roundingScale;
        Config.appearance.spacing.scale = g.spacingScale;
        Config.appearance.padding.scale = g.paddingScale;
        Config.save();
    }

    Layout.fillWidth: true
    spacing: Appearance.spacing.normal

    // The preset's own JSON, shipped with the shell (presets/<name>.json).
    FileView {
        id: presetFile

        property var preset: {
            try {
                return root.presetName.length > 0 && text().length > 0 ? JSON.parse(text()) : null;
            } catch (e) {
                return null;
            }
        }

        path: root.presetName.length > 0 ? `${Quickshell.shellDir}/presets/${root.presetName}.json` : ""
        blockLoading: true
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Size & shape")
        font.pointSize: Appearance.font.size.normal
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Every layout ships a tuned default. Change any of it here; the bars on your screen follow while you drag. Reset returns to what the current layout ships.")
        wrapMode: Text.WordWrap
        color: Signal.palette.inkMuted
        font.pointSize: Appearance.font.size.smaller
    }

    Flow {
        Layout.fillWidth: true
        visible: !root.externalBarSelector && root.bars.length > 1
        spacing: Appearance.spacing.small

        Repeater {
            model: root.bars.length

            TextButton {
                required property int index

                text: root.edgeTitle(root.bars[index]?.edge ?? "")
                toggle: true
                checked: root.safeBarIndex === index
                type: TextButton.Tonal
                onClicked: root.barIndex = index
            }
        }
    }

    // Live multi-bar miniature preview of the active scope's bar set.
    StyledRect {
        id: previewFrame

        visible: root.bars.length > 0
        Layout.preferredWidth: 264
        Layout.preferredHeight: 150
        radius: Appearance.rounding.small
        color: Signal.palette.sunken
        border.width: 1
        border.color: Signal.palette.rule
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Live preview of %1 bar(s); selected %2 bar is %3 px thick")
            .arg(root.bars.length)
            .arg(({
                top: qsTr("top", "screen edge"),
                bottom: qsTr("bottom", "screen edge"),
                left: qsTr("left", "screen edge"),
                right: qsTr("right", "screen edge")
            })[root.bar?.edge ?? ""] ?? (root.bar?.edge ?? ""))
            .arg(root.bar?.thickness ?? 0)

        LayoutPreview {
            anchors.fill: parent
            anchors.margins: 2
            bars: root.bars
            specs: root.bars
            highlighted: true
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.bar !== null
        spacing: Appearance.spacing.small

        SpinBoxRow {
            label: qsTr("Thickness (px)")
            value: root.bar?.thickness ?? Geo.LIMITS.thickness.fallback
            min: Geo.LIMITS.thickness.min
            max: Geo.LIMITS.thickness.max
            step: Geo.LIMITS.thickness.step
            onValueModified: value => root.setField("thickness", value)
        }

        SpinBoxRow {
            label: qsTr("Gap to screen edge (px)")
            value: root.bar?.margin ?? Geo.LIMITS.margin.fallback
            min: Geo.LIMITS.margin.min
            max: Geo.LIMITS.margin.max
            step: Geo.LIMITS.margin.step
            onValueModified: value => root.setField("margin", value)
        }

        SpinBoxRow {
            label: qsTr("Corner radius (px, -1 = style default)")
            value: root.bar?.radius ?? Geo.LIMITS.radius.fallback
            min: Geo.LIMITS.radius.min
            max: Geo.LIMITS.radius.max
            step: Geo.LIMITS.radius.step
            onValueModified: value => root.setField("radius", value)
        }

        StyledText {
            text: qsTr("Style")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        SegmentedControl {
            accessibleName: qsTr("Bar style")
            model: Geo.STYLES.map(s => s.charAt(0).toUpperCase() + s.slice(1))
            currentIndex: Math.max(0, Geo.STYLES.indexOf(root.bar?.style ?? "attached"))
            onActivated: index => root.setField("style", Geo.STYLES[index])
        }

        StyledText {
            text: qsTr("Backdrop")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        SegmentedControl {
            accessibleName: qsTr("Bar backdrop")
            model: [qsTr("Solid"), qsTr("Clear")]
            currentIndex: root.bar?.backdrop === "clear" ? 1 : 0
            onActivated: index => root.setField("backdrop", Geo.BACKDROPS[index])
        }

        SwitchRow {
            label: qsTr("Reserve screen space")
            checked: root.bar ? (typeof root.bar.reserve === "boolean" ? root.bar.reserve : Config.bar.styleReserves(root.bar.style)) : true
            onToggled: checked => root.setField("reserve", checked)
        }

        StyledText {
            text: qsTr("Auto-hide behavior")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        SegmentedControl {
            accessibleName: qsTr("Bar auto-hide mode")
            model: [qsTr("Inherit"), qsTr("Always visible"), qsTr("Auto-hide"), qsTr("Dodge active"), qsTr("Dodge windows")]
            currentIndex: Math.max(0, Geo.AUTO_HIDE_MODES.indexOf(root.bar?.autoHide ?? "inherit"))
            onActivated: index => root.setField("autoHide", Geo.AUTO_HIDE_MODES[index])
        }

        SpinBoxRow {
            label: qsTr("Opacity override (%, -1 = inherit global)")
            value: (typeof root.bar?.opacity === "number" && root.bar.opacity >= 0) ? Math.round(root.bar.opacity * 100) : -1
            min: -1
            max: 100
            step: 5
            onValueModified: value => root.setField("opacity", value < 0 ? -1 : value / 100)
        }

        SpinBoxRow {
            label: qsTr("Border width (px, -1 = theme default)")
            value: typeof root.bar?.borderWidth === "number" ? root.bar.borderWidth : Geo.LIMITS.borderWidth.fallback
            min: Geo.LIMITS.borderWidth.min
            max: Geo.LIMITS.borderWidth.max
            step: Geo.LIMITS.borderWidth.step
            onValueModified: value => root.setField("borderWidth", value)
        }

        SwitchRow {
            label: qsTr("Show segment separators")
            checked: root.bar?.showSeparators !== false
            onToggled: checked => root.setField("showSeparators", checked)
        }

        SpinBoxRow {
            label: qsTr("Horizontal edge padding (px, -1 = auto)")
            value: typeof root.bar?.paddingH === "number" ? root.bar.paddingH : Geo.LIMITS.paddingH.fallback
            min: Geo.LIMITS.paddingH.min
            max: Geo.LIMITS.paddingH.max
            step: Geo.LIMITS.paddingH.step
            onValueModified: value => root.setField("paddingH", value)
        }

        SpinBoxRow {
            label: qsTr("Vertical edge padding (px, -1 = auto)")
            value: typeof root.bar?.paddingV === "number" ? root.bar.paddingV : Geo.LIMITS.paddingV.fallback
            min: Geo.LIMITS.paddingV.min
            max: Geo.LIMITS.paddingV.max
            step: Geo.LIMITS.paddingV.step
            onValueModified: value => root.setField("paddingV", value)
        }

        StyledText {
            text: qsTr("Edge")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        Flow {
            Layout.fillWidth: true
            spacing: Appearance.spacing.small

            Repeater {
                model: Geo.EDGES

                TextButton {
                    id: edgeBtn

                    required property string modelData
                    readonly property bool isCurrent: (root.bar?.edge ?? "top") === modelData
                    readonly property bool isOccupied: !isCurrent && root.occupiedEdges.includes(modelData)
                    readonly property string edgeLabel: modelData === "top"
                        ? qsTr("Top")
                        : modelData === "bottom"
                            ? qsTr("Bottom")
                            : modelData === "left"
                                ? qsTr("Left")
                                : qsTr("Right")

                    text: isOccupied ? qsTr("%1 (in use)").arg(edgeLabel) : edgeLabel
                    toggle: true
                    checked: isCurrent
                    disabled: isOccupied
                    type: TextButton.Tonal
                    Accessible.name: isOccupied
                        ? qsTr("%1 edge occupied by another bar").arg(edgeLabel)
                        : qsTr("Move bar to %1 edge").arg(edgeLabel)
                    onClicked: root.setField("edge", modelData)

                    Tooltip {
                        target: edgeBtn
                        text: edgeBtn.isOccupied ? qsTr("Another bar is already placed on this edge") : qsTr("Place this bar on the %1 edge").arg(edgeBtn.edgeLabel)
                    }
                }
            }
        }

        StyledText {
            text: qsTr("Values show numbers beside glyphs; Glyphs keeps icons only.")
            color: Signal.palette.inkMuted
            font.pointSize: Appearance.font.size.smaller
        }

        SegmentedControl {
            accessibleName: qsTr("Bar density")
            model: [qsTr("Values"), qsTr("Glyphs")]
            currentIndex: root.bar?.density === "glyphs" ? 1 : 0
            onActivated: index => root.setField("density", Geo.DENSITIES[index])
        }

        TextButton {
            text: qsTr("Reset this bar")
            type: TextButton.Tonal
            Accessible.name: qsTr("Reset thickness, gap, style and density of this bar to the layout default")
            onClicked: root.resetBar()
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("All bars")
        font.pointSize: Appearance.font.size.normal
    }

    SpinBoxRow {
        label: qsTr("Auto-hide reveal delay (ms)")
        value: Config.bar.revealDelayMs
        min: Geo.LIMITS.revealDelayMs.min
        max: Geo.LIMITS.revealDelayMs.max
        step: Geo.LIMITS.revealDelayMs.step
        onValueModified: value => {
            Config.bar.revealDelayMs = Geo.clamp("revealDelayMs", value);
            Config.save();
        }
    }

    SpinBoxRow {
        label: qsTr("Auto-hide leave delay (ms)")
        value: Config.bar.hideDelayMs
        min: Geo.LIMITS.hideDelayMs.min
        max: Geo.LIMITS.hideDelayMs.max
        step: Geo.LIMITS.hideDelayMs.step
        onValueModified: value => {
            Config.bar.hideDelayMs = Geo.clamp("hideDelayMs", value);
            Config.save();
        }
    }

    SpinBoxRow {
        label: qsTr("Auto-hide edge trigger size (px)")
        value: Config.bar.revealEdgePx
        min: Geo.LIMITS.revealEdgePx.min
        max: Geo.LIMITS.revealEdgePx.max
        step: Geo.LIMITS.revealEdgePx.step
        onValueModified: value => {
            Config.bar.revealEdgePx = Geo.clamp("revealEdgePx", value);
            Config.save();
        }
    }

    SpinBoxRow {
        label: qsTr("Cell size (px)")
        value: Config.bar.sizes.innerWidth
        min: Geo.LIMITS.innerWidth.min
        max: Geo.LIMITS.innerWidth.max
        step: Geo.LIMITS.innerWidth.step
        onValueModified: value => root.setSize("innerWidth", value)
    }

    SpinBoxRow {
        label: qsTr("Island inset (px)")
        value: Config.bar.sizes.islandInset
        min: Geo.LIMITS.islandInset.min
        max: Geo.LIMITS.islandInset.max
        step: Geo.LIMITS.islandInset.step
        onValueModified: value => root.setSize("islandInset", value)
    }

    SpinBoxRow {
        label: qsTr("Active workspace inset (px)")
        value: Config.bar.workspaces.activeInset
        min: Geo.LIMITS.activeInset.min
        max: Geo.LIMITS.activeInset.max
        step: Geo.LIMITS.activeInset.step
        onValueModified: value => root.setActiveInset(value)
    }

    SpinBoxRow {
        label: qsTr("Workspace window glyph size (%)")
        value: Config.bar.workspaces.glyphScale
        min: Geo.LIMITS.glyphScale.min
        max: Geo.LIMITS.glyphScale.max
        step: Geo.LIMITS.glyphScale.step
        onValueModified: value => root.setWorkspaceField("glyphScale", value)
    }

    SpinBoxRow {
        label: qsTr("Workspace window glyphs per cell")
        value: Config.bar.workspaces.maxWindowIcons
        min: Geo.LIMITS.maxWindowIcons.min
        max: Geo.LIMITS.maxWindowIcons.max
        step: Geo.LIMITS.maxWindowIcons.step
        onValueModified: value => root.setWorkspaceField("maxWindowIcons", value)
    }

    SpinBoxRow {
        label: qsTr("Icon and label size (%)")
        value: Math.round(Config.bar.sizes.contentScale * 100)
        min: Geo.LIMITS.contentScale.min * 100
        max: Geo.LIMITS.contentScale.max * 100
        step: 5
        onValueModified: value => root.setSize("contentScale", value / 100)
    }

    SpinBoxRow {
        label: qsTr("Icon size (%)")
        value: Math.round(Config.bar.sizes.iconScale * 100)
        min: Geo.LIMITS.iconScale.min * 100
        max: Geo.LIMITS.iconScale.max * 100
        step: 5
        onValueModified: value => root.setSize("iconScale", value / 100)
    }

    SpinBoxRow {
        label: qsTr("Text size (%)")
        value: Math.round(Config.bar.sizes.textScale * 100)
        min: Geo.LIMITS.textScale.min * 100
        max: Geo.LIMITS.textScale.max * 100
        step: 5
        onValueModified: value => root.setSize("textScale", value / 100)
    }

    SpinBoxRow {
        label: qsTr("Text weight")
        value: Config.bar.sizes.textWeight
        min: Geo.LIMITS.textWeight.min
        max: Geo.LIMITS.textWeight.max
        step: Geo.LIMITS.textWeight.step
        onValueModified: value => root.setSize("textWeight", value)
    }

    SpinBoxRow {
        label: qsTr("Space between items (%)")
        value: Math.round(Config.bar.sizes.itemSpacing * 100)
        min: Geo.LIMITS.itemSpacing.min * 100
        max: Geo.LIMITS.itemSpacing.max * 100
        step: 5
        onValueModified: value => root.setSize("itemSpacing", value / 100)
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Text face")
        font.pointSize: Appearance.font.size.smaller
        color: Signal.palette.inkMuted
    }

    SegmentedControl {
        accessibleName: qsTr("Text face of bar values and labels")
        model: [qsTr("Mono (Signal)"), qsTr("Sans (clean)")]
        currentIndex: Config.bar.typeface === "sans" ? 1 : 0
        onActivated: index => {
            Config.bar.typeface = index === 1 ? "sans" : "mono";
            Config.save();
        }
    }

    SpinBoxRow {
        label: qsTr("Density (%)")
        value: Math.round(Config.bar.sizes.densityScale * 100)
        min: Geo.LIMITS.densityScale.min * 100
        max: Geo.LIMITS.densityScale.max * 100
        step: 5
        onValueModified: value => root.setSize("densityScale", value / 100)
    }

    SwitchRow {
        label: qsTr("Follow screen height")
        checked: Config.bar.sizes.autoDensity
        onToggled: checked => {
            Config.bar.sizes.autoDensity = checked;
            Config.save();
        }
    }

    SpinBoxRow {
        label: qsTr("Corner radius (%)")
        value: Math.round(Config.appearance.rounding.scale * 100)
        min: Geo.LIMITS.roundingScale.min * 100
        max: Geo.LIMITS.roundingScale.max * 100
        step: 10
        onValueModified: value => root.setScale("rounding", value / 100)
    }

    SpinBoxRow {
        label: qsTr("Gap between items (%)")
        value: Math.round(Config.appearance.spacing.scale * 100)
        min: Geo.LIMITS.spacingScale.min * 100
        max: Geo.LIMITS.spacingScale.max * 100
        step: 5
        onValueModified: value => root.setScale("spacing", value / 100)
    }

    SpinBoxRow {
        label: qsTr("Padding (%)")
        value: Math.round(Config.appearance.padding.scale * 100)
        min: Geo.LIMITS.paddingScale.min * 100
        max: Geo.LIMITS.paddingScale.max * 100
        step: 5
        onValueModified: value => root.setScale("padding", value / 100)
    }

    TextButton {
        text: qsTr("Reset all sizes")
        type: TextButton.Tonal
        Accessible.name: qsTr("Reset cell size, scales, text face, radius, gap and padding to the layout default")
        onClicked: root.resetGlobals()
    }
}
