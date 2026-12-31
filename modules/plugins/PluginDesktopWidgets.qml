pragma ComponentBehavior: Bound

import qs.components
import qs.components.motion
import qs.services
import qs.config
import Quickshell
import QtQuick

// Desktop widget host (PluginKit 3/8, RFC 0001 §5b): renders every enabled
// extension with an enabled desktop surface on this screen's desktop
// layer, each in its own DesktopWidgetFrame (own Loader, own geometry).
//
// Edit mode (Plugins.desktopEditing, `qs ipc call plugins editDesktop`,
// Control Center, or DeskMenu) always shows DesktopStudioHud — even when
// 0 widgets are on the desktop — plus smart alignment guides, a live
// collision/landing ghost, and the lazy searchable AddWidgetDrawer.
Item {
    id: root

    required property string screenName
    // Zones to keep clear, in this item's coordinates (the desktop clock).
    property var reserved: []

    property bool drawerOpen: false
    property var activeGuides: []
    property var landingGhost: null
    property var _undoSnapshot: null

    readonly property bool userSet: Experience.desktopWidgets === "user" && Experience.desktopWidgetsVisible
    readonly property bool deckWanted: Experience.instruments && Experience.desktopWidgetsVisible
    StableList {
        id: userStable

        source: root.userSet ? Plugins.desktopPlugins().filter(e => !e.pinnedScreen || e.pinnedScreen === root.screenName) : []
    }

    Connections {
        target: Plugins
        function onDesktopEditingChanged(): void {
            if (!Plugins.desktopEditing) {
                root.drawerOpen = false;
                root.activeGuides = [];
                root.landingGhost = null;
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

    function _captureUndoSnapshot(): void {
        const screenId = root.screenName || "default";
        if (root.deckWanted) {
            root._undoSnapshot = {
                kind: "deck",
                mode: Experience.mode,
                screen: screenId,
                saved: JSON.parse(JSON.stringify(Experience.deckSaved(root.screenName)))
            };
            return;
        }
        const source = Config.plugins.desktopWidgets && typeof Config.plugins.desktopWidgets === "object" ? Config.plugins.desktopWidgets : ({});
        const screenMap = source[screenId] && typeof source[screenId] === "object" ? source[screenId] : ({});
        root._undoSnapshot = {
            kind: "user",
            screen: screenId,
            saved: JSON.parse(JSON.stringify(screenMap))
        };
    }

    function resetLayout(): void {
        root._captureUndoSnapshot();
        if (root.deckWanted) {
            Experience.resetDeck(Experience.mode, root.screenName);
            return;
        }
        for (const widget of root.widgets)
            Config.plugins.resetDesktopWidgetGeometry(widget.instanceKey, root.screenName);
    }

    function autoArrange(): void {
        // Clearing saved custom coords lets deck.js cleanly reflow all widgets
        // around the desktop clock and Companion perch.
        root.resetLayout();
    }

    function undoLastLayoutChange(): void {
        const snap = root._undoSnapshot;
        if (!snap)
            return;
        if (snap.kind === "deck") {
            for (const pid of Object.keys(snap.saved))
                Experience.setDeckGeometry(snap.screen, pid, snap.saved[pid]);
        } else {
            for (const key of Object.keys(snap.saved))
                Config.plugins.setDesktopWidgetGeometry(key, snap.screen, snap.saved[key], true);
        }
        root._undoSnapshot = null;
    }

    function handleDuplicate(entry: var): void {
        if (!entry)
            return;
        const widgetKey = entry.widgetKey ?? entry.id;
        const count = Config.plugins.instancesOf(widgetKey).length + 2;
        const label = `${entry.widgetTitle || entry.name || entry.id} #${count}`;
        const newId = Config.plugins.addInstance(widgetKey, label, entry.instanceKey ?? widgetKey);
        if (newId !== "" && root.screenName !== "") {
            const newKey = Config.plugins.instanceKey(widgetKey, newId);
            Config.plugins.setDesktopWidgetStyle(newKey, {
                screen: root.screenName
            });
        }
    }

    function handleRemove(entry: var): void {
        if (!entry)
            return;
        if (entry.deck) {
            Experience.setDeckHidden(Experience.mode, entry.id, true);
            return;
        }
        const widgetKey = entry.widgetKey ?? entry.id;
        if (entry.instanceId && entry.instanceId !== "")
            Config.plugins.removeInstance(widgetKey, entry.instanceId);
        else
            Config.plugins.setDesktopWidgetEnabled(widgetKey, false);
    }

    Keys.onEscapePressed: event => {
        if (!Plugins.desktopEditing)
            return;
        if (root.drawerOpen)
            root.drawerOpen = false;
        else
            Plugins.setDesktopEditing(false);
        event.accepted = true;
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
            channel: index + 1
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
        canUndo: root._undoSnapshot !== null
        hostWidth: root.width

        onToggleDrawerRequested: root.drawerOpen = !root.drawerOpen
        onAutoArrangeRequested: root.autoArrange()
        onResetLayoutRequested: root.resetLayout()
        onUndoRequested: root.undoLastLayoutChange()
        onDoneRequested: Plugins.setDesktopEditing(false)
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
            onCloseRequested: root.drawerOpen = false
        }
    }
}
