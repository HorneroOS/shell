"""Tier 2 — Boundary Value Analysis & Negative Error Rejection (>= 80 tests, >= 5 per Feature #1-#16).

Probes min/max/just-inside/just-outside thresholds and graceful rejection of
corrupt configs, offline errors, rate-limits, oversized downloads, bad MIMEs,
malformed plugins, unconfirmed display rollbacks, and privacy violations.
"""
from __future__ import annotations

import json
import subprocess
from pathlib import Path

import pytest

try:
    from PIL import Image, ImageFilter

    _HAS_PIL = True
except ImportError:  # ubuntu `tests` CI job has no Pillow
    _HAS_PIL = False

requires_pil = pytest.mark.skipif(not _HAS_PIL, reason="NOT RUN: Pillow (PIL) required")

from qa_helpers import CTL, isolated_env
from tests.e2e.conftest import (
    prepare_e2e_env,
    requires_node,
    requires_qs,
    run_js_module,
    run_qs_scene,
)
from tests.e2e.shims import (
    MockNiriSocketServer,
    assert_frame_delta,
    assert_image_non_blank,
    assert_pixel_art_crisp,
    generate_pixel_art_sprite,
)


def _install_plugin(plugins_dir: Path, pid: str, manifest_text: str, qml_text: str, *, extra: dict | None = None) -> dict:
    pdir = plugins_dir / pid
    pdir.mkdir(parents=True, exist_ok=True)
    (pdir / "manifest.json").write_text(manifest_text, encoding="utf-8")
    (pdir / "Main.qml").write_text(qml_text, encoding="utf-8")
    entry = {
        "id": pid,
        "name": pid,
        "version": "1.0.0",
        "enabled": True,
        "installed": True,
        "trust": "official",
        "placement": "dashboard",
        "entrypoint": "Main.qml",
    }
    if extra:
        entry.update(extra)
    return entry


# ===========================================================================
# Feature #1: Baseline Contract & Corrupt Config Rejection (5 tests)
# ===========================================================================


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t2_f01_horneroctl_unknown_subcommand_exits_nonzero(tmp_path):
    env = isolated_env(tmp_path)
    proc = subprocess.run([CTL, "--json", "definitely-unknown-cmd"], capture_output=True, text=True, timeout=15, env=env)
    assert proc.returncode != 0


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t2_f01_horneroctl_mutating_plugin_remove_without_yes_refused(tmp_path):
    env = isolated_env(tmp_path)
    proc = subprocess.run([CTL, "--json", "plugin", "remove", "nonexistent-plugin"], capture_output=True, text=True, timeout=15, env=env)
    assert proc.returncode != 0


@requires_qs
def test_t2_f01_corrupt_shell_json_recovers_to_defaults(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "negative_probe", raw_shell_json="{not valid json!!!")
    assert res["motionProfile"] == "balanced"
    assert res["curveStyle"] == "smooth"
    assert res["themeId"] == "hornero-signal-night"


@requires_qs
def test_t2_f01_empty_shell_json_recovers_to_defaults(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "negative_probe", raw_shell_json="")
    assert res["motionProfile"] == "balanced"
    assert res["themeId"] == "hornero-signal-night"


@requires_qs
def test_t2_f01_incomplete_scheme_json_ignored_preserving_night_palette(e2e_shell_tree, tmp_path):
    wdir = tmp_path / "run"
    wdir.mkdir()
    # Write a truncated/incomplete scheme.json after prepare
    env, paths = prepare_e2e_env(wdir, theme="hornero-signal-night")
    (paths["xdg"] / "state" / "hornero" / "signal" / "scheme.json").write_text(
        json.dumps({"schemaVersion": 2, "id": "broken", "mode": "light", "palette": {"ground": "#FFFFFF"}}),
        encoding="utf-8",
    )
    env["E2E_SCENE"] = "theme_surface"
    from tests.e2e.conftest import DBUS_RUN_SESSION, QS
    import shutil

    try:
        proc = subprocess.run([DBUS_RUN_SESSION, "--", QS, "-p", str(e2e_shell_tree), "--no-duplicate"], capture_output=True, text=True, timeout=60, env=env, cwd=wdir)
    finally:
        shutil.rmtree(paths["rt_dir"], ignore_errors=True)
    lines = [ln for ln in (proc.stdout + proc.stderr).splitlines() if "E2E_JSON " in ln]
    assert lines
    res = json.loads(lines[-1].split("E2E_JSON ", 1)[1])
    assert res["ground"].lower() == "#0c1016"


# ===========================================================================
# Feature #2: Plugin Isolation, Schema Rejection & Trust Gate (6 tests)
# ===========================================================================


@requires_qs
def test_t2_f02_malformed_plugin_manifest_isolated_from_healthy_neighbor(e2e_shell_tree, tmp_path):
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    bad = _install_plugin(plugins_dir, "e2e-bad-json", "{invalid-json", "import QtQuick\nItem {}\n")
    good = _install_plugin(
        plugins_dir,
        "e2e-good-neighbor",
        json.dumps({"schemaVersion": 3, "id": "e2e-good-neighbor", "name": "Good", "version": "1.0.0", "pluginKit": 3, "placement": "dashboard", "entrypoint": "Main.qml", "files": ["Main.qml"]}),
        'import QtQuick\nimport Hornero.PluginKit\nUiCard { title: "Good"; implicitWidth: 180; implicitHeight: 80 }\n',
    )
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "plugins_companions", plugin_entries=[bad, good])
    by_id = {p["id"]: p for p in res["plugins"]}
    assert by_id["e2e-bad-json"]["state"] == "failed"
    assert by_id["e2e-good-neighbor"]["state"] == "loaded"


@requires_qs
def test_t2_f02_plugin_id_directory_mismatch_marks_failed(e2e_shell_tree, tmp_path):
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    bad = _install_plugin(
        plugins_dir,
        "e2e-dir-id",
        json.dumps({"schemaVersion": 3, "id": "different-id", "name": "Mismatch", "version": "1.0.0", "pluginKit": 3, "placement": "dashboard", "entrypoint": "Main.qml", "files": ["Main.qml"]}),
        "import QtQuick\nItem {}\n",
    )
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "plugins_companions", plugin_entries=[bad])
    assert res["plugins"][0]["state"] == "failed"
    assert "match" in res["plugins"][0]["detail"].lower()


@requires_qs
def test_t2_f02_plugin_schema_v2_material_era_rejected(e2e_shell_tree, tmp_path):
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    old = _install_plugin(
        plugins_dir,
        "e2e-legacy-v2",
        json.dumps({"schemaVersion": 2, "id": "e2e-legacy-v2", "name": "Old", "version": "1.0.0", "placement": "dashboard", "entrypoint": "Main.qml", "files": ["Main.qml"]}),
        "import QtQuick\nItem {}\n",
    )
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "plugins_companions", plugin_entries=[old])
    assert res["plugins"][0]["state"] == "failed"
    assert "PluginKit 3" in res["plugins"][0]["detail"]


@requires_qs
def test_t2_f02_untrusted_or_reauth_required_plugin_blocked_from_loading(e2e_shell_tree, tmp_path):
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    untrusted = _install_plugin(
        plugins_dir,
        "e2e-reauth-plugin",
        json.dumps({"schemaVersion": 3, "id": "e2e-reauth-plugin", "name": "Untrusted", "version": "1.0.0", "pluginKit": 3, "placement": "dashboard", "entrypoint": "Main.qml", "files": ["Main.qml"]}),
        "import QtQuick\nItem {}\n",
        extra={"trust": "reauth_required"},
    )
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "plugins_companions", plugin_entries=[untrusted])
    assert res["plugins"][0]["state"] == "blocked"
    assert res["loaded"] == 0


@requires_qs
def test_t2_f02_data_only_plugin_without_kit_6_rejected(e2e_shell_tree, tmp_path):
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    bad_data = _install_plugin(
        plugins_dir,
        "e2e-bad-dataonly",
        json.dumps({"schemaVersion": 3, "id": "e2e-bad-dataonly", "name": "BadData", "version": "1.0.0", "pluginKit": 3, "dataOnly": True, "placement": "background", "entrypoint": "Main.qml", "files": ["Main.qml"]}),
        "import QtQuick\nItem {}\n",
        extra={"placement": "background"},
    )
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "plugins_companions", plugin_entries=[bad_data])
    assert res["plugins"][0]["state"] == "failed"


@requires_node
def test_t2_f02_extensionstore_rejects_path_traversal_and_invalid_verbs():
    out = run_js_module(
        "services/extensionstore.js",
        """
console.log(JSON.stringify({
  badVerb: commandFor("nuke", "hornero-calendar", ""),
  traversal: commandFor("install", "../etc/passwd", ""),
  trailingDash: commandFor("install", "bad-", ""),
  badRev: commandFor("install", "hornero-calendar", "not-sha")
}));
""",
    )
    assert out["badVerb"] == []
    assert out["traversal"] == []
    assert out["trailingDash"] == []
    assert "--revision" not in out["badRev"]


# ===========================================================================
# Feature #3: Motion System Boundaries (6 tests)
# ===========================================================================


@requires_qs
def test_t2_f03_curve_style_bouncy_maps_to_lively_capped_at_6_percent(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", curve_style="bouncy")
    assert res["curveStyle"] == "lively"
    assert res["settleOvershoot"] <= 0.06
    assert res["settleFastOvershoot"] <= 0.06


@requires_qs
def test_t2_f03_curve_style_unknown_falls_back_to_smooth(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", curve_style="elastic-hyper")
    assert res["curveStyle"] == "smooth"
    assert res["settleOvershoot"] <= 0.04


@requires_qs
def test_t2_f03_motion_profile_unknown_falls_back_to_balanced(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="turbo-invalid")
    assert res["motionProfile"] == "balanced"


@requires_qs
@pytest.mark.parametrize("raw_ratio,expected", [(0.1, 1.0), (9.5, 2.5)])
def test_t2_f03_trail_ratio_clamped_to_1_0_and_2_5_bounds(e2e_shell_tree, tmp_path, raw_ratio, expected):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", trail_ratio=raw_ratio)
    assert res["trail100"] == round(100 * expected)


@requires_qs
def test_t2_f03_reduced_motion_forces_zero_spatial_and_fade_le_90ms(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", reduced_motion=True)
    assert res["choreoEff100"] == 0
    assert res["choreoTravel24"] == 0
    assert res["fadeMs"] <= 90
    assert res["kitReduced"] is True


# ===========================================================================
# Feature #4: Bar Floor 24px, Popout Clamping & Lock Redaction (5 tests)
# ===========================================================================


@requires_node
def test_t2_f04_bargeometry_enforces_24px_floor_and_96px_ceiling():
    out = run_js_module(
        "modules/controlcenter/taskbar/bargeometry.js",
        """
const b = [{ edge: "top", style: "attached", reserve: true, margin: 6, thickness: 40, density: "values", groups: {} }];
console.log(JSON.stringify({
  minT: setBarField(b, 0, "thickness", 1)[0].thickness,
  exactFloor: setBarField(b, 0, "thickness", 24)[0].thickness,
  maxT: setBarField(b, 0, "thickness", 500)[0].thickness,
  minM: setBarField(b, 0, "margin", -10)[0].margin,
  maxM: setBarField(b, 0, "margin", 99)[0].margin
}));
""",
    )
    assert out == {"minT": 24, "exactFloor": 24, "maxT": 128, "minM": 0, "maxM": 48}


@requires_node
def test_t2_f04_bargeometry_rejects_invalid_edge_style_density():
    out = run_js_module(
        "modules/controlcenter/taskbar/bargeometry.js",
        """
const b = [{ edge: "top", style: "attached", reserve: true, margin: 6, thickness: 40, density: "values", groups: {} }];
console.log(JSON.stringify({
  edge: setBarField(b, 0, "edge", "diagonal")[0].edge,
  style: setBarField(b, 0, "style", "glass")[0].style,
  density: setBarField(b, 0, "density", "ultra")[0].density
}));
""",
    )
    assert out == {"edge": "top", "style": "attached", "density": "values"}


@requires_node
def test_t2_f04_calendarevents_redacts_private_titles_when_locked():
    out = run_js_module(
        "services/calendarevents.js",
        'console.log(JSON.stringify({ locked: redactedTitle({ title: "Secret Board Meeting" }, true), unlocked: redactedTitle({ title: "Secret Board Meeting" }, false) }));',
    )
    assert out["locked"] == "Private event"
    assert out["unlocked"] == "Secret Board Meeting"


@requires_node
def test_t2_f04_placement_clamps_oversized_popup_to_small_screen():
    out = run_js_module(
        "components/placement/Placement.js",
        """
const p = solve({
  trigger: { x: 10, y: 4, width: 30, height: 24 },
  bar: { edge: "top", style: "attached", thickness: 28, margin: 0 },
  screen: { x: 0, y: 0, width: 640, height: 480, scale: 1.0, reserved: { top: 28, bottom: 0, left: 0, right: 0 } },
  size: { width: 900, height: 800 }
});
console.log(JSON.stringify(p));
""",
    )
    assert out["width"] <= 640 and out["height"] <= 452
    assert out["scroll"] is True


@requires_qs
def test_t2_f04_compact_1366x768_bar_matrix_never_clips_offscreen(e2e_shell_tree, tmp_path):
    png = tmp_path / "compact_768.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cozy-minimal",
        screen_w=1366,
        screen_h=768,
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["issues"] == []
    assert_image_non_blank(png)


# ===========================================================================
# Feature #5: Companions & Welcome Boundaries (5 tests)
# ===========================================================================


@requires_qs
def test_t2_f05_companion_reduced_motion_holds_frame_zero(e2e_shell_tree, tmp_path):
    sprite_dir = tmp_path / "sprites"
    generate_pixel_art_sprite(sprite_dir / "javi.png", grid_w=8, grid_h=8, scale=4)
    png = tmp_path / "comp_reduced.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "plugins_companions",
        reduced_motion=True,
        extra_env={"E2E_OUT": str(png), "E2E_SPRITE_BASE": str(sprite_dir), "E2E_SPRITE_FILE": "javi.png"},
    )
    assert res["companionReducedMotion"] is True
    assert res["companionFrameIdx"] == 0
    assert_image_non_blank(png)


@requires_node
def test_t2_f05_companionpacks_rejects_traversal_and_invalid_definition():
    out = run_js_module(
        "modules/companion/companionpacks.js",
        """
console.log(JSON.stringify({
  badDef: sanitizeDefinition({ id: "Bad Id!", canvas: { width: 10, height: 10 }, skins: {} }),
  traversal: _safePath("../secret.png"),
  urlScheme: _safePath("file:///etc/passwd")
}));
""",
    )
    assert out == {"badDef": None, "traversal": False, "urlScheme": False}


@requires_node
def test_t2_f05_companionpacks_unknown_action_falls_back_within_same_skin():
    out = run_js_module(
        "modules/companion/companionpacks.js",
        """
const defn = sanitizeDefinition({
  schemaVersion: 1,
  id: "bitin",
  names: { en: "Bitin" },
  defaultSkin: "night",
  canvas: { width: 64, height: 64, pixelArt: true, anchors: { ground: [32, 60], center: [32, 32] } },
  skins: {
    night: {
      names: { en: "Night" },
      animations: { idle: { loop: true, frames: [{ file: "i0.png" }] } }
    }
  }
});
const res = resolveAnimation(defn, "night", "nonexistentAction");
console.log(JSON.stringify({ action: res ? res.action : "" }));
""",
    )
    assert out["action"] == "idle"


@requires_node
def test_t2_f05_welcome_model_rejects_unknown_deep_links():
    out = run_js_module(
        "services/welcome_model.js",
        """
const d1 = validateTypedAction({ type: "drawer", target: "evil-shell" });
const d2 = validateTypedAction({ type: "action", target: "rmRfSlash" });
const d3 = validateTypedAction("javascript:alert(1)");
console.log(JSON.stringify({ d1: d1.valid, d2: d2.valid, d3: d3.valid }));
""",
    )
    assert out == {"d1": False, "d2": False, "d3": False}


@requires_node
def test_t2_f05_welcome_preview_tx_handles_corrupt_patch_safely():
    out = run_js_module(
        "services/welcome_preview_tx.js",
        """
const tx0 = begin(createInitialTx(), { themeId: "hornero-signal-night", layoutPreset: "cockpit", chromaticActive: false }, 1000, "2026-11-30T00:00:00Z");
const tx1 = update(tx0, null);
console.log(JSON.stringify({ dirty: tx1.dirty, theme: tx1.staged.themeId }));
""",
    )
    assert out == {"dirty": False, "theme": "hornero-signal-night"}


# ===========================================================================
# Feature #6: Wallpaper Bounds & Pointer Corruption Rejection (5 tests)
# ===========================================================================


@requires_qs
def test_t2_f06_wallpaper_self_referential_pointer_rejected(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "negative_probe")
    assert res["selfRefCleared"] is True


@requires_qs
def test_t2_f06_wallpaper_reduced_motion_sets_zero_reveal_ms(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", reduced_motion=True)
    assert res["wallpaperRevealMs"] == 0


@requires_qs
def test_t2_f06_wallpaper_empty_discover_query_rejected_without_cli(e2e_shell_tree, tmp_path):
    res, _, paths = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "   "},
    )
    assert "Enter a search query" in res["discoverError"]
    if paths["shim_log"].is_file():
        calls = [json.loads(ln) for ln in paths["shim_log"].read_text(encoding="utf-8").splitlines()]
        assert not any(c["argv"][:2] == ["wallpaper", "discover"] for c in calls)


@requires_qs
def test_t2_f06_wallpaper_gallery_4k_filter_excludes_1080p_items(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "wallpaper_gallery", extra_env={"E2E_ACTION": "filter_4k"}
    )
    assert res["allCount"] >= 4
    assert res["count4k"] >= 2
    assert "glaciar-day-white_3840x2160.png" in res["names4k"], res["names4k"]
    assert "ceibo-red_3840x2160.png" in res["names4k"], res["names4k"]
    assert not any("1920x1080" in n for n in res["names4k"]), res["names4k"]


@requires_qs
def test_t2_f06_wallpaper_origin_clamps_outside_0_1_range(e2e_shell_tree, tmp_path):
    # normalizedOrigin & Wallpapers.setTransitionOrigin clamp out-of-bounds (-120, 4000) to [0.0, 1.0].
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "wallpaper_gallery", extra_env={"E2E_ACTION": "clamp_origin"}
    )
    assert res["ptX"] == pytest.approx(0.0)
    assert res["ptY"] == pytest.approx(1.0)
    assert res["originX"] == pytest.approx(0.0)
    assert res["originY"] == pytest.approx(1.0)


# ===========================================================================
# Feature #7: Offline Discovery Errors, Caps, MIME & Chromatic Guard (6 tests)
# ===========================================================================


@requires_qs
def test_t2_f07_wallpaper_discover_offline_failure_shows_error_cleanly(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        discover_mode="offline",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "patagonia"},
    )
    assert res["discoverError"] != ""
    assert res["resultCount"] == 0


@requires_qs
def test_t2_f07_wallpaper_discover_429_rate_limit_shows_error_cleanly(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        discover_mode="429",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "patagonia"},
    )
    assert res["discoverError"] != ""
    assert res["resultCount"] == 0


@requires_qs
def test_t2_f07_wallpaper_discover_monotonic_cancel_discards_stale_seq(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        discover_mode="slow",
        extra_env={"E2E_ACTION": "discover_cancel", "E2E_QUERY": "andes"},
    )
    assert res["seq2"] > res["seq1"]
    assert res["lastQuery"] == "andes retry"


@requires_qs
def test_t2_f07_horneroctl_shim_rejects_oversized_25mib_download(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        download_mode="oversized",
        extra_env={"E2E_ACTION": "download_fail"},
    )
    assert res["downloadingUrl"] == ""
    assert "25 MiB" in res["discoverError"]


@requires_qs
def test_t2_f07_horneroctl_shim_rejects_bad_mime_download(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        download_mode="bad_mime",
        extra_env={"E2E_ACTION": "download_fail"},
    )
    assert res["downloadingUrl"] == ""
    assert "text/html" in res["discoverError"]


@requires_qs
def test_t2_f07_fixed_night_theme_unaffected_by_olive_wallpaper(e2e_shell_tree, tmp_path):
    res, _, paths = run_qs_scene(e2e_shell_tree, tmp_path, "theme_surface", theme="hornero-signal-night")
    # Even with olive wallpaper present in walls_dir, fixed Night theme keeps canonical Night ground
    assert res["isChromatic"] is False
    assert res["ground"].lower() == "#0c1016"


# ===========================================================================
# Feature #8: LiquidGauge, EQ Safety/Studio Guard & Lyrics Errors (5 tests)
# ===========================================================================


@requires_qs
def test_t2_f08_liquid_gauge_clamps_above_1_and_below_0(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "living_panels", extra_env={"E2E_ACTION": "liquid_clamp"}
    )
    assert res["highVal"] == pytest.approx(1.0)
    assert res["lowVal"] == pytest.approx(0.0)


@requires_qs
def test_t2_f08_audio_eq_studio_bypass_refuses_without_force(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "living_panels",
        eq_status={"backend": "pipewire", "studio_bypass": True, "bands": [0] * 10},
        extra_env={"E2E_ACTION": "eq_apply_studio"},
    )
    assert res["eqStudioGuarded"] is True
    assert res["eqBypassed"] is True
    assert "bypass" in res["eqStatusText"] and "force" in res["eqStatusText"]


@requires_node
def test_t2_f08_lyrics_malformed_lrc_returns_unsynced_empty():
    out = run_js_module(
        "services/lyrics.js",
        """
const p = parseLrc("not a valid lrc timestamp");
console.log(JSON.stringify({ synced: p.synced, lines: p.lines.length, idx: activeLineIndex(p.lines, 10) }));
""",
    )
    assert out["synced"] is False
    assert out["idx"] == -1


@requires_node
def test_t2_f08_lyrics_lrclib_404_and_corrupt_json_rejected():
    out = run_js_module(
        "services/lyrics.js",
        """
const missing = parseLrclibResponse(JSON.stringify({ code: 404 }));
const corrupt = parseLrclibResponse("{bad");
console.log(JSON.stringify({ m: missing.ok, c: corrupt.ok }));
""",
    )
    assert out == {"m": False, "c": False}


@requires_qs
def test_t2_f08_battery_popout_honest_no_battery_fallback(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "bar_matrix", preset_name="cockpit", extra_env={"E2E_POPOUT": "battery"}
    )
    assert res["popoutVisible"] is True
    assert res["issues"] == []
    texts = res["popoutTexts"]
    if not res["batteryGaugeVisible"]:
        assert any("No battery detected" in t for t in texts), texts
        assert any("Power profile:" in t for t in texts), texts
        assert not any("Low battery" in t for t in texts), texts
    else:
        assert any("%" in t for t in texts), texts


# ===========================================================================
# Feature #9: Safe Displays 15s Rollback & Temporal Error Cases (5 tests)
# ===========================================================================


@requires_qs
def test_t2_f09_displays_unconfirmed_15s_auto_rollback_reverts(e2e_shell_tree, tmp_path):
    sock = tmp_path / "niri.sock"
    with MockNiriSocketServer(sock) as srv:
        res, _, paths = run_qs_scene(
            e2e_shell_tree,
            tmp_path,
            "living_panels",
            compositor="niri",
            niri_socket=srv.socket_path,
            extra_env={"E2E_ACTION": "displays_rollback"},
        )
    assert res["startedCountdown"] == 15
    assert res["safetyAfter"] is False
    assert "Reverted" in res["actionText"]
    calls = [json.loads(ln) for ln in paths["shim_log"].read_text(encoding="utf-8").splitlines()]
    assert any(c["bin"] == "niri" and c["argv"][:2] == ["msg", "output"] for c in calls)


@requires_node
def test_t2_f09_calendarevents_malformed_and_cancelled_ics_ignored():
    out = run_js_module(
        "services/calendarevents.js",
        """
const ics = "BEGIN:VCALENDAR\\nBEGIN:VEVENT\\nUID:c1\\nDTSTART:20261130T100000Z\\nSUMMARY:Cancelled\\nSTATUS:CANCELLED\\nEND:VEVENT\\nEND:VCALENDAR";
const bad = parseIcs("garbage", {id: "x"}, 0, 9999999999999);
const can = parseIcs(ics, {id: "x"}, new Date(2026,10,29).getTime(), new Date(2026,11,2).getTime());
console.log(JSON.stringify({ badCount: bad.events.length, canCount: can.events.length }));
""",
    )
    assert out == {"badCount": 0, "canCount": 0}


@requires_node
def test_t2_f09_calendarevents_exdate_excludes_specific_occurrence():
    out = run_js_module(
        "services/calendarevents.js",
        """
const ics = "BEGIN:VCALENDAR\\nBEGIN:VEVENT\\nUID:d1\\nDTSTART:20261130T090000\\nRRULE:FREQ=DAILY;COUNT=2\\nEXDATE:20261201T090000\\nSUMMARY:Standup\\nEND:VEVENT\\nEND:VCALENDAR";
const p = parseIcs(ics, {id: "w"}, new Date(2026,10,29).getTime(), new Date(2026,11,3).getTime());
console.log(JSON.stringify({ count: p.events.length }));
""",
    )
    assert out["count"] == 1


@requires_qs
def test_t2_f09_orbital_clock_weather_forced_linear_under_reduced_motion(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels", reduced_motion=True)
    assert res["orbitalBefore"] is False


@requires_qs
def test_t2_f09_empty_calendar_events_returns_zero_without_error(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "negative_probe")
    assert res["calEmpty"] == 0


# ===========================================================================
# Feature #10: Workstation Insights Privacy & Launcher Security Boundaries (6 tests)
# ===========================================================================


@requires_node
def test_t2_f10_insights_refuses_recording_in_all_6_privacy_states():
    out = run_js_module(
        "services/workstationinsights.js",
        """
const now = new Date(2026, 10, 30, 14, 0, 0).getTime();
const b = emptyLedger();
console.log(JSON.stringify([
  recordSample(b, { enabled: false, appId: "kitty", deltaSeconds: 60, nowMs: now }).recorded,
  recordSample(b, { enabled: true, paused: true, appId: "kitty", deltaSeconds: 60, nowMs: now }).recorded,
  recordSample(b, { enabled: true, privateSession: true, appId: "kitty", deltaSeconds: 60, nowMs: now }).recorded,
  recordSample(b, { enabled: true, idle: true, appId: "kitty", deltaSeconds: 60, nowMs: now }).recorded,
  recordSample(b, { enabled: true, locked: true, appId: "kitty", deltaSeconds: 60, nowMs: now }).recorded,
  recordSample(b, { enabled: true, appId: "keepassxc", excludedApps: ["keepassxc"], deltaSeconds: 60, nowMs: now }).recorded
]));
""",
    )
    assert out == [False, False, False, False, False, False]


@requires_node
def test_t2_f10_insights_prunes_days_beyond_retention_window():
    out = run_js_module(
        "services/workstationinsights.js",
        """
const now = new Date(2026, 10, 30, 14, 0, 0).getTime();
let l = emptyLedger();
l.days["2020-01-01"] = { totalSeconds: 500, agentActivitySeconds: 0, apps: { kitty: 500 }, hours: emptyHours(), categories: emptyCategories() };
l = pruneRetention(l, 30, now);
console.log(JSON.stringify({ keptOld: !!l.days["2020-01-01"] }));
""",
    )
    assert out["keptOld"] is False


@requires_node
def test_t2_f10_insights_zero_secrets_titles_or_tokens_in_export():
    out = run_js_module(
        "services/workstationinsights.js",
        """
const now = new Date(2026, 10, 30, 14, 0, 0).getTime();
let l = emptyLedger();
l.enabled = true;
l = recordSample(l, { enabled: true, appId: "code", windowTitle: "ghp_SECRET_TOKEN_12345", prompt: "secret prompt", deltaSeconds: 60, nowMs: now }).ledger;
const dumped = exportJson(l);
console.log(JSON.stringify({ hasSecret: dumped.includes("ghp_SECRET") || dumped.includes("secret prompt") }));
""",
    )
    assert out["hasSecret"] is False


@requires_node
def test_t2_f10_launcher_websearch_rejects_javascript_and_file_urls():
    out = run_js_module(
        "modules/launcher/services/websearch.js",
        """
console.log(JSON.stringify({
  js: isSafeHttpUrl("javascript:alert(1)"),
  file: isSafeHttpUrl("file:///etc/shadow"),
  data: isSafeHttpUrl("data:text/html,<script>1</script>")
}));
""",
    )
    assert out == {"js": False, "file": False, "data": False}


@requires_node
def test_t2_f10_launcher_calcparser_offline_fx_returns_fx_offline():
    out = run_js_module(
        "modules/launcher/services/calcparser.js",
        'clearFxRates(); console.log(JSON.stringify(evaluate("100 usd to eur")));',
    )
    assert out["ok"] is False and out["error"] == "fx_offline"


@requires_node
def test_t2_f10_launcher_calcparser_division_by_zero_safe():
    out = run_js_module(
        "modules/launcher/services/calcparser.js",
        'console.log(JSON.stringify({ div0: evaluate("10 / 0").ok, bad: evaluate("+++").ok }));',
    )
    assert out == {"div0": False, "bad": False}


# ===========================================================================
# Feature #11: Idle Suspension & Override Ceilings (5 tests)
# ===========================================================================


@requires_node
def test_t2_f11_experience_gaming_mode_rejects_motion_and_glow_overrides():
    out = run_js_module(
        "services/experience.js",
        """
const merged = resolve("gaming", { gaming: { motion: "full", glow: true, scanlines: true } });
console.log(JSON.stringify({ motion: merged.fields.motion, glow: merged.fields.glow, scanlines: merged.fields.scanlines }));
""",
    )
    assert out == {"motion": "off", "glow": False, "scanlines": False}


@requires_qs
def test_t2_f11_reduced_motion_overrides_expressive_profile(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="expressive", reduced_motion=True)
    assert res["motionProfile"] == "reduced"
    assert res["effectiveLevel"] == "off"
    assert res["themeTransitionMs"] == 0


@requires_node
def test_t2_f11_workstation_insights_idle_blocks_human_time_only():
    out = run_js_module(
        "services/workstationinsights.js",
        """
const now = new Date(2026, 10, 30, 14, 0, 0).getTime();
let l = emptyLedger();
l.enabled = true;
l = recordSample(l, { enabled: true, idle: true, appId: "code", agentActive: true, deltaSeconds: 90, nowMs: now }).ledger;
console.log(JSON.stringify({ human: todayTotalSeconds(l, now), agent: todayAgentActivitySeconds(l, now) }));
""",
    )
    assert out == {"human": 0, "agent": 90}


@requires_qs
def test_t2_f11_liquid_gauge_stops_wave_in_performance_profile(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels", motion_profile="performance")
    assert res["liquidWaveInReduced"] is None or res["liquidWaveInReduced"] is False


@requires_qs
def test_t2_f11_pluginkit_glow_budget_rations_max_3_simultaneous(e2e_shell_tree, tmp_path):
    # 1. Probe real services/Experience.qml + real ExperienceBridge.qml in offscreen Quickshell
    qs_dir = tmp_path / "qs_glow"
    qs_dir.mkdir()
    res, _, _ = run_qs_scene(e2e_shell_tree, qs_dir, "glow_budget")
    assert res["glowLimit"] == 3
    assert res["bridgeGlowLimit"] == 3
    assert res["heldBefore"] == 0
    assert res["a1"] is True and res["a2"] is True and res["a3"] is True
    assert res["a4Denied"] is False
    assert res["reserveDenied"] is False
    assert res["afterRelease"] is True
    assert res["heldPeak"] == 3
    assert res["heldAfterCleanup"] == 0

    # 2. Also verify standalone PluginKit qmltestrunner contract
    import pluginkit_harness
    from tests.e2e.conftest import QMLTESTRUNNER

    if not QMLTESTRUNNER:
        pytest.skip("NOT RUN: qmltestrunner required")
    kit_dir = tmp_path / "kit_glow"
    kit_dir.mkdir()
    pluginkit_harness.build(kit_dir, experience="signal")
    tst = kit_dir / "tst_glow.qml"
    tst.write_text(
        """import QtQuick
import QtTest
import Hornero.PluginKit
Item {
    width: 100; height: 100
    TestCase {
        name: "GlowLimit"
        function test_limit_three() {
            verify(ExperienceBridge.acquireGlow("a", 0))
            verify(ExperienceBridge.acquireGlow("b", 0))
            verify(ExperienceBridge.acquireGlow("c", 0))
            verify(!ExperienceBridge.acquireGlow("d", 0), "4th glow must be denied")
            ExperienceBridge.releaseGlow("a")
            verify(ExperienceBridge.acquireGlow("d", 0), "released slot allows d")
        }
    }
}
""",
        encoding="utf-8",
    )
    proc = subprocess.run(
        [QMLTESTRUNNER, "-import", str(kit_dir), "-input", str(tst)],
        capture_output=True, text=True, timeout=60,
        env={"PATH": pluginkit_harness.os.environ["PATH"], "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1"},
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr


# ===========================================================================
# Feature #12: Compositor Malformed IPC, Fallbacks & Contrast Extremes (5 tests)
# ===========================================================================


@requires_qs
def test_t2_f12_niri_malformed_event_line_ignored_without_crash(e2e_shell_tree, tmp_path):
    sock = tmp_path / "niri.sock"
    wdir = tmp_path / "run"
    wdir.mkdir()
    custom_bin = wdir / "custom_bin"
    # Custom niri shim emitting a malformed JSON line followed by valid workspaces
    custom_bin.mkdir(parents=True, exist_ok=True)
    niri_bin = custom_bin / "niri"
    niri_bin.write_text(
        """#!/usr/bin/env python3
import json, signal, sys, time
if sys.argv[1:4] == ["msg", "--json", "outputs"]:
    print(json.dumps({"DP-1": {"name": "DP-1", "modes": [{"refresh_rate": 60000}], "current_mode": 0, "logical": {"scale": 1.0}}}))
elif sys.argv[1:4] == ["msg", "--json", "event-stream"]:
    print("{broken-json-line", flush=True)
    print(json.dumps({"WorkspacesChanged": {"workspaces": [{"id": 1, "idx": 1, "name": "ok", "output": "DP-1", "is_active": True, "is_focused": True}]}}), flush=True)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    while True: time.sleep(0.5)
""",
        encoding="utf-8",
    )
    niri_bin.chmod(0o755)
    with MockNiriSocketServer(sock) as srv:
        res, log, _ = run_qs_scene(
            e2e_shell_tree,
            wdir,
            "compositor_parity",
            compositor="niri",
            niri_socket=srv.socket_path,
            allow_qml_errors=True,
            extra_env={"PATH": f"{custom_bin}:{wdir / 'bin'}:/usr/bin:/bin"},
        )
    assert "[Compositor:Niri] Ignoring invalid event JSON" in log
    assert "ReferenceError:" not in log and "TypeError:" not in log
    assert res["backendId"] == "niri"
    assert res["niriWorkspacesCount"] == 1


@requires_qs
def test_t2_f12_niri_err_socket_reply_handled_without_hang(e2e_shell_tree, tmp_path):
    sock = tmp_path / "niri_err.sock"
    with MockNiriSocketServer(sock, reply={"Err": "No such workspace"}) as srv:
        res, _, _ = run_qs_scene(
            e2e_shell_tree, tmp_path, "compositor_parity", compositor="niri", niri_socket=srv.socket_path
        )
    assert res["isNiri"] is True


@requires_qs
def test_t2_f12_niri_cursor_origin_falls_back_to_center(e2e_shell_tree, tmp_path):
    sock = tmp_path / "niri_origin.sock"
    with MockNiriSocketServer(sock) as srv:
        res_cursor, _, _ = run_qs_scene(
            e2e_shell_tree,
            tmp_path,
            "compositor_parity",
            compositor="niri",
            niri_socket=srv.socket_path,
            wallpaper_origin="cursor",
        )
    assert res_cursor["resolvedOrigin"]["x"] == pytest.approx(0.5)
    assert res_cursor["resolvedOrigin"]["y"] == pytest.approx(0.5)
    sub_center = tmp_path / "center"
    sub_center.mkdir()
    with MockNiriSocketServer(sub_center / "niri_center.sock") as srv:
        res_center, _, _ = run_qs_scene(
            e2e_shell_tree,
            sub_center,
            "compositor_parity",
            compositor="niri",
            niri_socket=srv.socket_path,
            wallpaper_origin="center",
        )
    assert res_center["resolvedOrigin"]["x"] == pytest.approx(0.5)
    assert res_center["resolvedOrigin"]["y"] == pytest.approx(0.5)


@requires_node
def test_t2_f12_chromatic_ensure_contrast_hits_extreme_on_impossible_target():
    out = run_js_module(
        "services/chromatic.js",
        'console.log(JSON.stringify({ out: ensureContrast("#808080", "#808080", 21.0) }));',
    )
    assert out["out"] in ("#000000", "#FFFFFF")


@requires_node
def test_t2_f12_clearink_auto_flips_polarity_on_bright_background():
    out = run_js_module(
        "services/clearink.js",
        """
const bgLight = hexLuminance("#FFFFFF");
const cLight = contrast(hexLuminance(LIGHT.ink), bgLight);
const cDark = contrast(hexLuminance(DARK.ink), bgLight);
console.log(JSON.stringify({ cLight: cLight, cDark: cDark }));
""",
    )
    assert out["cLight"] < KEEP_POLARITY if "KEEP_POLARITY" in dir() else out["cLight"] < 4.5
    assert out["cDark"] >= 4.5


# ===========================================================================
# Feature #13: Schema/Matrix Bounds & Harness Robustness (5 tests)
# ===========================================================================


@requires_node
def test_t2_f13_bargeometry_handles_zero_screen_without_nan():
    out = run_js_module(
        "modules/controlcenter/taskbar/bargeometry.js",
        'console.log(JSON.stringify({ r: previewRatio(10, "top", 0, 0), badIdx: setBarField([], 99, "thickness", 40).length }));',
    )
    assert out == {"r": 0, "badIdx": 0}


@requires_node
def test_t2_f13_density_js_clamps_extreme_content_scales():
    out = run_js_module(
        "services/density.js",
        """
const f = factor(1080, 1, true);
console.log(JSON.stringify({ tiny: icon(f, 0.01), huge: text(f, 20.0) }));
""",
    )
    assert out["tiny"] >= 12 and out["huge"] <= 18


@requires_node
def test_t2_f13_extensionstore_malformed_json_returns_no_output():
    out = run_js_module(
        "services/extensionstore.js",
        'console.log(JSON.stringify(parseEnvelope("not-json", 2)));',
    )
    assert out["ok"] is False and out["code"] == "no-output"


@requires_node
def test_t2_f13_deck_js_drops_widgets_when_screen_too_narrow():
    out = run_js_module(
        "services/deck.js",
        """
const comp = compose({ area: { width: 700, height: 600 }, items: items({}, {}) });
console.log(JSON.stringify({ dropped: comp.dropped.length }));
""",
    )
    assert out["dropped"] >= 1


@requires_qs
def test_t2_f13_harness_unknown_scene_reports_error_without_hang(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "nonexistent_scene_999")
    assert res["error"] == "unknown_scene"


# ===========================================================================
# Feature #14: Missing State Files & Config Exclusion Boundaries (5 tests)
# ===========================================================================


@requires_node
def test_t2_f14_profiles_js_handles_null_and_malformed_envelopes():
    out = run_js_module(
        "services/profiles.js",
        'console.log(JSON.stringify({ a: _parseEnvelope(null), b: _parseEnvelope("{bad"), c: _parseJsonArray("bad") }));',
    )
    assert out == {"a": None, "b": None, "c": []}


@requires_node
def test_t2_f14_customisation_js_excludes_user_lists_from_reset():
    out = run_js_module(
        "services/customisation.js",
        """
console.log(JSON.stringify({
  favApps: isCustomisation("launcher.favouriteApps"),
  bars: isCustomisation("bar.bars"),
  motion: isCustomisation("appearance.motionProfile")
}));
""",
    )
    assert out == {"favApps": False, "bars": False, "motion": True}


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t2_f14_horneroctl_invalid_flag_fails_fast(tmp_path):
    env = isolated_env(tmp_path)
    proc = subprocess.run([CTL, "--bogus-flag-xyz"], capture_output=True, text=True, timeout=15, env=env)
    assert proc.returncode != 0


@requires_qs
def test_t2_f14_missing_wallpaper_pointer_does_not_crash(e2e_shell_tree, tmp_path):
    wdir = tmp_path / "run"
    wdir.mkdir()
    env, paths = prepare_e2e_env(wdir)
    (paths["xdg"] / "state" / "hornero" / "wallpaper" / "path").unlink()
    env["E2E_SCENE"] = "wallpaper_gallery"
    from tests.e2e.conftest import DBUS_RUN_SESSION, QS
    import shutil

    try:
        proc = subprocess.run([DBUS_RUN_SESSION, "--", QS, "-p", str(e2e_shell_tree), "--no-duplicate"], capture_output=True, text=True, timeout=60, env=env, cwd=wdir)
    finally:
        shutil.rmtree(paths["rt_dir"], ignore_errors=True)
    assert "E2E_JSON " in (proc.stdout + proc.stderr)


@requires_qs
def test_t2_f14_missing_scheme_json_falls_back_to_signal_night(e2e_shell_tree, tmp_path):
    wdir = tmp_path / "run"
    wdir.mkdir()
    env, paths = prepare_e2e_env(wdir)
    (paths["xdg"] / "state" / "hornero" / "signal" / "scheme.json").unlink()
    env["E2E_SCENE"] = "theme_surface"
    from tests.e2e.conftest import DBUS_RUN_SESSION, QS
    import shutil

    try:
        proc = subprocess.run([DBUS_RUN_SESSION, "--", QS, "-p", str(e2e_shell_tree), "--no-duplicate"], capture_output=True, text=True, timeout=60, env=env, cwd=wdir)
    finally:
        shutil.rmtree(paths["rt_dir"], ignore_errors=True)
    lines = [ln for ln in (proc.stdout + proc.stderr).splitlines() if "E2E_JSON " in ln]
    assert lines
    assert json.loads(lines[-1].split("E2E_JSON ", 1)[1])["themeId"] == "hornero-signal-night"


# ===========================================================================
# Feature #15: Visual Verifier Negative Checks & Edge Viewports (5 tests)
# ===========================================================================


@requires_pil
def test_t2_f15_pillow_non_blank_verifier_rejects_flat_image(tmp_path):
    flat = tmp_path / "flat.png"
    Image.new("RGB", (64, 64), (16, 20, 28)).save(flat)
    with pytest.raises(AssertionError):
        assert_image_non_blank(flat)


@requires_pil
def test_t2_f15_pillow_frame_delta_rejects_identical_frames(tmp_path):
    p1 = tmp_path / "a.png"
    p2 = tmp_path / "b.png"
    im = Image.new("RGB", (64, 64), (12, 16, 22))
    im.save(p1)
    im.save(p2)
    with pytest.raises(AssertionError):
        assert_frame_delta(p1, p2)


@requires_pil
def test_t2_f15_pillow_pixel_art_verifier_rejects_blurred_bilinear_image(tmp_path):
    sharp = tmp_path / "sharp.png"
    generate_pixel_art_sprite(sharp, grid_w=8, grid_h=8, scale=8)
    blurry = tmp_path / "blurry.png"
    im = Image.open(sharp).convert("RGB").filter(ImageFilter.BoxBlur(4))
    im.save(blurry)
    with pytest.raises(AssertionError):
        assert_pixel_art_crisp(blurry, bg_rgb=(27, 36, 48), fg_rgb=(242, 172, 82))


@requires_qs
def test_t2_f15_portrait_1080x1920_clock_popout_stays_inside_viewport(e2e_shell_tree, tmp_path):
    png = tmp_path / "portrait_pop.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        screen_w=1080,
        screen_h=1920,
        extra_env={"E2E_POPOUT": "clock", "E2E_OUT": str(png)},
    )
    assert res["popoutInsideScreen"] is True
    assert_image_non_blank(png)


@requires_qs
def test_t2_f15_4k_uhd_3840x2160_2x_weather_popout_stays_inside_viewport(e2e_shell_tree, tmp_path):
    png = tmp_path / "uhd_pop.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        screen_w=3840,
        screen_h=2160,
        scale_factor=2.0,
        extra_env={"E2E_POPOUT": "weather", "E2E_OUT": str(png)},
    )
    assert res["popoutInsideScreen"] is True
    assert_image_non_blank(png)


# ===========================================================================
# Feature #16: Localization Fallbacks & Corrupt State Safety (5 tests)
# ===========================================================================


@requires_node
def test_t2_f16_extensionstore_unknown_error_returns_empty_guidance():
    out = run_js_module(
        "services/extensionstore.js",
        'console.log(JSON.stringify({ en: guidance("unknown-code", false), es: guidance("unknown-code", true) }));',
    )
    assert out == {"en": "", "es": ""}


@requires_node
def test_t2_f16_welcome_whatsnew_invalid_semver_handled_safely():
    out = run_js_module(
        "services/welcome_whatsnew.js",
        'console.log(JSON.stringify({ parsed: parseSemver("invalid"), unseen: hasUnseenRelease("", "1.0.0") }));',
    )
    assert out == {"parsed": None, "unseen": False}


@requires_node
def test_t2_f16_companionpacks_missing_locale_falls_back_to_english():
    out = run_js_module(
        "modules/companion/companionpacks.js",
        'console.log(JSON.stringify(localizedText({ en: "Hello", es: "Hola" }, "fr_FR")));',
    )
    assert out == "Hello"


@requires_qs
def test_t2_f16_high_contrast_keeps_opaque_ground_even_when_transparency_on(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "theme_surface",
        theme="hornero-signal-night",
        high_contrast=True,
        extra_cfg={"appearance": {"transparency": {"enabled": True, "base": 0.5}}},
    )
    assert res["highContrast"] is True
    assert res["ground"].lower() == "#000000"


@requires_qs
def test_t2_f16_corrupt_experience_json_recovers_without_crash(e2e_shell_tree, tmp_path):
    wdir = tmp_path / "run"
    wdir.mkdir()
    env, paths = prepare_e2e_env(wdir)
    (paths["xdg"] / "state" / "hornero" / "experience.json").write_text("{corrupt-exp!", encoding="utf-8")
    env["E2E_SCENE"] = "motion_probe"
    from tests.e2e.conftest import DBUS_RUN_SESSION, QS
    import shutil

    try:
        proc = subprocess.run([DBUS_RUN_SESSION, "--", QS, "-p", str(e2e_shell_tree), "--no-duplicate"], capture_output=True, text=True, timeout=60, env=env, cwd=wdir)
    finally:
        shutil.rmtree(paths["rt_dir"], ignore_errors=True)
    lines = [ln for ln in (proc.stdout + proc.stderr).splitlines() if "E2E_JSON " in ln]
    assert lines
    assert json.loads(lines[-1].split("E2E_JSON ", 1)[1])["effectiveLevel"] in ("standard", "full")
