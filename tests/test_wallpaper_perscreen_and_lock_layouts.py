"""Tests for Wave 2B: 10 wallpaper transitions, per-screen wallpapers, and
5-layout Signal Edition Lock Screen Composer."""

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent

TRANSITION_MODES = (
    "circular",
    "diagonal",
    "aperture",
    "crossfade",
    "scanline",
    "iris",
    "wipe",
    "zoom",
    "curtain",
    "fade-black",
)

LOCK_LAYOUTS = (
    "signal-classic",
    "editorial-left",
    "minimal-center",
    "cinema-bottom",
    "split-studio",
)


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_all_10_wallpaper_transitions_registered_everywhere():
    frag = _read("assets/shaders/wallpapertransition.frag")
    wp = _read("modules/background/Wallpaper.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    bar = _read("modules/wallpaper/FloatingToolbar.qml")
    bg_sec = _read("modules/controlcenter/appearance/sections/BackgroundSection.qml")
    anim_sec = _read("modules/controlcenter/appearance/sections/AnimationsSection.qml")

    for idx in (0, 1, 2, 4, 5, 6, 7, 8, 9):
        assert f"m == {idx}" in frag, f"shader missing mode branch m == {idx}"

    for mode in TRANSITION_MODES:
        assert f'"{mode}"' in wp, f"Wallpaper.qml missing {mode}"
        assert f'"{mode}"' in win, f"WallpaperGalleryWindow.qml missing {mode}"
        assert f'"{mode}"' in bg_sec, f"BackgroundSection.qml missing {mode}"
        if mode != "circular":
            assert f'case "{mode}":' in bar, f"FloatingToolbar.qml missing label for {mode}"
    # BackgroundSection is the authoritative owner of transition + reveal origin;
    # AnimationsSection links cleanly to Background instead of duplicating the grid.
    assert "Config.background.wallpaperTransitionOrigin" in bg_sec
    assert 'revealSection("background")' in anim_sec


def test_perscreen_wallpapers_schema_service_ipc_and_gallery_ui():
    bg_cfg = _read("config/BackgroundConfig.qml")
    cfg_qml = _read("config/Config.qml")
    factory = json.loads(_read("config/shell.default.json"))
    svc = _read("services/Wallpapers.qml")
    wp = _read("modules/background/Wallpaper.qml")
    bg = _read("modules/background/Background.qml")
    host = _read("modules/wallpaper/WallpaperGalleryHost.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    bar = _read("modules/wallpaper/FloatingToolbar.qml")

    assert "property var perScreenWallpapers: ({})" in bg_cfg
    assert "perScreenWallpapers: background.perScreenWallpapers" in cfg_qml
    assert factory["background"]["perScreenWallpapers"] == {}

    assert "function wallpaperForScreen(screenName: string): string" in svc
    assert "function setWallpaperForScreen(" in svc
    assert "function clearWallpaperForScreen(screenName: string): void" in svc

    assert "Wallpapers.wallpaperForScreen(screenName)" in wp
    assert "screenName: win.modelData?.name ?? \"\"" in bg

    assert "function setForScreen(screen: string, path: string): void" in host
    assert "function clearForScreen(screen: string): void" in host

    assert "function toggleThisMonitorOnly(): void" in win
    assert "Quickshell.screens.length > 1" in bar
    assert 'qsTr("Apply to this monitor only")' in bar


def test_lock_composer_schema_defaults_and_non_deletable_unlock_invariant():
    lock_cfg = _read("config/LockConfig.qml")
    cfg_qml = _read("config/Config.qml")
    factory = json.loads(_read("config/shell.default.json"))
    ranges = json.loads(_read("config/ranges.json"))["ranges"]
    content = _read("modules/lock/Content.qml")
    center = _read("modules/lock/Center.qml")
    surface = _read("modules/lock/LockSurface.qml")
    badges = _read("modules/lock/SystemBadges.qml")
    pane = _read("modules/controlcenter/lockscreen/LockScreenPane.qml")

    # Factory defaults preserve privacy-first lock screen & signal-classic layout.
    assert factory["lock"]["hideNotifs"] is True
    assert factory["lock"]["layout"] == "signal-classic"
    assert factory["lock"]["clockScale"] == 1.0
    assert factory["lock"]["showMediaCard"] is True
    assert factory["lock"]["showWeather"] is True
    assert factory["lock"]["showSystemBadges"] is True
    assert factory["lock"]["blurWallpaper"] is True
    assert factory["lock"]["scrimOpacity"] == 0.45

    for prop in (
        'property string layout: "signal-classic"',
        "property real clockScale: 1.0",
        "property bool showMediaCard: true",
        "property bool showWeather: true",
        "property bool showSystemBadges: true",
        "property bool blurWallpaper: true",
        "property real scrimOpacity: 0.45",
    ):
        assert prop in lock_cfg

    for key in ("layout", "clockScale", "showMediaCard", "showWeather", "showSystemBadges", "blurWallpaper", "scrimOpacity"):
        assert f"{key}: lock.{key}" in cfg_qml

    assert ranges["lock.clockScale"] == {"min": 0.75, "max": 1.5, "step": 0.05, "default": 1}
    assert ranges["lock.scrimOpacity"] == {"min": 0, "max": 0.85, "step": 0.05, "default": 0.45}

    # All 5 layouts exist in Content.qml and LockScreenPane.qml.
    for layout_id in LOCK_LAYOUTS:
        assert f'"{layout_id}"' in content
        assert f'"{layout_id}"' in pane

    # Surface honours blurWallpaper, scrimOpacity, and per-screen wallpaper.
    assert "Config.lock.blurWallpaper" in surface
    assert "Config.lock.scrimOpacity" in surface
    assert "Wallpapers.wallpaperForScreen(" in surface

    # System badges gate cleanly on showSystemBadges and never read Wi-Fi SSIDs.
    assert "Config.lock.showSystemBadges" in badges
    assert ".ssid" not in badges.lower()

    # Non-deletable password input safety invariant: signInFrame is unconditionally visible & enabled.
    signin_block = center.split("id: signInFrame", 1)[1].split("channel: \"01\"", 1)[0]
    assert "visible: true" in signin_block
    assert "enabled: true" in signin_block
    assert "activeLayout" not in signin_block.split("width:", 1)[0]

    # Control center pane exposes miniature layout cards + appearance controls.
    assert "layoutPresets" in pane
    assert 'key: "clockScale"' in pane
    assert 'key: "scrimOpacity"' in pane
    for toggle in ("blurWallpaper", "showMediaCard", "showWeather", "showSystemBadges"):
        assert f"Config.lock.{toggle}" in pane


@pytest.mark.skipif(not QS or shutil.which("dbus-run-session") is None, reason="NOT RUN: quickshell (qs) or dbus-run-session is not installed")
def test_offscreen_lock_layouts_and_perscreen_wallpapers(tmp_path):
    """Instantiate Lock Content across all 5 layouts (checking password input
    visibility, enabled state, and zero geometry overlaps) and verify
    Wallpapers.wallpaperForScreen() per-screen overrides with global fallback."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text("""import qs.modules.lock
import qs.services
import qs.config
import Quickshell
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: harness

    readonly property var layouts: ["signal-classic", "editorial-left", "minimal-center", "cinema-bottom", "split-studio"]
    property int idx: 0
    property var layoutReports: []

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
        width: 1280
        height: 800
        visible: true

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

        function findByObjectName(node, name) {
            if (!node) return null;
            if (node.objectName === name)
                return node;
            const kids = node.children || [];
            for (let i = 0; i < kids.length; i++) {
                const hit = win.findByObjectName(kids[i], name);
                if (hit) return hit;
            }
            return null;
        }

        Timer {
            id: stepTimer
            interval: 60
            repeat: false
            onTriggered: {
                const layoutId = harness.layouts[harness.idx];
                const pw = win.findByAccessibleName(lockContent, "Password");
                const unlock = win.findByAccessibleName(lockContent, "Unlock");
                const entry = win.findEntryWell(lockContent);
                const clockItem = win.findByObjectName(lockContent, "clockBlock");
                const signInItem = win.findByObjectName(lockContent, "signInFrame");

                let overlap = false;
                if (clockItem && signInItem) {
                    const cRect = clockItem.mapToItem(lockContent, 0, 0, clockItem.width, clockItem.height);
                    const sRect = signInItem.mapToItem(lockContent, 0, 0, signInItem.width, signInItem.height);
                    overlap = !(cRect.x + cRect.width <= sRect.x || sRect.x + sRect.width <= cRect.x
                        || cRect.y + cRect.height <= sRect.y || sRect.y + sRect.height <= cRect.y);
                }

                harness.layoutReports.push({
                    layout: layoutId,
                    activeLayout: lockContent.activeLayout,
                    hasPassword: !!pw,
                    pwVisible: pw ? pw.visible : false,
                    hasEntry: !!entry,
                    entryVisible: entry ? entry.visible : false,
                    entryEnabled: entry ? entry.enabled : false,
                    hasUnlock: !!unlock,
                    unlockVisible: unlock ? unlock.visible : false,
                    unlockEnabled: unlock ? unlock.enabled : false,
                    clockSignInOverlap: overlap
                });

                harness.idx += 1;
                if (harness.idx < harness.layouts.length) {
                    Config.lock.layout = harness.layouts[harness.idx];
                    stepTimer.restart();
                } else {
                    // Verify per-screen wallpaper resolution & fallback.
                    Wallpapers.actualCurrent = "/tmp/global.png";
                    Wallpapers.setWallpaperForScreen("DP-1", "/tmp/dp1.png");
                    const dp1 = Wallpapers.wallpaperForScreen("DP-1");
                    const hdmi1 = Wallpapers.wallpaperForScreen("HDMI-A-1");
                    Wallpapers.clearWallpaperForScreen("DP-1");
                    const dp1AfterClear = Wallpapers.wallpaperForScreen("DP-1");

                    console.log("WAVE2B_REPORT " + JSON.stringify({
                        layouts: harness.layoutReports,
                        perScreen: {
                            dp1: dp1,
                            hdmi1: hdmi1,
                            dp1AfterClear: dp1AfterClear
                        }
                    }));
                    Qt.quit();
                }
            }
        }

        Component.onCompleted: {
            Config.lock.layout = harness.layouts[0];
            stepTimer.start();
        }
    }
}
""")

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
        "QML2_IMPORT_PATH": os.path.join(str(root / "plugin" / "qml")),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GVFS_DISABLE_FUSE": "1",
    }
    try:
        proc = subprocess.run(
            ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
            capture_output=True,
            text=True,
            timeout=60,
            env=env,
            cwd=tmp_path,
        )
    finally:
        shutil.rmtree(root, ignore_errors=True)

    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "WAVE2B_REPORT " in ln]
    assert lines, f"Wave 2B offscreen harness failed:\n{log[-2500:]}"
    report = json.loads(lines[-1].split("WAVE2B_REPORT ", 1)[1])

    assert len(report["layouts"]) == len(LOCK_LAYOUTS)
    for item in report["layouts"]:
        assert item["activeLayout"] == item["layout"]
        assert item["hasPassword"] and item["pwVisible"], item
        assert item["hasEntry"] and item["entryVisible"] and item["entryEnabled"], item
        assert item["hasUnlock"] and item["unlockVisible"] and item["unlockEnabled"], item
        assert item["clockSignInOverlap"] is False, item

    assert report["perScreen"] == {
        "dp1": "/tmp/dp1.png",
        "hdmi1": "/tmp/global.png",
        "dp1AfterClear": "/tmp/global.png",
    }
