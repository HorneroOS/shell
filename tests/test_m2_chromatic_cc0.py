"""M2.2 verification: 7 fixed themes invariance, Chromatic Light/Dark contrast
(including warm/olive zone), OKLab double-filter removal, motionProfile/curveStyle
sync, and WCAG 2.2 AA focus rings & keyboard traversal.
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from chromatic_ui_harness import QS, ROOT, build_root, requires_qs, seed_xdg  # noqa: E402
from signal_tokens import SURFACES, built_in_themes, contrast  # noqa: E402

JS_COLOUR = ROOT / "services" / "chromatic.js"
SERVICES = ROOT / "services"
APPEARANCE = ROOT / "modules" / "controlcenter" / "appearance"
SECTIONS = APPEARANCE / "sections"
ACCESSIBILITY_PANE = ROOT / "modules" / "controlcenter" / "accessibility" / "AccessibilityPane.qml"

# Complete schema-v2 palettes for the 4 non-built-in fixed themes from
# HorneroOS/config so offscreen qs invariance & AA checks run in CI even when
# HORNERO_CONFIG_DIR is not checked out alongside shell.
CONFIG_FIXED_THEMES = {
    "hornero-signal-alabaster": {
        "id": "hornero-signal-alabaster",
        "name": "Hornero Signal Alabaster",
        "mode": "light",
        "palette": {
            "ground": "#ECEFF4", "sunken": "#E3E7EE", "base": "#F3F5F9",
            "panel": "#F9FAFC", "raised": "#FFFFFF", "lifted": "#FFFFFF",
            "ink": "#1F2937", "inkMuted": "#4B5563", "inkFaint": "#647082",
            "rule": "#D0D7E2", "ruleStrong": "#798699", "focus": "#0E6288",
            "signal": "#9A4D00", "glow": "#9A4D00", "onSignal": "#FFFFFF",
            "signalWell": "#FCE8CD", "onSignalWell": "#472300",
            "cue": "#0E6288", "onCue": "#FFFFFF", "cueWell": "#D6EEF9", "onCueWell": "#083449",
            "phosphor": "#176B45", "onPhosphor": "#FFFFFF", "phosphorWell": "#D5F2E4", "onPhosphorWell": "#0A3622",
            "alert": "#B42318", "onAlert": "#FFFFFF", "alertWell": "#FCE0DD", "onAlertWell": "#55100B",
            "inverse": "#1F2937", "onInverse": "#F9FAFC", "inverseSignal": "#F5AE52",
            "scrim": "#000000", "shadow": "#000000",
        },
        "terminal": [
            "#1F2937", "#B42318", "#176B45", "#9A4D00", "#0E6288", "#6B3FA0", "#0E6B73", "#4B5563",
            "#647082", "#D4382C", "#1E8557", "#B85D00", "#167BA8", "#8554C2", "#13858F", "#374151",
        ],
    },
    "ceibo": {
        "id": "ceibo",
        "name": "Ceibo",
        "mode": "light",
        "palette": {
            "ground": "#ECE9EE", "sunken": "#E3DFE6", "base": "#F4F2F6",
            "panel": "#F9F8FA", "raised": "#FDFCFE", "lifted": "#FFFFFF",
            "ink": "#2E2630", "inkMuted": "#5B505E", "inkFaint": "#6D6270",
            "rule": "#D8D2DC", "ruleStrong": "#827786", "focus": "#185E85",
            "signal": "#9E2A48", "glow": "#9E2A48", "onSignal": "#FFFFFF",
            "signalWell": "#FBDDE5", "onSignalWell": "#4E1121",
            "cue": "#185E85", "onCue": "#FFFFFF", "cueWell": "#D6ECF8", "onCueWell": "#0B3248",
            "phosphor": "#1F6644", "onPhosphor": "#FFFFFF", "phosphorWell": "#D5F3E3", "onPhosphorWell": "#0D3522",
            "alert": "#A6331F", "onAlert": "#FFFFFF", "alertWell": "#FCE0DA", "onAlertWell": "#52160C",
            "inverse": "#2E2630", "onInverse": "#F9F8FA", "inverseSignal": "#F18ABC",
            "scrim": "#000000", "shadow": "#000000",
        },
        "terminal": [
            "#2E2630", "#A6331F", "#1F6644", "#8A4B00", "#185E85", "#8C2D6D", "#12686E", "#5B505E",
            "#6D6270", "#C7422A", "#268055", "#A65C00", "#1F76A6", "#AB3B86", "#16828A", "#433847",
        ],
    },
    "glaciar": {
        "id": "glaciar",
        "name": "Glaciar",
        "mode": "light",
        "palette": {
            "ground": "#E3EFF5", "sunken": "#DAE7F0", "base": "#EEF5FA",
            "panel": "#F5FAFD", "raised": "#FCFEFF", "lifted": "#FFFFFF",
            "ink": "#1F3240", "inkMuted": "#476070", "inkFaint": "#5A7282",
            "rule": "#CBE0EC", "ruleStrong": "#6F8898", "focus": "#0F6466",
            "signal": "#0E5D7E", "glow": "#0E5D7E", "onSignal": "#FFFFFF",
            "signalWell": "#D3EEF9", "onSignalWell": "#063042",
            "cue": "#0F6466", "onCue": "#FFFFFF", "cueWell": "#D2F2F0", "onCueWell": "#073435",
            "phosphor": "#1B6649", "onPhosphor": "#FFFFFF", "phosphorWell": "#D3F3E6", "onPhosphorWell": "#0C3424",
            "alert": "#A32D3F", "onAlert": "#FFFFFF", "alertWell": "#FBDDE2", "onAlertWell": "#50121C",
            "inverse": "#1F3240", "onInverse": "#F5FAFD", "inverseSignal": "#77C9EC",
            "scrim": "#000000", "shadow": "#000000",
        },
        "terminal": [
            "#1F3240", "#A32D3F", "#1B6649", "#874B00", "#0E5D7E", "#64449E", "#0F6466", "#476070",
            "#5A7282", "#C43B50", "#227E5B", "#A35C00", "#14769E", "#7C56BE", "#147E80", "#30485A",
        ],
    },
    "jacaranda": {
        "id": "jacaranda",
        "name": "Jacarandá",
        "mode": "light",
        "palette": {
            "ground": "#EAE7F3", "sunken": "#E1DDEF", "base": "#F3F0F9",
            "panel": "#F8F6FC", "raised": "#FDFCFE", "lifted": "#FFFFFF",
            "ink": "#2B2640", "inkMuted": "#544D6E", "inkFaint": "#675F82",
            "rule": "#D5CFE5", "ruleStrong": "#7B7396", "focus": "#185E8A",
            "signal": "#6538A6", "glow": "#6538A6", "onSignal": "#FFFFFF",
            "signalWell": "#E8DCFC", "onSignalWell": "#2E1554",
            "cue": "#185E8A", "onCue": "#FFFFFF", "cueWell": "#D6ECFA", "onCueWell": "#0B324B",
            "phosphor": "#1E664C", "onPhosphor": "#FFFFFF", "phosphorWell": "#D4F4E7", "onPhosphorWell": "#0D3526",
            "alert": "#A62655", "onAlert": "#FFFFFF", "alertWell": "#FBDCE8", "onAlertWell": "#520E28",
            "inverse": "#2B2640", "onInverse": "#F8F6FC", "inverseSignal": "#BA9CEF",
            "scrim": "#000000", "shadow": "#000000",
        },
        "terminal": [
            "#2B2640", "#A62655", "#1E664C", "#8A4D00", "#185E8A", "#6538A6", "#126873", "#544D6E",
            "#675F82", "#C9386D", "#247E5E", "#A66000", "#1F77AD", "#804CC9", "#16828F", "#3D3659",
        ],
    },
}

SEVEN_FIXED_THEME_IDS = (
    "hornero-signal-night",
    "hornero-signal-day",
    "hornero-signal-contrast",
    "hornero-signal-alabaster",
    "ceibo",
    "glaciar",
    "jacaranda",
)


def _run_js_colour(expr: str):
    node = shutil.which("node")
    if not node:
        pytest.skip("node is required to execute services/chromatic.js")
    src = JS_COLOUR.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


def _chromatic_bin() -> str:
    env_bin = os.environ.get("HORNERO_CHROMATIC_BIN")
    if env_bin and os.access(env_bin, os.X_OK):
        return env_bin
    pkg_bin = "/usr/lib/hornero/hornero-chromatic"
    if os.access(pkg_bin, os.X_OK):
        return pkg_bin
    pytest.skip("hornero-chromatic binary not available")
    return ""


def _oklab_chroma(hex_colour: str) -> float:
    r, g, b = (int(hex_colour[i:i + 2], 16) / 255 for i in (1, 3, 5))
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in (r, g, b)]
    l_ = math.cbrt(0.4122214708 * lin[0] + 0.5363325363 * lin[1] + 0.0514459929 * lin[2])
    m_ = math.cbrt(0.2119034982 * lin[0] + 0.6806995451 * lin[1] + 0.1073969566 * lin[2])
    s_ = math.cbrt(0.0883024619 * lin[0] + 0.2817188376 * lin[1] + 0.6299787005 * lin[2])
    a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    bb = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return math.hypot(a, bb)


def _assert_aa_palette(palette: dict[str, str], label: str, text_surfaces=SURFACES) -> None:
    for fg in ("ink", "inkMuted", "signal", "cue", "phosphor", "alert"):
        for bg in text_surfaces:
            ratio = contrast(palette[fg], palette[bg])
            assert ratio >= 4.5, f"{label}: {fg} on {bg} = {ratio:.2f} < 4.5"
    for role in ("signal", "cue", "phosphor", "alert"):
        on_role = "on" + role[0].upper() + role[1:]
        assert contrast(palette[on_role], palette[role]) >= 4.5, f"{label}: {on_role} on {role}"
        assert contrast(palette[on_role + "Well"], palette[role + "Well"]) >= 4.5, f"{label}: {on_role}Well"
    assert contrast(palette["onInverse"], palette["inverse"]) >= 4.5, f"{label}: onInverse"
    for bg in SURFACES:
        ratio = contrast(palette["focus"], palette[bg])
        assert ratio >= 3.0, f"{label}: focus on {bg} = {ratio:.2f} < 3.0"
    for bg in ("base", "panel", "lifted"):
        ratio = contrast(palette["ruleStrong"], palette[bg])
        assert ratio >= 3.0, f"{label}: ruleStrong on {bg} = {ratio:.2f} < 3.0"


def _run_custom_qs(tmp_path: Path, qml_body: str, *, use_real_helper: bool = False) -> tuple[dict, Path]:
    root = build_root(tmp_path / "root")
    xdg = tmp_path / "xdg"
    seed_xdg(xdg)
    (root / "shell.qml").write_text(qml_body, encoding="utf-8")

    fx = ROOT / "tests" / "fixtures" / "chromatic"
    bindir = tmp_path / "bin"
    bindir.mkdir(exist_ok=True)
    ctl = bindir / "horneroctl"
    if not ctl.exists():
        ctl.write_text(f'#!/bin/sh\nexec "{fx / "fake-horneroctl.sh"}" "$@"\n', encoding="utf-8")
        ctl.chmod(0o755)

    env = {
        "PATH": f"{bindir}:{os.environ['PATH']}",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": os.environ.get("XDG_RUNTIME_DIR", str(tmp_path)),
        "HOME": str(xdg / "home"),
        "USER": "operator",
        "LOGNAME": "operator",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QSG_RHI_BACKEND": "opengl",
        "FAKE_CTL_LOG": str(tmp_path / "ctl.log"),
    }
    if not use_real_helper:
        env["HORNERO_CHROMATIC_BIN"] = str(fx / "fake-helper.sh")

    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True, text=True, timeout=90, env=env, cwd=tmp_path,
    )
    log = proc.stdout + proc.stderr
    lines = [ln for ln in log.splitlines() if "HRESULT " in ln]
    assert lines, f"offscreen qs produced no HRESULT (rc={proc.returncode}):\n{log[-2500:]}"
    return json.loads(lines[-1].split("HRESULT ", 1)[1]), tmp_path


# ---------------------------------------------------------------------------
# Group A: 7 Fixed Themes Invariance & WCAG AA Contrast
# ---------------------------------------------------------------------------

def test_fixed_themes_wallpaper_invariance_static_contract() -> None:
    pipeline = (SERVICES / "ThemePipeline.qml").read_text(encoding="utf-8")
    set_wp = pipeline.split("function setWallpaper(", 1)[1].split("\n    }\n", 1)[0]
    assert 'kind: "wallpaper"' in set_wp
    assert "applyScheme" not in set_wp and "persistScheme" not in set_wp

    wp_branch = pipeline.split('} else if (job.kind === "wallpaper") {', 1)[1].split("} else if", 1)[0]
    assert "writeWallpaperPointer.running = true" in wp_branch
    assert "Signal" not in wp_branch and "Chromatic" not in wp_branch

    preview = (SERVICES / "ChromaticPreview.qml").read_text(encoding="utf-8")
    on_wp = preview.split("function onWallpaperChanged(", 1)[1].split("\n    }\n", 1)[0]
    assert 'if (Config.appearance.theme !== "hornero-chromatic")\n            return;' in on_wp


def test_all_seven_fixed_themes_pass_wcag_aa() -> None:
    all_themes = dict(built_in_themes())
    all_themes.update(CONFIG_FIXED_THEMES)
    assert set(SEVEN_FIXED_THEME_IDS).issubset(all_themes)
    for theme_id in SEVEN_FIXED_THEME_IDS:
        _assert_aa_palette(all_themes[theme_id]["palette"], theme_id)

    cfg_dir = os.environ.get("HORNERO_CONFIG_DIR")
    if cfg_dir:
        themes_dir = Path(cfg_dir) / "profiles" / "themes"
        for theme_id in ("hornero-signal-alabaster", "ceibo", "glaciar", "jacaranda"):
            disk_file = themes_dir / theme_id / "theme.json"
            if disk_file.is_file():
                doc = json.loads(disk_file.read_text(encoding="utf-8"))
                _assert_aa_palette(doc["palette"], f"config:{theme_id}")


@requires_qs
def test_offscreen_all_seven_fixed_themes_never_shift_on_wallpaper_change(tmp_path: Path) -> None:
    fixed_json = json.dumps(CONFIG_FIXED_THEMES)
    wall_a = str(tmp_path / "wall-a.jpg")
    wall_b = str(tmp_path / "wall-b.jpg")
    qml = f"""import QtQuick
import Quickshell
import qs.services
import qs.config

ShellRoot {{
    id: root
    readonly property var extraThemes: ({fixed_json})
    readonly property var ids: {json.dumps(list(SEVEN_FIXED_THEME_IDS))}

    function snap(): var {{
        const out = {{}};
        for (const r of Signal.roles)
            out[r] = String(Signal.current[r]);
        out.glow = String(Signal.current.glow);
        return out;
    }}

    Timer {{
        interval: 600
        running: true
        onTriggered: {{
            Config.appearance.chromatic.transition = "instant";
            const results = {{}};
            for (const id of root.ids) {{
                Config.appearance.theme = id;
                if (Signal.isBuiltInTheme(id))
                    Signal.applyBuiltInTheme(id);
                else
                    Signal.applyScheme(root.extraThemes[id]);
                const before = root.snap();
                const idBefore = Signal.themeId;
                ThemePipeline.setWallpaper({json.dumps(wall_a)});
                ChromaticPreview.onWallpaperChanged();
                ThemePipeline.setWallpaper({json.dumps(wall_b)});
                ChromaticPreview.onWallpaperChanged();
                const after = root.snap();
                results[id] = {{
                    "idBefore": idBefore,
                    "idAfter": Signal.themeId,
                    "identical": JSON.stringify(before) === JSON.stringify(after),
                    "focus": after.focus,
                    "ground": after.ground
                }};
            }}
            console.log("HRESULT " + JSON.stringify({{"results": results}}));
            Qt.quit();
        }}
    }}
}}
"""
    res, scratch = _run_custom_qs(tmp_path, qml)
    results = res["results"]
    assert set(results) == set(SEVEN_FIXED_THEME_IDS)
    for theme_id in SEVEN_FIXED_THEME_IDS:
        row = results[theme_id]
        assert row["idBefore"] == theme_id and row["idAfter"] == theme_id, (theme_id, row)
        assert row["identical"] is True, f"{theme_id} palette shifted on wallpaper change"
    ctl_log = (scratch / "ctl.log").read_text(encoding="utf-8") if (scratch / "ctl.log").exists() else ""
    assert "chromatic follow" not in ctl_log, f"unexpected chromatic follow call: {ctl_log}"


# ---------------------------------------------------------------------------
# Group B: Light & Dark Chromatic Contrast (Normal & Warm/Olive) + Sync
# ---------------------------------------------------------------------------

def test_chromatic_js_oklab_tween_and_ensure_contrast_light_and_dark() -> None:
    themes = built_in_themes()
    out = _run_js_colour(
        "const night = flatten(%s), day = flatten(%s);"
        "const n2d = [], d2n = [];"
        "for (let i = 1; i <= 12; i++) { n2d.push(frame(night, day, i, 12).ground); d2n.push(frame(day, night, i, 12).ground); }"
        "const fixLight = ensureContrast('#9A8F35', '#F3F5F9', 4.5);"
        "const fixDark = ensureContrast('#6E7B2C', '#10151C', 4.5);"
        "return {n2d, d2n, dayGround: day.ground, nightGround: night.ground,"
        " fixLight, cLight: contrast(fixLight, '#F3F5F9'),"
        " fixDark, cDark: contrast(fixDark, '#10151C')};"
        % (json.dumps(themes["hornero-signal-night"]), json.dumps(themes["hornero-signal-day"]))
    )
    assert out["n2d"][-1] == out["dayGround"]
    assert out["d2n"][-1] == out["nightGround"]
    assert out["cLight"] >= 4.5
    assert out["cDark"] >= 4.5


def test_chromatic_light_dark_coordination_contracts() -> None:
    preview = (SERVICES / "ChromaticPreview.qml").read_text(encoding="utf-8")
    assert ', "/usr/lib/hornero/hornero-chromatic"]' in preview
    assert "onPerModeChanged: _variantTrigger.restart()" in preview
    assert "function applyPerModeChange(): void" in preview
    assert "function onThemeModeChanged(): void" in preview

    section = (SECTIONS / "ChromaticSection.qml").read_text(encoding="utf-8")
    assert "ChromaticPreview.applyPerModeChange();" in section


@requires_qs
def test_offscreen_chromatic_light_dark_mode_sync_and_per_mode_apply(tmp_path: Path) -> None:
    qml = """import QtQuick
import Quickshell
import qs.services
import qs.config

ShellRoot {
    id: root
    property var out: ({})
    property int phase: 0

    Timer {
        interval: 600
        running: true
        onTriggered: {
            Config.appearance.chromatic.transition = "instant";
            Signal.applyBuiltInTheme("hornero-signal-night");
            ChromaticPreview.probe();
            waitProbe.start();
        }
    }

    Timer {
        id: waitProbe
        property int ticks: 0
        interval: 100
        repeat: true
        onTriggered: {
            ticks++;
            if (ticks > 120) {
                waitProbe.stop();
                root.out.timeout = true;
                root.out.dbg = [root.phase, ChromaticPreview.helperChecked, ChromaticPreview.helperAvailable, ChromaticPreview.busy, ChromaticPreview.applying, ChromaticPreview.errorCode, ChromaticPreview.applyError, ChromaticPreview.lastAppliedFingerprint, ChromaticPreview._applyWanted];
                console.log("HRESULT " + JSON.stringify(root.out));
                Qt.quit();
                return;
            }
            if (!ChromaticPreview.helperChecked)
                return;
            if (root.phase === 0) {
                root.out.initialMode = ChromaticPreview.request.currentMode;
                // Switch live mode dark -> light while NOT previewing
                Signal.applyBuiltInTheme("hornero-signal-day");
                root.out.afterDayMode = ChromaticPreview.request.currentMode;
                // Start a preview and switch mode: request.currentMode must NOT clobber mid-preview
                const cand = JSON.parse(JSON.stringify(Signal.builtInThemes["hornero-signal-night"]));
                cand.id = "hornero-chromatic";
                Signal.beginPreview(cand);
                root.out.duringPreviewMode = ChromaticPreview.request.currentMode;
                Signal.cancelPreview();
                // Trigger per-mode auto-apply
                ChromaticPreview.setSource("house", "");
                Config.appearance.chromatic.perMode.light.variant = "muted";
                ChromaticPreview.applyPerModeChange();
                root.phase = 1;
            } else if (root.phase === 1 && !ChromaticPreview.busy && !ChromaticPreview.applying && ChromaticPreview.lastAppliedFingerprint !== "") {
                waitProbe.stop();
                root.out.appliedFp = ChromaticPreview.lastAppliedFingerprint;
                console.log("HRESULT " + JSON.stringify(root.out));
                Qt.quit();
            }
        }
    }
}
"""
    res, scratch = _run_custom_qs(tmp_path, qml)
    assert not res.get("timeout"), f"qs timed out: {res}"
    assert res["initialMode"] == "dark"
    assert res["afterDayMode"] == "light"
    assert res["duringPreviewMode"] == "light"
    assert res["appliedFp"].startswith("sha256:")
    ctl_log = (scratch / "ctl.log").read_text(encoding="utf-8")
    assert "appearance chromatic apply" in ctl_log
    assert "--variant muted" in ctl_log


def test_chromatic_engine_light_and_dark_normal_and_warm_olive_aa(tmp_path: Path) -> None:
    bin_path = _chromatic_bin()
    env = dict(os.environ)
    env["HOME"] = str(tmp_path / "home")
    for k in ("XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
        d = tmp_path / k.lower()
        d.mkdir(parents=True, exist_ok=True)
        env[k] = str(d)
    (tmp_path / "home").mkdir(exist_ok=True)

    # Create a real synthetic warm/olive PPM image and a cool/normal PPM image.
    olive_ppm = tmp_path / "warm_olive.ppm"
    cool_ppm = tmp_path / "cool_blue.ppm"
    for path, rgb in ((olive_ppm, b"\x8b\x7e\x2a"), (cool_ppm, b"\x2a\x6f\xd6")):
        path.write_bytes(b"P6\n16 16\n255\n" + rgb * (16 * 16))

    seeds_and_images = [
        ("normal-blue", ["--seed", "#2A6FD6"]),
        ("normal-rose", ["--seed", "#D94A64"]),
        ("warm-olive-seed-1", ["--seed", "#8B7E2A"]),
        ("warm-olive-seed-2", ["--seed", "#7D8432"]),
        ("warm-olive-seed-3", ["--seed", "#B8860B"]),
        ("warm-olive-img", ["--source", str(olive_ppm)]),
        ("cool-img", ["--source", str(cool_ppm)]),
    ]
    variants = ["balanced", "vibrant", "expressive", "muted", "monochrome", "high-contrast"]
    surface_text = ("sunken", "base", "panel", "raised")

    for label, src_args in seeds_and_images:
        for mode in ("dark", "light"):
            for variant in variants:
                proc = subprocess.run(
                    [bin_path, "generate", "--no-cache", *src_args, "--variant", variant, "--mode", mode],
                    capture_output=True, text=True, env=env, timeout=30,
                )
                assert proc.returncode == 0, f"{label}/{mode}/{variant}: {proc.stderr}"
                doc = json.loads(proc.stdout)
                assert doc["gates"]["passed"] is True, f"{label}/{mode}/{variant} gates failed"
                pal = doc["scheme"]["palette"]
                _assert_aa_palette(pal, f"{label}/{mode}/{variant}", text_surfaces=surface_text)
                if "warm-olive" in label and variant in ("balanced", "muted"):
                    for surf in SURFACES:
                        assert _oklab_chroma(pal[surf]) <= 0.020, (
                            f"{label}/{mode}/{variant} {surf} chroma {_oklab_chroma(pal[surf]):.4f} > 0.020"
                        )


# ---------------------------------------------------------------------------
# Group C: WCAG 2.2 AA Focus, Keyboard Traversal, OKLab Double-Filter & Motion Sync
# ---------------------------------------------------------------------------

def test_m2_2_surfaces_remove_styledrect_wrappers_and_gate_color_behaviors() -> None:
    m2_2_qml = [
        SECTIONS / "ThemesSection.qml",
        SECTIONS / "ChromaticSection.qml",
        SECTIONS / "ChromaticVariantGallery.qml",
        SECTIONS / "AnimationsSection.qml",
        ACCESSIBILITY_PANE,
        APPEARANCE / "PaletteOption.qml",
        SECTIONS / "ChromaticSourceRow.qml",
        APPEARANCE / "AppearancePreviewPane.qml",
    ]
    for path in m2_2_qml:
        text = path.read_text(encoding="utf-8")
        assert "StyledRect" not in text, f"{path.name} still uses StyledRect"
        for m in re.finditer(r"Behavior on (?:border\.)?color\s*\{([^}]*(?:\{[^}]*\}[^}]*)*)\}", text, re.S):
            block = m.group(1)
            assert "!Signal.transitionActive" in block, (
                f"{path.name} has un-gated color Behavior: {block.strip()}"
            )

    palette_opt = (APPEARANCE / "PaletteOption.qml").read_text(encoding="utf-8")
    assert "Behavior" not in palette_opt and "Anim" not in palette_opt


def test_wcag_aa_focus_rings_and_keyboard_traversal_contracts() -> None:
    themes = (SECTIONS / "ThemesSection.qml").read_text(encoding="utf-8")
    chromatic_card = themes.split("id: chromaticCard", 1)[1].split("SwitchRow {", 1)[0]
    for needle in ("FocusRing {", "FocusMode.reportFocus", "FocusMode.reportPointer",
                   "FocusMode.handleTab", "Qt.Key_Enter", "Qt.Key_Return", "Qt.Key_Space"):
        assert needle in chromatic_card, f"chromaticCard missing {needle}"

    thumb = themes.split("id: wallpaperThumb", 1)[1].split("MouseArea {", 1)[0]
    interactive = thumb.split("Interactive {", 1)[1]
    assert "Accessible.role: Accessible.Button" in interactive
    assert "Accessible.name:" in interactive

    gallery = (SECTIONS / "ChromaticVariantGallery.qml").read_text(encoding="utf-8")
    assert "Accessible.role: Accessible.Grouping" in gallery
    assert "Accessible.role: Accessible.RadioButton" not in gallery
    assert "hasCurrentTile" in gallery and "tabStop: index === 0 || selected" not in gallery
    assert "target.forceActiveFocus(" in gallery

    palette_opt = (APPEARANCE / "PaletteOption.qml").read_text(encoding="utf-8")
    for needle in ("FocusRing {", "FocusMode.reportFocus", "FocusMode.reportPointer", "FocusMode.handleTab"):
        assert needle in palette_opt, f"PaletteOption missing {needle}"

    src_row = (SECTIONS / "ChromaticSourceRow.qml").read_text(encoding="utf-8")
    seg_block = src_row.split("SegmentedControl {", 1)[1].split("}", 1)[0]
    assert "Layout.fillWidth: true" in seg_block
    assert "Layout.minimumWidth: 0" in seg_block
    seed_chip = src_row.split("id: seedChip", 1)[1].split("// Manual accent picker", 1)[0]
    for needle in ("FocusRing {", "FocusMode.reportFocus", "FocusMode.reportPointer",
                   "FocusMode.handleTab", "Qt.Key_Enter"):
        assert needle in seed_chip, f"seedChip missing {needle}"


def test_motion_profile_and_curve_style_sync_and_compositor_gating_contracts() -> None:
    anim = (SECTIONS / "AnimationsSection.qml").read_text(encoding="utf-8")
    for needle in ('curveStyle: "lively"', 'curveStyle: "smooth"', 'curveStyle: "snappy"',
                   "Config.appearance.anim.curveStyle = modelData.curveStyle",
                   "Config.appearance.reducedMotion = false",
                   'qsTr("Curve style")',
                   'qsTr("Active profile: %1 · Curve style: %2")'):
        assert needle in anim, f"AnimationsSection missing {needle}"
    reset_btn = anim.split('qsTr("Reset motion feel")', 1)[1].split("onClicked:", 1)[0]
    assert "disabled:" in reset_btn and "\n            enabled:" not in reset_btn

    a11y = ACCESSIBILITY_PANE.read_text(encoding="utf-8")
    for needle in ('qsTr("Motion profile")',
                   'curveStyle: "lively"', 'curveStyle: "smooth"', 'curveStyle: "snappy"',
                   "Config.appearance.anim.curveStyle = modelData.curveStyle",
                   'qsTr("Active profile: %1 · Curve style: %2")',
                   "if (!Compositor.isHyprland)",
                   "enabled: Compositor.isHyprland"):
        assert needle in a11y, f"AccessibilityPane missing {needle}"


@requires_qs
def test_offscreen_variant_gallery_roving_tab_and_motion_profile_sync(tmp_path: Path) -> None:
    qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
import qs.config
import qs.modules.controlcenter.appearance.sections as AppSections
import qs.modules.controlcenter.accessibility as A11y

ShellRoot {
    id: root
    property var out: ({})

    QtObject {
        id: dummySession
        property string active: "accessibility"
        property string requestedSection: ""
        function navigateTo(): void {}
    }

    QtObject {
        id: dummyPane
        property real animDurationsScale: Config.appearance.anim.durations.scale
        function saveConfig(): void { Config.save(); }
    }

    Window {
        id: win
        visible: true
        width: 800
        height: 900

        Column {
            anchors.fill: parent

            AppSections.ChromaticVariantGallery {
                id: gallery
                width: 600
                current: "vibrant"
                resolved: "vibrant"
                onChosen: v => {
                    current = v;
                    root.out.chosenAfterStep = v;
                }
            }

            AppSections.AnimationsSection {
                id: animSec
                width: 600
                rootPane: dummyPane
                expanded: true
            }

            A11y.AccessibilityPane {
                id: a11yPane
                width: 600
                height: 400
                session: dummySession
            }
        }
    }

    function findButtons(item: Item, prefix: string, out: var): void {
        if (!item) return;
        const name = item.Accessible ? item.Accessible.name : "";
        if (typeof name === "string" && name.indexOf(prefix) === 0 && typeof item.clicked === "function")
            out.push(item);
        const ch = item.children || [];
        for (let i = 0; i < ch.length; i++)
            findButtons(ch[i], prefix, out);
    }

    function collectPaletteOptions(item: Item, out: var): void {
        if (!item) return;
        if (item.hasOwnProperty("tabStop") && item.hasOwnProperty("selected"))
            out.push(item);
        const ch = item.children || [];
        for (let i = 0; i < ch.length; i++)
            collectPaletteOptions(ch[i], out);
    }

    Timer {
        interval: 600
        running: true
        onTriggered: {
            const opts = [];
            root.collectPaletteOptions(gallery, opts);
            const tabStops = opts.filter(o => o.tabStop).map(o => o.title);
            root.out.initialTabStops = tabStops;

            // Step forward from the selected tile ("Vibrant", index 2 -> "Expressive", index 3)
            const vibrantTile = opts.find(o => o.selected);
            vibrantTile.forceActiveFocus(Qt.TabFocusReason);
            vibrantTile.step(1);
            const activeAfterStep = opts.find(o => o.activeFocus);
            root.out.focusAfterStep = activeAfterStep ? activeAfterStep.title : "";
            root.out.keyboardModeAfterStep = FocusMode.keyboard;

            // Test motionProfile -> curveStyle sync in AnimationsSection
            const animBtns = [];
            root.findButtons(animSec, "Motion profile:", animBtns);
            const byName = {};
            for (const b of animBtns)
                byName[b.text] = b;

            byName["Expressive"].clicked();
            root.out.afterExpressive = [Config.appearance.motionProfile, Appearance.anim.curves.style, Config.appearance.reducedMotion];

            byName["Performance"].clicked();
            root.out.afterPerformance = [Config.appearance.motionProfile, Appearance.anim.curves.style, Config.appearance.reducedMotion];

            byName["Reduced Motion"].clicked();
            root.out.afterReduced = [Config.appearance.motionProfile, Appearance.anim.curves.style];

            // Test AccessibilityPane profile sync restores balanced -> smooth and clears reducedMotion
            const a11yBtns = [];
            root.findButtons(a11yPane, "Motion profile:", a11yBtns);
            const a11yByName = {};
            for (const b of a11yBtns)
                a11yByName[b.text] = b;
            Config.appearance.reducedMotion = true;
            a11yByName["Balanced"].clicked();
            root.out.afterA11yBalanced = [Config.appearance.motionProfile, Appearance.anim.curves.style, Config.appearance.reducedMotion];

            console.log("HRESULT " + JSON.stringify(root.out));
            Qt.quit();
        }
    }
}
"""
    res, _ = _run_custom_qs(tmp_path, qml)
    assert res["initialTabStops"] == ["Vibrant"]
    assert res["chosenAfterStep"] == "expressive"
    assert res["focusAfterStep"] == "Expressive"
    assert res["keyboardModeAfterStep"] is True
    assert res["afterExpressive"] == ["expressive", "lively", False]
    assert res["afterPerformance"] == ["performance", "snappy", False]
    assert res["afterReduced"] == ["reduced", "snappy"]
    assert res["afterA11yBalanced"] == ["balanced", "smooth", False]
