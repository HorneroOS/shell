"""Pytest gate driving tests/qa_matrix/ and all 16 bar presets offscreen.

Verifies bar layout geometry (zero offscreen, overlap, or overflow items) and
non-blank PNG renders across all 16 presets (top/bottom/left/right), Light &
Dark themes, and HiDPI viewports without touching host XDG or live PID 2157.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from tests.e2e.conftest import ROOT, build_e2e_shell_tree, requires_qs, run_qs_scene
from tests.e2e.shims import assert_image_non_blank

PRESET_NAMES = sorted(p.stem for p in (ROOT / "presets").glob("*.json"))


@pytest.fixture(scope="module")
def qa_matrix_shell_tree(tmp_path_factory: pytest.TempPathFactory) -> Path:
    dest = tmp_path_factory.mktemp("qa_matrix_root") / "root"
    return build_e2e_shell_tree(dest)


def test_qa_matrix_preset_inventory_has_all_16_layouts():
    expected = {
        "classic-bottom", "classic-top", "cockpit", "cockpit-clear",
        "cozy-minimal", "dock-bottom", "floating-island", "gaming",
        "horizon", "hornero-left", "hornero-right", "islands",
        "minimal-left", "minimal-top", "productivity", "studio",
    }
    assert set(PRESET_NAMES) == expected


@requires_qs
def test_qa_matrix_scripts_render_cockpit_cleanly(tmp_path):
    """Run the real tests/qa_matrix/build.sh + render.sh pipeline in tmp_path."""
    if shutil.which("rsync") is None:
        pytest.skip("NOT RUN: rsync not installed")
    tree = tmp_path / "matrix_tree"
    build = subprocess.run(
        ["bash", str(ROOT / "tests" / "qa_matrix" / "build.sh"), str(ROOT), str(tree)],
        capture_output=True, text=True, timeout=60,
    )
    assert build.returncode == 0, build.stderr
    out_png = tmp_path / "cockpit.png"
    scratch = tmp_path / "qam_scratch"
    env = dict(os.environ, QAM_SCRATCH=str(scratch), KEEPLOG="1", LIBGL_ALWAYS_SOFTWARE="1")
    render = subprocess.run(
        [
            "bash", str(ROOT / "tests" / "qa_matrix" / "render.sh"),
            str(tree), str(ROOT / "presets" / "cockpit.json"), "-", "-", "1920", "1080", "1", str(out_png),
        ],
        capture_output=True, text=True, timeout=90, env=env,
    )
    assert render.returncode == 0, render.stdout + render.stderr
    assert_image_non_blank(out_png)
    log_file = Path(f"{out_png}.log")
    assert log_file.is_file()
    log = re.sub(r"\x1b\[[0-9;]*m", "", log_file.read_text(encoding="utf-8"))
    qam_lines = [ln for ln in log.splitlines() if "QAM " in ln]
    assert qam_lines, log[-2000:]
    data = json.loads(qam_lines[-1].split("QAM ", 1)[1])
    assert data["issues"] == [], data["issues"]
    assert len(data["bars"]) == 2


@requires_qs
@pytest.mark.parametrize("preset_name", PRESET_NAMES)
def test_all_16_bar_presets_pass_geometry_gate_offscreen(qa_matrix_shell_tree, tmp_path, preset_name):
    """Every one of the 16 bar presets renders with zero offscreen/overlap/overflow."""
    png = tmp_path / f"{preset_name}.png"
    res, _log, _ = run_qs_scene(
        qa_matrix_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name=preset_name,
        theme="hornero-signal-night",
        screen_w=1920,
        screen_h=1080,
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["issues"] == [], f"{preset_name} geometry issues: {res['issues']}"
    assert len(res["bars"]) >= 1, preset_name
    for b in res["bars"]:
        assert b["thickness"] >= 24, f"{preset_name} violated 24px bar floor: {b}"
    assert_image_non_blank(png)


@requires_qs
@pytest.mark.parametrize(
    "preset_name,theme,w,h,scale",
    [
        ("cockpit-clear", "hornero-signal-day", 1920, 1080, 1.0),
        ("hornero-left", "hornero-signal-day", 3840, 2160, 2.0),
        ("hornero-right", "hornero-signal-contrast", 3440, 1440, 1.0),
        ("dock-bottom", "hornero-chromatic-light", 1080, 1920, 1.0),
    ],
)
def test_qa_matrix_representative_themes_and_resolutions(qa_matrix_shell_tree, tmp_path, preset_name, theme, w, h, scale):
    png = tmp_path / f"{preset_name}_{theme}.png"
    res, _log, _ = run_qs_scene(
        qa_matrix_shell_tree,
        tmp_path,
        "bar_matrix",
        preset_name=preset_name,
        theme=theme,
        high_contrast=(theme == "hornero-signal-contrast"),
        screen_w=w,
        screen_h=h,
        scale_factor=scale,
        extra_env={"E2E_OUT": str(png)},
    )
    assert res["issues"] == [], res["issues"]
    assert_image_non_blank(png)
