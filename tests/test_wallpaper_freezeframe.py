"""Tests for clean-room Wallpaper Freeze-Frame Anti-Flicker (Wave 8A-2)."""

import json
import os
import re
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _write_solid_png(path: Path, width: int, height: int, rgba: tuple[int, int, int, int]) -> None:
    raw_row = b"\x00" + bytes(rgba) * width
    raw = raw_row * height

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def test_wallpaper_freezeframe_contract_and_idle_safety():
    wp = _read("modules/background/Wallpaper.qml")

    # Outgoing frame held frozen above incoming until ShaderEffectSource textures settle.
    assert "oldItem.z = 1;" in wp
    assert "nextItem.z = 0;" in wp
    assert "item.z = -1;" in wp
    assert "property bool frameReady: false" in wp
    assert "property bool _settling: true" in wp
    assert "property bool _stopped: false" in wp
    assert "opacity: fx.frameReady ? 1 : 0" in wp
    assert "hideSource: fx.frameReady" in wp
    assert "live: !fx._stopped && (!fx.frameReady || fx.liveFrom)" in wp
    assert "live: !fx._stopped && (!fx.frameReady || fx.liveTo)" in wp
    assert "running: fx.frameReady && !fx._stopped" in wp
    assert "FrameAnimation {" in wp
    assert "running: fx._settling && !fx._stopped && !Appearance.anim.reduced" in wp

    # Clean teardown on interruption or completion: zero orphaned textures/timers/pixmaps.
    assert "fromTex.live = false;" in wp
    assert "toTex.live = false;" in wp
    assert "fromTex.sourceItem = null;" in wp
    assert "toTex.sourceItem = null;" in wp
    assert "cache: false" in wp
    assert "property bool _destroyed: false" in wp


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
@pytest.mark.parametrize("reduced", [False, True], ids=["balanced", "reduced"])
def test_wallpaper_freezeframe_offscreen_switches_and_interruption(tmp_path, reduced):
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    walls = tmp_path / "walls"
    walls.mkdir()
    img_a = walls / "wallA.png"
    img_b = walls / "wallB.png"
    img_c = walls / "wallC.png"
    img_bad = walls / "broken.png"
    _write_solid_png(img_a, 64, 64, (20, 40, 80, 255))
    _write_solid_png(img_b, 64, 64, (120, 60, 40, 255))
    _write_solid_png(img_c, 64, 64, (40, 140, 90, 255))
    img_bad.write_bytes(b"not-a-valid-png")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    harness = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.modules.background

ShellRoot {
    Window {
        visible: true
        width: 320
        height: 180
        color: "#000000"

        Wallpaper {
            id: wp
            anchors.fill: parent
            source: "__IMG_A__"
        }
    }

    property string phase: "waitA"
    property int ticksInPhase: 0
    property bool sawSettledFirst: false
    property bool sawActiveFxB: false
    property bool sawInterruptToC: false
    property bool sawRejectedBroken: false

    Timer {
        id: driver
        interval: 40
        repeat: true
        running: true
        onTriggered: {
            ticksInPhase += 1;
            if (phase === "waitA") {
                if (wp.current && wp.current.path === "__IMG_A__" && wp.activeTransition === null && wp.pending === null) {
                    sawSettledFirst = true;
                    phase = "waitFxB";
                    ticksInPhase = 0;
                    wp.source = "__IMG_B__";
                }
            } else if (phase === "waitFxB") {
                if (wp.activeTransition !== null && wp.current && wp.current.path === "__IMG_B__") {
                    sawActiveFxB = true;
                    wp.source = "__IMG_C__";
                    sawInterruptToC = true;
                    phase = "waitC";
                    ticksInPhase = 0;
                }
            } else if (phase === "waitC") {
                if (wp.current && wp.current.path === "__IMG_C__" && wp.activeTransition === null && wp.pending === null && wp.outgoingItem === null) {
                    phase = "testBroken";
                    ticksInPhase = 0;
                    wp.source = "__IMG_BAD__";
                }
            } else if (phase === "testBroken") {
                if (ticksInPhase >= 4 && wp.pending === null && wp.current && wp.current.path === "__IMG_C__" && wp.activeTransition === null && wp.outgoingItem === null) {
                    sawRejectedBroken = true;
                    driver.stop();
                    console.info(
                        "FREEZEOK first=" + sawSettledFirst
                        + " fxB=" + sawActiveFxB
                        + " intC=" + sawInterruptToC
                        + " rejBad=" + sawRejectedBroken
                        + " cur=" + wp.current.path
                        + " pending=" + (wp.pending !== null)
                        + " activeFx=" + (wp.activeTransition !== null)
                        + " outgoing=" + (wp.outgoingItem !== null)
                    );
                    Qt.quit();
                }
            }
            if (ticksInPhase > 150) {
                driver.stop();
                console.error("TIMEOUT phase=" + phase + " cur=" + (wp.current ? wp.current.path : "null") + " pending=" + (wp.pending ? wp.pending.path : "null") + " fx=" + (wp.activeTransition !== null));
                Qt.quit();
            }
        }
    }
}
"""
    harness = (
        harness.replace("__IMG_A__", str(img_a))
        .replace("__IMG_B__", str(img_b))
        .replace("__IMG_C__", str(img_c))
        .replace("__IMG_BAD__", str(img_bad))
    )
    (root / "shell.qml").write_text(harness, encoding="utf-8")

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    cfg = json.loads((ROOT / "config" / "shell.default.json").read_text())
    cfg["background"]["wallpaperTransitionMs"] = 500
    if reduced:
        cfg["appearance"]["reducedMotion"] = True
    (xdg / "config" / "hornero" / "shell.json").write_text(json.dumps(cfg))

    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"), "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"), "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"), "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True, text=True, timeout=90, env=env, cwd=tmp_path)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, f"qs exited with {proc.returncode}:\n{log[-2500:]}"
    expected = (
        f"FREEZEOK first=true fxB=true intC=true rejBad=true cur={img_c} pending=false activeFx=false outgoing=false"
    )
    assert expected in log, f"unexpected wallpaper freeze-frame trace:\n{log[-2500:]}"
    assert "Cannot create a component in an invalid context" not in log
    assert "Cannot set context object on invalid context" not in log
    assert "Binding loop" not in log
