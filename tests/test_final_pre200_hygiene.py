"""Wave 10C-final pre-2.0.0 live-warning hygiene regression tests:

1. Welcome optional FileViews (Session.qml, ShortcutHints.qml, State.qml)
   set `printErrors: false` so clean XDG profiles emit zero FileView warnings.
2. modules/utilities/Wrapper.qml breaks the `PropertyChanges` implicitHeight <->
   Loader.active/implicitHeight cycle using the `contentHeight` snapshot pattern.
3. Hyprland 0.57+ Lua dispatch translation (`services/hyprdispatch.js` +
   `services/Hypr.qml`) and single-dispatch guard in `WindowFactory.qml` /
   `Compositor.qml` prevent 10x `focuswindow` spam and Lua syntax errors.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ---------- 1. Welcome optional FileViews ----------


@pytest.mark.parametrize(
    "rel,marker",
    [
        ("modules/welcome/Session.qml", "path: root.markerPath"),
        ("modules/welcome/ShortcutHints.qml", "path: root.manifestPath"),
        ("modules/welcome/State.qml", "path: root.stateFilePath"),
        ("modules/welcome/State.qml", "path: root.progressFilePath"),
        ("modules/welcome/PreviewTransaction.qml", "path: root.txFilePath"),
        ("modules/welcome/PreviewTransaction.qml", "path: `${Paths.state}/current-shell-preset`"),
    ],
)
def test_welcome_optional_fileviews_disable_error_printing(rel: str, marker: str):
    src = _read(rel)
    idx = src.index(marker)
    block = src[max(0, idx - 220):idx + len(marker)]
    assert "printErrors: false" in block, f"{rel} ({marker}) missing printErrors: false"


# ---------- 2. Utilities Wrapper implicitHeight binding loop ----------


def test_utilities_wrapper_uses_content_height_snapshot_without_loader_cycle():
    src = _read("modules/utilities/Wrapper.qml")
    assert "property real contentHeight: 0" in src
    assert "onContentHeightChanged:" in src
    assert "root.implicitHeight: root.contentHeight + Appearance.padding.large * 2" in src
    assert "root.implicitHeight: content.implicitHeight" not in src
    assert "Component.onCompleted: root.contentHeight = Qt.binding(() => implicitHeight)" in src


# ---------- 3. Hyprland 0.57 Lua dispatch & WindowFactory single-dispatch guard ----------


def test_hyprdispatch_translates_legacy_requests_for_hyprland_lua():
    node = shutil.which("node")
    assert node, "Node.js is required to test services/hyprdispatch.js"
    js_src = _read("services/hyprdispatch.js")
    # Strip QML `.pragma library` directive for plain Node evaluation.
    js_body = re.sub(r"^\s*\.pragma\s+library\s*\n", "", js_src, count=1)

    script = r"""
const assert = require('node:assert/strict');
const mod = {};
const fn = new Function('exports', process.argv[1] + '\nreturn { luaQuote, toLuaDispatch };');
const { luaQuote, toLuaDispatch } = fn(mod);

assert.equal(
    toLuaDispatch('focuswindow address:0x564560af27e0'),
    'hl.dsp.focus({ window = "address:0x564560af27e0" })'
);
assert.equal(
    toLuaDispatch('closewindow address:0xabc'),
    'hl.dsp.window.close({ window = "address:0xabc" })'
);
assert.equal(
    toLuaDispatch('togglefloating address:0xabc'),
    'hl.dsp.window.float({ action = "toggle", window = "address:0xabc" })'
);
assert.equal(
    toLuaDispatch('pin address:0xabc'),
    'hl.dsp.window.pin({ window = "address:0xabc" })'
);
assert.equal(toLuaDispatch('fullscreen 0'), 'hl.dsp.window.fullscreen()');
assert.equal(toLuaDispatch('fullscreen 1'), 'hl.dsp.window.fullscreen({ mode = "maximized" })');
assert.equal(
    toLuaDispatch('fullscreen 0 unset'),
    'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset" })'
);
assert.equal(
    toLuaDispatch('fullscreen 1 set'),
    'hl.dsp.window.fullscreen({ mode = "maximized", action = "set" })'
);
assert.equal(toLuaDispatch('workspace 3'), 'hl.dsp.focus({ workspace = "3" })');
assert.equal(toLuaDispatch('workspace r+1'), 'hl.dsp.focus({ workspace = "r+1" })');
assert.equal(
    toLuaDispatch('workspace name:work "a":2'),
    'hl.dsp.focus({ workspace = "name:work \\"a\\":2" })'
);
assert.equal(
    toLuaDispatch('togglespecialworkspace magic'),
    'hl.dsp.workspace.toggle_special("magic")'
);
assert.equal(
    toLuaDispatch('movetoworkspace 2,address:0xabc'),
    'hl.dsp.window.move({ workspace = "2", window = "address:0xabc" })'
);
assert.equal(toLuaDispatch('dpms off'), 'hl.dsp.dpms({ action = "off" })');
assert.equal(toLuaDispatch('dpms on'), 'hl.dsp.dpms({ action = "on" })');
assert.equal(
    toLuaDispatch('dpms off DP-1'),
    'hl.dsp.dpms({ action = "off", monitor = "DP-1" })'
);
assert.equal(toLuaDispatch('submap reset'), 'hl.dsp.submap("reset")');
assert.equal(toLuaDispatch('exit'), 'hl.dsp.exit()');
assert.equal(
    toLuaDispatch('hl.dsp.focus({ window = "address:0x1" })'),
    'hl.dsp.focus({ window = "address:0x1" })'
);
"""
    proc = subprocess.run([node, "-e", script, js_body], capture_output=True, text=True, check=False)
    assert proc.returncode == 0, proc.stderr


def test_hypr_service_wires_lua_probe_and_translation():
    hypr = _read("services/Hypr.qml")
    assert 'import "hyprdispatch.js" as HyprDispatch' in hypr
    assert "property bool isLua: false" in hypr
    assert 'command: ["hyprctl", "eval", "return true"]' in hypr
    assert "HyprDispatch.toLuaDispatch(request)" in hypr
    assert "refreshLuaMode()" in hypr


def test_window_factory_does_not_spam_focuswindow_after_dispatch():
    factory = _read("modules/controlcenter/WindowFactory.qml")
    compositor = _read("services/Compositor.qml")
    assert "signal hyprlandFocusDispatched(string appId, string titlePrefix, string address)" in compositor
    assert "root.hyprlandFocusDispatched(appId, titlePrefix, hyprlandAddress(client.address));" in compositor
    assert "property bool _focusDispatchedForPending: false" in factory
    assert "if (!root._focusDispatchedForPending)" in factory
    assert "function onHyprlandFocusDispatched(" in factory


# ---------- 4. Offscreen Quickshell warning-free scene checks ----------


def _run_offscreen_scene(tmp_path: Path, shell_qml: str) -> str:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=90,
        env=env,
        cwd=tmp_path,
    )
    combined = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    assert proc.returncode == 0, f"qs exited with {proc.returncode}:\n{combined[-2500:]}"
    return combined


@requires_qs
def test_welcome_fileviews_emit_no_missing_file_warnings_in_offscreen_qs(tmp_path):
    scene = """import QtQuick
import Quickshell
import qs.modules.welcome as WelcomeModule

ShellRoot {
    Item {
        property bool _s: WelcomeModule.Session.markerKnown
        property bool _h: WelcomeModule.ShortcutHints.ready
        property bool _st: WelcomeModule.State.ready
        property bool _pt: WelcomeModule.PreviewTransaction.ready
    }
    Timer {
        interval: 600
        running: true
        onTriggered: {
            console.info("WELCOME_CLEAN_OK");
            Qt.quit();
        }
    }
}
"""
    log = _run_offscreen_scene(tmp_path / "welcome", scene)
    assert "WELCOME_CLEAN_OK" in log, log[-2000:]
    for rel in ("Session.qml", "ShortcutHints.qml", "State.qml", "PreviewTransaction.qml"):
        assert f"@modules/welcome/{rel}" not in log, f"FileView warning in {rel}:\n{log[-2000:]}"


@requires_qs
def test_utilities_wrapper_lifecycle_has_zero_binding_loops_in_offscreen_qs(tmp_path):
    scene = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.modules.drawers as Drawers

ShellRoot {
    id: shell
    property int step: 0
    property var report: ({})

    PersistentProperties {
        id: vis
        property bool bar: false
        property bool osd: false
        property bool session: false
        property bool launcher: false
        property bool dashboard: false
        property bool utilities: false
        property bool sidebar: false
        property bool layoutPicker: false
        reloadableId: "pre200HygieneUtil"
    }

    Window {
        width: 1280
        height: 800
        visible: true

        Item {
            id: barMock
            anchors.fill: parent
            readonly property var specs: []
            readonly property int marginLeft: 0
            readonly property int marginRight: 0
            readonly property int marginTop: 0
            readonly property int marginBottom: 0
            readonly property var visualRects: []
            property bool isHovered: false
            readonly property bool shouldBeVisible: false
            readonly property Item primary: null
            function containsVisualPoint(x, y) { return false; }
            function checkPopout(x, y) {}
            function closeTray() {}
            function handleWheel(x, y, d) {}
            function barAt(x, y) { return null; }
            function openOn(edge) { return false; }
            function filletOn(edge) { return 0; }
            function filletRule(edge) { return 0; }
        }

        Drawers.Backgrounds {
            panels: panels
            bar: barMock
        }

        Drawers.Panels {
            id: panels
            screen: Quickshell.screens[0]
            visibilities: vis
            bar: barMock
        }

        Drawers.Interactions {
            screen: Quickshell.screens[0]
            popouts: panels.popouts
            visibilities: vis
            panels: panels
            bar: barMock
        }
    }

    Timer {
        interval: 600
        running: true
        repeat: true
        onTriggered: {
            if (shell.step === 0) {
                vis.utilities = true;
            } else if (shell.step === 1) {
                shell.report.openHeight = panels.utilities.height;
                panels.utilities.setActiveTab("tools");
            } else if (shell.step === 2) {
                panels.utilities.setCollapsed(true);
            } else if (shell.step === 3) {
                shell.report.collapsedHeight = panels.utilities.height;
                panels.utilities.setCollapsed(false);
                vis.utilities = false;
            } else if (shell.step === 4) {
                vis.sidebar = true;
            } else if (shell.step === 5) {
                shell.report.sidebarOpenUtilHeight = panels.utilities.height;
                vis.sidebar = false;
            } else {
                console.log("UTIL_HYGIENE " + JSON.stringify(shell.report));
                Qt.quit();
            }
            shell.step += 1;
        }
    }
}
"""
    log = _run_offscreen_scene(tmp_path / "util", scene)
    lines = [ln for ln in log.splitlines() if "UTIL_HYGIENE " in ln]
    assert lines, f"probe did not finish:\n{log[-2500:]}"
    rep = json.loads(lines[-1].split("UTIL_HYGIENE ", 1)[1])
    assert rep["openHeight"] > rep["collapsedHeight"] > 0, rep
    assert rep["sidebarOpenUtilHeight"] > 0, rep
    assert "Binding loop" not in log, f"Binding loop detected:\n{log[-2500:]}"
