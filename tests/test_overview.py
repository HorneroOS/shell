"""Visual Window Overview / Exposé tests (HorneroOS/shell#737):
- Pure JS ordering, filtering, responsive grid columns, and keyboard navigation
  in modules/overview/overview.js (Node).
- Compositor-neutral QML, Signal Bezel, IPC, accessibility, and shell.qml
  contracts across OverviewHost.qml, OverviewWindow.qml, and docs/IPC.md.
- Offscreen Quickshell instantiation smoke test (skipped if qs is absent).
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "modules" / "overview" / "overview.js"
HOST_QML = ROOT / "modules" / "overview" / "OverviewHost.qml"
WIN_QML = ROOT / "modules" / "overview" / "OverviewWindow.qml"
NODE = pytest.mark.skipif(shutil.which("node") is None, reason="node not installed")


def _run_js(expr: str):
    src = JS.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [shutil.which("node"), "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


@NODE
def test_filter_and_order_puts_active_workspace_first_and_filters_query():
    out = _run_js("""
        const wins = [
            { id: "0x1", title: "Docs", appClass: "firefox", workspaceId: 2, workspaceName: "2", activated: false, floating: false },
            { id: "0x2", title: "Terminal", appClass: "kitty", workspaceId: 1, workspaceName: "1", activated: false, floating: false },
            { id: "0x3", title: "Editor", appClass: "nvim", workspaceId: 3, workspaceName: "3", activated: true, floating: true },
            { id: 42, title: "Notes", app_id: "obsidian", workspaceId: 3, workspaceName: "3", activated: false, isNiri: true }
        ];
        return {
            ordered: filterAndOrderWindows(wins, 3, ""),
            filtered: filterAndOrderWindows(wins, 3, "kitty"),
            wsFiltered: filterAndOrderWindows(wins, 3, "2")
        };
    """)
    assert [w["id"] for w in out["ordered"]] == ["0x3", 42, "0x2", "0x1"]
    assert out["ordered"][1]["appClass"] == "obsidian"
    assert [w["id"] for w in out["filtered"]] == ["0x2"]
    assert [w["id"] for w in out["wsFiltered"]] == ["0x1"]


@NODE
def test_grid_columns_and_keyboard_navigation():
    out = _run_js("""
        return {
            cols: [0, 1, 2, 4, 5, 9, 10, 14].map(n => gridColumns(n)),
            nav: {
                rightWrap: moveSelection(2, "right", 3, 2),
                leftWrap: moveSelection(0, "left", 3, 2),
                down: moveSelection(0, "down", 5, 3),
                downClamp: moveSelection(3, "down", 5, 3),
                up: moveSelection(4, "up", 5, 3),
                upClamp: moveSelection(1, "up", 5, 3),
                home: moveSelection(4, "home", 5, 3),
                end: moveSelection(1, "end", 5, 3),
                empty: moveSelection(0, "down", 0, 1)
            }
        };
    """)
    assert out["cols"] == [1, 1, 2, 2, 3, 3, 4, 4]
    assert out["nav"] == {
        "rightWrap": 0,
        "leftWrap": 2,
        "down": 3,
        "downClamp": 4,
        "up": 1,
        "upClamp": 1,
        "home": 0,
        "end": 4,
        "empty": 0,
    }


def test_overview_contracts_compositor_neutral_and_wired():
    host = HOST_QML.read_text(encoding="utf-8")
    win = WIN_QML.read_text(encoding="utf-8")
    shell = (ROOT / "shell.qml").read_text(encoding="utf-8")
    ipc = (ROOT / "docs" / "IPC.md").read_text(encoding="utf-8")

    # Wired in shell.qml and documented in docs/IPC.md
    assert 'import "modules/overview"' in shell
    assert shell.count("OverviewHost {}") == 1
    assert 'target: "overview"' in host
    assert "`overview`" in ipc

    # LazyLoader + fullscreen guard + CustomShortcut
    assert "LazyLoader" in host
    assert "Compositor.hasFullscreenOnFocusedOutput()" in host
    assert 'name: "overview"' in host

    # Compositor-neutral: zero direct Hyprland imports or Hypr. calls
    for text in (host, win):
        assert "Quickshell.Hyprland" not in text
        assert "Hypr." not in text

    # Live ScreencopyView with Niri/headless fallback + a11y
    assert "ScreencopyView" in win
    assert 'Compositor.supports("nativeWindowThumbnails")' in win
    assert "Compositor.allWindowSummaries()" in win
    assert "Compositor.focusWindow(" in win
    assert "Compositor.closeWindow(" in win
    assert "Accessible.name" in host and "Accessible.role" in host
    assert "Accessible.name" in win and "Accessible.role" in win


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_overview_window_instantiates_offscreen(tmp_path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "components" / "containers" / "StyledWindow.qml").write_text(
        "import QtQuick\nWindow {\n    required property string name\n    width: 1280\n    height: 800\n    visible: true\n    color: \"transparent\"\n}\n"
    )
    host_p = root / "modules" / "overview" / "OverviewHost.qml"
    ht = host_p.read_text(encoding="utf-8")
    ht = re.sub(r"^\s*WlrLayershell\..*$", "", ht, flags=re.M)
    ht = re.sub(r"^\s*anchors\.(top|bottom|left|right): true$", "", ht, flags=re.M)
    ht = re.sub(r"^\s*screen: .*$", "", ht, flags=re.M)
    host_p.write_text(ht, encoding="utf-8")

    (root / "shell.qml").write_text("""import qs.modules.overview
import Quickshell
import QtQuick

ShellRoot {
    OverviewHost {
        id: host
    }

    property var res: ({})

    function step1() {
        host.show();
        host.hide();
        t1.start();
    }
    Timer { id: t1; interval: 350; onTriggered: {
        res.instant = { open: host.open, retained: host._retained };
        host.show();
        t2.start();
    }}
    Timer { id: t2; interval: 80; onTriggered: {
        host.hide();
        t3.start();
    }}
    Timer { id: t3; interval: 50; onTriggered: {
        host.show();
        t4.start();
    }}
    Timer { id: t4; interval: 200; onTriggered: {
        res.reopen = { open: host.open, retained: host._retained };
        host.hide();
        t5.start();
    }}
    Timer { id: t5; interval: 350; onTriggered: {
        res.final = { open: host.open, retained: host._retained };
        console.log("OVERVIEW_PROBE_OK " + JSON.stringify(res));
        Qt.quit();
    }}
    Component.onCompleted: Qt.callLater(step1)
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
        proc = subprocess.run(
            ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
            capture_output=True, text=True, timeout=60, env=env, cwd=tmp_path,
        )
    finally:
        shutil.rmtree(root, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "OVERVIEW_PROBE_OK " in ln]
    assert lines, f"overview offscreen probe failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("OVERVIEW_PROBE_OK ", 1)[1])
    assert res["instant"] == {"open": False, "retained": False}
    assert res["reopen"] == {"open": True, "retained": True}
    assert res["final"] == {"open": False, "retained": False}
