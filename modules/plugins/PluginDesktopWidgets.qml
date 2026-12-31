pragma ComponentBehavior: Bound

import "canvasguides.js" as CanvasGuides
import qs.components
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Shapes

// Desktop widget host (PluginKit 3/8, RFC 0001 §5b): renders every enabled
// extension with an enabled desktop surface on this screen's desktop
// layer, each in its own DesktopWidgetFrame (own Loader, own geometry).
//
// Desktop Studio Canvas (Wave 3):
// - 30-step Undo/Redo stack (`Ctrl+Z` / `Ctrl+Shift+Z` / `Ctrl+Y`) covering
//   widgets, styles, built-in Clock & Visualiser, presets, and bulk ops
// - Smart size-preserving `autoArrange()` packing around reserved zones
// - Configurable grid overlay (`dots` / `lines`), safe-area perimeter guides,
//   and hatched reserved keep-out zones while editing
// - Multi-select (`Shift+Click` & drag marquee) + align/distribute/match-size
// - Per-screen named layout presets
Item {
    id: root

    required property string screenName
    // Zones to keep clear, in this item's coordinates (the desktop clock & mascot).
    property var reserved: []

    property bool drawerOpen: false
    property var activeGuides: []
    property var landingGhost: null
    property var selectedIds: []
    property string recentlyAddedKey: ""

    readonly property int maxUndoSteps: 30
    property var _undoStack: []
    property var _redoStack: []
    readonly property bool canUndo: root._undoStack.length > 0
    readonly property bool canRedo: root._redoStack.length > 0
    // Backwards-compatible alias for tests inspecting last snapshot.
    readonly property var _undoSnapshot: root._undoStack.length > 0 ? root._undoStack[root._undoStack.length - 1] : null

    // Marquee rubberband state during Edit Mode.
    property bool _marqueeActive: false
    property real _marqueeStartX: 0
    property real _marqueeStartY: 0
    property real _marqueeCurX: 0
    property real _marqueeCurY: 0
    readonly property real _marqueeX: Math.min(_marqueeStartX, _marqueeCurX)
    readonly property real _marqueeY: Math.min(_marqueeStartY, _marqueeCurY)
    readonly property real _marqueeW: Math.abs(_marqueeCurX - _marqueeStartX)
    readonly property real _marqueeH: Math.abs(_marqueeCurY - _marqueeStartY)

    readonly property bool userSet: Experience.desktopWidgets === "user" && Experience.desktopWidgetsVisible
    readonly property bool deckWanted: Experience.instruments && Experience.desktopWidgetsVisible
    StableList {
        id: userStable

        source: root.userSet ? Plugins.desktopPlugins().filter(e => !e.pinnedScreen || e.pinnedScreen === root.screenName) : []
    }

    Timer {
        id: spawnPulseClearTimer

        interval: 900
        repeat: false
        onTriggered: root.recentlyAddedKey = ""
    }

    Connections {
        target: Plugins
        function onDesktopEditingChanged(): void {
            if (!Plugins.desktopEditing) {
                root.drawerOpen = false;
                root.activeGuides = [];
                root.landingGhost = null;
                root.selectedIds = [];
                root._marqueeActive = false;
            }
        }
        function onDesktopDrawerRequestedChanged(): void {
            if (Plugins.desktopDrawerRequested) {
                root.drawerOpen = true;
                Plugins.clearAddWidgetDrawerRequest();
            }
        }
    }

    readonly property var userComposition: {
        const items = [];
        const saved = ({});
        const slots = Config.plugins.desktopWidgetSlots;
        const perScreen = slots && typeof slots === "object" ? slots[root.screenName || "default"] : null;
        let priority = 0;
        for (const entry of userStable.list) {
            const hint = entry.desktopHint ?? Plugins.surfaceFor(entry, "desktop") ?? ({});
            const explicit = perScreen && typeof perScreen === "object" ? perScreen[entry.instanceKey] : undefined;
            const slot = Config.plugins.allowedDesktopSlots.includes(explicit) ? explicit : (Config.plugins.allowedDesktopSlots.includes(hint.anchor) ? hint.anchor : "bottom-right");
            const minWidth = hint.minWidth ?? 160;
            const minHeight = hint.minHeight ?? 96;
            const style = Config.plugins.desktopWidgetStyle(entry.instanceKey);
            const variants = Array.isArray(entry.variants) ? entry.variants : [];
            const activeVariant = style.variant ? variants.find(v => v && v.id === style.variant) : null;
            items.push({
                id: entry.instanceKey,
                priority: priority++,
                side: slot.endsWith("left") ? "left" : "right",
                edge: slot.startsWith("bottom") ? "bottom" : "top",
                minWidth: minWidth,
                minHeight: minHeight,
                width: Math.max(minWidth, activeVariant?.width ?? hint.width ?? 320),
                height: Math.max(minHeight, activeVariant?.height ?? hint.height ?? 300)
            });
            const geometry = Config.plugins.desktopWidgetGeometry(entry.instanceKey, root.screenName);
            if (geometry)
                saved[entry.instanceKey] = geometry;
        }
        return Experience.deckCompose({
            area: {
                width: root.width,
                height: root.height
            },
            items: items,
            hidden: [],
            reserved: root.reserved,
            saved: saved
        });
    }
    readonly property var userPlacements: {
        const byId = ({});
        for (const placement of root.userComposition.placements)
            byId[placement.id] = placement;
        return byId;
    }
    readonly property var widgets: root.userSet ? userStable.list.filter(e => root.userPlacements[e.instanceKey] !== undefined) : []
    readonly property var noRoomIds: root.userComposition.dropped.map(d => d.id)
    onNoRoomIdsChanged: Plugins.desktopNoRoom = root.userSet ? root.noRoomIds : []

    property var measuredNeed: ({})

    function noteNeed(id: string, need: real): void {
        if (need <= (root.measuredNeed[id] ?? 0))
            return;
        const next = Object.assign({}, root.measuredNeed);
        next[id] = need;
        root.measuredNeed = next;
    }

    readonly property var deckEntries: root.deckWanted ? Plugins.deckPlugins() : []
    readonly property var deckComposition: {
        const hints = ({});
        const have = ({});
        for (const entry of root.deckEntries) {
            hints[entry.id] = Plugins.surfaceFor(entry, "desktop") ?? ({});
            have[entry.id] = true;
        }
        return Experience.deckCompose({
            area: {
                width: root.width,
                height: root.height
            },
            items: Experience.deckItems(hints, root.measuredNeed).filter(i => have[i.id]),
            hidden: Experience.deckHidden,
            reserved: root.reserved,
            saved: Experience.deckSaved(root.screenName)
        });
    }
    readonly property string deckKey: JSON.stringify(root.deckComposition.placements)
    property var _deckLast: []
    onDeckKeyChanged: if (root.deckWanted)
        root._deckLast = root.deckComposition.placements
    onDeckWantedChanged: if (root.deckWanted)
        root._deckLast = root.deckComposition.placements
    readonly property var deckModel: root.deckWanted || deckLayer.opacity > 0 ? root._deckLast : []

    readonly property var deckStatus: Experience.deckStatus(root.deckComposition, Plugins.deckAvailability(), Experience.deckHidden)
    readonly property bool hasContent: root.widgets.length > 0 || root.deckModel.length > 0
    readonly property var screenPresetNames: {
        const _presets = Config.plugins.desktopLayoutPresets;
        return Config.plugins.desktopLayoutPresetNames(root.screenName);
    }

    function peerRectsFor(excludeId: string, isDeck: bool): var {
        const list = isDeck ? root.deckComposition.placements : root.userComposition.placements;
        const out = [];
        for (const p of list) {
            if (p.id === excludeId)
                continue;
            out.push({
                id: p.id,
                x: p.x,
                y: p.y,
                width: p.width,
                height: p.height
            });
        }
        return out;
    }

    function _cloneJson(value: var, fallback: var): var {
        try {
            const parsed = JSON.parse(JSON.stringify(value));
            return parsed !== undefined && parsed !== null ? parsed : fallback;
        } catch (e) {
            return fallback;
        }
    }

    function _snapshotClock(): var {
        const c = Config.background.desktopClock;
        return {
            enabled: c.enabled,
            scale: c.scale,
            position: c.position,
            fx: c.fx,
            fy: c.fy,
            invertColors: c.invertColors,
            timeFormat: c.timeFormat,
            showSeconds: c.showSeconds,
            showDate: c.showDate,
            layout: c.layout,
            align: c.align,
            fontWeight: c.fontWeight,
            surface: c.surface,
            cornerRadius: c.cornerRadius,
            customColor: c.customColor,
            background: {
                enabled: c.background.enabled,
                opacity: c.background.opacity,
                blur: c.background.blur
            },
            shadow: {
                enabled: c.shadow.enabled,
                opacity: c.shadow.opacity,
                blur: c.shadow.blur
            }
        };
    }

    function _restoreClock(snap: var): void {
        if (!snap || typeof snap !== "object")
            return;
        const c = Config.background.desktopClock;
        if (typeof snap.enabled === "boolean")
            c.enabled = snap.enabled;
        if (typeof snap.scale === "number" && isFinite(snap.scale))
            c.scale = snap.scale;
        if (typeof snap.position === "string")
            c.position = snap.position;
        if (typeof snap.fx === "number" && isFinite(snap.fx))
            c.fx = snap.fx;
        if (typeof snap.fy === "number" && isFinite(snap.fy))
            c.fy = snap.fy;
        if (typeof snap.invertColors === "boolean")
            c.invertColors = snap.invertColors;
        if (typeof snap.timeFormat === "string")
            c.timeFormat = snap.timeFormat;
        if (typeof snap.showSeconds === "boolean")
            c.showSeconds = snap.showSeconds;
        if (typeof snap.showDate === "boolean")
            c.showDate = snap.showDate;
        if (typeof snap.layout === "string")
            c.layout = snap.layout;
        if (typeof snap.align === "string")
            c.align = snap.align;
        if (typeof snap.fontWeight === "number" && isFinite(snap.fontWeight))
            c.fontWeight = Math.round(snap.fontWeight);
        if (typeof snap.surface === "string")
            c.surface = snap.surface;
        if (typeof snap.cornerRadius === "number" && isFinite(snap.cornerRadius))
            c.cornerRadius = Math.round(snap.cornerRadius);
        if (typeof snap.customColor === "string")
            c.customColor = snap.customColor;
        if (snap.background && typeof snap.background === "object") {
            if (typeof snap.background.enabled === "boolean")
                c.background.enabled = snap.background.enabled;
            if (typeof snap.background.opacity === "number" && isFinite(snap.background.opacity))
                c.background.opacity = snap.background.opacity;
            if (typeof snap.background.blur === "boolean")
                c.background.blur = snap.background.blur;
        }
        if (snap.shadow && typeof snap.shadow === "object") {
            if (typeof snap.shadow.enabled === "boolean")
                c.shadow.enabled = snap.shadow.enabled;
            if (typeof snap.shadow.opacity === "number" && isFinite(snap.shadow.opacity))
                c.shadow.opacity = snap.shadow.opacity;
            if (typeof snap.shadow.blur === "number" && isFinite(snap.shadow.blur))
                c.shadow.blur = snap.shadow.blur;
        }
    }

    function _snapshotVisualiser(): var {
        const v = Config.background.visualiser;
        return {
            enabled: v.enabled,
            autoHide: v.autoHide,
            blur: v.blur,
            rounding: v.rounding,
            spacing: v.spacing,
            layoutMode: v.layoutMode,
            fx: v.fx,
            fy: v.fy,
            width: v.width,
            height: v.height,
            bands: v.bands,
            style: v.style,
            direction: v.direction,
            peakHold: v.peakHold,
            colorRole: v.colorRole,
            customColor: v.customColor,
            opacity: v.opacity
        };
    }

    function _restoreVisualiser(snap: var): void {
        if (!snap || typeof snap !== "object")
            return;
        const v = Config.background.visualiser;
        if (typeof snap.enabled === "boolean")
            v.enabled = snap.enabled;
        if (typeof snap.autoHide === "boolean")
            v.autoHide = snap.autoHide;
        if (typeof snap.blur === "boolean")
            v.blur = snap.blur;
        if (typeof snap.rounding === "number" && isFinite(snap.rounding))
            v.rounding = snap.rounding;
        if (typeof snap.spacing === "number" && isFinite(snap.spacing))
            v.spacing = snap.spacing;
        if (typeof snap.layoutMode === "string")
            v.layoutMode = snap.layoutMode;
        if (typeof snap.fx === "number" && isFinite(snap.fx))
            v.fx = snap.fx;
        if (typeof snap.fy === "number" && isFinite(snap.fy))
            v.fy = snap.fy;
        if (typeof snap.width === "number" && isFinite(snap.width))
            v.width = Math.round(snap.width);
        if (typeof snap.height === "number" && isFinite(snap.height))
            v.height = Math.round(snap.height);
        if (typeof snap.bands === "number" && isFinite(snap.bands))
            v.bands = Math.round(snap.bands);
        if (typeof snap.style === "string")
            v.style = snap.style;
        if (typeof snap.direction === "string")
            v.direction = snap.direction;
        if (typeof snap.peakHold === "boolean")
            v.peakHold = snap.peakHold;
        if (typeof snap.colorRole === "string")
            v.colorRole = snap.colorRole;
        if (typeof snap.customColor === "string")
            v.customColor = snap.customColor;
        if (typeof snap.opacity === "number" && isFinite(snap.opacity))
            v.opacity = snap.opacity;
    }

    function captureStateSnapshot(): var {
        const screenId = root.screenName || "default";
        const allGeo = root._cloneJson(Config.plugins.desktopWidgets, ({}));
        const screenGeo = allGeo[screenId] && typeof allGeo[screenId] === "object" ? allGeo[screenId] : ({});
        const allSlots = root._cloneJson(Config.plugins.desktopWidgetSlots, ({}));
        const screenSlots = allSlots[screenId] && typeof allSlots[screenId] === "object" ? allSlots[screenId] : ({});
        return {
            kind: root.deckWanted ? "deck" : "user",
            mode: Experience.mode,
            screen: screenId,
            deckSaved: root.deckWanted ? root._cloneJson(Experience.deckSaved(root.screenName), ({})) : ({}),
            widgets: screenGeo,
            slots: screenSlots,
            styles: root._cloneJson(Config.plugins.desktopWidgetStyles, ({})),
            enabled: root._cloneJson(Config.plugins.desktopWidgetEnabled, ({})),
            instances: root._cloneJson(Config.plugins.instances, ({})),
            clock: root._snapshotClock(),
            visualiser: root._snapshotVisualiser()
        };
    }

    function _applyStateSnapshot(snap: var, restoreInstances: bool): void {
        if (!snap || typeof snap !== "object")
            return;
        const screenId = snap.screen || root.screenName || "default";
        if (snap.kind === "deck") {
            Experience.resetDeck(snap.mode || Experience.mode, screenId);
            const saved = snap.deckSaved && typeof snap.deckSaved === "object" ? snap.deckSaved : ({});
            for (const pid of Object.keys(saved))
                Experience.setDeckGeometry(screenId, pid, saved[pid]);
        } else {
            const nextWidgets = root._cloneJson(Config.plugins.desktopWidgets, ({}));
            nextWidgets[screenId] = root._cloneJson(snap.widgets, ({}));
            Config.plugins.desktopWidgets = nextWidgets;
            if (snap.slots && typeof snap.slots === "object") {
                const nextSlots = root._cloneJson(Config.plugins.desktopWidgetSlots, ({}));
                nextSlots[screenId] = root._cloneJson(snap.slots, ({}));
                Config.plugins.desktopWidgetSlots = nextSlots;
            }
            if (snap.styles && typeof snap.styles === "object")
                Config.plugins.desktopWidgetStyles = root._cloneJson(snap.styles, ({}));
            if (snap.enabled && typeof snap.enabled === "object")
                Config.plugins.desktopWidgetEnabled = root._cloneJson(snap.enabled, ({}));
            if (restoreInstances && snap.instances && typeof snap.instances === "object")
                Config.plugins.instances = root._cloneJson(snap.instances, ({}));
        }
        root._restoreClock(snap.clock);
        root._restoreVisualiser(snap.visualiser);
        Config.save();
    }

    function pushUndoSnapshot(): void {
        const snap = root.captureStateSnapshot();
        const next = root._undoStack.slice(-(root.maxUndoSteps - 1));
        next.push(snap);
        root._undoStack = next;
        root._redoStack = [];
    }

    function _captureUndoSnapshot(): void {
        root.pushUndoSnapshot();
    }

    function undo(): bool {
        if (root._undoStack.length === 0)
            return false;
        const current = root.captureStateSnapshot();
        const nextRedo = root._redoStack.slice(-(root.maxUndoSteps - 1));
        nextRedo.push(current);
        root._redoStack = nextRedo;

        const nextUndo = root._undoStack.slice();
        const snap = nextUndo.pop();
        root._undoStack = nextUndo;
        root._applyStateSnapshot(snap, true);
        return true;
    }

    function redo(): bool {
        if (root._redoStack.length === 0)
            return false;
        const current = root.captureStateSnapshot();
        const nextUndo = root._undoStack.slice(-(root.maxUndoSteps - 1));
        nextUndo.push(current);
        root._undoStack = nextUndo;

        const nextRedo = root._redoStack.slice();
        const snap = nextRedo.pop();
        root._redoStack = nextRedo;
        root._applyStateSnapshot(snap, true);
        return true;
    }

    function undoLastLayoutChange(): void {
        root.undo();
    }

    function _persistRect(id: string, x: real, y: real, w: real, h: real, isDeck: bool): void {
        const cw = Math.max(80, Math.min(root.width, Math.round(w)));
        const ch = Math.max(80, Math.min(root.height, Math.round(h)));
        const cx = Math.max(0, Math.min(Math.max(0, root.width - cw), Math.round(x)));
        const cy = Math.max(0, Math.min(Math.max(0, root.height - ch), Math.round(y)));
        const freeW = Math.max(1, root.width - cw);
        const freeH = Math.max(1, root.height - ch);
        const geometry = {
            fx: root.width - cw <= 0 ? 0 : cx / freeW,
            fy: root.height - ch <= 0 ? 0 : cy / freeH,
            width: cw,
            height: ch
        };
        if (isDeck)
            Experience.setDeckGeometry(root.screenName, id, geometry);
        else
            Config.plugins.setDesktopWidgetGeometry(id, root.screenName, geometry, true);
    }

    function resetLayout(): void {
        root.pushUndoSnapshot();
        if (root.deckWanted) {
            Experience.resetDeck(Experience.mode, root.screenName);
            return;
        }
        for (const widget of root.widgets)
            Config.plugins.resetDesktopWidgetGeometry(widget.instanceKey, root.screenName);
    }

    // Smart size-preserving auto-arrange: reflows all active widgets into
    // non-overlapping slots around reserved zones while keeping each widget's
    // custom width and height intact.
    function autoArrange(): void {
        const list = root.deckWanted ? root.deckComposition.placements : root.userComposition.placements;
        if (!Array.isArray(list) || list.length === 0)
            return;
        root.pushUndoSnapshot();
        const items = list.map(p => ({
            id: p.id,
            x: p.x,
            y: p.y,
            width: p.width,
            height: p.height
        }));
        const packed = CanvasGuides.packRects(items, {
            width: root.width,
            height: root.height
        }, root.reserved, CanvasGuides.STANDARD_GAP, Config.plugins.desktopSafeMargin, Config.plugins.desktopGridSize);
        for (const r of packed)
            root._persistRect(r.id, r.x, r.y, r.width, r.height, root.deckWanted);
    }

    // Per-screen named layout presets.
    function saveLayoutPreset(name: string): bool {
        const snap = root.captureStateSnapshot();
        return Config.plugins.saveDesktopLayoutPreset(root.screenName, name, {
            widgets: snap.widgets,
            styles: snap.styles,
            enabled: snap.enabled,
            clock: snap.clock,
            visualiser: snap.visualiser
        });
    }

    function applyLayoutPreset(name: string): bool {
        const preset = Config.plugins.desktopLayoutPreset(root.screenName, name);
        if (!preset)
            return false;
        root.pushUndoSnapshot();
        root._applyStateSnapshot({
            kind: "user",
            screen: root.screenName || "default",
            widgets: preset.widgets || ({}),
            styles: preset.styles || ({}),
            enabled: preset.enabled || ({}),
            clock: preset.clock || null,
            visualiser: preset.visualiser || null
        }, false);
        return true;
    }

    function deleteLayoutPreset(name: string): bool {
        return Config.plugins.deleteDesktopLayoutPreset(root.screenName, name);
    }

    // Multi-select helpers.
    function toggleSelect(id: string): void {
        if (!id)
            return;
        const idx = root.selectedIds.indexOf(id);
        if (idx >= 0)
            root.selectedIds = root.selectedIds.filter(k => k !== id);
        else
            root.selectedIds = root.selectedIds.concat([id]);
    }

    function clearSelection(): void {
        if (root.selectedIds.length > 0)
            root.selectedIds = [];
    }

    function _selectedRects(): var {
        const list = root.deckWanted ? root.deckComposition.placements : root.userComposition.placements;
        const out = [];
        for (const id of root.selectedIds) {
            const p = list.find(item => item.id === id);
            if (p)
                out.push({
                    id: p.id,
                    x: p.x,
                    y: p.y,
                    width: p.width,
                    height: p.height
                });
        }
        return out;
    }

    function alignSelected(edge: string): void {
        const rects = root._selectedRects();
        if (rects.length < 2)
            return;
        root.pushUndoSnapshot();
        const aligned = CanvasGuides.alignRects(rects, edge);
        for (const r of aligned)
            root._persistRect(r.id, r.x, r.y, r.width, r.height, root.deckWanted);
    }

    function distributeSelected(axis: string): void {
        const rects = root._selectedRects();
        if (rects.length < 3)
            return;
        root.pushUndoSnapshot();
        const distributed = CanvasGuides.distributeRects(rects, axis);
        for (const r of distributed)
            root._persistRect(r.id, r.x, r.y, r.width, r.height, root.deckWanted);
    }

    function matchSelectedSize(dim: string): void {
        const rects = root._selectedRects();
        if (rects.length < 2)
            return;
        root.pushUndoSnapshot();
        const matched = CanvasGuides.matchSize(rects, dim);
        for (const r of matched)
            root._persistRect(r.id, r.x, r.y, r.width, r.height, root.deckWanted);
    }

    function noteWidgetAdded(widgetKey: string): void {
        root.recentlyAddedKey = widgetKey;
        spawnPulseClearTimer.restart();
    }

    function handleDuplicate(entry: var): void {
        if (!entry)
            return;
        root.pushUndoSnapshot();
        const widgetKey = entry.widgetKey ?? entry.id;
        const count = Config.plugins.instancesOf(widgetKey).length + 2;
        const label = `${entry.widgetTitle || entry.name || entry.id} #${count}`;
        const newId = Config.plugins.addInstance(widgetKey, label, entry.instanceKey ?? widgetKey);
        if (newId !== "") {
            const newKey = Config.plugins.instanceKey(widgetKey, newId);
            if (root.screenName !== "") {
                Config.plugins.setDesktopWidgetStyle(newKey, {
                    screen: root.screenName
                });
            }
            root.noteWidgetAdded(newKey);
        }
    }

    function handleRemove(entry: var): void {
        if (!entry)
            return;
        root.pushUndoSnapshot();
        if (entry.deck) {
            Experience.setDeckHidden(Experience.mode, entry.id, true);
            return;
        }
        const widgetKey = entry.widgetKey ?? entry.id;
        if (entry.instanceId && entry.instanceId !== "")
            Config.plugins.removeInstance(widgetKey, entry.instanceId);
        else
            Config.plugins.setDesktopWidgetEnabled(widgetKey, false);
        root.selectedIds = root.selectedIds.filter(id => id !== (entry.instanceKey ?? widgetKey));
    }

    Keys.onPressed: event => {
        if (!Plugins.desktopEditing)
            return;
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl && event.key === Qt.Key_Z) {
            if (shift)
                root.redo();
            else
                root.undo();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_Y) {
            root.redo();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape) {
            if (root.drawerOpen)
                root.drawerOpen = false;
            else if (root.selectedIds.length > 0)
                root.clearSelection();
            else
                Plugins.setDesktopEditing(false);
            event.accepted = true;
        }
    }

    // Visual grid overlay (dots or lines) — lazy loaded only when Edit Mode + Show Grid are active.
    Loader {
        id: gridOverlayLoader

        active: Plugins.desktopEditing && Config.plugins.desktopShowGrid && root.width > 0 && root.height > 0
        anchors.fill: parent
        z: 2

        sourceComponent: Canvas {
            id: gridCanvas

            readonly property int step: Math.max(4, Config.plugins.desktopGridSize)
            readonly property string style: Config.plugins.desktopGridStyle
            readonly property color inkColor: Signal.palette.ink

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onStepChanged: requestPaint()
            onStyleChanged: requestPaint()
            onInkColorChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const s = gridCanvas.step;
                if (gridCanvas.style === "lines") {
                    ctx.lineWidth = 1;
                    let col = 0;
                    for (let x = 0; x <= width; x += s, col++) {
                        ctx.strokeStyle = Qt.alpha(gridCanvas.inkColor, col % 4 === 0 ? 0.16 : 0.08);
                        ctx.beginPath();
                        ctx.moveTo(x + 0.5, 0);
                        ctx.lineTo(x + 0.5, height);
                        ctx.stroke();
                    }
                    let row = 0;
                    for (let y = 0; y <= height; y += s, row++) {
                        ctx.strokeStyle = Qt.alpha(gridCanvas.inkColor, row % 4 === 0 ? 0.16 : 0.08);
                        ctx.beginPath();
                        ctx.moveTo(0, y + 0.5);
                        ctx.lineTo(width, y + 0.5);
                        ctx.stroke();
                    }
                } else {
                    ctx.fillStyle = Qt.alpha(gridCanvas.inkColor, 0.22);
                    for (let y = 0; y <= height; y += s) {
                        for (let x = 0; x <= width; x += s)
                            ctx.fillRect(x, y, 1.5, 1.5);
                    }
                }
            }
        }
    }

    // Safe-area perimeter guide during Edit Mode.
    Shape {
        visible: Plugins.desktopEditing && root.width > 16 && root.height > 16
        anchors.fill: parent
        anchors.margins: Config.plugins.desktopSafeMargin
        z: 3

        ShapePath {
            strokeColor: Qt.alpha(Signal.palette.signal, Config.plugins.desktopSafeMargin > 0 ? 0.45 : 0.22)
            strokeWidth: 1
            strokeStyle: ShapePath.DashLine
            dashPattern: [6, 4]
            fillColor: "transparent"
            startX: 0.5
            startY: 0.5

            PathLine {
                x: Math.max(1, root.width - Config.plugins.desktopSafeMargin * 2 - 0.5)
                y: 0.5
            }
            PathLine {
                x: Math.max(1, root.width - Config.plugins.desktopSafeMargin * 2 - 0.5)
                y: Math.max(1, root.height - Config.plugins.desktopSafeMargin * 2 - 0.5)
            }
            PathLine {
                x: 0.5
                y: Math.max(1, root.height - Config.plugins.desktopSafeMargin * 2 - 0.5)
            }
            PathLine {
                x: 0.5
                y: 0.5
            }
        }
    }

    // Translucent hatched keep-out overlays over reserved zones (Clock & Companion mascot).
    Repeater {
        model: Plugins.desktopEditing ? root.reserved : []

        delegate: Item {
            id: reservedZone

            required property var modelData

            x: Math.round(modelData.x ?? 0)
            y: Math.round(modelData.y ?? 0)
            width: Math.max(0, Math.round(modelData.width ?? 0))
            height: Math.max(0, Math.round(modelData.height ?? 0))
            visible: width > 0 && height > 0
            z: 4

            Canvas {
                id: hatchCanvas

                anchors.fill: parent
                readonly property color tint: Signal.palette.cue

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onTintChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    ctx.fillStyle = Qt.alpha(hatchCanvas.tint, 0.07);
                    ctx.fillRect(0, 0, width, height);
                    ctx.strokeStyle = Qt.alpha(hatchCanvas.tint, 0.22);
                    ctx.lineWidth = 1;
                    const step = 12;
                    for (let i = -height; i < width + height; i += step) {
                        ctx.beginPath();
                        ctx.moveTo(i, 0);
                        ctx.lineTo(i - height, height);
                        ctx.stroke();
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.small
                color: "transparent"
                border.width: 1
                border.color: Qt.alpha(Signal.palette.cue, 0.35)
            }
        }
    }

    // Drag-marquee rubberband selection on empty canvas space during Edit Mode.
    MouseArea {
        id: marqueeArea

        anchors.fill: parent
        enabled: Plugins.desktopEditing && !root.drawerOpen
        acceptedButtons: Qt.LeftButton
        z: 5
        Accessible.name: qsTr("Select desktop widgets")

        onPressed: mouse => {
            forceActiveFocus();
            root._marqueeStartX = mouse.x;
            root._marqueeStartY = mouse.y;
            root._marqueeCurX = mouse.x;
            root._marqueeCurY = mouse.y;
            root._marqueeActive = false;
        }
        onPositionChanged: mouse => {
            if (!pressed)
                return;
            root._marqueeCurX = Math.max(0, Math.min(root.width, mouse.x));
            root._marqueeCurY = Math.max(0, Math.min(root.height, mouse.y));
            if (!root._marqueeActive && Math.hypot(root._marqueeCurX - root._marqueeStartX, root._marqueeCurY - root._marqueeStartY) > 4)
                root._marqueeActive = true;
            if (root._marqueeActive) {
                const box = {
                    x: root._marqueeX,
                    y: root._marqueeY,
                    width: root._marqueeW,
                    height: root._marqueeH
                };
                const list = root.deckWanted ? root.deckComposition.placements : root.userComposition.placements;
                const hits = [];
                for (const p of list) {
                    if (CanvasGuides.rectsOverlap(box, p, 0))
                        hits.push(p.id);
                }
                root.selectedIds = hits;
            }
        }
        onReleased: {
            if (!root._marqueeActive)
                root.clearSelection();
            root._marqueeActive = false;
        }
        onCanceled: root._marqueeActive = false
    }

    // Visual marquee selection box.
    Rectangle {
        visible: Plugins.desktopEditing && root._marqueeActive
        x: Math.round(root._marqueeX)
        y: Math.round(root._marqueeY)
        width: Math.round(root._marqueeW)
        height: Math.round(root._marqueeH)
        radius: Appearance.rounding.small
        color: Qt.alpha(Signal.palette.signal, 0.14)
        border.width: 1
        border.color: Signal.palette.signal
        z: 1770
    }

    // Smart alignment guide lines rendered while dragging or resizing.
    Repeater {
        model: Plugins.desktopEditing ? root.activeGuides : []

        delegate: Rectangle {
            required property var modelData

            readonly property bool isVertical: modelData.axis === "v"
            readonly property color lineColor: modelData.kind === "center" || modelData.kind === "margin" ? Signal.palette.signal : Signal.palette.cue

            x: isVertical ? Math.round(modelData.pos) : 0
            y: isVertical ? 0 : Math.round(modelData.pos)
            width: isVertical ? 1 : root.width
            height: isVertical ? root.height : 1
            color: Qt.alpha(lineColor, 0.85)
            z: 1750
        }
    }

    // Live collision & landing ghost preview during active drag/resize.
    Rectangle {
        visible: Plugins.desktopEditing && root.landingGhost !== null
        x: root.landingGhost ? Math.round(root.landingGhost.x) : 0
        y: root.landingGhost ? Math.round(root.landingGhost.y) : 0
        width: root.landingGhost ? Math.round(root.landingGhost.width) : 0
        height: root.landingGhost ? Math.round(root.landingGhost.height) : 0
        radius: Appearance.rounding.small
        color: Qt.alpha(root.landingGhost && root.landingGhost.colliding ? Signal.palette.alert : Signal.palette.signal, 0.14)
        border.width: 1
        border.color: root.landingGhost && root.landingGhost.colliding ? Signal.palette.alert : Signal.palette.signal
        z: 1760
    }

    Repeater {
        model: root.widgets

        delegate: DesktopWidgetFrame {
            required property var modelData
            required property int index

            entry: modelData
            screenName: root.screenName
            area: root
            autoPlacement: root.userPlacements[modelData.instanceKey] ?? null
            peerRects: root.peerRectsFor(modelData.instanceKey, false)
            reservedRects: root.reserved
            selected: root.selectedIds.includes(modelData.instanceKey)
            newlyAdded: root.recentlyAddedKey !== "" && (root.recentlyAddedKey === modelData.instanceKey || root.recentlyAddedKey === modelData.widgetKey)
            channel: index + 1
            onBeforeMutate: root.pushUndoSnapshot()
            onToggleSelectRequested: key => root.toggleSelect(key)
            onUndoRequested: root.undo()
            onRedoRequested: root.redo()
            onActiveGuidesChanged: guides => root.activeGuides = guides
            onLandingGhostChanged: ghost => root.landingGhost = ghost
            onDuplicateRequested: entry => root.handleDuplicate(entry)
            onRemoveRequested: entry => root.handleRemove(entry)
        }
    }

    Item {
        id: deckLayer

        anchors.fill: parent
        opacity: root.deckWanted ? 1 : 0

        Behavior on opacity {
            FadeAnim {
                leaving: !root.deckWanted
            }
        }

        Repeater {
            model: root.deckModel

            delegate: DesktopWidgetFrame {
                required property var modelData
                required property int index

                entry: Plugins.deckPlugins().find(e => e.id === modelData.id) ?? ({
                        id: modelData.id,
                        name: "",
                        entrypoint: ""
                    })
                deckPlacement: modelData
                peerRects: root.peerRectsFor(modelData.id, true)
                reservedRects: root.reserved
                selected: root.selectedIds.includes(modelData.id)
                onBeforeMutate: root.pushUndoSnapshot()
                onToggleSelectRequested: key => root.toggleSelect(key)
                onUndoRequested: root.undo()
                onRedoRequested: root.redo()
                onNeedMeasured: (id, need) => root.noteNeed(id, need)
                onActiveGuidesChanged: guides => root.activeGuides = guides
                onLandingGhostChanged: ghost => root.landingGhost = ghost
                onRemoveRequested: entry => root.handleRemove(entry)
                screenName: root.screenName
                area: root
                channel: index + 1
            }
        }
    }

    // Always-visible Desktop Studio HUD whenever editing — even at 0 widgets.
    DesktopStudioHud {
        id: studioHud

        visible: Plugins.desktopEditing
        anchors.centerIn: parent
        hasContent: root.hasContent
        deckWanted: root.deckWanted
        noRoomCount: root.noRoomIds.length
        drawerOpen: root.drawerOpen
        canUndo: root.canUndo
        canRedo: root.canRedo
        selectedCount: root.selectedIds.length
        presetNames: root.screenPresetNames
        hostWidth: root.width

        onToggleDrawerRequested: root.drawerOpen = !root.drawerOpen
        onAutoArrangeRequested: root.autoArrange()
        onResetLayoutRequested: root.resetLayout()
        onUndoRequested: root.undo()
        onRedoRequested: root.redo()
        onDoneRequested: Plugins.setDesktopEditing(false)
        onSavePresetRequested: name => root.saveLayoutPreset(name)
        onApplyPresetRequested: name => root.applyLayoutPreset(name)
        onDeletePresetRequested: name => root.deleteLayoutPreset(name)
        onAlignRequested: edge => root.alignSelected(edge)
        onDistributeRequested: axis => root.distributeSelected(axis)
        onMatchSizeRequested: dim => root.matchSelectedSize(dim)
        onClearSelectionRequested: root.clearSelection()
    }

    // Lazy searchable "+ Add Widget" drawer (zero idle cost).
    Loader {
        id: drawerLoader

        active: Plugins.desktopEditing && root.drawerOpen
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        z: 2100

        sourceComponent: AddWidgetDrawer {
            screenName: root.screenName
            hostWidth: root.width
            hostHeight: root.height
            onBeforeMutate: root.pushUndoSnapshot()
            onWidgetAdded: key => root.noteWidgetAdded(key)
            onCloseRequested: root.drawerOpen = false
        }
    }
}
