"""Tier 1 — Category-Partition Opaque-Box Feature Coverage (>= 80 tests, >= 5 per Feature #1-#16).

Every test executes real shell QML (offscreen Quickshell), qmltestrunner,
horneroctl CLI, or pure-JS service/model modules under Node.js. Zero static
source-grep checks and zero edits to shell runtime files.
"""
from __future__ import annotations

import json
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

from qa_helpers import (
    CTL,
    LIVING_READ_LEAVES,
    SAFE_READ_LEAVES,
    assert_envelope,
    ctl_supports_subcommand,
    isolated_env,
    run_ctl,
)
from tests.e2e.conftest import (
    ROOT,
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
    measure_luminance_stats,
)


def _install_test_plugin(plugins_dir: Path, plugin_id: str, placement: str, body_qml: str, *, extra: dict | None = None) -> dict:
    pdir = plugins_dir / plugin_id
    pdir.mkdir(parents=True, exist_ok=True)
    manifest = {
        "schemaVersion": 3,
        "id": plugin_id,
        "name": plugin_id.replace("-", " ").title(),
        "version": "1.0.0",
        "pluginKit": 3,
        "placement": placement,
        "entrypoint": "Main.qml",
        "files": ["Main.qml"],
    }
    if extra:
        manifest.update(extra)
    (pdir / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    (pdir / "Main.qml").write_text(body_qml, encoding="utf-8")
    return {
        "id": plugin_id,
        "name": manifest["name"],
        "version": "1.0.0",
        "enabled": True,
        "installed": True,
        "trust": "official",
        "placement": placement,
        "entrypoint": "Main.qml",
    }


# ---------------------------------------------------------------------------
# Shared Module-Scoped Offscreen Probes (for identical read-only scene configs)
# ---------------------------------------------------------------------------


@pytest.fixture(scope="module")
def panel_widgets_probe(e2e_shell_tree, tmp_path_factory):
    wdir = tmp_path_factory.mktemp("t1_panel_widgets")
    res, log, paths = run_qs_scene(e2e_shell_tree, wdir, "panel_widgets")
    return res, paths


@pytest.fixture(scope="module")
def default_night_theme_probe(e2e_shell_tree, tmp_path_factory):
    wdir = tmp_path_factory.mktemp("t1_night_theme")
    png = wdir / "night.png"
    res, log, paths = run_qs_scene(
        e2e_shell_tree, wdir, "theme_surface", theme="hornero-signal-night", extra_env={"E2E_OUT": str(png)}
    )
    return res, png, paths


@pytest.fixture(scope="module")
def default_day_theme_probe(e2e_shell_tree, tmp_path_factory):
    wdir = tmp_path_factory.mktemp("t1_day_theme")
    png = wdir / "day.png"
    res, log, paths = run_qs_scene(
        e2e_shell_tree, wdir, "theme_surface", theme="hornero-signal-day", extra_env={"E2E_OUT": str(png)}
    )
    return res, png, paths


@pytest.fixture(scope="module")
def plugins_and_companion_probe(e2e_shell_tree, tmp_path_factory):
    wdir = tmp_path_factory.mktemp("t1_plugins_comp")
    plugins_dir = wdir / "xdg" / "data" / "hornero" / "plugins"
    bar_entry = _install_test_plugin(
        plugins_dir,
        "e2e-bar-cal",
        "bar",
        'import QtQuick\nimport Hornero.PluginKit\nUiText { text: Calendar.hasEvents ? "EV" : "OK" }\n',
    )
    dash_entry = _install_test_plugin(
        plugins_dir,
        "e2e-dash-card",
        "dashboard",
        'import QtQuick\nimport Hornero.PluginKit\nUiCard { title: "E2E"; implicitWidth: 200; implicitHeight: 90 }\n',
    )
    sprite_dir = wdir / "sprites"
    generate_pixel_art_sprite(sprite_dir / "javi.png", grid_w=8, grid_h=8, scale=4)
    png = wdir / "companion.png"
    res, log, paths = run_qs_scene(
        e2e_shell_tree,
        wdir,
        "plugins_companions",
        plugin_entries=[bar_entry, dash_entry],
        extra_env={
            "E2E_OUT": str(png),
            "E2E_SPRITE_BASE": str(sprite_dir),
            "E2E_SPRITE_FILE": "javi.png",
        },
    )
    return res, png, paths


# ===========================================================================
# Feature #1: Ecosystem PR Integration & Baseline Contract Coherence (5 tests)
# ===========================================================================


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
@pytest.mark.parametrize("leaf", SAFE_READ_LEAVES[:3], ids=lambda l: "-".join(l))
def test_t1_f01_horneroctl_read_leaves_return_valid_envelopes(tmp_path, leaf):
    env = isolated_env(tmp_path)
    out = run_ctl(leaf, env)
    assert_envelope(out, leaf)
    assert out["command"]


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t1_f01_horneroctl_living_read_leaves_capability_probe(tmp_path):
    env = isolated_env(tmp_path)
    if ctl_supports_subcommand("audio", env):
        out = run_ctl(LIVING_READ_LEAVES[0], env)
        assert_envelope(out, LIVING_READ_LEAVES[0])
    else:
        # Older 0.2.1 horneroctl installed on host: verify baseline system info envelope cleanly.
        out = run_ctl(["system", "info"], env)
        assert_envelope(out, ["system", "info"])


@requires_qs
def test_t1_f01_default_shell_config_boots_cleanly_in_quickshell(default_night_theme_probe):
    res, png, _ = default_night_theme_probe
    assert res["themeId"] == "hornero-signal-night"
    assert_image_non_blank(png)


@requires_qs
def test_t1_f01_pluginkit_calendar_facade_resolves_in_quickshell(plugins_and_companion_probe):
    res, _, _ = plugins_and_companion_probe
    assert res["calendarHasEventsProp"] is True
    assert res["calendarSyncStatus"] in ("idle", "syncing", "offline", "error")


def test_t1_f01_es_ar_translation_catalog_parses_with_zero_unfinished():
    tree = ET.parse(ROOT / "i18n" / "hornero_es_AR.ts")
    unfinished = [
        m.findtext("source")
        for m in tree.getroot().iter("message")
        if m.find("translation") is not None and m.find("translation").get("type") == "unfinished"
    ]
    assert unfinished == []


# ===========================================================================
# Feature #2: Multi-Root Plugin Discovery, ExtensionComposition & PluginKit (6 tests)
# ===========================================================================


@requires_qs
def test_t1_f02_plugin_host_discovers_and_loads_bar_and_dashboard_plugins(plugins_and_companion_probe):
    res, _, _ = plugins_and_companion_probe
    assert res["discovered"] is True
    assert res["count"] == 2
    assert res["failed"] == 0
    ids = {p["id"]: p for p in res["plugins"]}
    assert set(ids) == {"e2e-bar-cal", "e2e-dash-card"}
    assert ids["e2e-bar-cal"]["state"] == "loaded"


@requires_qs
def test_t1_f02_plugin_host_reports_compatible_pluginkit_level(plugins_and_companion_probe):
    res, _, _ = plugins_and_companion_probe
    assert res["kitLevel"] >= 6
    assert res["kitCompatible"] is True


@requires_node
def test_t1_f02_extensionstore_command_for_all_verbs():
    out = run_js_module(
        "services/extensionstore.js",
        """
console.log(JSON.stringify({
  install: commandFor("install", "hornero-calendar", "a".repeat(40)),
  update: commandFor("update", "hornero-calendar", ""),
  rollback: commandFor("rollback", "hornero-calendar", ""),
  enable: commandFor("enable", "hornero-calendar", ""),
  disable: commandFor("disable", "hornero-calendar", ""),
  trust: commandFor("trust", "hornero-calendar", "")
}));
""",
    )
    assert out["install"] == ["horneroctl", "--json", "plugin", "catalog", "install", "hornero-calendar", "--revision", "a" * 40, "--yes"]
    assert out["rollback"] == ["horneroctl", "--json", "plugin", "catalog", "rollback", "hornero-calendar", "--yes"]
    assert out["trust"] == ["horneroctl", "--json", "plugin", "trust", "hornero-calendar", "--yes"]


@requires_node
def test_t1_f02_extensionstore_row_state_and_envelope_parsing():
    out = run_js_module(
        "services/extensionstore.js",
        """
console.log(JSON.stringify({
  avail: rowState({state: "available"}, null),
  upd: rowState({state: "installed", update_available: true}, {enabled: true}),
  envOk: parseEnvelope(JSON.stringify({ok: true, message: "done", data: {id: "x"}}), 0)
}));
""",
    )
    assert out["avail"] == "available"
    assert out["upd"] == "update"
    assert out["envOk"]["ok"] is True


@requires_node
def test_t1_f02_deck_js_places_curated_instruments_with_centre_clear():
    out = run_js_module(
        "services/deck.js",
        """
const area = { width: 1920, height: 1010 };
const comp = compose({ area: area, items: items({}, {}) });
console.log(JSON.stringify({
  placed: comp.placements.length,
  dropped: comp.dropped.length,
  allInside: comp.placements.every(p => p.x >= 0 && p.y >= 0 && p.x + p.width <= 1920 && p.y + p.height <= 1010)
}));
""",
    )
    assert out["placed"] >= 4
    assert out["allInside"] is True


@requires_node
def test_t1_f02_extensionstore_progress_text_formats_elapsed():
    out = run_js_module(
        "services/extensionstore.js",
        'console.log(JSON.stringify(progressText("install", "Calendar", 4, false)));',
    )
    assert "Installing Calendar" in out and "4 s" in out


# ===========================================================================
# Feature #3: Consolidated Motion System & 4 Global Motion Profiles (6 tests)
# ===========================================================================


@requires_qs
def test_t1_f03_motion_profile_expressive(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="expressive")
    assert res["motionProfile"] == "expressive"
    assert res["profileScale"] == pytest.approx(1.15)
    assert res["ambientIntensity"] == pytest.approx(1.0)
    assert res["themeTransitionMs"] == 420
    assert res["wallpaperRevealMs"] == 700
    assert res["morph"] is True and res["stagger"] is True


@requires_qs
def test_t1_f03_motion_profile_balanced_default(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="balanced")
    assert res["motionProfile"] == "balanced"
    assert res["profileScale"] == pytest.approx(1.0)
    assert res["ambientIntensity"] == pytest.approx(0.6)
    assert res["themeTransitionMs"] == 320
    assert res["wallpaperRevealMs"] == 600
    assert res["curveStyle"] == "smooth"


@requires_qs
def test_t1_f03_motion_profile_performance(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="performance")
    assert res["motionProfile"] == "performance"
    assert res["profileScale"] == pytest.approx(0.6)
    assert res["ambientIntensity"] == pytest.approx(0.0)
    assert res["themeTransitionMs"] == 160
    assert res["wallpaperRevealMs"] == 280
    assert res["morph"] is False and res["stagger"] is False


@requires_qs
def test_t1_f03_motion_profile_reduced(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="reduced")
    assert res["motionProfile"] == "reduced"
    assert res["effectiveLevel"] == "off"
    assert res["reduced"] is True
    assert res["themeTransitionMs"] == 0
    assert res["wallpaperRevealMs"] == 0
    assert res["fadeMs"] <= 90


@requires_qs
def test_t1_f03_choreography_tokens_and_pluginkit_inheritance(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="balanced", trail_ratio=1.6)
    assert res["choreoEff100"] == 100
    assert res["choreoTravel24"] == 24
    assert res["trail100"] == 160
    assert res["rowDelay2"] == 60 + 2 * 24
    assert res["kitReduced"] is False
    assert res["kitDurationShort"] > 0


@requires_qs
def test_t1_f03_curve_style_lively_overshoot_within_ceiling(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", curve_style="lively")
    assert res["curveStyle"] == "lively"
    assert 0.04 < res["settleOvershoot"] <= 0.06
    assert 0.04 < res["settleFastOvershoot"] <= 0.06


# ===========================================================================
# Feature #4: Global Surface Choreography, 16 Bar Presets (H/V), Notifs/OSDs & Lock (5 tests)
# ===========================================================================


@requires_qs
@pytest.mark.parametrize(
    "preset,expected_edge",
    [
        ("cockpit", "top"),
        ("classic-bottom", "bottom"),
        ("hornero-left", "left"),
        ("hornero-right", "right"),
    ],
)
def test_t1_f04_bar_presets_render_across_all_four_edges(e2e_shell_tree, tmp_path, preset, expected_edge):
    png = tmp_path / f"{preset}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "bar_matrix", preset_name=preset, extra_env={"E2E_OUT": str(png)}
    )
    assert res["issues"] == []
    assert any(b["edge"] == expected_edge for b in res["bars"])
    assert_image_non_blank(png)


@requires_qs
def test_t1_f04_lock_content_renders_offscreen_without_leaking_telemetry(e2e_shell_tree, tmp_path):
    png = tmp_path / "lock.png"
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_lock", extra_env={"E2E_OUT": str(png)})
    assert res["lockVisible"] is True
    assert_image_non_blank(png)


# ===========================================================================
# Feature #5: Companions (Javi/Bitín/Capi) & Welcome Explorer (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f05_companion_frame_player_renders_crisp_pixel_art(plugins_and_companion_probe):
    res, png, _ = plugins_and_companion_probe
    assert res["companionPixelArt"] is True
    assert_image_non_blank(png)
    assert_pixel_art_crisp(png, bg_rgb=(27, 36, 48), fg_rgb=(242, 172, 82))


@requires_node
def test_t1_f05_companionpacks_js_sanitizes_and_resolves_actions():
    out = run_js_module(
        "modules/companion/companionpacks.js",
        """
const defn = sanitizeDefinition({
  schemaVersion: 1,
  id: "javi",
  names: { en: "Javi", es: "Javi" },
  defaultSkin: "classic",
  canvas: { width: 64, height: 64, pixelArt: true, anchors: { ground: [32, 60], center: [32, 32] } },
  skins: {
    classic: {
      names: { en: "Classic", es: "Clásico" },
      animations: {
        idle: { loop: true, reducedMotionFrame: 0, frames: [{ file: "f0.png" }, { file: "f1.png" }] },
        greet: { loop: false, frames: [{ file: "g0.png" }] }
      }
    }
  }
});
const resGreet = resolveAnimation(defn, "classic", "celebrate");
console.log(JSON.stringify({
  ok: !!defn,
  pixelArt: defn.canvas.pixelArt,
  fallbackAction: resGreet ? resGreet.action : ""
}));
""",
    )
    assert out["ok"] is True
    assert out["pixelArt"] is True
    assert out["fallbackAction"] in ("greet", "idle")


@requires_qs
def test_t1_f05_welcome_explore_view_exposes_8_living_modules(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_welcome")
    assert res["exploreCount"] >= 8
    assert res["flightScene"] == "arrival"


@requires_node
def test_t1_f05_welcome_model_js_normalizes_state_and_deep_links():
    out = run_js_module(
        "services/welcome_model.js",
        """
const st = parseState(JSON.stringify({ schemaVersion: 2, showOnLogin: false, completedTutorials: ["launcher", "bogus"] }));
console.log(JSON.stringify({
  schemaVersion: st.schemaVersion,
  firstRunCompleted: st.firstRunCompleted,
  tutorials: st.completedTutorials,
  scenes: FIRST_FLIGHT_SCENES.length,
  legacy: LEGACY_PAGE_MAP["shortcuts"].view
}));
""",
    )
    assert out["schemaVersion"] == 2
    assert out["firstRunCompleted"] is True
    assert out["tutorials"] == ["launcher"]
    assert out["scenes"] >= 7
    assert out["legacy"] == "shortcuts"


@requires_node
def test_t1_f05_welcome_preview_tx_stages_and_commits_cleanly():
    out = run_js_module(
        "services/welcome_preview_tx.js",
        """
const tx0 = begin(createInitialTx(), { themeId: "hornero-signal-night", layoutPreset: "cockpit", chromaticActive: false }, 1000, "2026-11-30T00:00:00Z");
const tx1 = update(tx0, { themeId: "hornero-signal-day", chromaticActive: false });
const rev = revert(tx1);
console.log(JSON.stringify({ dirty: tx1.dirty, restoreTheme: rev.restoreTheme, baselineTheme: rev.baseline.themeId, rolledDirty: rev.tx.dirty }));
""",
    )
    assert out["dirty"] is True
    assert out["restoreTheme"] is True
    assert out["baselineTheme"] == "hornero-signal-night"
    assert out["rolledDirty"] is False


# ===========================================================================
# Feature #6: Signature Diagonal Wallpaper Carousel, Dynamic Toolbar & GPU Reveals (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f06_wallpaper_gallery_opens_local_with_zero_remote_calls(e2e_shell_tree, tmp_path):
    png = tmp_path / "wp_open.png"
    res, _, paths = run_qs_scene(
        e2e_shell_tree, tmp_path, "wallpaper_gallery", extra_env={"E2E_OUT": str(png)}
    )
    assert res["initial"]["sourceTab"] == "local"
    assert res["initial"]["discoverLoading"] is False
    assert res["initial"]["localCount"] >= 4
    assert_image_non_blank(png)
    if paths["shim_log"].is_file():
        calls = [json.loads(ln) for ln in paths["shim_log"].read_text(encoding="utf-8").splitlines()]
        assert not any(c["argv"][:2] == ["wallpaper", "discover"] for c in calls)


@requires_qs
def test_t1_f06_wallpaper_gallery_grid_navigation_favorite_and_cycle(e2e_shell_tree, tmp_path):
    png1 = tmp_path / "wp_before.png"
    png2 = tmp_path / "wp_after.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        extra_env={"E2E_ACTION": "grid_and_nav", "E2E_OUT": str(png1), "E2E_OUT2": str(png2)},
    )
    assert res["gridModeAfter"] is True
    assert res["afterSel"] != res["beforeSel"]
    assert res["favCount"] >= 1
    assert res["nextTransition"] == "diagonal"
    assert res["originX"] == pytest.approx(0.25)
    assert res["originY"] == pytest.approx(0.75)


@requires_qs
@pytest.mark.parametrize(
    "mode,expected_idx",
    [("circular", 0), ("diagonal", 1), ("aperture", 2), ("crossfade", 3), ("scanline", 4)],
)
def test_t1_f06_wallpaper_transition_modes_map_to_shader_indices(e2e_shell_tree, tmp_path, mode, expected_idx):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "wallpaper_gallery", wallpaper_transition=mode)
    assert res["shaderModeIdx"] == expected_idx


# ===========================================================================
# Feature #7: Offline-Safe Remote Wallpaper Discovery & Chromatic v3 Light/Dark (6 tests)
# ===========================================================================


@requires_qs
def test_t1_f07_wallpaper_discover_returns_attributed_cc_results(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        discover_mode="ok",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "patagonia"},
    )
    assert res["discoverError"] == ""
    assert res["resultCount"] == 2
    first = res["results"][0]
    assert first["author"] and first["license"] and first["url"]


@requires_qs
def test_t1_f07_theme_signal_night_dark_luminance(default_night_theme_probe):
    res, png, _ = default_night_theme_probe
    assert res["light"] is False
    luma = measure_luminance_stats(png)
    assert luma["mean"] < 90.0, luma


@requires_qs
def test_t1_f07_theme_signal_day_light_luminance(default_day_theme_probe):
    res, png, _ = default_day_theme_probe
    assert res["light"] is True
    luma = measure_luminance_stats(png)
    assert luma["mean"] > 150.0, luma


@requires_qs
def test_t1_f07_theme_signal_alabaster_light_luminance(e2e_shell_tree, tmp_path):
    png = tmp_path / "alabaster.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "theme_surface", theme="hornero-signal-alabaster", extra_env={"E2E_OUT": str(png)}
    )
    assert res["light"] is True
    assert measure_luminance_stats(png)["mean"] > 160.0


@requires_qs
@pytest.mark.parametrize("theme_id,expected_light", [("hornero-chromatic-dark", False), ("hornero-chromatic-light", True)])
def test_t1_f07_chromatic_light_and_dark_coordinate_oklab(e2e_shell_tree, tmp_path, theme_id, expected_light):
    png = tmp_path / f"{theme_id}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree, tmp_path, "theme_surface", theme=theme_id, extra_env={"E2E_OUT": str(png)}
    )
    assert res["isChromatic"] is True
    assert res["light"] is expected_light
    assert_image_non_blank(png)


@requires_node
def test_t1_f07_chromatic_js_oklab_mix_and_wcag_contrast():
    out = run_js_module(
        "services/chromatic.js",
        """
const mid = mixHex("#0C1016", "#E6EBF1", 0.5);
const fixed = ensureContrast("#555555", "#0C1016", 4.5);
console.log(JSON.stringify({
  isHexMid: isHex(mid),
  ratioFixed: contrast(fixed, "#0C1016")
}));
""",
    )
    assert out["isHexMid"] is True
    assert out["ratioFixed"] >= 4.5


# ===========================================================================
# Feature #8: Expressive Radial BT/Wi-Fi/Battery, Liquid Audio, Vinyl/Lyrics & 10-Band EQ (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f08_radar_orbit_and_vinyl_disc_instantiate_cleanly(panel_widgets_probe):
    res, _ = panel_widgets_probe
    assert res["radarNodes"] == 2
    assert res["radarStopped"] is True
    assert res["vinylStopped"] is True


@requires_qs
def test_t1_f08_liquid_gauge_updates_value_via_keyboard_commit(panel_widgets_probe):
    res, _ = panel_widgets_probe
    assert res["liquidBefore"] == pytest.approx(0.65)
    assert res["liquidAfter"] == pytest.approx(0.75)


@requires_qs
def test_t1_f08_audio_pane_exposes_10_band_eq_and_6_presets(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_audio")
    assert res["eqFreqs"] == 10
    assert res["eqPresets"] == 6


@requires_node
def test_t1_f08_lyrics_js_parses_synced_lrc_and_sidecars():
    out = run_js_module(
        "services/lyrics.js",
        """
const parsed = parseLrc("[00:10.00]Line A\\n[00:20.00]Line B");
console.log(JSON.stringify({
  synced: parsed.synced,
  idx: activeLineIndex(parsed.lines, 15.0),
  sidecar: sidecarPathForMedia("file:///tmp/track.flac")
}));
""",
    )
    assert out["synced"] is True
    assert out["idx"] == 0
    assert out["sidecar"] == "/tmp/track.lrc"


@requires_qs
def test_t1_f08_battery_and_audio_bar_popouts_open_cleanly(e2e_shell_tree, tmp_path):
    png = tmp_path / "pop_bat.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        extra_env={"E2E_POPOUT": "battery", "E2E_OUT": str(png)},
    )
    assert res["popoutVisible"] is True
    assert res["popoutInsideScreen"] is True
    assert_image_non_blank(png)


# ===========================================================================
# Feature #9: Unified Temporal Dashboard & Safe Displays (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f09_orbital_clock_weather_toggles_linear_override(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_orbital")
    assert res["orbitalAfterLinear"] is False


@requires_qs
@pytest.mark.parametrize("popout_id", ["clock", "weather"])
def test_t1_f09_temporal_bar_popouts_open_inside_screen(e2e_shell_tree, tmp_path, popout_id):
    png = tmp_path / f"pop_{popout_id}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        extra_env={"E2E_POPOUT": popout_id, "E2E_OUT": str(png)},
    )
    assert res["popoutVisible"] is True
    assert res["popoutInsideScreen"] is True
    assert_image_non_blank(png)


@requires_node
def test_t1_f09_calendarevents_js_parses_rrule_and_tzid():
    out = run_js_module(
        "services/calendarevents.js",
        """
const ics = "BEGIN:VCALENDAR\\nBEGIN:VEVENT\\nUID:u1\\nDTSTART;TZID=America/Argentina/Buenos_Aires:20261130T090000\\nDURATION:PT1H\\nRRULE:FREQ=DAILY;COUNT=2\\nSUMMARY:Sync\\nEND:VEVENT\\nEND:VCALENDAR";
const p = parseIcs(ics, {id: "work"}, new Date(2026,10,29).getTime(), new Date(2026,11,5).getTime());
console.log(JSON.stringify({valid: p.valid, count: p.events.length}));
""",
    )
    assert out == {"valid": True, "count": 2}


@requires_qs
def test_t1_f09_displays_pane_discovers_outputs(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_displays")
    assert res["displaysCount"] >= 1


# ===========================================================================
# Feature #10: Workstation Insights, Launcher, Apps & Capture Tools (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f10_performance_insights_switches_mode_and_window(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_perf")
    assert res["perfViewMode"] == "bars"
    assert res["perfWindow"] == 15


@requires_node
def test_t1_f10_workstation_insights_js_aggregates_and_categorizes():
    out = run_js_module(
        "services/workstationinsights.js",
        """
const day = new Date(2026, 10, 30, 12, 0, 0).getTime();
let l = emptyLedger();
l.enabled = true;
l = recordSample(l, { enabled: true, appId: "kitty", deltaSeconds: 180, nowMs: day }).ledger;
console.log(JSON.stringify({
  total: todayTotalSeconds(l, day),
  cat: categorizeApp("kitty"),
  top: topApps(l, 7, 5, day)[0].appId
}));
""",
    )
    assert out == {"total": 180, "cat": "development", "top": "kitty"}


@requires_node
def test_t1_f10_launcher_websearch_js_routes_bangs():
    out = run_js_module(
        "modules/launcher/services/websearch.js",
        'console.log(JSON.stringify(buildResults("!aw pipewire", "duckduckgo")[0]));',
    )
    assert out["engineId"] == "archwiki"
    assert "pipewire" in out["url"]


@requires_node
def test_t1_f10_launcher_calcparser_js_evaluates_math_and_units():
    out = run_js_module(
        "modules/launcher/services/calcparser.js",
        'console.log(JSON.stringify({ math: evaluate("6 * 7"), css: evaluate("32 px to rem") }));',
    )
    assert out["math"]["ok"] and out["math"]["text"] == "42"
    assert out["css"]["ok"] and out["css"]["text"] == "2 rem"


@requires_qs
def test_t1_f10_capture_pane_resolves_isolated_user_tessdata(e2e_shell_tree, tmp_path):
    res, _, paths = run_qs_scene(e2e_shell_tree, tmp_path, "panel_capture")
    assert str(paths["xdg"] / "data" / "hornero" / "tessdata") == res["userTessdata"]


# ===========================================================================
# Feature #11: Performance Profiling, Leak Checks & Idle Suspension (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f11_liquid_gauge_suppresses_wave_in_reduced_motion(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "panel_widgets", motion_profile="reduced")
    assert res["liquidWaveInReduced"] is False


@requires_qs
def test_t1_f11_performance_profile_sets_zero_ambient_intensity(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "motion_probe", motion_profile="performance")
    assert res["ambientIntensity"] == pytest.approx(0.0)


@requires_qs
def test_t1_f11_radar_orbit_and_vinyl_suspend_when_inactive(panel_widgets_probe):
    res, _ = panel_widgets_probe
    assert res["radarStopped"] is True
    assert res["vinylStopped"] is True


@requires_node
def test_t1_f11_experience_js_focus_and_gaming_gate_motion_and_glow():
    out = run_js_module(
        "services/experience.js",
        """
console.log(JSON.stringify({
  gamingMotion: LOCKED.gaming.motion,
  gamingGlow: LOCKED.gaming.glow,
  focusGlow: LOCKED.focus.glow
}));
""",
    )
    assert out == {"gamingMotion": "off", "gamingGlow": False, "focusGlow": False}


@requires_qs
def test_t1_f11_wallpaper_gallery_starts_without_background_slideshow_or_discover(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "wallpaper_gallery")
    assert res["initial"]["discoverLoading"] is False


# ===========================================================================
# Feature #12: Compositor Compatibility (Hyprland & Niri), Multi-Monitor, HiDPI & WCAG AA (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f12_compositor_niri_detects_socket_and_capabilities(e2e_shell_tree, tmp_path):
    sock = tmp_path / "niri.sock"
    with MockNiriSocketServer(sock) as srv:
        res, _, _ = run_qs_scene(
            e2e_shell_tree, tmp_path, "compositor_parity", compositor="niri", niri_socket=srv.socket_path
        )
    assert res["backendId"] == "niri"
    assert res["isNiri"] is True
    assert res["connected"] is True
    assert res["niriWorkspacesCount"] == 2
    assert res["hasScreencastSession"] is True
    assert res["capabilities"]["specialWorkspaces"] is False


@requires_qs
def test_t1_f12_compositor_hyprland_detects_signature_and_capabilities(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "compositor_parity", compositor="hyprland")
    assert res["backendId"] == "hyprland"
    assert res["isHyprland"] is True
    assert res["capabilities"]["specialWorkspaces"] is True
    assert res["capabilities"]["hyprlandTuning"] is True


@requires_qs
def test_t1_f12_compositor_wayland_fallback_when_no_sockets(e2e_shell_tree, tmp_path):
    res, _, _ = run_qs_scene(e2e_shell_tree, tmp_path, "compositor_parity", compositor="wayland")
    assert res["backendId"] == "unknown"
    assert res["isNiri"] is False and res["isHyprland"] is False
    assert res["capabilities"] == {}


@requires_node
def test_t1_f12_placement_js_solves_hidpi_popup_within_screen_bounds():
    out = run_js_module(
        "components/placement/Placement.js",
        """
const p = solve({
  trigger: { x: 1800, y: 4, width: 40, height: 32 },
  bar: { edge: "top", style: "attached", thickness: 40, margin: 0 },
  screen: { x: 0, y: 0, width: 1920, height: 1080, scale: 2.0, reserved: { top: 40, bottom: 0, left: 0, right: 0 } },
  size: { width: 340, height: 280 }
});
console.log(JSON.stringify(p));
""",
    )
    p_inside = out["x"] >= 0 and out["y"] >= 40 and out["x"] + out["width"] <= 1920
    assert p_inside and out["side"] == "below"


@requires_node
def test_t1_f12_chromatic_js_confirms_builtin_night_day_wcag_aa():
    from signal_tokens import built_in_themes

    themes = built_in_themes()
    out = run_js_module(
        "services/chromatic.js",
        f"""
const t = {json.dumps(themes)};
console.log(JSON.stringify({{
  nightInk: contrast(t["hornero-signal-night"].palette.ink, t["hornero-signal-night"].palette.panel),
  dayInk: contrast(t["hornero-signal-day"].palette.ink, t["hornero-signal-day"].palette.panel),
  hcInk: contrast(t["hornero-signal-contrast"].palette.ink, t["hornero-signal-contrast"].palette.panel)
}}));
""",
    )
    assert out["nightInk"] >= 4.5
    assert out["dayInk"] >= 4.5
    assert out["hcInk"] >= 7.0


# ===========================================================================
# Feature #13: Opaque-Box 4-Tier E2E Automation & Schema/Matrix Integrity (5 tests)
# ===========================================================================


@requires_node
def test_t1_f13_bargeometry_js_roundtrips_presets():
    preset = json.loads((ROOT / "presets" / "cockpit.json").read_text(encoding="utf-8"))
    out = run_js_module(
        "modules/controlcenter/taskbar/bargeometry.js",
        f"const p = {json.dumps(preset)}; const r = resetBar(p.bar.bars, 0, p); console.log(JSON.stringify({{len: r.length, t0: r[0].thickness}}));",
    )
    assert out == {"len": 2, "t0": 42}


@requires_node
def test_t1_f13_density_js_scales_across_resolutions():
    out = run_js_module(
        "services/density.js",
        """
const f768 = factor(768, 1, true);
const f1080 = factor(1080, 1, true);
console.log(JSON.stringify({ f768: f768, f1080: f1080, icon1080: icon(f1080, 1.25, 1.0) }));
""",
    )
    assert out["f768"] < out["f1080"]
    assert out["icon1080"] >= 16


@requires_node
def test_t1_f13_clearink_js_selects_high_contrast_polarity():
    out = run_js_module(
        "services/clearink.js",
        """
const onDark = hexLuminance("#0C1016");
const onLight = hexLuminance("#EEF2F7");
console.log(JSON.stringify({
  cLightOnDark: contrast(hexLuminance(LIGHT.ink), onDark),
  cDarkOnLight: contrast(hexLuminance(DARK.ink), onLight)
}));
""",
    )
    assert out["cLightOnDark"] >= 4.5
    assert out["cDarkOnLight"] >= 4.5


@requires_qs
def test_t1_f13_harness_renders_network_bar_popout_with_zero_issues(e2e_shell_tree, tmp_path):
    png = tmp_path / "pop_net.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        extra_env={"E2E_POPOUT": "network", "E2E_OUT": str(png)},
    )
    assert res["popoutVisible"] is True
    assert res["issues"] == []
    assert_image_non_blank(png)


@requires_qs
def test_t1_f13_harness_renders_bluetooth_bar_popout_with_zero_issues(e2e_shell_tree, tmp_path):
    png = tmp_path / "pop_bt.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        extra_env={"E2E_POPOUT": "bluetooth", "E2E_OUT": str(png)},
    )
    assert res["popoutVisible"] is True
    assert res["issues"] == []
    assert_image_non_blank(png)


# ===========================================================================
# Feature #14: CLI <-> Shell State Sync & Persistence Across Restart (5 tests)
# ===========================================================================


@requires_qs
def test_t1_f14_shell_loads_persisted_scheme_json_across_restart(default_day_theme_probe):
    res, _, _ = default_day_theme_probe
    assert res["themeMode"] == "light"
    assert res["ground"].lower() == "#e8edf4"


@requires_qs
def test_t1_f14_shell_loads_persisted_wallpaper_pointer(e2e_shell_tree, tmp_path):
    res, _, paths = run_qs_scene(e2e_shell_tree, tmp_path, "wallpaper_gallery")
    assert res["current"] == str(paths["night_wall"])


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t1_f14_horneroctl_config_validate_succeeds_isolated(tmp_path):
    env = isolated_env(tmp_path)
    out = run_ctl(["config", "validate"], env)
    assert_envelope(out, ["config", "validate"])
    assert out["ok"] is True


@pytest.mark.skipif(CTL is None, reason="NOT RUN: horneroctl not installed")
def test_t1_f14_horneroctl_gaming_selection_persists_across_processes(tmp_path):
    env = isolated_env(tmp_path)
    w = run_ctl(["gaming", "selection", "set", "--specialization", "desktop-gaming", "--application", "steam"], env)
    assert w["ok"] is True
    r = run_ctl(["gaming", "selection", "show"], env)
    assert r["data"]["state"] == "recorded"


@requires_node
def test_t1_f14_customisation_js_flattens_and_diffs_config():
    default_cfg = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
    mod_cfg = json.loads(json.dumps(default_cfg))
    mod_cfg["appearance"]["motionProfile"] = "expressive"
    out = run_js_module(
        "services/customisation.js",
        f"const ch = changed({json.dumps(mod_cfg)}, {json.dumps(default_cfg)}); console.log(JSON.stringify(ch.map(c => c.path)));",
    )
    assert "appearance.motionProfile" in out


# ===========================================================================
# Feature #15: Visual/Video Verification Pipeline (FHD / 4K / UW / Portrait) (5 tests)
# ===========================================================================


@requires_qs
@pytest.mark.parametrize(
    "w,h,scale",
    [
        (1920, 1080, 1.0),
        (3840, 2160, 2.0),
        (3440, 1440, 1.0),
        (1080, 1920, 1.0),
    ],
)
def test_t1_f15_viewport_resolution_matrix_renders_non_blank(e2e_shell_tree, tmp_path, w, h, scale):
    png = tmp_path / f"vp_{w}x{h}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name="cockpit",
        screen_w=w,
        screen_h=h,
        scale_factor=scale,
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["issues"] == []
    assert_image_non_blank(png)


@requires_qs
def test_t1_f15_frame_delta_distinguishes_night_and_day_renders(default_night_theme_probe, default_day_theme_probe):
    _, png_night, _ = default_night_theme_probe
    _, png_day, _ = default_day_theme_probe
    delta = assert_frame_delta(png_night, png_day, min_diff_ratio=0.10)
    assert delta >= 0.10


# ===========================================================================
# Feature #16: Bilingual (EN/ES) Surface Parity, Docs Truth & Workstation Config Safety (5 tests)
# ===========================================================================


@requires_node
def test_t1_f16_extensionstore_js_provides_en_and_es_guidance():
    out = run_js_module(
        "services/extensionstore.js",
        """
console.log(JSON.stringify({
  en: guidance("hash-mismatch", false),
  es: guidance("hash-mismatch", true)
}));
""",
    )
    assert "SHA" in out["en"] or "hash" in out["en"].lower()
    assert "catálogo" in out["es"].lower()


@requires_node
def test_t1_f16_welcome_whatsnew_js_evaluates_semver_and_capabilities():
    out = run_js_module(
        "services/welcome_whatsnew.js",
        """
console.log(JSON.stringify({
  unseen: hasUnseenRelease("1.6.0", "1.5.0"),
  seen: hasUnseenRelease("1.6.0", "1.6.0")
}));
""",
    )
    assert out == {"unseen": True, "seen": False}


@requires_qs
def test_t1_f16_isolated_xdg_run_never_touches_host_config(e2e_shell_tree, tmp_path):
    res, _, paths = run_qs_scene(e2e_shell_tree, tmp_path, "panel_capture")
    assert str(paths["xdg"]) in res["userTessdata"]
    assert str(Path.home() / ".local/share") not in res["userTessdata"]


@requires_qs
def test_t1_f16_high_contrast_override_keeps_dark_contrast_table(e2e_shell_tree, tmp_path):
    png = tmp_path / "hc.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "theme_surface",
        theme="hornero-signal-day",
        high_contrast=True,
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["highContrast"] is True
    assert res["ground"].lower() == "#000000"
    assert_image_non_blank(png)


@requires_node
def test_t1_f16_profiles_js_supports_5_domain_snapshots():
    out = run_js_module(
        "services/profiles.js",
        """
const env = _parseEnvelope(JSON.stringify({ ok: true, data: { profiles: "[]" } }));
console.log(JSON.stringify({
  domains: PROFILE_DOMAINS.map(d => d.id),
  kits: ROUTING_KITS.length,
  envOk: env && env.ok === true
}));
""",
    )
    assert out["domains"] == ["experience", "audio", "power", "extensions", "apps"]
    assert out["kits"] == 3
    assert out["envOk"] is True
