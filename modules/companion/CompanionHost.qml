pragma ComponentBehavior: Bound

import "habitat.js" as Habitat
import "suppression.js" as Suppression
import qs.components
import qs.components.controls
import qs.components.motion
import qs.config
import qs.modules.companion
import qs.modules.controlcenter
import qs.modules.welcome
import qs.services
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// Companion overlay host: exactly ONE companion window on exactly one
// monitor (Variants over screens, a single delegate visible). Wires the
// store's behavior states to the animation player, hybrid frame-plus-
// transform motion (bob, takeoff/fly/landing, bounce), drag with
// monitor-aware persisted position, speech bubble, right-click menu,
// edge-summon peek/fly-in, sleep-after-idle, and every suppression
// input (session lock, fullscreen, game mode, area picker).
//
// Input-region safety: Overlay layer, Ignore exclusion, no keyboard
// focus except while the right-click menu is open (Escape dismissal),
// and a window sized to the sprite (plus bubble/menu only while
// open), so the companion never steals clicks or keyboard input.
// Disabled (CompanionStore.enabled == false) unloads every Javi
// window: zero surfaces, zero timers, zero cost. Generic companions
// are governed by their own per-instance enabled flag instead; a
// disabled generic instance likewise has no window at all.
Scope {
    id: root

    // WlSessionLock passed from shell.qml (Lock exposes it as `lock`).
    required property var lock

    readonly property bool hasFullscreen: Compositor.hasFullscreenOnFocusedOutput()

    // Session-lock suppression. The upstream `lockStateChanged` notify
    // covers the lock edge, but it does NOT fire when `locked` drops to
    // false on unlock (or when the compositor ends the lock), which
    // latched the suppression on forever (shell#652). The getter is
    // authoritative, so re-read it on the notify AND on a slow poll that
    // only runs while the flag is set (zero cost when unlocked). Note
    // there is no `lockedChanged` signal: a handler by that name never
    // fires.
    function syncLocked(): void {
        const step = Suppression.reconcileLock(CompanionStore.suppressLocked, root.lock);
        if (step.changed)
            CompanionStore.suppressLocked = step.flag;
    }

    Connections {
        target: root.lock
        function onLockStateChanged(): void {
            root.syncLocked();
        }
    }

    Timer {
        interval: Suppression.LOCK_POLL_MS
        running: CompanionStore.suppressLocked
        repeat: true
        onTriggered: root.syncLocked()
    }

    Component.onCompleted: root.syncLocked()

    Binding {
        target: CompanionStore
        property: "suppressFullscreen"
        value: root.hasFullscreen
    }

    Binding {
        target: CompanionStore
        property: "suppressGameMode"
        value: Experience.gaming
    }

    // Slow idle poll: sleep after a long idle. 30 s granularity keeps
    // the steady-state cost at zero (no per-frame work while idling).
    Timer {
        interval: 30000
        running: CompanionStore.enabled
        repeat: true
        onTriggered: CompanionStore.checkIdle()
    }

    // Reactions from real shell events. Each emitter owns its event;
    // reactions.js decides whether Javi shows it (mode, quiet hours,
    // cooldown, per-kind switch).
    Connections {
        target: Notifs

        function onReceived(critical: bool): void {
            CompanionReactions.react("notification", "shell", "");
        }
    }

    Connections {
        target: Experience

        function onModeChanged(): void {
            // The first state load is not a switch the user made.
            if (Experience.stateReady)
                CompanionReactions.react("mode.changed", "shell", "");
        }
    }

    // Radio (and the launcher's `>ai` row) hand a question that needs more
    // than a quick answer (an approval, a clarification, a blocked tool) to
    // the Workbench. The user asked for this by pressing "Open the
    // Workbench". The quick run was read-only (`--mode ask`): horneroctl
    // already denied its approval and the quick ask stopped it, so it can
    // never be approved (horneroctl refuses to approve a non-agent run).
    // notePayload records the request for display in the Workbench and
    // stages the question; the user then chooses to re-run it as an Agent
    // run, whose own approval card is where the decision is made. Nothing
    // is answered, approved or sent on the way.
    Connections {
        target: JaviRadio

        function onHandoffRequested(payload): void {
            assistantBridge.notePayload(payload);
            root.openWorkbench("");
        }
    }

    Connections {
        target: InlineAsk

        function onHandoffRequested(payload): void {
            assistantBridge.notePayload(payload);
            root.openWorkbench("");
        }
    }

    // Nest habitat hook (shell#634). When the habitat is in the tree it is
    // published as `root.habitat`; Radio then lights its radio LED and owns
    // the "radio" click action (the habitat skips its chat fallback while
    // radioHandlesNest is true). Without the habitat, `root.habitat` is
    // undefined and both bindings below are inert.
    readonly property bool radioHandlesNest: true

    Connections {
        target: root.habitat ?? null
        ignoreUnknownSignals: true

        function onActivated(action: string): void {
            if (action === "radio")
                JaviRadio.openFrom("nest");
        }
    }

    Binding {
        target: root.habitat ?? null
        property: "radioBusy"
        value: JaviRadio.busy
        when: (root.habitat ?? null) !== null
    }

    // Restart durability for the store (snapshot file I/O lives here,
    // never in the store itself).
    CompanionPersist {}

    // Hermes assistant bridge (slice 1): horneroctl-mediated ask/cancel.
    AssistantBridge {
        id: assistantBridge
    }

    // Veasel loopback bridge: stays completely inert unless Javi or an
    // enabled companion instance selects assistantBinding === "veasel".
    Binding {
        target: VeaselBridge
        property: "active"
        value: (CompanionStore.enabled && CompanionStore.assistantBinding === "veasel")
            || CompanionInstances.genericInstances.some(i => i.enabled && i.assistantBinding === "veasel")
    }

    Connections {
        target: VeaselBridge

        function onStatusChanged(companionState: string, reactionKind: string, bubble: string): void {
            if (CompanionStore.enabled && CompanionStore.assistantBinding === "veasel") {
                if (CompanionStore.isKnownState(companionState))
                    CompanionStore.requestState(companionState);
                if (reactionKind !== "")
                    CompanionReactions.react(reactionKind, "veasel", bubble);
                else if (bubble !== "" && !assistantBridge.chatOpen)
                    CompanionStore.say(bubble, 4500);
            }
            const anim = CompanionStore.animationFor(companionState);
            for (const inst of CompanionInstances.genericInstances) {
                if (inst.enabled && inst.assistantBinding === "veasel")
                    CompanionInstances.requestReaction(inst.id, anim, bubble);
            }
        }
    }

    // The habitat, for surfaces that bind to it (Javi Radio binds
    // `radioBusy` and handles the "radio" click action through this handle
    // and sets radioHandlesNest; see docs/COMPANION_NEST.md).
    readonly property var habitat: nestHabitat

    // The Nest as ambient chrome (its own Bottom-layer surface; see
    // NestHabitat.qml). Absent when hidden, in Gaming or not built yet.
    NestHabitat {
        id: nestHabitat

        bridge: assistantBridge
        onActivated: action => {
            if (action === "settings") {
                WindowFactory.create(null, {
                    pane: "companion"
                });
                return;
            }
            // "radio" belongs to Javi Radio when it is in the tree (it
            // declares radioHandlesNest on this host and connects to
            // habitat.activated); "workbench" opens the Workbench, and
            // anything else opens the conversation panel.
            if (action === "radio" && root.radioHandlesNest === true)
                return;
            if (action === "workbench") {
                root.openWorkbench("");
                return;
            }
            CompanionStore.summon();
            CompanionStore.forceVisible = true;
            assistantBridge.chatOpen = true;
        }
    }

    // Generic data-only companions (PluginKit 6). Javi above stays
    // the legacy flagship host; this renders only validated package
    // definitions and never package QML.
    DataCompanionHost {}

    Variants {
        model: CompanionStore.enabled ? Quickshell.screens : []

        PanelWindow {
            id: win

            required property ShellScreen modelData

            readonly property int sizePx: Math.round(128 * CompanionStore.effectiveSizeScale)
            readonly property int screenW: win.modelData?.width ?? 0
            readonly property int screenH: win.modelData?.height ?? 0
            readonly property bool screenKnown: Quickshell.screens.some(s => s.name === CompanionStore.screenName)
            readonly property string targetScreen: (CompanionStore.screenName !== "" && win.screenKnown) ? CompanionStore.screenName : (Compositor.focusedOutputName || (Quickshell.screens[0]?.name ?? ""))
            readonly property bool isMine: (win.modelData?.name ?? "") !== "" && win.modelData.name === win.targetScreen
            readonly property bool peekMode: CompanionStore.state === "peeking"
            readonly property bool menuOpen: menu.visible
            readonly property bool flipped: (win.px + win.sizePx / 2) > win.screenW / 2
            readonly property bool reducedMotion: Appearance.anim.reduced || CompanionStore.reducedMotion
            readonly property string resolvedTheme: CompanionStore.bubbleTheme === "auto" ? (Signal.light ? "light" : "dark") : CompanionStore.bubbleTheme

            onReducedMotionChanged: {
                if (win.reducedMotion) {
                    flyAnim.stop();
                    landAnim.stop();
                    flyOutAnim.stop();
                    sprite.scale = 1.0;
                    if (CompanionStore.state === "leaving") {
                        CompanionStore.requestState("hidden");
                    } else if (CompanionStore.state === "entering" || CompanionStore.state === "landing" || CompanionStore.state === "flying") {
                        win.syncFromStore();
                        CompanionStore.requestState("idle");
                        if (win.pendingSleep) {
                            CompanionStore.requestState("sleeping");
                            win.pendingSleep = false;
                        }
                    }
                }
            }

            // Spoken state for assistive tech (literal qsTr per state).
            readonly property string stateLabel: {
                switch (CompanionStore.state) {
                case "sleeping":
                    return qsTr("sleeping");
                case "talking":
                    return qsTr("talking");
                case "thinking":
                    return qsTr("thinking");
                case "listening":
                    return qsTr("listening");
                case "acting":
                    return qsTr("working");
                case "warning":
                case "error":
                    return qsTr("concerned");
                case "peeking":
                    return qsTr("peeking in from the edge");
                default:
                    return qsTr("resting");
                }
            }

            // Free position inside the screen, committed to the store
            // (as fractions + monitor name) on drag release.
            property int px: 0
            property int py: 0
            property real bobY: 0
            property bool dragging: false

            function clampPos(): void {
                win.px = Math.max(0, Math.min(win.px, win.screenW - win.sizePx));
                win.py = Math.max(0, Math.min(win.py, win.screenH - win.sizePx));
                win.updateMirror();
            }

            // Smart orientation: face the screen center. Hysteresis
            // (0.44/0.56) so a bird parked near the middle does not
            // flicker. Runs inside clampPos, the funnel for every
            // position change (drag, sync, fly-in/landing).
            property bool mirrored: false

            function updateMirror(): void {
                const c = (win.px + win.sizePx / 2) / Math.max(1, win.screenW);
                if (c > 0.56)
                    win.mirrored = true;
                else if (c < 0.44)
                    win.mirrored = false;
            }

            function syncFromStore(): void {
                if (win.dragging)
                    return;
                win.px = Math.round(CompanionStore.posX * win.screenW - win.sizePx / 2);
                win.py = Math.round(CompanionStore.posY * win.screenH - win.sizePx);
                win.clampPos();
            }

            function commitToStore(): void {
                if (!win.modelData || win.screenW <= 0 || win.screenH <= 0)
                    return;
                CompanionStore.posX = (win.px + win.sizePx / 2) / win.screenW;
                CompanionStore.posY = (win.py + win.sizePx) / win.screenH;
                CompanionStore.screenName = win.modelData.name ?? "";
                CompanionStore.markDirty();
            }

            // Cross-monitor drag: if the release point's global center
            // lands on another screen, adopt it so the companion can be
            // moved across the whole layout, not just its origin monitor.
            // Returns true when it committed (caller then skips
            // commitToStore, which would restore the old screen).
            function migrateScreen(): bool {
                if (!win.modelData)
                    return false;
                const gx = (win.modelData.x ?? 0) + win.px + win.sizePx / 2;
                const gy = (win.modelData.y ?? 0) + win.py + win.sizePx / 2;
                const curName = win.modelData.name ?? "";
                for (let i = 0; i < Quickshell.screens.length; ++i) {
                    const s = Quickshell.screens[i];
                    const sx = s.x ?? 0;
                    const sy = s.y ?? 0;
                    if (gx >= sx && gx < sx + s.width && gy >= sy && gy < sy + s.height) {
                        if (s.name !== curName) {
                            CompanionStore.screenName = s.name;
                            CompanionStore.posX = (gx - sx) / s.width;
                            CompanionStore.posY = (gy - sy) / s.height;
                            CompanionStore.markDirty();
                            return true;
                        }
                        return false;
                    }
                }
                return false;
            }

            // Takeoff: hop to the edge, fly to the stored perch, land
            // with a bounce. Reduced motion skips straight to the perch.
            function startFlyIn(): void {
                flyAnim.stop();
                if (win.reducedMotion || !Choreography.spatial) {
                    win.syncFromStore();
                    CompanionStore.requestState("idle");
                    return;
                }
                win.px = CompanionStore.edge === "left" ? 8 : win.screenW - win.sizePx - 8;
                win.py = Math.round(win.screenH * 0.45);
                flyTargetX = Math.round(CompanionStore.posX * win.screenW - win.sizePx / 2);
                flyTargetY = Math.round(CompanionStore.posY * win.screenH - win.sizePx);
                win.flyDuration = Choreography.effectiveDuration(1100, win.reducedMotion);
                flyAnim.start();
            }

            function startFlyOut(): void {
                flyOutAnim.stop();
                if (win.reducedMotion || !Choreography.spatial) {
                    CompanionStore.requestState("hidden");
                    return;
                }
                flyOutTargetX = CompanionStore.edge === "left" ? -win.sizePx : win.screenW;
                flyOutAnim.start();
            }

            property int flyTargetX: 0
            property int flyTargetY: 0
            property int flyOutTargetX: 0
            property int flyDuration: Choreography.effectiveDuration(1100, win.reducedMotion)
            property bool pendingSleep: false

            ParallelAnimation {
                id: flyAnim

                NumberAnimation {
                    target: win
                    property: "px"
                    to: win.flyTargetX
                    duration: win.flyDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.sweep
                }
                NumberAnimation {
                    target: win
                    property: "py"
                    to: win.flyTargetY
                    duration: win.flyDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.sweep
                }
                onFinished: {
                    win.clampPos();
                    win.commitToStore();
                    if (CompanionStore.state === "flying")
                        CompanionStore.requestState("landing");
                    if (win.reducedMotion || !Choreography.spatial) {
                        if (CompanionStore.state === "entering" || CompanionStore.state === "landing" || CompanionStore.state === "flying")
                            CompanionStore.requestState("idle");
                        if (win.pendingSleep) {
                            CompanionStore.requestState("sleeping");
                            win.pendingSleep = false;
                        }
                        return;
                    }
                    landAnim.start();
                }
            }

            // Landing bounce: quick squash-and-settle on the sprite.
            SequentialAnimation {
                id: landAnim

                NumberAnimation {
                    target: sprite
                    property: "scale"
                    to: 1.18
                    duration: Choreography.effectiveDuration(120, win.reducedMotion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.enter
                }
                NumberAnimation {
                    target: sprite
                    property: "scale"
                    to: 1.0
                    duration: Choreography.effectiveDuration(260, win.reducedMotion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.settle
                }
                onFinished: {
                    if (CompanionStore.state === "entering" || CompanionStore.state === "landing" || CompanionStore.state === "flying")
                        CompanionStore.requestState("idle");
                    if (win.pendingSleep) {
                        // Keep the flag set while requesting sleeping:
                        // onStateChanged checks it to avoid launching
                        // the nest flight again (that ordering bug
                        // looped flying -> landing forever). Consume
                        // the flag only after the transition lands.
                        CompanionStore.requestState("sleeping");
                        win.pendingSleep = false;
                    }
                }
            }

            ParallelAnimation {
                id: flyOutAnim

                NumberAnimation {
                    target: win
                    property: "px"
                    to: win.flyOutTargetX
                    duration: Choreography.effectiveDuration(700, win.reducedMotion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Choreography.curves.exit
                }
                onFinished: {
                    if (CompanionStore.state === "leaving")
                        CompanionStore.requestState("hidden");
                }
            }

            // Idle bob: a gentle float in four small steps (about 2 per
            // second) instead of a continuous 60 fps tween. Measured in
            // the QA VM: a continuous bob kept the whole shell redrawing
            // (about 1.6 % of a core extra) whether it moved the surface
            // margin or the sprite, because the cost is the per-frame
            // commit. Stepping keeps the motion and drops the work.
            // Never runs under reduced motion, Performance ambientIntensity==0,
            // hidden windows, while sleeping or busy.
            Timer {
                id: bobTimer

                property int step: 0

                interval: 450
                repeat: true
                running: win.visible && !win.reducedMotion && Choreography.spatial && Choreography.ambientIntensity > 0 && (CompanionStore.state === "idle" || CompanionStore.state === "hovering") && !win.dragging
                onTriggered: {
                    bobTimer.step = (bobTimer.step + 1) % 4;
                    win.bobY = [0, -3, 0, 3][bobTimer.step];
                }
                onRunningChanged: {
                    if (!bobTimer.running)
                        win.bobY = 0;
                }
            }

            Timer {
                id: peekTimer
                interval: 1100
                onTriggered: {
                    if (CompanionStore.state === "peeking")
                        CompanionStore.requestState("entering");
                }
            }

            Timer {
                id: excitedTimer
                interval: 2500
                onTriggered: {
                    if (CompanionStore.state === "excited")
                        CompanionStore.requestState("idle");
                }
            }

            Connections {
                target: CompanionStore
                function onStateChanged(): void {
                    const s = CompanionStore.state;
                    if (s === "entering")
                        win.startFlyIn();
                    else if (s === "leaving")
                        win.startFlyOut();
                    else if (s === "peeking")
                        peekTimer.restart();
                    else if (s === "excited")
                        excitedTimer.restart();
                    else if (s === "sleeping" && CompanionStore.sleepAtNest && CompanionStore.nestEnabled && !win.pendingSleep) {
                        // Fly home first, then settle into sleep there.
                        win.pendingSleep = true;
                        // Home is the habitat when it is anchored on
                        // screen, otherwise the old edge perch.
                        // Only when the habitat lives on this screen;
                        // the fractions include the bars' insets the
                        // nest surface is pushed in by.
                        if (CompanionStore.habitatSettings.placement === "anchored" && CompanionStore.nestStage > 0 && win.modelData && nestHabitat.screenName === win.modelData.name) {
                            const bars = Visibilities.bars.get(win.modelData) ?? null;
                            const home = Habitat.homeFraction(CompanionStore.habitatSettings, win.screenW, win.screenH, {
                                "left": bars?.reservedLeft ?? 0,
                                "right": bars?.reservedRight ?? 0,
                                "top": bars?.reservedTop ?? 0,
                                "bottom": bars?.reservedBottom ?? 0
                            });
                            win.flyTo(home.fx, home.fy);
                        } else {
                            win.flyTo(CompanionStore.edge === "left" ? 0.06 : 0.94, 0.97);
                        }
                    }
                    if (s !== "dragging" && !win.dragging)
                        win.syncFromStore();
                }
                function onActiveAnimationChanged(): void {
                    win.loadReel();
                }
                function onSkinChanged(): void {
                    win.loadReel();
                }
                function onEffectiveSkinChanged(): void {
                    win.loadReel();
                }
                function onEffectiveSizeScaleChanged(): void {
                    win.syncFromStore();
                }
                function onPosXChanged(): void {
                    win.syncFromStore();
                }
                function onPosYChanged(): void {
                    win.syncFromStore();
                }
            }

            property string currentReelNext: ""
            property string lastIdleAnim: ""

            function loadReelFor(animation: string): void {
                const r = Companion.reel(CompanionStore.effectiveSkin, animation);
                win.currentReelNext = r.next ?? "";
                player.setReel(r.files, r.frameMs, r.loop, r.durations ?? []);
                player.playing = true;
            }

            function loadReel(): void {
                win.loadReelFor(CompanionStore.activeAnimation);
            }

            // Relocation flight (wander): fly to fraction targets on
            // this screen, then land into idle at the new perch.
            function flyTo(fx: real, fy: real): void {
                if (win.reducedMotion || !Choreography.spatial) {
                    CompanionStore.posX = fx;
                    CompanionStore.posY = fy;
                    win.syncFromStore();
                    if (win.pendingSleep) {
                        CompanionStore.requestState("sleeping");
                        win.pendingSleep = false;
                    }
                    return;
                }
                flyTargetX = Math.round(fx * win.screenW - win.sizePx / 2);
                flyTargetY = Math.round(fy * win.screenH - win.sizePx);
                const dist = Math.hypot(flyTargetX - win.px, flyTargetY - win.py);
                flyDuration = Choreography.effectiveDuration(Math.max(600, Math.min(1600, Math.round(500 + dist * 0.9))), win.reducedMotion);
                CompanionStore.requestState("flying");
                flyAnim.start();
            }

            screen: win.modelData
            color: "transparent"
            WlrLayershell.namespace: "hornero-companion"
            // Keep the Companion above the wallpaper but below ordinary
            // windows and shell panels. It remains part of the desktop
            // without covering controls that the user has deliberately
            // opened.
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            // Focus exceptions: the right-click menu (Escape dismiss)
            // and the Javi chat (its text inputs must receive keys —
            // with keyboardFocus None the input looks active but typing
            // goes nowhere). The menu keeps OnDemand: Exclusive on an
            // already-mapped surface bounces Hyprland's focus grab and
            // the menu instantly closed itself via onCleared. The chat
            // can use Exclusive because this surface remaps when the
            // chat toggles, so focus is granted at map time.
            WlrLayershell.keyboardFocus: menu.visible ? WlrKeyboardFocus.OnDemand : assistantBridge.chatOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // NOTE: the grab stays menu-only. Extending it to the
            // chat made Hyprland clear the grab as soon as it engaged
            // (Bottom-layer surface), which closed the chat instantly
            // via onCleared. The chat relies on OnDemand keyboard
            // focus alone; clicking another window simply defocuses
            // the input, it does not dismiss the conversation.
            HyprlandFocusGrab {
                active: Compositor.isHyprland && menu.visible
                windows: [win]
                onCleared: menu.close()
            }

            anchors.top: true
            anchors.left: true
            // The window grows when the chat card opens (330px vs the
            // 128px sprite): clamp against the real content size so
            // the card never lands off-screen at the right/bottom edge.
            // Keep a breathing margin from every screen edge: the
            // window never sits flush against the border, and the
            // grown chat card never clips off-screen.
            margins.top: Math.max(16, Math.min(win.py, Math.max(16, win.screenH - stack.implicitHeight - 16)))
            margins.left: Math.max(16, Math.min(win.px, Math.max(16, win.screenW - stack.implicitWidth - 16)))

            // Explicit surface size from the content column: the layer
            // surface ignores implicit-size changes, so popups sized only
            // implicitly get clipped.
            implicitWidth: stack.implicitWidth
            implicitHeight: stack.implicitHeight

            // Input region: only what is visible takes input (the sprite
            // box, an open bubble, the chat card, an open menu). The
            // transparent rest of the surface stays click-through; hidden
            // parts contribute an empty rectangle.
            mask: Region {
                Region {
                    item: spriteRow
                }
                Region {
                    item: bubble.visible ? bubble : null
                }
                Region {
                    item: chatPanel.visible ? chatPanel : null
                }
                Region {
                    item: menu.visible ? menu : null
                }
            }

            // The layer surface tracks stack.implicitWidth/implicitHeight
            // directly, so toggling chatOpen or workbenchOpen never unmaps
            // the window (eliminates the 40 ms map/unmap flicker).
            Connections {
                target: assistantBridge
                function onChatOpenChanged(): void {
                    if (assistantBridge.chatOpen)
                        focusTimer.restart();
                }

                function onWorkbenchOpenChanged(): void {
                    if (assistantBridge.chatOpen)
                        focusTimer.restart();
                }
            }

            Timer {
                id: focusTimer

                interval: 60
                onTriggered: chatPanel.focusInput()
            }

            visible: win.isMine && CompanionStore.visible

            Component.onCompleted: {
                win.syncFromStore();
                win.loadReel();
            }

            // Bubble above, sprite below; the window hugs both.
            Column {
                id: stack

                spacing: 2

                ChatPanel {
                    id: chatPanel

                    bridge: assistantBridge
                }

                Bubble {
                    id: bubble

                    shown: CompanionStore.bubbleOpen
                    // Content-sized (natural width up to maxWidth, at
                    // least the sprite width): binding to stack.width
                    // starves the box because the window in turn sizes
                    // from the column, clipping the sprite out.
                    width: Math.min(bubble.maxWidth, Math.max(bubble.implicitWidth, win.sizePx))
                    text: CompanionStore.bubbleText
                    theme: win.resolvedTheme
                    flip: win.flipped

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Dismiss Javi message")
                        Accessible.description: CompanionStore.bubbleText

                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton)
                                menu.open();
                            else
                                CompanionStore.dismissBubble();
                        }
                    }
                }

                Item {
                    id: spriteRow

                    // Peek mode: a slim on-edge sliver instead of the
                    // full sprite, so summoning never covers content.
                    // Plain Items report zero implicit size, so mirror
                    // the explicit size: the window sizes from the
                    // column's implicit size and would otherwise clip
                    // the sprite out entirely.
                    width: win.peekMode ? 28 : win.sizePx
                    height: win.sizePx
                    implicitWidth: win.peekMode ? 28 : win.sizePx
                    implicitHeight: win.sizePx
                    // Clipping is only needed for the peek sliver; the idle
                    // bob moves the sprite inside the surface (its canvas
                    // has transparent padding), so it never reconfigures
                    // the layer-shell surface per frame.
                    clip: win.peekMode

                    Player {
                        id: player

                        anchors.fill: parent
                        fallbackFrame: Companion.frameSource("default", "idle")
                        holdStill: win.reducedMotion
                        paused: !win.visible || CompanionStore.suppressed
                        onFinished: {
                            if (win.lastIdleAnim === "work")
                                CompanionStore.advanceNest();
                            win.lastIdleAnim = "";
                            if (CompanionStore.overrideAnim !== "")
                                CompanionStore.clearOverride();
                            else if (win.currentReelNext !== "" && win.currentReelNext !== CompanionStore.activeAnimation)
                                win.loadReelFor(win.currentReelNext);
                        }
                    }

                    // A scheduler-picked work trip is a LOOPING reel:
                    // timebox it so the trip completes (and the nest
                    // advances via Player.finished) instead of
                    // holding the override forever.
                    Timer {
                        id: workTripTimer

                        interval: 1600
                        onTriggered: {
                            if (CompanionStore.overrideAnim === "work") {
                                CompanionStore.advanceNest();
                                win.lastIdleAnim = "";
                                CompanionStore.clearOverride();
                            }
                        }
                    }

                    IdleScheduler {
                        active: win.visible && CompanionStore.idleAnimEnabled && CompanionStore.state === "idle" && CompanionStore.visible && !CompanionStore.suppressed && !win.reducedMotion && Choreography.spatial
                        activityLevel: CompanionStore.activityLevel
                        skin: CompanionStore.effectiveSkin
                        wanderEnabled: CompanionStore.wanderEnabled
                        nestEnabled: CompanionStore.nestEnabled
                        nestStage: CompanionStore.nestStage
                        canDoze: CompanionStore.sleepMinutes > 0
                        onTriggered: animation => {
                            win.lastIdleAnim = animation;
                            CompanionStore.play(animation);
                            if (animation === "work")
                                workTripTimer.restart();
                        }
                        onRelocate: win.flyTo(1.0 - CompanionStore.posX, CompanionStore.posY)
                    }

                    // Nest prop under the sprite (progression stages
                    // from the manifest); travels with the window in v1.
                    Image {
                        width: win.sizePx
                        height: win.sizePx
                        sourceSize: Qt.size(Math.min(512, win.sizePx * 2), Math.min(512, win.sizePx * 2))
                        visible: CompanionStore.nestEnabled && CompanionStore.nestStage > 0 && !win.peekMode && CompanionStore.habitatSettings.placement === "withJavi"
                        source: Companion.nestSource(["none", "twigs", "cup", "dome", "home"][CompanionStore.nestStage] ?? "none")
                        fillMode: Image.PreserveAspectFit
                        cache: true
                        asynchronous: true
                    }

                    // Next-frame preload (decode ahead, never shown).
                    Image {
                        visible: false
                        sourceSize: Qt.size(Math.min(512, win.sizePx * 2), Math.min(512, win.sizePx * 2))
                        source: player.nextFrame
                        cache: true
                        asynchronous: true
                    }

                    Image {
                        id: sprite

                        width: win.sizePx
                        height: win.sizePx
                        // Peek sliver shows the middle slice: centered
                        // portraits stay visible while the edge-facing
                        // slice is transparent padding on most skins.
                        x: win.peekMode ? -Math.round((win.sizePx - 28) / 2) : 0
                        y: Math.round(win.bobY)
                        // Smart orientation (see updateMirror): frames
                        // face right, so mirror on the right half to face
                        // the screen center. Peek sliver is unaffected.
                        mirror: win.mirrored
                        sourceSize: Qt.size(Math.min(512, win.sizePx * 2), Math.min(512, win.sizePx * 2))
                        source: player.currentFrame
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                        cache: true
                        asynchronous: true
                        // Sleeping has a real reel now; no dimming hack.
                        opacity: 1.0
                    }

                    MouseArea {
                        id: mouse

                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: win.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Javi, el Hornero companion, %1").arg(win.stateLabel)
                        Accessible.description: qsTr("Click for a tip, drag to move, right-click for the menu")

                        property int lastX: 0
                        property int lastY: 0
                        // Set once the pointer actually moves: a
                        // drag-release also emits clicked, which must not
                        // misfire the excited-plus-tip path.
                        property bool moved: false

                        onPressed: function (ev) {
                            if (ev.button === Qt.RightButton)
                                return;
                            mouse.moved = false;
                            CompanionStore.markActive();
                            if (CompanionStore.state === "peeking") {
                                CompanionStore.summon();
                                return;
                            }
                            // Draggable from any settled visible state, including
                            // while a bubble is open ("talking"): only
                            // hidden/leaving/entering/peeking refuse.
                            if (CompanionStore.state === "idle" || CompanionStore.state === "hovering" || CompanionStore.state === "sleeping" || CompanionStore.state === "excited" || CompanionStore.state === "talking") {
                                win.dragging = true;
                                CompanionStore.requestState("dragging");
                                mouse.lastX = ev.x;
                                mouse.lastY = ev.y;
                            }
                        }
                        onPositionChanged: function (ev) {
                            if (!win.dragging)
                                return;
                            const dx = Math.round(ev.x - mouse.lastX);
                            const dy = Math.round(ev.y - mouse.lastY);
                            if (dx !== 0 || dy !== 0)
                                mouse.moved = true;
                            win.px = win.px + dx;
                            win.py = win.py + dy;
                            mouse.lastX = ev.x;
                            mouse.lastY = ev.y;
                            win.clampPos();
                        }
                        onReleased: function (ev) {
                            if (ev.button === Qt.RightButton) {
                                menu.open();
                                return;
                            }
                            if (win.dragging) {
                                win.dragging = false;
                                // migrateScreen commits directly when the
                                // release lands on another monitor.
                                if (!win.migrateScreen())
                                    win.commitToStore();
                                CompanionStore.requestState("idle");
                            }
                        }
                        onClicked: function (ev) {
                            if (ev.button === Qt.RightButton) {
                                menu.open();
                                return;
                            }
                            // Plain click (no drag): the user's chosen
                            // action (Javi Radio by default; falls back to
                            // a tip when Radio is switched off).
                            if (!win.dragging && !mouse.moved && CompanionStore.state !== "peeking") {
                                const action = CompanionStore.radioSettings.clickOnJavi;
                                if (action === "radio" && JaviRadio.openFrom("javi"))
                                    return;
                                if (action === "chat") {
                                    assistantBridge.chatOpen = !assistantBridge.chatOpen;
                                    CompanionStore.forceVisible = assistantBridge.chatOpen;
                                    return;
                                }
                                if (action === "none")
                                    return;
                                CompanionStore.requestState("excited");
                                const t = CompanionStore.tip();
                                if (t !== "")
                                    CompanionStore.say(t, 7000);
                                else
                                    CompanionStore.play("greet");
                            }
                        }
                        onEntered: {
                            if (CompanionStore.state === "idle" || CompanionStore.state === "sleeping")
                                CompanionStore.requestState("hovering");
                        }
                        onExited: {
                            if (CompanionStore.state === "hovering")
                                CompanionStore.requestState("idle");
                        }
                    }
                }

                // Right-click menu: tip, skin, reset, hide, settings.
                // Lives inside the column (below the sprite) so the window
                // always contains it: as a direct window child it escaped
                // the surface bounds (negative x when flipped) and the
                // compositor clipped its entries. Hidden menus take no
                // space in a positioner, and the sprite never moves.
                StyledRect {
                    id: menu

                    visible: false
                    width: 190
                    height: menuCol.implicitHeight + 16
                    implicitWidth: 190
                    implicitHeight: menuCol.implicitHeight + 16
                    color: Signal.palette.panel
                    border.color: Signal.palette.ruleStrong
                    border.width: 1
                    radius: Appearance.rounding.small
                    z: 10
                    focus: true

                    Accessible.role: Accessible.PopupMenu
                    Accessible.name: qsTr("Javi menu")

                    Keys.onEscapePressed: menu.close()
                    Keys.onUpPressed: menu.moveFocus(-1)
                    Keys.onDownPressed: menu.moveFocus(1)

                    function visibleEntries(): var {
                        const out = [];
                        for (let i = 0; i < menuCol.children.length; ++i) {
                            const c = menuCol.children[i];
                            if (c && c.visible && typeof c.focusControl === "function")
                                out.push(c);
                        }
                        return out;
                    }

                    function moveFocus(delta: int): void {
                        const items = menu.visibleEntries();
                        if (!items.length)
                            return;
                        let idx = -1;
                        for (let i = 0; i < items.length; ++i) {
                            if (items[i].hasFocus()) {
                                idx = i;
                                break;
                            }
                        }
                        const next = idx < 0
                            ? (delta > 0 ? 0 : items.length - 1)
                            : (idx + delta + items.length) % items.length;
                        items[next].focusControl();
                    }

                    function open(): void {
                        menu.visible = true;
                        const items = menu.visibleEntries();
                        if (items.length > 0)
                            items[0].focusControl();
                        else
                            menu.forceActiveFocus();
                    }
                    function close(): void {
                        menu.visible = false;
                    }

                    Column {
                        id: menuCol

                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 2

                        component Entry: StyledRect {
                            id: entry

                            required property string label
                            signal chosen()

                            function hasFocus(): bool {
                                return entryLayer.activeFocus;
                            }

                            function focusControl(): void {
                                entryLayer.forceActiveFocus();
                            }

                            width: menuCol.width
                            implicitHeight: Math.max(28, entryLabel.implicitHeight + 12)
                            height: visible ? implicitHeight : 0
                            radius: Appearance.rounding.small
                            color: (entryLayer.containsMouse || entryLayer.activeFocus) ? Signal.palette.raised : "transparent"

                            Interactive {
                                id: entryLayer

                                radius: entry.radius
                                color: Signal.palette.ink
                                Accessible.role: Accessible.MenuItem
                                Accessible.name: parent.label
                                onClicked: entry.chosen()
                                Keys.onUpPressed: menu.moveFocus(-1)
                                Keys.onDownPressed: menu.moveFocus(1)
                                Keys.onEscapePressed: menu.close()
                            }

                            StyledText {
                                id: entryLabel

                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                text: entry.label
                                color: Signal.palette.ink
                                font.pointSize: Appearance.font.size.small
                                elide: Text.ElideRight
                            }
                        }

                        Entry {
                            label: qsTr("Show a tip")
                            onChosen: {
                                menu.close();
                                const t = CompanionStore.tip();
                                if (t !== "")
                                    CompanionStore.say(t, 7000);
                            }
                        }
                        Entry {
                            label: qsTr("Try another skin")
                            onChosen: {
                                menu.close();
                                CompanionStore.nextSkin();
                                CompanionStore.play("greet");
                            }
                        }
                        Entry {
                            label: qsTr("Reset position")
                            onChosen: {
                                menu.close();
                                CompanionStore.resetPosition();
                            }
                        }
                        Entry {
                            visible: JaviRadio.allowed("menu")
                            label: qsTr("Javi Radio")
                            onChosen: {
                                menu.close();
                                JaviRadio.openFrom("menu");
                            }
                        }
                        Entry {
                            label: qsTr("Chat with Hermes")
                            onChosen: {
                                menu.close();
                                CompanionStore.summon();
                                CompanionStore.forceVisible = true;
                                assistantBridge.chatOpen = true;
                            }
                        }
                        Entry {
                            label: qsTr("Take a break")
                            onChosen: {
                                menu.close();
                                CompanionStore.hide();
                            }
                        }
                        Entry {
                            label: qsTr("Companion settings")
                            onChosen: {
                                menu.close();
                                WindowFactory.create(null, {
                                    pane: "companion"
                                });
                            }
                        }
                    }
                }
            }
        }
    }

    function openWorkbench(text: string): void {
        CompanionStore.summon();
        CompanionStore.forceVisible = true;
        assistantBridge.chatOpen = true;
        assistantBridge.workbenchOpen = true;
        if (text !== "")
            assistantBridge.draft = text;
    }

    IpcHandler {
        target: "companion"

        // NOTE: this entry is `summon`, not `show`: a function literally
        // named `show` can never be invoked through `qs ipc call`
        // (upstream CLI quirk, guest-proven — the `show` token is
        // swallowed as the `ipc show` subcommand and the call prints the
        // target listing instead of dispatching; `qs ipc call companion
        // -- show` is the only spelling that reaches it). `summon` wakes
        // from hidden AND sleeping into the edge peek, which is the
        // useful "show me the bird" semantic over IPC.
        function summon(): void {
            CompanionStore.summon();
        }

        function hide(): void {
            CompanionStore.hide();
        }

        function toggle(): void {
            CompanionStore.toggle();
        }

        function say(text: string, timeoutMs: int): void {
            CompanionStore.say((text ?? "").toString(), (timeoutMs ?? 0) > 0 ? timeoutMs : 6000);
        }

        function tip(): string {
            const t = CompanionStore.tip();
            if (t !== "")
                CompanionStore.say(t, 7000);
            return t;
        }

        function play(animation: string): void {
            CompanionStore.play((animation ?? "").toString());
        }

        function setState(state: string): void {
            CompanionStore.requestState((state ?? "").toString());
        }

        function setSkin(skin: string): void {
            CompanionStore.setSkin((skin ?? "").toString());
        }

        function resetPosition(): void {
            CompanionStore.resetPosition();
        }

        function status(): string {
            return JSON.stringify(CompanionStore.status());
        }

        // External callers can only start READ-ONLY runs: the mode is
        // fixed to "ask" here whatever the panel's mode is. Agent runs
        // (tools, approvals) are started only from the panel itself.
        function ask(text: string): void {
            CompanionStore.summon();
            CompanionStore.forceVisible = true;
            assistantBridge.chatOpen = true;
            assistantBridge.askWith((text ?? "").toString(), "ask", []);
        }

        // Level C: the conversation panel expanded into the Workbench
        // (same engine). `workbenchDraft` only stages text in the input;
        // nothing is sent until the user presses Send (in the panel's
        // current mode, which is shown).
        function workbench(): void {
            root.openWorkbench("");
        }

        function workbenchDraft(text: string): void {
            root.openWorkbench((text ?? "").toString().trim());
        }

        function chat(): void {
            CompanionStore.summon();
            assistantBridge.chatOpen = !assistantBridge.chatOpen;
            CompanionStore.forceVisible = assistantBridge.chatOpen;
        }

        // Governed reaction entry point: only the external kinds in
        // reactions.js (build.done, build.failed, download.done,
        // device.connected, device.disconnected, task.done, attention)
        // are accepted; text is plain, bounded and optional. Returns
        // whether Javi showed it (see `reactStatus` for the reason).
        function react(kind: string, text: string): bool {
            return CompanionReactions.react((kind ?? "").toString(), "ipc", (text ?? "").toString());
        }

        function reactStatus(): string {
            return JSON.stringify(CompanionReactions.status());
        }

        function askStop(): void {
            assistantBridge.askStop();
        }
        // No `events(runId)`: following an arbitrary run from IPC could
        // put another run's request in front of the user. Runs are
        // followed only by the bridge itself, after a decision.
    }
}
