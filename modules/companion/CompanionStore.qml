pragma Singleton

import "habitat.js" as Habitat
import "prefsdoc.js" as PrefsDoc
import "javivoice.js" as Voice
import "radio.js" as Radio
import "reactions.js" as Reactions
import "suppression.js" as Suppression
import qs.services
import qs.utils
import Quickshell
import QtQuick

// Companion behavior store: the single source of truth for the Hornero
// sidekick's presentation state. Mirrors the Welcome module's State.qml
// pattern (tolerant persisted state, allowlisted transitions) but stays
// presentation-only: it never touches the network and never reaches past
// the running shell.
//
// Durability is two-layer and both layers matter:
// - PersistentProperties (reloadableId below) carries state across
//   in-process config reloads only. Upstream quickshell implements it as
//   an in-memory handoff on reload (see persistentprops.cpp: onReload
//   copies from the old instance) — it never touches disk, so a process
//   restart used to reset skin, position, and every preference.
// - `$XDG_STATE_HOME/hornero/companion/state.json` (canonical Paths.state
//   root, same layout as Welcome) carries state across restarts through
//   CompanionPersist: tolerant versioned parse on load, debounced
//   single-child atomic-rename writes when dirty. Anything structurally
//   wrong on restore is sanitized back to defaults without touching disk.
//   The writer lives outside this store so the store itself never spawns
//   processes.
Singleton {
    id: root

    // Long-lived behavior states owned by the runtime.
    readonly property list<string> behaviorStates: ["hidden", "peeking", "entering", "landing", "idle", "hovering", "talking", "excited", "dragging", "flying", "leaving", "sleeping"]
    // Reserved assistant states (see docs/COMPANION_ASSISTANT.md). They
    // are accepted by requestState/setState and mapped to animations so
    // a future Assistant daemon can drive the companion over IPC, but no
    // AI backend exists behind them today.
    readonly property list<string> futureStates: ["listening", "thinking", "acting", "success", "warning", "error", "denied"]

    // Behavior state -> manifest animation. Assistant states get their
    // own acting reels (think/listen/work/talk/approve/worry/deny/error)
    // so the assistant's situation reads from body language alone.
    function animationFor(state: string): string {
        switch ((state ?? "").toString()) {
        case "entering":
            return "takeoff";
        case "flying":
        case "leaving":
            return "fly";
        case "landing":
            return "land";
        case "peeking":
            return "peek";
        case "dragging":
            return "drag";
        case "hovering":
            return "hover";
        case "sleeping":
            return "sleep";
        case "talking":
            return "talk";
        case "excited":
            return "greet";
        case "listening":
            return "listen";
        case "thinking":
            return "think";
        case "acting":
            return "work";
        case "success":
            return "approve";
        case "warning":
            return "worry";
        case "denied":
            return "deny";
        case "error":
            return "error";
        default:
            return "idle";
        }
    }

    function isKnownState(state: string): bool {
        const s = (state ?? "").toString();
        return root.behaviorStates.indexOf(s) !== -1 || root.futureStates.indexOf(s) !== -1;
    }

    // Built-in tip catalog. Tips deep-link into Welcome pages (reusing
    // the Welcome catalog: validated against Welcome.pages by the host
    // before opening, unknown pages never open).
    readonly property var tips: [
        { text: "Open the launcher with Super+Space — see Welcome › shell for the tour.", page: "shell" },
        { text: "Make the shell yours: Welcome › personalize walks through themes.", page: "personalize" },
        { text: "Workspaces keep things tidy — peek at Welcome › workspaces.", page: "workspaces" },
        { text: "Handy tools live one click away — see Welcome › tools.", page: "tools" },
        { text: "Curious what changed? Welcome › learn has the notes.", page: "learn" },
        { text: "Right-click me for skins, tips, and settings.", page: "start" }
    ]

    // Suppression inputs. The host binds these to live shell state
    // (session lock, fullscreen, game mode); AreaPicker sets
    // areaPickerOpen directly while open, and the Control Center
    // WindowFactory sets controlCenterOpen while a Settings window
    // exists. Settings is a focused configuration surface: the
    // Overlay-layer companion would otherwise paint above it (see
    // docs/COMPANION.md z-order policy), so it yields while open.
    property bool suppressLocked: false
    property bool suppressFullscreen: false
    property bool suppressGameMode: false
    property bool areaPickerOpen: false
    property bool controlCenterOpen: false

    // Set by an explicit user request (chat IPC, launcher >ai, menu):
    // ambient suppression (fullscreen/game) must not swallow a
    // conversation the user just asked for. Cleared when the chat
    // closes or the companion is hidden.
    property bool forceVisible: false

    readonly property bool suppressed: Suppression.isSuppressed(root.suppressors)
    readonly property bool visible: persist.enabled && (!root.suppressed || root.forceVisible) && persist.state !== "hidden" && !root.modeHidden

    // Which inputs currently suppress the companion (diagnostics for
    // `companion status`; a bare `suppressed:true` is undebuggable).
    readonly property var suppressors: Suppression.reasons({
        locked: root.suppressLocked,
        fullscreen: root.suppressFullscreen,
        gameMode: root.suppressGameMode,
        areaPicker: root.areaPickerOpen,
        controlCenter: root.controlCenterOpen
    })

    property string bubbleText: ""
    property bool bubbleOpen: false

    PersistentProperties {
        id: persist

        property bool enabled: true
        property string state: "idle"
        property string skin: "default"
        property real sizeScale: 1.0
        property bool tipsEnabled: true
        property string edge: "right"
        property int sleepMinutes: 10
        property bool reducedMotion: false
        property string bubbleTheme: "auto"
        property real posX: 0.85
        property real posY: 0.72
        property string screenName: ""
        property int tipIndex: 0
        property int chatHistoryLimit: 50
        property bool chatStreaming: true
        // Fail closed: read-only Ask until the user picks Agent.
        property string chatMode: "ask"
        // Assistant backend binding: "none" | "hermes" | "veasel"
        property string assistantBinding: "hermes"
        // Visual reboot (schemaVersion 2): living-companion behavior.
        property bool idleAnimEnabled: true
        property string activityLevel: "normal"
        property bool wanderEnabled: false
        property bool sleepAtNest: false
        // Reactions policy as one JSON document (validated by
        // reactions.js sanitizeSettings on every read).
        property string reactions: ""
        // Voice, habitat and radio preferences as one JSON document, each
        // section validated by its own pure module on every read
        // (javivoice.js, habitat.js, radio.js).
        property string prefs: ""
        // Per-Experience-mode look (visible / size multiplier / skin).
        property string modeLook: ""
        property bool nestEnabled: true
        property int nestStage: 0
        property int nestProgress: 0
        // One-shot animation override (e.g. greet on click). Cleared by
        // the host when the player reports finished.
        property string overrideAnim: ""
        property double lastActiveMs: 0

        reloadableId: "companion"
    }

    property alias enabled: persist.enabled
    property alias state: persist.state
    property alias skin: persist.skin
    property alias sizeScale: persist.sizeScale
    property alias tipsEnabled: persist.tipsEnabled
    property alias edge: persist.edge
    property alias sleepMinutes: persist.sleepMinutes
    property alias reducedMotion: persist.reducedMotion
    property alias bubbleTheme: persist.bubbleTheme
    property alias posX: persist.posX
    property alias posY: persist.posY
    property alias screenName: persist.screenName
    property alias overrideAnim: persist.overrideAnim
    property alias chatHistoryLimit: persist.chatHistoryLimit
    property alias chatStreaming: persist.chatStreaming
    property alias chatMode: persist.chatMode
    property alias assistantBinding: persist.assistantBinding
    property alias idleAnimEnabled: persist.idleAnimEnabled
    property alias activityLevel: persist.activityLevel
    property alias wanderEnabled: persist.wanderEnabled
    property alias sleepAtNest: persist.sleepAtNest
    property alias nestEnabled: persist.nestEnabled
    property alias reactionsJson: persist.reactions
    property alias prefsJson: persist.prefs
    property alias nestStage: persist.nestStage
    property alias nestProgress: persist.nestProgress

    // Reactions to real events (reactions.js is the policy; the
    // CompanionReactions singleton is the bus). Always a complete,
    // validated settings object.
    readonly property var reactionSettings: {
        let raw = {};
        try {
            raw = persist.reactions === "" ? {} : JSON.parse(persist.reactions);
        } catch (e) {
            raw = {};
        }
        return Reactions.sanitizeSettings(raw);
    }

    // Voice, habitat and radio preferences: always complete, validated.
    readonly property var prefs: root._sanitizePrefs(PrefsDoc.parseObject(persist.prefs))
    readonly property var voiceSettings: root.prefs.voice
    readonly property var habitatSettings: root.prefs.habitat
    readonly property var radioSettings: root.prefs.radio

    // One complete, validated preference document from any parsed value
    // (each section by its own pure module).
    function _sanitizePrefs(raw: var): var {
        const doc = PrefsDoc.asObject(raw);
        return {
            "voice": Voice.sanitize(doc.voice),
            "habitat": Habitat.sanitize(doc.habitat),
            "radio": Radio.sanitize(doc.radio)
        };
    }

    // Edits one preference by dotted path ("habitat.anchor",
    // "habitat.modeLevel.focus"); the whole document is re-validated, so an
    // invalid value is dropped back to the previous or default one. Paths
    // with __proto__/constructor/prototype segments, empty segments or no
    // existing parent object are rejected (prefsdoc.js setPath).
    function patchPref(section: string, path: string, value: var): void {
        if (["voice", "habitat", "radio"].indexOf(section) < 0)
            return;
        const next = JSON.parse(JSON.stringify(root.prefs));
        if (!PrefsDoc.setPath(next[section], path, value))
            return;
        persist.prefs = JSON.stringify(root._sanitizePrefs(next));
        root.markDirty();
    }

    // Puts one section back to its defaults (the other sections keep theirs).
    function resetPref(section: string): void {
        if (["voice", "habitat", "radio"].indexOf(section) < 0)
            return;
        const next = JSON.parse(JSON.stringify(root.prefs));
        next[section] = {};
        persist.prefs = JSON.stringify(root._sanitizePrefs(next));
        root.markDirty();
    }

    // Per-mode look (see reactions.js sanitizeModeLook).
    readonly property var modeLookSettings: Reactions.sanitizeModeLook(root._parseJson(persist.modeLook))
    readonly property var activeLook: root.modeLookSettings[Experience.mode] ?? { visible: true, size: 1.0, skin: "" }
    // An explicit request (chat, summon through forceVisible) outranks a
    // mode that hides the companion, like ambient suppression.
    readonly property bool modeHidden: !root.activeLook.visible && !root.forceVisible
    readonly property real effectiveSizeScale: Math.max(0.5, Math.min(2.0, persist.sizeScale * root.activeLook.size))
    readonly property string effectiveSkin: root.activeLook.skin !== "" && Companion.isKnownSkin(root.activeLook.skin) ? root.activeLook.skin : persist.skin

    function setModeLook(mode: string, key: string, value: var): void {
        const next = Reactions.sanitizeModeLook(root.modeLookSettings);
        if (next[mode] === undefined || ["visible", "size", "skin"].indexOf(key) < 0)
            return;
        next[mode][key] = value;
        persist.modeLook = JSON.stringify(Reactions.sanitizeModeLook(next));
        root.markDirty();
    }

    function resetModeLook(): void {
        const before = persist.modeLook;
        persist.modeLook = "";
        root.markDirty();
        Undo.offer("companion-mode-look", qsTr("Mode looks reset"), () => {
            persist.modeLook = before;
            root.markDirty();
            return true;
        }, qsTr("Undo brings back your per-mode looks."));
    }

    // Back to the factory reactions, with Undo for the document it replaces.
    function resetReactions(): void {
        const before = persist.reactions;
        root.setReactionSettings({});
        Undo.offer("companion-reactions", qsTr("Reactions reset"), () => {
            persist.reactions = before;
            root.markDirty();
            return true;
        }, qsTr("Undo brings back your reaction settings."));
    }

    // Replaces the whole reactions document (validated before storing).
    function setReactionSettings(next: var): void {
        persist.reactions = JSON.stringify(Reactions.sanitizeSettings(next));
        root.markDirty();
    }

    // Edits one top-level key (or modeBehaviour.<mode> / quietHours.<k>
    // through the helpers below) without losing the others.
    function patchReactions(key: string, value: var): void {
        const next = Reactions.sanitizeSettings(root.reactionSettings);
        next[key] = value;
        root.setReactionSettings(next);
    }

    function setKindEnabled(kind: string, on: bool): void {
        const next = Reactions.sanitizeSettings(root.reactionSettings);
        next.kindsOff = next.kindsOff.filter(k => k !== kind);
        if (!on)
            next.kindsOff.push(kind);
        root.setReactionSettings(next);
    }

    function setModeBehaviour(mode: string, level: string): void {
        const next = Reactions.sanitizeSettings(root.reactionSettings);
        next.modeBehaviour[mode] = level;
        root.setReactionSettings(next);
    }

    function setQuietHours(field: string, value: var): void {
        const next = Reactions.sanitizeSettings(root.reactionSettings);
        next.quietHours[field] = value;
        root.setReactionSettings(next);
    }

    // One reaction beat from the policy: a one-shot animation plus an
    // optional bubble. Only while visible and settled; a sleeping
    // companion is only woken by an important (priority 3) event, and a
    // task state (listening/thinking/dragging ...) is never interrupted.
    // Returns whether it was shown.
    function playReaction(anim: string, bubble: string, bubbleMs: int, priority: int): bool {
        if (!root.visible)
            return false;
        const s = persist.state;
        const settled = s === "idle" || s === "hovering" || s === "talking";
        if (!settled && !(s === "sleeping" && priority >= 3))
            return false;
        if (s === "sleeping")
            persist.state = "idle";
        if (anim !== "" && Companion.isKnownAnimation(anim))
            persist.overrideAnim = anim;
        if (bubble !== "")
            root.say(bubble, bubbleMs);
        persist.lastActiveMs = Date.now();
        root.markDirty();
        return true;
    }

    // The animation the player should show right now.
    // NOTE: bare `persist` (not `root.persist`): qualified access through
    // the Singleton root fails at startup (TypeError) and leaves the
    // animation stuck on the fallback.
    readonly property string activeAnimation: persist.overrideAnim !== "" ? persist.overrideAnim : root.animationFor(persist.state)

    function sanitize(): void {
        if (!root.isKnownState(persist.state))
            persist.state = "idle";
        // Transient motion states must never survive a restart (a
        // shell killed mid-drag would otherwise restore into a state
        // only a mouse release can leave). sanitize() runs at
        // startup/restore only, so normalizing here is safe.
        if (["dragging", "entering", "flying", "landing"].includes(persist.state))
            persist.state = "idle";
        else if (persist.state === "leaving" || persist.state === "peeking")
            persist.state = "hidden";
        if (persist.sizeScale < 0.5 || persist.sizeScale > 2.0)
            persist.sizeScale = 1.0;
        if (persist.posX < 0.0 || persist.posX > 1.0)
            persist.posX = 0.85;
        if (persist.posY < 0.0 || persist.posY > 1.0)
            persist.posY = 0.72;
        if (persist.sleepMinutes < 0 || persist.sleepMinutes > 120)
            persist.sleepMinutes = 10;
        if (persist.edge !== "left" && persist.edge !== "right")
            persist.edge = "right";
        if (persist.bubbleTheme !== "auto" && persist.bubbleTheme !== "dark" && persist.bubbleTheme !== "light" && persist.bubbleTheme !== "pampa")
            persist.bubbleTheme = "auto";
        if (persist.chatHistoryLimit < 0 || persist.chatHistoryLimit > 500)
            persist.chatHistoryLimit = 50;
        if (!["ask", "agent", "chat"].includes(persist.chatMode))
            persist.chatMode = "ask";
        if (!["none", "hermes", "veasel"].includes(persist.assistantBinding))
            persist.assistantBinding = "hermes";
        if (!["calm", "normal", "lively"].includes(persist.activityLevel))
            persist.activityLevel = "normal";
        if (persist.nestStage < 0 || persist.nestStage > 4)
            persist.nestStage = 0;
        if (persist.nestProgress < 0 || persist.nestProgress > 2)
            persist.nestProgress = 0;
        if (persist.tipIndex < 0 || persist.tipIndex > 1000000)
            persist.tipIndex = 0;
        persist.overrideAnim = "";
        if (persist.lastActiveMs <= 0)
            persist.lastActiveMs = Date.now();
    }

    Component.onCompleted: root.sanitize()

    // Any genuine interaction wakes the companion and resets the idle clock.
    function markActive(): void {
        persist.lastActiveMs = Date.now();
        if (persist.state === "sleeping") {
            persist.state = "idle";
            // Wake with a stretch when the reel exists.
            if (Companion.isKnownAnimation("stretch"))
                persist.overrideAnim = "stretch";
        }
    }

    function requestState(state: string): void {
        const s = (state ?? "").toString();
        if (!root.isKnownState(s)) {
            console.warn(`[companion] Unknown state "${state}" — ignoring`);
            return;
        }
        // Motion-critical states own their transitions; only hide may
        // interrupt them (the user asking to dismiss always wins).
        if ((persist.state === "dragging" || persist.state === "entering" || persist.state === "leaving")
                && s !== "hidden" && s !== "leaving"
                && !(persist.state === "entering" && s === "idle"))
            return;
        if (s !== "sleeping")
            root.markActive();
        persist.state = s;
        // success/error/denied are one-shot acting beats: settle back
        // to idle instead of sticking until the next transition.
        if (s === "success" || s === "error" || s === "denied") {
            settleTimer.state = s;
            settleTimer.restart();
        } else {
            settleTimer.stop();
        }
        root.markDirty();
    }

    // Nest progression: each completed carry trip counts; every third
    // one advances the stage (twigs -> cup -> dome -> home, capped).
    function advanceNest(): void {
        if (!persist.nestEnabled || persist.nestStage >= 4)
            return;
        persist.nestProgress = persist.nestProgress + 1;
        if (persist.nestProgress >= 3) {
            persist.nestProgress = 0;
            persist.nestStage = persist.nestStage + 1;
        }
        root.markDirty();
    }

    function resetNest(): void {
        const stage = persist.nestStage;
        const progress = persist.nestProgress;
        persist.nestStage = 0;
        persist.nestProgress = 0;
        root.markDirty();
        Undo.offer("companion-nest", qsTr("Nest reset"), () => {
            persist.nestStage = stage;
            persist.nestProgress = progress;
            root.markDirty();
            return true;
        }, qsTr("Undo brings your nest back."));
    }

    // One-shot animation (greet/fly/walk/idle). Unknown names fall back
    // to idle with a warning, never a crash.
    function play(animation: string): void {
        const a = (animation ?? "").toString();
        if (Companion.isKnownAnimation(a))
            persist.overrideAnim = a;
        else {
            console.warn(`[companion] Unknown animation "${animation}" — playing idle`);
            persist.overrideAnim = "idle";
        }
        root.markActive();
        root.markDirty();
    }

    function clearOverride(): void {
        persist.overrideAnim = "";
        root.markDirty();
    }

    function show(): void {
        if (persist.state === "hidden" || persist.state === "leaving")
            persist.state = "peeking";
        root.markActive();
        root.markDirty();
    }

    function hide(): void {
        root.forceVisible = false;
        if (persist.state !== "hidden")
            persist.state = "leaving";
        root.dismissBubble();
        root.markDirty();
    }

    function toggle(): void {
        if (persist.state === "hidden")
            root.show();
        else
            root.hide();
        root.markDirty();
    }

    // Edge summon: peek from the configured edge, then fly in.
    function summon(): void {
        if (persist.state === "hidden" || persist.state === "sleeping")
            persist.state = "peeking";
        root.markActive();
        root.markDirty();
    }

    function setChatMode(mode: string): void {
        persist.chatMode = ["ask", "agent", "chat"].includes(mode) ? mode : "ask";
    }

    function setAssistantBinding(binding: string): void {
        const next = ["none", "hermes", "veasel"].includes(binding) ? binding : "hermes";
        if (persist.assistantBinding === next)
            return;
        persist.assistantBinding = next;
        root.markDirty();
    }

    function setSkin(skin: string): void {
        const s = (skin ?? "").toString();
        if (!Companion.isKnownSkin(s)) {
            console.warn(`[companion] Unknown skin "${skin}" — keeping "${persist.skin}"`);
            return;
        }
        persist.skin = s;
        root.markActive();
        root.markDirty();
    }

    function nextSkin(): void {
        const i = Companion.knownSkins.indexOf(persist.skin);
        persist.skin = Companion.knownSkins[(i + 1) % Companion.knownSkins.length];
        root.markActive();
        root.markDirty();
    }

    function resetPosition(): void {
        const before = {
            "x": persist.posX,
            "y": persist.posY,
            "screen": persist.screenName
        };
        Undo.offer("companion-position", qsTr("Companion position reset"), () => {
            persist.posX = before.x;
            persist.posY = before.y;
            persist.screenName = before.screen;
            root.markActive();
            root.markDirty();
            return true;
        }, qsTr("Undo moves it back."));
        persist.posX = 0.85;
        persist.posY = 0.72;
        persist.screenName = "";
        root.markActive();
        root.markDirty();
    }

    function say(text: string, timeoutMs: int): void {
        const t = (text ?? "").toString().trim().slice(0, 280);
        if (t === "")
            return;
        root.bubbleText = t;
        root.bubbleOpen = true;
        bubbleTimer.interval = (timeoutMs ?? 0) > 0 ? timeoutMs : 6000;
        bubbleTimer.restart();
        if (persist.state === "idle" || persist.state === "hovering")
            persist.state = "talking";
        root.markActive();
        root.markDirty();
    }

    function dismissBubble(): void {
        root.bubbleOpen = false;
        root.bubbleText = "";
        bubbleTimer.stop();
        if (persist.state === "talking")
            persist.state = "idle";
        root.markDirty();
    }

    // Next tip (round-robin). Returns "" when tips are off or suppressed.
    function tip(): string {
        if (!persist.tipsEnabled)
            return "";
        const entry = root.tips[persist.tipIndex % root.tips.length];
        persist.tipIndex = (persist.tipIndex + 1) % root.tips.length;
        root.markActive();
        root.markDirty();
        // Spoken in the user's language and tone (javivoice.js); the
        // catalogue text above is only the source-of-truth fallback.
        const spoken = JaviVoice.line("tip." + entry.page);
        return spoken.indexOf("tip.") === 0 ? entry.text : spoken;
    }

    function tipPage(): string {
        const i = (persist.tipIndex + root.tips.length - 1) % root.tips.length;
        return root.tips[i].page;
    }

    // Called on a slow poll by the host: sleep after a long idle.
    function checkIdle(): void {
        if (persist.sleepMinutes <= 0 || !persist.enabled)
            return;
        if (persist.state !== "idle" && persist.state !== "hovering")
            return;
        if (Date.now() - persist.lastActiveMs > persist.sleepMinutes * 60000)
            persist.state = "sleeping";
        root.markDirty();
    }

    // Read-only status for IPC.
    function status(): var {
        return {
            enabled: persist.enabled,
            state: persist.state,
            skin: persist.skin,
            animation: root.activeAnimation,
            suppressed: root.suppressed,
            suppressors: root.suppressors,
            bubbleOpen: root.bubbleOpen,
            nestStage: persist.nestStage,
            activityLevel: persist.activityLevel
        };
    }

    Timer {
        id: bubbleTimer
        interval: 6000
        onTriggered: root.dismissBubble()
    }

    Timer {
        id: settleTimer

        property string state: ""

        interval: 3000
        onTriggered: {
            if (persist.state === settleTimer.state)
                persist.state = "idle";
            root.markDirty();
        }
    }

    // -- Restart durability (file-backed, see header) -------------------
    readonly property string stateFilePath: `${Paths.state}/companion/state.json`
    readonly property int stateSchemaVersion: 2
    // chatMode semantics version. 2 = Agent is opt-in (default Ask). A
    // snapshot without it was written when Agent was the default, so a
    // saved "agent" there was most likely never chosen: it is migrated
    // to "ask" once, with a one-time notice (agentOptInNotice).
    readonly property int chatModeVersion: 2
    property bool agentOptInNotice: false

    function dismissAgentOptInNotice(): void {
        root.agentOptInNotice = false;
    }
    // First apply wins: the on-disk snapshot must never clobber live
    // interaction that happened before the async load completed.
    property bool _restored: false
    property string _lastSaved: ""

    // Fixed key order so the dirty comparison is stable.
    function serialize(): string {
        return JSON.stringify({
            schemaVersion: root.stateSchemaVersion,
            enabled: persist.enabled,
            state: persist.state,
            skin: persist.skin,
            sizeScale: persist.sizeScale,
            tipsEnabled: persist.tipsEnabled,
            edge: persist.edge,
            sleepMinutes: persist.sleepMinutes,
            reducedMotion: persist.reducedMotion,
            bubbleTheme: persist.bubbleTheme,
            posX: persist.posX,
            posY: persist.posY,
            screenName: persist.screenName,
            tipIndex: persist.tipIndex,
            chatHistoryLimit: persist.chatHistoryLimit,
            chatStreaming: persist.chatStreaming,
            chatMode: persist.chatMode,
            chatModeVersion: root.chatModeVersion,
            assistantBinding: persist.assistantBinding,
            idleAnimEnabled: persist.idleAnimEnabled,
            activityLevel: persist.activityLevel,
            wanderEnabled: persist.wanderEnabled,
            sleepAtNest: persist.sleepAtNest,
            nestEnabled: persist.nestEnabled,
            nestStage: persist.nestStage,
            nestProgress: persist.nestProgress,
            reactions: persist.reactions,
            prefs: persist.prefs,
            modeLook: persist.modeLook
        });
    }

    // Dirty flag consumed by CompanionPersist (which owns the snapshot
    // child process, so this store stays process-free). Suppressed while
    // a restore is applying its snapshot.
    property bool dirty: false
    property bool _restoring: false

    function markDirty(): void {
        if (!root._restoring)
            root.dirty = true;
    }

    function clearDirty(): void {
        root.dirty = false;
    }

    // Live interaction won the race against the async snapshot load:
    // later loads must not clobber it.
    function adoptCurrent(): void {
        root._restored = true;
    }

    function _parseJson(text: string): var {
        try {
            return text === "" ? {} : JSON.parse(text);
        } catch (e) {
            return {};
        }
    }

    // Tolerant versioned parse mirroring Welcome/State.qml: wrong types
    // and ranges fall back per key, unknown keys are ignored, and
    // transient motion states (which need a live animation context the
    // host only starts on state *changes*) settle to idle. A fresh
    // process is a fresh activity signal, so the idle clock restarts.
    function restore(text: string): void {
        if (root._restored)
            return;
        root._restoring = true;
        let migrated = false;
        try {
            const o = JSON.parse(text);
            if (o !== null && typeof o === "object" && !Array.isArray(o) && (o.schemaVersion === 1 || o.schemaVersion === root.stateSchemaVersion)) {
                if (typeof o.enabled === "boolean")
                    persist.enabled = o.enabled;
                if (typeof o.skin === "string" && Companion.isKnownSkin(o.skin))
                    persist.skin = o.skin;
                if (typeof o.sizeScale === "number")
                    persist.sizeScale = o.sizeScale;
                if (typeof o.tipsEnabled === "boolean")
                    persist.tipsEnabled = o.tipsEnabled;
                if (typeof o.edge === "string")
                    persist.edge = o.edge;
                if (typeof o.sleepMinutes === "number")
                    persist.sleepMinutes = o.sleepMinutes;
                if (typeof o.reducedMotion === "boolean")
                    persist.reducedMotion = o.reducedMotion;
                if (typeof o.bubbleTheme === "string")
                    persist.bubbleTheme = o.bubbleTheme;
                if (typeof o.posX === "number")
                    persist.posX = o.posX;
                if (typeof o.posY === "number")
                    persist.posY = o.posY;
                if (typeof o.screenName === "string")
                    persist.screenName = o.screenName;
                if (typeof o.tipIndex === "number")
                    persist.tipIndex = o.tipIndex;
                if (typeof o.chatHistoryLimit === "number")
                    persist.chatHistoryLimit = o.chatHistoryLimit;
                if (typeof o.chatStreaming === "boolean")
                    persist.chatStreaming = o.chatStreaming;
                if (typeof o.chatMode === "string")
                    persist.chatMode = ["ask", "agent", "chat"].includes(o.chatMode) ? o.chatMode : "ask";
                if (typeof o.assistantBinding === "string")
                    persist.assistantBinding = ["none", "hermes", "veasel"].includes(o.assistantBinding) ? o.assistantBinding : "hermes";
                if (o.chatModeVersion !== root.chatModeVersion && persist.chatMode === "agent") {
                    persist.chatMode = "ask";
                    root.agentOptInNotice = true;
                    migrated = true;
                }
                if (typeof o.idleAnimEnabled === "boolean")
                    persist.idleAnimEnabled = o.idleAnimEnabled;
                if (typeof o.activityLevel === "string")
                    persist.activityLevel = o.activityLevel;
                if (typeof o.wanderEnabled === "boolean")
                    persist.wanderEnabled = o.wanderEnabled;
                if (typeof o.sleepAtNest === "boolean")
                    persist.sleepAtNest = o.sleepAtNest;
                if (typeof o.reactions === "string")
                    persist.reactions = JSON.stringify(Reactions.sanitizeSettings(root._parseJson(o.reactions)));
                // _parseJson may hand back null/array/scalar for valid but
                // non-object JSON; _sanitizePrefs reads those as {} so one bad
                // value cannot abort the rest of the restore.
                if (typeof o.prefs === "string")
                    persist.prefs = JSON.stringify(root._sanitizePrefs(root._parseJson(o.prefs)));
                if (typeof o.modeLook === "string")
                    persist.modeLook = JSON.stringify(Reactions.sanitizeModeLook(root._parseJson(o.modeLook)));
                if (typeof o.nestEnabled === "boolean")
                    persist.nestEnabled = o.nestEnabled;
                if (typeof o.nestStage === "number")
                    persist.nestStage = o.nestStage;
                if (typeof o.nestProgress === "number")
                    persist.nestProgress = o.nestProgress;
                if (typeof o.state === "string") {
                    switch (o.state) {
                    case "hidden":
                    case "sleeping":
                    case "idle":
                    case "hovering":
                        persist.state = o.state;
                        break;
                    default:
                        persist.state = "idle";
                        break;
                    }
                }
            }
        } catch (e) {
            // Malformed snapshot: sanitize() below recovers to defaults.
        }
        persist.lastActiveMs = Date.now();
        root.sanitize();
        root._restoring = false;
        root._restored = true;
        // Persist the migration (with chatModeVersion) so it runs once.
        if (migrated)
            root.markDirty();
    }

    // Direct-assigned preference keys (bound straight from the settings
    // UI, bypassing the mutating functions below) still mark the
    // snapshot dirty through their change signals.
    onEnabledChanged: root.markDirty()
    onTipsEnabledChanged: root.markDirty()
    onReducedMotionChanged: root.markDirty()
    onSizeScaleChanged: root.markDirty()
    onSleepMinutesChanged: root.markDirty()
    onEdgeChanged: root.markDirty()
    onBubbleThemeChanged: root.markDirty()
}
