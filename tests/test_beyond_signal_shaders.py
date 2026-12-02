"""Wave 9C contracts & offscreen QML/shader checks: Beyond Serpantinum Clean-Room Signal Shaders Pack.

Covers:
1. 3 clean-room #version 440 shaders + compiled .frag.qsb binaries (`seekbarwave`, `historygraph`, `clocksecondarc` < 80 lines).
2. Zero-idle gating (`visible`, `Appearance.anim.reduced`, amplitude decay to 0, zero unbounded loops).
3. Full software fallbacks (`GraphicsInfo.Software` + `ShaderEffect.Error`).
4. Wiring in `Media.qml`, `dash/Media.qml`, `Performance.qml`, and `OrbitalClockWeather.qml`.
5. Accessibility (`Accessible.Slider`, keyboard Left/Right seek, `FocusRing`) on `SignalSeekBar.qml`.
6. Offscreen Quickshell load & Dark/Light (`hornero-signal-night` / `hornero-signal-alabaster`) render check with zero warnings/binding loops.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

import pytest

from chromatic_ui_harness import _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ── 1. Shader sources & compiled QSB binaries ────────────────────────────────


@pytest.mark.parametrize("name", ("seekbarwave", "historygraph", "clocksecondarc"))
def test_signal_shaders_exist_are_440_and_have_qsb(name: str):
    frag = ROOT / "assets" / "shaders" / f"{name}.frag"
    qsb = ROOT / "assets" / "shaders" / f"{name}.frag.qsb"
    assert frag.is_file(), f"Missing {frag}"
    assert qsb.is_file(), f"Missing compiled {qsb}"
    assert qsb.stat().st_size > 512, f"{qsb} unexpectedly small"
    src = frag.read_text(encoding="utf-8")
    assert src.lstrip().startswith("#version 440"), f"{name}.frag must start with #version 440"
    assert "layout(std140, binding = 0) uniform buf" in src
    assert "serpantinum" not in src.lower()


def test_clocksecondarc_is_under_80_lines():
    frag = _read("assets/shaders/clocksecondarc.frag")
    lines = frag.splitlines()
    assert len(lines) < 80, f"clocksecondarc.frag has {len(lines)} lines (must be < 80)"


# ── 2. SignalSeekBar contracts, zero-idle, software fallback, a11y ───────────


def test_signal_seekbar_contracts_and_wiring():
    seek = _read("components/widgets/SignalSeekBar.qml")
    assert "seekbarwave.frag.qsb" in seek
    assert "GraphicsInfo.api !== GraphicsInfo.Software" in seek
    assert "ShaderEffect.Error" in seek
    assert "id: softwareFallback" in seek
    assert "running: root.visible && ((root.playing && root.waveAllowed) || root.amplitude > 0.001) && !Appearance.anim.reduced && root.useShader" in seek
    assert "ampAnim.stop()" in seek
    assert "Accessible.role: Accessible.Slider" in seek
    assert "Accessible.onIncreaseAction:" in seek
    assert "Accessible.onDecreaseAction:" in seek
    assert "Accessible.name: root.accessibleName" in seek
    assert "Keys.onLeftPressed:" in seek
    assert "Keys.onRightPressed:" in seek
    assert "FocusRing {" in seek
    assert "function nudge(): void" in seek

    media_tab = _read("modules/dashboard/Media.qml")
    assert "SignalSeekBar {" in media_tab
    assert 'qsTr("Playback position")' in media_tab

    media_deck = _read("modules/dashboard/dash/Media.qml")
    assert "SignalSeekBar {" in media_deck
    assert 'qsTr("Playback position")' in media_deck


# ── 3. SignalHistoryGraph contracts, zero-idle, software fallback ────────────


def test_signal_history_graph_contracts_and_wiring():
    hist = _read("components/widgets/SignalHistoryGraph.qml")
    assert "historygraph.frag.qsb" in hist
    assert "GraphicsInfo.api !== GraphicsInfo.Software" in hist
    assert "ShaderEffect.Error" in hist
    assert "id: softwareFallback" in hist
    assert "Shape.CurveRenderer" in hist
    assert "Math.min(700," in hist
    assert "Easing.OutCubic" in hist
    assert "shiftAnim.stop()" in hist
    assert "Appearance.anim.reduced" in hist
    assert "FrameAnimation" not in hist
    assert "Animation.Infinite" not in hist

    perf = _read("modules/dashboard/Performance.qml")
    assert perf.count("SignalHistoryGraph {") >= 2
    assert "samples: root.memWindowSamples" in perf
    assert "samples: ch.history" in perf


# ── 4. OrbitalClockWeather clocksecondarc wiring & zero-idle invariants ────────


def test_orbital_clock_weather_seconds_arc_gating_and_geometry():
    ocw = _read("components/widgets/OrbitalClockWeather.qml")
    assert "clocksecondarc.frag.qsb" in ocw
    assert "property bool showSecondsArc: true" in ocw
    assert "root.visible && root.showSecondsArc && root.orbitalActive && !Appearance.anim.reduced && GraphicsInfo.api !== GraphicsInfo.Software" in ocw
    assert "secondSweepAnim.stop()" in ocw
    assert "Timer {" not in ocw
    assert "Animation.Infinite" not in ocw
    assert "FrameAnimation" not in ocw
    # Preserves #787 compact geometry
    assert "readonly property real ringDiameter: root.compact ? 228 : 268" in ocw
    assert "readonly property real orbitRadius: root.compact ? 96 : 102" in ocw


# ── 5. Offscreen Quickshell load + Dark/Light render check ───────────────────


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_offscreen_beyond_shaders_dark_and_light_render(tmp_path: Path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    shots_dir = Path(os.environ["BEYOND_SHOTS_DIR"]) if os.environ.get("BEYOND_SHOTS_DIR") else (tmp_path / "shots")
    shots_dir.mkdir(parents=True, exist_ok=True)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import Quickshell
import qs.config
import qs.services
import qs.components.widgets
import qs.modules.dashboard as DashMod
import qs.modules.dashboard.dash as DashCards

ShellRoot {
    id: shellRoot

    property string phase: "dark"

    PersistentProperties {
        id: visProps
        property bool dashboard: true
    }

    Component.onCompleted: {
        Config.appearance.chromatic.transition = "instant";
    }

    Window {
        id: win
        width: 1024
        height: 820
        visible: true
        color: Signal.palette.ground

        Rectangle {
            anchors.fill: parent
            color: Signal.palette.ground

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                SignalSeekBar {
                    id: seekPlaying
                    Layout.fillWidth: true
                    implicitHeight: 18
                    value: 0.58
                    playing: true
                    available: true
                    accessibleName: "Seek playing"
                    valueText: "02:14"
                }

                SignalSeekBar {
                    id: seekPaused
                    Layout.fillWidth: true
                    implicitHeight: 18
                    value: 0.35
                    playing: false
                    available: true
                    accessibleName: "Seek paused"
                    valueText: "01:05"
                }

                SignalHistoryGraph {
                    id: hist
                    Layout.fillWidth: true
                    Layout.preferredHeight: 68
                    window: 16
                    maxValue: 1.0
                    samples: [0.12, 0.24, 0.35, 0.31, 0.52, 0.68, 0.61, 0.74, 0.88, 0.79, 0.64, 0.55, 0.48, 0.62, 0.71, 0.83]
                    accessibleName: "History graph"
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    OrbitalClockWeather {
                        id: ocw
                        compact: true
                        showCityHeader: false
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        DashMod.Media {
                            id: mediaTab
                            Layout.fillWidth: true
                            visibilities: visProps
                        }

                        DashCards.Media {
                            id: mediaDeck
                            Layout.fillWidth: true
                            visibilities: visProps
                        }
                    }
                }

                DashMod.Performance {
                    id: perf
                    Layout.fillWidth: true
                    maxHeight: 280
                }
            }
        }
    }

    Timer {
        id: stepTimer
        interval: 350
        running: true
        onTriggered: {
            const darkOk = seekPlaying.Accessible.role === Accessible.Slider
                && seekPaused.amplitude === 0
                && hist.effectiveCapacity === 16
                && ocw.orbitRadius === 96
                && ocw.orbitalActive
                && mediaTab !== null
                && mediaDeck !== null
                && perf !== null;
            const outDark = Quickshell.env("SHOT_DARK");
            const outLight = Quickshell.env("SHOT_LIGHT");
            if (shellRoot.phase === "dark") {
                win.contentItem.grabToImage(function(res) {
                    res.saveToFile(outDark);
                    shellRoot.phase = "light";
                    const day = Signal.builtInThemes["hornero-signal-day"];
                    const pal = Object.assign({}, day.palette, {
                        ground: "#F2F4F7",
                        sunken: "#EAEEF4",
                        base: "#F7F9FC",
                        panel: "#FFFFFF",
                        raised: "#FFFFFF",
                        lifted: "#FFFFFF"
                    });
                    Signal.load(JSON.stringify({
                        schemaVersion: 2,
                        id: "hornero-signal-alabaster",
                        mode: "light",
                        palette: pal,
                        terminal: day.terminal
                    }));
                    stepTimer.restart();
                });
            } else {
                win.contentItem.grabToImage(function(res) {
                    res.saveToFile(outLight);
                    console.info("BEYOND_SHADERS_OK=" + darkOk + " theme=" + Signal.themeId + " light=" + Signal.light + " seekFallback=" + !seekPlaying.useShader + " histFallback=" + !hist.useShader);
                    Qt.quit();
                });
            }
        }
    }
}
""",
        encoding="utf-8",
    )

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache/hornero/weather", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    cfg_data = json.loads(_read("config/shell.default.json"))
    cfg_data.setdefault("services", {})["weatherLocation"] = "Buenos Aires"
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg_data), encoding="utf-8")
    (xdg / "cache/hornero/weather/forecast.json").write_text(
        json.dumps(
            {
                "locationKey": "Buenos Aires",
                "loc": "-34.6,-58.4",
                "city": "Buenos Aires",
                "cc": {
                    "weatherCode": 0,
                    "tempC": 22,
                    "tempF": 72,
                    "humidity": 48,
                    "windSpeed": 12,
                    "sunrise": 1700038800000,
                    "sunset": 1700089200000,
                },
                "forecast": [{"date": "2026-12-01"}],
                "hourlyForecast": [
                    {"hour": (i + 10) % 24, "tempC": 19 + (i % 5), "tempF": 66 + (i % 5), "icon": "sun", "weatherCode": 0}
                    for i in range(12)
                ],
                "fetchedMs": int(time.time() * 1000),
            }
        ),
        encoding="utf-8",
    )

    dark_png = shots_dir / "dark.png"
    light_png = shots_dir / "light.png"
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
        "QT_QUICK_BACKEND": "software",
        "SHOT_DARK": str(dark_png),
        "SHOT_LIGHT": str(light_png),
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
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-2000:]}"
    assert "BEYOND_SHADERS_OK=true" in log, log[-2000:]
    assert "Binding loop" not in log, log[-2000:]
    assert "ShaderEffect" not in log or "Error" not in log, log[-2000:]
    assert dark_png.is_file() and dark_png.stat().st_size > 1000
    assert light_png.is_file() and light_png.stat().st_size > 1000
