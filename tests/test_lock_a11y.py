"""Lock surface accessibility contract.

The lock is the one surface a screen-reader user cannot bypass, so
its two controls must keep their Accessible declarations: the
password field (editable text, named, with instructions) and the
Unlock button. Runtime exposure is probed separately by
tests/atspi/run-lock-probe.sh (needs a Wayland session).
"""

from pathlib import Path
import json
import os
import re
import shutil
import subprocess

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
INPUT_FIELD = ROOT / "modules" / "lock" / "InputField.qml"
CENTER = ROOT / "modules" / "lock" / "Center.qml"


def test_password_field_is_named_editable_text():
    src = INPUT_FIELD.read_text()
    assert "Accessible.role: Accessible.EditableText" in src
    assert 'Accessible.name: qsTr("Password")' in src
    assert "Accessible.description:" in src


def test_unlock_button_is_named():
    src = CENTER.read_text()
    assert "Accessible.role: Accessible.Button" in src
    assert 'Accessible.name: qsTr("Unlock")' in src


def test_lock_card_is_large_calm_and_never_crossed_by_the_hairline():
    """VA-14: bigger module, 12 px alert with glyph and alert role, num lock
    never announced, diagonal clipped to the strip left of the centre."""
    from pathlib import Path
    root = Path(__file__).resolve().parent.parent / "modules" / "lock"
    center = (root / "Center.qml").read_text()
    content = (root / "Content.qml").read_text()
    assert "Math.max(520, Config.lock.sizes.centerWidth * centerScale)" in center
    assert "Accessible.role: Accessible.AlertMessage" in center and '"alert-triangle"' in center
    assert "Num lock is ON" not in center and "Num lock and" not in center
    assert "(root.width - center.implicitWidth) / 2" in content, "hairline clipped beside the centre column"


def test_lock_pam_clears_buffer_and_stops_retry_on_unlock():
    pam = (ROOT / "modules" / "lock" / "Pam.qml").read_text()
    unlock_block = pam.split("function completeAuthentication(): void {", 1)[1].split("}", 1)[0]
    for needle in (
        'root.buffer = ""',
        'root.state = ""',
        'root.fprintState = ""',
        'root.lockMessage = ""',
        "errorRetry.stop()",
        "stateReset.stop()",
        "fprintStateReset.stop()",
        "fprint.abort()",
    ):
        assert needle in unlock_block, needle
    retry_block = pam.split("id: errorRetry", 1)[1].split("Timer {", 1)[0]
    assert "if (root.lock.secure)" in retry_block


def test_lock_unlock_and_media_controls_use_interactive_without_focus_hijack():
    center = CENTER.read_text()
    media = (ROOT / "modules" / "lock" / "Media.qml").read_text()
    assert "if (!activeFocus)\n                            forceActiveFocus();" not in center
    assert "if (!activeFocus)\n                        forceActiveFocus();" not in center
    assert "Interactive {" in center
    assert "activeFocusOnTab: true" in center
    assert "Interactive {" in media
    assert "StateLayer {" not in media
    interactive_block = media.split("Interactive {", 1)[1].split("Glyph {", 1)[0]
    assert "Accessible.role: Accessible.Button" in interactive_block
    assert "Accessible.name: ctl.name" in interactive_block
    assert "focus: false" in interactive_block
    outer_before_interactive = media.split("component Control: Rectangle {", 1)[1].split("Interactive {", 1)[0]
    assert "Accessible.role" not in outer_before_interactive
    assert "Accessible.name" not in outer_before_interactive


def test_lock_notif_dock_unloads_when_hidden():
    dock = (ROOT / "modules" / "lock" / "NotifDock.qml").read_text()
    assert "active: !root.contentHidden" in dock
    assert "visible: !root.contentHidden" in dock
    assert "if (root.contentHidden)\n                            return [];" in dock


def test_lock_surface_stops_entrance_anims_and_skips_blur_in_high_contrast():
    surface = (ROOT / "modules" / "lock" / "LockSurface.qml").read_text()
    assert "initAnim.stop();" in surface
    assert "contentInitAnim.stop();" in surface
    assert "unlockAnim.restart();" in surface
    assert "FadeAnim {" in surface
    assert "active: !Config.appearance.highContrast" in surface
    assert "Loader {" in surface


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_lock_media_capability_flip_does_not_steal_password_focus_offscreen(tmp_path):
    """When a media transport button transitions from disabled to enabled while
    the password entry holds focus, it must keep activeFocus on the password entry
    while still allowing the newly enabled button into the Tab chain."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "services" / "Players.qml").write_text("""pragma Singleton
import QtQuick

QtObject {
    id: root
    property var active: QtObject {
        property bool canGoPrevious: false
        property bool canTogglePlaying: false
        property bool canGoNext: false
        property bool isPlaying: false
        property string trackTitle: "Track"
        property string trackArtist: "Artist"
        property string trackArtUrl: ""
        function previous() {}
        function togglePlaying() {}
        function next() {}
    }
}
""")

    (root / "shell.qml").write_text("""import qs.modules.lock
import qs.services
import Quickshell
import Quickshell.Wayland
import QtQuick

ShellRoot {
    WlSessionLock {
        id: wlLock
        locked: false
    }

    Pam {
        id: lockPam
        lock: wlLock
    }

    Window {
        id: win
        width: 1280; height: 800; visible: true

        QtObject {
            id: mockLock
            property var screen: win.screen
            property bool unlocking: false
            property Pam pam: lockPam
            signal focusEntryRequested()
        }

        Content {
            id: lockContent
            anchors.fill: parent
            lock: mockLock
        }

        function findByAccessibleName(node, name) {
            if (!node) return null;
            if (node.Accessible && node.Accessible.name === name)
                return node;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findByAccessibleName(kids[i], name);
                if (hit) return hit;
            }
            return null;
        }

        function findEntryWell(node) {
            if (!node) return null;
            if (node.activeFocusOnTab === true && win.findByAccessibleName(node, "Password") !== null)
                return node;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findEntryWell(kids[i]);
                if (hit) return hit;
            }
            return null;
        }

        Timer {
            id: runTimer
            interval: 60
            onTriggered: {
                const entry = win.findEntryWell(lockContent);
                const nextBtn = win.findByAccessibleName(lockContent, "Next track");
                const prevBtn = win.findByAccessibleName(lockContent, "Previous track");
                if (!entry || !nextBtn || !prevBtn) {
                    console.log("LOCK_MEDIA_FOCUS " + JSON.stringify({ error: "missing_nodes", entry: !!entry, nextBtn: !!nextBtn, prevBtn: !!prevBtn }));
                    Qt.quit();
                    return;
                }
                entry.forceActiveFocus();
                const entryFocusedBefore = entry.activeFocus;
                const nextTabBefore = nextBtn.activeFocusOnTab;

                // Flip Next capability from false -> true while user types password.
                Players.active.canGoNext = true;
                win._entry = entry;
                win._nextBtn = nextBtn;
                win._prevBtn = prevBtn;
                win._entryFocusedBefore = entryFocusedBefore;
                win._nextTabBefore = nextTabBefore;
                t2.start();
            }
        }
        property var _entry: null
        property var _nextBtn: null
        property var _prevBtn: null
        property bool _entryFocusedBefore: false
        property bool _nextTabBefore: false

        Timer {
            id: t2
            interval: 40
            onTriggered: {
                console.log("LOCK_MEDIA_FOCUS " + JSON.stringify({
                    entryFocusedBefore: win._entryFocusedBefore,
                    nextTabBefore: win._nextTabBefore,
                    entryFocusedAfter: win._entry.activeFocus,
                    nextFocusedAfter: win._nextBtn.activeFocus,
                    nextTabAfter: win._nextBtn.activeFocusOnTab,
                    prevTabAfter: win._prevBtn.activeFocusOnTab
                }));
                Qt.quit();
            }
        }
        Component.onCompleted: runTimer.start()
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
    lines = [ln for ln in log.splitlines() if "LOCK_MEDIA_FOCUS " in ln]
    assert lines, f"lock media focus harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("LOCK_MEDIA_FOCUS ", 1)[1])
    assert res == {
        "entryFocusedBefore": True,
        "nextTabBefore": False,
        "entryFocusedAfter": True,
        "nextFocusedAfter": False,
        "nextTabAfter": True,
        "prevTabAfter": False,
    }
