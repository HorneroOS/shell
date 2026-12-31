"""Wave 2A: Customizable Dashboard tiles & tabs, live Utilities card/toggle
editor, Bar drag-reorder / per-screen overrides / hideMiddleOnDesktop, and
interactive Layout Screen Placement Map.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
FACTORY = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
QS = shutil.which("qs")
NODE = shutil.which("node")


def _run_js(js_path: Path, expr: str):
    assert NODE, "node is required to test JS helper modules"
    src = js_path.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [NODE, "-e", src + f"\nconsole.log(JSON.stringify({expr}));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# ── 1. Config defaults & serialization ────────────────────────────────────────


def test_dashboard_config_defaults_and_serialization():
    dash_cfg = (ROOT / "config" / "DashboardConfig.qml").read_text(encoding="utf-8")
    cfg_qml = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")

    expected = {
        "hiddenTiles": [],
        "tileSpans": {},
        "tileOrder": [],
        "tabOrder": [],
        "hiddenTabs": [],
    }
    for key, default in expected.items():
        assert FACTORY["dashboard"][key] == default
        assert f"{key}: dashboard.{key}" in cfg_qml
        assert re.search(rf"property\s+[\w.<>]+\s+{key}:", dash_cfg), key


def test_utilities_config_defaults_and_serialization():
    util_cfg = (ROOT / "config" / "UtilitiesConfig.qml").read_text(encoding="utf-8")
    cfg_qml = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")

    expected = {
        "cardOrder": [],
        "cardDensity": {},
        "hiddenCards": [],
        "toggleSpans": {},
    }
    for key, default in expected.items():
        assert FACTORY["utilities"][key] == default
        assert f"{key}: utilities.{key}" in cfg_qml
        assert re.search(rf"property\s+[\w.<>]+\s+{key}:", util_cfg), key


def test_bar_hide_middle_on_desktop_default_and_serialization():
    bar_cfg = (ROOT / "config" / "BarConfig.qml").read_text(encoding="utf-8")
    cfg_qml = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")

    assert FACTORY["bar"]["hideMiddleOnDesktop"] is False
    assert "property bool hideMiddleOnDesktop: false" in bar_cfg
    assert "hideMiddleOnDesktop: bar.hideMiddleOnDesktop" in cfg_qml


# ── 2. Pure JS helper logic ───────────────────────────────────────────────────


def test_dashboard_customize_js_tiles_and_protected_home_tab():
    js = ROOT / "modules" / "dashboard" / "dashboardcustomize.js"

    # Default tile order and spans
    assert _run_js(js, "resolvedTileIds('console', [], [])") == [
        "clock", "station", "media", "calendar", "resources", "weather"
    ]
    assert _run_js(js, "spanFor('weather', {}, 'console')") == "wide"
    assert _run_js(js, "spanFor('clock', {}, 'console')") == "standard"

    # Hiding, spans, and reordering tiles
    hidden = _run_js(js, "setTileHidden([], 'weather', true)")
    assert hidden == ["weather"]
    assert "weather" not in _run_js(js, f"resolvedTileIds('console', [], {json.dumps(hidden)})")

    spans = _run_js(js, "setTileSpan({}, 'clock', 'wide')")
    assert _run_js(js, f"spanFor('clock', {json.dumps(spans)}, 'console')") == "wide"
    assert _run_js(js, "columnSpanFor('wide')") == 2
    assert _run_js(js, "columnSpanFor('compact')") == 1

    moved = _run_js(js, "moveTile([], 'console', 'weather', -1)")
    assert moved.index("weather") == 4
    dragged = _run_js(js, "moveTileTo([], 'console', 'weather', 'clock')")
    assert dragged[0] == "weather"

    # Tabs: reorder & hide, while NEVER hiding "dash" or "home"
    native = json.dumps([
        {"key": "dash", "label": "Dashboard"},
        {"key": "media", "label": "Media"},
        {"key": "weather", "label": "Weather"},
    ])
    tail = json.dumps([{"key": "extensions", "label": "Extensions"}])
    res = _run_js(js, f"resolvedTabs({native}, [], {tail}, ['weather', 'dash'], ['dash', 'home', 'media'])")
    keys = [t["key"] for t in res]
    assert "dash" in keys and "media" not in keys
    assert keys[0] == "weather" and keys[1] == "dash"
    assert _run_js(js, "setTabHidden([], 'dash', true)") == []
    assert _run_js(js, "setTabHidden([], 'home', true)") == []


def test_utilities_customize_js_cards_density_and_toggle_spans():
    js = ROOT / "modules" / "utilities" / "utilitiescustomize.js"

    assert _run_js(js, "cardsForTab('controls', [], [])") == [
        "idleInhibit", "nightLight", "record", "toggles"
    ]
    moved = _run_js(js, "moveCardInTab([], [], 'controls', 'toggles', -1)")
    assert _run_js(js, f"cardsForTab('controls', {json.dumps(moved)}, [])") == [
        "idleInhibit", "nightLight", "toggles", "record"
    ]

    # Density cycling
    assert _run_js(js, "densityFor('record', {})") == "normal"
    assert _run_js(js, "nextDensity('normal')") == "compact"
    assert _run_js(js, "nextDensity('compact')") == "collapsed"
    assert _run_js(js, "nextDensity('collapsed')") == "normal"

    # Hiding & restoring
    hidden = _run_js(js, "setCardHidden([], 'record', true)")
    assert "record" not in _run_js(js, f"cardsForTab('controls', [], {json.dumps(hidden)})")
    assert _run_js(js, f"hiddenCardIds([], {json.dumps(hidden)})") == ["record"]

    # Toggle column spans (1 or 2)
    spans = _run_js(js, "setToggleSpan({}, 'wifi', 2)")
    assert _run_js(js, f"toggleSpanFor('wifi', {json.dumps(spans)})") == 2
    assert _run_js(js, f"toggleSpanFor('bluetooth', {json.dumps(spans)})") == 1


def test_barorder_js_drag_reorder_and_per_screen_overrides():
    js = ROOT / "modules" / "controlcenter" / "taskbar" / "barorder.js"
    bars = json.dumps([{
        "edge": "left",
        "groups": {
            "start": [{"id": "logo", "enabled": True}, {"id": "workspaces", "enabled": True}],
            "center": [{"id": "activeWindow", "enabled": True}],
            "end": [{"id": "clock", "enabled": True}, {"id": "power", "enabled": True}],
        },
    }])

    # Cross-group drag-reorder
    moved = _run_js(js, f"moveTo({bars}, 0, 'start', 0, 'end', 1)")
    assert [e["id"] for e in moved[0]["groups"]["start"]] == ["workspaces"]
    assert [e["id"] for e in moved[0]["groups"]["end"]] == ["clock", "logo", "power"]

    # Create & remove per-screen overrides
    per = _run_js(js, f"createScreenOverride([], 'DP-1', {bars})")
    assert len(per) == 1 and per[0]["screen"] == "DP-1"
    assert _run_js(js, f"overrideScreens({json.dumps(per)})") == ["DP-1"]
    removed = _run_js(js, f"removeScreenOverride({json.dumps(per)}, 'DP-1')")
    assert removed == []

    # Excluded screens toggle
    excl = _run_js(js, "toggleExcludedScreen([], 'HDMI-A-1', true)")
    assert excl == ["HDMI-A-1"]
    assert _run_js(js, f"isScreenExcluded({json.dumps(excl)}, 'HDMI-A-1')") is True
    assert _run_js(js, f"toggleExcludedScreen({json.dumps(excl)}, 'HDMI-A-1', false)") == []


# ── 3. UI Contracts (Bar, BarOrderEditor, LayoutPane, Dashboard, Utilities) ───


def test_bar_order_editor_per_screen_override_and_drag_reorder_contract():
    editor = (ROOT / "modules" / "controlcenter" / "taskbar" / "BarOrderEditor.qml").read_text(encoding="utf-8")
    # Drag-to-reorder handle + drop target mapping
    assert "grip-vertical" in editor
    assert "updateDropTarget(" in editor
    assert "root.moveTo(" in editor
    assert "MouseArea {" in editor
    # Accessible arrow buttons preserved
    assert 'icon: "arrow-up"' in editor
    assert 'icon: "arrow-down"' in editor
    # Per-screen override + excludedScreens UI for Quickshell.screens
    assert "Quickshell.screens" in editor
    assert "createOverride(" in editor
    assert "removeOverride(" in editor
    assert "toggleExcluded(" in editor
    assert "Config.bar.excludedScreens" in editor


def test_bar_hide_middle_on_desktop_contract():
    bar = (ROOT / "modules" / "bar" / "Bar.qml").read_text(encoding="utf-8")
    taskbar_pane = (ROOT / "modules" / "controlcenter" / "taskbar" / "TaskbarPane.qml").read_text(encoding="utf-8")
    assert "Compositor.activeWorkspaceHasWindows(root.screen)" in bar
    assert "Config.bar.hideMiddleOnDesktop" in bar
    assert "opacity: root.hideMiddle ? 0 : 1" in bar
    assert "Config.bar.hideMiddleOnDesktop" in taskbar_pane


def test_layout_pane_interactive_screen_map_contract():
    pane = (ROOT / "modules" / "controlcenter" / "layout" / "LayoutPane.qml").read_text(encoding="utf-8")
    smap = (ROOT / "modules" / "controlcenter" / "layout" / "ScreenPlacementMap.qml").read_text(encoding="utf-8")
    assert "ScreenPlacementMap {}" in pane
    assert "Config.bar.barsFor(" in smap
    assert "Config.launcher.align = align" in smap
    assert "Config.notifs.align = align" in smap
    assert "Config.osd.align = align" in smap
    assert "Accessible.role: Accessible.Button" in smap
    assert "FocusRing {" in smap


def test_dashboard_and_utilities_customize_contracts():
    dash_content = (ROOT / "modules" / "dashboard" / "Content.qml").read_text(encoding="utf-8")
    dash_home = (ROOT / "modules" / "dashboard" / "Dash.qml").read_text(encoding="utf-8")
    dash_grid = (ROOT / "modules" / "dashboard" / "dash" / "CustomTileGrid.qml").read_text(encoding="utf-8")
    dash_cc = (ROOT / "modules" / "controlcenter" / "dashboard" / "DashboardPane.qml").read_text(encoding="utf-8")
    util_content = (ROOT / "modules" / "utilities" / "Content.qml").read_text(encoding="utf-8")
    util_toggles = (ROOT / "modules" / "utilities" / "cards" / "Toggles.qml").read_text(encoding="utf-8")

    assert 'qsTr("Customize")' in dash_content
    assert "TabCustomizeStrip {" in dash_content
    assert "CustomTileGrid {" in dash_home
    assert 'qsTr("Reset to preset")' in dash_grid
    assert "CustomizationSection {}" in dash_cc

    assert "customizeBtn" in util_content
    assert "cycleDensity(" in util_content
    assert 'qsTr("Reset layout")' in util_content
    assert "ToggleCell {" in util_toggles
    assert 'modelData === 2 ? "2×" : "1×"' in util_toggles


# ── 4. Offscreen Qt6/Quickshell load & interaction test ───────────────────────


def _strip_panel_windows(root: Path) -> None:
    for rel in ("services/Notifs.qml", "services/IdleInhibitor.qml", "services/Experience.qml"):
        p = root / rel
        if not p.exists():
            continue
        t = p.read_text(encoding="utf-8")
        t = re.sub(r"window: PanelWindow \{.*?\n        \}\n", "window: null\n", t, flags=re.S)
        t = t.replace("PanelWindow {", "Item {")
        t = re.sub(r'\n\s*color: "transparent"\n', "\n", t)
        t = re.sub(r"\n\s*mask: Region \{\}\n", "\n", t)
        p.write_text(t, encoding="utf-8")


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_offscreen_quickshell_customizable_surfaces_load_cleanly(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    plugin_candidates = [
        os.environ.get("HORNERO_PLUGIN_QML", ""),
        str(ROOT / "build" / "qml"),
    ]
    plugin_dir = next((p for p in plugin_candidates if p and Path(p.split(":")[0], "Hornero").is_dir()), "")
    if not plugin_dir:
        pytest.skip("NOT RUN: compiled Hornero plugin (build/qml or HORNERO_PLUGIN_QML) required")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services as Services
import qs.modules.dashboard as Dashboard
import qs.modules.utilities as Utilities
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.taskbar as TaskbarCC
import qs.modules.controlcenter.layout as LayoutCC
import qs.modules.controlcenter.dashboard as DashCC

ShellRoot {
    Window {
        id: win
        width: 1280
        height: 900
        visible: true

        Item {
            id: host
            anchors.fill: parent

            property PersistentProperties vis: PersistentProperties {
                property bool dashboard: true
                property bool utilities: true
                property bool sidebar: false
                property bool session: false
            }

            property PersistentProperties dashState: PersistentProperties {
                property int currentTab: 0
                property string currentTabKey: "dash"
                property date currentDate: new Date()
            }

            property PersistentProperties utilProps: PersistentProperties {
                property bool recordingListExpanded: false
                property string recordingConfirmDelete: ""
                property string recordingMode: ""
                property bool pinned: false
                property bool collapsed: false
                property string activeTab: "controls"
                property int caffeineMinutes: 0
                property int caffeineRemaining: 0
                property int timerMinutes: 5
                property int timerRemaining: 300
                property bool timerRunning: false
            }

            Item { id: popoutsMock }

            Dashboard.Content {
                id: dashContent
                visibilities: host.vis
                state: host.dashState
                facePicker: null
            }

            Utilities.Content {
                id: utilContent
                width: 430
                props: host.utilProps
                visibilities: host.vis
                popouts: popoutsMock
            }

            TaskbarCC.BarOrderEditor {
                id: barOrderEditor
                width: 780
            }

            LayoutCC.LayoutPane {
                id: layoutPane
                width: 780
                height: 700
                session: CC.Session {}
            }

            DashCC.DashboardPane {
                id: dashPane
                width: 780
                height: 700
                session: CC.Session {}
            }
        }
    }

    Timer {
        interval: 400
        running: true
        onTriggered: {
            // Exercise live customization bindings
            dashContent.customizing = true;
            Config.dashboard.tileSpans = ({ "clock": "wide" });
            Config.dashboard.hiddenTiles = ["weather"];
            Config.dashboard.hiddenTabs = ["dash", "weather"];

            utilContent.customizing = true;
            utilContent.cycleDensity("nightLight");
            Config.utilities.toggleSpans = ({ "wifi": 2 });

            barOrderEditor.createOverride("HDMI-A-1");
            barOrderEditor.toggleExcluded("HDMI-A-1", true);

            Config.launcher.align = "left";
            Config.notifs.align = "center";
            Config.osd.align = "top";
            Config.bar.hideMiddleOnDesktop = true;

            const dashTabPresent = dashContent.tabItems.some(t => t.key === "dash");
            const weatherHidden = !dashContent.tabItems.some(t => t.key === "weather");

            console.log("WAVE2A_PROBE", JSON.stringify({
                dashW: Math.round(dashContent.implicitWidth),
                dashH: Math.round(dashContent.implicitHeight),
                utilW: Math.round(utilContent.implicitWidth),
                utilH: Math.round(utilContent.implicitHeight),
                barScope: barOrderEditor.scope,
                barScreens: barOrderEditor.screens,
                excludedScreens: Config.bar.excludedScreens,
                hideMiddle: Config.bar.hideMiddleOnDesktop,
                launcherAlign: Config.launcher.align,
                notifsAlign: Config.notifs.align,
                osdAlign: Config.osd.align,
                dashTabPresent: dashTabPresent,
                weatherHidden: weatherHidden,
                nlDensity: Config.utilities.cardDensity["nightLight"],
                wifiSpan: Config.utilities.toggleSpans["wifi"],
                layoutPaneLoaded: layoutPane.width > 0,
                dashPaneLoaded: dashPane.width > 0
            }));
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
    (xdg / "config/hornero/shell.json").write_text(
        (ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"),
        encoding="utf-8",
    )

    env = {
        "PATH": os.environ["PATH"],
        "SHELL": os.environ.get("SHELL", "/bin/sh"),
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), plugin_dir])),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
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
    shutil.rmtree(root, ignore_errors=True)

    # Zero QML errors or binding loops
    bad_lines = [
        ln for ln in log.splitlines()
        if "@services/Time.qml" not in ln and any(err in ln for err in (
            "Binding loop detected",
            "ReferenceError:",
            "TypeError:",
            "is not a type",
            "Cannot assign",
            "Unable to assign",
        ))
    ]
    assert not bad_lines, "QML errors / binding loops detected:\n" + "\n".join(bad_lines)

    lines = [ln for ln in log.splitlines() if "WAVE2A_PROBE " in ln]
    assert lines, f"probe never reported WAVE2A_PROBE:\n{log[-3000:]}"
    probe = json.loads(lines[-1].split("WAVE2A_PROBE ", 1)[1])

    assert probe["dashW"] > 0 and probe["dashH"] > 0
    assert probe["utilW"] > 0 and probe["utilH"] > 0
    assert probe["barScope"] == "HDMI-A-1"
    assert "HDMI-A-1" in probe["barScreens"]
    assert "HDMI-A-1" in probe["excludedScreens"]
    assert probe["hideMiddle"] is True
    assert probe["launcherAlign"] == "left"
    assert probe["notifsAlign"] == "center"
    assert probe["osdAlign"] == "top"
    assert probe["dashTabPresent"] is True
    assert probe["weatherHidden"] is True
    assert probe["nlDensity"] == "compact"
    assert probe["wifiSpan"] == 2
    assert probe["layoutPaneLoaded"] is True
    assert probe["dashPaneLoaded"] is True
