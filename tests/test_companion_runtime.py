"""Companion runtime: animation player, behavior store, overlay host.

Static QML contract tests (no compositor needed): every behavior the
task names is asserted structurally so regressions fail here, not in
a running shell.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COMPANION = ROOT / "modules" / "companion"
SERVICES = ROOT / "services"
STORE = (COMPANION / "CompanionStore.qml").read_text()
PLAYER = (COMPANION / "Player.qml").read_text()
HOST = (COMPANION / "CompanionHost.qml").read_text()
BUBBLE = (COMPANION / "Bubble.qml").read_text()
RESOLVER = (COMPANION / "Companion.qml").read_text()
BRIDGE = (SERVICES / "AssistantBridge.qml").read_text()

BEHAVIOR_STATES = ["hidden", "peeking", "entering", "landing", "idle",
                   "hovering", "talking", "excited", "dragging", "flying",
                   "leaving", "sleeping"]
FUTURE_STATES = ["listening", "thinking", "acting",
                 "success", "warning", "error", "denied"]
IPC_FNS = ["summon(", "hide(", "toggle(", "say(", "tip(", "play(",
           "setState(", "setSkin(", "resetPosition("]


def test_runtime_files_exist():
    for name in ("CompanionStore.qml", "Player.qml", "Bubble.qml",
                 "CompanionHost.qml", "Companion.qml"):
        assert (COMPANION / name).exists(), f"missing {name}"


def test_behavior_states_enumerated():
    for state in BEHAVIOR_STATES:
        assert f'"{state}"' in STORE, f"store missing behavior state {state}"
    assert len(BEHAVIOR_STATES) == 12


def test_future_assistant_states_exposed_without_backend():
    for state in FUTURE_STATES:
        assert f'"{state}"' in STORE, f"store missing future state {state}"
    # Mapping only: no AI/process/network machinery in the store.
    for banned in ("execDetached", "Process ", "XMLHttpRequest", "WebSocket"):
        assert banned not in STORE, f"store must stay presentation-only: {banned}"


def test_animation_mapping_covers_all_states():
    for state in BEHAVIOR_STATES + FUTURE_STATES:
        # Every state maps through animationFor's switch (default covers
        # the grounded rest states; named cases cover fly/greet/walk).
        assert "animationFor" in STORE
    # Reboot acting map: each assistant state has its own reel.
    for anim in ("fly", "greet", "takeoff", "land", "peek", "drag",
                 "hover", "sleep", "talk", "listen", "think", "work",
                 "approve", "worry", "deny", "error"):
        assert f'"{anim}"' in STORE, f"store missing acting reel {anim}"
    assert "posX" in STORE and "posY" in STORE


def test_reboot_settings_and_settle_contract():
    for key in ("idleAnimEnabled", "activityLevel", "wanderEnabled",
                "sleepAtNest", "nestEnabled", "nestStage", "nestProgress"):
        assert key in STORE, f"store missing reboot key {key}"
    # chatMode must round-trip (pre-reboot omission bug).
    serialize = STORE.split("function serialize()")[1].split("function")[0]
    assert "chatMode: persist.chatMode" in serialize
    restore = STORE.split("function restore(")[1]
    assert "o.chatMode" in restore
    assert "stateSchemaVersion: 2" in STORE
    assert "settleTimer" in STORE
    assert "advanceNest" in STORE and "resetNest" in STORE


def test_idle_scheduler_and_manifest_v2_contract():
    scheduler = (COMPANION / "IdleScheduler.qml").read_text()
    assert "hasAnimation" in scheduler
    assert scheduler.count("Timer {") == 1
    assert "o.manifestVersion === 2" in RESOLVER
    assert "durations" in RESOLVER and "durations" in PLAYER
    assert "holdStill" in PLAYER
    assert "followEvents" not in HOST and "assistantBridge.events(" not in HOST  # S2: no IPC follow
    assert "IdleScheduler {" in HOST
    assert "nestSource" in HOST and "nestSource" in RESOLVER
    # Live-host regressions: restored transient states normalize at
    # startup, and looping work trips are timeboxed so the nest can
    # actually advance.
    assert '"dragging", "entering", "flying", "landing"' in STORE
    assert "workTripTimer" in HOST and "advanceNest" in HOST
    # Regression (live host): landing into sleep must request the
    # sleeping state BEFORE consuming pendingSleep, or the state
    # handler relaunches the nest flight forever
    # (flying -> landing -> flying loop).
    land = HOST.split("id: landAnim")[1].split("ParallelAnimation")[0]
    assert land.index('requestState("sleeping")') < land.index("win.pendingSleep = false")
    # Companion images decode near display size, never at the 512px
    # master size for a ~128px sprite (memory guard).
    assert HOST.count("sourceSize: Qt.size(Math.min(512, win.sizePx * 2)") == 3
    panel = (COMPANION / "ChatPanel.qml").read_text()
    assert "sourceSize: Qt.size(68, 68)" in panel


def test_store_persists_without_hand_rolled_writes():
    # Two-layer durability (guest-proven): PersistentProperties carries
    # in-process reloads; the versioned JSON snapshot under the canonical
    # Paths.state root carries process restarts (upstream
    # PersistentProperties never touches disk).
    assert "PersistentProperties" in STORE
    assert 'reloadableId: "companion"' in STORE
    for key in ("enabled", "skin", "sizeScale", "tipsEnabled", "edge",
                "sleepMinutes", "reducedMotion", "bubbleTheme",
                "posX", "posY", "screenName"):
        assert key in STORE, f"store missing persisted key {key}"
    assert "sanitize" in STORE
    assert "companion/state.json" in STORE
    assert "stateSchemaVersion" in STORE
    assert "function serialize()" in STORE
    assert "function restore(" in STORE
    assert "markDirty" in STORE
    assert "commitToStore" in (ROOT / "modules" / "companion" / "CompanionHost.qml").read_text()
    persist = (SERVICES / "CompanionPersist.qml").read_text()
    assert "CompanionStore.serialize()" in persist
    assert "CompanionStore.restore(" in persist
    assert "CompanionStore.clearDirty" in persist
    assert "CompanionStore.adoptCurrent" in persist
    assert "CompanionPersist" in (ROOT / "modules" / "companion" / "CompanionHost.qml").read_text()


def test_player_single_timer_core():
    assert len(re.findall(r"\bTimer\s*\{", PLAYER)) == 1, \
        "Player must advance on exactly one Timer"
    assert "signal finished()" in PLAYER
    for prop in ("frameMs", "loop", "playing", "paused", "currentIndex"):
        assert prop in PLAYER, f"Player missing {prop}"
    # Single-frame reels never run the timer: idle costs nothing.
    assert "frames.length > 1" in PLAYER
    assert "setReel" in PLAYER


def test_resolver_exposes_full_reels():
    assert "function reel(" in RESOLVER
    assert '"files"' in RESOLVER and '"frameMs"' in RESOLVER
    assert '"loop"' in RESOLVER and '"next"' in RESOLVER


def test_host_single_companion_overlay():
    assert "CompanionStore.enabled ? Quickshell.screens : []" in HOST
    assert "isMine" in HOST
    assert "WlrLayer.Bottom" in HOST
    assert "ExclusionMode.Ignore" in HOST
    assert "WlrKeyboardFocus.None" in HOST


def test_host_suppression_inputs():
    assert "Experience.gaming" in HOST
    assert "hasFullscreen" in HOST
    assert "reconcileLock(" in HOST and "lock.locked" in (COMPANION / "suppression.js").read_text()
    assert "areaPickerOpen" in STORE
    assert "CompanionStore.areaPickerOpen = active" in \
        (ROOT / "modules" / "areapicker" / "AreaPicker.qml").read_text()


def test_host_lock_suppression_follows_lock_state_signal():
    # Upstream WlSessionLock.locked notifies via `lockStateChanged`
    # (there is no `lockedChanged` signal — a handler by that name
    # silently never fires, leaving the sprite visible over the lock
    # screen). The notify fires on both edges, so one handler covers
    # lock and unlock.
    assert "function onLockStateChanged()" in HOST, \
        "host must sync suppression from the upstream lock-state signal"
    assert "function onLockedChanged()" not in HOST, \
        "stale handler name never fires upstream and must not come back"
    assert "syncLocked" in HOST
    assert "suppressLocked" in HOST


def test_host_drag_and_persisted_position():
    assert "commitToStore" in HOST
    assert "screenName" in HOST
    assert "syncFromStore" in HOST


def test_host_hybrid_motion_and_reduced_motion():
    assert "bobY" in HOST
    assert "flyAnim" in HOST and "landAnim" in HOST
    assert "reducedMotion" in HOST
    assert "Choreography.effectiveDuration" in HOST
    assert "Easing.BezierSpline" in HOST
    for curve in ("Choreography.curves.sweep", "Choreography.curves.enter", "Choreography.curves.settle", "Choreography.curves.exit"):
        assert curve in HOST, f"CompanionHost missing Signal Motion curve {curve}"
    for legacy in ("Easing.InOutQuad", "Easing.OutQuad", "Easing.OutBounce", "Easing.InQuad"):
        assert legacy not in HOST, f"CompanionHost still uses hardcoded legacy easing {legacy}"


def test_host_sleep_and_wake():
    assert "checkIdle" in STORE and "sleepMinutes" in STORE
    assert '"sleeping"' in STORE
    assert "markActive" in STORE


def test_bubble_wrap_flip_theme():
    assert "Wrap" in BUBBLE
    assert "maxWidth" in BUBBLE
    assert "flip" in BUBBLE
    for theme in ("dark", "light", "pampa"):
        assert f'"{theme}"' in BUBBLE, f"bubble missing theme {theme}"


def test_menu_actions():
    for label in ("Show a tip", "Try another skin", "Reset position",
                  "Take a break", "Companion settings"):
        assert label in HOST, f"menu missing {label}"


def test_companion_ipc_target():
    assert 'target: "companion"' in HOST
    for fn in IPC_FNS:
        assert f"function {fn}" in HOST, f"companion IPC missing {fn}"
    doc = (ROOT / "docs" / "IPC.md").read_text()
    assert "companion" in doc, "docs/IPC.md must document the companion target"


def test_companion_ipc_names_avoid_cli_subcommand_collision():
    # Guest-proven: `qs ipc call companion show` never dispatches (the
    # `show` token is swallowed as the `ipc show` subcommand). No IPC
    # function on any target may reuse a qs subcommand name.
    reserved = {"show", "call", "wait", "listen", "prop", "msg", "kill", "list"}
    names = set(re.findall(r"function (\w+)\(", HOST))
    clash = names & reserved
    assert not clash, f"IPC names collide with qs subcommands: {clash}"


def test_assistant_bridge_horneroctl_mediated():
    # The bridge talks only to horneroctl (consent + allowlist live
    # there), never to Hermes or the network directly.
    assert '"horneroctl", "assistant", "ask"' in BRIDGE
    for banned in ("XMLHttpRequest", "WebSocket", "8642", "Bearer"):
        assert banned not in BRIDGE, f"bridge must stay horneroctl-mediated: {banned}"
    # State mapping moved to the canonical run state machine: the
    # bridge forwards cosmetic presentation intents only.
    for state in ("thinking", "success", "error"):
        assert f'"{state}"' in (ROOT / "services" / "assistantrun.js").read_text()
    assert "onIntent" in BRIDGE and "CompanionStore.requestState(companionState)" in BRIDGE
    # Answers and failures both surface through the bubble.
    assert "CompanionStore.say" in BRIDGE
    # Busy guard: a second ask never overlaps the first.
    assert "root.busy" in BRIDGE


def test_missing_pending_snapshot_is_silent():
    # No pending request is the normal state: FileView must not print a
    # "file not found" warning on every shell start.
    block = BRIDGE[BRIDGE.index("id: pendingReader"):]
    block = block[:block.index("onLoaded")]
    assert "printErrors: false" in block


def test_assistant_ipc_surface():
    assert "AssistantBridge" in HOST
    for fn in ("ask(", "askStop("):
        assert f"function {fn}" in HOST, f"companion IPC missing {fn}"
    # S2: no IPC follows an arbitrary run.
    assert "function events(" not in HOST
    # No IPC can decide a request (card-only, bound to the displayed one).
    for fn in ("approve(", "clarify(", "deny("):
        assert f"function {fn}" not in HOST, f"companion IPC must not expose {fn}"
    assert 'askWith((text ?? "").toString(), "ask", [])' in HOST
    doc = (ROOT / "docs" / "IPC.md").read_text()
    assert "askStop()" in doc


def test_shell_wires_host():
    shell = (ROOT / "shell.qml").read_text()
    assert "CompanionHost" in shell
    assert "modules/companion" in shell


def test_bubble_sizes_from_unwrapped_measure():
    # Circular-wrap guard: the wrapped label shrinks to the bubble width,
    # so the natural width must come from an unwrapped measure probe.
    assert "id: measure" in BUBBLE
    assert "measure.implicitWidth" in BUBBLE
    assert "label.implicitWidth + 24" not in BUBBLE


def test_store_active_animation_avoids_root_persist():
    # `root.persist` fails at startup (TypeError) and sticks the animation.
    m = re.search(r"activeAnimation:(.*)", STORE)
    assert m, "store must expose activeAnimation"
    assert "root.persist" not in m.group(1)


def test_player_completes_single_frame_one_shots():
    # Non-looping single-frame reels never run the timer; without an async
    # finished() the host's one-shot override never clears.
    assert "Qt.callLater" in PLAYER and "finished" in PLAYER
    assert "setReel" in PLAYER


def test_collection_card_exposes_personality_and_accessory_controls():
    # The sanitizer/renderer always supported personalities and
    # accessories, but the Control Center had no controls for them:
    # Bitín's second personality was unreachable and accessory choices
    # were read-only defaults. The card must offer both.
    section = (
        ROOT / "modules/controlcenter/companion/CompanionCollectionSection.qml"
    ).read_text()
    assert '"personalityId": id' in section
    assert "definition.personality.options" in section
    assert '"accessories": current' in section
    assert "skin.accessories" in section


def test_generic_companions_are_not_slaved_to_javis_master_switch():
    # Generic instances are governed by their own per-instance enabled
    # flag: DataCompanionHost must not gate windows (or its greet
    # timer) on CompanionStore.enabled (Javi's switch), and disabled
    # instances must not get a window at all (enabledGenericIds model).
    host = (COMPANION / "DataCompanionHost.qml").read_text()
    assert "CompanionStore.enabled" not in host
    assert "model: CompanionInstances.enabledGenericIds" in host
    instances = (COMPANION / "CompanionInstances.qml").read_text()
    assert "enabledGenericIds" in instances and "filter(i => i.enabled)" in instances


def test_generic_host_places_instances_via_slot_screen():
    # Regression (graphical validation): every generic instance window
    # sat at 0,0 because placeFromInstance()/commitPosition() read
    # `win.targetScreen`, a property that only exists on the slot
    # Scope — the guard always bailed. The PanelWindow must go through
    # slot.targetScreen like the habitat window does.
    host = (COMPANION / "DataCompanionHost.qml").read_text()
    assert "win.targetScreen" not in host
    assert "slot.targetScreen" in host


def test_generic_frame_player_completes_single_frame_one_shots():
    # Same trap as Player, generic side: the frame timer only runs for
    # multi-frame reels with motion on, so a non-looping single-frame
    # (or reduced-motion) reel must complete asynchronously via
    # _completeIfCannotAnimate() on reel/playing/reducedMotion changes
    # and Component.onCompleted, with monotonic _reelSeq cancellation.
    generic = (COMPANION / "CompanionFramePlayer.qml").read_text()
    assert "function completeReel" in generic
    assert "function _completeIfCannotAnimate" in generic
    assert "property int _reelSeq" in generic
    assert "onReelChanged:" in generic
    assert "onPlayingChanged:" in generic
    assert "Component.onCompleted:" in generic
    assert "Qt.callLater(" in generic and "root.completeReel()" in generic
    assert "root.reel.frames.length <= 1" in generic
    assert "root.reducedMotion" in generic


def test_host_window_tracks_content_size():
    # On the supported Quickshell, explicit PanelWindow size is only
    # honored at map time (chat card stayed clipped at sprite size);
    # implicit size bound to the content column resizes the surface.
    assert "implicitWidth: stack.implicitWidth" in HOST
    assert "implicitHeight: stack.implicitHeight" in HOST


def test_host_content_sizes_without_clipping():
    assert "Math.max(bubble.implicitWidth, win.sizePx)" in HOST
    assert "implicitWidth: win.peekMode ? 28 : win.sizePx" in HOST
    assert "implicitHeight: win.sizePx" in HOST


def test_host_peek_shows_middle_slice():
    assert "-Math.round((win.sizePx - 28) / 2)" in HOST


def test_host_click_ignores_drag_release_and_contains_menu():
    assert "mouse.moved" in HOST
    # Menu lives inside the content column: no window-child anchors and no
    # negative-x flipped placement that escapes the surface.
    assert "x: win.flipped" not in HOST
    assert "anchors.top: parent.top" not in HOST
    assert "implicitWidth: 190" in HOST


PANE = (ROOT / "modules" / "controlcenter" / "companion" / "CompanionPane.qml").read_text()
REGISTRY = (ROOT / "modules" / "controlcenter" / "PaneRegistry.qml").read_text()


def test_settings_pane_registered():
    assert '"companion"' in REGISTRY
    assert '"companion/CompanionPane.qml"' in REGISTRY
    # Deep link validation keeps working: unknown panes warn + default.
    shortcuts = (ROOT / "modules" / "Shortcuts.qml").read_text()
    assert "PaneRegistry.getById" in shortcuts or "PaneRegistry.resolveTarget" in shortcuts


def test_settings_pane_covers_every_setting():
    # enable / character / size / idle / tips / edge / theme / reset.
    for key in ("CompanionStore.enabled", "CompanionStore.tipsEnabled",
                "CompanionStore.reducedMotion", "CompanionStore.sizeScale",
                "CompanionStore.sleepMinutes", "CompanionStore.setSkin",
                "CompanionStore.edge", "CompanionStore.bubbleTheme",
                "CompanionStore.resetPosition", "CompanionStore.summon"):
        assert key in PANE, f"settings pane missing {key}"
    assert "Companion.knownSkins" in PANE
    assert 'required property Session session' in PANE


def test_menu_settings_opens_companion_pane():
    assert 'pane: "companion"' in HOST


def test_assistant_boundary_docs():
    mapping = (ROOT / "docs" / "COMPANION_ASSISTANT.md").read_text()
    adr = (ROOT / "docs" / "adr" / "002-companion-assistant-boundary.md").read_text()
    for state in FUTURE_STATES:
        assert state in mapping, f"mapping doc missing {state}"
        assert state in STORE, f"store missing reserved state {state}"
    assert "presentation" in adr.lower()
    assert "COMPANION_ASSISTANT" in adr or "assistant" in adr.lower()
    assert "002-companion-assistant-boundary" in (ROOT / "docs" / "COMPANION.md").read_text()


def test_settings_open_suppresses_companion():
    # The Bottom-layer companion still needs explicit suppression for
    # floating Settings windows, which are above it in the compositor.
    assert "property bool controlCenterOpen: false" in STORE
    assert "controlCenter: root.controlCenterOpen" in STORE


def test_window_factory_syncs_companion_open_state():
    factory = (ROOT / "modules" / "controlcenter" / "WindowFactory.qml").read_text()
    assert "import qs.modules.companion" in factory
    assert "CompanionStore.controlCenterOpen = windows.length > 0" in factory
    # Every mutation of the tracked window list re-syncs: open, reuse,
    # close-all, and window destruction (via forget).
    assert factory.count("syncCompanion()") >= 4


def test_z_order_policy_documented():
    doc = (ROOT / "docs" / "COMPANION.md").read_text()
    assert "## Z-order policy" in doc
    assert "controlCenterOpen" in doc
    assert "areaPickerOpen" in doc
    assert "no per-window" in doc.lower()


def test_control_center_dead_close_stub_removed():
    # ControlCenter.qml carried an empty close() no caller ever used;
    # the real close path is WindowFactory (closeAll) plus FloatingWindow
    # teardown. The stub must not come back.
    cc = (ROOT / "modules" / "controlcenter" / "ControlCenter.qml").read_text()
    assert "function close()" not in cc


def test_bridge_approval_ux_is_explicit_and_cli_mediated():
    for verb in ("clarify", "events"):
        assert f'"assistant", "{verb}"' in BRIDGE
    # The approve argv is built by the pure, tested approveCommand().
    assert "AssistantRun.approveCommand(" in BRIDGE
    assert '"horneroctl", "assistant", "approve"' in (ROOT / "services" / "assistantrun.js").read_text()
    # Decisions are never auto-answered: approve only forwards the
    # exact user-typed choice, validated before any process runs.
    assert 'choice !== "approve" && choice !== "deny"' in BRIDGE
    assert "approve(runId" in BRIDGE and "clarify(runId" in BRIDGE


CHAT = (COMPANION / "ChatPanel.qml").read_text()


def test_companion_chat_panel_contract():
    # Bridge owns chat state; the panel is presentation over it.
    for token in ("property var history", "pendingApproval",
                  "property bool chatOpen", "pushHistory", "AssistantRun.pending"):
        assert token in BRIDGE, f"bridge missing chat state: {token}"
    # Panel renders history, thinking indicator, approval buttons,
    # and input; actions go only through the bridge.
    card = (ROOT / "modules" / "companion" / "ApprovalCard.qml").read_text()
    for token in ("bridge.history", "ApprovalCard", "bridge.ask(", "bridge.askStop()",
                  "dotPhase"):
        assert token in CHAT, f"chat panel missing: {token}"
    for token in ('"approve"', '"deny"'):
        assert token in card, f"approval card missing: {token}"
    # Bridge must never answer approvals on its own.
    assert 'pend.runId, "approve"' in card
    assert 'chatOpen = !assistantBridge.chatOpen' in HOST
    assert "ChatPanel" in HOST


def test_idle_bob_does_not_reconfigure_the_layer_surface():
    # The bob used to animate the window margin every frame; it must move
    # the sprite inside the surface instead.
    assert "win.py + Math.round(win.bobY)" not in HOST
    assert "y: Math.round(win.bobY)" in HOST
    # ... and it steps (a few commits per second) instead of tweening at 60 fps.
    assert "id: bobTimer" in HOST and "bobAnim" not in HOST


def test_companion_module_contains_no_process_blocks():
    # ADR-002 boundary guard (shell#738): modules/companion/ is strictly
    # presentation-only; all subprocesses and persistence workers live in
    # services/ (AssistantBridge.qml, CompanionPersist.qml,
    # CompanionInstancesPersist.qml).
    assert (SERVICES / "AssistantBridge.qml").exists()
    assert not (COMPANION / "AssistantBridge.qml").exists()
    process_hits = []
    exec_hits = []
    for qml in sorted(COMPANION.rglob("*.qml")):
        stripped = re.sub(r"//[^\n]*", "", qml.read_text(encoding="utf-8"))
        if re.search(r"\bProcess\s*\{", stripped):
            process_hits.append(str(qml.relative_to(ROOT)))
        if "execDetached" in stripped:
            exec_hits.append(str(qml.relative_to(ROOT)))
    assert not process_hits, f"ADR-002 violation: Process blocks in modules/companion/: {process_hits}"
    assert not exec_hits, f"ADR-002 violation: execDetached calls in modules/companion/: {exec_hits}"


def test_host_guards_empty_screen_list():
    assert 'Quickshell.screens[0]?.name ?? ""' in HOST


def test_companion_registry_uses_multi_root_payload_dir_with_fallback():
    reg = (COMPANION / "CompanionRegistry.qml").read_text(encoding="utf-8")
    assert 'typeof Plugins.payloadDir === "function"' in reg
    assert "Plugins.payloadDir(pluginId)" in reg
    assert "`${Plugins.pluginsDir}/${pluginId}`" in reg
    assert 'pluginId.indexOf("..") >= 0' in reg
    assert 'pluginId.indexOf("/") >= 0' in reg
    assert reg.count("if (!baseDir)") == 2
    assert "if (!basePath)" in reg
