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
