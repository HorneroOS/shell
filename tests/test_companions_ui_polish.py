"""Wave 2C: Companions Control Center UI polish, deduplication, pixelArt & motion contracts."""

import importlib.util
import json
import re
from pathlib import Path

from jsonschema import Draft202012Validator

from tests._jsrun import NODE, run_js

ROOT = Path(__file__).resolve().parent.parent
CC = ROOT / "modules" / "controlcenter"
COMP = ROOT / "modules" / "companion"


def test_controlcenter_signal_users_import_qs_services():
    """Every Control Center QML file referencing Signal.palette/tPalette must import qs.services."""
    missing = []
    for path in sorted(CC.rglob("*.qml")):
        text = path.read_text(encoding="utf-8")
        if re.search(r"\bSignal\.(palette|tPalette)\b", text):
            if not re.search(r"^\s*import\s+qs\.services\b", text, re.M):
                missing.append(str(path.relative_to(ROOT)))
    assert not missing, f"Control Center files missing `import qs.services`: {missing}"


def test_companion_deduplication_in_services_and_registry():
    plugins = (ROOT / "services" / "Plugins.qml").read_text(encoding="utf-8")
    assert "function companionList()" in plugins
    assert "byCharacterId" in plugins and "seenKeys" in plugins

    registry = (COMP / "CompanionRegistry.qml").read_text(encoding="utf-8")
    assert "Packs.dedupeCharacters(" in registry
    assert "root._loaders.indexOf(loader) < 0" in registry


@NODE
def test_dedupe_characters_keeps_first_or_official_and_drops_duplicates():
    body = """
const list = [
  { key: "hornero:javi", characterId: "javi", legacy: true, names: { en: "Javi" } },
  { key: "hornero-bitin:bitin", characterId: "bitin", trust: "official", names: { en: "Bitín" } },
  { key: "community-capi:capi", characterId: "capi", trust: "community", names: { en: "Capi (fork)" } },
  { key: "dup-bitin:bitin", characterId: "bitin", trust: "community", names: { en: "Bitín" } },
  { key: "hornero-capi:capi", characterId: "capi", trust: "official", names: { en: "Capi" } },
  { key: "hornero-bitin:bitin", characterId: "bitin", trust: "official", names: { en: "Bitín" } },
  { key: "rogue:javi", characterId: "javi", trust: "community", names: { en: "Fake Javi" } }
];
console.log(JSON.stringify(dedupeCharacters(list)));
"""
    deduped = run_js("companionpacks.js", body)
    assert [c["characterId"] for c in deduped] == ["javi", "bitin", "capi"]
    assert deduped[0]["key"] == "hornero:javi"
    assert deduped[1]["key"] == "hornero-bitin:bitin"
    assert deduped[2]["key"] == "hornero-capi:capi"


def test_companion_collection_section_signal_bezel_redesign():
    section = (CC / "companion" / "CompanionCollectionSection.qml").read_text(encoding="utf-8")
    assert "import qs.services" in section
    assert "import qs.components.motion" in section
    assert "StyledRect" in section
    assert "TactileLayer" in section
    assert "Signal.palette.panel" in section
    assert "Signal.palette.rule" in section
    assert "Signal.palette.ruleStrong" in section
    assert "Signal.palette.signal" in section
    assert "Signal.palette.phosphorWell" in section
    assert "Configured below" in section
    assert "Managed below" not in section
    assert "Add to desktop" in section
    assert "Signal.palette.alert" in section
    assert "canvas?.pixelArt === true" in section

    pane_registry = (CC / "PaneRegistry.qml").read_text(encoding="utf-8")
    m = re.search(r'id:\s*"companion".*?title:\s*qsTr\("([^"]+)"\)', pane_registry, re.S)
    assert m and m.group(1) == "Companions"


def test_pixel_art_schema_validator_sanitizer_and_smooth_bindings():
    schema = json.loads((ROOT / "schemas" / "companion-definition.schema.json").read_text(encoding="utf-8"))
    canvas_props = schema["properties"]["canvas"]["properties"]
    assert canvas_props["pixelArt"] == {"type": "boolean", "default": False}

    spec = importlib.util.spec_from_file_location("hornero_validator_pixelart", ROOT / "scripts/validate_plugin.py")
    assert spec and spec.loader
    validator_mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(validator_mod)

    sample = {
        "schemaVersion": 1,
        "id": "bitin",
        "version": "1.0.0",
        "names": {"en": "Bitín"},
        "provenance": {"author": "HorneroOS", "license": "CC0-1.0"},
        "preview": "preview.png",
        "canvas": {
            "width": 64,
            "height": 64,
            "pixelArt": True,
            "anchors": {"ground": [32, 63], "center": [32, 32]},
        },
        "defaultSkin": "default",
        "capabilities": ["stationary"],
        "skins": {
            "default": {
                "names": {"en": "Default"},
                "animations": {"idle": {"frames": [{"file": "idle.png", "ms": 500}]}},
            }
        },
    }
    assert not list(Draft202012Validator(schema).iter_errors(sample))

    frame_player = (COMP / "CompanionFramePlayer.qml").read_text(encoding="utf-8")
    assert frame_player.count("smooth: !(root.definition?.canvas?.pixelArt === true)") == 2

    data_host = (COMP / "DataCompanionHost.qml").read_text(encoding="utf-8")
    assert "smooth: !(slot.definition?.canvas?.pixelArt === true)" in data_host

    host = (COMP / "CompanionHost.qml").read_text(encoding="utf-8")
    assert "smooth: false" in host


@NODE
def test_companionpacks_preserves_pixel_art_flag_with_false_default():
    body = """
const withFlag = sanitizeDefinition({
  schemaVersion: 1, id: "bitin", version: "1.0.0",
  names: {en: "Bitín"}, preview: "preview.png",
  canvas: {width: 64, height: 64, pixelArt: true, anchors: {ground: [32, 63], center: [32, 32]}},
  defaultSkin: "default", capabilities: ["grounded"],
  skins: {default: {names: {en: "Default"}, animations: {idle: {frames: [{file: "idle.png"}]}}}}
}, "bitin");
const withoutFlag = sanitizeDefinition({
  schemaVersion: 1, id: "capi", version: "1.0.0",
  names: {en: "Capi"}, preview: "preview.png",
  canvas: {width: 64, height: 64, anchors: {ground: [32, 63], center: [32, 32]}},
  defaultSkin: "default", capabilities: ["grounded"],
  skins: {default: {names: {en: "Default"}, animations: {idle: {frames: [{file: "idle.png"}]}}}}
}, "capi");
console.log(JSON.stringify({withFlag: withFlag.canvas.pixelArt, withoutFlag: withoutFlag.canvas.pixelArt}));
"""
    res = run_js("companionpacks.js", body)
    assert res["withFlag"] is True
    assert res["withoutFlag"] is False


def test_unified_reduced_motion_and_smooth_bubble_chat_reveal():
    for fname in ("CompanionHost.qml", "DataCompanionHost.qml", "NestHabitat.qml", "ChatPanel.qml"):
        src = (COMP / fname).read_text(encoding="utf-8")
        assert "Appearance.anim.reduced || CompanionStore.reducedMotion" in src, f"{fname} missing unified reducedMotion"
        assert "import qs.components.motion" in src, f"{fname} missing qs.components.motion"

    for fname in ("CompanionHost.qml", "DataCompanionHost.qml", "NestHabitat.qml"):
        src = (COMP / fname).read_text(encoding="utf-8")
        assert "Choreography.spatial" in src, f"{fname} missing Choreography.spatial"

    host = (COMP / "CompanionHost.qml").read_text(encoding="utf-8")
    assert "surfaceOn" not in host
    assert "remapTimer" not in host

    bubble = (COMP / "Bubble.qml").read_text(encoding="utf-8")
    assert "FadeAnim" in bubble
    assert "Behavior on opacity" in bubble
    assert "visible: opacity > 0" in bubble

    chat = (COMP / "ChatPanel.qml").read_text(encoding="utf-8")
    assert "FadeAnim" in chat
    assert "MotionAnim" in chat
    assert "Choreography.spatial" in chat
    assert "visible: opacity > 0" in chat


def test_data_companion_host_horizontal_mirror_and_runtime_fixes():
    data_host = (COMP / "DataCompanionHost.qml").read_text(encoding="utf-8")
    frame_player = (COMP / "CompanionFramePlayer.qml").read_text(encoding="utf-8")

    # Generic companions mirror horizontally via Scale { xScale }, never Item.scale = -1 (which flips Y upside-down)
    assert "property bool mirror: false" in frame_player
    assert "xScale: root.mirror ? -1 : 1" in frame_player
    assert "mirror: (win.px + win.contentW / 2)" in data_host
    assert "scale: (win.px" not in data_host

    # CompanionFramePlayer.completeReel must not overwrite root.action (destroys DataCompanionHost binding)
    complete_fn = frame_player.split("function completeReel")[1].split("function restart")[0]
    assert "root.action =" not in complete_fn
    assert "onReelChanged:" in frame_player
    assert "onPlayingChanged:" in frame_player
    assert "Component.onCompleted:" in frame_player
    assert "property int _reelSeq" in frame_player
    assert "onReducedMotionChanged:" in frame_player
    assert "sourceSize:" in frame_player

    # DataCompanionHost mask, bubble dismiss, local-delta drag, targetScreen tracking, habitat Accessible
    assert "item: sprite" in data_host and "item: bubble.visible ? bubble : null" in data_host
    assert 'Accessible.name: qsTr("Dismiss companion message")' in data_host
    assert "dragLastX" in data_host and "mapToGlobal" not in data_host
    assert "onTargetScreenChanged:" in data_host
    assert "Accessible.role: Accessible.Graphic" in data_host
    assert "onScreenNameChanged" not in data_host


def test_player_preserves_playing_binding_and_completes_under_reduced_motion():
    player = (COMP / "Player.qml").read_text(encoding="utf-8")
    assert "root.playing = false" not in player
    assert "_oneShotDone" in player
    assert "property int _reelSeq" in player
    assert "root.holdStill ? 0 :" in player
    assert "root.holdStill || root.frames.length <= 1" in player
    assert "onHoldStillChanged:" in player
    assert "onPlayingChanged:" in player
    assert "onPausedChanged:" in player


def test_companion_idle_ambient_and_contrast_a11y_gates():
    host = (COMP / "CompanionHost.qml").read_text(encoding="utf-8")
    habitat = (COMP / "NestHabitat.qml").read_text(encoding="utf-8")
    chat = (COMP / "ChatPanel.qml").read_text(encoding="utf-8")
    bubble = (COMP / "Bubble.qml").read_text(encoding="utf-8")

    # Idle & Performance ambientIntensity gates
    bob_block = host.split("id: bobTimer")[1].split("onTriggered:")[0]
    assert "win.visible" in bob_block
    assert "Choreography.ambientIntensity > 0" in bob_block
    assert "paused: !win.visible || CompanionStore.suppressed" in host
    idle_block = host.split("IdleScheduler {")[1].split("onTriggered:")[0]
    assert "win.visible" in idle_block

    led_block = habitat.split("interval: 700")[1].split("onTriggered:")[0]
    assert "Choreography.ambientIntensity > 0" in led_block

    dot_block = chat.split("interval: 400")[1].split("onTriggered:")[0]
    assert "root.visible" in dot_block
    assert "(Appearance.anim.reduced || CompanionStore.reducedMotion) ? 0.25 : 0.45" in chat

    # ChatPanel WCAG AA contrast & keyboard-accessible activity trace toggle
    assert "color: Signal.palette.ruleStrong" not in chat
    assert "SHOW ACTIVITY TRACE" in chat and "HIDE ACTIVITY TRACE" in chat
    assert "MouseArea" not in chat
    assert "TextButton {" in chat and "horizontalPadding: Appearance.padding.small" in chat

    # CompanionHost right-click menu: Signal Bezel tokens, zero opacity wash, keyboard navigation
    menu_block = host.split("id: menu\n")[1].split("function openWorkbench")[0]
    for banned in ("#fffdf7", "#faf3e3", "#211d17", "#74acdf", "#4a4438", "#f5f1e8", "#201d18", "opacity = 0.6"):
        assert banned not in menu_block, f"CompanionHost menu still has hardcoded {banned}"
    for required in ("Signal.palette.panel", "Signal.palette.ruleStrong", "Signal.palette.raised",
                     "Signal.palette.ink", "Appearance.rounding.small", "Interactive {",
                     "Keys.onUpPressed", "Keys.onDownPressed", "Math.max(28"):
        assert required in menu_block, f"CompanionHost menu missing {required}"

    # Bubble pampa dark/HC contrast
    assert "Signal.light ? Signal.palette.cue : Signal.palette.inverseSignal" in bubble
