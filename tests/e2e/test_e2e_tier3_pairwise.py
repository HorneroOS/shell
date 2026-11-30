"""Tier 3 — Cross-Feature Pairwise Combinatorial Tests (>= 20 tests).

Covers major pairwise intersections across:
  1. Themes x Bar H/V Presets (8 combinations)
  2. Motion Profiles x Widgets/PluginKit/Companions (4 combinations)
  3. Compositors x Reveal Origins x Capabilities (6 combinations)
  4. Resolutions/DPIs x Presets x Bar Popouts (4 combinations)
  5. Chromatic Light/Dark x Warm/Olive/Cool rendering (2 combinations)
"""
from __future__ import annotations

import pytest

from tests.e2e.conftest import requires_qs, run_qs_scene
from tests.e2e.shims import (
    MockNiriSocketServer,
    assert_frame_delta,
    assert_image_non_blank,
    generate_pixel_art_sprite,
    measure_luminance_stats,
)


# ---------------------------------------------------------------------------
# 1. Theme x Bar H/V Orientation (8 pairwise tests)
# ---------------------------------------------------------------------------


@requires_qs
@pytest.mark.parametrize(
    "theme,preset,expected_edge,expect_light",
    [
        ("hornero-signal-night", "cockpit", "top", False),
        ("hornero-signal-night", "hornero-left", "left", False),
        ("hornero-signal-day", "classic-bottom", "bottom", True),
        ("hornero-signal-day", "hornero-right", "right", True),
        ("hornero-signal-alabaster", "minimal-top", "top", True),
        ("hornero-signal-contrast", "islands", "top", False),
        ("hornero-chromatic-dark", "floating-island", "top", False),
        ("hornero-chromatic-light", "minimal-left", "left", True),
    ],
)
def test_t3_pairwise_theme_by_bar_orientation(
    e2e_shell_tree, tmp_path, theme, preset, expected_edge, expect_light
):
    png = tmp_path / f"{theme}_{preset}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name=preset,
        theme=theme,
        high_contrast=(theme == "hornero-signal-contrast"),
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["issues"] == []
    assert any(b["edge"] == expected_edge for b in res["bars"])
    im_stats = measure_luminance_stats(png)
    # Sparse 28px minimal-left rail on 1920x1080 has global stddev ~1.4 but clear ink/ground contrast.
    assert_image_non_blank(png, min_stddev=1.0 if preset == "minimal-left" else 2.0)
    assert im_stats["max"] - im_stats["min"] >= 30.0, im_stats
    if expect_light:
        assert im_stats["mean"] > 140.0, im_stats
    else:
        assert im_stats["mean"] < 95.0, im_stats


# ---------------------------------------------------------------------------
# 2. Motion Profile x Expressive Widgets / Companion / PluginKit (4 tests)
# ---------------------------------------------------------------------------


@requires_qs
@pytest.mark.parametrize(
    "profile,expect_reduced,expect_morph,expect_ambient",
    [
        ("expressive", False, True, 1.0),
        ("balanced", False, True, 0.6),
        ("performance", False, False, 0.0),
        ("reduced", True, False, 0.0),
    ],
)
def test_t3_pairwise_motion_profile_by_living_surfaces(
    e2e_shell_tree, tmp_path, profile, expect_reduced, expect_morph, expect_ambient
):
    mp_dir = tmp_path / "mp"
    mp_dir.mkdir()
    mp = run_qs_scene(e2e_shell_tree, mp_dir, "motion_probe", motion_profile=profile)[0]
    assert mp["reduced"] is expect_reduced
    assert mp["morph"] is expect_morph
    assert mp["ambientIntensity"] == pytest.approx(expect_ambient)
    assert mp["kitReduced"] is expect_reduced

    lp_dir = tmp_path / "lp"
    lp_dir.mkdir()
    lp = run_qs_scene(e2e_shell_tree, lp_dir, "living_panels", motion_profile=profile)[0]
    if expect_reduced:
        assert lp["liquidWaveInReduced"] is False
        assert lp["orbitalBefore"] is False
    else:
        assert lp["liquidAfter"] > lp["liquidBefore"]


# ---------------------------------------------------------------------------
# 3. Compositor x Reveal Origin x Capability Facade (6 pairwise tests)
# ---------------------------------------------------------------------------


@requires_qs
@pytest.mark.parametrize(
    "compositor,origin,expected_backend",
    [
        ("hyprland", "cursor", "hyprland"),
        ("hyprland", "thumbnail", "hyprland"),
        ("niri", "cursor", "niri"),
        ("niri", "center", "niri"),
        ("niri", "thumbnail", "niri"),
        ("wayland", "center", "unknown"),
    ],
)
def test_t3_pairwise_compositor_by_reveal_origin(
    e2e_shell_tree, tmp_path, compositor, origin, expected_backend
):
    if compositor == "niri":
        sock = tmp_path / "niri.sock"
        with MockNiriSocketServer(sock) as srv:
            res, _, _ = run_qs_scene(
                e2e_shell_tree,
                tmp_path,
                "compositor_parity",
                compositor="niri",
                niri_socket=srv.socket_path,
                wallpaper_origin=origin,
            )
    else:
        res, _, _ = run_qs_scene(
            e2e_shell_tree,
            tmp_path,
            "compositor_parity",
            compositor=compositor,
            wallpaper_origin=origin,
        )
    assert res["backendId"] == expected_backend
    assert 0.0 <= res["resolvedOrigin"]["x"] <= 1.0
    assert 0.0 <= res["resolvedOrigin"]["y"] <= 1.0
    if compositor == "niri" and origin in ("center", "cursor"):
        assert res["resolvedOrigin"]["x"] == pytest.approx(0.5)
        assert res["resolvedOrigin"]["y"] == pytest.approx(0.5)


# ---------------------------------------------------------------------------
# 4. Resolution/DPI x Bar Presets x Popouts (4 pairwise tests)
# ---------------------------------------------------------------------------


@requires_qs
@pytest.mark.parametrize(
    "w,h,scale,preset,popout",
    [
        (1920, 1080, 1.0, "cockpit", "clock"),
        (3840, 2160, 2.0, "hornero-left", "weather"),
        (3440, 1440, 1.0, "cockpit-clear", "audio"),
        (1080, 1920, 1.0, "dock-bottom", "bluetooth"),
    ],
)
def test_t3_pairwise_resolution_dpi_by_preset_and_popout(
    e2e_shell_tree, tmp_path, w, h, scale, preset, popout
):
    png = tmp_path / f"{w}x{h}_{preset}_{popout}.png"
    res, _, _ = run_qs_scene(
        e2e_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name=preset,
        screen_w=w,
        screen_h=h,
        scale_factor=scale,
        extra_env={"E2E_POPOUT": popout, "E2E_OUT": str(png)},
    )
    assert res["issues"] == []
    assert res["popoutVisible"] is True
    assert res["popoutInsideScreen"] is True
    assert_image_non_blank(png)


# ---------------------------------------------------------------------------
# 5. Chromatic Light vs Dark x Warm/Olive Wallpaper Coordination (2 tests)
# ---------------------------------------------------------------------------


@requires_qs
def test_t3_pairwise_chromatic_dark_vs_light_renders_distinct_surfaces(e2e_shell_tree, tmp_path):
    d_dir = tmp_path / "dark"
    l_dir = tmp_path / "light"
    d_dir.mkdir()
    l_dir.mkdir()
    p_dark = d_dir / "c_dark.png"
    p_light = l_dir / "c_light.png"
    r_dark, _, _ = run_qs_scene(
        e2e_shell_tree, d_dir, "theme_surface", theme="hornero-chromatic-dark", extra_env={"E2E_OUT": str(p_dark)}
    )
    r_light, _, _ = run_qs_scene(
        e2e_shell_tree, l_dir, "theme_surface", theme="hornero-chromatic-light", extra_env={"E2E_OUT": str(p_light)}
    )
    assert r_dark["isChromatic"] is True and r_dark["light"] is False
    assert r_light["isChromatic"] is True and r_light["light"] is True
    assert_frame_delta(p_dark, p_light, min_diff_ratio=0.10)


@requires_qs
def test_t3_pairwise_companion_pixelart_across_night_and_day_themes(e2e_shell_tree, tmp_path):
    for theme in ("hornero-signal-night", "hornero-signal-day"):
        sub = tmp_path / theme
        sub.mkdir()
        sdir = sub / "sprites"
        generate_pixel_art_sprite(sdir / "javi.png", grid_w=8, grid_h=8, scale=4)
        png = sub / "comp.png"
        res, _, _ = run_qs_scene(
            e2e_shell_tree,
            sub,
            "plugins_companions",
            theme=theme,
            extra_env={"E2E_OUT": str(png), "E2E_SPRITE_BASE": str(sdir), "E2E_SPRITE_FILE": "javi.png"},
        )
        assert res["companionPixelArt"] is True
        assert_image_non_blank(png)
