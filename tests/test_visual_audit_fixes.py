"""Visual & Motion Audit P0/P1/P2 fixes (HorneroOS/shell Wave 9A).

Covers every defect documented in the 2026-12-01 independent visual audit:
1. StyledSlider default implicitHeight/implicitWidth & AudioPane EQ/Balance sliders
2. Network popout qualified Shape center coordinates & rescanning label + spinner
3. DisplaysPane & displays_helpers.js HiDPI logical monitor math (no overlap)
4. Bluetooth popout widened hero width + elided name (no right-edge clipping)
5. OrbitalClockWeather compact radius/node clearance & WeatherPopout width/city dedup
6. Dashboard Content.qml CurveRenderer ghost leak fix on inactive neighbor tabs
7. Performance.qml vertical StyledFlickable scroll, Readout detail split, 7d labels
8. LiquidGauge WCAG AA contrast plate, software fallback & Audio.qml single readout
9. CarouselCard shader fallback/28x28 badges/resolution, FloatingToolbar, HourlyChart
10. ToggleButton/TextButton disabled contrast, Calendar dot spacing, ExploreView header
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _rel_luminance(hex_color: str) -> float:
    h = hex_color.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

    def lin(c: float) -> float:
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)


def _contrast_ratio(fg: str, bg: str) -> float:
    l1 = _rel_luminance(fg)
    l2 = _rel_luminance(bg)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


# ── 1. StyledSlider & AudioPane ───────────────────────────────────────────────

def test_styled_slider_has_nonzero_defaults_and_audiopane_sets_height():
    slider = _read("components/controls/StyledSlider.qml")
    assert "implicitWidth: 160" in slider
    assert "implicitHeight: Appearance.padding.normal * 3" in slider

    audio_pane = _read("modules/controlcenter/audio/AudioPane.qml")
    eq_block = audio_pane.split("root.eqFrequencies[bandRow.index]", 1)[1].split("onMoved: root.setEqBand", 1)[0]
    assert "implicitHeight: Appearance.padding.normal * 3" in eq_block
    bal_block = audio_pane.split('accessibleName: qsTr("Stereo balance")', 1)[0].rsplit("StyledSlider {", 1)[1]
    assert "implicitHeight: Appearance.padding.normal * 3" in bal_block


# ── 2. Network Popout ─────────────────────────────────────────────────────────

def test_network_popout_qualifies_signal_shape_center_and_rescan_label():
    net = _read("modules/bar/popouts/Network.qml")
    assert "implicitWidth: Math.max(296, Config.bar.sizes.networkWidth)" in net
    assert re.search(r"\n    width:\s*Config\.bar\.sizes\.networkWidth", net) is None

    shape_block = net.split("id: signalShape", 1)[1].split("PathAngleArc {", 1)[1].split("}", 1)[0]
    assert "centerX: signalShape.width / 2" in shape_block
    assert "centerY: signalShape.height / 2" in shape_block

    rescan_block = net.split("id: rescanBtn", 1)[1].split("FocusRing {", 1)[0]
    assert "opacity: Network.scanning ? 0 : 1" not in rescan_block
    assert 'qsTr("Scanning networks…")' in rescan_block
    assert 'qsTr("Rescan networks")' in rescan_block
    assert "implicitSize: 14" in rescan_block
    assert "scanIcon.rotation = 0" not in net


# ── 3. DisplaysPane HiDPI Logical Dimensions ─────────────────────────────────

def test_displays_helpers_logical_dimensions_prevent_hidpi_overlap():
    node = shutil.which("node")
    if not node:
        pytest.skip("node required")
    helpers = _read("modules/controlcenter/displays/displays_helpers.js").replace(".pragma library", "", 1)
    driver = """
const d1 = logicalDimensions(3840, 2160, 1.5, 0);
const d1Rot = logicalDimensions(3840, 2160, 1.5, 1);
const d2 = logicalDimensions(2560, 1440, 1.0, 0);
const d2Rot = logicalDimensions(2560, 1440, 1.0, 3);
const arrange = buildNiriArrangeCommands([
  { name: "eDP-1", width: 3840, height: 2160, scale: 1.5, transform: 0 },
  { name: "HDMI-A-1", width: 2560, height: 1440, scale: 1.0, transform: 0 }
], "extend-right");
const arrangeFrac = buildNiriArrangeCommands([
  { name: "eDP-1", width: 1920, height: 1080, scale: 1.75, transform: 0 },
  { name: "HDMI-A-1", width: 2560, height: 1440, scale: 1.0, transform: 0 }
], "extend-below");
console.log(JSON.stringify({ d1, d1Rot, d2, d2Rot, arrange, arrangeFrac }));
"""
    res = subprocess.run([node, "-e", helpers + "\n" + driver], capture_output=True, text=True, check=True, timeout=15)
    out = json.loads(res.stdout)
    assert out["d1"] == {"width": 2560, "height": 1440}
    assert out["d1Rot"] == {"width": 1440, "height": 2560}
    assert out["d2"] == {"width": 2560, "height": 1440}
    assert out["d2Rot"] == {"width": 1440, "height": 2560}
    # Second monitor placed at x=2560 (logical width of eDP-1 @ 1.5x), not 3840.
    assert "niri msg output 'HDMI-A-1' position set 2560 0" in out["arrange"]["commands"]
    # Fractional scale 1080 / 1.75 = 617.14 -> Niri rounds up to 618 (no 1px overlap).
    assert "niri msg output 'HDMI-A-1' position set 0 618" in out["arrangeFrac"]["commands"]


def test_displays_pane_uses_logical_dimensions_in_map_and_snap():
    dp = _read("modules/controlcenter/displays/DisplaysPane.qml")
    assert '"logicalWidth": logical.width' in dp
    assert '"logicalHeight": logical.height' in dp
    assert "const hasHmDims = !!(hm && Number(hm.width) > 0 && Number(hm.height) > 0);" in dp
    assert "o.x + (o.logicalWidth ?? o.width)" in dp
    assert "o.y + (o.logicalHeight ?? o.height)" in dp
    assert "tile.logicalW * map.k - 2" in dp
    assert "tile.logicalH * map.k - 2" in dp
    assert "const oW = o.logicalWidth ?? o.width;" in dp


# ── 4. Bluetooth Popout ───────────────────────────────────────────────────────

def test_bluetooth_popout_hero_card_never_clips():
    bt = _read("modules/bar/popouts/Bluetooth.qml")
    assert "implicitWidth: Math.max(352, Config.bar.sizes.networkWidth)" in bt
    hero = bt.split("id: radarHeaderRow", 1)[1].split("id: quickDiscBtn", 1)[0]
    assert hero.count("Layout.minimumWidth: 0") >= 3
    assert "elide: Text.ElideRight" in hero


# ── 5. OrbitalClockWeather & WeatherPopout ────────────────────────────────────

def test_orbital_clock_weather_compact_clearance_and_no_duplicate_city():
    ocw = _read("components/widgets/OrbitalClockWeather.qml")
    assert "property bool showCityHeader: true" in ocw
    assert "readonly property real ringDiameter: root.compact ? 228 : 268" in ocw
    assert "readonly property real orbitRadius: root.compact ? 96 : 102" in ocw
    assert "width: root.compact ? 34 : 42" in ocw
    assert "height: root.compact ? 34 : 42" in ocw
    # Geometry invariant: 12 nodes of 34px at R=96 have 49.7px pitch (>34px) and 158px inner clear height.
    pitch = 2 * 96 * math.sin(math.radians(15))
    assert pitch > 34 + 10
    assert 2 * (96 - 17) >= 158

    wp = _read("modules/bar/popouts/WeatherPopout.qml")
    assert "implicitWidth: 360" in wp
    assert "showCityHeader: false" in wp

    dw = _read("modules/dashboard/Weather.qml")
    assert "showCityHeader: false" in dw
    assert "Layout.preferredWidth: 356" in dw


# ── 6. Dashboard Content.qml CurveRenderer Leak Fix ───────────────────────────

def test_dashboard_content_hides_settled_neighbor_items_and_clips_slides():
    content = _read("modules/dashboard/Content.qml")
    assert "readonly property bool sliding:" in content
    assert "layer.enabled: view.sliding" in content
    assert "readonly property bool isCurrent: pane.index === view.currentIndex" in content
    assert "readonly property bool isCurrent: extPane.tabIndex === view.currentIndex" in content
    assert 'property: "visible"' in content
    assert "value: pane.isCurrent || view.sliding" in content
    assert "value: extPane.isCurrent || view.sliding" in content
    assert "maxHeight: root.paneAvailableHeight" in content


# ── 7. Performance.qml, Readout.qml, AnimatedBarChart.qml ─────────────────────

def test_performance_scroll_readout_split_and_7d_labels():
    perf = _read("modules/dashboard/Performance.qml")
    assert "import qs.components.containers" in perf
    assert "StyledFlickable {" in perf
    assert "StyledScrollBar.vertical: StyledScrollBar {" in perf
    assert "property real maxHeight:" in perf
    assert "Math.min(mainCol.implicitHeight, root.maxHeight)" in perf
    assert "shortLabel: weekday" in perf
    assert "showLabels: true" in perf

    readout = _read("modules/instruments/Readout.qml")
    assert 'property string detail: ""' in readout
    assert readout.count("elide: Text.ElideRight") >= 2

    # Temp & VRAM no longer concatenated on one overflowing unit string.
    assert "detail: SystemUsage.gpuTempAvailable && SystemUsage.vramAvailable ? root.fmtKib(SystemUsage.vramUsed) : \"\"" in perf

    focus = _read("services/FocusMode.qml")
    assert "_isVerticalScrollContainer(" in focus
    assert "ensureVisible(" in focus

    chart = _read("components/widgets/AnimatedBarChart.qml")
    assert "property bool showLabels: false" in chart
    assert "root.showLabels && root.hasData" in chart


# ── 8. LiquidGauge & Audio.qml ────────────────────────────────────────────────

def test_liquid_gauge_contrast_plate_software_fallback_and_single_readout():
    liquid = _read("components/widgets/LiquidGauge.qml")
    assert "GraphicsInfo.api !== GraphicsInfo.Software" in liquid
    assert "ShaderEffect.Error" in liquid
    assert "id: softwareFallback" in liquid
    assert "id: readoutPlate" in liquid
    assert "Signal.palette.panel" in liquid and "Signal.palette.ink" in liquid

    audio = _read("modules/bar/popouts/Audio.qml")
    assert "visible: !Audio.muted && root.sliderMode" in audio
    assert "visible: Audio.muted && root.sliderMode" in audio
    assert "color: Signal.palette.alert" in audio and "color: Signal.palette.onAlert" in audio

    # Verify WCAG AA >= 4.5:1 on both built-in dark & light palettes + Alabaster tokens.
    palettes = {
        "night": {"panel": "#1B2430", "ink": "#E6EBF1", "sunken": "#10151C", "inkMuted": "#A9B7C6"},
        "day": {"panel": "#F5F8FC", "ink": "#283344", "sunken": "#E0E6EF", "inkMuted": "#505E70"},
        "alabaster": {"panel": "#F9FAFC", "ink": "#1F2937", "sunken": "#E5E7EB", "inkMuted": "#4B5563"},
    }
    for name, pal in palettes.items():
        assert _contrast_ratio(pal["ink"], pal["panel"]) >= 4.5, f"{name} ink/panel contrast"
        assert _contrast_ratio(pal["inkMuted"], pal["sunken"]) >= 4.5, f"{name} inkMuted/sunken contrast"


# ── 9. CarouselCard, FloatingToolbar & HourlyChart ────────────────────────────

def test_carousel_card_shader_gate_badges_resolution_toolbar_and_hourly_chart():
    card = _read("modules/wallpaper/CarouselCard.qml")
    assert "GraphicsInfo.api !== GraphicsInfo.Software" in card
    assert "active: card.useParallelogramShader && card.canUseShader" in card
    assert "card.useParallelogramShader && card.canUseShader && shaderLoader.status === Loader.Ready && parallelogramFx.status !== ShaderEffect.Error" in card
    assert card.count("width: 28") >= 3
    assert "implicitWidth: 28" in card
    assert "implicitHeight: 28" in card
    assert "id: resolutionText" in card

    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    assert "id: discoverSourceBtn" in bar
    assert "Math.max(discoverSourceBtn.implicitHeight, discoverLicenseText.implicitHeight)" in bar

    chart = _read("modules/dashboard/weather/HourlyChart.qml")
    assert "visibleCols:" in chart
    assert "T.ScrollBar.horizontal" in chart
    assert "radius: Appearance.rounding.small" in chart
    assert "flick.contentWidth > flick.width && !flick.atXEnd" in chart
    assert "flick.contentWidth > flick.width && !flick.atXBeginning" in chart


# ── 10. P2 Polish: Buttons, Calendar, ExploreView ─────────────────────────────

def test_p2_buttons_calendar_and_explore_view_polish():
    for rel in ("components/controls/ToggleButton.qml", "components/controls/TextButton.qml"):
        src = _read(rel)
        assert "opacity: root.disabled ? 0.5 : 1" not in src
        assert "Signal.palette.sunken" in src
        assert "Signal.palette.inkMuted" in src

    cal = _read("modules/dashboard/dash/Calendar.qml")
    assert "implicitHeight: 30" in cal
    assert "day.dayEvents.length > 0 ? -4 : 0" in cal

    explore = _read("modules/welcome/views/ExploreView.qml")
    header_block = explore.split('qsTr("EXPLORE HORNERO")', 1)[1].split('qsTr("Full Shortcuts Sheet")', 1)[1][:180]
    assert "EXPLORE HORNERO" in explore
    hdr_section = explore.split("Header + Search + Shortcuts quick button", 1)[1].split("Unfinished First Flight banner", 1)[0]
    assert hdr_section.count("Layout.fillWidth: true") >= 4
    assert "Qt.AlignRight | Qt.AlignVCenter" in hdr_section


# ── 11. Offscreen Quickshell Scene Smoke Check ────────────────────────────────

@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_offscreen_quickshell_visual_fixes_smoke(tmp_path: Path):
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.components.controls
import qs.components.widgets
import qs.modules.dashboard as DashMod
import qs.modules.dashboard.weather as WeatherMod

ShellRoot {
    Window {
        width: 1000
        height: 840
        visible: true

        StyledSlider { id: sl; accessibleName: "Test slider"; value: 0.5 }
        LiquidGauge { id: lg; value: 0.64; muted: false }
        OrbitalClockWeather { id: ocw; compact: true; showCityHeader: false }
        ToggleButton { id: tb; toggled: true; disabled: true; label: "Flat" }
        TextButton { id: tx; checked: true; toggle: true; disabled: true; text: "Saved" }
        DashMod.Performance { id: perf; maxHeight: 620 }
        WeatherMod.HourlyChart {
            id: hc
            width: 920
            entries: Array.from({ length: 24 }, (_, i) => ({ hour: i, tempC: 20 + (i % 5), tempF: 68, icon: "sun" }))
        }
    }

    Timer {
        interval: 400
        running: true
        onTriggered: {
            const ok = sl.implicitHeight === 24
                && sl.implicitWidth === 160
                && !lg.useShader
                && ocw.orbitRadius === 96
                && ocw.ringDiameter === 228
                && !ocw.showCityHeader
                && perf.implicitHeight <= 620
                && hc.visibleCols === 15
                && Math.abs(hc.colW * hc.visibleCols - 920) < 20;
            console.info("VISUALOK=" + ok + " slH=" + sl.implicitHeight + " lgShader=" + lg.useShader + " perfH=" + perf.implicitHeight + " cols=" + hc.visibleCols);
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QT_QUICK_BACKEND": "software",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-2000:]}"
    assert "VISUALOK=true" in log, f"Visual smoke assertions failed:\n{log[-2000:]}"
    assert "Binding loop" not in log, f"Binding loop detected:\n{log[-2000:]}"
