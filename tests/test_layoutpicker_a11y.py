"""LayoutPicker accessibility, focus traversal, contrast and motion contracts."""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "modules" / "layoutpicker" / "Content.qml"
GRID = ROOT / "modules" / "layoutpicker" / "PresetGrid.qml"
WRAPPER = ROOT / "modules" / "layoutpicker" / "Wrapper.qml"


def test_layout_picker_does_not_trap_tab_in_preset_grid():
    grid = GRID.read_text()
    content = CONTENT.read_text()

    tab_block = grid.split("Keys.onTabPressed:", 1)[1].split("Keys.onReturnPressed:", 1)[0]
    assert "if (root.activeFocus)" in tab_block
    assert "FocusMode.handleTab(root, event, false)" in tab_block
    assert "FocusMode.handleTab(root, event, true)" in tab_block
    assert "event.accepted = false" in tab_block
    assert "Keys.onTabPressed: root.focusIndex" not in grid
    assert "Keys.onBacktabPressed: root.focusIndex" not in grid
    assert "Keys.onTabPressed: event => FocusMode.handleTab(root, event, false)" in content
    assert "Keys.onBacktabPressed: event => FocusMode.handleTab(root, event, true)" in content


def test_layout_picker_wrapper_uses_motion_anim_and_retained_fade():
    wrapper = WRAPPER.read_text()
    assert 'kind: "settle"' in wrapper
    assert 'kind: "exit"' in wrapper
    assert "Choreography.fadeIn" in wrapper
    assert "Choreography.fade" in wrapper
    assert "active: root.shouldBeActive || retained" in wrapper
    assert "curves.settle" not in wrapper


def test_layout_picker_active_card_contrast_and_user_preset_fallback():
    grid = GRID.read_text()
    content = CONTENT.read_text()

    assert "color: card.isActive ? Signal.palette.onSignalWell : Signal.palette.ink" in grid
    assert "root.presetGlyphs[card.modelData.name]" in grid
    assert "Signal.layer(Signal.palette.inkMuted" not in content


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_layout_picker_tab_from_host_reaches_close_button_offscreen(tmp_path):
    """Real modules/layoutpicker/Content.qml under qs: when Content.root holds
    activeFocus, FocusMode.step(picker, true) reaches Close first."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text("""import qs.modules.layoutpicker
import qs.services
import Quickshell
import QtQuick

ShellRoot {
    Window {
        id: win
        width: 1100; height: 800; visible: true
        PersistentProperties {
            id: vis
            property bool layoutPicker: true
        }
        Content {
            id: picker
            anchors.centerIn: parent
            visibilities: vis
        }
        function findCloseAccessible(node) {
            if (!node) return null;
            if (node.Accessible && node.Accessible.name === "Close layout picker")
                return node;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findCloseAccessible(kids[i]);
                if (hit) return hit;
            }
            return null;
        }
        function findGrid(node) {
            if (!node) return null;
            if (node.presets !== undefined && node.keyboardNav !== undefined)
                return node;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findGrid(kids[i]);
                if (hit) return hit;
            }
            return null;
        }
        function isWithin(node, ancestor) {
            for (let it = node; it; it = it.parent) {
                if (it === ancestor) return true;
            }
            return false;
        }
        function findFocused(node) {
            if (!node) return null;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findFocused(kids[i]);
                if (hit) return hit;
            }
            return node.activeFocus ? node : null;
        }
        Timer {
            interval: 80
            running: true
            onTriggered: {
                FocusMode.currentRoot = picker;
                picker.forceActiveFocus(Qt.ActiveWindowFocusReason);
                const closeBtn = win.findCloseAccessible(picker);
                const grid = win.findGrid(picker);
                const hostFocusBefore = picker.activeFocus;
                const gridFocusBefore = grid ? grid.activeFocus : true;
                let reachedClose = false;
                let gridFocusedFirst = false;
                let cur = picker;
                for (let i = 0; i < 40 && closeBtn; i++) {
                    FocusMode.step(cur, true);
                    const focusedNow = win.findFocused(picker);
                    if (focusedNow && win.isWithin(focusedNow, closeBtn)) { reachedClose = true; break; }
                    if (grid && focusedNow && win.isWithin(focusedNow, grid)) { gridFocusedFirst = true; break; }
                    if (!focusedNow || focusedNow === cur) break;
                    cur = focusedNow;
                }
                console.log("LP_TAB " + JSON.stringify({
                    closeFound: !!closeBtn,
                    gridFound: !!grid,
                    hostFocusBefore: hostFocusBefore,
                    gridFocusBefore: gridFocusBefore,
                    reachedClose: reachedClose,
                    gridFocusedFirst: gridFocusedFirst
                }));
                Qt.quit();
            }
        }
    }
}
""")
    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config" / "hornero" / "shell.json").write_text((ROOT / "config" / "shell.default.json").read_text())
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
        "GVFS_DISABLE_FUSE": "1",
    }
    try:
        proc = subprocess.run(["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
                              capture_output=True, text=True, timeout=60, env=env, cwd=tmp_path)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "LP_TAB " in ln]
    assert lines, f"layoutpicker tab harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("LP_TAB ", 1)[1])
    assert res == {
        "closeFound": True,
        "gridFound": True,
        "hostFocusBefore": True,
        "gridFocusBefore": False,
        "reachedClose": True,
        "gridFocusedFirst": False,
    }


def test_layout_picker_forward_to_tab_origin_via_qkeyevent(tmp_path):
    """Empirical Qt QKeyEvent regression: with Content.qml's Keys.forwardTo
    and PresetGrid.qml's activeFocus-guarded Tab/Backtab handlers, Tab when
    host holds focus traverses from host (not grid); when grid holds focus,
    Tab traverses from grid."""
    PySide6 = pytest.importorskip("PySide6")
    from PySide6.QtCore import QCoreApplication, QEvent, QUrl, Qt  # noqa: PLC0415
    from PySide6.QtGui import QGuiApplication, QKeyEvent  # noqa: PLC0415
    from PySide6.QtQuick import QQuickView  # noqa: PLC0415

    grid_src = GRID.read_text()
    grid_tab_block = "Keys.onTabPressed:" + grid_src.split("Keys.onTabPressed:", 1)[1].split("Keys.onReturnPressed:", 1)[0]
    grid_tab_block = grid_tab_block.replace("FocusMode.handleTab", "focusMode.handleTab")
    grid_tab_block = grid_tab_block.replace("root.activeFocus", "grid.activeFocus").replace("handleTab(root,", "handleTab(grid,")
    content_src = CONTENT.read_text()
    host_tab_block = "Keys.onTabPressed:" + content_src.split("Keys.onTabPressed:", 1)[1].split("Component.onCompleted:", 1)[0]
    host_tab_block = host_tab_block.replace("FocusMode.handleTab", "focusMode.handleTab")

    qml_file = tmp_path / "LayoutTabProbe.qml"
    qml_file.write_text(f"""import QtQuick

Item {{
    id: root
    width: 400; height: 400
    property string lastOrigin: ""

    QtObject {{
        id: focusMode
        function handleTab(item, event, backtab) {{
            root.lastOrigin = item === root ? "host" : (item === grid ? "grid" : "other");
            event.accepted = true;
        }}
    }}

    focus: true
    activeFocusOnTab: true
    Keys.forwardTo: [grid]
    {host_tab_block}

    Item {{
        id: grid
        focus: true
        {grid_tab_block}
    }}
}}
""")

    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    app = QGuiApplication.instance() or QGuiApplication([])
    view = QQuickView()
    view.setSource(QUrl.fromLocalFile(str(qml_file)))
    assert view.status() == QQuickView.Status.Ready, [e.toString() for e in view.errors()]
    view.show()
    app.processEvents()
    root_obj = view.rootObject()
    assert root_obj is not None

    # Host has activeFocus (grid.activeFocus is false): forwardTo delivers to grid
    # first, which must leave event unaccepted so host handles Tab from host origin.
    root_obj.forceActiveFocus()
    app.processEvents()
    ev_tab = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Tab, Qt.KeyboardModifier.NoModifier)
    QCoreApplication.sendEvent(view, ev_tab)
    assert ev_tab.isAccepted()
    assert root_obj.property("lastOrigin") == "host"

    ev_backtab = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Backtab, Qt.KeyboardModifier.ShiftModifier)
    QCoreApplication.sendEvent(view, ev_backtab)
    assert ev_backtab.isAccepted()
    assert root_obj.property("lastOrigin") == "host"

    # Grid has activeFocus: grid handles Tab/Backtab from grid origin.
    grid_obj = root_obj.childItems()[0]
    grid_obj.forceActiveFocus()
    app.processEvents()
    ev_grid_tab = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Tab, Qt.KeyboardModifier.NoModifier)
    QCoreApplication.sendEvent(view, ev_grid_tab)
    assert ev_grid_tab.isAccepted()
    assert root_obj.property("lastOrigin") == "grid"
    view.close()
