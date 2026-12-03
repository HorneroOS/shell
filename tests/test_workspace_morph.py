"""Morph workspace face contracts (Beyond Serpantinum #1, clean-room).

Static contracts: the optional Morph face is selectable by config, never
replaces the default plate, springs only under full/standard motion,
falls back to a short transition on Performance, is instant under
reduced motion, gates every animation on visibility, and adds no
shader, timer or idle loop. Urgency stays legible without the morph.
"""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WS = ROOT / "modules" / "bar" / "components" / "workspaces"
MORPH = (WS / "MorphIndicator.qml").read_text()
STRIP = (WS / "Workspaces.qml").read_text()
CELL = (WS / "Workspace.qml").read_text()
PLATES = (WS / "CellPlates.qml").read_text()
BARCFG = (ROOT / "config" / "BarConfig.qml").read_text()
DEFAULTS = json.loads((ROOT / "config" / "shell.default.json").read_text())["bar"]["workspaces"]
PANE = (ROOT / "modules" / "controlcenter" / "taskbar" / "TaskbarPane.qml").read_text()


def code(src):
    return re.sub(r"//[^\n]*", "", src)


def test_face_is_optional_and_defaults_to_cozy():
    assert DEFAULTS["face"] == "cozy"
    assert 'property string face: "cozy"' in BARCFG
    assert "face: bar.workspaces.face" in (ROOT / "config" / "Config.qml").read_text()
    # Strip selects Morph only for the exact opt-in; factory default matches Cozy personality.
    assert '["plate", "morph", "trace", "cockpit", "minimal", "cozy", "pixel"].includes(Config.bar.workspaces.face)' in STRIP
    assert 'root.activeFace === "morph"' in STRIP
    assert "MorphIndicator" in STRIP and "ActiveIndicator" in STRIP


def test_control_center_exposes_face_selection():
    assert 'qsTr("Workspace indicator")' in PANE
    assert 'qsTr("Morph")' in PANE and 'qsTr("Plate")' in PANE
    assert "Config.bar.workspaces.face = modelData.id" in PANE
    assert "Config.bar.workspaces.face === modelData.id" in PANE


def test_morph_spring_matches_catalogue_and_retargets_from_current():
    # Functional values from serpantinum-motion-catalogue MorphFace.
    assert "spring: 4.4" in MORPH and "damping: 0.56" in MORPH
    assert "SpringAnimation" in MORPH
    # Retarget freezes the live edges before flying to the new cell.
    assert "const s = root.startEdge" in MORPH and "const e = root.endEdge" in MORPH
    assert "root.fromStart = s" in MORPH and "root.fromEnd = e" in MORPH
    assert "onTargetChanged: retarget()" in MORPH
    # Shape: travelling pill lands as capsule/circle via shapeBlend.
    assert "property real shapeBlend" in MORPH
    assert "Math.min(width, height) / 2" in MORPH
    assert "_setShape(0)" in MORPH and "_setShape(1)" in MORPH


def test_motion_profiles_gate_the_morph():
    assert "Choreography.morph && root.visible" in MORPH  # spring only full/standard
    assert "morphShort" in MORPH and "Choreography.quick" in MORPH  # performance: short
    assert "Appearance.anim.reduced" in MORPH  # reduced/off: instant
    assert "root.shapeBlend = targetBlend" in MORPH


def test_no_shader_no_idle_no_timer():
    c = code(MORPH)
    assert "ShaderEffect" not in c and "Shader" not in c and ".frag" not in c
    assert "Timer" not in c
    assert "Animation.Infinite" not in c and "loops:" not in c
    assert "RotationAnimation" not in c  # no idle spin
    # Visibility gating: hidden stops every animation.
    assert "onVisibleChanged" in MORPH
    assert "travel.stop()" in MORPH and "shapeSpring.stop()" in MORPH


def test_morph_is_overlay_and_reuses_existing_data_model():
    # Same provider/model as the plate: no new service, no layout owner.
    assert "Compositor.isNiri" in MORPH and "workspaces.itemAt" in MORPH
    assert "required property Repeater workspaces" in MORPH
    assert "required property Item cells" in MORPH
    assert "Layout." not in code(MORPH)  # overlay never resizes the strip
    assert "services/" not in MORPH


def test_urgency_is_legible_without_the_morph_animation():
    # Urgent is carried by numeral colour, plate border and a11y name,
    # none of which depend on MorphIndicator running.
    assert "isUrgent" in CELL and "root.tone.alert" in CELL
    assert "border.width: urgent ? 1 : 0" in PLATES
    assert 'qsTr("urgent")' in CELL
    assert "MorphIndicator" not in CELL
