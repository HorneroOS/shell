"""Keybinding overlay (COMPETITIVE gap #5): services/keybinds.js runs
under node; the overlay surface, IPC target, settings and Control Center
controls are pinned by source contracts."""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
JS = ROOT / "services" / "keybinds.js"
OVERLAY = ROOT / "modules" / "keybinds" / "KeybindsOverlay.qml"
SHEET = ROOT / "modules" / "keybinds" / "KeybindsSheet.qml"
PANE = ROOT / "modules" / "controlcenter" / "keybinds" / "KeybindsPane.qml"
GLYPHS = ROOT / "assets" / "fonts" / "hornero-glyphs.names"

# Shape of `horneroctl hardware keyboard rebind list --json` data.entries.
ENTRIES = [
    {"combo": "SUPER + Return", "original": "SUPER + Return", "category": "Essential Applications",
     "action": 'hl.dsp.exec_cmd("exo-open --launch TerminalEmulator")', "submap": "", "source": "factory",
     "dispatcher": "exec_cmd", "remapped": False, "mouse": False},
    {"combo": "SUPER + X", "original": "SUPER + slash", "category": "Essential Applications",
     "action": 'hl.dsp.exec_cmd("horneroctl hardware keyboard keys")', "submap": "", "source": "factory",
     "dispatcher": "exec_cmd", "remapped": True, "mouse": False},
    {"combo": "SUPER + K", "original": "SUPER + K", "category": "Focus Movement (Vim-like)",
     "action": 'hl.dsp.focus({ direction = "up" })', "submap": "", "source": "factory",
     "dispatcher": "focus", "remapped": False, "mouse": False},
    {"combo": "SUPER + SHIFT + F", "original": "SUPER + SHIFT + F", "category": "Window Management",
     "action": "function() helpers.smart_float() end", "submap": "", "source": "factory",
     "dispatcher": "lua function", "remapped": False, "mouse": False},
    {"combo": "escape", "original": "escape", "category": "Window Resizing", "action": 'hl.dsp.submap("reset")',
     "submap": "resize", "source": "factory", "dispatcher": "submap", "remapped": False, "mouse": False},
    {"combo": "SUPER + mouse:272", "original": "SUPER + mouse:272", "category": "Mouse Bindings",
     "action": 'hl.dsp.window.drag()', "submap": "", "source": "factory", "dispatcher": "drag",
     "remapped": False, "mouse": True},
    {"combo": "escape", "original": "", "category": "Submap: hornero_capture", "action": "submap",
     "submap": "hornero_capture", "source": "live", "dispatcher": "submap", "remapped": False, "mouse": False},
    {"combo": "SUPER + Tab", "original": "", "category": "Other", "action": "lua function", "submap": "",
     "source": "live", "dispatcher": "lua function", "remapped": False, "mouse": False},
]


def run_js(expr: str):
    node = shutil.which("node")
    assert node, "node is required to execute services/keybinds.js"
    src = JS.read_text().replace(".pragma library", "", 1)
    prelude = "var RAW = " + json.dumps(json.dumps(ENTRIES)) + "; var E = normalise(RAW);\n"
    proc = subprocess.run([node, "-e", src + "\n" + prelude + "console.log(JSON.stringify((() => {" + expr + "})()));"],
                          capture_output=True, text=True, timeout=30)
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


def test_canonical_matches_loader_and_cli():
    assert run_js('return canonical("control + super + t") === canonical("SUPER + CTRL + T");')
    assert run_js('return canonical("SUPER + Return");') == "SUPER + return"
    assert run_js('return canonical("$mainMod + slash") === canonical("SUPER+slash");')


def test_normalise_hides_internal_submaps_and_labels_actions():
    rows = run_js("return E;")
    assert all(r["submap"] != "hornero_capture" for r in rows)
    by = {r["combo"]: r for r in rows if r["submap"] == ""}
    assert by["SUPER + Return"]["label"] == "exo-open --launch TerminalEmulator"
    assert by["SUPER + SHIFT + F"]["label"] == "smart_float"
    assert by["SUPER + K"]["label"].startswith("focus(")
    assert by["SUPER + X"]["remapped"] and by["SUPER + X"]["keys"] == ["SUPER", "X"]


def test_every_category_glyph_exists_in_the_hornero_glyph_font():
    names = {ln.strip() for ln in GLYPHS.read_text().splitlines() if ln and not ln.startswith("#")}
    glyphs = run_js("var out = []; for (var k in CATEGORIES) out.push(CATEGORIES[k].glyph); "
                    "out.push(categoryInfo('Submap: x').glyph, categoryInfo('Unknown').glyph); return out;")
    missing = [g for g in glyphs if g not in names]
    assert not missing, missing


def test_grouping_orders_by_purpose_and_filters():
    groups = run_js("return grouped(E, '', {}).map(g => [g.name, g.glyph, g.rows.length]);")
    names = [g[0] for g in groups]
    assert names[0] == "Essential Applications"
    assert names.index("Focus Movement (Vim-like)") < names.index("Mouse Bindings") < names.index("Other")
    assert ["Essential Applications", "apps", 2] in groups
    no_sub = run_js("return flatten(grouped(E, '', {showSubmaps: false, showMouse: false})).map(r => r.combo);")
    assert "escape" not in no_sub and "SUPER + mouse:272" not in no_sub


def test_search_matches_english_and_spanish():
    assert run_js("return flatten(grouped(E, 'terminal', {})).map(r => r.combo);") == ["SUPER + Return"]
    # Spanish category label ("Mover el foco") and multi-token queries.
    assert run_js("return flatten(grouped(E, 'foco', {})).map(r => r.combo);") == ["SUPER + K"]
    assert run_js("return flatten(grouped(E, 'super shift', {})).map(r => r.combo);") == ["SUPER + SHIFT + F"]
    assert run_js("return flatten(grouped(E, 'zzz-nothing', {})).length;") == 0


def test_conflicts_are_detected_before_saving():
    hit = run_js("var c = conflictFor(E, 'super + k', 'SUPER + Return'); return c && c.combo;")
    assert hit == "SUPER + K"
    assert run_js("return conflictFor(E, 'SUPER + K', 'SUPER + K');") is None
    assert run_js("return conflictFor(E, 'SUPER + F13', 'SUPER + K');") is None
    # Submap binds never conflict with global combos.
    assert run_js("return conflictFor(E, 'escape', 'SUPER + K');") is None


def test_shared_combos_are_flagged():
    rows = run_js("var X = normalise(JSON.stringify(JSON.parse(RAW).concat([{combo: 'SUPER + K', category: 'Personal', "
                  "action: 'x', submap: '', source: 'personal'}]))); return X.filter(r => r.combo === 'SUPER + K').map(r => r.shared);")
    assert rows == [2, 2]
    assert run_js("return E.filter(r => r.combo === 'SUPER + Return')[0].shared;") == 1


def test_summon_combo_follows_the_rebind():
    assert run_js("return summonCombo(E);") == "SUPER + X"


def test_key_capture_builds_hyprland_combos():
    meta, shift, ctrl, alt = 0x10000000, 0x02000000, 0x04000000, 0x08000000
    cases = {
        (0x4B, meta): "SUPER + K",
        (0x2F, meta): "SUPER + slash",
        (0x3F, meta | shift): "SUPER + SHIFT + question",
        (0x01000004, ctrl | alt): "CTRL + ALT + Return",
        (0x01000030 + 12, meta): "SUPER + F13",
        (0x01000012, meta | shift): "SUPER + SHIFT + left",
        (0x01000022, meta): "",  # Meta alone: keep listening
        (0x01000053, meta): "",  # Super_L alone
    }
    for (key, mods), want in cases.items():
        assert run_js(f"return comboFromKey({key}, {mods});") == want, (hex(key), want)


def test_run_expression_is_a_quoted_registry_call():
    assert run_js("return runExpression({combo: 'SUPER + \"x'});") == 'hornero_keybinds.run("SUPER + \\"x")'
    assert run_js("return execCommand(E[0]);") == "exo-open --launch TerminalEmulator"


def test_settings_defaults_agree_with_factory_and_qml():
    factory = json.loads((ROOT / "config" / "shell.default.json").read_text())["keybinds"]["overlay"]
    assert run_js("return DEFAULTS;") == factory
    qml = (ROOT / "config" / "KeybindsConfig.qml").read_text()
    props = dict(re.findall(r"property bool (\w+): (true|false)", qml))
    # KeybindsConfig also hosts the superHold section (#701, parity in
    # test_super_hold_badges.py); compare the overlay bools by name.
    assert {k: props[k] == "true" for k in factory} == factory
    assert run_js("return settings({runOnEnter: 'yes', compact: true});") == {**factory, "compact": True}


def test_overlay_surface_contract():
    text = OVERLAY.read_text()
    assert 'target: "keybinds"' in text
    for fn in ("function toggle()", "function open(query: string)", "function close()", "function isOpen()"):
        assert fn in text, fn
    assert 'name: "keybinds"' in text  # CustomShortcut hornero:keybinds
    assert "WlrLayer.Top" in text and "WlrKeyboardFocus.Exclusive" in text
    assert "hasFullscreenOnFocusedOutput()" in text  # never over a fullscreen game
    assert "Keybinds.endCapture()" in text  # closing never strands the capture submap
    shell = (ROOT / "shell.qml").read_text()
    assert "KeybindsOverlay {}" in shell


def test_sheet_keyboard_contract():
    text = SHEET.read_text()
    for key in ("Qt.Key_Return", "Qt.Key_Escape", "Qt.Key_Down", "Qt.Key_Up", "Qt.Key_E", "Qt.Key_D", "Qt.Key_Z"):
        assert key in text, key
    assert "Keybinds.settings.runOnEnter" in text and "Keybinds.settings.closeAfterRun" in text
    assert "Keybinds.beginCapture()" in text and "captureTimeout" in text
    assert "sheet.save(true)" in text  # swap on conflict
    assert "Glyph {" in text and "group.glyph" in text


def test_pane_exposes_every_overlay_setting():
    text = PANE.read_text()
    for key in ("runOnEnter", "closeAfterRun", "showSubmaps", "showMouse", "compact"):
        assert f'root.setOverlay("{key}"' in text, key
    assert "Reset overlay settings" in text and 'Undo.offerValues("keybinds-overlay"' in text
    assert "Keybinds.openOverlay(" in text


def test_keys_command_opens_the_overlay_over_ipc():
    ipc = (ROOT / "docs" / "IPC.md").read_text()
    assert "keybinds" in ipc


def test_keybinds_compositor_parity_and_retained_motion():
    svc = (ROOT / "services" / "Keybinds.qml").read_text()
    overlay = OVERLAY.read_text()
    sheet = SHEET.read_text()

    # Compositor.isHyprland guards every hyprctl eval call
    assert svc.count("hyprctl") == svc.count("Compositor.isHyprland")
    assert "Compositor.isHyprland" in sheet

    # Retained exit fade + Choreography.morph gating
    assert "active: root.open || root._retained" in overlay
    assert "onExited:" in overlay
    assert "Choreography.morph" in sheet
    assert "Choreography.fadeIn" in sheet
    assert "Choreography.fade" in sheet
    assert 'kind: "settleFast"' in sheet


def test_keybinds_sheet_tab_unblocked_and_dialog_accessible():
    sheet = SHEET.read_text()
    assert "Accessible.role: Accessible.Dialog" in sheet
    assert "Accessible.ignored: true" in sheet
    search_block = sheet.split("id: search", 1)[1].split("id: list", 1)[0]
    assert "Qt.Key_Tab" not in search_block
    assert "Qt.Key_Backtab" not in search_block
    assert 'sheet.mode === "confirm" && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)' in sheet
    assert "sheet.runRequested(e);" in sheet
    assert "runLater" not in sheet
    undo_block = search_block.split("Qt.Key_Z", 1)[1].split("else {", 1)[0]
    assert "Compositor.isHyprland" in undo_block


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_keybinds_overlay_retained_lifecycle_and_standalone_run_offscreen(tmp_path):
    """Both same-turn show(); hide(); and mid-fade reopen-close must release _retained;
    standalone KeybindsSheet.runCurrent() must emit runRequested without ReferenceError."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "components" / "containers" / "StyledWindow.qml").write_text(
        "import QtQuick\nWindow {\n    required property string name\n    width: 1280\n    height: 800\n    visible: true\n    color: \"transparent\"\n}\n"
    )
    overlay_p = root / "modules" / "keybinds" / "KeybindsOverlay.qml"
    ot = overlay_p.read_text(encoding="utf-8")
    ot = re.sub(r"^\s*WlrLayershell\..*$", "", ot, flags=re.M)
    ot = re.sub(r"^\s*anchors\.(top|bottom|left|right): true$", "", ot, flags=re.M)
    ot = re.sub(r"^\s*screen: .*$", "", ot, flags=re.M)
    overlay_p.write_text(ot, encoding="utf-8")

    (root / "shell.qml").write_text("""import qs.modules.keybinds
import qs.services
import Quickshell
import QtQuick

ShellRoot {
    KeybindsOverlay { id: kbOverlay }
    Window {
        id: standaloneWin
        width: 980; height: 760; visible: true
        property int runCount: 0
        property string lastCombo: ""
        KeybindsSheet {
            id: sheet
            anchors.fill: parent
            onRunRequested: entry => {
                standaloneWin.runCount++;
                standaloneWin.lastCombo = entry ? entry.combo : "";
            }
        }
    }
    property var res: ({})

    function step1() {
        Keybinds.entries = [{
            combo: "SUPER + K", original: "SUPER + K", category: "Focus Movement (Vim-like)",
            label: "focus(up)", action: "focus", submap: "", source: "factory",
            dispatcher: "focus", remapped: false, mouse: false, keys: ["SUPER", "K"], shared: 1
        }];
        sheet.runCurrent();
        res.standaloneRun = { count: standaloneWin.runCount, combo: standaloneWin.lastCombo };

        kbOverlay.show("");
        kbOverlay.hide();
        t1.start();
    }
    Timer { id: t1; interval: 350; onTriggered: {
        res.instant = { open: kbOverlay.open, retained: kbOverlay._retained };
        kbOverlay.show("");
        t2.start();
    }}
    Timer { id: t2; interval: 80; onTriggered: {
        kbOverlay.hide();
        t3.start();
    }}
    Timer { id: t3; interval: 50; onTriggered: {
        kbOverlay.show("");
        t4.start();
    }}
    Timer { id: t4; interval: 200; onTriggered: {
        res.reopen = { open: kbOverlay.open, retained: kbOverlay._retained };
        kbOverlay.hide();
        t5.start();
    }}
    Timer { id: t5; interval: 350; onTriggered: {
        res.final = { open: kbOverlay.open, retained: kbOverlay._retained };
        console.log("KB_LIFECYCLE " + JSON.stringify(res));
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

    bindir = tmp_path / "bin"
    bindir.mkdir()
    fake_ctl = bindir / "horneroctl"
    fake_entries = json.dumps([
        {
            "combo": "SUPER + Return", "original": "SUPER + Return", "category": "Essential Applications",
            "action": 'hl.dsp.exec_cmd("terminal")', "submap": "", "source": "factory",
            "dispatcher": "exec_cmd", "remapped": False, "mouse": False,
        },
        {
            "combo": "SUPER + A", "original": "SUPER + A", "category": "Audio",
            "action": 'hl.dsp.exec_cmd("audio")', "submap": "", "source": "factory",
            "dispatcher": "exec_cmd", "remapped": False, "mouse": False,
        },
    ])
    fake_ctl.write_text(f"""#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
if "list" in args:
    print(json.dumps({{"ok": True, "data": {{"entries": {json.dumps(fake_entries)}, "live": "false"}}}}))
elif "status" in args:
    print(json.dumps({{"ok": True, "data": {{"managed": "true", "format": "hyprlang", "overrides": "0", "undo": "0", "file": ""}}}}))
else:
    print(json.dumps({{"ok": True, "data": {{}}}}))
""")
    fake_ctl.chmod(0o755)

    env = {
        "PATH": f"{bindir}:{os.environ['PATH']}",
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
    lines = [ln for ln in log.splitlines() if "KB_LIFECYCLE " in ln]
    assert lines, f"keybinds lifecycle harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("KB_LIFECYCLE ", 1)[1])
    assert res["standaloneRun"] == {"count": 1, "combo": "SUPER + K"}
    assert res["instant"] == {"open": False, "retained": False}
    assert res["reopen"] == {"open": True, "retained": True}
    assert res["final"] == {"open": False, "retained": False}


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_keybinds_overlay_reopen_reapplies_query_and_cancels_capture_offscreen(tmp_path):
    """Reopening a retained sheet before exit completes must reapply the query
    even after Escape cleared search.text; hide() during capture must cancel
    capture mode and timeout so reopen is not stuck in capture."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "components" / "containers" / "StyledWindow.qml").write_text(
        "import QtQuick\nWindow {\n    required property string name\n    width: 1280\n    height: 800\n    visible: true\n    color: \"transparent\"\n}\n"
    )
    overlay_p = root / "modules" / "keybinds" / "KeybindsOverlay.qml"
    ot = overlay_p.read_text(encoding="utf-8")
    ot = re.sub(r"^\s*WlrLayershell\..*$", "", ot, flags=re.M)
    ot = re.sub(r"^\s*anchors\.(top|bottom|left|right): true$", "", ot, flags=re.M)
    ot = re.sub(r"^\s*screen: .*$", "", ot, flags=re.M)
    overlay_p.write_text(ot, encoding="utf-8")

    (root / "shell.qml").write_text("""import qs.modules.keybinds
import qs.services
import Quickshell
import QtQuick

ShellRoot {
    KeybindsOverlay { id: kbOverlay }
    property var res: ({})
    property var _sheet: null
    property var _search: null

    function findSheet() {
        return kbOverlay.sheet;
    }

    function findSearch(node) {
        if (!node) return null;
        if (node.placeholderText !== undefined && node.text !== undefined)
            return node;
        const kids = node.children || [];
        for (let i = 0; i < kids.length; i++) {
            const hit = findSearch(kids[i]);
            if (hit) return hit;
        }
        return null;
    }

    function step1() {
        Keybinds.entries = [
            {
                combo: "SUPER + Return", original: "SUPER + Return", category: "Essential Applications",
                label: "Terminal", action: "terminal", submap: "", source: "factory",
                dispatcher: "exec_cmd", remapped: false, mouse: false, keys: ["SUPER", "Return"], shared: 1
            },
            {
                combo: "SUPER + A", original: "SUPER + A", category: "Audio",
                label: "Audio mixer", action: "audio", submap: "", source: "factory",
                dispatcher: "exec_cmd", remapped: false, mouse: false, keys: ["SUPER", "A"], shared: 1
            }
        ];
        Keybinds.loaded = true;
        Keybinds.managed = true;
        Keybinds.isLua = false;
        kbOverlay.show("audio");
        t1.start();
    }
    Timer { id: t1; interval: 60; onTriggered: {
        _sheet = findSheet();
        _search = findSearch(_sheet);
        res.initial = { query: _sheet.query, text: _search.text };
        // Escape #1 clears search.text directly, breaking its initialQuery binding.
        _search.text = "";
        // Escape #2 hides while _retained remains true during fade-out.
        kbOverlay.hide();
        t2.start();
    }}
    Timer { id: t2; interval: 40; onTriggered: {
        res.midClose = { open: kbOverlay.open, retained: kbOverlay._retained };
        kbOverlay.show("terminal");
        t3.start();
    }}
    Timer { id: t3; interval: 60; onTriggered: {
        res.reopenedNewQuery = { open: kbOverlay.open, query: _sheet.query, text: _search.text };
        _search.text = "";
        kbOverlay.hide();
        t4.start();
    }}
    Timer { id: t4; interval: 40; onTriggered: {
        kbOverlay.show("terminal");
        t5.start();
    }}
    Timer { id: t5; interval: 60; onTriggered: {
        res.reopenedSameQuery = { query: _sheet.query, text: _search.text };
        _sheet.startCapture();
        res.duringCapture = {
            mode: _sheet.mode,
            targetCombo: _sheet.target ? _sheet.target.combo : ""
        };
        kbOverlay.hide();
        res.afterHideDuringCapture = {
            open: kbOverlay.open,
            mode: _sheet.mode,
            targetNull: _sheet.target === null
        };
        t6.start();
    }}
    Timer { id: t6; interval: 40; onTriggered: {
        kbOverlay.show("");
        t7.start();
    }}
    Timer { id: t7; interval: 60; onTriggered: {
        res.reopenAfterCaptureHide = {
            open: kbOverlay.open,
            mode: _sheet.mode,
            text: _search.text
        };
        _sheet.startCapture();
        res.secondCapture = { mode: _sheet.mode };
        kbOverlay.hide();
        console.log("KB_REOPEN_CAPTURE " + JSON.stringify(res));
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

    bindir = tmp_path / "bin"
    bindir.mkdir()
    fake_ctl = bindir / "horneroctl"
    fake_entries = json.dumps([
        {
            "combo": "SUPER + Return", "original": "SUPER + Return", "category": "Essential Applications",
            "action": 'hl.dsp.exec_cmd("terminal")', "submap": "", "source": "factory",
            "dispatcher": "exec_cmd", "remapped": False, "mouse": False,
        },
        {
            "combo": "SUPER + A", "original": "SUPER + A", "category": "Audio",
            "action": 'hl.dsp.exec_cmd("audio")', "submap": "", "source": "factory",
            "dispatcher": "exec_cmd", "remapped": False, "mouse": False,
        },
    ])
    fake_ctl.write_text(f"""#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
if "list" in args:
    print(json.dumps({{"ok": True, "data": {{"entries": {json.dumps(fake_entries)}, "live": "false"}}}}))
elif "status" in args:
    print(json.dumps({{"ok": True, "data": {{"managed": "true", "format": "hyprlang", "overrides": "0", "undo": "0", "file": ""}}}}))
else:
    print(json.dumps({{"ok": True, "data": {{}}}}))
""")
    fake_ctl.chmod(0o755)

    env = {
        "PATH": f"{bindir}:{os.environ['PATH']}",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "HYPRLAND_INSTANCE_SIGNATURE": "test-sig",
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
    lines = [ln for ln in log.splitlines() if "KB_REOPEN_CAPTURE " in ln]
    assert lines, f"keybinds reopen/capture harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("KB_REOPEN_CAPTURE ", 1)[1])
    assert res["initial"] == {"query": "audio", "text": "audio"}
    assert res["midClose"] == {"open": False, "retained": True}
    assert res["reopenedNewQuery"] == {"open": True, "query": "terminal", "text": "terminal"}
    assert res["reopenedSameQuery"] == {"query": "terminal", "text": "terminal"}
    assert res["duringCapture"] == {"mode": "capture", "targetCombo": "SUPER + Return"}
    assert res["afterHideDuringCapture"] == {"open": False, "mode": "idle", "targetNull": True}
    assert res["reopenAfterCaptureHide"] == {"open": True, "mode": "idle", "text": ""}
    assert res["secondCapture"] == {"mode": "capture"}
