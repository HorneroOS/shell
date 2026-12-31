.pragma library

// Pure bar geometry editing for the Bars pane (user directive: every
// debatable size is an end-user control). One bar of `bar.bars` is
// {edge, style, reserve, margin, thickness, radius, density, backdrop, groups};
// the global sizes live in `bar.sizes` and `appearance.{rounding,spacing,
// padding}.scale`. Every function returns a copy, clamps to the same limits
// config/BarConfig.qml enforces, and never touches groups or options.

var EDGES = ["top", "bottom", "left", "right"];
var STYLES = ["attached", "inset", "floating", "islands", "dock"];
var DENSITIES = ["values", "glyphs"];
var BACKDROPS = ["solid", "clear"];
var AUTO_HIDE_MODES = ["inherit", "never", "always", "dodge-active", "dodge-windows"];

// Inclusive limits, with the factory default each control resets to when no
// catalogue preset is known. `thickness` is the whole bar body in px.
var LIMITS = {
    thickness: { min: 24, max: 128, step: 2, fallback: 34 },
    margin: { min: 0, max: 48, step: 1, fallback: 6 },
    // -1 keeps the style's own radius (square attached strips, 3 px slabs).
    radius: { min: -1, max: 32, step: 1, fallback: -1 },
    // -1 inherits global bar alpha; 0..1 overrides slab opacity.
    opacity: { min: -1, max: 1, step: 0.05, fallback: -1 },
    // -1 inherits VisualTokens.borderWidth; 0..4 overrides stroke width.
    borderWidth: { min: -1, max: 4, step: 1, fallback: -1 },
    // -1 uses automatic density padding; 0..32 / 0..24 overrides edge padding.
    paddingH: { min: -1, max: 32, step: 1, fallback: -1 },
    paddingV: { min: -1, max: 24, step: 1, fallback: -1 },
    revealDelayMs: { min: 0, max: 600, step: 20, fallback: 0 },
    hideDelayMs: { min: 0, max: 1200, step: 20, fallback: 180 },
    revealEdgePx: { min: 2, max: 24, step: 1, fallback: 6 },
    innerWidth: { min: 22, max: 56, step: 2, fallback: 24 },
    // Island inset: least gap between islands and the bar edge, and the
    // inset of the active-workspace highlight inside its track (px at
    // density 1; both scale with the density factor).
    islandInset: { min: 0, max: 12, step: 1, fallback: 4 },
    activeInset: { min: 0, max: 8, step: 1, fallback: 4 },
    // Workspace cells: window glyph size (% of the numeral) and the glyphs
    // shown per cell before the +N overflow mark.
    glyphScale: { min: 60, max: 120, step: 5, fallback: 85 },
    maxWindowIcons: { min: 0, max: 8, step: 1, fallback: 3 },
    contentScale: { min: 0.75, max: 1.5, step: 0.05, fallback: 1 },
    // Item style: icon size, text size, gap between items, text weight.
    iconScale: { min: 0.6, max: 1.5, step: 0.05, fallback: 1 },
    textScale: { min: 0.75, max: 1.5, step: 0.05, fallback: 1 },
    itemSpacing: { min: 0.5, max: 2, step: 0.05, fallback: 1 },
    textWeight: { min: 300, max: 600, step: 50, fallback: 400 },
    densityScale: { min: 0.75, max: 1.5, step: 0.05, fallback: 1 },
    roundingScale: { min: 0.5, max: 2, step: 0.1, fallback: 1 },
    spacingScale: { min: 0.75, max: 1.5, step: 0.05, fallback: 1 },
    paddingScale: { min: 0.75, max: 1.5, step: 0.05, fallback: 1 }
};

function clone(v) {
    return JSON.parse(JSON.stringify(v));
}

function toArray(v) {
    if (!v || typeof v !== "object" || typeof v.length !== "number")
        return [];
    return Array.prototype.slice.call(v);
}

function clamp(name, value) {
    var l = LIMITS[name];
    var n = Number(value);
    if (!isFinite(n))
        return l.fallback;
    if (name === "opacity") {
        if (n < 0)
            return -1;
        n = Math.max(0, Math.min(1, n));
        return Math.round(Math.round(n / l.step) * l.step * 1000) / 1000;
    }
    n = Math.max(l.min, Math.min(l.max, n));
    // Round to the control's step so slider drift never writes 1.0500001.
    return Math.round(Math.round(n / l.step) * l.step * 1000) / 1000;
}

function barIndex(bars, edge) {
    for (var i = 0; i < bars.length; i++)
        if (bars[i] && bars[i].edge === edge)
            return i;
    return -1;
}

// Sets one geometry field of bar `index`. Unknown fields and invalid
// values leave the bars unchanged (copy returned).
function setBarField(bars, index, field, value) {
    var out = clone(toArray(bars));
    if (index < 0 || index >= out.length)
        return out;
    var bar = out[index];
    if (field === "thickness" || field === "margin" || field === "radius"
            || field === "opacity" || field === "borderWidth"
            || field === "paddingH" || field === "paddingV") {
        bar[field] = clamp(field, value);
    } else if (field === "style") {
        if (STYLES.indexOf(value) < 0)
            return out;
        bar.style = value;
        // The reservation follows the style unless the layout pinned it.
        bar.reserve = value === "attached" || value === "inset" || value === "dock";
    } else if (field === "density") {
        if (DENSITIES.indexOf(value) < 0)
            return out;
        bar.density = value;
    } else if (field === "backdrop") {
        if (BACKDROPS.indexOf(value) < 0)
            return out;
        bar.backdrop = value;
    } else if (field === "reserve") {
        bar.reserve = !!value;
    } else if (field === "autoHide") {
        if (AUTO_HIDE_MODES.indexOf(value) < 0)
            return out;
        bar.autoHide = value;
    } else if (field === "showSeparators") {
        bar.showSeparators = !!value;
    } else if (field === "edge") {
        // One bar per edge: moving onto an occupied edge is refused.
        if (EDGES.indexOf(value) < 0 || barIndex(out, value) >= 0)
            return out;
        bar.edge = value;
    }
    return out;
}

// Geometry of the bar on `edge` in a catalogue preset ({bar:{bars:[...]}}),
// or null.
function presetBar(preset, edge) {
    var bars = preset && preset.bar ? toArray(preset.bar.bars) : [];
    var i = barIndex(bars, edge);
    return i < 0 ? null : bars[i];
}

// Resets thickness, margin, radius, style, density, backdrop, reserve,
// autoHide, opacity, borderWidth, showSeparators, and padding of bar `index`
// to the preset's bar on that edge (or the factory fallbacks when none).
function resetBar(bars, index, preset) {
    var out = clone(toArray(bars));
    if (index < 0 || index >= out.length)
        return out;
    var ref = presetBar(preset, out[index].edge);
    var bar = out[index];
    bar.thickness = ref ? clamp("thickness", ref.thickness) : LIMITS.thickness.fallback;
    bar.margin = ref ? clamp("margin", ref.margin) : LIMITS.margin.fallback;
    bar.radius = ref && typeof ref.radius === "number" ? clamp("radius", ref.radius) : LIMITS.radius.fallback;
    if (ref && STYLES.indexOf(ref.style) >= 0) {
        bar.style = ref.style;
        bar.reserve = typeof ref.reserve === "boolean" ? ref.reserve : bar.style !== "floating" && bar.style !== "islands";
    } else {
        bar.reserve = bar.style === "attached" || bar.style === "inset" || bar.style === "dock";
    }
    if (ref && DENSITIES.indexOf(ref.density) >= 0)
        bar.density = ref.density;
    bar.backdrop = ref && BACKDROPS.indexOf(ref.backdrop) >= 0 ? ref.backdrop : "solid";
    bar.autoHide = ref && AUTO_HIDE_MODES.indexOf(ref.autoHide) >= 0 ? ref.autoHide : "inherit";
    bar.opacity = ref && typeof ref.opacity === "number" ? clamp("opacity", ref.opacity) : LIMITS.opacity.fallback;
    bar.borderWidth = ref && typeof ref.borderWidth === "number" ? clamp("borderWidth", ref.borderWidth) : LIMITS.borderWidth.fallback;
    bar.showSeparators = ref && typeof ref.showSeparators === "boolean" ? ref.showSeparators : true;
    bar.paddingH = ref && typeof ref.paddingH === "number" ? clamp("paddingH", ref.paddingH) : LIMITS.paddingH.fallback;
    bar.paddingV = ref && typeof ref.paddingV === "number" ? clamp("paddingV", ref.paddingV) : LIMITS.paddingV.fallback;
    return out;
}

// Global values a preset ships, with fallbacks. Keys match LIMITS.
function presetGlobals(preset) {
    var sizes = preset && preset.bar && preset.bar.sizes ? preset.bar.sizes : {};
    var ws = preset && preset.bar && preset.bar.workspaces ? preset.bar.workspaces : {};
    var ap = preset && preset.appearance ? preset.appearance : {};
    function scale(group) {
        return ap[group] && typeof ap[group].scale === "number" ? ap[group].scale : 1;
    }
    return {
        innerWidth: clamp("innerWidth", sizes.innerWidth),
        islandInset: clamp("islandInset", sizes.islandInset === undefined ? LIMITS.islandInset.fallback : sizes.islandInset),
        activeInset: clamp("activeInset", ws.activeInset === undefined ? LIMITS.activeInset.fallback : ws.activeInset),
        glyphScale: clamp("glyphScale", ws.glyphScale === undefined ? LIMITS.glyphScale.fallback : ws.glyphScale),
        maxWindowIcons: clamp("maxWindowIcons", ws.maxWindowIcons === undefined ? LIMITS.maxWindowIcons.fallback : ws.maxWindowIcons),
        contentScale: clamp("contentScale", sizes.contentScale === undefined ? 1 : sizes.contentScale),
        iconScale: clamp("iconScale", sizes.iconScale === undefined ? 1 : sizes.iconScale),
        textScale: clamp("textScale", sizes.textScale === undefined ? 1 : sizes.textScale),
        itemSpacing: clamp("itemSpacing", sizes.itemSpacing === undefined ? 1 : sizes.itemSpacing),
        textWeight: clamp("textWeight", sizes.textWeight === undefined ? 400 : sizes.textWeight),
        typeface: preset && preset.bar && preset.bar.typeface === "sans" ? "sans" : "mono",
        densityScale: clamp("densityScale", sizes.densityScale === undefined ? 1 : sizes.densityScale),
        roundingScale: clamp("roundingScale", scale("rounding")),
        spacingScale: clamp("spacingScale", scale("spacing")),
        paddingScale: clamp("paddingScale", scale("padding"))
    };
}

// Proportions of the live preview: the bar's cross-axis share of a
// reference screen edge, so the pane can draw it to scale.
function previewRatio(thickness, edge, width, height) {
    var vertical = edge === "left" || edge === "right";
    var across = vertical ? width : height;
    return across > 0 ? Math.min(1, thickness / across) : 0;
}
