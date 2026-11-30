import "modules"
import "modules/background" as Background
import "modules/bar" as BarMod
import "modules/bar/popouts" as Popouts
import "modules/companion" as CompanionMod
import "modules/controlcenter" as CC
import "modules/dashboard" as Dashboard
import "modules/dashboard/dash" as Dash
import "modules/lock" as LockMod
import "modules/plugins" as PluginsMod
import "modules/wallpaper" as WallpaperMod
import Hornero.PluginKit as Kit
import QtQuick
import QtQuick.Window
import Quickshell
import qs.components
import qs.components.filedialog
import qs.components.motion
import qs.components.widgets
import qs.config
import qs.services
import qs.utils

// Offscreen E2E multi-scene ShellRoot harness (MIT-licensed test code).
// Driven by E2E_SCENE (and optional E2E_* parameters); emits one `E2E_JSON {...}`
// line and optional PNG captures via stage.grabToImage().
ShellRoot {
    id: root

    readonly property string scene: Quickshell.env("E2E_SCENE") || "motion_probe"
    readonly property int sw: parseInt(Quickshell.env("HW") || "1920")
    readonly property int sh: parseInt(Quickshell.env("HH") || "1080")
    readonly property string outPng: Quickshell.env("E2E_OUT") || ""
    readonly property string outPng2: Quickshell.env("E2E_OUT2") || ""
    readonly property string popoutName: Quickshell.env("E2E_POPOUT") || ""
    readonly property string discoverQuery: Quickshell.env("E2E_QUERY") || "patagonia"
    readonly property string actionMode: Quickshell.env("E2E_ACTION") || ""
    readonly property string spriteBase: Quickshell.env("E2E_SPRITE_BASE") || ""
    readonly property string spriteFile: Quickshell.env("E2E_SPRITE_FILE") || ""

    property bool emitted: false

    function emitAndQuit(payload) {
        if (root.emitted)
            return;
        root.emitted = true;
        console.log("E2E_JSON " + JSON.stringify(payload));
        Qt.quit();
    }

    function grabAndEmit(targetItem, path, payload) {
        if (!path || !targetItem) {
            root.emitAndQuit(payload);
            return;
        }
        targetItem.grabToImage(function(res) {
            const saved = res.saveToFile(path);
            payload.savedPng = saved;
            root.emitAndQuit(payload);
        });
    }

    PersistentProperties {
        id: vis
        property bool dashboard: true
        property bool launcher: false
        property bool osd: false
        property bool sidebar: false
        property bool utilities: false
        reloadableId: "e2eVis"
    }

    PersistentProperties {
        id: dashState
        property int currentTab: 0
        property date currentDate: new Date()
        reloadableId: "e2eDashState"
    }

    FileDialog {
        id: dlgFacePicker
    }

    QtObject {
        id: fakeLock
        property var screen: null
        property bool unlocking: false
        property bool locked: false
        property LockMod.Pam pam: LockMod.Pam {}
        signal unlock()
    }

    CC.Session {
        id: ccSession
    }

    // Load PluginHost only when plugins_companions or negative_probe needs it
    Loader {
        id: pluginHostLoader
        active: root.scene === "plugins_companions" || root.scene === "negative_probe"
        sourceComponent: Component {
            PluginsMod.PluginHost {}
        }
    }

    Window {
        id: win
        visible: true
        width: root.sw
        height: root.sh
        color: Signal.palette.ground

        Item {
            id: stage
            anchors.fill: parent

            // ── Scene: motion_probe ───────────────────────────────────────
            Item {
                id: motionBox
                visible: root.scene === "motion_probe"
                anchors.fill: parent

                AnimatedNumber {
                    id: animNum
                    value: 42
                }
                CrossfadeImage {
                    id: xfImg
                    width: 64
                    height: 64
                }
                TactileLayer {
                    id: tactile
                    width: 64
                    height: 32
                }
                Kit.UiButton {
                    id: kitBtn
                    text: "Signal"
                }
            }

            // ── Scene: theme_surface ──────────────────────────────────────
            Loader {
                id: themeLoader
                anchors.fill: parent
                active: root.scene === "theme_surface"
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent
                        Rectangle {
                            anchors.fill: parent
                            color: Signal.palette.ground
                        }
                        Popouts.Wrapper {
                            id: themePopouts
                            screen: Quickshell.screens[0]
                            bounds: Qt.rect(0, 0, root.sw, root.sh)
                            reserved: ({ top: 40, bottom: 0, left: 0, right: 0 })
                        }
                        BarMod.Bar {
                            id: themeBar
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 40
                            screen: Quickshell.screens[0]
                            visibilities: vis
                            popouts: themePopouts
                            spec: Config.bar.barsFor("")[0] ?? ({
                                "edge": "top",
                                "style": "attached",
                                "thickness": 40,
                                "margin": 0,
                                "density": "values",
                                "groups": { "start": [{ "id": "logo", "enabled": true }], "center": [{ "id": "clock", "enabled": true }], "end": [{ "id": "statusIcons", "enabled": true }] }
                            })
                        }
                        Dashboard.Content {
                            id: themeDash
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 40, implicitWidth)
                            height: Math.min(parent.height - 100, implicitHeight)
                            visibilities: vis
                            state: dashState
                            facePicker: dlgFacePicker
                        }
                    }
                }
            }

            // ── Scene: bar_matrix ─────────────────────────────────────────
            Loader {
                id: barMatrixLoader
                anchors.fill: parent
                active: root.scene === "bar_matrix"
                sourceComponent: Component {
                    Item {
                        id: bmRoot
                        anchors.fill: parent
                        readonly property var specs: Config.bar.barsFor("")
                        property alias barRep: barRepeater
                        property alias popWrap: popoutWrapper
                        property alias slabTrig: triggerRect
                        property alias barSlab: slabItem

                        Rectangle {
                            anchors.fill: parent
                            color: Signal.palette.ground
                        }
                        Rectangle {
                            id: slabItem
                            color: "transparent"
                            readonly property var s0: bmRoot.specs[0]
                            readonly property bool vert: s0 ? (s0.edge === "left" || s0.edge === "right") : false
                            readonly property int th: s0 ? Density.thickness(s0.thickness) : 40
                            readonly property int mg: s0 && s0.style !== "attached" ? s0.margin : 0
                            x: s0 && s0.edge === "right" ? root.sw - th - mg : mg
                            y: s0 && s0.edge === "bottom" ? root.sh - th - mg : mg
                            width: vert ? th : root.sw - mg * 2
                            height: vert ? root.sh - mg * 2 : th
                        }
                        Popouts.Wrapper {
                            id: popoutWrapper
                            screen: Quickshell.screens[0]
                            bounds: Qt.rect(0, 0, root.sw, root.sh)
                            reserved: {
                                const s = bmRoot.specs[0];
                                const th = s ? Density.thickness(s.thickness) + (s.style === "attached" ? 0 : s.margin) : 40;
                                return {
                                    top: s && s.edge === "top" ? th : 0,
                                    bottom: s && s.edge === "bottom" ? th : 0,
                                    left: s && s.edge === "left" ? th : 0,
                                    right: s && s.edge === "right" ? th : 0
                                };
                            }
                        }
                        Repeater {
                            id: barRepeater
                            model: bmRoot.specs
                            delegate: Item {
                                id: barHost
                                required property var modelData
                                property alias bar: theBar
                                readonly property bool vert: modelData.edge === "left" || modelData.edge === "right"
                                readonly property int th: Density.thickness(modelData.thickness) + (modelData.style === "attached" ? 0 : modelData.margin)
                                x: modelData.edge === "right" ? root.sw - th : 0
                                y: modelData.edge === "bottom" ? root.sh - th : 0
                                width: vert ? th : root.sw
                                height: vert ? root.sh : th
                                BarMod.Bar {
                                    id: theBar
                                    anchors.fill: parent
                                    screen: Quickshell.screens[0]
                                    visibilities: vis
                                    popouts: popoutWrapper
                                    spec: barHost.modelData
                                }
                            }
                        }
                        Rectangle {
                            id: triggerRect
                            width: 32
                            height: 28
                            color: Signal.palette.raised
                            x: {
                                const s = bmRoot.specs[0];
                                if (!s) return 100;
                                if (s.edge === "right") return root.sw - 36;
                                if (s.edge === "left") return 4;
                                return root.sw * 0.65;
                            }
                            y: {
                                const s = bmRoot.specs[0];
                                if (!s) return 4;
                                if (s.edge === "bottom") return root.sh - 34;
                                if (s.edge === "top") return 4;
                                return root.sh * 0.3;
                            }
                        }
                    }
                }
            }

            // ── Scene: wallpaper_gallery ──────────────────────────────────
            Loader {
                id: wallpaperLoader
                anchors.fill: parent
                active: root.scene === "wallpaper_gallery"
                sourceComponent: Component {
                    Item {
                        id: wpRoot
                        anchors.fill: parent
                        property alias bgWall: bgWallpaper
                        property alias gallery: wpGallery
                        Background.Wallpaper {
                            id: bgWallpaper
                            anchors.fill: parent
                        }
                        WallpaperMod.WallpaperGalleryWindow {
                            id: wpGallery
                            anchors.fill: parent
                            hostScreenName: Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
                        }
                    }
                }
            }

            // ── Scene: living_panels ──────────────────────────────────────
            Loader {
                id: livingLoader
                anchors.fill: parent
                active: root.scene === "living_panels"
                sourceComponent: Component {
                    Item {
                        id: lpRoot
                        anchors.fill: parent
                        property alias radar: radarOrbit
                        property alias liquid: liquidGauge
                        property alias vinyl: vinylDisc
                        property alias orbital: orbitalClock
                        readonly property var perf: perfTabLoader.item
                        readonly property var audioPane: audioPaneLoader.item
                        readonly property var capturePane: capturePaneLoader.item
                        readonly property var displaysPane: displaysPaneLoader.item
                        readonly property var exploreView: exploreViewLoader.item
                        readonly property var flightRail: flightRailLoader.item
                        readonly property var lockContent: lockContentLoader.item

                        RadarOrbit {
                            id: radarOrbit
                            width: 140
                            height: 140
                            scanning: true
                            nodes: [
                                { angle: 30, distance: 0.4, active: true, color: Signal.palette.signal, label: "Headphones" },
                                { angle: 160, distance: 0.75, active: false, color: Signal.palette.cue, label: "Keyboard" }
                            ]
                        }
                        LiquidGauge {
                            id: liquidGauge
                            x: 160
                            width: 72
                            height: 72
                            value: 0.65
                        }
                        VinylDisc {
                            id: vinylDisc
                            x: 250
                            width: 120
                            height: 120
                            playing: true
                            spinEnabled: true
                        }
                        OrbitalClockWeather {
                            id: orbitalClock
                            x: 390
                            width: 300
                        }
                        Loader {
                            id: perfTabLoader
                            y: 160
                            width: 600
                            height: 360
                            Component.onCompleted: setSource("modules/dashboard/Performance.qml", {})
                        }
                        Item {
                            x: 620
                            y: 160
                            width: 480
                            height: 360
                            Loader {
                                id: audioPaneLoader
                                anchors.fill: parent
                                Component.onCompleted: setSource("modules/controlcenter/audio/AudioPane.qml", { session: ccSession })
                            }
                        }
                        Item {
                            x: 620
                            y: 530
                            width: 480
                            height: 240
                            Loader {
                                id: capturePaneLoader
                                anchors.fill: parent
                                Component.onCompleted: setSource("modules/controlcenter/capture/CapturePane.qml", { session: ccSession })
                            }
                        }
                        Item {
                            x: 10
                            y: 530
                            width: 580
                            height: 240
                            Loader {
                                id: displaysPaneLoader
                                anchors.fill: parent
                                Component.onCompleted: setSource("modules/controlcenter/displays/DisplaysPane.qml", { session: ccSession })
                            }
                        }
                        Loader {
                            id: exploreViewLoader
                            x: 720
                            width: 420
                            height: 150
                            Component.onCompleted: setSource("modules/welcome/views/ExploreView.qml", {})
                        }
                        Loader {
                            id: flightRailLoader
                            x: 1150
                            Component.onCompleted: setSource("modules/welcome/components/FlightRail.qml", { currentScene: "arrival", sceneIndex: 0 })
                        }
                        Loader {
                            id: lockContentLoader
                            x: 1150
                            y: 160
                            width: 400
                            height: 260
                            Component.onCompleted: setSource("modules/lock/Content.qml", { lock: fakeLock })
                        }
                    }
                }
            }

            // ── Scene: panel_* (isolated Tier 1 per-subsystem probes) ─────
            Item {
                id: panelStage
                anchors.fill: parent
                visible: root.scene.indexOf("panel_") === 0

                Loader {
                    id: panelMainLoader
                    width: root.scene === "panel_displays" ? 580 : (root.scene === "panel_perf" ? 600 : (root.scene === "panel_audio" || root.scene === "panel_capture" ? 480 : (root.scene === "panel_welcome" ? 420 : 400)))
                    height: root.scene === "panel_perf" || root.scene === "panel_audio" ? 360 : (root.scene === "panel_lock" ? 260 : (root.scene === "panel_displays" || root.scene === "panel_capture" ? 240 : 150))
                    active: root.scene === "panel_lock" || root.scene === "panel_welcome" || root.scene === "panel_audio" || root.scene === "panel_displays" || root.scene === "panel_perf" || root.scene === "panel_capture"
                    function loadPanel() {
                        if (!active)
                            return;
                        if (root.scene === "panel_lock")
                            setSource("modules/lock/Content.qml", { lock: fakeLock });
                        else if (root.scene === "panel_welcome")
                            setSource("modules/welcome/views/ExploreView.qml", {});
                        else if (root.scene === "panel_audio")
                            setSource("modules/controlcenter/audio/AudioPane.qml", { session: ccSession });
                        else if (root.scene === "panel_displays")
                            setSource("modules/controlcenter/displays/DisplaysPane.qml", { session: ccSession });
                        else if (root.scene === "panel_perf")
                            setSource("modules/dashboard/Performance.qml", {});
                        else if (root.scene === "panel_capture")
                            setSource("modules/controlcenter/capture/CapturePane.qml", { session: ccSession });
                    }
                    Component.onCompleted: loadPanel()
                    onActiveChanged: loadPanel()
                }

                Loader {
                    id: panelRailLoader
                    x: 440
                    active: root.scene === "panel_welcome"
                    function loadRail() {
                        if (active)
                            setSource("modules/welcome/components/FlightRail.qml", { currentScene: "arrival", sceneIndex: 0 });
                    }
                    Component.onCompleted: loadRail()
                    onActiveChanged: loadRail()
                }

                Loader {
                    id: panelWidgetsLoader
                    anchors.fill: parent
                    active: root.scene === "panel_widgets" || root.scene === "panel_orbital"
                    sourceComponent: Component {
                        Item {
                            anchors.fill: parent
                            property alias radar: pRadar
                            property alias liquid: pLiquid
                            property alias vinyl: pVinyl
                            property alias orbital: pOrbital

                            RadarOrbit {
                                id: pRadar
                                width: 140
                                height: 140
                                scanning: true
                                nodes: [
                                    { angle: 30, distance: 0.4, active: true, color: Signal.palette.signal, label: "Headphones" },
                                    { angle: 160, distance: 0.75, active: false, color: Signal.palette.cue, label: "Keyboard" }
                                ]
                            }
                            LiquidGauge {
                                id: pLiquid
                                x: 160
                                width: 72
                                height: 72
                                value: 0.65
                            }
                            VinylDisc {
                                id: pVinyl
                                x: 250
                                width: 120
                                height: 120
                                playing: true
                                spinEnabled: true
                            }
                            OrbitalClockWeather {
                                id: pOrbital
                                x: 390
                                width: 300
                            }
                        }
                    }
                }
            }

            // ── Scene: plugins_companions ─────────────────────────────────
            Loader {
                id: pluginsLoader
                anchors.fill: parent
                active: root.scene === "plugins_companions"
                sourceComponent: Component {
                    Item {
                        id: pcRoot
                        anchors.fill: parent
                        property alias dashCards: pDashCards
                        property alias compPlayer: cPlayer

                        Rectangle {
                            anchors.fill: parent
                            color: Signal.palette.panel
                        }
                        Row {
                            id: pBarWidgetsRow
                            property alias barWidgets: pBarWidgets
                            PluginsMod.PluginBarWidgets {
                                id: pBarWidgets
                                vertical: false
                                edge: "top"
                                screenName: "eDP-1"
                            }
                        }
                        PluginsMod.PluginDashboardCards {
                            id: pDashCards
                            y: 50
                            width: 720
                            height: 320
                        }
                        CompanionMod.CompanionFramePlayer {
                            id: cPlayer
                            x: 20
                            y: 400
                            width: 128
                            height: 128
                            reducedMotion: Appearance.anim.reduced
                            basePath: root.spriteBase || "/nonexistent"
                            definition: root.spriteFile ? ({
                                "id": "e2e-companion",
                                "defaultSkin": "default",
                                "canvas": { "width": 32, "height": 32, "pixelArt": true },
                                "skins": {
                                    "default": {
                                        "accessories": [],
                                        "animations": {
                                            "idle": {
                                                "loop": true,
                                                "reducedMotionFrame": 0,
                                                "frames": [
                                                    { "ms": 120, "layers": [root.spriteFile] },
                                                    { "ms": 120, "layers": [root.spriteFile] }
                                                ]
                                            }
                                        }
                                    }
                                }
                            }) : null
                        }
                    }
                }
            }

            // ── Scene: compositor_parity ──────────────────────────────────
            Loader {
                id: compLoader
                anchors.fill: parent
                active: root.scene === "compositor_parity"
                sourceComponent: Component {
                    Item {
                        id: cpRoot
                        anchors.fill: parent
                        property alias bg: cpBg
                        Background.Wallpaper {
                            id: cpBg
                            x: 400
                            y: 300
                            width: 400
                            height: 300
                        }
                    }
                }
            }
        }
    }

    function collectBarAudit() {
        const bm = barMatrixLoader.item;
        if (!bm)
            return { bars: [], issues: [] };
        const issues = [];
        const bars = [];
        for (let b = 0; b < bm.barRep.count; b++) {
            const host = bm.barRep.itemAt(b);
            const bar = host ? host.bar : null;
            if (!bar)
                continue;
            const rs = [];
            for (const l of bar.entryLoaders) {
                if (!l || !l.visible || !l.item || l.width <= 0 || l.height <= 0)
                    continue;
                const p = l.mapToItem(stage, 0, 0);
                rs.push({ id: l.id, x: p.x, y: p.y, w: l.width, h: l.height, iw: l.item.width, ih: l.item.height });
            }
            for (let i = 0; i < rs.length; i++) {
                const a = rs[i];
                if (a.x < -0.5 || a.y < -0.5 || a.x + a.w > root.sw + 0.5 || a.y + a.h > root.sh + 0.5)
                    issues.push({ bar: b, kind: "offscreen", a: a.id });
                for (let j = i + 1; j < rs.length; j++) {
                    const c = rs[j];
                    const ox = Math.min(a.x + a.w, c.x + c.w) - Math.max(a.x, c.x);
                    const oy = Math.min(a.y + a.h, c.y + c.h) - Math.max(a.y, c.y);
                    if (ox > 1 && oy > 1)
                        issues.push({ bar: b, kind: "overlap", a: a.id, b: c.id });
                }
                if (a.iw - a.w > 1 || a.ih - a.h > 1)
                    issues.push({ bar: b, kind: "overflow", a: a.id, iw: Math.round(a.iw), w: Math.round(a.w) });
            }
            bars.push({ edge: bar.edge, style: bar.style, thickness: bar.spec.thickness, width: host.width, height: host.height, count: rs.length });
        }
        return { bars: bars, issues: issues };
    }

    function runSceneDriver() {
        const s = root.scene;
        if (s === "motion_probe") {
            const payload = {
                scene: s,
                motionProfile: Appearance.anim.motionProfile,
                effectiveLevel: Appearance.anim.effectiveLevel,
                reduced: Appearance.anim.reduced,
                spatial: Appearance.anim.spatial,
                morph: Choreography.morph,
                stagger: Choreography.stagger,
                profileScale: Appearance.anim.profileScale,
                ambientIntensity: Appearance.anim.ambientIntensity,
                themeTransitionMs: Appearance.anim.themeTransitionMs,
                wallpaperRevealMs: Appearance.anim.wallpaperRevealMs,
                curveStyle: Appearance.anim.curves.style,
                settleOvershoot: Appearance.anim.curves.settleOvershoot,
                settleFastOvershoot: Appearance.anim.curves.settleFastOvershoot,
                fadeMs: Choreography.fade,
                choreoEff100: Choreography.effectiveDuration(100, false),
                choreoEffReduced: Choreography.effectiveDuration(100, true),
                choreoTravel24: Choreography.effectiveTravel(24, false),
                choreoTravelReduced: Choreography.effectiveTravel(24, true),
                trail100: Choreography.trail(100),
                rowDelay2: Choreography.rowDelay(2, 24, 8),
                kitReduced: Kit.Theme.reducedMotion,
                kitMotionLevel: Kit.Theme.motionLevel,
                kitDurationShort: Kit.Theme.duration("short")
            };
            root.emitAndQuit(payload);
            return;
        }

        if (s === "theme_surface") {
            const payload = {
                scene: s,
                themeId: Signal.themeId,
                themeMode: Signal.themeMode,
                light: Signal.light,
                highContrast: Config.appearance.highContrast,
                ground: String(Signal.palette.ground),
                base: String(Signal.palette.base),
                panel: String(Signal.palette.panel),
                ink: String(Signal.palette.ink),
                signal: String(Signal.palette.signal),
                ruleStrong: String(Signal.palette.ruleStrong),
                isChromatic: Signal.chromatic !== null
            };
            root.grabAndEmit(stage, root.outPng, payload);
            return;
        }

        if (s === "bar_matrix") {
            const bm = barMatrixLoader.item;
            if (root.popoutName !== "" && bm) {
                const firstSpec = bm.specs[0] ?? { edge: "top", style: "attached", thickness: 40, margin: 0, backdrop: "solid" };
                bm.popWrap.openFor(root.popoutName, bm.slabTrig, {
                    edge: firstSpec.edge,
                    style: firstSpec.style,
                    thickness: Density.thickness(firstSpec.thickness),
                    margin: firstSpec.margin,
                    floating: firstSpec.style !== "attached",
                    clear: firstSpec.backdrop === "clear",
                    item: bm.barSlab
                }, "click");
                popoutFinishTimer.start();
                return;
            }
            const audit = root.collectBarAudit();
            root.grabAndEmit(stage, root.outPng, {
                scene: s,
                sw: root.sw,
                sh: root.sh,
                densityFactor: Density.factor,
                bars: audit.bars,
                issues: audit.issues
            });
            return;
        }

        if (s === "wallpaper_gallery") {
            const wp = wallpaperLoader.item;
            const g = wp.gallery;
            const initialCalls = {
                sourceTab: g.sourceTab,
                discoverLoading: g.discoverLoading,
                localCount: g.localItems.length,
                gridMode: g.gridMode,
                transition: Config.background.wallpaperTransition,
                origin: Config.background.wallpaperTransitionOrigin,
                current: Wallpapers.actualCurrent
            };
            if (root.actionMode === "grid_and_nav") {
                g.gridMode = true;
                const beforeSel = g.selectedIndex;
                g.moveSelection(1);
                const afterSel = g.selectedIndex;
                g.toggleSelectedFavorite();
                const favCount = Wallpapers.favorites.length;
                g.cycleTransition();
                const nextTransition = Config.background.wallpaperTransition;
                if (g.localItems.length > 1) {
                    const target = g.localItems[1].path;
                    g.applyPathWithOrigin(target, 0.25, 0.75);
                }
                wpFinishTimer.payload = {
                    scene: s,
                    action: root.actionMode,
                    initial: initialCalls,
                    gridModeAfter: g.gridMode,
                    beforeSel: beforeSel,
                    afterSel: afterSel,
                    favCount: favCount,
                    nextTransition: nextTransition,
                    appliedCurrent: Wallpapers.actualCurrent,
                    originX: Wallpapers.transitionOriginX,
                    originY: Wallpapers.transitionOriginY,
                    shaderModeIdx: wp.bgWall.transitionModeIndex
                };
                wpFinishTimer.start();
                return;
            }
            if (root.actionMode === "filter_4k") {
                Wallpapers.probeResolutions();
                wpFilterWait.initial = initialCalls;
                wpFilterWait.start();
                return;
            }
            if (root.actionMode === "clamp_origin") {
                const pt = g.normalizedOrigin(-120, 4000);
                if (g.localItems.length > 0)
                    g.activateEntry(g.localItems[0], -120, 4000);
                root.emitAndQuit({
                    scene: s,
                    action: root.actionMode,
                    ptX: pt.x,
                    ptY: pt.y,
                    originX: Wallpapers.transitionOriginX,
                    originY: Wallpapers.transitionOriginY
                });
                return;
            }
            if (root.actionMode === "download_fail") {
                g.sourceTab = "discover";
                g.startRemoteDownload({ url: "https://example.invalid/bad.png" }, 0.5, 0.5);
                wpDownloadWait.start();
                return;
            }
            if (root.actionMode === "discover_cancel") {
                g.sourceTab = "discover";
                g.submitDiscover(root.discoverQuery);
                discoverRetryTimer.seq1 = g._discoverSeq;
                discoverRetryTimer.initial = initialCalls;
                discoverRetryTimer.start();
                return;
            }
            if (root.actionMode === "discover_run") {
                g.sourceTab = "discover";
                g.submitDiscover(root.discoverQuery);
                wpDiscoverWait.seq1 = g._discoverSeq;
                wpDiscoverWait.initial = initialCalls;
                wpDiscoverWait.start();
                return;
            }
            root.grabAndEmit(stage, root.outPng, {
                scene: s,
                initial: initialCalls,
                current: Wallpapers.actualCurrent,
                shaderModeIdx: wp.bgWall.transitionModeIndex
            });
            return;
        }

        if (s === "living_panels") {
            const lp = livingLoader.item;
            if (root.actionMode === "displays_confirm" || root.actionMode === "displays_rollback") {
                const outName = lp.displaysPane.visualOutputs.length > 0 ? lp.displaysPane.visualOutputs[0].name : "eDP-1";
                lp.displaysPane.applyOutputConfig(outName, { scale: 1.5 }, "E2E scale");
                displaysWait.mode = root.actionMode;
                displaysWait.start();
                return;
            }
            if (root.actionMode === "displays_refuse_last") {
                const outName = lp.displaysPane.visualOutputs.length > 0 ? lp.displaysPane.visualOutputs[0].name : "eDP-1";
                lp.displaysPane.applyOutputConfig(outName, { disabled: true }, "Disable last");
                root.emitAndQuit({
                    scene: s,
                    action: root.actionMode,
                    safetyActive: lp.displaysPane.safetyActive,
                    actionText: lp.displaysPane.actionText
                });
                return;
            }
            if (root.actionMode === "eq_apply_studio") {
                lp.audioPane.eqStudioGuarded = true;
                lp.audioPane.eqBypass = true;
                lp.audioPane.eqBackend = "horneroctl";
                lp.audioPane.applyEqPreset("Bass Boost");
                lp.audioPane.applyEqNow();
                eqWait.start();
                return;
            }
            if (root.actionMode === "capture_ocr") {
                lp.capturePane.runAction(["horneroctl", "--json", "capture", "ocr"]);
                captureWait.start();
                return;
            }
            if (root.actionMode === "liquid_clamp") {
                lp.liquid.valueModified.connect(function(nv) { lp.liquid.value = nv; });
                lp.liquid._commitValue(1.5);
                const highVal = lp.liquid.value;
                lp.liquid._commitValue(-0.5);
                const lowVal = lp.liquid.value;
                root.emitAndQuit({
                    scene: s,
                    action: root.actionMode,
                    highVal: highVal,
                    lowVal: lowVal
                });
                return;
            }
            lp.liquid.forceActiveFocus();
            const beforeVol = lp.liquid.value;
            lp.liquid.valueModified.connect(function(nv) { lp.liquid.value = nv; });
            lp.liquid._commitValue(beforeVol + 0.1);
            const afterVol = lp.liquid.value;
            const beforeOrbit = lp.orbital.orbitalActive;
            lp.orbital.userLinearOverride = true;
            const afterLinear = lp.orbital.orbitalActive;
            lp.radar.scanning = false;
            const radarStopped = !lp.radar.scanning;
            lp.vinyl.playing = false;
            const vinylStopped = !lp.vinyl.shouldSpin;
            lp.perf.viewMode = "bars";
            lp.perf.sampleWindow = 15;
            root.grabAndEmit(stage, root.outPng, {
                scene: s,
                radarNodes: lp.radar.nodes.length,
                radarStopped: radarStopped,
                liquidBefore: beforeVol,
                liquidAfter: afterVol,
                liquidWaveInReduced: Appearance.anim.reduced ? lp.liquid.waveActive : null,
                vinylStopped: vinylStopped,
                orbitalBefore: beforeOrbit,
                orbitalAfterLinear: afterLinear,
                perfViewMode: lp.perf.viewMode,
                perfWindow: lp.perf.sampleWindow,
                eqPresets: lp.audioPane.eqPresetNames.length,
                eqFreqs: lp.audioPane.eqFrequencies.length,
                eqStudioGuard: lp.audioPane.eqStudioGuarded,
                userTessdata: lp.capturePane.userTessdataDir,
                exploreCount: lp.exploreView.explorerModules.length,
                flightScene: lp.flightRail.currentScene,
                displaysCount: lp.displaysPane.visualOutputs.length,
                lockVisible: lp.lockContent.visible
            });
            return;
        }

        if (s === "plugins_companions") {
            pluginsWait.start();
            return;
        }

        if (s === "compositor_parity") {
            const cp = compLoader.item;
            const origin = cp.bg._resolveOrigin();
            root.emitAndQuit({
                scene: s,
                backendId: Compositor.backendId,
                isHyprland: Compositor.isHyprland,
                isNiri: Compositor.isNiri,
                connected: Compositor.connected,
                focusedOutputName: Compositor.focusedOutputName,
                activeWindowAppId: Compositor.activeWindowAppId,
                hasScreencastSession: Compositor.hasScreencastSession,
                hasActiveScreencast: Compositor.hasActiveScreencast,
                niriWorkspacesCount: (Niri.workspaces ?? []).length,
                niriOutputsCount: Object.keys(Niri.outputs ?? {}).length,
                capabilities: Compositor.capabilities,
                resolvedOrigin: origin
            });
            return;
        }

        if (s === "negative_probe") {
            Wallpapers.applyPointerFromFileView(Paths.wallpaperPointer);
            const selfRefPointer = Wallpapers.actualCurrent;
            const calEmpty = CalendarEvents.eventsForDate(new Date()).length;
            const lyricsBefore = Lyrics.currentLineIndex;
            const st = Plugins.status();
            root.emitAndQuit({
                scene: s,
                motionProfile: Appearance.anim.motionProfile,
                curveStyle: Appearance.anim.curves.style,
                themeId: Signal.themeId,
                selfRefCleared: selfRefPointer !== Paths.wallpaperPointer,
                calEmpty: calEmpty,
                lyricsBefore: lyricsBefore,
                pluginsDiscovered: st.discovered,
                pluginCount: st.count,
                pluginFailed: st.failed,
                pluginLoaded: st.loaded
            });
            return;
        }

        if (s === "glow_budget") {
            const limit = Experience.glowLimit;
            const heldBefore = Experience.glowHeld;
            const a1 = Experience.acquireGlow("e2e-slot-1", 0);
            const a2 = Experience.acquireGlow("e2e-slot-2", 0);
            const a3 = Experience.acquireGlow("e2e-slot-3", 0);
            const a4Denied = Experience.acquireGlow("e2e-slot-4", 0);
            Experience.releaseGlow("e2e-slot-3");
            const reserveDenied = Experience.acquireGlow("e2e-reserve", 1);
            const afterRelease = Kit.ExperienceBridge.acquireGlow("e2e-bridge-slot", 0);
            const heldPeak = Experience.glowHeld;
            Experience.releaseGlow("e2e-slot-1");
            Experience.releaseGlow("e2e-slot-2");
            Kit.ExperienceBridge.releaseGlow("e2e-bridge-slot");
            root.emitAndQuit({
                scene: s,
                glowLimit: limit,
                bridgeGlowLimit: Kit.ExperienceBridge.glowLimit,
                heldBefore: heldBefore,
                a1: a1,
                a2: a2,
                a3: a3,
                a4Denied: a4Denied,
                reserveDenied: reserveDenied,
                afterRelease: afterRelease,
                heldPeak: heldPeak,
                heldAfterCleanup: Experience.glowHeld
            });
            return;
        }

        if (s === "panel_lock") {
            const item = panelMainLoader.item;
            root.grabAndEmit(stage, root.outPng, {
                scene: s,
                lockVisible: item ? item.visible : false
            });
            return;
        }

        if (s === "panel_welcome") {
            const ev = panelMainLoader.item;
            const fr = panelRailLoader.item;
            root.emitAndQuit({
                scene: s,
                exploreCount: ev ? ev.explorerModules.length : 0,
                flightScene: fr ? fr.currentScene : ""
            });
            return;
        }

        if (s === "panel_audio") {
            const ap = panelMainLoader.item;
            root.emitAndQuit({
                scene: s,
                eqPresets: ap ? ap.eqPresetNames.length : 0,
                eqFreqs: ap ? ap.eqFrequencies.length : 0,
                eqStudioGuard: ap ? ap.eqStudioGuarded : false
            });
            return;
        }

        if (s === "panel_displays") {
            const dp = panelMainLoader.item;
            root.emitAndQuit({
                scene: s,
                displaysCount: dp ? dp.visualOutputs.length : 0
            });
            return;
        }

        if (s === "panel_perf") {
            const pf = panelMainLoader.item;
            if (pf) {
                pf.viewMode = "bars";
                pf.sampleWindow = 15;
            }
            root.emitAndQuit({
                scene: s,
                perfViewMode: pf ? pf.viewMode : "",
                perfWindow: pf ? pf.sampleWindow : 0
            });
            return;
        }

        if (s === "panel_capture") {
            const cp = panelMainLoader.item;
            root.emitAndQuit({
                scene: s,
                userTessdata: cp ? cp.userTessdataDir : ""
            });
            return;
        }

        if (s === "panel_widgets") {
            const pw = panelWidgetsLoader.item;
            pw.liquid.forceActiveFocus();
            const beforeVol = pw.liquid.value;
            pw.liquid.valueModified.connect(function(nv) { pw.liquid.value = nv; });
            pw.liquid._commitValue(beforeVol + 0.1);
            const afterVol = pw.liquid.value;
            pw.radar.scanning = false;
            const radarStopped = !pw.radar.scanning;
            pw.vinyl.playing = false;
            const vinylStopped = !pw.vinyl.shouldSpin;
            root.emitAndQuit({
                scene: s,
                radarNodes: pw.radar.nodes.length,
                radarStopped: radarStopped,
                liquidBefore: beforeVol,
                liquidAfter: afterVol,
                liquidWaveInReduced: Appearance.anim.reduced ? pw.liquid.waveActive : null,
                vinylStopped: vinylStopped
            });
            return;
        }

        if (s === "panel_orbital") {
            const pw = panelWidgetsLoader.item;
            const beforeOrbit = pw.orbital.orbitalActive;
            pw.orbital.userLinearOverride = true;
            const afterLinear = pw.orbital.orbitalActive;
            root.emitAndQuit({
                scene: s,
                orbitalBefore: beforeOrbit,
                orbitalAfterLinear: afterLinear
            });
            return;
        }

        root.emitAndQuit({ scene: s, error: "unknown_scene" });
    }

    Timer {
        id: startTimer
        interval: root.scene === "compositor_parity" || root.scene === "plugins_companions" || root.scene === "negative_probe" ? 900 : 650
        running: true
        onTriggered: root.runSceneDriver()
    }

    Timer {
        id: popoutFinishTimer
        interval: 600
        repeat: false
        onTriggered: {
            const bm = barMatrixLoader.item;
            const audit = root.collectBarAudit();
            const pw = bm ? bm.popWrap : null;
            const geom = pw ? [pw.x, pw.y, pw.width, pw.height] : [0, 0, 0, 0];
            const insideScreen = pw ? (pw.x >= -0.5 && pw.y >= -0.5 && pw.x + pw.width <= root.sw + 0.5 && pw.y + pw.height <= root.sh + 0.5) : false;
            let popoutTexts = [];
            let batteryGaugeVisible = false;
            if (pw && pw.current) {
                const collectVisible = function(node) {
                    if (!node || !node.visible)
                        return;
                    if (typeof node.text === "string" && node.text.length > 0)
                        popoutTexts.push(node.text);
                    if ("shownLevel" in node && "low" in node)
                        batteryGaugeVisible = true;
                    const kids = node.children || [];
                    for (let i = 0; i < kids.length; i++)
                        collectVisible(kids[i]);
                };
                collectVisible(pw.current);
            }
            root.grabAndEmit(stage, root.outPng, {
                scene: root.scene,
                popout: root.popoutName,
                popoutVisible: pw ? (pw.visible && pw.hasCurrent && pw.shown) : false,
                popoutPhase: pw ? pw.phase : "",
                popoutGeom: geom,
                popoutInsideScreen: insideScreen,
                popoutTexts: popoutTexts,
                batteryGaugeVisible: batteryGaugeVisible,
                bars: audit.bars,
                issues: audit.issues
            });
        }
    }

    Timer {
        id: wpFinishTimer
        property var payload: ({})
        interval: 450
        repeat: false
        onTriggered: {
            const p = wpFinishTimer.payload;
            if (root.outPng && root.outPng2) {
                stage.grabToImage(function(res2) {
                    res2.saveToFile(root.outPng2);
                    root.emitAndQuit(p);
                });
            } else {
                root.grabAndEmit(stage, root.outPng, p);
            }
        }
    }

    Timer {
        id: discoverRetryTimer
        property int seq1: 0
        property var initial: ({})
        interval: 150
        repeat: false
        onTriggered: {
            const wp = wallpaperLoader.item;
            const g = wp ? wp.gallery : null;
            if (!g) {
                root.emitAndQuit({ scene: root.scene, error: "no_gallery" });
                return;
            }
            g.submitDiscover(root.discoverQuery + " retry");
            wpDiscoverWait.seq1 = discoverRetryTimer.seq1;
            wpDiscoverWait.initial = discoverRetryTimer.initial;
            wpDiscoverWait.start();
        }
    }

    Timer {
        id: pluginsWait
        property int ticks: 0
        interval: 120
        repeat: true
        onTriggered: {
            ticks++;
            const pc = pluginsLoader.item;
            const st = Plugins.status();
            const allSettled = st.discovered && st.plugins.every(p => p.state !== "pending");
            if (allSettled || ticks > 25) {
                stop();
                const payload = {
                    scene: root.scene,
                    discovered: st.discovered,
                    count: st.count,
                    loaded: st.loaded,
                    failed: st.failed,
                    kitLevel: st.kit.level,
                    kitCompatible: st.kit.compatible,
                    plugins: st.plugins.map(p => ({ id: p.id, state: p.state, trust: p.trust, detail: p.detail })),
                    companionPixelArt: pc && pc.compPlayer.definition ? pc.compPlayer.definition.canvas.pixelArt : false,
                    companionReducedMotion: pc ? pc.compPlayer.reducedMotion : false,
                    companionFrameIdx: pc ? pc.compPlayer.frameIndex : 0,
                    calendarHasEventsProp: typeof Kit.Calendar.hasEvents === "boolean",
                    calendarSyncStatus: Kit.Calendar.syncStatus
                };
                root.grabAndEmit(pc ? pc.compPlayer : stage, root.outPng, payload);
            }
        }
    }

    Timer {
        id: wpDiscoverWait
        property int seq1: 0
        property var initial: ({})
        property int ticks: 0
        interval: 150
        repeat: true
        onTriggered: {
            ticks++;
            const wp = wallpaperLoader.item;
            const g = wp ? wp.gallery : null;
            if (!g) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_gallery" });
                return;
            }
            if (!g.discoverLoading || ticks > 40) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: root.actionMode,
                    initial: wpDiscoverWait.initial,
                    seq1: wpDiscoverWait.seq1,
                    seq2: g._discoverSeq,
                    discoverError: g.discoverError,
                    resultCount: g.discoverResults.length,
                    lastQuery: g.lastDiscoverQuery,
                    results: g.discoverResults
                });
            }
        }
    }

    Timer {
        id: wpFilterWait
        property var initial: ({})
        property int ticks: 0
        interval: 150
        repeat: true
        onTriggered: {
            ticks++;
            const wp = wallpaperLoader.item;
            const g = wp ? wp.gallery : null;
            if (!g) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_gallery" });
                return;
            }
            if (Object.keys(Wallpapers.resolutionMap).length >= 4 || ticks > 25) {
                stop();
                const allCount = g.localItems.length;
                g.resolutionFilter = "4k";
                const names4k = g.localItems.map(i => i.name);
                root.emitAndQuit({
                    scene: root.scene,
                    action: root.actionMode,
                    allCount: allCount,
                    count4k: names4k.length,
                    names4k: names4k,
                    resMapKeys: Object.keys(Wallpapers.resolutionMap).length
                });
            }
        }
    }

    Timer {
        id: wpDownloadWait
        property int ticks: 0
        interval: 150
        repeat: true
        onTriggered: {
            ticks++;
            const wp = wallpaperLoader.item;
            const g = wp ? wp.gallery : null;
            if (!g) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_gallery" });
                return;
            }
            if (g.downloadingUrl === "" || ticks > 30) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: root.actionMode,
                    downloadingUrl: g.downloadingUrl,
                    discoverError: g.discoverError
                });
            }
        }
    }

    Timer {
        id: displaysWait
        property string mode: ""
        property int ticks: 0
        property bool triggeredCountdown: false
        property int startedCountdown: -1
        interval: 120
        repeat: true
        onTriggered: {
            ticks++;
            const lp = livingLoader.item;
            const dp = lp ? lp.displaysPane : null;
            if (!dp) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_displays_pane" });
                return;
            }
            if (!triggeredCountdown && dp.safetyActive) {
                triggeredCountdown = true;
                startedCountdown = dp.countdownSeconds;
                if (mode === "displays_confirm") {
                    dp.confirmSafetyChanges();
                    stop();
                    root.emitAndQuit({
                        scene: root.scene,
                        action: mode,
                        startedCountdown: startedCountdown,
                        safetyAfter: dp.safetyActive,
                        actionText: dp.actionText
                    });
                    return;
                }
                dp.countdownSeconds = 1;
                return;
            }
            if (triggeredCountdown && !dp.safetyActive && (dp.actionText.indexOf("Reverted") >= 0 || ticks > 50)) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: mode,
                    startedCountdown: startedCountdown,
                    safetyAfter: dp.safetyActive,
                    actionText: dp.actionText
                });
                return;
            }
            if (ticks > 60) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: mode,
                    timeout: true,
                    triggeredCountdown: triggeredCountdown,
                    safetyActive: dp.safetyActive,
                    countdownSeconds: dp.countdownSeconds,
                    actionText: dp.actionText
                });
            }
        }
    }

    Timer {
        id: eqWait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            const lp = livingLoader.item;
            const ap = lp ? lp.audioPane : null;
            if (!ap) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_audio_pane" });
                return;
            }
            if (ap.eqStatusText !== "" && ap.eqStatusText.indexOf("staged") < 0 || ticks > 30) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: root.actionMode,
                    eqActivePreset: ap.eqActivePreset,
                    eqStudioGuarded: ap.eqStudioGuarded,
                    eqEffectiveBypass: ap.eqEffectiveBypass,
                    eqStatusText: ap.eqStatusText
                });
            }
        }
    }

    Timer {
        id: captureWait
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            const lp = livingLoader.item;
            const cp = lp ? lp.capturePane : null;
            if (!cp) {
                stop();
                root.emitAndQuit({ scene: root.scene, error: "no_capture_pane" });
                return;
            }
            if (!cp.busy && cp.actionText !== "Working…" && ticks > 2 || ticks > 30) {
                stop();
                root.emitAndQuit({
                    scene: root.scene,
                    action: root.actionMode,
                    busy: cp.busy,
                    actionText: cp.actionText,
                    userTessdata: cp.userTessdataDir
                });
            }
        }
    }
}
