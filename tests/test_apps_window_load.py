"""Hornero Apps window load contract.

Verifies that IconTextButton declares `property bool disabled` (matching
TextButton) so VeaselSpotlightCard.qml and AppsWindow.qml compile and open
cleanly via AppsStore.open("").
"""
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tests.e2e.conftest import _strip_panel_windows  # noqa: E402

QS = shutil.which("qs")
DBUS_RUN_SESSION = shutil.which("dbus-run-session")


def _find_qt6_qmllint() -> str | None:
    for cand in ("/usr/lib/qt6/bin/qmllint", shutil.which("qmllint") or ""):
        if not cand or not Path(cand).is_file():
            continue
        ver = subprocess.run([cand, "--version"], capture_output=True, text=True, timeout=10)
        if not ver.stdout.strip().startswith("qmllint 1.0"):
            return cand
    return None


QT6_QMLLINT = _find_qt6_qmllint()


def test_icontextbutton_declares_disabled_matching_textbutton():
    src = (ROOT / "components" / "controls" / "IconTextButton.qml").read_text(encoding="utf-8")
    assert re.search(r"^\s*property bool disabled\b", src, re.M), (
        "IconTextButton.qml must declare `property bool disabled`"
    )
    assert "root.disabled ? Signal.palette.sunken" in src
    assert "color: root.disabled ? Signal.palette.inkMuted : (root.internalChecked ? root.activeOnColour : root.inactiveOnColour)" in src
    assert "disabled: root.disabled" in src


def test_veasel_spotlight_card_and_apps_window_use_supported_icontextbutton_props():
    card = (ROOT / "modules" / "apps" / "VeaselSpotlightCard.qml").read_text(encoding="utf-8")
    featured = (ROOT / "modules" / "apps" / "FeaturedProjectsSpotlight.qml").read_text(encoding="utf-8")
    win = (ROOT / "modules" / "apps" / "AppsWindow.qml").read_text(encoding="utf-8")
    assert "IconTextButton {" in card
    assert "disabled: AppsStore.busy" in card
    assert 'Qt.openUrlExternally("https://veasel.dev")' in card
    assert "IconTextButton {" in featured
    assert "disabled: AppsStore.busy" in featured
    assert 'AppsStore.appById("veasel-desktop")' in featured
    assert 'AppsStore.appById("veasel-code")' in featured
    assert 'AppsStore.appById("witty")' in featured
    assert 'AppsStore.selectApp("witty")' in featured
    assert 'Qt.openUrlExternally("https://veasel.dev")' in featured
    assert 'Qt.openUrlExternally("https://witty-terminal.github.io")' in featured
    assert "columns: root.width >= 820 ? 2 : 1" in featured
    assert "FeaturedProjectsSpotlight {" in win
    assert "VeaselSpotlightCard {" in win


@pytest.mark.skipif(QT6_QMLLINT is None, reason="NOT RUN: Qt6 qmllint not installed")
def test_apps_and_icontextbutton_pass_qt6_qmllint():
    files = sorted(str(p) for p in (ROOT / "modules" / "apps").glob("*.qml"))
    files.append(str(ROOT / "components" / "controls" / "IconTextButton.qml"))
    proc = subprocess.run([QT6_QMLLINT, *files], capture_output=True, text=True, timeout=30)
    combined = proc.stdout + "\n" + proc.stderr
    errors = [line for line in combined.splitlines() if re.match(r"^(?:Error:|.*\[syntax\])", line)]
    assert not errors, "Qt6 qmllint errors:\n" + "\n".join(errors)


@pytest.mark.skipif(not (QS and DBUS_RUN_SESSION), reason="NOT RUN: quickshell (qs) and dbus-run-session required")
def test_apps_store_open_loads_apps_window_in_offscreen_quickshell(tmp_path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(
        """import QtQuick
import Quickshell
import qs.modules.apps

ShellRoot {
    Item {
        id: host
        width: 900
        height: 600

        FeaturedProjectsSpotlight {
            id: spotlight
            width: 900
        }
    }

    Timer {
        interval: 100
        running: true
        onTriggered: {
            function collectTexts(item, out) {
                if (!item)
                    return;
                if (typeof item.text === "string" && item.text.length > 0)
                    out.push(item.text);
                if (typeof item.label === "string" && item.label.length > 0)
                    out.push(item.label);
                const kids = item.children || [];
                for (let i = 0; i < kids.length; i++)
                    collectTexts(kids[i], out);
            }
            const texts = [];
            collectTexts(spotlight, texts);
            const joined = texts.join("|");
            AppsStore.open("");
            console.info("APPS_OPENED=" + AppsStore.opened + " VIEW=" + AppsStore.currentView);
            console.info("SPOTLIGHT_VEASEL=" + (joined.indexOf("Veasel Code & Veasel Desktop") >= 0 && joined.indexOf("veasel.dev") >= 0));
            console.info("SPOTLIGHT_WITTY=" + (joined.indexOf("Witty Terminal") >= 0 && joined.indexOf("witty-terminal.github.io") >= 0));
            AppsStore.close();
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
        [DBUS_RUN_SESSION, "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-2000:]}"
    assert "APPS_OPENED=true VIEW=discover" in log, f"AppsWindow failed to open:\n{log[-2000:]}"
    assert "SPOTLIGHT_VEASEL=true" in log, f"FeaturedProjectsSpotlight missing Veasel in offscreen tree:\n{log[-2000:]}"
    assert "SPOTLIGHT_WITTY=true" in log, f"FeaturedProjectsSpotlight missing Witty in offscreen tree:\n{log[-2000:]}"
    for err in (
        "Could not load AppsWindow.qml",
        "Type VeaselSpotlightCard unavailable",
        "Type FeaturedProjectsSpotlight unavailable",
        'Cannot assign to non-existent property "disabled"',
    ):
        assert err not in log, f"Unexpected QML error {err!r} in log:\n{log[-2000:]}"
