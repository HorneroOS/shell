pragma ComponentBehavior: Bound

import "canvasguides.js" as CanvasGuides
import qs.components
import qs.components.controls
import qs.components.motion
import qs.services
import qs.config
import Hornero.PluginKit as Kit
import Quickshell
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// One desktop widget (PluginKit 3/8, RFC 0001 §5b): a Signal instrument
// module holding the extension's desktop entrypoint in its own Loader, so
// a failing widget never takes the desktop or its neighbours down.
//
// Desktop Studio Canvas upgrades the frame with:
// - 8-way resize handles (N/S/E/W/NW/NE/SW/SE) with double-click reset and
//   `onCanceled` guards so `_resizing` can never get stuck
// - Smart alignment guides & live collision ghost via canvasguides.js
// - 5 surface styles (solid, glass, blur, frosted, clear) with automatic
//   WCAG 2.2 AA contrast floor and forced opaque solid in High Contrast
// - Long-press (~500 ms) on bare widget surface to enter Edit Mode
// - Lazy inline Edit Handle Bar & DesktopWidgetInspector popover
// - Full keyboard editing parity (Tab/Arrows/Shift/Ctrl+Arrows/L/Delete/Esc)
Item {
    id: root

    required property var entry
    required property string screenName
    required property Item area
    required property int channel
    // Signal deck: the placement services/deck.js computed for this
    // screen ({x, y, width, height, fx, fy}), or null for a user widget.
    property var deckPlacement: null
    // Peer widget rectangles & reserved zones in `area` coordinates for
    // alignment guides and collision preview (supplied by host, never
    // bound to live child x/y so binding loops cannot occur).
    property var peerRects: []
    property var reservedRects: []
    property bool selected: false
    property bool newlyAdded: false
    // Deck only: the frame height this widget's content needs, reported to
    // the host so the solver never makes a card shorter than its content.
    signal needMeasured(string id, real need)
    signal activeGuidesChanged(var guides)
    signal landingGhostChanged(var ghost)
    signal beforeMutate
    signal toggleSelectRequested(string instanceKey)
    signal undoRequested
    signal redoRequested
    signal duplicateRequested(var entry)
    signal removeRequested(var entry)

    readonly property real contentNeed: pluginLoader.item ? pluginLoader.item.implicitHeight + root.headerHeight + (root.showHeader ? Appearance.spacing.small : 0) + root.padding * 2 : 0
    onContentNeedChanged: {
        if (root.deck && root.contentNeed > 0)
            root.needMeasured(root.instanceKey, root.contentNeed);
    }
    // Solver placement from PluginDesktopWidgets ({fx, fy, width, height}),
    // used until the person moves or resizes the widget (their saved
    // geometry always wins and is what the solver then honours).
    property var autoPlacement: null
    readonly property bool deck: root.deckPlacement !== null

    readonly property string pluginId: entry.id
    readonly property string widgetId: entry.widgetId ?? ""
    readonly property string widgetKey: entry.widgetKey ?? entry.id
    readonly property string loadSurfaceKey: root.widgetId !== "" ? `desktop:${root.widgetId}` : "desktop"
    // Per-instance namespace (RFC 0003 section 6, PluginKit 8):
    // `<id>`, `<id>#<instanceId>`, `<id>:<widgetId>`, or `<id>:<widgetId>#<instanceId>`.
    readonly property string instanceId: entry.instanceId ?? ""
    readonly property string instanceKey: entry.instanceKey ?? entry.id
    readonly property string displayName: (pluginLoader.item?.widgetTitle || root.entry.widgetTitle || root.entry.name || root.pluginId) + (root.entry.instanceLabel ? ` · ${root.entry.instanceLabel}` : "")
    readonly property var hint: entry.desktopHint ?? Plugins.surfaceFor(entry, "desktop") ?? ({})
    readonly property var saved: root.deck ? ({
            fx: root.deckPlacement.fx,
            fy: root.deckPlacement.fy,
            width: root.deckPlacement.width,
            height: root.deckPlacement.height
        }) : (Config.plugins.desktopWidgetGeometry(root.instanceKey, root.screenName) ?? root.autoPlacement)
    readonly property string anchorSlot: {
        const slots = Config.plugins.desktopWidgetSlots;
        const perScreen = slots && typeof slots === "object" ? slots[root.screenName || "default"] : null;
        const explicit = perScreen && typeof perScreen === "object" ? perScreen[root.instanceKey] : undefined;
        return Config.plugins.allowedDesktopSlots.includes(explicit) ? explicit : (Config.plugins.allowedDesktopSlots.includes(root.hint.anchor) ? root.hint.anchor : "bottom-right");
    }
    readonly property bool editing: Plugins.desktopEditing
    readonly property bool resizable: root.hint.resizable !== false
    readonly property bool canDuplicate: !root.deck && root.hint.instances === true
    readonly property bool signalMode: Kit.Theme.experience === "signal" || root.deck
    // Experience profile (RFC §5a): `none` (focus, gaming) hides desktop
    // widgets and unloads them, so they cost nothing; gaming under a
    // fullscreen window also suspends them.
    readonly property bool suspended: Experience.desktopWidgets === "none" || !Experience.desktopWidgetsVisible

    // User widget appearance & placement style (PluginKit 8), or deck
    // appearance (Control Center › Experience › Desktop widgets).
    // High Contrast always forces an opaque solid frame.
    readonly property var userStyle: root.deck ? null : Config.plugins.desktopWidgetStyle(root.instanceKey)
    readonly property string resolvedSurface: {
        if (Config.appearance.highContrast)
            return "solid";
        if (root.deck)
            return "solid";
        const s = root.userStyle?.surface ?? "default";
        return s === "default" ? (Config.plugins.desktopSurfaceStyle || "solid") : s;
    }
    readonly property bool locked: !root.deck && root.userStyle?.locked === true
    readonly property string variantId: !root.deck ? (root.userStyle?.variant ?? "") : ""
    readonly property var activeVariant: {
        const list = Array.isArray(entry.variants) ? entry.variants : [];
        if (root.variantId === "")
            return null;
        return list.find(v => v && v.id === root.variantId) ?? null;
    }
    readonly property real widgetScale: !root.deck ? (root.userStyle?.scale ?? 1) : 1
    readonly property int customRadius: !root.deck ? (root.userStyle?.radius ?? -1) : -1
    readonly property string borderStyle: !root.deck ? (root.userStyle?.borderStyle ?? "default") : "default"
    readonly property string shadowStyle: !root.deck ? (root.userStyle?.shadow ?? "default") : "default"
    readonly property int customPadding: !root.deck ? (root.userStyle?.padding ?? -1) : -1
    readonly property string tintColor: !root.deck ? (root.userStyle?.tintColor ?? "") : ""
    readonly property bool showHeader: root.deck ? true : (root.userStyle?.showHeader !== false)
    readonly property bool clickThrough: !root.deck && root.userStyle?.clickThrough === true
    readonly property color resolvedPanelColor: {
        if (Config.appearance.highContrast || root.tintColor === "" || root.tintColor === "panel")
            return Signal.palette.panel;
        if (root.tintColor === "surface")
            return Signal.palette.lifted;
        if (root.tintColor === "signal")
            return Qt.tint(Signal.palette.panel, Qt.alpha(Signal.palette.signal, 0.18));
        if (root.tintColor === "cue")
            return Qt.tint(Signal.palette.panel, Qt.alpha(Signal.palette.cue, 0.18));
        if (root.tintColor === "phosphor")
            return Qt.tint(Signal.palette.panel, Qt.alpha(Signal.palette.phosphor, 0.18));
        if (/^#[0-9a-fA-F]{6}$/.test(root.tintColor))
            return root.tintColor;
        return Signal.palette.panel;
    }
    readonly property real _wallpaperLum: ("luminance" in Wallpapers && typeof Wallpapers.luminance === "number") ? Wallpapers.luminance : -1
    readonly property real _rawSurfaceAlpha: {
        if (Config.appearance.highContrast)
            return 1;
        const base = root.look.opacity;
        if (root.resolvedSurface === "clear")
            return 0;
        if (root.resolvedSurface === "frosted")
            return base * 0.58;
        if (root.resolvedSurface === "blur")
            return base * 0.68;
        if (root.resolvedSurface === "glass")
            return base * 0.78;
        return base;
    }
    readonly property real surfaceAlpha: {
        if (Config.appearance.highContrast)
            return 1;
        if (root.resolvedSurface === "clear")
            return 0;
        return CanvasGuides.wcagFloorAlpha(String(root.resolvedPanelColor), String(Signal.palette.ink), root._rawSurfaceAlpha, root._wallpaperLum, 4.5);
    }
    readonly property bool wcagClamped: !Config.appearance.highContrast && root.resolvedSurface !== "clear" && (root.surfaceAlpha - root._rawSurfaceAlpha) > 0.015
    readonly property var look: {
        if (root.deck) {
            const _deck = Config.experience.deck;
            return Experience.deckStyleOf(Experience.mode, root.pluginId);
        }
        return {
            opacity: root.userStyle?.opacity ?? 1,
            accent: root.userStyle?.accent ?? "default",
            density: root.userStyle?.density ?? "cozy"
        };
    }
    readonly property color accentColor: root.look.accent === "signal" ? Signal.palette.signal : root.look.accent === "cue" ? Signal.palette.cue : Signal.palette.rule
    readonly property int densityPadding: root.look.density === "compact" ? Appearance.padding.normal : root.look.density === "roomy" ? Math.round(Appearance.padding.larger * 1.5) : Appearance.padding.larger
    readonly property int padding: root.customPadding >= 0 ? root.customPadding : root.densityPadding
    readonly property int headerHeight: root.showHeader ? 28 : 0
    readonly property int minWidth: root.hint.minWidth ?? 160
    readonly property int minHeight: root.hint.minHeight ?? 96
    // Natural manifest/variant default size (used by double-click reset).
    readonly property int defaultWidth: Math.min(root.area.width, Math.max(root.minWidth, root.activeVariant?.width ?? root.hint.width ?? Math.max(root.minWidth, (pluginLoader.item?.implicitWidth ?? 240) + root.padding * 2)))
    readonly property int defaultHeight: Math.min(root.area.height, Math.max(root.minHeight, root.activeVariant?.height ?? root.hint.height ?? Math.max(root.minHeight, (pluginLoader.item?.implicitHeight ?? 120) + root.headerHeight + root.padding * 2)))
    // Size: saved → active variant → manifest default → content's implicit size.
    readonly property int naturalWidth: root.saved?.width ?? root.activeVariant?.width ?? root.hint.width ?? Math.max(root.minWidth, (pluginLoader.item?.implicitWidth ?? 240) + root.padding * 2)
    readonly property int naturalHeight: root.saved?.height ?? root.activeVariant?.height ?? root.hint.height ?? Math.max(root.minHeight, (pluginLoader.item?.implicitHeight ?? 120) + root.headerHeight + root.padding * 2)
    readonly property int frameWidth: Math.min(root.area.width, Math.max(root.minWidth, root._resizing ? root._liveWidth : root.naturalWidth))
    readonly property int frameHeight: Math.min(root.area.height, Math.max(root.minHeight, root._resizing ? root._liveHeight : root.naturalHeight))
    // Position: saved fraction → anchor.
    readonly property real fx: root.saved?.fx ?? (root.anchorSlot.endsWith("left") ? 0 : root.anchorSlot.endsWith("right") ? 1 : 0.5)
    readonly property real fy: root.saved?.fy ?? (root.anchorSlot.startsWith("top") ? 0 : root.anchorSlot.startsWith("bottom") ? 1 : 0.5)

    property bool _dragging: false
    property bool _resizing: false
    property real _liveX: 0
    property real _liveY: 0
    property real _liveWidth: 0
    property real _liveHeight: 0
    property bool _inspectorOpen: false

    onEditingChanged: {
        if (!root.editing) {
            root._inspectorOpen = false;
            root._clearFeedback();
            root._cancelActiveGesture();
        }
    }

    visible: !root.suspended
    activeFocusOnTab: root.editing
    focus: false

    Accessible.role: Accessible.Pane
    Accessible.name: root.displayName
    Accessible.description: root.editing ? qsTr("Use arrow keys to move, Ctrl plus arrows to resize, L to lock, Delete to remove, or Escape to finish editing.") : ""

    // Scan-in (RFC §3.6): deck modules fade in with the shared stagger and
    // a short travel from the nearest side; motion level `off` shows them
    // at once. Leaving the mode fades the whole deck layer (host).
    property bool _revealed: !root.deck
    opacity: root._revealed ? 1 : 0
    transform: Translate {
        x: root._revealed ? 0 : (root.fx < 0.5 ? -1 : 1) * Choreography.scanTravel

        Behavior on x {
            NumberAnimation {
                duration: Choreography.fadeIn
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Choreography.curves.enter
            }
        }
    }

    Behavior on opacity {
        enabled: root.deck
        FadeAnim {}
    }

    Timer {
        running: root.deck && !root._revealed
        interval: Math.max(1, Choreography.rowDelay(root.channel - 1))
        onTriggered: root._revealed = true
    }

    readonly property real _homeX: Math.round(root.fx * Math.max(0, root.area.width - root.frameWidth))
    readonly property real _homeY: Math.round(root.fy * Math.max(0, root.area.height - root.frameHeight))

    x: root._resizing ? root._liveX : root._homeX
    y: root._resizing ? root._liveY : root._homeY
    width: root.frameWidth
    height: root.frameHeight
    z: root._inspectorOpen ? 1900 : root._dragging || root._resizing ? 1800 : root.deck ? 0 : (root.userStyle?.zOrder ?? 0)

    function _snap(v: real): real {
        return CanvasGuides.snapValue(v, Config.plugins.desktopSnapGrid, Config.plugins.desktopGridSize);
    }

    function _guideOptions(altBypass: bool): var {
        return {
            gridEnabled: Config.plugins.desktopSnapGrid,
            guidesEnabled: Config.plugins.desktopSnapGuides,
            gridSize: Config.plugins.desktopGridSize,
            threshold: CanvasGuides.SNAP_THRESHOLD,
            gap: CanvasGuides.STANDARD_GAP,
            safeMargin: Config.plugins.desktopSafeMargin,
            bypassSnap: altBypass === true
        };
    }

    function _areaSize(): var {
        return {
            width: root.area.width,
            height: root.area.height
        };
    }

    function _clearFeedback(): void {
        root.activeGuidesChanged([]);
        root.landingGhostChanged(null);
    }

    function _cancelActiveGesture(): void {
        root._dragging = false;
        root._resizing = false;
        root._clearFeedback();
        root.x = Qt.binding(() => root._resizing ? root._liveX : root._homeX);
        root.y = Qt.binding(() => root._resizing ? root._liveY : root._homeY);
    }

    function _persist(nx: real, ny: real, w: real, h: real): void {
        const freeW = Math.max(1, root.area.width - w);
        const freeH = Math.max(1, root.area.height - h);
        const geometry = {
            fx: root.area.width - w <= 0 ? 0 : nx / freeW,
            fy: root.area.height - h <= 0 ? 0 : ny / freeH,
            width: Math.round(w),
            height: Math.round(h)
        };
        if (root.deck)
            Experience.setDeckGeometry(root.screenName, root.pluginId, geometry);
        else
            Config.plugins.setDesktopWidgetGeometry(root.instanceKey, root.screenName, geometry, true);
    }

    function resetSizeToDefault(): void {
        if (root.locked)
            return;
        root.beforeMutate();
        const w = root.defaultWidth;
        const h = root.defaultHeight;
        const nx = Math.max(0, Math.min(root.area.width - w, root.x));
        const ny = Math.max(0, Math.min(root.area.height - h, root.y));
        root._persist(nx, ny, w, h);
    }

    function resetGeometry(): void {
        root.beforeMutate();
        if (root.deck) {
            Experience.resetDeck(Experience.mode, root.screenName);
            return;
        }
        Config.plugins.resetDesktopWidgetGeometry(root.instanceKey, root.screenName);
    }

    function _nudge(dx: real, dy: real, resize: bool): void {
        if (root.locked || (resize && !root.resizable))
            return;
        root.beforeMutate();
        if (resize) {
            const w = Math.max(root.minWidth, Math.min(root.area.width - root.x, Math.round(root.width + dx)));
            const h = Math.max(root.minHeight, Math.min(root.area.height - root.y, Math.round(root.height + dy)));
            root._persist(root.x, root.y, w, h);
        } else {
            const nx = Math.max(0, Math.min(root.area.width - root.width, Math.round(root.x + dx)));
            const ny = Math.max(0, Math.min(root.area.height - root.height, Math.round(root.y + dy)));
            root._persist(nx, ny, root.width, root.height);
        }
    }

    Keys.onPressed: event => {
        if (!root.editing)
            return;
        if (event.key === Qt.Key_Escape) {
            if (root._inspectorOpen)
                root._inspectorOpen = false;
            else
                Plugins.setDesktopEditing(false);
            event.accepted = true;
            return;
        }
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (ctrl && event.key === Qt.Key_Z) {
            if (shift)
                root.redoRequested();
            else
                root.undoRequested();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_Y) {
            root.redoRequested();
            event.accepted = true;
            return;
        }
        const step = shift ? 1 : Math.max(1, Config.plugins.desktopGridSize);
        if (event.key === Qt.Key_Left) {
            root._nudge(-step, 0, ctrl);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            root._nudge(step, 0, ctrl);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            root._nudge(0, -step, ctrl);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            root._nudge(0, step, ctrl);
            event.accepted = true;
        } else if (!ctrl && event.key === Qt.Key_L && !root.deck) {
            root.beforeMutate();
            Config.plugins.setDesktopWidgetStyle(root.instanceKey, {
                locked: !root.locked
            });
            event.accepted = true;
        } else if ((event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) && !root.locked && !root.deck) {
            root.removeRequested(root.entry);
            event.accepted = true;
        } else if (event.key === Qt.Key_I || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root._inspectorOpen = !root._inspectorOpen;
            event.accepted = true;
        }
    }

    RectangularShadow {
        anchors.fill: frame
        visible: Config.appearance.highContrast || (root.shadowStyle !== "none" && root.resolvedSurface !== "clear")
        offset.y: root.shadowStyle === "subtle" ? 2 : root.shadowStyle === "elevated" ? 8 : root.resolvedSurface === "blur" ? 6 : 4
        blur: root.shadowStyle === "subtle" ? 8 : root.shadowStyle === "elevated" ? 24 : root.resolvedSurface === "blur" ? 18 : 12
        radius: frame.radius
        color: Qt.alpha(Signal.palette.shadow, root.shadowStyle === "subtle" ? 0.18 : root.shadowStyle === "elevated" ? 0.45 : root.resolvedSurface === "blur" ? 0.28 : 0.35)
    }

    Rectangle {
        id: frame

        anchors.fill: parent
        radius: root.customRadius >= 0 ? root.customRadius : Appearance.rounding.small
        color: Qt.alpha(root.resolvedPanelColor, root.surfaceAlpha)
        border.width: {
            if (Config.appearance.highContrast)
                return 1;
            if (root.borderStyle === "none")
                return root.editing ? 1 : 0;
            if (root.borderStyle === "strong")
                return 2;
            if (root.resolvedSurface === "clear" && !root.editing && root.borderStyle === "default")
                return 0;
            return 1;
        }
        border.color: {
            if (Config.appearance.highContrast)
                return Signal.palette.ruleStrong;
            if (root.borderStyle === "hairline")
                return Qt.alpha(Signal.palette.rule, 0.55);
            if (root.borderStyle === "accent")
                return Signal.palette.signal;
            if (root.borderStyle === "strong")
                return Signal.palette.ruleStrong;
            if (root.resolvedSurface === "glass")
                return root.look.accent === "default" ? Qt.alpha(Signal.palette.ink, 0.22) : root.accentColor;
            if (root.resolvedSurface === "frosted")
                return root.look.accent === "default" ? Qt.alpha(Signal.palette.ink, 0.16) : root.accentColor;
            return root.accentColor;
        }

        // Subtle surface sheen for frosted and glass presets (never in High Contrast).
        Rectangle {
            visible: !Config.appearance.highContrast && root.resolvedSurface === "frosted"
            anchors.fill: parent
            anchors.margins: 1
            radius: Math.max(0, frame.radius - 1)
            color: Qt.alpha(Signal.palette.inverse, Signal.light ? 0.06 : 0.08)
        }

        Rectangle {
            visible: !Config.appearance.highContrast && (root.resolvedSurface === "glass" || root.resolvedSurface === "frosted")
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 1
            anchors.rightMargin: 1
            height: 1
            color: Qt.alpha(Signal.palette.ink, root.resolvedSurface === "glass" ? 0.18 : 0.12)
        }

        // Long-press (~500 ms) on bare widget surface enters Edit Mode without
        // stealing clicks from interactive buttons inside pluginLoader.
        Timer {
            id: longPressTimer

            interval: 500
            repeat: false
            onTriggered: {
                if (!root.editing && !root.suspended && !Experience.gaming)
                    Plugins.setDesktopEditing(true);
            }
        }

        MouseArea {
            id: barePressArea

            property point _pressPos: Qt.point(0, 0)

            anchors.fill: parent
            enabled: !root.editing && !root.suspended && !Experience.gaming && !root.clickThrough
            acceptedButtons: Qt.LeftButton
            onPressed: mouse => {
                barePressArea._pressPos = Qt.point(mouse.x, mouse.y);
                longPressTimer.restart();
            }
            onPositionChanged: mouse => {
                if (Math.hypot(mouse.x - barePressArea._pressPos.x, mouse.y - barePressArea._pressPos.y) > 6)
                    longPressTimer.stop();
            }
            onReleased: longPressTimer.stop()
            onCanceled: longPressTimer.stop()
        }

        // Header: channel eyebrow + context eyebrow (hidden when showHeader is false).
        StyledText {
            id: title

            visible: root.showHeader
            x: root.padding
            y: Math.round((root.headerHeight - height) / 2) + 4
            mono: true
            font.pointSize: Appearance.font.size.small
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            text: `${String(root.channel).padStart(2, "0")} · ${root.displayName}`
            elide: Text.ElideRight
            width: Math.min(implicitWidth, root.width - root.padding * 2 - context.implicitWidth - Appearance.spacing.larger)
        }

        StyledText {
            id: context

            visible: root.showHeader
            anchors.right: parent.right
            anchors.rightMargin: root.padding
            anchors.verticalCenter: title.verticalCenter
            mono: true
            font.pointSize: Appearance.font.size.small
            font.capitalization: Font.AllUppercase
            font.letterSpacing: Appearance.font.size.small * 0.08
            color: Signal.palette.inkMuted
            text: pluginLoader.item?.widgetContext ?? ""
        }

        Loader {
            id: pluginLoader

            // Host context, the same injection contract as the bar and
            // dashboard hosts (docs/PLUGINS.md "Host context").
            readonly property int hostAvailableWidth: Math.max(0, root.width - root.padding * 2)
            readonly property int hostAvailableHeight: Math.max(0, root.height - (root.showHeader ? root.headerHeight + Appearance.spacing.small + root.padding : root.padding * 2))

            x: root.padding
            y: root.showHeader ? root.headerHeight + Appearance.spacing.small : root.padding
            width: hostAvailableWidth
            height: hostAvailableHeight
            clip: true
            palette.windowText: Signal.palette.ink
            active: !root.suspended && !!root.entry.entrypoint
            asynchronous: true
            source: root.entry.entrypoint ? Plugins.entrypointUrl(root.pluginId, root.entry.entrypoint) : ""
            enabled: !root.editing && !root.clickThrough

            onStatusChanged: {
                if (status === Loader.Loading)
                    Plugins.markLoading(root.pluginId);
                else if (status === Loader.Ready)
                    Plugins.markLoaded(root.pluginId, root.loadSurfaceKey);
                else if (status === Loader.Error)
                    Plugins.markFailed(root.pluginId, Plugins.loaderError(pluginLoader.errorString, pluginLoader.source) || "desktop entrypoint failed to load (see shell log)", root.loadSurfaceKey);
            }

            Binding {
                target: pluginLoader.item
                property: "hostSurface"
                value: "desktop"
                when: pluginLoader.item !== null && "hostSurface" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostOrientation"
                value: "horizontal"
                when: pluginLoader.item !== null && "hostOrientation" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostEdge"
                value: "none"
                when: pluginLoader.item !== null && "hostEdge" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostAvailableWidth"
                value: pluginLoader.hostAvailableWidth
                when: pluginLoader.item !== null && "hostAvailableWidth" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostAvailableHeight"
                value: pluginLoader.hostAvailableHeight
                when: pluginLoader.item !== null && "hostAvailableHeight" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostCompact"
                value: pluginLoader.hostAvailableWidth < 280
                when: pluginLoader.item !== null && "hostCompact" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostInstanceId"
                value: root.instanceId
                when: pluginLoader.item !== null && "hostInstanceId" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostEditing"
                value: root.editing
                when: pluginLoader.item !== null && "hostEditing" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostWidgetId"
                value: root.widgetId
                when: pluginLoader.item !== null && "hostWidgetId" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostVariant"
                value: root.variantId
                when: pluginLoader.item !== null && "hostVariant" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostScale"
                value: root.widgetScale
                when: pluginLoader.item !== null && "hostScale" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostDensity"
                value: root.look.density
                when: pluginLoader.item !== null && "hostDensity" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostAccent"
                value: root.look.accent
                when: pluginLoader.item !== null && "hostAccent" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostSurfaceStyle"
                value: root.resolvedSurface
                when: pluginLoader.item !== null && "hostSurfaceStyle" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostLocked"
                value: root.locked
                when: pluginLoader.item !== null && "hostLocked" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostScreenName"
                value: root.screenName
                when: pluginLoader.item !== null && "hostScreenName" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
            Binding {
                target: pluginLoader.item
                property: "hostCalendarEvents"
                value: {
                    const _events = CalendarEvents.events;
                    if (!CalendarEvents.hasEvents)
                        return [];
                    return CalendarEvents.upcomingEvents(12).map(ev => {
                        if (ev.allDay || ev.time)
                            return Object.assign({}, ev);
                        const d = new Date(ev.startMs);
                        const hh = d.getHours() < 10 ? "0" + d.getHours() : String(d.getHours());
                        const mm = d.getMinutes() < 10 ? "0" + d.getMinutes() : String(d.getMinutes());
                        return Object.assign({}, ev, {
                            time: `${hh}:${mm}`
                        });
                    });
                }
                when: pluginLoader.item !== null && "hostCalendarEvents" in pluginLoader.item
                restoreMode: Binding.RestoreNone
            }
        }

        StyledText {
            anchors.centerIn: parent
            visible: pluginLoader.status === Loader.Error
            text: qsTr("This widget failed to load.")
            color: Signal.palette.alert
        }
    }

    // Signal experience: registration marks framing the module.
    Repeater {
        model: root.signalMode && !root.editing ? 4 : 0

        delegate: Item {
            id: mark

            required property int index
            readonly property bool atRight: index === 1 || index === 3
            readonly property bool atBottom: index >= 2

            x: atRight ? root.width + 3 - 10 : -3
            y: atBottom ? root.height + 3 - 10 : -3
            width: 10
            height: 10

            Rectangle {
                x: mark.atRight ? mark.width - 1 : 0
                width: 1
                height: mark.height
                color: Signal.palette.ruleStrong
            }

            Rectangle {
                y: mark.atBottom ? mark.height - 1 : 0
                width: mark.width
                height: 1
                color: Signal.palette.ruleStrong
            }
        }
    }

    // Edit mode: dashed `cue` outline.
    Shape {
        anchors.fill: parent
        anchors.margins: -4
        visible: root.editing

        ShapePath {
            strokeColor: root.locked ? Signal.palette.ruleStrong : Signal.palette.cue
            strokeWidth: 1
            strokeStyle: ShapePath.DashLine
            dashPattern: [4, 3]
            fillColor: "transparent"
            startX: 0.5
            startY: 0.5

            PathLine {
                x: root.width + 7.5
                y: 0.5
            }
            PathLine {
                x: root.width + 7.5
                y: root.height + 7.5
            }
            PathLine {
                x: 0.5
                y: root.height + 7.5
            }
            PathLine {
                x: 0.5
                y: 0.5
            }
        }
    }

    // Subtle border pulse when newly added from AddWidgetDrawer.
    Rectangle {
        id: spawnPulseRing

        anchors.fill: parent
        anchors.margins: -3
        radius: frame.radius + 3
        color: "transparent"
        border.width: 2
        border.color: Signal.palette.signal
        opacity: 0
        visible: opacity > 0
        z: 1850

        SequentialAnimation {
            id: spawnPulseAnim

            running: root.newlyAdded && Choreography.animated
            NumberAnimation {
                target: spawnPulseRing
                property: "opacity"
                from: 0
                to: 0.95
                duration: 180
            }
            NumberAnimation {
                target: spawnPulseRing
                property: "opacity"
                from: 0.95
                to: 0
                duration: 620
            }
        }
    }

    // Multi-select highlight ring in Edit Mode.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        radius: frame.radius + 3
        color: Qt.alpha(Signal.palette.signal, 0.08)
        border.width: 2
        border.color: Signal.palette.signal
        visible: root.editing && root.selected
        z: 1820
    }

    // Keyboard focus ring in Edit Mode (WCAG 2.2 AA).
    FocusRing {
        anchors.margins: -6
        radius: Appearance.rounding.small + 2
        visible: root.editing && root.activeFocus && FocusMode.keyboard
    }

    // Whole-module drag in Edit Mode (Shift+Click toggles multi-selection, Alt bypasses snap).
    MouseArea {
        id: dragArea

        property bool _shiftHandled: false

        anchors.fill: parent
        visible: root.editing && !root.locked
        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        drag.target: root
        drag.minimumX: 0
        drag.minimumY: 0
        drag.maximumX: Math.max(0, root.area.width - root.width)
        drag.maximumY: Math.max(0, root.area.height - root.height)
        drag.threshold: 2

        onPressed: mouse => {
            root.forceActiveFocus();
            if ((mouse.modifiers & Qt.ShiftModifier) !== 0) {
                dragArea._shiftHandled = true;
                root.toggleSelectRequested(root.instanceKey);
                mouse.accepted = true;
                return;
            }
            dragArea._shiftHandled = false;
            root._dragging = true;
        }
        onPositionChanged: mouse => {
            if (!root._dragging || dragArea._shiftHandled)
                return;
            const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
            const snapped = CanvasGuides.computeDragGuides({
                x: root.x,
                y: root.y,
                width: root.width,
                height: root.height
            }, root.peerRects, root._areaSize(), root._guideOptions(altBypass));
            const col = CanvasGuides.findCollisions(snapped, root.peerRects, root.reservedRects, 0);
            root.activeGuidesChanged(snapped.guides);
            root.landingGhostChanged({
                x: snapped.x,
                y: snapped.y,
                width: root.width,
                height: root.height,
                colliding: col.colliding
            });
        }
        onReleased: mouse => {
            if (dragArea._shiftHandled) {
                dragArea._shiftHandled = false;
                return;
            }
            if (!root._dragging)
                return;
            const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
            const snapped = CanvasGuides.computeDragGuides({
                x: root.x,
                y: root.y,
                width: root.width,
                height: root.height
            }, root.peerRects, root._areaSize(), root._guideOptions(altBypass));
            root.beforeMutate();
            root._persist(snapped.x, snapped.y, root.width, root.height);
            root._dragging = false;
            root._clearFeedback();
            // Dragging replaced the bindings; follow the saved geometry again.
            root.x = Qt.binding(() => root._resizing ? root._liveX : root._homeX);
            root.y = Qt.binding(() => root._resizing ? root._liveY : root._homeY);
        }
        onCanceled: {
            dragArea._shiftHandled = false;
            root._cancelActiveGesture();
        }

        Accessible.role: Accessible.Grip
        Accessible.name: qsTr("Move %1").arg(root.displayName)
    }

    // Shift+Click selection still works on locked widgets in Edit Mode.
    MouseArea {
        anchors.fill: parent
        visible: root.editing && root.locked
        acceptedButtons: Qt.LeftButton
        onClicked: mouse => {
            root.forceActiveFocus();
            if ((mouse.modifiers & Qt.ShiftModifier) !== 0)
                root.toggleSelectRequested(root.instanceKey);
        }
    }

    // 7 additional resize handles (N, S, E, W, NW, NE, SW) via shared component.
    ResizeHandle {
        edgeMask: ({ left: false, right: false, top: true, bottom: false })
        cursorShape: Qt.SizeVerCursor
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        height: 10
        accessibleName: qsTr("Resize %1 top edge").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: false, right: false, top: false, bottom: true })
        cursorShape: Qt.SizeVerCursor
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 20
        anchors.rightMargin: 24
        height: 10
        accessibleName: qsTr("Resize %1 bottom edge").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: true, right: false, top: false, bottom: false })
        cursorShape: Qt.SizeHorCursor
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: 20
        anchors.bottomMargin: 20
        width: 10
        accessibleName: qsTr("Resize %1 left edge").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: false, right: true, top: false, bottom: false })
        cursorShape: Qt.SizeHorCursor
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: 20
        anchors.bottomMargin: 24
        width: 10
        accessibleName: qsTr("Resize %1 right edge").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: true, right: false, top: true, bottom: false })
        cursorShape: Qt.SizeFDiagCursor
        anchors.left: parent.left
        anchors.top: parent.top
        width: 18
        height: 18
        showCornerTicks: "nw"
        accessibleName: qsTr("Resize %1 top-left corner").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: false, right: true, top: true, bottom: false })
        cursorShape: Qt.SizeBDiagCursor
        anchors.right: parent.right
        anchors.top: parent.top
        width: 18
        height: 18
        showCornerTicks: "ne"
        accessibleName: qsTr("Resize %1 top-right corner").arg(root.displayName)
    }

    ResizeHandle {
        edgeMask: ({ left: true, right: false, top: false, bottom: true })
        cursorShape: Qt.SizeBDiagCursor
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: 18
        height: 18
        showCornerTicks: "sw"
        accessibleName: qsTr("Resize %1 bottom-left corner").arg(root.displayName)
    }

    // Bottom-right SE resize grip (id: grip kept for plugin runtime contract).
    MouseArea {
        id: grip

        property real _startX: 0
        property real _startY: 0
        property real _startW: 0
        property real _startH: 0
        property point _start: Qt.point(0, 0)

        visible: root.editing && root.resizable && !root.locked
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 24
        height: 24
        cursorShape: Qt.SizeFDiagCursor
        preventStealing: true

        onPressed: mouse => {
            root.forceActiveFocus();
            const p = mapToItem(root.area, mouse.x, mouse.y);
            grip._start = p;
            grip._startX = root.x;
            grip._startY = root.y;
            grip._startW = root.width;
            grip._startH = root.height;
            root._liveX = root.x;
            root._liveY = root.y;
            root._liveWidth = root.width;
            root._liveHeight = root.height;
            root._resizing = true;
        }
        onPositionChanged: mouse => {
            if (!root._resizing)
                return;
            const p = mapToItem(root.area, mouse.x, mouse.y);
            const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
            const res = CanvasGuides.computeResizeGuides({
                x: grip._startX,
                y: grip._startY,
                width: grip._startW,
                height: grip._startH
            }, {
                left: false,
                right: true,
                top: false,
                bottom: true
            }, p.x - grip._start.x, p.y - grip._start.y, root.minWidth, root.minHeight, root.peerRects, root._areaSize(), root._guideOptions(altBypass));
            root._liveX = res.x;
            root._liveY = res.y;
            root._liveWidth = res.width;
            root._liveHeight = res.height;
            const col = CanvasGuides.findCollisions(res, root.peerRects, root.reservedRects, 0);
            root.activeGuidesChanged(res.guides);
            root.landingGhostChanged({
                x: res.x,
                y: res.y,
                width: res.width,
                height: res.height,
                colliding: col.colliding
            });
        }
        onReleased: {
            if (!root._resizing)
                return;
            root.beforeMutate();
            root._persist(root._liveX, root._liveY, root._liveWidth, root._liveHeight);
            root._resizing = false;
            root._clearFeedback();
        }
        onCanceled: root._cancelActiveGesture()
        onDoubleClicked: {
            root._resizing = false;
            root._clearFeedback();
            root.resetSizeToDefault();
        }

        Rectangle {
            x: parent.width - 12
            y: parent.height - 3
            width: 9
            height: 1
            color: Signal.palette.cue
        }

        Rectangle {
            x: parent.width - 3
            y: parent.height - 12
            width: 1
            height: 9
            color: Signal.palette.cue
        }

        Accessible.role: Accessible.Grip
        Accessible.name: qsTr("Resize %1").arg(root.displayName)
    }

    // Lazy inline Edit Handle Bar + dimension readout (zero idle cost).
    Loader {
        id: editBarLoader

        active: root.editing
        x: 0
        y: root.y < 36 ? root.height + 8 : -height - 8
        z: 1900

        sourceComponent: Row {
            spacing: Appearance.spacing.small

            Rectangle {
                height: 24
                width: dims.implicitWidth + 12
                radius: Appearance.rounding.small
                color: Signal.palette.lifted
                border.width: 1
                border.color: Signal.palette.ruleStrong

                StyledText {
                    id: dims

                    anchors.centerIn: parent
                    mono: true
                    font.pointSize: Appearance.font.size.small
                    color: Signal.palette.ink
                    text: `${Math.round(root.width)} × ${Math.round(root.height)} · ${Math.round(root.x)}, ${Math.round(root.y)}`
                }
            }

            ActionPill {
                glyph: "adjustments"
                accessibleName: qsTr("Widget style and inspector for %1").arg(root.displayName)
                active: root._inspectorOpen
                onActivated: root._inspectorOpen = !root._inspectorOpen
            }

            ActionPill {
                visible: Quickshell.screens.length > 1 && !root.deck
                glyph: root.userStyle?.screen === root.screenName ? "pinned" : "pin"
                accessibleName: root.userStyle?.screen === root.screenName ? qsTr("Show %1 on all monitors").arg(root.displayName) : qsTr("Pin %1 to this monitor").arg(root.displayName)
                active: root.userStyle?.screen === root.screenName
                onActivated: {
                    root.beforeMutate();
                    Config.plugins.setDesktopWidgetStyle(root.instanceKey, {
                        screen: root.userStyle?.screen === root.screenName ? "" : root.screenName
                    });
                }
            }

            ActionPill {
                visible: root.canDuplicate
                glyph: "copy"
                accessibleName: qsTr("Duplicate %1").arg(root.displayName)
                onActivated: root.duplicateRequested(root.entry)
            }

            ActionPill {
                glyph: "rotate"
                accessibleName: qsTr("Reset geometry for %1").arg(root.displayName)
                onActivated: root.resetGeometry()
            }

            ActionPill {
                visible: !root.deck
                glyph: "trash"
                accessibleName: root.instanceId !== "" ? qsTr("Remove copy of %1").arg(root.displayName) : qsTr("Hide %1").arg(root.displayName)
                onActivated: root.removeRequested(root.entry)
            }
        }
    }

    // Lazy per-widget appearance inspector popover (zero idle cost).
    Loader {
        id: inspectorLoader

        active: root.editing && root._inspectorOpen
        parent: root.area
        sourceComponent: DesktopWidgetInspector {
            instanceKey: root.instanceKey
            widgetKey: root.widgetKey
            widgetTitle: root.displayName
            screenName: root.screenName
            deck: root.deck
            anchorItem: root
            area: root.area
            surface: root.resolvedSurface
            opacityVal: root.look.opacity
            scaleVal: root.widgetScale
            accent: root.look.accent
            density: root.look.density
            variantId: root.variantId
            variants: Array.isArray(root.entry.variants) ? root.entry.variants : []
            locked: root.locked
            zOrder: root.deck ? 0 : (root.userStyle?.zOrder ?? 0)
            pinnedScreen: root.deck ? "" : (root.userStyle?.screen ?? "")
            canDuplicate: root.canDuplicate
            isExtraInstance: root.instanceId !== ""
            radiusVal: root.customRadius
            borderStyle: root.borderStyle
            shadowStyle: root.shadowStyle
            paddingVal: root.customPadding
            tintColor: root.tintColor
            showHeader: root.showHeader
            clickThrough: root.clickThrough
            wcagClamped: root.wcagClamped
            effectiveAlpha: root.surfaceAlpha
            onBeforeMutate: root.beforeMutate()
            onCloseRequested: root._inspectorOpen = false
            onDuplicateRequested: root.duplicateRequested(root.entry)
            onResetGeometryRequested: root.resetGeometry()
            onRemoveRequested: {
                root._inspectorOpen = false;
                root.removeRequested(root.entry);
            }
        }
    }

    component ResizeHandle: MouseArea {
        id: handle

        property var edgeMask: ({ left: false, right: false, top: false, bottom: false })
        property string showCornerTicks: ""
        property string accessibleName: ""
        property real _startX: 0
        property real _startY: 0
        property real _startW: 0
        property real _startH: 0
        property point _start: Qt.point(0, 0)

        visible: root.editing && root.resizable && !root.locked
        preventStealing: true

        onPressed: mouse => {
            root.forceActiveFocus();
            const p = mapToItem(root.area, mouse.x, mouse.y);
            handle._start = p;
            handle._startX = root.x;
            handle._startY = root.y;
            handle._startW = root.width;
            handle._startH = root.height;
            root._liveX = root.x;
            root._liveY = root.y;
            root._liveWidth = root.width;
            root._liveHeight = root.height;
            root._resizing = true;
        }
        onPositionChanged: mouse => {
            if (!root._resizing)
                return;
            const p = mapToItem(root.area, mouse.x, mouse.y);
            const altBypass = (mouse.modifiers & Qt.AltModifier) !== 0;
            const res = CanvasGuides.computeResizeGuides({
                x: handle._startX,
                y: handle._startY,
                width: handle._startW,
                height: handle._startH
            }, handle.edgeMask, p.x - handle._start.x, p.y - handle._start.y, root.minWidth, root.minHeight, root.peerRects, root._areaSize(), root._guideOptions(altBypass));
            root._liveX = res.x;
            root._liveY = res.y;
            root._liveWidth = res.width;
            root._liveHeight = res.height;
            const col = CanvasGuides.findCollisions(res, root.peerRects, root.reservedRects, 0);
            root.activeGuidesChanged(res.guides);
            root.landingGhostChanged({
                x: res.x,
                y: res.y,
                width: res.width,
                height: res.height,
                colliding: col.colliding
            });
        }
        onReleased: {
            if (!root._resizing)
                return;
            root.beforeMutate();
            root._persist(root._liveX, root._liveY, root._liveWidth, root._liveHeight);
            root._resizing = false;
            root._clearFeedback();
        }
        onCanceled: root._cancelActiveGesture()
        onDoubleClicked: {
            root._resizing = false;
            root._clearFeedback();
            root.resetSizeToDefault();
        }

        Rectangle {
            visible: handle.showCornerTicks !== ""
            x: handle.showCornerTicks === "ne" ? parent.width - 10 : 2
            y: handle.showCornerTicks === "sw" ? parent.height - 3 : 2
            width: 8
            height: 1
            color: Signal.palette.cue
        }

        Rectangle {
            visible: handle.showCornerTicks !== ""
            x: handle.showCornerTicks === "ne" ? parent.width - 3 : 2
            y: handle.showCornerTicks === "sw" ? parent.height - 10 : 2
            width: 1
            height: 8
            color: Signal.palette.cue
        }

        Accessible.role: Accessible.Grip
        Accessible.name: handle.accessibleName
    }

    component ActionPill: Rectangle {
        id: pill

        property string glyph: ""
        property string accessibleName: ""
        property bool active: false

        signal activated

        width: 24
        height: 24
        radius: Appearance.rounding.small
        color: pill.active ? Signal.palette.signal : pillArea.containsMouse ? Signal.palette.raised : Signal.palette.lifted
        border.width: 1
        border.color: pill.active ? Signal.palette.signal : Signal.palette.ruleStrong
        activeFocusOnTab: true

        Keys.onReturnPressed: event => {
            pill.activated();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            pill.activated();
            event.accepted = true;
        }
        Keys.onSpacePressed: event => {
            pill.activated();
            event.accepted = true;
        }

        Accessible.role: Accessible.Button
        Accessible.name: pill.accessibleName
        Accessible.onPressAction: pill.activated()

        Glyph {
            anchors.centerIn: parent
            name: pill.glyph
            size: Appearance.font.size.small
            color: pill.active ? Signal.palette.onSignal : Signal.palette.ink
        }

        FocusRing {
            radius: pill.radius + 2
        }

        MouseArea {
            id: pillArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pill.activated()
        }
    }
}
