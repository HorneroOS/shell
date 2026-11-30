"""OSD choreography, in-place switching, teardown, Reduced Motion & mute cues.

Static contract checks always run; offscreen Quickshell probes load the real
modules/osd/Wrapper.qml and Content.qml when `qs` and `dbus-run-session` are
installed (skipped, never faked, otherwise).
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
QS = shutil.which("qs")
requires_qs = pytest.mark.skipif(
    not QS or shutil.which("dbus-run-session") is None,
    reason="NOT RUN: quickshell (qs) or dbus-run-session is not installed",
)


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_osd_updates_in_place_with_single_retained_loader():
    wrapper = _read("modules/osd/Wrapper.qml")
    assert "function show(channel: string): void" in wrapper
    assert "root.channel = channel;" in wrapper
    assert "timer.restart();" in wrapper
    assert "content.retained = true;" in wrapper
    assert "content.retained = false;" in wrapper
    assert "active: root.shouldBeActive || retained" in wrapper


def test_osd_content_uses_fadeanim_and_non_colour_mute_cues():
    content = _read("modules/osd/Content.qml")
    assert "FadeAnim {" in content
    assert "Icons.getVolumeIcon(root.volume, root.muted)" in content
    assert "Icons.getMicVolumeIcon(root.sourceVolume, root.sourceMuted)" in content
    # Mute changes both glyph and colour (never colour-only).
    assert "channel.muted ? Signal.palette.alert : Signal.palette.inkMuted" in content


@requires_qs
def test_osd_in_place_switching_teardown_reduced_motion_and_mute(tmp_path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.components.motion
import "modules/osd" as Osd

ShellRoot {
    id: shell

    property var report: ({})
    property var initialContentItem: null

    PersistentProperties {
        id: vis
        property bool osd: false
        property bool utilities: false
        reloadableId: "osdProbeVis"
    }

    Window {
        id: win
        width: 320
        height: 360
        visible: true

        Osd.Wrapper {
            id: osd
            screen: win.screen
            visibilities: vis
        }
    }

    function loaderOf(): Loader {
        for (let i = 0; i < osd.children.length; i++) {
            const c = osd.children[i];
            if (c && "retained" in c && "active" in c)
                return c;
        }
        return null;
    }

    function visibleChannels(contentItem): var {
        if (!contentItem)
            return [];
        const out = [];
        const stack = [contentItem];
        while (stack.length > 0) {
            const cur = stack.pop();
            if (!cur)
                continue;
            if ("shown" in cur && "label" in cur && "glyph" in cur && cur.shown)
                out.push({label: cur.label, glyph: cur.glyph, muted: cur.muted});
            for (let i = 0; i < cur.children.length; i++)
                stack.push(cur.children[i]);
        }
        return out;
    }

    property int step: 0
    Timer {
        id: driver
        interval: 80
        running: true
        onTriggered: {
            const ldr = shell.loaderOf();
            if (shell.step === 0) {
                Config.osd.enabled = true;
                Config.osd.enableMicrophone = true;
                Config.osd.hideDelay = 180;
                osd.volume = 0.4;
                osd.muted = false;
                osd.show("out");
                shell.step = 1;
                driver.interval = 90;
                driver.restart();
            } else if (shell.step === 1) {
                shell.initialContentItem = ldr ? ldr.item : null;
                shell.report.afterOut = {
                    active: ldr ? ldr.active : false,
                    hasItem: !!(ldr && ldr.item),
                    channel: osd.channel,
                    channels: shell.visibleChannels(ldr ? ldr.item : null)
                };
                // Rapid repeat + in-place switch to mic without recreating surface.
                osd.volume = 0.65;
                osd.show("out");
                osd.sourceVolume = 0.5;
                osd.sourceMuted = false;
                osd.show("mic");
                shell.step = 2;
                driver.interval = 90;
                driver.restart();
            } else if (shell.step === 2) {
                const sameSurface = ldr && ldr.item === shell.initialContentItem;
                shell.report.afterMic = {
                    sameSurface: sameSurface,
                    channel: osd.channel,
                    channels: shell.visibleChannels(ldr ? ldr.item : null)
                };
                // Mute state cue check (non-colour glyph change).
                osd.muted = true;
                osd.show("out");
                shell.step = 3;
                driver.interval = 90;
                driver.restart();
            } else if (shell.step === 3) {
                shell.report.afterMute = {
                    sameSurface: ldr && ldr.item === shell.initialContentItem,
                    channels: shell.visibleChannels(ldr ? ldr.item : null)
                };
                // Wait past hideDelay + exit animation to verify Loader teardown.
                shell.step = 4;
                driver.interval = 650;
                driver.restart();
            } else if (shell.step === 4) {
                shell.report.afterHide = {
                    osdVisible: vis.osd,
                    retained: ldr ? ldr.retained : true,
                    active: ldr ? ldr.active : true,
                    hasItem: !!(ldr && ldr.item)
                };
                // Reduced Motion: fade <= 90 ms, no morph/scale.
                Config.appearance.reducedMotion = true;
                osd.muted = false;
                osd.show("out");
                shell.step = 5;
                driver.interval = 60;
                driver.restart();
            } else if (shell.step === 5) {
                shell.report.reduced = {
                    morph: Choreography.morph,
                    fadeMs: Choreography.fade,
                    scale: ldr ? ldr.scale : -1,
                    hasItem: !!(ldr && ldr.item)
                };
                console.log("OSD_PROBE " + JSON.stringify(shell.report));
                Qt.quit();
            }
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
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"))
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
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "OSD_PROBE " in ln]
    assert lines, f"osd harness did not report:\n{log[-2500:]}"
    assert "Binding loop detected" not in log, log[-2500:]

    rep = json.loads(lines[-1].split("OSD_PROBE ", 1)[1])
    assert rep["afterOut"]["active"] and rep["afterOut"]["hasItem"]
    assert rep["afterOut"]["channels"] == [{"label": "OUT", "glyph": "volume-2", "muted": False}]
    assert rep["afterMic"]["sameSurface"] is True
    assert rep["afterMic"]["channel"] == "mic"
    assert rep["afterMic"]["channels"] == [{"label": "MIC", "glyph": "microphone", "muted": False}]
    assert rep["afterMute"]["sameSurface"] is True
    assert rep["afterMute"]["channels"] == [{"label": "OUT", "glyph": "volume-3", "muted": True}]
    assert rep["afterHide"] == {"osdVisible": False, "retained": False, "active": False, "hasItem": False}
    assert rep["reduced"]["morph"] is False
    assert rep["reduced"]["fadeMs"] <= 90
    assert rep["reduced"]["scale"] == pytest.approx(1.0)
    assert rep["reduced"]["hasItem"] is True
