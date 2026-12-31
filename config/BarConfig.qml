import Quickshell.Io

JsonObject {
    property bool persistent: true
    property bool showOnHover: true
    // Auto-hide reveal/hide timing (ms) and edge trigger thickness (px).
    property int revealDelayMs: 0
    property int hideDelayMs: 180
    property int revealEdgePx: 6
    // Hide the bar's center section when the monitor's active workspace has 0 open windows.
    property bool hideMiddleOnDesktop: false
    // Cockpit Clear foreground style (signal-visual-language §12.3):
    // "auto" | "outline" | "shadow" | "contrast". High Contrast forces
    // "contrast".
    property string clearStyle: "auto"
    // Cockpit Clear ink knobs: shadow/outline strength (0..1.5), ring width
    // (0..2) and polarity ("auto" | "light" | "dark").
    property ClearInkKnobs clearInk: ClearInkKnobs {}
    // Typeface of values, dates and labels in the bars: "mono" (IBM Plex
    // Mono, the Signal data face) or "sans" (IBM Plex Sans, plain case, no
    // tracking). Clear layouts ship "sans".
    property string typeface: "mono"
    // Launcher mark in the bar: "hornero" (symbolic mark, signal amber) or
    // "distro" (the base distribution logo, in ink).
    property string mark: "hornero"
    property int dragThreshold: 20
    // Optional per-screen bar-set overrides: [{ screen: "MONITOR-NAME", bars: [...] }]
    property list<var> perScreen: []

    // Every bar is explicit, edge-unique, and grouped into start/center/end.
    // Factory default is the Hornero Left layout (presets/hornero-left.json):
    // single left attached rail. Cockpit and other layouts remain available as presets.
    property list<var> bars: [{
        edge: "left", style: "attached", reserve: true, margin: 6,
        thickness: 60, density: "values", backdrop: "solid",
        groups: {
            start: [{id: "logo", enabled: true}, {id: "workspaces", enabled: true}],
            center: [{id: "activeWindow", enabled: true}],
            end: [{id: "clock", enabled: true}, {id: "statusIcons", enabled: true}, {id: "tray", enabled: true}, {id: "extensions", enabled: true}, {id: "power", enabled: true}]
        }
    }]

    readonly property var barEdges: ["top", "bottom", "left", "right"]
    readonly property var barStyles: ["attached", "inset", "floating", "islands", "dock"]
    // What a bar paints behind its components: "solid" (slab or frame strip)
    // or "clear" (no slab and no scrim: components sit directly on the
    // wallpaper with adaptive per-region ink). Geometry and reservation are unaffected.
    readonly property var barBackdrops: ["solid", "clear"]
    readonly property var barAutoHideModes: ["inherit", "never", "always", "dodge-active", "dodge-windows"]

    // QML list<var> values are not JS Arrays; copy them first.
    function toArray(v: var): var {
        if (!v || typeof v !== "object" || typeof v.length !== "number")
            return [];
        return Array.from(v);
    }

    function normalizeEntries(list: var): var {
        const out = [];
        for (const e of toArray(list)) {
            const entry = typeof e === "string" ? {id: e, enabled: true} : e;
            if (!entry || typeof entry.id !== "string" || entry.id === "")
                continue;
            out.push({id: entry.id, enabled: entry.enabled !== false, options: entry.options ?? {}});
        }
        return out;
    }

    function normalizeBar(b: var): var {
        if (!b || !barEdges.includes(b.edge))
            return null;
        const style = barStyles.includes(b.style) ? b.style : "attached";
        const g = b.groups ?? {};
        return {
            edge: b.edge,
            style: style,
            reserve: typeof b.reserve === "boolean" ? b.reserve : styleReserves(style),
            margin: typeof b.margin === "number" ? Math.max(0, Math.min(b.margin, 256)) : 6,
            thickness: typeof b.thickness === "number" ? Math.max(24, Math.min(b.thickness, 256)) : sizes.innerWidth,
            // Slab corner radius in px; -1 keeps the style's own radius.
            radius: typeof b.radius === "number" && b.radius >= 0 ? Math.max(0, Math.min(b.radius, 32)) : -1,
            density: b.density === "glyphs" ? "glyphs" : "values",
            backdrop: barBackdrops.includes(b.backdrop) ? b.backdrop : "solid",
            autoHide: barAutoHideModes.includes(b.autoHide) ? b.autoHide : "inherit",
            // -1 inherits global bar alpha; 0..1 sets explicit slab alpha.
            opacity: typeof b.opacity === "number" && b.opacity >= 0 ? Math.max(0, Math.min(b.opacity, 1)) : -1,
            // -1 inherits VisualTokens.borderWidth; 0..4 overrides border thickness.
            borderWidth: typeof b.borderWidth === "number" && b.borderWidth >= 0 ? Math.max(0, Math.min(Math.round(b.borderWidth), 4)) : -1,
            showSeparators: typeof b.showSeparators === "boolean" ? b.showSeparators : true,
            // -1 uses automatic density padding; 0..32 / 0..24 overrides edge padding.
            paddingH: typeof b.paddingH === "number" && b.paddingH >= 0 ? Math.max(0, Math.min(Math.round(b.paddingH), 32)) : -1,
            paddingV: typeof b.paddingV === "number" && b.paddingV >= 0 ? Math.max(0, Math.min(Math.round(b.paddingV), 24)) : -1,
            groups: {
                start: normalizeEntries(g.start),
                center: normalizeEntries(g.center),
                end: normalizeEntries(g.end)
            }
        };
    }

    // Resolve per-screen bars before the global set; first valid bar per edge wins.
    function barsFor(screenName: string): var {
        const o = getOverride(screenName);
        const src = (o && toArray(o.bars).length > 0) ? toArray(o.bars) : toArray(bars);
        const out = [];
        const seen = [];
        for (const b of src) {
            const n = normalizeBar(b);
            if (!n || seen.includes(n.edge))
                continue;
            seen.push(n.edge);
            out.push(n);
        }
        return out;
    }

    // Default reservation per style (docs/LAYOUTS.md): strips (attached,
    // inset) and the dock reserve space; content pills (floating, islands)
    // overlay clients unless a spec opts in with explicit reserve: true.
    // Single source of truth for every default site below.
    function styleReserves(s: string): bool {
        return s === "attached" || s === "inset" || s === "dock";
    }

    // perScreen is a QML list<var>: Array.isArray() is false for it, which
    // silently disabled every per-screen override before.
    function getOverride(screenName: string): var {
        for (const o of toArray(perScreen))
            if (o && o.screen === screenName)
                return o;
        return null;
    }


    // Primary (first) bar of the resolved set, for consumers that only
    // need one anchor edge (desktop clock, visualiser).
    function positionFor(screenName: string): string {
        const resolved = barsFor(screenName);
        return resolved.length > 0 ? resolved[0].edge : "left";
    }

    function styleFor(screenName: string): string {
        const resolved = barsFor(screenName);
        return resolved.length > 0 ? resolved[0].style : "attached";
    }

    function isVerticalFor(screenName: string): bool {
        const p = positionFor(screenName);
        return p === "left" || p === "right";
    }

    function isFloatingFor(screenName: string): bool {
        return styleFor(screenName) !== "attached";
    }

    function reservesSpaceFor(screenName: string): bool {
        return styleReserves(styleFor(screenName));
    }

    property ScrollActions scrollActions: ScrollActions {}
    property Popouts popouts: Popouts {}
    property Workspaces workspaces: Workspaces {}
    property ActiveWindow activeWindow: ActiveWindow {}
    property Tray tray: Tray {}
    property Extensions extensions: Extensions {}
    property Status status: Status {}
    property Clock clock: Clock {}
    property Sizes sizes: Sizes {}
    property list<string> excludedScreens: []


    component ScrollActions: JsonObject {
        property bool workspaces: true
        property bool volume: true
        property bool brightness: true
    }

    component Popouts: JsonObject {
        property bool activeWindow: true
        property bool tray: true
        property bool statusIcons: true
    }

    component Workspaces: JsonObject {
        // Active-indicator face: "cozy" (default warm ceramic pill matching the
        // Cozy personality), "plate", "morph", "trace", "cockpit", "minimal",
        // or "pixel". Unknown values read as "plate" in Workspaces.qml.
        property string face: "cozy"
        property int shown: 5
        // Window glyphs per cell before the +N overflow mark (0..8).
        property int maxWindowIcons: 4
        // Window glyph size as a percentage of the numeral size (60..120):
        // the default keeps glyphs at numeral x-height scale.
        property int glyphScale: 85
        property bool activeIndicator: true
        property bool occupiedBg: true
        property bool showWindows: true
        property bool showWindowsOnSpecialWorkspaces: showWindows
        // "Needle travel": the active plate's leading edge moves first and
        // the trailing edge follows `trailRatio` times slower, so the plate
        // stretches across the cells it passes, then lands as one cell.
        // Only at motion levels full/standard; instant under reduced motion.
        property bool activeTrail: true
        // Trailing-edge duration over the leading edge's (1.0..2.5).
        property real trailRatio: 1.6
        // Show empty workspaces; off hides empty cells (not the active one).
        property bool showUnoccupied: true
        // Show only the currently active workspace cell.
        property bool activeOnly: false
        // Broken-dimension-line mark where shown numbers skip (1, 2, 5).
        property bool gapBreaks: true
        // Inset of the active-workspace highlight inside its track, px at
        // density 1 (0..8). Cockpit Clear ships 0: its underline is flush.
        property int activeInset: 4
        property bool perMonitorWorkspaces: true
        // Empty labels let Workspace.qml display the actual workspace name/ID.
        // State remains visible through its active indicator and occupied background.
        property string label: ""
        property string occupiedLabel: ""
        property string activeLabel: ""
        property string capitalisation: "preserve" // upper, lower, or preserve - relevant only if label is empty
        property list<var> specialWorkspaceIcons: []
    }

    component ActiveWindow: JsonObject {
        property bool compact: false
        property bool inverted: false
        // 0 = unlimited (uses available bar space), or 120..800 px cap.
        property int maxWidth: 0
        property bool showIcon: true
    }

    component Tray: JsonObject {
        property bool background: false
        property bool recolour: true
        property bool compact: false
        // 0 = auto (Density.iconPx), or 12..36 px override.
        property int iconSize: 0
        property list<var> iconSubs: []
        property list<string> hiddenIcons: []
    }

    // Extensions island (shell#441): the same settings as the tray island —
    // background, recolour, compact, iconSubs, hiddenIcons — with the same
    // defaults, so both islands read and behave identically.
    component Extensions: JsonObject {
        property bool background: false
        property bool recolour: true
        property bool compact: false
        // 0 = auto (Density.iconPx), or 12..36 px override (mirrors Tray).
        property int iconSize: 0
        property list<var> iconSubs: []
        property list<string> hiddenIcons: []
        // Widest a single extension indicator may be (logical px, along the
        // bar); longer labels elide (shell#531).
        property int itemMaxWidth: 160
        // Share of the bar's main axis (%) the Quick actions, clock and
        // status islands may spend on extension indicators before the rest
        // move to the Extensions island, and the share the Extensions island
        // itself may take before it collapses behind its chevron.
        property int sectionBudget: 18
        property int islandBudget: 40
    }

    component Status: JsonObject {
        // Hornero Left factory set: audio, microphone, network, bluetooth and
        // battery all shown in the statusIcons cluster.
        property bool showAudio: true
        property bool showMicrophone: true
        property bool showKbLayout: false
        property bool showNetwork: true
        property bool showWifi: true
        property bool showBluetooth: true
        property bool showBattery: true
        property bool showLockStatus: true
    }

    component Clock: JsonObject {
        property bool showIcon: true
        property bool showDate: false
        property bool showSeconds: false
        property string dateFormat: "ddd d MMM"
        property bool background: false
    }

    component ClearInkKnobs: JsonObject {
        property real strength: 1
        property real outline: 1
        property string polarity: "auto"
    }

    component Sizes: JsonObject {
        property int innerWidth: 44
        // Island inset: least gap (px at density 1, 0..12) between islands
        // (workspace track, tray, status chips) and the bar's cross-axis
        // edges. Cell size stays the upper bound; the inset only shrinks
        // cells on thin bars. Cockpit Clear ships 0 (no island is drawn).
        property int islandInset: 6
        // Density (services/Density.qml): follow the screen's logical height,
        // times a user multiplier (0.75..1.5).
        property bool autoDensity: true
        property real densityScale: 1
        // Icon and label size multiplier (0.75..1.5): chunky rails raise it.
        property real contentScale: 1.25
        // Item style (all multipliers of the density-derived values): icon
        // size, text size, gap between items/segments, and the text weight
        // (300..600) of values, dates and labels.
        property real iconScale: 1
        property real textScale: 1
        property real itemSpacing: 1
        property int textWeight: 400
        property int windowPreviewSize: 400
        property int trayMenuWidth: 300
        property int batteryWidth: 250
        property int networkWidth: 320
        property int kbLayoutWidth: 320
        property real popoutScale: 1.0
    }
}
