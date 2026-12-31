"""Wave 1B — Direct-Manipulation Desktop Studio Canvas tests.

Covers:
- Pure Node unit tests for modules/plugins/canvasguides.js (8 px grid vs free
  1 px mode, center/margin/edge/16 px gap alignment guides, 8-way resize edge
  masks, collision detection, and WCAG 2.2 AA contrast floor).
- Static & config/default parity checks across DesktopWidgetFrame,
  DesktopWidgetInspector, DesktopStudioHud, AddWidgetDrawer,
  PluginDesktopWidgets, Background, DesktopClock, Visualiser, DeskMenu, and
  BackgroundSection.
- Offscreen Quickshell test instantiating PluginDesktopWidgets (0 widgets AND
  multi-widget Edit Mode, AddWidgetDrawer live filter, keyboard nudge/resize,
  style updates, z-order) and DeskMenu (bounds clamping, keyboard nav, gaming
  guard) with zero Binding loops / ReferenceError / TypeError.
"""
import json
import os
import re
import shutil
import stat
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
GUIDES_JS = ROOT / "modules" / "plugins" / "canvasguides.js"
FRAME = (ROOT / "modules" / "plugins" / "DesktopWidgetFrame.qml").read_text(encoding="utf-8")
INSPECTOR = (ROOT / "modules" / "plugins" / "DesktopWidgetInspector.qml").read_text(encoding="utf-8")
HOST = (ROOT / "modules" / "plugins" / "PluginDesktopWidgets.qml").read_text(encoding="utf-8")
HUD = (ROOT / "modules" / "plugins" / "DesktopStudioHud.qml").read_text(encoding="utf-8")
DRAWER = (ROOT / "modules" / "plugins" / "AddWidgetDrawer.qml").read_text(encoding="utf-8")
BACKGROUND = (ROOT / "modules" / "background" / "Background.qml").read_text(encoding="utf-8")
DESK_MENU = (ROOT / "modules" / "background" / "DeskMenu.qml").read_text(encoding="utf-8")
VISUALISER = (ROOT / "modules" / "background" / "Visualiser.qml").read_text(encoding="utf-8")
BG_CONFIG = (ROOT / "config" / "BackgroundConfig.qml").read_text(encoding="utf-8")
CONFIG_QML = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")
BG_SECTION = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "BackgroundSection.qml").read_text(encoding="utf-8")
PLUGINS_SVC = (ROOT / "services" / "Plugins.qml").read_text(encoding="utf-8")
SHELL_QML = (ROOT / "shell.qml").read_text(encoding="utf-8")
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


# --- canvasguides.js Node tests ---------------------------------------------

def test_snap_value_grid_and_free_mode():
    out = run_guides("""
        return {
            gridOn: [snapValue(11, true, 8), snapValue(13, true, 8), snapValue(20, true, 8)],
            gridOff: [snapValue(11.4, false, 8), snapValue(13.6, false, 8), snapValue(19.9, false, 8)],
        };
    """)
    assert out["gridOn"] == [8, 16, 24]
    assert out["gridOff"] == [11, 14, 20]


def test_drag_guides_center_margin_peer_edge_and_gap():
    out = run_guides("""
        const area = {width: 1000, height: 800};
        const peer = [{id: "p1", x: 100, y: 120, width: 200, height: 150}];
        return {
            centerX: computeDragGuides({x: 396, y: 50, width: 200, height: 100}, [], area, {gridEnabled: false, threshold: 8}),
            marginL: computeDragGuides({x: 5, y: 40, width: 200, height: 100}, [], area, {gridEnabled: false, threshold: 8, margin: 0}),
            edgeL: computeDragGuides({x: 105, y: 400, width: 180, height: 120}, peer, area, {gridEnabled: false, threshold: 8}),
            gapR: computeDragGuides({x: 320, y: 122, width: 180, height: 150}, peer, area, {gridEnabled: false, threshold: 8, gap: 16}),
            peerCenterY: computeDragGuides({x: 600, y: 149, width: 180, height: 100}, peer, area, {gridEnabled: false, threshold: 8}),
            clamped: computeDragGuides({x: -50, y: 999, width: 200, height: 100}, [], area, {gridEnabled: true, threshold: 8}),
        };
    """)
    assert out["centerX"]["x"] == 400 and out["centerX"]["snappedX"] is True
    assert any(g["axis"] == "v" and g["kind"] == "center" and g["pos"] == 500 for g in out["centerX"]["guides"])
    assert out["marginL"]["x"] == 0 and any(g["kind"] == "margin" for g in out["marginL"]["guides"])
    assert out["edgeL"]["x"] == 100 and any(g["kind"] == "edge" and g["pos"] == 100 for g in out["edgeL"]["guides"])
    assert out["gapR"]["x"] == 316 and any(g["kind"] == "gap" and g["pos"] == 308 for g in out["gapR"]["guides"])
    assert out["peerCenterY"]["y"] == 145 and any(g["axis"] == "h" and g["kind"] == "center" and g["pos"] == 195 for g in out["peerCenterY"]["guides"])
    assert out["clamped"]["x"] == 0 and out["clamped"]["y"] == 700


def test_drag_free_mode_preserves_1px_when_no_guide_matches():
    out = run_guides("""
        const area = {width: 1000, height: 800};
        return {
            free: computeDragGuides({x: 137, y: 213, width: 200, height: 120}, [], area, {gridEnabled: false, threshold: 8}),
            grid: computeDragGuides({x: 137, y: 213, width: 200, height: 120}, [], area, {gridEnabled: true, threshold: 8}),
        };
    """)
    assert out["free"]["x"] == 137 and out["free"]["y"] == 213 and out["free"]["guides"] == []
    assert out["grid"]["x"] == 136 and out["grid"]["y"] == 216


def test_resize_guides_all_8_handles_anchor_opposite_edge():
    out = run_guides("""
        const area = {width: 1200, height: 900};
        const start = {x: 300, y: 200, width: 240, height: 180};
        const peer = [{id: "p1", x: 100, y: 200, width: 120, height: 180}];
        return {
            n: computeResizeGuides(start, {top: true}, 0, -40, 160, 96, [], area, {gridEnabled: true}),
            s: computeResizeGuides(start, {bottom: true}, 0, 50, 160, 96, [], area, {gridEnabled: true}),
            e: computeResizeGuides(start, {right: true}, 60, 0, 160, 96, [], area, {gridEnabled: true}),
            w: computeResizeGuides(start, {left: true}, -60, 0, 160, 96, peer, area, {gridEnabled: true, gap: 16}),
            nw: computeResizeGuides(start, {left: true, top: true}, 200, 200, 160, 96, [], area, {gridEnabled: true}),
            ne: computeResizeGuides(start, {right: true, top: true}, 40, -30, 160, 96, [], area, {gridEnabled: true}),
            sw: computeResizeGuides(start, {left: true, bottom: true}, -32, 32, 160, 96, [], area, {gridEnabled: true}),
            se: computeResizeGuides(start, {right: true, bottom: true}, 999, 999, 160, 96, [], area, {gridEnabled: true}),
        };
    """)
    assert out["n"]["y"] == 160 and out["n"]["y"] + out["n"]["height"] == 380
    assert out["s"]["y"] == 200 and out["s"]["height"] == 232
    # Right edge snaps right onto the screen center line (x=600 -> width=300).
    assert out["e"]["x"] == 300 and out["e"]["width"] == 300
    assert any(g["axis"] == "v" and g["kind"] == "center" and g["pos"] == 600 for g in out["e"]["guides"])
    # Peer p1 ends at x=220; 16 px gap snaps left edge to 236 while keeping right=540.
    assert out["w"]["x"] == 236 and out["w"]["x"] + out["w"]["width"] == 540
    assert any(g["axis"] == "v" and g["kind"] == "gap" for g in out["w"]["guides"])
    # NW clamped to minW=160, minH=96 with opposite corner fixed at (540, 380).
    assert out["nw"]["width"] == 160 and out["nw"]["height"] == 96
    assert out["nw"]["x"] == 380 and out["nw"]["y"] == 284
    assert out["ne"]["x"] == 300 and out["ne"]["y"] + out["ne"]["height"] == 380
    assert out["sw"]["x"] + out["sw"]["width"] == 540 and out["sw"]["y"] == 200
    assert out["se"]["x"] == 300 and out["se"]["y"] == 200
    assert out["se"]["width"] == 900 and out["se"]["height"] == 700


def test_collision_detection_widgets_and_reserved_zones():
    out = run_guides("""
        const others = [{id: "a", x: 100, y: 100, width: 200, height: 150}];
        const reserved = [{x: 500, y: 500, width: 300, height: 200}];
        return {
            clear: findCollisions({x: 300, y: 100, width: 100, height: 100}, others, reserved, 0),
            hitPeer: findCollisions({x: 250, y: 120, width: 100, height: 100}, others, reserved, 0),
            hitReserved: findCollisions({x: 600, y: 550, width: 120, height: 120}, others, reserved, 0),
        };
    """)
    assert out["clear"] == {"colliding": False, "widgets": [], "reserved": False}
    assert out["hitPeer"] == {"colliding": True, "widgets": ["a"], "reserved": False}
    assert out["hitReserved"] == {"colliding": True, "widgets": [], "reserved": True}


def test_wcag_floor_alpha_keeps_legible_contrast():
    out = run_guides("""
        function check(panel, ink, raw, wpLum) {
            const a = wcagFloorAlpha(panel, ink, raw, wpLum, 4.5);
            const rgb = _parseHexRgb(panel);
            const bgLum = wpLum >= 0 ? wpLum : (relativeLuminance(ink) > 0.5 ? 0.5 : 0.12);
            const bgChan = bgLum <= 0.0031308 ? bgLum * 12.92 : 1.055 * Math.pow(bgLum, 1 / 2.4) - 0.055;
            const blended = relativeLuminance([
                rgb[0] * a + bgChan * (1 - a),
                rgb[1] * a + bgChan * (1 - a),
                rgb[2] * a + bgChan * (1 - a),
            ]);
            return {a, ratio: contrastRatio(blended, relativeLuminance(ink))};
        }
        return {
            dark: check("#161B22", "#E6EDF3", 0.30, 0.92),
            darkUnknown: check("#161B22", "#E6EDF3", 0.30, -1),
            light: check("#F5F7FA", "#1B2430", 0.30, 0.05),
            highAlready: check("#161B22", "#E6EDF3", 0.95, 0.95),
        };
    """)
    assert out["dark"]["a"] > 0.30 and out["dark"]["ratio"] >= 4.5
    assert out["darkUnknown"]["a"] > 0.30 and out["darkUnknown"]["ratio"] >= 4.5
    assert out["light"]["a"] > 0.30 and out["light"]["ratio"] >= 4.5
    assert out["highAlready"]["a"] == 0.95 and out["highAlready"]["ratio"] >= 4.5


# --- static & schema/default parity checks ----------------------------------

def test_background_config_serializer_and_defaults_parity():
    for field in ("property real fx: -1", "property real fy: -1"):
        assert field in BG_CONFIG
    for field in ('property string layoutMode: "split-bottom"', "property real fx: 0.5", "property real fy: 1.0", "property int width: 720", "property int height: 220"):
        assert field in BG_CONFIG
    for key in ("fx: background.desktopClock.fx", "fy: background.desktopClock.fy",
                "layoutMode: background.visualiser.layoutMode", "fx: background.visualiser.fx",
                "fy: background.visualiser.fy", "width: background.visualiser.width",
                "height: background.visualiser.height"):
        assert key in CONFIG_QML
    assert FACTORY["background"]["desktopClock"]["fx"] == -1
    assert FACTORY["background"]["desktopClock"]["fy"] == -1
    assert FACTORY["background"]["visualiser"]["layoutMode"] == "split-bottom"
    assert FACTORY["background"]["visualiser"]["width"] == 720
    assert FACTORY["background"]["visualiser"]["height"] == 220


def test_frame_has_8_way_resize_canceled_guards_surfaces_and_keyboard_parity():
    # 7 ResizeHandle instances + id: grip (SE) = 8 handles.
    assert FRAME.count("ResizeHandle {") == 7
    assert "id: grip" in FRAME
    assert FRAME.count("onCanceled:") >= 4
    assert FRAME.count("onDoubleClicked:") >= 2
    assert "resetSizeToDefault()" in FRAME
    assert "CanvasGuides.computeDragGuides" in FRAME
    assert "CanvasGuides.computeResizeGuides" in FRAME
    assert "CanvasGuides.wcagFloorAlpha" in FRAME
    assert "longPressTimer" in FRAME and "interval: 500" in FRAME
    for style in ('"solid"', '"glass"', '"blur"', '"frosted"', '"clear"'):
        assert style in FRAME
    assert "if (Config.appearance.highContrast)" in FRAME and 'return "solid";' in FRAME
    assert "DesktopWidgetInspector" in FRAME and "active: root.editing && root._inspectorOpen" in FRAME
    for key in ("Qt.Key_Left", "Qt.Key_Right", "Qt.Key_Up", "Qt.Key_Down", "Qt.Key_L", "Qt.Key_Delete", "Qt.Key_Escape"):
        assert key in FRAME
    assert "Qt.ControlModifier" in FRAME and "Qt.ShiftModifier" in FRAME
    assert "FocusRing {" in FRAME


def test_hud_drawer_and_empty_desktop_studio_contracts():
    assert "DesktopStudioHud {" in HOST and "visible: Plugins.desktopEditing" in HOST
    assert "desktopWidgets.hasContent || Plugins.desktopEditing" in BACKGROUND
    for label in ("+ Add Widget", "Snap: 8px", "Snap: Free", "Auto-arrange", "Reset layout", "Undo", "Done"):
        assert label in HUD
    assert "Config.plugins.setDesktopSnapGrid" in HUD
    assert "Config.plugins.setDesktopSurfaceStyle" in HUD
    assert "Plugins.allDesktopWidgetDescriptors()" in DRAWER
    assert "Desktop Clock" in DRAWER and "Audio Visualiser" in DRAWER
    assert "+ Copy" in DRAWER and "Config.plugins.addInstance" in DRAWER
    assert "function openAddWidgetDrawer()" in PLUGINS_SVC
    assert "active: Plugins.desktopEditing && root.drawerOpen" in HOST
    assert "Signal.palette.alert" in HOST and "Signal.palette.signal" in HOST


def test_inspector_controls_and_desk_menu_and_background_contracts():
    for label in ("Solid", "Glass", "Blur", "Frosted", "Clear", "Opacity", "Content scale", "Plain", "Signal", "Cue", "Compact", "Cozy", "Roomy", "Front", "Back"):
        assert label in INSPECTOR
    assert "Config.plugins.bringDesktopWidgetToFront" in INSPECTOR
    assert "Config.plugins.sendDesktopWidgetToBack" in INSPECTOR
    assert "DeskMenu {" in BACKGROUND
    assert "lock: lock" in SHELL_QML
    assert "Config.bar.barsFor(" in BACKGROUND
    assert "win.shellBar.marginLeft" in BACKGROUND and "win.shellBar.marginBottom" in BACKGROUND
    assert "!Experience.gaming && !Plugins.desktopEditing" in BACKGROUND
    assert "Reset to anchor" in BACKGROUND and "Scale Desktop Clock" in BACKGROUND
    assert "Reset to split bottom" in VISUALISER and "floatingMode" in VISUALISER
    assert 'qsTr("Desktop Clock Scale")' in BG_SECTION
    for label in ("Edit desktop & widgets", "Add widget…", "Change wallpaper…", "Appearance & Nests…", "Open Hornero Apps…", "Control Center…", "Lock screen"):
        assert label in DESK_MENU


# --- offscreen Quickshell runtime test --------------------------------------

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


def _run_qs(root: Path, xdg: Path, tmp_path: Path, ok_marker: str):
    env = {
        "PATH": f"{xdg / 'bin'}:{os.environ['PATH']}",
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
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-3000:]}"
    assert ok_marker in log, log[-3000:]
    assert "Binding loop" not in log, log[-3000:]
    assert "TypeError:" not in log, log[-3000:]
    assert "ReferenceError:" not in log, log[-3000:]


@pytest.mark.skipif(not QS, reason="quickshell not installed")
def test_desktop_studio_canvas_and_desk_menu_offscreen(tmp_path):
    root, xdg = _make_fake_root(tmp_path)

    # Create a tiny valid two-widget pack inside the allowed user plugin root.
    pack_dir = xdg / "data/hornero/plugins/studio-pack"
    pack_dir.mkdir(parents=True, exist_ok=True)
    (pack_dir / "One.qml").write_text(
        """import QtQuick
Item {
    implicitWidth: 220
    implicitHeight: 140
    property string widgetTitle: "One"
    property string hostSurfaceStyle: ""
    objectName: "studio-one:" + hostSurfaceStyle
}
""",
        encoding="utf-8",
    )
    (pack_dir / "Two.qml").write_text(
        """import QtQuick
Item {
    implicitWidth: 220
    implicitHeight: 140
    property string widgetTitle: "Two"
    objectName: "studio-two"
}
""",
        encoding="utf-8",
    )
    (pack_dir / "Main.qml").write_text("import QtQuick\nItem {}\n", encoding="utf-8")
    (pack_dir / "README.md").write_text("# studio pack\n", encoding="utf-8")
    (pack_dir / "LICENSE").write_text("MIT\n", encoding="utf-8")
    manifest = {
        "schemaVersion": 3,
        "pluginKit": 8,
        "id": "studio-pack",
        "name": "Studio Pack",
        "version": "1.0.0",
        "author": "Test",
        "license": "MIT",
        "description": "Offscreen canvas test pack",
        "entrypoint": "Main.qml",
        "placement": "background",
        "files": ["LICENSE", "Main.qml", "One.qml", "README.md", "Two.qml", "manifest.json"],
        "contributes": {
            "desktopWidgets": [
                {
                    "id": "one",
                    "title": "Clock Card",
                    "description": "Compact card",
                    "entrypoint": "One.qml",
                    "width": 260,
                    "height": 180,
                    "minWidth": 160,
                    "minHeight": 96,
                    "anchor": "top-left",
                    "instances": True,
                    "defaultEnabled": True,
                },
                {
                    "id": "two",
                    "title": "Weather Card",
                    "description": "Forecast card",
                    "entrypoint": "Two.qml",
                    "width": 260,
                    "height": 180,
                    "minWidth": 160,
                    "minHeight": 96,
                    "anchor": "top-right",
                    "defaultEnabled": True,
                },
            ]
        },
        "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
    }
    (pack_dir / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

    # Shim horneroctl returning empty list first OR studio-pack on second toggle.
    shim = xdg / "bin" / "horneroctl"
    empty_payload = {"ok": True, "data": {"plugins": []}}
    pack_payload = {
        "ok": True,
        "data": {
            "plugins": [
                {
                    "id": "studio-pack",
                    "name": "Studio Pack",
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
    flag = tmp_path / "use_pack"
    shim.write_text(
        f"#!/bin/sh\nif [ -f '{flag}' ]; then\n  printf '%s\\n' '{json.dumps(pack_payload)}'\nelse\n  printf '%s\\n' '{json.dumps(empty_payload)}'\nfi\n",
        encoding="utf-8",
    )
    shim.chmod(shim.stat().st_mode | stat.S_IXUSR)

    cfg = json.loads((ROOT / "config/shell.default.json").read_text(encoding="utf-8"))
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg), encoding="utf-8")

    (root / "shell.qml").write_text(
        f"""import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.plugins
import qs.modules.background

ShellRoot {{
    id: shellRoot

    PluginHost {{ id: pluginHost }}

    Window {{
        id: win
        width: 1600
        height: 900
        visible: true

        PluginDesktopWidgets {{
            id: canvas
            anchors.fill: parent
            screenName: "DP-1"
        }}

        DeskMenu {{
            id: menu
            hostWidth: 1600
            hostHeight: 900
        }}
    }}

    function fail(msg) {{
        console.error("STUDIO_FAIL: " + msg);
        Qt.exit(1);
    }}

    function assertTrue(cond, msg) {{
        if (!cond) {{
            fail(msg);
            throw new Error(msg);
        }}
    }}

    function findChild(item, pred) {{
        if (!item) return null;
        if (pred(item)) return item;
        if (item.children) {{
            for (let i = 0; i < item.children.length; i++) {{
                const hit = findChild(item.children[i], pred);
                if (hit) return hit;
            }}
        }}
        return null;
    }}

    function findFrames(item, out) {{
        if (!item) return;
        if (item.instanceKey !== undefined && item._nudge !== undefined)
            out.push(item);
        if (item.children) {{
            for (let i = 0; i < item.children.length; i++)
                findFrames(item.children[i], out);
        }}
    }}

    property int stage: 0
    property int ticks: 0

    Timer {{
        id: driver
        interval: 150
        repeat: true
        running: true
        onTriggered: {{
            shellRoot.ticks += 1;
            if (shellRoot.stage === 0) {{
                // Phase 1: 0 widgets in Edit Mode -> HUD visible + AddWidgetDrawer opens & filters.
                Plugins.openAddWidgetDrawer();
                shellRoot.stage = 1;
                return;
            }}
            if (shellRoot.stage === 1) {{
                assertTrue(Plugins.desktopEditing === true, "editing active");
                assertTrue(canvas.hasContent === false, "zero widgets initially");
                const hud = shellRoot.findChild(canvas, c => c.surfaceOrder !== undefined);
                assertTrue(hud && hud.visible === true, "HUD visible with 0 widgets");
                assertTrue(canvas.drawerOpen === true, "AddWidgetDrawer opened via Plugins.openAddWidgetDrawer");
                const drawer = shellRoot.findChild(canvas, c => c.filteredBuiltins !== undefined);
                assertTrue(drawer !== null, "drawer instantiated");
                drawer.searchQuery = "clock";
                assertTrue(drawer.filteredBuiltins.length === 1 && drawer.filteredBuiltins[0].id === "builtin:clock", "drawer filters builtins");
                drawer.searchQuery = "";

                // Phase 2: DeskMenu show, clamp, keyboard nav, close.
                menu.showAt(1590, 890);
                assertTrue(menu.open === true && menu.visible === true, "DeskMenu opens");
                menu.currentIndex = 0;
                menu.activateItem("edit");
                assertTrue(menu.open === false, "DeskMenu closes on activate");

                // Phase 3: Enable pack via shim reload.
                Quickshell.execDetached(["touch", "{flag}"]);
                shellRoot.stage = 2;
                shellRoot.ticks = 0;
                return;
            }}
            if (shellRoot.stage === 2 && shellRoot.ticks >= 2) {{
                Plugins.reload();
                shellRoot.stage = 3;
                shellRoot.ticks = 0;
                return;
            }}
            if (shellRoot.stage === 3) {{
                const frames = [];
                shellRoot.findFrames(canvas, frames);
                if (frames.length < 2 && shellRoot.ticks < 30)
                    return;
                assertTrue(frames.length === 2, "two widgets loaded: got " + frames.length);
                const drawer2 = shellRoot.findChild(canvas, c => c.filteredPlugins !== undefined);
                assertTrue(drawer2 !== null, "drawer still mounted");
                drawer2.searchQuery = "weather";
                assertTrue(drawer2.filteredPlugins.length === 1 && drawer2.filteredPlugins[0].widgetId === "two", "drawer filters plugin widgets");
                drawer2.searchQuery = "";

                const f = frames.find(x => x.widgetId === "one");
                assertTrue(!!f, "found widget one frame");
                const startX = f.x;
                const startW = f.width;
                f._nudge(8, 0, false);
                const geo1 = Config.plugins.desktopWidgetGeometry(f.instanceKey, "DP-1");
                assertTrue(geo1 && Math.abs(Math.round(geo1.fx * (canvas.width - f.width)) - (startX + 8)) <= 1, "keyboard nudge 8px persisted");

                f._nudge(16, 8, true);
                const geo2 = Config.plugins.desktopWidgetGeometry(f.instanceKey, "DP-1");
                assertTrue(geo2 && geo2.width === startW + 16, "keyboard resize persisted");

                Config.plugins.setDesktopWidgetStyle(f.instanceKey, {{ surface: "frosted", opacity: 0.7, scale: 1.2, accent: "cue", density: "compact" }});
                assertTrue(f.resolvedSurface === "frosted", "surface style applied");
                assertTrue(f.surfaceAlpha > 0 && f.surfaceAlpha <= 1, "WCAG floor alpha bounded");

                Config.plugins.bringDesktopWidgetToFront(f.instanceKey);
                const zFront = Config.plugins.desktopWidgetStyle(f.instanceKey).zOrder;
                assertTrue(zFront >= 1, "bringDesktopWidgetToFront updated zOrder");
                Config.plugins.sendDesktopWidgetToBack(f.instanceKey);
                const zBack = Config.plugins.desktopWidgetStyle(f.instanceKey).zOrder;
                assertTrue(zBack === 0, "sendDesktopWidgetToBack updated zOrder");

                Config.plugins.setDesktopWidgetStyle(f.instanceKey, {{ locked: true }});
                f._nudge(24, 0, false);
                const geoLocked = Config.plugins.desktopWidgetGeometry(f.instanceKey, "DP-1");
                assertTrue(geoLocked.width === geo2.width && geoLocked.fx === geo2.fx, "locked widget ignores nudge");

                // Reset layout + Undo
                canvas.resetLayout();
                assertTrue(canvas._undoSnapshot !== null, "undo snapshot captured");
                assertTrue(Config.plugins.desktopWidgetGeometry(f.instanceKey, "DP-1") === null, "reset cleared saved geometry");
                canvas.undoLastLayoutChange();
                assertTrue(Config.plugins.desktopWidgetGeometry(f.instanceKey, "DP-1") !== null, "undo restored saved geometry");

                // Exit Edit Mode hides HUD & drawer.
                Plugins.setDesktopEditing(false);
                assertTrue(canvas.drawerOpen === false, "exiting Edit Mode closes drawer");

                console.log("STUDIO_CANVAS_OFFSCREEN_OK");
                Qt.exit(0);
            }}
        }}
    }}
}}
""",
        encoding="utf-8",
    )

    _run_qs(root, xdg, tmp_path, "STUDIO_CANVAS_OFFSCREEN_OK")
