"""Real bar popouts rendered offscreen on all four bar edges (shell#537, #512, #513, #582).

The placement solver has its own exhaustive tests; this renders the real popout
surface (modules/bar/popouts/Wrapper.qml: AnchoredSurface, SurfaceFrame,
Content and the native pages) opened from a trigger on a bar slab at the top,
bottom, left and right, attached and floating, and measures what the screen
would show: the frame against the bar and the screen, the notch against its
trigger, text that is elided or painted past the surface, and what a closed
popout leaves behind. Skipped, never faked, without quickshell.
"""
import json
import os
import re
import shutil
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs

SW, SH = 1280, 800
THICKNESS = 40
FLOATING_GAP = 8  # the bar's own margin from the screen edge
SURFACE_GAP = 4  # visual language 7: popout to bar
EDGES = ("top", "bottom", "left", "right")
STYLES = ("attached", "floating")
POPOUTS = ("audio", "battery")
EXTRA = [("top", "attached", "network"), ("top", "attached", "bluetooth"),
         ("bottom", "floating", "kblayout"), ("top", "floating", "lockstatus"),
         ("top", "attached", "mode"), ("top", "attached", "resources"),
         ("top", "attached", "weather"), ("top", "attached", "clock")]
CASES = [(e, s, n) for e in EDGES for s in STYLES for n in POPOUTS] + EXTRA


def render(tmp: Path, edge: str, style: str, name: str, out: Path | None = None, closed: Path | None = None) -> dict:
    root = tmp / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    shutil.copy(ROOT / "tests" / "qml" / "popouts" / "harness.qml", root / "shell.qml")
    xdg = tmp / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config" / "hornero" / "shell.json").write_text((ROOT / "config" / "shell.default.json").read_text())
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"), "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"), "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"), "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1",
        "PO_EDGE": edge, "PO_STYLE": style, "PO_NAME": name, "PO_W": str(SW), "PO_H": str(SH),
    }
    if out:
        env["PO_OUT"] = str(out)
    if closed:
        env["PO_CLOSED"] = str(closed)
    proc = subprocess.run(["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
                          capture_output=True, text=True, timeout=120, env=env, cwd=tmp)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    lines = [ln for ln in log.splitlines() if "POPO " in ln]
    assert lines, f"harness never reported:\n{log[-2500:]}"
    return json.loads(lines[-1].split("POPO ", 1)[1])


@pytest.fixture(scope="module")
def reports(tmp_path_factory):
    if not QS:
        pytest.skip("NOT RUN: quickshell (qs) is not installed")
    base = tmp_path_factory.mktemp("popouts")

    def one(case):
        edge, style, name = case
        tmp = base / f"{edge}-{style}-{name}"
        tmp.mkdir()
        shot = Path(os.environ["POPOUT_SHOTS"]) / f"{edge}-{style}-{name}" if os.environ.get("POPOUT_SHOTS") else None
        return case, render(tmp, edge, style, name,
                            Path(f"{shot}.png") if shot else None,
                            Path(f"{shot}-closed.png") if shot else None)

    with ThreadPoolExecutor(4) as pool:
        return dict(pool.map(one, CASES))


@requires_qs
@pytest.mark.parametrize("case", CASES, ids=lambda c: "-".join(c))
def test_no_popout_text_is_truncated_or_painted_past_its_surface(reports, case):
    assert reports[case]["open"]["issues"] == []


@requires_qs
@pytest.mark.parametrize("case", CASES, ids=lambda c: "-".join(c))
def test_frame_sits_against_its_bar_inside_the_screen(reports, case):
    edge, style, _ = case
    o = reports[case]["open"]
    x, y, w, h = o["target"]
    assert o["phase"] in ("open", "opening") and w > 0 and h > 0
    assert x >= 0 and y >= 0 and x + w <= SW and y + h <= SH, o["target"]
    inset = THICKNESS + (FLOATING_GAP if style == "floating" else 0)
    gap = 0 if style == "attached" else SURFACE_GAP
    # Distance from the bar's inner edge to the frame, along the bar's axis.
    distance = {"top": y - inset, "bottom": (SH - inset) - (y + h),
                "left": x - inset, "right": (SW - inset) - (x + w)}[edge]
    assert abs(distance - gap) < 0.5, (distance, gap, o["target"])
    assert o["attached"] is (style == "attached")


@requires_qs
@pytest.mark.parametrize("case", CASES, ids=lambda c: "-".join(c))
def test_notch_is_exactly_as_wide_as_its_trigger_and_aligned_with_it(reports, case):
    edge = case[0]
    o = reports[case]["open"]
    visible, start, length = o["notch"]
    tx, ty, tw, th = o["trigger"]
    fx, fy, fw, fh = o["target"]
    along_start = (tx - fx) if edge in ("top", "bottom") else (ty - fy)
    along_len = tw if edge in ("top", "bottom") else th
    assert visible
    assert abs(start - along_start) < 0.5 and abs(length - along_len) < 0.5, (o["notch"], along_start, along_len)


@requires_qs
@pytest.mark.parametrize("case", CASES, ids=lambda c: "-".join(c))
def test_a_closed_popout_leaves_nothing_behind(reports, case):
    closed = reports[case]["closed"]
    assert closed["visible"] is False and closed["frameVisible"] is False and closed["notchVisible"] is False
    assert closed["rect"][2] == 0 and closed["rect"][3] == 0, closed["rect"]


@requires_qs
def test_closed_popout_paints_no_amber_pixel_anywhere(tmp_path):
    Image = pytest.importorskip("PIL.Image")
    shot = tmp_path / "closed.png"
    render(tmp_path, "left", "attached", "audio", None, shot)
    im = Image.open(shot).convert("RGB")
    amber = [(x, y) for y in range(im.size[1]) for x in range(im.size[0])
             if (lambda p: p[0] > 180 and p[1] > 100 and p[2] < 120)(im.getpixel((x, y)))]
    assert amber == [], amber[:8]


# --- Contracts -----------------------------------------------------------------

def test_popout_headers_set_the_surface_minimum_width():
    page = (ROOT / "components/placement/SurfacePage.qml").read_text()
    assert "Math.max(contentWidth, headerWidth) + hPadding * 2" in page
    assert "id: contextText" in page


def test_power_and_audio_popouts_wrap_and_have_empty_states():
    battery = (ROOT / "modules/bar/popouts/Battery.qml").read_text()
    assert battery.count("wrapMode: Text.Wrap") >= 2 and "Power profile: %1" in battery
    audio = (ROOT / "modules/bar/popouts/Audio.qml").read_text()
    assert 'qsTr("No output device")' in audio and 'qsTr("No input device")' in audio
    assert "node.description || node.nickname || node.name" in audio


def test_kblayout_popout_uses_motion_tokens_interactive_and_tooltip():
    kb = (ROOT / "modules/bar/popouts/kblayout/KbLayout.qml").read_text()
    assert "import QtQuick.Controls" not in kb
    assert "ToolTip." not in kb
    assert "Tooltip {" in kb
    assert "Interactive {" in kb
    assert "Accessible.role: Accessible.Button" in kb
    assert "Math.max(24," in kb
    assert "FadeAnim {" in kb
    assert "MotionAnim {" in kb
    assert "Easing.OutBack" not in kb
    assert "Easing.OutCubic" not in kb
    assert "scale: 0.92" not in kb


def test_wireless_password_popout_contrast_and_motion_gating():
    wp = (ROOT / "modules/bar/popouts/WirelessPassword.qml").read_text()
    assert "color: Signal.palette.ruleStrong" not in wp
    assert "Qt.lighter(" not in wp
    assert "Signal.palette.inkMuted" in wp
    assert "Signal.palette.raised" in wp
    assert "Choreography.morph" in wp
    assert "FadeAnim {" in wp
    assert "FocusMode.handleTab(passwordContainer" in wp


def test_active_window_and_tray_menu_popouts_a11y_and_target_floors():
    aw = (ROOT / "modules/bar/popouts/ActiveWindow.qml").read_text()
    assert "implicitWidth: Compositor.activeWindow ? child.implicitWidth : 0" in aw
    assert "Interactive {" in aw
    assert 'Accessible.name: qsTr("Window details")' in aw
    assert "Math.max(24," in aw

    tm = (ROOT / "modules/bar/popouts/TrayMenu.qml").read_text()
    assert tm.count("Interactive {") >= 2
    assert "Accessible.role: Accessible.MenuItem" in tm
    assert 'Accessible.name: qsTr("Back")' in tm
    assert "Math.max(24," in tm
    assert "Signal.palette.ruleStrong" not in tm


def test_direct_ux_popouts_and_bar_triggers_wired():
    content = (ROOT / "modules/bar/popouts/Content.qml").read_text()
    assert 'name: "mode"' in content and "ExperienceMode {" in content
    assert 'name: "resources"' in content and "ResourcesPopout {" in content
    assert 'qsTr("10 · EXPERIENCE")' in content
    assert 'qsTr("11 · SYSTEM")' in content

    mode_ind = (ROOT / "modules/bar/components/ModeIndicator.qml").read_text()
    assert "signal popoutRequested(string how)" in mode_ind
    assert 'ShellActions.run("settings")' not in mode_ind

    exp_pop = (ROOT / "modules/bar/popouts/ExperienceMode.qml").read_text()
    for mode_id in ("focus", "everyday", "signal", "gaming", "studio"):
        assert f'"{mode_id}"' in exp_pop
    assert 'Experience.set(cell.modeId, "user")' in exp_pop
    assert "Experience.revert()" in exp_pop

    res_pop = (ROOT / "modules/bar/popouts/ResourcesPopout.qml").read_text()
    assert "SystemUsage" in res_pop
    assert 'horneroctl' in res_pop and '"perf"' in res_pop
    assert 'Plugins.requestDashboardTab("performance")' in res_pop

    audio = (ROOT / "modules/bar/popouts/Audio.qml").read_text()
    assert "Profiles.parseAudioEqStatus" in audio
    assert "Profiles.AUDIO_EQ_PRESETS" in audio
    assert "root.wrapper.currentAnchor.audioTab" in audio
    assert "Qt.binding(() => root.eqSwitchState)" in audio
    override_fn = audio.split("function toggleStudioOverride(): void {", 1)[1].split("function applyEqPreset", 1)[0]
    assert "root.eqForced = " not in override_fn
    status = (ROOT / "modules/bar/components/StatusIcons.qml").read_text()
    assert "audioTab: 1" in status

    seg = (ROOT / "components/controls/SegmentedControl.qml").read_text()
    assert "property bool controlled: false" in seg
    assert "if (!root.controlled)" in seg

    aw = (ROOT / "modules/bar/popouts/ActiveWindow.qml").read_text()
    assert 'Compositor.supports("windowFloatingToggle")' in aw
    assert 'Compositor.supports("fullscreen")' in aw
    assert 'Compositor.supports("windowClose")' in aw
    assert "closeArmed" in aw

    wp = (ROOT / "modules/bar/popouts/WeatherPopout.qml").read_text()
    assert "Config.services.useFahrenheit" in wp
    assert "Config.services.weatherLocation" in wp
    assert "SegmentedControl {" in wp and "controlled: true" in wp

    dw = (ROOT / "modules/dashboard/dash/Weather.qml").read_text()
    assert "Interactive {" in dw and "openWeatherConfig()" in dw

    cc = (ROOT / "modules/bar/popouts/ClockCalendar.qml").read_text()
    assert "Config.services.useTwelveHourClock" in cc
    assert "SegmentedControl {" in cc and "controlled: true" in cc

    assert "controlled: true" in res_pop
    assert "controlled: true" in audio

    kb = (ROOT / "modules/bar/popouts/kblayout/KbLayout.qml").read_text()
    assert "Signal.palette.signalWell" in kb
    for comp_rel in ("Resources.qml", "Battery.qml", "KbLayout.qml", "ModeIndicator.qml"):
        comp_src = (ROOT / "modules/bar/components" / comp_rel).read_text()
        assert "signal popoutRequested(string how)" in comp_src, comp_rel
        assert "Interactive {" in comp_src, comp_rel
    bar = (ROOT / "modules/bar/Bar.qml").read_text()
    for needle in (
        'id === "modeIndicator"',
        'id === "resources"',
        'id === "battery"',
        'id === "kbLayout"',
        'root.togglePopout("resources", resourcesLoader.item, how)',
        'root.togglePopout("battery", batteryLoader.item, how)',
        'root.togglePopout("kblayout", kbLayoutLoader.item, how)',
        'root.togglePopout("mode", modeLoader.item, how)',
    ):
        assert needle in bar, needle
