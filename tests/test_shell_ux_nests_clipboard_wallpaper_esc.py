"""Regression tests for 4 shell UX fixes:
1. NestsSection collapsible in Control Center -> Appearance.
2. ClipboardWindow split layout fits list + preview cleanly with clip & elide.
3. ClipboardWindow immediate type-to-search (auto-focus + full keyboard nav).
4. WallpaperGalleryWindow Esc always closes (fixes undefined `toolbar` ref,
   child focus forwarding, WindowShortcut, and HyprlandFocusGrab).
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


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_nests_section_is_collapsible_with_header_summary():
    collapsible = _read("components/controls/CollapsibleSection.qml")
    nests = _read("modules/controlcenter/appearance/sections/NestsSection.qml")

    assert 'property string summary: ""' in collapsible
    assert "Accessible.expanded: root.expanded" in collapsible
    assert 'root.description !== "" && root.summary !== ""' in collapsible
    assert "visible: root.summary !== \"\"" in collapsible

    assert "CollapsibleSection {" in nests
    assert "SectionContainer {" not in nests
    assert 'title: qsTr("Nests")' in nests
    assert 'description: qsTr("Complete desktop looks combining personality, colours, layout, and mode in one click.")' in nests
    assert "showBackground: true" in nests
    assert "activeNestName" in nests
    assert "summary:" in nests


def test_clipboard_split_layout_prevents_preview_overflow():
    win = _read("modules/clipboard/ClipboardWindow.qml")

    # Both sides of the horizontal split must declare explicit non-zero preferred widths
    # referencing sheet.width (avoiding recursive GridLayout rearrange) and clip: true.
    assert "id: splitGrid" in win
    assert "id: listPane" in win
    assert "id: previewPane" in win
    assert "id: previewActionRow" in win

    list_block = win.split("id: listPane", 1)[1].split("ListView {", 1)[0]
    assert "Math.round(sheet.width * 0.56)" in list_block
    assert "Layout.minimumWidth: 0" in list_block
    assert "clip: true" in list_block

    preview_block = win.split("id: previewPane", 1)[1].split("ColumnLayout {", 1)[0]
    assert "Math.round(sheet.width * 0.44)" in preview_block
    assert "Layout.minimumWidth: 0" in preview_block
    assert "clip: true" in preview_block

    action_block = win.split("id: previewActionRow", 1)[1].split("IconTextButton {", 1)[0]
    assert "Layout.minimumWidth: 0" in action_block
    assert "clip: true" in action_block
    assert "elide: Text.ElideRight" in action_block
    assert "maximumLineCount: 1" in action_block


def test_clipboard_immediate_type_to_search_and_shortcuts():
    win = _read("modules/clipboard/ClipboardWindow.qml")

    assert "function _focusSearchOnOpen(): void" in win
    assert "searchField.forceActiveFocus()" in win
    assert "onVisibleChanged:" in win

    search_block = win.split("id: searchField", 1)[1].split("IconButton {", 1)[0]
    for key in ("Key_Escape", "Key_Down", "Key_Up", "Key_PageDown", "Key_PageUp", "Key_Return", "Key_P", "Key_O", "Key_Delete"):
        assert key in search_block, f"{key} missing from searchField.Keys.onPressed"
    assert "Ctrl+P pin" in win
    assert "Type to search" in win


def test_wallpaper_gallery_escape_and_focus_contracts():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    host = _read("modules/wallpaper/WallpaperGalleryHost.qml")

    # Regression: broken `toolbar.` identifier caused ReferenceError on Esc and /.
    assert re.search(r"\btoolbar\.", win) is None, "WallpaperGalleryWindow must reference floatingToolbar, not undefined toolbar"
    assert "floatingToolbar.searchQuery" in win
    assert "floatingToolbar.collapseSearch()" in win
    assert "floatingToolbar.focusSearchInput()" in win
    assert "onEscapeRequested: gallery.handleEscape()" in win
    assert 'sequences: ["Escape"]' in win
    assert "Keys.onEscapePressed:" in win

    assert "signal escapeRequested()" in bar
    assert "toolbar.escapeRequested()" in bar
    assert "Keys.onEscapePressed:" in bar

    assert "import Quickshell.Hyprland" in host
    assert "HyprlandFocusGrab {" in host
    assert "onCleared: root.hide()" in host
    assert "galleryWindow.forceActiveFocus()" in host


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_ux_fixes_offscreen_runtime(tmp_path):
    """Verify Nests collapsible, Clipboard split/focus/keys, and Wallpaper Esc in real Qt6/qs."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text("""import qs.modules.clipboard
import qs.modules.wallpaper
import qs.modules.controlcenter.appearance.sections
import qs.services
import Quickshell
import QtQuick
import QtTest

ShellRoot {
    property int cwClosedCount: 0
    property int cwCopiedCount: 0
    property int wgClosedCount: 0

    Window {
        id: nestsWin
        width: 480
        height: 600
        visible: true

        NestsSection {
            id: nestsSec
            width: 440
            rootPane: ({})
        }
    }

    Window {
        id: clipWin
        width: 980
        height: 680
        visible: false

        ClipboardWindow {
            id: cw
            anchors.fill: parent
            onCloseRequested: cwClosedCount++
        }
    }

    Window {
        id: wgWin
        width: 1280
        height: 800
        visible: false

        WallpaperGalleryWindow {
            id: wg
            anchors.fill: parent
            onCloseRequested: wgClosedCount++
        }
    }

    Connections {
        target: Clipboard
        function onEntriesChanged() {}
    }

    TestCase {
        id: tc
        when: false
        windowShown: true
    }

    function findId(item, namePart) {
        if (!item) return null;
        if (String(item).includes(namePart)) return item;
        const ch = item.children || [];
        for (let i = 0; i < ch.length; i++) {
            const r = findId(ch[i], namePart);
            if (r) return r;
        }
        return null;
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            Clipboard.entries = [
                { id: 1, kind: "url", text: "https://github.com/HorneroOS/shell/pull/123", preview: "https://github.com/HorneroOS/shell/pull/123", domain: "github.com", timestamp: Date.now(), pinned: false, byteLength: 52 },
                { id: 2, kind: "text", text: "alpha item", preview: "alpha item", timestamp: Date.now(), pinned: false, byteLength: 10 },
                { id: 3, kind: "image", imagePath: "/tmp/nonexistent.png", mime: "image/png", timestamp: Date.now(), pinned: true, byteSize: 353280 }
            ];
            t1b.start();
        }
    }

    Timer {
        id: t1b
        interval: 120
        repeat: false
        onTriggered: {
            const nestsInit = { expanded: nestsSec.expanded, summary: nestsSec.summary };
            nestsSec.expanded = true;
            const nestsOpen = { expanded: nestsSec.expanded };
            nestsWin.visible = false;
            clipWin.visible = true;
            console.log("UX_NESTS", JSON.stringify({ nestsInit, nestsOpen }));
            t2.start();
        }
    }

    Timer {
        id: t2
        interval: 150
        repeat: false
        onTriggered: {
            const grid = findId(cw, "QQuickGridLayout");
            const lp = grid.children[0];
            const pp = grid.children[2];
            const actRow = pp.children[0].children[pp.children[0].children.length - 1];
            const layout980 = {
                gridW: grid.width, listW: lp.width, previewX: pp.x, previewW: pp.width,
                fits: (pp.x + pp.width) <= grid.width + 0.5 && pp.width >= 300,
                actFits: actRow.width <= pp.width
            };

            const tf = findId(cw, "StyledTextField");
            const autoFocused = tf.activeFocus;
            tc.keyClick(Qt.Key_A);
            tc.keyClick(Qt.Key_L);
            const qTyped = cw.query;
            const fCount = cw.filteredEntries.length;
            tc.keyClick(Qt.Key_Escape);
            const qAfterEsc1 = cw.query;
            const closedEsc1 = cwClosedCount;
            tc.keyClick(Qt.Key_Down);
            const selAfterDown = cw.selectedIndex;
            tc.keyClick(Qt.Key_PageDown);
            const selAfterPgDn = cw.selectedIndex;
            tc.keyClick(Qt.Key_Up);
            const selAfterUp = cw.selectedIndex;
            const pinnedBefore = cw.currentEntry.pinned;
            tc.keyClick(Qt.Key_P, Qt.ControlModifier);
            const pinnedAfter = cw.currentEntry.pinned;
            tc.keyClick(Qt.Key_Escape);
            const closedEsc2 = cwClosedCount;

            clipWin.width = 720;
            clipWin.height = 500;
            t3.start();

            console.log("UX_STEP1", JSON.stringify({
                layout980,
                clipSearch: { autoFocused, qTyped, fCount, qAfterEsc1, closedEsc1, selAfterDown, selAfterPgDn, selAfterUp, pinnedBefore, pinnedAfter, closedEsc2 }
            }));
        }
    }

    Timer {
        id: t3
        interval: 120
        repeat: false
        onTriggered: {
            const grid = findId(cw, "QQuickGridLayout");
            const lp = grid.children[0];
            const pp = grid.children[2];
            const layout720 = {
                gridW: grid.width, listW: lp.width, previewW: pp.width,
                fits: (pp.x + pp.width) <= grid.width + 0.5 && pp.width >= 250
            };
            console.log("UX_STEP2", JSON.stringify({ layout720 }));

            clipWin.visible = false;
            wgWin.visible = true;
            t4.start();
        }
    }

    Timer {
        id: t4
        interval: 200
        repeat: false
        onTriggered: {
            tc.keyClick(Qt.Key_Escape);
            const c1 = wgClosedCount;

            // Switch to list mode (focus inside ListView delegate) and press Esc
            wg.viewMode = "list";
            t5.start();
            console.log("UX_STEP3", JSON.stringify({ c1 }));
        }
    }

    Timer {
        id: t5
        interval: 100
        repeat: false
        onTriggered: {
            tc.keyClick(Qt.Key_Escape);
            const c2 = wgClosedCount;

            const bar = findId(wg, "FloatingToolbar");
            bar.focusSearchInput();
            bar.searchQuery = "dawn";
            t6.start();
            console.log("UX_STEP4", JSON.stringify({ c2 }));
        }
    }

    Timer {
        id: t6
        interval: 100
        repeat: false
        onTriggered: {
            const bar = findId(wg, "FloatingToolbar");
            const wgTf = findId(bar, "StyledTextField");
            const tfFocused = wgTf.activeFocus;
            tc.keyClick(Qt.Key_Escape);
            const q1 = bar.searchQuery;
            const c3 = wgClosedCount;
            tc.keyClick(Qt.Key_Escape);
            const c4 = wgClosedCount;

            console.log("UX_STEP5", JSON.stringify({ tfFocused, q1, c3, c4 }));
            Qt.quit();
        }
    }
}
""", encoding="utf-8")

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
    }
    try:
        proc = subprocess.run(
            ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
            capture_output=True, text=True, timeout=60, env=env, cwd=tmp_path,
        )
    finally:
        shutil.rmtree(root, ignore_errors=True)

    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert "Detected recursive rearrange" not in log, f"GridLayout recursive rearrange warning:\n{log}"
    assert "ReferenceError" not in log, f"QML ReferenceError:\n{log}"

    def _extract(tag: str) -> dict:
        hits = [ln for ln in log.splitlines() if f"{tag} " in ln]
        assert hits, f"Missing {tag} in log:\n{log[-2500:]}"
        return json.loads(hits[-1].split(f"{tag} ", 1)[1])

    sn = _extract("UX_NESTS")
    s1 = _extract("UX_STEP1")
    s2 = _extract("UX_STEP2")
    s3 = _extract("UX_STEP3")
    s4 = _extract("UX_STEP4")
    s5 = _extract("UX_STEP5")

    assert sn["nestsInit"]["expanded"] is False
    assert "looks" in sn["nestsInit"]["summary"]
    assert sn["nestsOpen"]["expanded"] is True

    assert s1["layout980"]["fits"] is True, s1["layout980"]
    assert s1["layout980"]["actFits"] is True, s1["layout980"]
    assert s2["layout720"]["fits"] is True, s2["layout720"]

    cs = s1["clipSearch"]
    assert cs["autoFocused"] is True, cs
    assert cs["qTyped"] == "al", cs
    assert cs["fCount"] == 1, cs
    assert cs["qAfterEsc1"] == "", cs
    assert cs["closedEsc1"] == 0, cs
    assert cs["selAfterDown"] == 1, cs
    assert cs["selAfterPgDn"] == 0, cs
    assert cs["selAfterUp"] == 2, cs
    assert cs["pinnedAfter"] is (not cs["pinnedBefore"]), cs
    assert cs["closedEsc2"] == 1, cs

    assert s3["c1"] == 1, s3
    assert s4["c2"] == 2, s4
    assert s5["tfFocused"] is True, s5
    assert s5["q1"] == "", s5
    assert s5["c3"] == 2, s5
    assert s5["c4"] == 3, s5
