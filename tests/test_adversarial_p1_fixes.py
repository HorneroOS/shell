"""Wave 10B-1 regression tests for HorneroOS/shell adversarial audit findings.

Covers:
- P1-01: Interactive.qml focus stealing (`focus: false` + click-to-focus on press)
         and LauncherPane.qml `clearMouse` explicit `focus: false`.
- P1-02: Compositor.qml + HyprBackend.qml / NiriBackend.qml safe
         `workspacesForScreen` / `allWindowSummaries` when socket env is absent.
- P2-01: Bar.qml null `popouts` dereference guards.
- P2-05: Removal of dead inline launcher wallpaper-strip controls in
         Control Center Launcher Settings while preserving config compatibility.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
from signal_tokens import built_in_themes


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _prep_shell_copy(tmp_path: Path) -> tuple[Path, Path]:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in (
        "config/hornero",
        "state/hornero/signal",
        "state/hornero/wallpaper",
        "data/hornero/wallpapers",
        "cache",
        "home/Pictures/Wallpapers",
        "rt",
    ):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())
    theme = built_in_themes()["hornero-signal-night"]
    (xdg / "state/hornero/signal/scheme.json").write_text(
        json.dumps(
            {
                "schemaVersion": 2,
                "id": theme["id"],
                "mode": theme["mode"],
                "palette": theme["palette"],
                "terminal": theme["terminal"],
            },
            indent=2,
        )
    )
    return root, xdg


def _run_qs(
    root: Path,
    xdg: Path,
    tmp_path: Path,
    harness_qml: str,
    extra_env: dict[str, str] | None = None,
    timeout: int = 30,
) -> str:
    (root / "shell.qml").write_text(harness_qml)
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "USER": "operator",
        "LOGNAME": "operator",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }
    if extra_env:
        env.update(extra_env)
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=timeout,
        env=env,
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert proc.returncode == 0, out
    assert "Binding loop detected" not in out, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    return out


# ── Static Contracts ──────────────────────────────────────────────────────────


def test_p1_01_interactive_never_steals_focus_on_enable_and_launcher_pane_clear_guarded():
    interactive = _read("components/controls/Interactive.qml")
    assert "focus: !root.disabled" not in interactive
    assert "focus: false" in interactive
    assert "activeFocusOnTab: !root.disabled" in interactive
    assert "forceActiveFocus(Qt.MouseFocusReason)" in interactive

    launcher_pane = _read("modules/controlcenter/launcher/LauncherPane.qml")
    clear_block = launcher_pane.split("id: clearMouse", 1)[1].split("Glyph {", 1)[0]
    assert "focus: false" in clear_block
    assert 'activeFocusOnTab: searchField.text !== ""' in clear_block


def test_p1_02_compositor_and_backends_guard_missing_socket_methods():
    compositor = _read("services/Compositor.qml")
    ws_fn = compositor.split("function workspacesForScreen(", 1)[1].split("\n    }", 1)[0]
    assert 'backendId === "hyprland"' in ws_fn
    assert 'typeof activeBackend.workspacesForScreen === "function"' in ws_fn

    win_fn = compositor.split("function allWindowSummaries(", 1)[1].split("\n    }", 1)[0]
    assert 'backendId !== "hyprland"' in win_fn
    assert 'backendId !== "niri"' in win_fn
    assert 'typeof activeBackend.allWindowSummaries === "function"' in win_fn

    for backend in ("services/compositor/HyprBackend.qml", "services/compositor/NiriBackend.qml"):
        src = _read(backend)
        assert "function workspacesForScreen(screen: var): var" in src, backend
        assert "function allWindowSummaries(): var" in src, backend


def test_p2_01_bar_guards_null_popouts():
    bar = _read("modules/bar/Bar.qml")
    for fn_name in (
        "function resetPopout(",
        "function openPopout(",
        "function togglePopout(",
        "function syncPluginPopoutState(",
        "function checkPopoutAt(",
    ):
        block = bar.split(fn_name, 1)[1].split("\n    }", 1)[0]
        assert "popouts" in block
        assert ("!popouts" in block) or ("popouts &&" in block), f"{fn_name} missing null popouts guard"


def test_p2_05_launcher_settings_removes_dead_wallpaper_strip_controls_compatibly():
    settings = _read("modules/controlcenter/launcher/Settings.qml")
    for dead_key in ("maxWallpapers", "useFuzzy.wallpapers", "wallpaperWidth", "wallpaperHeight"):
        assert dead_key not in settings, f"Dead setting {dead_key} still exposed in Launcher Settings.qml"

    # Backward compatibility with existing shell.json / LauncherConfig.qml preserved.
    defaults = json.loads(_read("config/shell.default.json"))
    assert defaults["launcher"]["maxWallpapers"] == 9
    assert defaults["launcher"]["useFuzzy"]["wallpapers"] is True
    assert defaults["launcher"]["sizes"]["wallpaperWidth"] == 280
    assert defaults["launcher"]["sizes"]["wallpaperHeight"] == 200

    cfg = _read("config/LauncherConfig.qml")
    for prop in ("property int maxWallpapers:", "property bool wallpapers:", "property int wallpaperWidth:", "property int wallpaperHeight:"):
        assert prop in cfg

    custom_js = _read("services/customisation.js")
    for excluded_key in ('"launcher.maxWallpapers"', '"launcher.sizes.wallpaperWidth"', '"launcher.sizes.wallpaperHeight"'):
        assert excluded_key in custom_js


# ── Live Offscreen Quickshell Behavioral Tests ────────────────────────────────


@requires_qs
def test_qs_p1_01_interactive_enable_never_steals_text_input_focus(tmp_path: Path):
    """Enabling a sibling Interactive (disabled: !field.text) on the 1st typed
    character must leave activeFocus on the text field so typing completes."""
    root, xdg = _prep_shell_copy(tmp_path)
    harness = """import QtQuick
import QtTest
import Quickshell
import qs.components
import qs.components.controls
import qs.services

ShellRoot {
    id: root
    Window {
        id: win
        visible: true
        width: 480
        height: 160
        Item {
            id: container
            anchors.fill: parent
            StyledTextField {
                id: field
                anchors.left: parent.left
                anchors.right: clearWrap.left
                anchors.verticalCenter: parent.verticalCenter
            }
            Item {
                id: clearWrap
                width: 32
                height: 32
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                Interactive {
                    id: clearBtn
                    disabled: !field.text
                    function onClicked(): void {
                        field.text = "";
                        field.forceActiveFocus();
                    }
                }
            }
        }
        TestCase {
            id: tc
            name: "InteractiveFocusStealProbe"
            when: false
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            win.requestActivate();
            field.forceActiveFocus();
            typeStep.start();
        }
    }

    Timer {
        id: typeStep
        interval: 80
        running: false
        repeat: false
        onTriggered: {
            const word = "firefox";
            for (let i = 0; i < word.length; i++)
                tc.keyClick(word.toUpperCase().charCodeAt(i), Qt.NoModifier, 0);
            const afterTyping = {
                text: field.text,
                fieldFocused: field.activeFocus,
                clearFocused: clearBtn.activeFocus,
                clearDisabled: clearBtn.disabled
            };
            tc.mouseClick(clearBtn, clearBtn.width / 2, clearBtn.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
            const afterClearClick = {
                text: field.text,
                fieldFocused: field.activeFocus,
                clearDisabled: clearBtn.disabled,
                keyboardMode: FocusMode.keyboard
            };
            console.log("P1_01_PROBE " + JSON.stringify({ afterTyping, afterClearClick }));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    line = next((l for l in out.splitlines() if "P1_01_PROBE " in l), "")
    assert line, out
    data = json.loads(line.split("P1_01_PROBE ", 1)[1])
    assert data["afterTyping"]["text"] == "firefox", data
    assert data["afterTyping"]["fieldFocused"] is True, data
    assert data["afterTyping"]["clearFocused"] is False, data
    assert data["afterTyping"]["clearDisabled"] is False, data
    assert data["afterClearClick"]["text"] == "", data
    assert data["afterClearClick"]["fieldFocused"] is True, data
    assert data["afterClearClick"]["clearDisabled"] is True, data


@requires_qs
def test_qs_p1_02_and_p2_01_compositor_and_bar_null_popouts_without_socket(tmp_path: Path):
    """Without HYPRLAND_INSTANCE_SIGNATURE/NIRI_SOCKET (with XDG_CURRENT_DESKTOP=Hyprland),
    Compositor.workspacesForScreen / allWindowSummaries and Bar with popouts: null
    must execute cleanly with zero TypeError."""
    root, xdg = _prep_shell_copy(tmp_path)
    harness = """import QtQuick
import Quickshell
import qs.services
import qs.config
import qs.modules.bar as BarMod

ShellRoot {
    id: root
    readonly property var specs: Config.bar.barsFor("")

    Window {
        id: win
        visible: true
        width: 1280
        height: 80
        BarMod.Bar {
            id: bar
            anchors.fill: parent
            screen: Quickshell.screens[0]
            visibilities: null
            popouts: null
            spec: root.specs[0]
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            const ws = Compositor.workspacesForScreen(Quickshell.screens[0]);
            const wins = Compositor.allWindowSummaries();
            bar.resetPopout();
            bar.openPopout("clock", bar, "hover");
            bar.togglePopout("clock", bar, "click");
            bar.syncPluginPopoutState();
            bar.checkPopoutAt(10, 10);
            console.log("P1_02_P2_01_PROBE " + JSON.stringify({
                backendId: Compositor.backendId,
                isHyprland: Compositor.isHyprland,
                wsIsArray: Array.isArray(ws),
                winsIsArray: Array.isArray(wins)
            }));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(
        root,
        xdg,
        tmp_path,
        harness,
        extra_env={
            "XDG_CURRENT_DESKTOP": "Hyprland",
            "HYPRLAND_INSTANCE_SIGNATURE": "",
            "NIRI_SOCKET": "",
        },
    )
    line = next((l for l in out.splitlines() if "P1_02_P2_01_PROBE " in l), "")
    assert line, out
    data = json.loads(line.split("P1_02_P2_01_PROBE ", 1)[1])
    assert data["isHyprland"] is False, data
    assert data["wsIsArray"] is True, data
    assert data["winsIsArray"] is True, data
