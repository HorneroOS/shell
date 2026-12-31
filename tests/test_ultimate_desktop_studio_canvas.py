"""Wave 3 — Pro-Grade Desktop Studio Canvas & Built-In Clock/Visualiser Inspector Parity tests.

Covers:
- Pure Node unit tests for modules/plugins/canvasguides.js:
  - Configurable gridSize (4, 8, 12, 16, 24)
  - Independent guidesEnabled vs gridEnabled
  - Alt-key bypassSnap disabling both grid and guides
  - safeMargin magnetic guides
  - alignRects (6 edges), distributeRects (H/V), matchSize (W/H), packRects (size-preserving)
- PluginsConfig qmltestrunner tests for grid/guides/margin/presets and rich per-widget styles
- Config serializer & factory default parity for Wave 3 PluginsConfig & BackgroundConfig fields
- C++ SpectrumMeter barRounding static + offscreen Qt Quick render probe
- Offscreen Quickshell test instantiating PluginDesktopWidgets, DesktopWidgetFrame,
  DesktopStudioHud, AddWidgetDrawer, DesktopWidgetInspector, DesktopClock,
  DesktopClockInspector, Visualiser, and VisualiserInspector — exercising 30-step
  Undo/Redo, size-preserving autoArrange, multi-select align/distribute/match-size,
  layout presets, rich per-widget styles + WCAG contrast floor badge, and category
  filtering with zero Binding loop / ReferenceError / TypeError.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
from pathlib import Path

import pytest

from tests.pluginkit_harness import qmltestrunner

ROOT = Path(__file__).resolve().parent.parent
GUIDES_JS = ROOT / "modules" / "plugins" / "canvasguides.js"
SPECTRUM_HPP = (ROOT / "plugin" / "src" / "Hornero" / "Internal" / "spectrummeter.hpp").read_text(encoding="utf-8")
SPECTRUM_CPP = (ROOT / "plugin" / "src" / "Hornero" / "Internal" / "spectrummeter.cpp").read_text(encoding="utf-8")
FACTORY = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))

QS = shutil.which("qs") or shutil.which("quickshell")


def run_guides(expr: str):
    node = shutil.which("node")
    assert node, "node is required to execute modules/plugins/canvasguides.js"
    src = GUIDES_JS.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# --- canvasguides.js Wave 3 Node tests --------------------------------------

def test_configurable_grid_sizes():
    out = run_guides("""
        return {
            g4: snapValue(11, true, 4),
            g8: snapValue(11, true, 8),
            g12: snapValue(19, true, 12),
            g16: snapValue(25, true, 16),
            g24: snapValue(37, true, 24),
        };
    """)
    assert out == {"g4": 12, "g8": 8, "g12": 24, "g16": 32, "g24": 48}


def test_guides_enabled_is_independent_of_grid_enabled_and_bypass_snap():
    out = run_guides("""
        const area = {width: 1000, height: 800};
        const peers = [{id: "p1", x: 100, y: 120, width: 200, height: 150}];
        return {
            // Near peer left edge (100), grid off, guides OFF -> stays raw 105, no guides
            bothOff: computeDragGuides({x: 105, y: 403, width: 180, height: 120}, peers, area,
                {gridEnabled: false, guidesEnabled: false, gridSize: 16, threshold: 8}),
            // Grid ON (16px), guides OFF -> snaps to 16px grid (112, 400), no guides
            gridOnly: computeDragGuides({x: 105, y: 403, width: 180, height: 120}, peers, area,
                {gridEnabled: true, guidesEnabled: false, gridSize: 16, threshold: 8}),
            // Grid OFF, guides ON -> snaps to peer edge x=100, emits guide
            guidesOnly: computeDragGuides({x: 105, y: 403, width: 180, height: 120}, peers, area,
                {gridEnabled: false, guidesEnabled: true, gridSize: 16, threshold: 8}),
            // Both ON + bypassSnap (Alt) -> raw 105, 403, no guides
            bypassDrag: computeDragGuides({x: 105, y: 403, width: 180, height: 120}, peers, area,
                {gridEnabled: true, guidesEnabled: true, gridSize: 16, threshold: 8, bypassSnap: true}),
            // Resize with bypassSnap -> raw exact pixel delta, no guides
            bypassResize: computeResizeGuides({x: 300, y: 200, width: 200, height: 150}, {right: true, bottom: true},
                97, 53, 160, 96, peers, area, {gridEnabled: true, guidesEnabled: true, gridSize: 16, threshold: 8, bypassSnap: true}),
            // safeMargin magnetic snap
            safeMargin: computeDragGuides({x: 20, y: 22, width: 200, height: 120}, [], area,
                {gridEnabled: false, guidesEnabled: true, safeMargin: 24, threshold: 8}),
        };
    """)
    assert out["bothOff"]["x"] == 105 and out["bothOff"]["y"] == 403 and out["bothOff"]["guides"] == []
    assert out["gridOnly"]["x"] == 112 and out["gridOnly"]["y"] == 400 and out["gridOnly"]["guides"] == []
    assert out["guidesOnly"]["x"] == 100 and out["guidesOnly"]["snappedX"] is True and len(out["guidesOnly"]["guides"]) == 1
    assert out["bypassDrag"]["x"] == 105 and out["bypassDrag"]["y"] == 403 and out["bypassDrag"]["guides"] == []
    assert out["bypassResize"]["width"] == 297 and out["bypassResize"]["height"] == 203 and out["bypassResize"]["guides"] == []
    assert out["safeMargin"]["x"] == 24 and out["safeMargin"]["y"] == 24
    assert any(g["kind"] == "margin" and g["pos"] == 24 for g in out["safeMargin"]["guides"])


def test_align_distribute_match_size_and_pack_rects():
    out = run_guides("""
        const rects = [
            {id: "a", x: 100, y: 50, width: 200, height: 100},
            {id: "b", x: 420, y: 210, width: 160, height: 140},
            {id: "c", x: 700, y: 400, width: 240, height: 120},
        ];
        return {
            left: alignRects(rects, "left"),
            right: alignRects(rects, "right"),
            hcenter: alignRects(rects, "hcenter"),
            top: alignRects(rects, "top"),
            bottom: alignRects(rects, "bottom"),
            vcenter: alignRects(rects, "vcenter"),
            distH: distributeRects(rects, "horizontal"),
            distV: distributeRects(rects, "vertical"),
            matchW: matchSize(rects, "width"),
            matchH: matchSize(rects, "height"),
            packed: packRects(
                [
                    {id: "w1", x: 40, y: 40, width: 340, height: 220},
                    {id: "w2", x: 50, y: 50, width: 280, height: 190},
                    {id: "w3", x: 60, y: 60, width: 410, height: 250},
                ],
                {width: 1400, height: 900},
                [{x: 0, y: 0, width: 360, height: 240}],
                16,
                16,
                8
            ),
        };
    """)
    assert [r["x"] for r in out["left"]] == [100, 100, 100]
    assert [r["x"] + r["width"] for r in out["right"]] == [940, 940, 940]
    assert [r["x"] + r["width"] / 2 for r in out["hcenter"]] == [520, 520, 520]
    assert [r["y"] for r in out["top"]] == [50, 50, 50]
    assert [r["y"] + r["height"] for r in out["bottom"]] == [520, 520, 520]
    assert [r["y"] + r["height"] / 2 for r in out["vcenter"]] == [285, 285, 285]

    # Horizontal distribution: a starts at 100 (w=200 -> 300), c ends at 940 (w=240 -> starts 700).
    # Total width = 600, span = 840 -> gap = 120 -> b.x = 300 + 120 = 420.
    dh = out["distH"]
    assert dh[0]["x"] == 100 and dh[2]["x"] == 700
    gap1 = dh[1]["x"] - (dh[0]["x"] + dh[0]["width"])
    gap2 = dh[2]["x"] - (dh[1]["x"] + dh[1]["width"])
    assert abs(gap1 - gap2) <= 1

    dv = out["distV"]
    assert dv[0]["y"] == 50 and dv[2]["y"] == 400
    vgap1 = dv[1]["y"] - (dv[0]["y"] + dv[0]["height"])
    vgap2 = dv[2]["y"] - (dv[1]["y"] + dv[1]["height"])
    assert abs(vgap1 - vgap2) <= 1

    assert [r["width"] for r in out["matchW"]] == [240, 240, 240]
    assert [r["height"] for r in out["matchH"]] == [140, 140, 140]

    # packRects preserves exact custom sizes and avoids overlaps + reserved zone.
    packed = out["packed"]
    assert [(r["id"], r["width"], r["height"]) for r in packed] == [
        ("w1", 340, 220),
        ("w2", 280, 190),
        ("w3", 410, 250),
    ]
    reserved = {"x": 0, "y": 0, "width": 360, "height": 240}
    for i, a in enumerate(packed):
        # No overlap with reserved
        assert not (a["x"] < reserved["x"] + reserved["width"] and reserved["x"] < a["x"] + a["width"]
                    and a["y"] < reserved["y"] + reserved["height"] and reserved["y"] < a["y"] + a["height"])
        # No overlap with other widgets
        for b in packed[i + 1:]:
            assert not (a["x"] < b["x"] + b["width"] and b["x"] < a["x"] + a["width"]
                        and a["y"] < b["y"] + b["height"] and b["y"] < a["y"] + a["height"])


# --- PluginsConfig & BackgroundConfig schema tests --------------------------

def test_wave3_factory_defaults_present():
    p = FACTORY["plugins"]
    assert p["desktopGridSize"] == 8
    assert p["desktopShowGrid"] is False
    assert p["desktopGridStyle"] == "dots"
    assert p["desktopSnapGuides"] is True
    assert p["desktopSafeMargin"] == 0
    assert p["desktopLayoutPresets"] == {}

    clk = FACTORY["background"]["desktopClock"]
    assert clk["timeFormat"] == "auto"
    assert clk["showSeconds"] is False
    assert clk["showDate"] is True
    assert clk["layout"] == "horizontal"
    assert clk["align"] == "left"
    assert clk["fontWeight"] == 500
    assert clk["surface"] == "inherit"
    assert clk["cornerRadius"] == -1
    assert clk["customColor"] == ""

    vis = FACTORY["background"]["visualiser"]
    assert vis["bands"] == 0
    assert vis["style"] == "bars"
    assert vis["direction"] == "bottom"
    assert vis["peakHold"] is False
    assert vis["colorRole"] == "phosphor"
    assert vis["customColor"] == ""
    assert vis["opacity"] == 0.6


PLUGINS_CONFIG_WAVE3_TEST = """import QtQuick
import QtTest
import Fake 1.0

TestCase {
  name: "wave3_plugins_config"
  PluginsConfig { id: c }

  function test_grid_guides_margin_and_presets() {
    compare(c.desktopGridSize, 8)
    verify(c.setDesktopGridSize(16))
    compare(c.desktopGridSize, 16)
    verify(!c.setDesktopGridSize(13))
    compare(c.desktopGridSize, 16)

    verify(c.setDesktopShowGrid(true))
    compare(c.desktopShowGrid, true)
    verify(c.setDesktopGridStyle("lines"))
    compare(c.desktopGridStyle, "lines")
    verify(!c.setDesktopGridStyle("hex"))

    verify(c.setDesktopSnapGuides(false))
    compare(c.desktopSnapGuides, false)

    verify(c.setDesktopSafeMargin(24))
    compare(c.desktopSafeMargin, 24)
    verify(c.setDesktopSafeMargin(99))
    compare(c.desktopSafeMargin, 48)

    // Layout presets round-trip + invalid name rejection.
    verify(!c.saveDesktopLayoutPreset("DP-1", "../bad", { widgets: {} }))
    verify(c.saveDesktopLayoutPreset("DP-1", "Studio Desk", {
      widgets: { "demo:one": { fx: 0.25, fy: 0.5, width: 320, height: 200 } },
      styles: { "demo:one": { radius: 12, borderStyle: "accent", showHeader: false, clickThrough: true } },
      enabled: { "demo:one": true },
      clock: { scale: 1.25, showSeconds: true },
      visualiser: { style: "segmented", peakHold: true }
    }))
    compare(c.desktopLayoutPresetNames("DP-1").length, 1)
    var p = c.desktopLayoutPreset("DP-1", "Studio Desk")
    verify(p !== null)
    compare(p.widgets["demo:one"].width, 320)
    compare(p.styles["demo:one"].radius, 12)
    compare(p.styles["demo:one"].showHeader, false)
    compare(p.styles["demo:one"].clickThrough, true)
    compare(p.clock.showSeconds, true)
    compare(p.visualiser.peakHold, true)
    verify(c.deleteDesktopLayoutPreset("DP-1", "Studio Desk"))
    compare(c.desktopLayoutPresetNames("DP-1").length, 0)
  }

  function test_rich_widget_style_schema() {
    var def = c.desktopWidgetStyle("demo:card")
    compare(def.radius, -1)
    compare(def.borderStyle, "default")
    compare(def.shadow, "default")
    compare(def.padding, -1)
    compare(def.tintColor, "")
    compare(def.showHeader, true)
    compare(def.clickThrough, false)

    verify(c.setDesktopWidgetStyle("demo:card", {
      opacity: 0.05,
      radius: 14,
      borderStyle: "hairline",
      shadow: "elevated",
      padding: 20,
      tintColor: "#1E293B",
      showHeader: false,
      clickThrough: true
    }))
    var st = c.desktopWidgetStyle("demo:card")
    compare(st.opacity, 0.05)
    compare(st.radius, 14)
    compare(st.borderStyle, "hairline")
    compare(st.shadow, "elevated")
    compare(st.padding, 20)
    compare(st.tintColor, "#1E293B")
    compare(st.showHeader, false)
    compare(st.clickThrough, true)

    // Clamping and token tintColor.
    verify(c.setDesktopWidgetStyle("demo:card", { radius: 99, padding: 99, tintColor: "phosphor" }))
    var st2 = c.desktopWidgetStyle("demo:card")
    compare(st2.radius, 32)
    compare(st2.padding, 32)
    compare(st2.tintColor, "phosphor")

    // Invalid tint rejected without clobbering existing tint.
    verify(!c.setDesktopWidgetStyle("demo:card", { tintColor: "not-a-color" }))
    compare(c.desktopWidgetStyle("demo:card").tintColor, "phosphor")
  }
}
"""


@pytest.mark.skipif(qmltestrunner() is None, reason="qmltestrunner not installed")
def test_plugins_config_wave3_qml(tmp_path: Path):
    module = tmp_path / "imports" / "Fake"
    module.mkdir(parents=True)
    source = (ROOT / "config/PluginsConfig.qml").read_text(encoding="utf-8")
    source = source.replace("import Quickshell.Io\n", "").replace("JsonObject {", "QtObject {", 1)
    (module / "PluginsConfig.qml").write_text(source, encoding="utf-8")
    (module / "qmldir").write_text("module Fake\nPluginsConfig 1.0 PluginsConfig.qml\n", encoding="utf-8")
    test = tmp_path / "tst_wave3_config.qml"
    test.write_text(PLUGINS_CONFIG_WAVE3_TEST, encoding="utf-8")
    result = subprocess.run(
        [str(qmltestrunner()), "-import", str(tmp_path / "imports"), "-input", str(test), "-o", "-,txt"],
        capture_output=True, text=True, timeout=120,
        env={"QT_QPA_PLATFORM": "offscreen", "PATH": "/usr/bin"},
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout, result.stdout


# --- C++ SpectrumMeter barRounding checks -----------------------------------

def test_spectrum_meter_bar_rounding_contract():
    assert "Q_PROPERTY(qreal barRounding READ barRounding WRITE setBarRounding NOTIFY barRoundingChanged)" in SPECTRUM_HPP
    assert "void SpectrumMeter::setBarRounding(qreal v)" in SPECTRUM_CPP
    assert "writeRoundedRectGeometry" in SPECTRUM_CPP
    assert "QSGGeometry::DrawTriangleFan" in SPECTRUM_CPP


def _plugin_qml():
    path = os.environ.get("HORNERO_PLUGIN_QML")
    if not path:
        cand = ROOT / "build" / "qml"
        if cand.exists():
            path = str(cand)
    if not path:
        return None
    types = Path(path, "Hornero/Internal/hornero-internal.qmltypes")
    so = Path(path, "Hornero/Internal/libhornero-internalplugin.so")
    return path if types.exists() and so.exists() and "barRounding" in types.read_text() else None


@pytest.mark.skipif(
    _plugin_qml() is None or not (shutil.which("qml6") or shutil.which("qml")),
    reason="needs built Hornero.Internal plugin with barRounding and Qt 6 qml runtime",
)
def test_spectrum_meter_bar_rounding_offscreen(tmp_path: Path):
    qml_bin = shutil.which("qml6") or shutil.which("qml")
    probe = tmp_path / "round_probe.qml"
    probe.write_text(
        """import QtQuick
import QtQuick.Window
import Hornero.Internal

Window {
    width: 240
    height: 120
    visible: true
    color: "#000000"

    SpectrumMeter {
        id: meter
        anchors.fill: parent
        animated: false
        bands: 8
        segment: 0
        barRounding: 6
        values: [0.8, 0.6, 0.9, 0.4, 0.7, 0.5, 0.85, 0.3]
    }

    Timer {
        interval: 120
        running: true
        repeat: false
        onTriggered: {
            const initial = meter.barRounding;
            meter.barRounding = -5;
            const clampedLow = meter.barRounding;
            meter.barRounding = 200;
            const clampedHigh = meter.barRounding;
            meter.barRounding = 4;
            console.log("ROUND_PROBE " + JSON.stringify({
                initial: initial,
                clampedLow: clampedLow,
                clampedHigh: clampedHigh,
                finalVal: meter.barRounding,
                paints: meter.paints
            }));
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )
    env = dict(
        os.environ,
        QT_QPA_PLATFORM="offscreen",
        QT_QUICK_BACKEND="software",
        QT_FORCE_STDERR_LOGGING="1",
        QML_IMPORT_PATH=_plugin_qml(),
    )
    proc = subprocess.run([qml_bin, str(probe)], capture_output=True, text=True, env=env, timeout=45)
    m = re.search(r"ROUND_PROBE (\{.*\})", proc.stdout + proc.stderr)
    assert m, proc.stdout + proc.stderr
    data = json.loads(m.group(1))
    assert data["initial"] == 6
    assert data["clampedLow"] == 0
    assert data["clampedHigh"] == 64
    assert data["finalVal"] == 4


# --- Offscreen Quickshell full Wave 3 Canvas + Inspectors test --------------

def _make_fake_root(tmp_path: Path):
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero/plugins", "cache", "home", "rt", "bin"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    return root, xdg


@pytest.mark.skipif(not QS, reason="quickshell not installed")
def test_wave3_studio_canvas_and_inspectors_offscreen(tmp_path: Path):
    root, xdg = _make_fake_root(tmp_path)

    pack_dir = xdg / "data/hornero/plugins/wave3-pack"
    pack_dir.mkdir(parents=True, exist_ok=True)
    for fname, title in (("One.qml", "CPU Monitor"), ("Two.qml", "Media Deck"), ("Three.qml", "Notes Card")):
        (pack_dir / fname).write_text(
            f'import QtQuick\nItem {{ implicitWidth: 200; implicitHeight: 120; property string widgetTitle: "{title}" }}\n',
            encoding="utf-8",
        )
    (pack_dir / "Main.qml").write_text("import QtQuick\nItem {}\n", encoding="utf-8")
    (pack_dir / "README.md").write_text("# wave3\n", encoding="utf-8")
    (pack_dir / "LICENSE").write_text("MIT\n", encoding="utf-8")
    manifest = {
        "schemaVersion": 3,
        "pluginKit": 8,
        "id": "wave3-pack",
        "name": "Wave 3 Pack",
        "version": "1.0.0",
        "author": "Test",
        "license": "MIT",
        "description": "Wave 3 canvas test pack",
        "entrypoint": "Main.qml",
        "placement": "background",
        "files": ["LICENSE", "Main.qml", "One.qml", "README.md", "Three.qml", "Two.qml", "manifest.json"],
        "contributes": {
            "desktopWidgets": [
                {"id": "cpu", "title": "CPU Monitor", "description": "CPU telemetry", "entrypoint": "One.qml",
                 "width": 260, "height": 180, "minWidth": 160, "minHeight": 96, "anchor": "top-left", "defaultEnabled": True},
                {"id": "media", "title": "Media Deck", "description": "Music player", "entrypoint": "Two.qml",
                 "width": 300, "height": 160, "minWidth": 160, "minHeight": 96, "anchor": "top-right", "defaultEnabled": True},
                {"id": "notes", "title": "Notes Card", "description": "Quick notes", "entrypoint": "Three.qml",
                 "width": 240, "height": 200, "minWidth": 160, "minHeight": 96, "anchor": "bottom-left", "defaultEnabled": True},
            ]
        },
        "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
    }
    (pack_dir / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

    shim = xdg / "bin" / "horneroctl"
    payload = {
        "ok": True,
        "data": {
            "plugins": [
                {
                    "id": "wave3-pack",
                    "name": "Wave 3 Pack",
                    "version": "1.0.0",
                    "installed": True,
                    "enabled": True,
                    "trust": "trusted",
                    "authorized": True,
                    "path": str(pack_dir),
                    "placement": "background",
                    "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
                }
            ]
        },
    }
    shim.write_text(f"#!/bin/sh\nprintf '%s\\n' '{json.dumps(payload)}'\n", encoding="utf-8")
    shim.chmod(shim.stat().st_mode | stat.S_IXUSR)

    cfg = json.loads((ROOT / "config/shell.default.json").read_text(encoding="utf-8"))
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.plugins
import qs.modules.background

ShellRoot {
    id: shellRoot

    PluginHost { id: pluginHost }

    Window {
        id: win
        width: 1600
        height: 900
        visible: true

        Item {
            id: fakeWallpaper
            anchors.fill: parent
        }

        DesktopClock {
            id: testClock
            wallpaper: fakeWallpaper
            absX: 40
            absY: 40
        }

        Visualiser {
            id: testVis
            anchors.fill: parent
            screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
            wallpaper: fakeWallpaper
            overlayParent: win.contentItem
        }

        PluginDesktopWidgets {
            id: canvas
            anchors.fill: parent
            screenName: "DP-1"
            reserved: [{ x: 1200, y: 650, width: 320, height: 180 }]
        }

        DesktopClockInspector {
            id: clockInsp
            visible: true
            anchorItem: testClock
            area: win.contentItem
        }

        VisualiserInspector {
            id: visInsp
            visible: true
            anchorItem: testVis
            area: win.contentItem
        }
    }

    function fail(msg) {
        console.error("WAVE3_FAIL: " + msg);
        Qt.exit(1);
    }

    function assertTrue(cond, msg) {
        if (!cond) {
            fail(msg);
            throw new Error(msg);
        }
    }

    function findChild(item, pred) {
        if (!item) return null;
        if (pred(item)) return item;
        if (item.children) {
            for (let i = 0; i < item.children.length; i++) {
                const hit = findChild(item.children[i], pred);
                if (hit) return hit;
            }
        }
        return null;
    }

    function findFrames(item, out) {
        if (!item) return;
        if (item.instanceKey !== undefined && item._nudge !== undefined)
            out.push(item);
        if (item.children) {
            for (let i = 0; i < item.children.length; i++)
                findFrames(item.children[i], out);
        }
    }

    property int tries: 0

    Timer {
        interval: 150
        repeat: true
        running: true
        onTriggered: {
            shellRoot.tries += 1;
            const frames = [];
            shellRoot.findFrames(canvas, frames);
            if (frames.length < 3 && shellRoot.tries < 40)
                return;
            assertTrue(frames.length === 3, "expected 3 widgets, got " + frames.length);

            Plugins.openAddWidgetDrawer();
            assertTrue(Plugins.desktopEditing === true, "edit mode active");
            assertTrue(canvas.drawerOpen === true, "drawer opened");

            // 1. Visual grid & guides toggles
            Config.plugins.setDesktopGridSize(12);
            Config.plugins.setDesktopShowGrid(true);
            Config.plugins.setDesktopGridStyle("lines");
            Config.plugins.setDesktopSnapGuides(false);
            Config.plugins.setDesktopSafeMargin(16);
            assertTrue(Config.plugins.desktopGridSize === 12, "gridSize 12");
            assertTrue(Config.plugins.desktopShowGrid === true, "showGrid true");
            assertTrue(Config.plugins.desktopSnapGuides === false, "snapGuides false");

            // 2. Custom sizes + smart size-preserving autoArrange()
            const f1 = frames.find(f => f.widgetId === "cpu");
            const f2 = frames.find(f => f.widgetId === "media");
            const f3 = frames.find(f => f.widgetId === "notes");
            Config.plugins.setDesktopWidgetGeometry(f1.instanceKey, "DP-1", { fx: 0.1, fy: 0.1, width: 344, height: 212 }, true);
            Config.plugins.setDesktopWidgetGeometry(f2.instanceKey, "DP-1", { fx: 0.1, fy: 0.1, width: 296, height: 184 }, true);
            Config.plugins.setDesktopWidgetGeometry(f3.instanceKey, "DP-1", { fx: 0.1, fy: 0.1, width: 264, height: 224 }, true);
            canvas.autoArrange();
            const g1 = Config.plugins.desktopWidgetGeometry(f1.instanceKey, "DP-1");
            const g2 = Config.plugins.desktopWidgetGeometry(f2.instanceKey, "DP-1");
            const g3 = Config.plugins.desktopWidgetGeometry(f3.instanceKey, "DP-1");
            assertTrue(g1 && g1.width === 344 && g1.height === 212, "autoArrange preserved f1 custom size");
            assertTrue(g2 && g2.width === 296 && g2.height === 184, "autoArrange preserved f2 custom size");
            assertTrue(g3 && g3.width === 264 && g3.height === 224, "autoArrange preserved f3 custom size");

            // 3. Multi-select align, distribute, match-size + Undo/Redo stack
            canvas.toggleSelect(f1.instanceKey);
            canvas.toggleSelect(f2.instanceKey);
            canvas.toggleSelect(f3.instanceKey);
            assertTrue(canvas.selectedIds.length === 3, "3 widgets selected");
            canvas.matchSelectedSize("width");
            assertTrue(Config.plugins.desktopWidgetGeometry(f2.instanceKey, "DP-1").width === 344, "match width applied");
            assertTrue(canvas.canUndo === true, "canUndo after matchSelectedSize");
            canvas.undo();
            assertTrue(Config.plugins.desktopWidgetGeometry(f2.instanceKey, "DP-1").width === 296, "undo restored width");
            assertTrue(canvas.canRedo === true, "canRedo after undo");
            canvas.redo();
            assertTrue(Config.plugins.desktopWidgetGeometry(f2.instanceKey, "DP-1").width === 344, "redo re-applied width");
            canvas.alignSelected("left");
            canvas.distributeSelected("vertical");
            canvas.clearSelection();
            assertTrue(canvas.selectedIds.length === 0, "selection cleared");

            // 4. 30-step undo cap
            for (let i = 0; i < 35; i++)
                canvas.pushUndoSnapshot();
            assertTrue(canvas._undoStack.length === 30, "undo stack bounded at 30: got " + canvas._undoStack.length);

            // 5. Rich per-widget style + WCAG contrast floor + clickThrough + showHeader
            Config.plugins.setDesktopWidgetStyle(f1.instanceKey, {
                surface: "frosted",
                opacity: 0.0,
                radius: 16,
                borderStyle: "accent",
                shadow: "elevated",
                padding: 10,
                tintColor: "signal",
                showHeader: false,
                clickThrough: true
            });
            assertTrue(f1.customRadius === 16, "customRadius applied");
            assertTrue(f1.showHeader === false, "showHeader false");
            assertTrue(f1.clickThrough === true, "clickThrough true");
            assertTrue(f1.wcagClamped === true, "WCAG contrast floor active at 0% frosted opacity");
            f1._inspectorOpen = true;

            // 6. Per-screen layout presets save/apply/delete
            assertTrue(canvas.saveLayoutPreset("Morning Desk"), "saved layout preset");
            assertTrue(canvas.screenPresetNames.includes("Morning Desk"), "preset listed");
            Config.background.desktopClock.showSeconds = true;
            Config.background.desktopClock.layout = "stacked";
            Config.background.visualiser.style = "segmented";
            Config.background.visualiser.peakHold = true;
            assertTrue(canvas.applyLayoutPreset("Morning Desk"), "applied layout preset");
            assertTrue(Config.background.desktopClock.showSeconds === false, "preset restored clock state");
            assertTrue(canvas.deleteLayoutPreset("Morning Desk"), "deleted layout preset");

            // 7. Built-in Clock & Visualiser inspector updates
            Config.background.desktopClock.timeFormat = "24h";
            Config.background.desktopClock.showSeconds = true;
            Config.background.desktopClock.layout = "stacked";
            Config.background.desktopClock.surface = "frosted";
            Config.background.desktopClock.customColor = "#E8A03C";
            assertTrue(testClock.stacked === true, "DesktopClock stacked layout");
            assertTrue(testClock.showSeconds === true, "DesktopClock showSeconds");
            assertTrue(testClock.hasCustomColor === true, "DesktopClock customColor");

            Config.background.visualiser.style = "segmented";
            Config.background.visualiser.direction = "top";
            Config.background.visualiser.peakHold = true;
            Config.background.visualiser.bands = 32;
            assertTrue(testVis.segmentedStyle === true, "Visualiser segmented style");
            assertTrue(testVis.resolvedBands === 32, "Visualiser bands override");

            // 8. AddWidgetDrawer category filter pills
            const drawer = shellRoot.findChild(canvas, c => c.activeCategory !== undefined && c.filteredPlugins !== undefined);
            assertTrue(drawer !== null, "AddWidgetDrawer mounted");
            drawer.activeCategory = "system";
            assertTrue(drawer.filteredPlugins.length === 1 && drawer.filteredPlugins[0].widgetId === "cpu", "system category filter");
            drawer.activeCategory = "media";
            assertTrue(drawer.filteredPlugins.length === 1 && drawer.filteredPlugins[0].widgetId === "media", "media category filter");
            drawer.activeCategory = "builtin";
            assertTrue(drawer.filteredBuiltins.length === 2 && drawer.filteredPlugins.length === 0, "builtin category filter");

            Plugins.setDesktopEditing(false);
            console.log("WAVE3_CANVAS_OFFSCREEN_OK");
            Qt.exit(0);
        }
    }
}
""",
        encoding="utf-8",
    )

    plugin_qml = _plugin_qml() or ""
    env = {
        "PATH": f"{xdg / 'bin'}:{os.environ['PATH']}",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), plugin_qml])),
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
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-3000:]}"
    assert "WAVE3_CANVAS_OFFSCREEN_OK" in log, log[-3000:]
    assert "Binding loop" not in log, log[-3000:]
    assert "TypeError:" not in log, log[-3000:]
    assert "ReferenceError:" not in log, log[-3000:]
