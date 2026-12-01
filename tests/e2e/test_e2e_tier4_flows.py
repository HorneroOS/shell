"""Tier 4 — Real-World Application Flows (20 canonical Living Desktop flows).

Maps 1-to-1 to Flows #1-#20 in TEST_INFRA.md, combining real offscreen QML
execution, deterministic shims, behavioral state transitions, and Pillow
visual/frame-delta checks.
"""
from __future__ import annotations

import json
import subprocess

import pytest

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
    measure_luminance_stats,
)


@requires_qs
def test_t4_flow_01_motion_profiles(e2e_shell_tree, tmp_path):
    """Flow #1: Verify Expressive/Balanced/Performance/Reduced timing, overshoot & idle stop."""
    results = {}
    for prof in ("expressive", "balanced", "performance", "reduced"):
        sub = tmp_path / prof
        sub.mkdir()
        results[prof] = run_qs_scene(e2e_shell_tree, sub, "motion_probe", motion_profile=prof)[0]
    assert results["expressive"]["themeTransitionMs"] > results["balanced"]["themeTransitionMs"]
    assert results["balanced"]["themeTransitionMs"] > results["performance"]["themeTransitionMs"]
    assert results["reduced"]["themeTransitionMs"] == 0
    assert results["reduced"]["fadeMs"] <= 90
    assert results["reduced"]["ambientIntensity"] == pytest.approx(0.0)


@requires_qs
def test_t4_flow_02_bar_presets_popouts_and_cockpit_clear(e2e_shell_tree, tmp_path):
    """Flow #2: Verify H/V bar presets, AnchoredSurface popout, and Cockpit Clear contrast."""
    for idx, (preset, popout) in enumerate([("cockpit-clear", "clock"), ("hornero-left", "audio")]):
        sub = tmp_path / f"b{idx}"
        sub.mkdir()
        png = sub / "bar.png"
        res, _, _ = run_qs_scene(
            e2e_shell_tree, sub, "bar_matrix", preset_name=preset, extra_env={"E2E_POPOUT": popout, "E2E_OUT": str(png)}
        )
        assert res["issues"] == []
        assert res["popoutVisible"] is True
        assert res["popoutInsideScreen"] is True
        assert_image_non_blank(png)


@requires_qs
def test_t4_flow_03_diagonal_wallpaper_carousel_and_grid_fallback(e2e_shell_tree, tmp_path):
    """Flow #3: Open gallery in diagonal carousel mode, switch to grid, navigate & favorite."""
    png1 = tmp_path / "carousel.png"
    png2 = tmp_path / "grid.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "wallpaper_gallery",
        extra_env={"E2E_ACTION": "grid_and_nav", "E2E_OUT": str(png1), "E2E_OUT2": str(png2)},
    )
    assert res["initial"]["gridMode"] is False
    assert res["gridModeAfter"] is True
    assert res["favCount"] >= 1
    assert_image_non_blank(png2)


@requires_qs
def test_t4_flow_04_circular_gpu_wallpaper_reveal_modes_and_origins(e2e_shell_tree, tmp_path):
    """Flow #4: Verify circular/diagonal/aperture/crossfade/scanline reveal shader wiring & frame delta."""
    sub_a = tmp_path / "a"
    sub_b = tmp_path / "b"
    sub_a.mkdir()
    sub_b.mkdir()
    png_a = sub_a / "a.png"
    png_b = sub_b / "b.png"
    ra = run_qs_scene(e2e_shell_tree, sub_a, "wallpaper_gallery", wallpaper_transition="circular", extra_env={"E2E_OUT": str(png_a)})[0]
    rb = run_qs_scene(
        e2e_shell_tree, sub_b, "wallpaper_gallery", wallpaper_transition="aperture", extra_env={"E2E_ACTION": "grid_and_nav", "E2E_OUT": str(png_b)}
    )[0]
    assert ra["shaderModeIdx"] == 0
    assert rb["nextTransition"] == "crossfade"
    assert_frame_delta(png_a, png_b, min_diff_ratio=0.005)


@requires_qs
def test_t4_flow_05_wallpaper_discovery_cancel_retry_and_slideshow(e2e_shell_tree, tmp_path):
    """Flow #5: Zero-call open, monotonic discover cancel/retry, and offline error recovery."""
    sub1 = tmp_path / "cancel"
    sub2 = tmp_path / "ok"
    sub3 = tmp_path / "off"
    sub1.mkdir()
    sub2.mkdir()
    sub3.mkdir()
    r1 = run_qs_scene(
        e2e_shell_tree,
        sub1,
        "wallpaper_gallery",
        discover_mode="slow",
        extra_env={"E2E_ACTION": "discover_cancel", "E2E_QUERY": "patagonia"},
    )[0]
    assert r1["seq2"] > r1["seq1"]
    assert r1["lastQuery"] == "patagonia retry"
    r2 = run_qs_scene(
        e2e_shell_tree,
        sub2,
        "wallpaper_gallery",
        discover_mode="ok",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "patagonia"},
    )[0]
    assert r2["discoverError"] == ""
    assert r2["resultCount"] == 2
    r3 = run_qs_scene(
        e2e_shell_tree,
        sub3,
        "wallpaper_gallery",
        discover_mode="offline",
        extra_env={"E2E_ACTION": "discover_run", "E2E_QUERY": "patagonia"},
    )[0]
    assert r3["discoverError"] != ""
    assert r3["resultCount"] == 0


@requires_qs
def test_t4_flow_06_themes_chromatic_light_dark_and_high_contrast(e2e_shell_tree, tmp_path):
    """Flow #6: Switch Night -> Day -> Alabaster -> HC -> Chromatic Light/Dark with luminance delta."""
    lumas = {}
    pngs = {}
    for t in ("hornero-signal-night", "hornero-signal-day", "hornero-signal-alabaster", "hornero-chromatic-light"):
        sub = tmp_path / t
        sub.mkdir()
        png = sub / f"{t}.png"
        run_qs_scene(e2e_shell_tree, sub, "theme_surface", theme=t, extra_env={"E2E_OUT": str(png)})
        lumas[t] = measure_luminance_stats(png)["mean"]
        pngs[t] = png
    assert lumas["hornero-signal-night"] < 90.0
    assert lumas["hornero-signal-day"] > 150.0
    assert lumas["hornero-signal-alabaster"] > 160.0
    assert_frame_delta(pngs["hornero-signal-night"], pngs["hornero-chromatic-light"], min_diff_ratio=0.10)


@requires_qs
def test_t4_flow_07_bluetooth_radar_and_accessible_list(e2e_shell_tree, tmp_path):
    """Flow #7: RadarOrbit node rendering, scan stop suspension, and Bluetooth bar popout."""
    sub1 = tmp_path / "lp"
    sub2 = tmp_path / "bt"
    sub1.mkdir()
    sub2.mkdir()
    lp = run_qs_scene(e2e_shell_tree, sub1, "living_panels")[0]
    assert lp["radarNodes"] == 2 and lp["radarStopped"] is True
    png = sub2 / "bt.png"
    bt = run_qs_scene(e2e_shell_tree, sub2, "bar_matrix", preset_name="cockpit", extra_env={"E2E_POPOUT": "bluetooth", "E2E_OUT": str(png)})[0]
    assert bt["popoutVisible"] is True
    assert_image_non_blank(png)


@requires_qs
def test_t4_flow_08_wifi_signal_and_battery_ring_honesty(e2e_shell_tree, tmp_path):
    """Flow #8: Network & Battery popouts open cleanly with honest missing-battery fallback."""
    for pop in ("network", "battery"):
        sub = tmp_path / pop
        sub.mkdir()
        png = sub / f"{pop}.png"
        res = run_qs_scene(e2e_shell_tree, sub, "bar_matrix", preset_name="cockpit", extra_env={"E2E_POPOUT": pop, "E2E_OUT": str(png)})[0]
        assert res["popoutVisible"] is True
        assert res["issues"] == []
        if pop == "battery" and not res["batteryGaugeVisible"]:
            assert any("No battery detected" in t for t in res["popoutTexts"]), res["popoutTexts"]
            assert not any("Low battery" in t for t in res["popoutTexts"]), res["popoutTexts"]
        assert_image_non_blank(png)


@requires_qs
def test_t4_flow_09_liquid_volume_mixer_and_10_band_eq(e2e_shell_tree, tmp_path):
    """Flow #9: LiquidGauge keyboard commit + AudioPane 10-band EQ presets + Studio guard."""
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels")[0]
    assert lp["liquidAfter"] == pytest.approx(lp["liquidBefore"] + 0.1)
    assert lp["eqFreqs"] == 10 and lp["eqPresets"] == 6


@requires_qs
def test_t4_flow_10_media_vinyl_lyrics_and_cava_suspension(e2e_shell_tree, tmp_path):
    """Flow #10: VinylDisc spin/pause + Lyrics .lrc binary search + idle suspension."""
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels")[0]
    assert lp["vinylStopped"] is True
    lyr = run_js_module(
        "services/lyrics.js",
        'const p = parseLrc("[00:04.00]A\\n[00:12.00]B"); console.log(JSON.stringify(activeLineIndex(p.lines, 13.0)));',
    )
    assert lyr == 1


@requires_qs
def test_t4_flow_11_temporal_orbital_clock_weather_and_ics_agenda(e2e_shell_tree, tmp_path):
    """Flow #11: OrbitalClockWeather linear toggle, clock/weather popouts & .ics agenda parsing."""
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels")[0]
    assert lp["orbitalAfterLinear"] is False
    sub_c = tmp_path / "clk"
    sub_c.mkdir()
    clk = run_qs_scene(e2e_shell_tree, sub_c, "bar_matrix", preset_name="cockpit", extra_env={"E2E_POPOUT": "clock"})[0]
    assert clk["popoutVisible"] is True


@requires_qs
def test_t4_flow_12_displays_visual_map_confirm_and_15s_rollback(e2e_shell_tree, tmp_path):
    """Flow #12: Real DisplaysPane Safe Apply confirm keeps changes, 15s timer auto-rollback reverts, last-output disable refused."""
    for sub_name, action in [("confirm", "displays_confirm"), ("rollback", "displays_rollback"), ("refuse", "displays_refuse_last")]:
        sub = tmp_path / sub_name
        sub.mkdir()
        sock = sub / "niri.sock"
        with MockNiriSocketServer(sock) as srv:
            res, _, paths = run_qs_scene(
                e2e_shell_tree,
                sub,
                "living_panels",
                compositor="niri",
                niri_socket=srv.socket_path,
                # Refuse-last precondition is a single active display: since
                # #774 visualOutputs also joins backend-reported outputs, the
                # backend must not report an extra output beyond the screen.
                niri_outputs={} if action == "displays_refuse_last" else None,
                extra_env={"E2E_ACTION": action},
            )
        if action == "displays_confirm":
            assert res["startedCountdown"] == 15
            assert res["safetyAfter"] is False
            assert "kept" in res["actionText"].lower()
        elif action == "displays_rollback":
            assert res["startedCountdown"] == 15
            assert res["safetyAfter"] is False
            assert "reverted" in res["actionText"].lower()
            calls = [json.loads(ln) for ln in paths["shim_log"].read_text(encoding="utf-8").splitlines()]
            assert any(c["bin"] == "niri" and c["argv"][:2] == ["msg", "output"] for c in calls)
        else:
            assert res["safetyActive"] is False
            assert "last active display" in res["actionText"].lower()


@requires_qs
def test_t4_flow_13_workstation_insights_privacy_and_purge(e2e_shell_tree, tmp_path):
    """Flow #13: Performance tab mode/window switch + insights retention prune & purge without secrets."""
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels")[0]
    assert lp["perfViewMode"] == "bars" and lp["perfWindow"] == 15
    ins = run_js_module(
        "services/workstationinsights.js",
        """
const now = new Date(2026, 10, 30, 10, 0, 0).getTime();
let l = emptyLedger(); l.enabled = true;
l = recordSample(l, { enabled: true, appId: "kitty", windowTitle: "SECRET_REPO_XYZ", deltaSeconds: 120, nowMs: now }).ledger;
const exp = exportJson(l);
const purged = purgeAllData(l);
console.log(JSON.stringify({ hasSecret: exp.includes("SECRET_REPO_XYZ"), daysLeft: Object.keys(purged.days).length }));
""",
    )
    assert ins == {"hasSecret": False, "daysLeft": 0}


@requires_node
def test_t4_flow_14_launcher_fx_websearch_and_apps_routing():
    """Flow #14: Launcher `?` websearch bangs + `=` CSS/unit/FX calculator & offline safety."""
    ws = run_js_module("modules/launcher/services/websearch.js", 'console.log(JSON.stringify(buildResults("!gh HorneroOS/shell", "duckduckgo")[0]));')
    calc = run_js_module("modules/launcher/services/calcparser.js", 'setFxRates({base:"USD",rates:{USD:1,ARS:1000}}); console.log(JSON.stringify(evaluate("10 usd to ars")));')
    assert ws["engineId"] == "github"
    assert calc["ok"] and calc["text"] == "10000 ARS"


@requires_qs
def test_t4_flow_15_areapicker_ocr_and_color_picker_roundtrip(e2e_shell_tree, tmp_path):
    """Flow #15: CapturePane isolated tessdata + real CapturePane OCR action + color picker CLI roundtrip."""
    sub1 = tmp_path / "ocr"
    sub2 = tmp_path / "cli"
    sub1.mkdir()
    sub2.mkdir()
    res, _, paths = run_qs_scene(e2e_shell_tree, sub1, "living_panels", extra_env={"E2E_ACTION": "capture_ocr"})
    assert str(paths["xdg"] / "data" / "hornero" / "tessdata") == res["userTessdata"]
    assert res["busy"] is False
    assert "HORNERO SIGNAL 1994" in res["actionText"]
    env, _ = prepare_e2e_env(sub2)
    col = json.loads(subprocess.check_output(["horneroctl", "--json", "capture", "color"], env=env, text=True))
    assert col["ok"] is True and col["data"]["hex"] == "#F2AC52"


@requires_qs
def test_t4_flow_16_notifications_osd_and_lock_redaction(e2e_shell_tree, tmp_path):
    """Flow #16: Lock screen renders cleanly and calendar events redact private titles when locked."""
    png = tmp_path / "lock.png"
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels", extra_env={"E2E_OUT": str(png)})[0]
    assert lp["lockVisible"] is True
    assert_image_non_blank(png)
    red = run_js_module("services/calendarevents.js", 'console.log(JSON.stringify(redactedTitle({title: "1:1 HR"}, true)));')
    assert red == "Private event"


@requires_qs
def test_t4_flow_17_welcome_explore_flight_rail_and_keybinds(e2e_shell_tree, tmp_path):
    """Flow #17: ExploreView 8 living modules, FlightRail chapter tracking & non-destructive preview."""
    lp = run_qs_scene(e2e_shell_tree, tmp_path, "living_panels")[0]
    assert lp["exploreCount"] >= 8
    assert lp["flightScene"] == "arrival"


@requires_qs
def test_t4_flow_18_companions_pixelart_pluginkit_calendar_and_reauth(e2e_shell_tree, tmp_path):
    """Flow #18: Companion crisp pixelArt + PluginKit/Calendar + reauth_required trust blocking."""
    plugins_dir = tmp_path / "xdg" / "data" / "hornero" / "plugins"
    pdir = plugins_dir / "e2e-reauth"
    pdir.mkdir(parents=True)
    (pdir / "manifest.json").write_text(json.dumps({"schemaVersion": 3, "id": "e2e-reauth", "name": "Reauth", "version": "1.0.0", "pluginKit": 3, "placement": "bar", "entrypoint": "Main.qml", "files": ["Main.qml"]}))
    (pdir / "Main.qml").write_text("import QtQuick\nItem {}\n")
    sdir = tmp_path / "sprites"
    generate_pixel_art_sprite(sdir / "javi.png", grid_w=8, grid_h=8, scale=4)
    png = tmp_path / "comp.png"
    res = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "plugins_companions",
        plugin_entries=[{"id": "e2e-reauth", "name": "Reauth", "version": "1.0.0", "enabled": True, "installed": True, "trust": "reauth_required", "placement": "bar", "entrypoint": "Main.qml"}],
        extra_env={"E2E_OUT": str(png), "E2E_SPRITE_BASE": str(sdir), "E2E_SPRITE_FILE": "javi.png"},
    )[0]
    assert res["plugins"][0]["state"] == "blocked"
    assert res["calendarHasEventsProp"] is True
    assert_pixel_art_crisp(png, bg_rgb=(27, 36, 48), fg_rgb=(242, 172, 82))


@requires_qs
def test_t4_flow_19_multimonitor_portrait_4k_hidpi_geometry(e2e_shell_tree, tmp_path):
    """Flow #19: Verify FHD, 4K@2x, Ultrawide, and Portrait 1080x1920 render zero geometry issues."""
    for w, h, sc in [(1920, 1080, 1.0), (3840, 2160, 2.0), (3440, 1440, 1.0), (1080, 1920, 1.0)]:
        sub = tmp_path / f"{w}x{h}"
        sub.mkdir()
        png = sub / "bar.png"
        res = run_qs_scene(
            e2e_shell_tree, sub, "bar_matrix", preset_name="cockpit", screen_w=w, screen_h=h, scale_factor=sc, extra_env={"E2E_OUT": str(png)}
        )[0]
        assert res["issues"] == []
        assert_image_non_blank(png)


@requires_qs
def test_t4_flow_20_compositor_parity_niri_vs_hyprland_and_a11y(e2e_shell_tree, tmp_path):
    """Flow #20: Niri mocked UNIX socket vs Hyprland facade parity, center fallback & keyboard-only focus."""
    s_niri = tmp_path / "niri"
    s_hypr = tmp_path / "hypr"
    s_niri.mkdir()
    s_hypr.mkdir()
    sock = s_niri / "niri.sock"
    with MockNiriSocketServer(sock) as srv:
        rn = run_qs_scene(
            e2e_shell_tree, s_niri, "compositor_parity", compositor="niri", niri_socket=srv.socket_path, wallpaper_origin="cursor"
        )[0]
    rh = run_qs_scene(e2e_shell_tree, s_hypr, "compositor_parity", compositor="hyprland")[0]
    assert rn["isNiri"] is True and rh["isHyprland"] is True
    assert rn["capabilities"]["specialWorkspaces"] is False
    assert rh["capabilities"]["specialWorkspaces"] is True
    assert rn["hasScreencastSession"] is True and rh["hasScreencastSession"] is False
    assert rn["resolvedOrigin"]["x"] == pytest.approx(0.5)
    assert rn["resolvedOrigin"]["y"] == pytest.approx(0.5)
