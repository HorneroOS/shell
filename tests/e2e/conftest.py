"""Shared fixtures & offscreen execution helpers for HorneroOS/shell Tier 1-4 E2E tests.

All runs stay strictly isolated inside pytest tmp_path (XDG_*, HOME, PATH,
HORNERO_WALLPAPERS_DIR) with QT_QPA_PLATFORM=offscreen and LIBGL_ALWAYS_SOFTWARE=1.
Live quickshell sessions on the host are never touched.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import sys
import uuid
from pathlib import Path
from typing import Any

import pytest

TESTS_DIR = Path(__file__).resolve().parents[1]
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from .shims import (
    write_horneroctl_shim,
    write_hyprctl_shim,
    write_niri_shim,
    write_tesseract_and_pactl_shims,
    write_wallpaper_corpus,
)

ROOT = Path(__file__).resolve().parents[2]
QS = shutil.which("qs")
DBUS_RUN_SESSION = shutil.which("dbus-run-session")
NODE = shutil.which("node")


def _find_qmltestrunner() -> str | None:
    p = Path("/usr/lib/qt6/bin/qmltestrunner")
    if p.is_file():
        return str(p)
    return shutil.which("qmltestrunner6") or shutil.which("qmltestrunner")


QMLTESTRUNNER = _find_qmltestrunner()

requires_qs = pytest.mark.skipif(
    not (QS and DBUS_RUN_SESSION),
    reason="NOT RUN: quickshell (qs) and dbus-run-session required",
)
requires_qmltestrunner = pytest.mark.skipif(
    not QMLTESTRUNNER,
    reason="NOT RUN: Qt6 qmltestrunner required",
)
requires_node = pytest.mark.skipif(
    not NODE,
    reason="NOT RUN: node required for JS module evaluation",
)

ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")
FATAL_QML_RE = re.compile(
    r"(ReferenceError:|TypeError:|SyntaxError:|Binding loop detected|"
    r"Failed to load configuration|Cannot assign to non-existent|"
    r"Type \S+ unavailable|is not a type)"
)
# Escalated upstream shell bug in modules/plugins/PluginBarWidgets.qml:133
# (Qt.callLater(root.replan) invoked with null Overflow JS library when an
# ExtensionsIsland registers an overflow sink on multi-island presets).
# Qt builds word the same TypeError two ways ("Cannot call method" vs
# "Cannot read property"); both spellings denote this exact known bug.
KNOWN_BAR_OVERFLOW_CALL_LATER_RE = re.compile(
    r"@modules/plugins/PluginBarWidgets\.qml\[133:-1\]: TypeError: Cannot (?:call method|read property) 'plan' of null"
)
# Escalated upstream shell bug in components/placement/AnchoredSurface.qml:84/305
# (onPlacementChanged mutates root._lastSide synchronously while placement binds
# to previousSide: root._lastSide when WeatherPopout resizes asynchronously).
KNOWN_ANCHORED_PLACEMENT_LOOP_RE = re.compile(
    r'(?:@components/placement/AnchoredSurface\.qml\[\d+:\d+\]:.*Binding loop detected for property "placement"'
    r'|QML (?:Wrapper|AnchoredSurface) at @(?:shell\.qml|modules/bar/popouts/Wrapper\.qml|components/placement/AnchoredSurface\.qml)\[\d+:\d+\]: Binding loop detected for property "placement":\n'
    r'\s*(?:qs:@/qs/)?components/placement/AnchoredSurface\.qml:\d+:\d+)'
)
# Escalated upstream shell bug in modules/bar/popouts/Network.qml:436
# (rescanTactile TactileLayer implicitWidth/implicitHeight binding loop).
KNOWN_NETWORK_TACTILE_LOOP_RE = re.compile(
    r'@modules/bar/popouts/Network\.qml\[436:5\]: Binding loop detected for property "implicit(?:Width|Height)"'
)


def _strip_panel_windows(root: Path) -> None:
    for name in ("Notifs.qml", "IdleInhibitor.qml", "Experience.qml"):
        p = root / "services" / name
        t = p.read_text(encoding="utf-8")
        t = re.sub(r"window: PanelWindow \{.*?\n        \}\n", "window: null\n", t, flags=re.S)
        t = t.replace("PanelWindow {", "Item {")
        t = re.sub(r'\n\s*color: "transparent"\n', "\n", t)
        t = re.sub(r"\n\s*mask: Region \{\}\n", "\n", t)
        p.write_text(t, encoding="utf-8")


def _patch_density_for_offscreen(root: Path) -> None:
    """Allow E2E tests to drive virtual screen height via HH without modifying source."""
    p = root / "services" / "Density.qml"
    t = p.read_text(encoding="utf-8")
    t = re.sub(
        r"readonly property real screenHeight:.*",
        'readonly property real screenHeight: parseInt(Quickshell.env("HH")) || (Quickshell.screens.length > 0 ? Quickshell.screens[0].height : 1080)',
        t,
    )
    p.write_text(t, encoding="utf-8")


def build_e2e_shell_tree(dest: Path) -> Path:
    """Create a disposable offscreen copy of the shell with harness_shell.qml."""
    if dest.exists():
        shutil.rmtree(dest)

    def ignore(_dir: str, names: list[str]) -> list[str]:
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, dest, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", dest / "assets")
    _strip_panel_windows(dest)
    _patch_density_for_offscreen(dest)
    shutil.copy(ROOT / "tests" / "atspi" / "lockstub" / "Pam.qml", dest / "modules" / "lock" / "Pam.qml")
    shutil.copy(ROOT / "tests" / "e2e" / "harness_shell.qml", dest / "shell.qml")
    return dest


@pytest.fixture(scope="session")
def e2e_shell_tree(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """Session-cached offscreen QML tree (read-only during tests; per-test state lives in XDG)."""
    dest = tmp_path_factory.mktemp("e2e_shell_root") / "root"
    return build_e2e_shell_tree(dest)


def load_preset_merged_config(
    *,
    preset_name: str | None = None,
    theme: str = "hornero-signal-night",
    high_contrast: bool = False,
    motion_profile: str = "balanced",
    reduced_motion: bool = False,
    curve_style: str = "smooth",
    trail_ratio: float = 1.6,
    wallpaper_transition: str = "circular",
    wallpaper_origin: str = "cursor",
    extra_cfg: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Merge shell.default.json + optional bar preset + test appearance overrides."""
    cfg = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
    if preset_name:
        pre = json.loads((ROOT / "presets" / f"{preset_name}.json").read_text(encoding="utf-8"))

        def merge(a: dict[str, Any], b: dict[str, Any]) -> dict[str, Any]:
            for k, v in b.items():
                if k.startswith("_"):
                    continue
                if isinstance(v, dict) and isinstance(a.get(k), dict):
                    merge(a[k], v)
                else:
                    a[k] = v
            return a

        merge(cfg, pre)
    app = cfg.setdefault("appearance", {})
    app["theme"] = theme
    app["highContrast"] = high_contrast
    app["reducedMotion"] = reduced_motion
    app["motionProfile"] = motion_profile
    anim = app.setdefault("anim", {})
    anim["curveStyle"] = curve_style
    anim["trailRatio"] = trail_ratio
    bg = cfg.setdefault("background", {})
    bg["wallpaperTransition"] = wallpaper_transition
    bg["wallpaperTransitionOrigin"] = wallpaper_origin
    if extra_cfg:
        def merge2(a: dict[str, Any], b: dict[str, Any]) -> dict[str, Any]:
            for k, v in b.items():
                if isinstance(v, dict) and isinstance(a.get(k), dict):
                    merge2(a[k], v)
                else:
                    a[k] = v
            return a

        merge2(cfg, extra_cfg)
    return cfg


def build_scheme_payload(theme_id: str) -> dict[str, Any] | None:
    """Return a schema-v2 Signal scheme payload for built-in or dynamic themes."""
    from signal_tokens import built_in_themes

    built_ins = built_in_themes()
    if theme_id in built_ins:
        t = built_ins[theme_id]
        return {
            "schemaVersion": 2,
            "id": t["id"],
            "mode": t["mode"],
            "palette": t["palette"],
            "terminal": t["terminal"],
        }
    if theme_id == "hornero-signal-alabaster":
        day = built_ins["hornero-signal-day"]
        pal = dict(day["palette"])
        pal.update({"ground": "#F2F4F7", "sunken": "#EAEEF4", "base": "#F7F9FC", "panel": "#FFFFFF", "raised": "#FFFFFF", "lifted": "#FFFFFF"})
        return {
            "schemaVersion": 2,
            "id": "hornero-signal-alabaster",
            "mode": "light",
            "palette": pal,
            "terminal": day["terminal"],
        }
    if theme_id in ("hornero-chromatic-dark", "hornero-chromatic-light"):
        is_light = theme_id.endswith("-light")
        base = built_ins["hornero-signal-day" if is_light else "hornero-signal-night"]
        pal = dict(base["palette"])
        pal["signal"] = "#A34800" if is_light else "#E09840"
        return {
            "schemaVersion": 2,
            "id": "hornero-chromatic",
            "mode": "light" if is_light else "dark",
            "palette": pal,
            "terminal": base["terminal"],
            "chromatic": {
                "version": 1,
                "resolved": {"mode": "light" if is_light else "dark", "variant": "balanced"},
                "seeds": ["#D98A3A"],
                "fingerprint": f"sha256:e2e-{theme_id}",
            },
        }
    return None


def prepare_e2e_env(
    work_dir: Path,
    *,
    preset_name: str | None = None,
    theme: str = "hornero-signal-night",
    high_contrast: bool = False,
    motion_profile: str = "balanced",
    reduced_motion: bool = False,
    curve_style: str = "smooth",
    trail_ratio: float = 1.6,
    wallpaper_transition: str = "circular",
    wallpaper_origin: str = "cursor",
    screen_w: int = 1920,
    screen_h: int = 1080,
    scale_factor: float = 1.0,
    compositor: str = "wayland",
    niri_socket: Path | None = None,
    niri_outputs: dict | None = None,
    discover_mode: str = "ok",
    download_mode: str = "ok",
    plugin_entries: list[dict] | None = None,
    eq_status: dict | None = None,
    raw_shell_json: str | None = None,
    extra_cfg: dict[str, Any] | None = None,
    extra_env: dict[str, str] | None = None,
) -> tuple[dict[str, str], dict[str, Path]]:
    """Provision isolated XDG/HOME/bindir/wallpapers and return (env, paths)."""
    xdg = work_dir / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "state/hornero/wallpaper", "data/hornero/plugins", "cache", "home"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    # Keep XDG_RUNTIME_DIR short (< 50 bytes) to avoid Unix sun_path 108-byte limit
    # while still keeping everything under /home (never /tmp).
    rt_base = Path.home() / ".cache" / "h_e2e_rt"
    rt_base.mkdir(parents=True, exist_ok=True)
    rt_dir = rt_base / uuid.uuid4().hex[:10]
    rt_dir.mkdir(parents=True, exist_ok=True)
    rt_dir.chmod(0o700)

    if raw_shell_json is not None:
        (xdg / "config" / "hornero" / "shell.json").write_text(raw_shell_json, encoding="utf-8")
    else:
        cfg = load_preset_merged_config(
            preset_name=preset_name,
            theme="hornero-chromatic" if theme.startswith("hornero-chromatic") else theme,
            high_contrast=high_contrast,
            motion_profile=motion_profile,
            reduced_motion=reduced_motion,
            curve_style=curve_style,
            trail_ratio=trail_ratio,
            wallpaper_transition=wallpaper_transition,
            wallpaper_origin=wallpaper_origin,
            extra_cfg=extra_cfg,
        )
        (xdg / "config" / "hornero" / "shell.json").write_text(json.dumps(cfg, indent=2), encoding="utf-8")

    scheme = build_scheme_payload(theme)
    if scheme is not None:
        (xdg / "state" / "hornero" / "signal" / "scheme.json").write_text(
            json.dumps(scheme, indent=2), encoding="utf-8"
        )

    walls_dir = work_dir / "walls"
    corpus = write_wallpaper_corpus(walls_dir)
    (xdg / "state" / "hornero" / "wallpaper" / "path").write_text(str(corpus["night_1080"]), encoding="utf-8")

    bindir = work_dir / "bin"
    write_horneroctl_shim(
        bindir,
        discover_mode=discover_mode,
        download_mode=download_mode,
        plugin_entries=plugin_entries,
        eq_status=eq_status,
    )
    write_hyprctl_shim(bindir)
    write_niri_shim(bindir, outputs=niri_outputs)
    write_tesseract_and_pactl_shims(bindir)

    shim_log = work_dir / "shim_calls.jsonl"
    logical_w = max(320, round(screen_w / scale_factor))
    logical_h = max(320, round(screen_h / scale_factor))

    env = {
        "PATH": f"{bindir}{os.pathsep}{os.environ.get('PATH', '/usr/bin:/bin')}",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(rt_dir),
        "HOME": str(xdg / "home"),
        "LANG": "C.UTF-8",
        "SHELL": "/bin/bash",
        "USER": "hornero-e2e",
        "LOGNAME": "hornero-e2e",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QT_SCALE_FACTOR": str(scale_factor),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(ROOT / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
        "HORNERO_WALLPAPERS_DIR": str(walls_dir),
        "HORNERO_SHIM_LOG": str(shim_log),
        "HW": str(logical_w),
        "HH": str(logical_h),
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
    }
    if compositor == "hyprland":
        env["HYPRLAND_INSTANCE_SIGNATURE"] = "e2e-hypr-instance"
    elif compositor == "niri":
        sock = niri_socket or (rt_dir / "niri.sock")
        env["NIRI_SOCKET"] = str(sock)
    if extra_env:
        env.update({k: str(v) for k, v in extra_env.items()})

    paths = {
        "xdg": xdg,
        "rt_dir": rt_dir,
        "walls_dir": walls_dir,
        "bindir": bindir,
        "shim_log": shim_log,
        "night_wall": corpus["night_1080"],
        "day_wall": corpus["day_4k"],
        "olive_wall": corpus["olive_1080"],
        "crimson_wall": corpus["crimson_4k"],
    }
    return env, paths


def run_qs_scene(
    shell_tree: Path,
    work_dir: Path,
    scene: str,
    *,
    preset_name: str | None = None,
    theme: str = "hornero-signal-night",
    high_contrast: bool = False,
    motion_profile: str = "balanced",
    reduced_motion: bool = False,
    curve_style: str = "smooth",
    trail_ratio: float = 1.6,
    wallpaper_transition: str = "circular",
    wallpaper_origin: str = "cursor",
    screen_w: int = 1920,
    screen_h: int = 1080,
    scale_factor: float = 1.0,
    compositor: str = "wayland",
    niri_socket: Path | None = None,
    niri_outputs: dict | None = None,
    discover_mode: str = "ok",
    download_mode: str = "ok",
    plugin_entries: list[dict] | None = None,
    eq_status: dict | None = None,
    raw_shell_json: str | None = None,
    extra_cfg: dict[str, Any] | None = None,
    extra_env: dict[str, str] | None = None,
    allow_qml_errors: bool = False,
    timeout: int = int(os.environ.get("HORNERO_E2E_TIMEOUT", "180")),
) -> tuple[dict[str, Any], str, dict[str, Path]]:
    """Run harness_shell.qml offscreen for `scene` and return (json_payload, clean_log, paths)."""
    assert QS and DBUS_RUN_SESSION, "qs and dbus-run-session must be installed"
    env, paths = prepare_e2e_env(
        work_dir,
        preset_name=preset_name,
        theme=theme,
        high_contrast=high_contrast,
        motion_profile=motion_profile,
        reduced_motion=reduced_motion,
        curve_style=curve_style,
        trail_ratio=trail_ratio,
        wallpaper_transition=wallpaper_transition,
        wallpaper_origin=wallpaper_origin,
        screen_w=screen_w,
        screen_h=screen_h,
        scale_factor=scale_factor,
        compositor=compositor,
        niri_socket=niri_socket,
        niri_outputs=niri_outputs,
        discover_mode=discover_mode,
        download_mode=download_mode,
        plugin_entries=plugin_entries,
        eq_status=eq_status,
        raw_shell_json=raw_shell_json,
        extra_cfg=extra_cfg,
        extra_env=extra_env,
    )
    env["E2E_SCENE"] = scene
    proc = subprocess.Popen(
        [DBUS_RUN_SESSION, "--", QS, "-p", str(shell_tree), "--no-duplicate"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        env=env,
        cwd=work_dir,
        start_new_session=True,
    )
    try:
        stdout_text, _ = proc.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        stdout_text, _ = proc.communicate()
        raise
    finally:
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        else:
            # Ensure any lingering dbus-daemon / gvfs child in the session group exits
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        shutil.rmtree(paths["rt_dir"], ignore_errors=True)
    log = ANSI_RE.sub("", stdout_text)
    lines = [ln for ln in log.splitlines() if "E2E_JSON " in ln]
    assert lines, f"harness_shell.qml ({scene}) did not emit E2E_JSON (rc={proc.returncode}):\n{log[-3000:]}"
    if not allow_qml_errors:
        log_lines = log.splitlines()
        bad = [
            ln for idx, ln in enumerate(log_lines)
            if FATAL_QML_RE.search(ln)
            and not KNOWN_BAR_OVERFLOW_CALL_LATER_RE.search(ln)
            and not KNOWN_ANCHORED_PLACEMENT_LOOP_RE.search(
                ln + ("\n" + log_lines[idx + 1] if idx + 1 < len(log_lines) else "")
            )
            and not KNOWN_NETWORK_TACTILE_LOOP_RE.search(ln)
        ]
        assert not bad, f"QML runtime errors in scene {scene}:\n" + "\n".join(bad[:15])
    payload = json.loads(lines[-1].split("E2E_JSON ", 1)[1])
    return payload, log, paths


def run_js_module(rel_path: str, script_body: str) -> Any:
    """Execute a .pragma library JS module under Node.js and parse JSON stdout."""
    assert NODE, "node is required"
    src = (ROOT / rel_path).read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [NODE, "-e", src + "\n" + script_body],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, f"node failed on {rel_path}:\n{proc.stderr}"
    return json.loads(proc.stdout)
