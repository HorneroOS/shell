"""Live hardware 1.14.0-2 micro-polish regressions (hornero.local, 2026-12-02):

1. HourlyChart ScrollBar anchor warning: T.ScrollBar.horizontal is already
   parented to the Flickable (`flick`); setting `parent: root` alongside
   `anchors.*: root.*` triggered `Cannot anchor to an item that isn't a
   parent or sibling` 3x per session.
2. BluetoothState & DisplaysPane FileView warnings: optional runtime state
   files (`request-current.json`, `pending-rollback.json`) are expected to be
   absent normally and must set `printErrors: false`.
3. Performance 32-core grid clipping: `CORES · 32` clipped cores 25..31 past
   the right edge of the CPU panel; per-core columns must dynamically fit
   inside the available width and thin out index labels cleanly above 24 cores.
4. Weather `02 · CONDITIONS` Sunrise/Sunset elision: columns 1 and 2 were
   squeezed (`5:...`, `7:5...`) while column 3 absorbed spare width; equal
   column allocation prevents Sunrise/Sunset elision in both dark and light
   themes.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ---------- Static contract checks ----------

def test_hourly_chart_scrollbar_anchors_to_parent_flickable():
    src = _read("modules/dashboard/weather/HourlyChart.qml")
    bar_start = src.index("T.ScrollBar.horizontal: T.ScrollBar {")
    bar_block = src[bar_start:src.index("background: Rectangle", bar_start)]
    assert "parent: root" not in bar_block
    assert "root.left" not in bar_block
    assert "root.right" not in bar_block
    assert "root.bottom" not in bar_block
    assert "anchors.left: parent.left" in bar_block
    assert "anchors.right: parent.right" in bar_block
    assert "anchors.bottom: parent.bottom" in bar_block


@pytest.mark.parametrize(
    "rel,anchor",
    [
        ("modules/controlcenter/state/BluetoothState.qml", "pairingRequestView: FileView {"),
        ("modules/controlcenter/displays/DisplaysPane.qml", "id: recoveryCheckFile"),
    ],
)
def test_controlcenter_optional_fileviews_disable_error_printing(rel: str, anchor: str):
    src = _read(rel)
    idx = src.index(anchor)
    block = src[idx:idx + 280]
    assert "printErrors: false" in block, f"{rel} ({anchor}) missing printErrors: false"


def test_performance_32core_dynamic_fitting_formula():
    src = _read("modules/dashboard/Performance.qml")
    assert "id: coresColumn" in src
    assert "id: coresRow" in src
    assert "readonly property int coreCount: SystemUsage.cpuCores.length" in src
    assert "readonly property bool compactCores:" in src
    assert "readonly property real coreGap:" in src
    assert "readonly property real coreBarWidth:" in src
    assert "readonly property int labelStep:" in src
    assert "segmentLength: coresRow.coreBarWidth" in src
    assert "visible: core.showLabel" in src


def test_weather_conditions_grid_gives_equal_column_widths():
    src = _read("modules/dashboard/Weather.qml")
    cond_start = src.index("id: condBody")
    cond_end = src.index("Instruments.Frame {", cond_start)
    cond_block = src[cond_start:cond_end]
    assert cond_block.count("Instruments.Readout {") == 6
    assert cond_block.count("Layout.preferredWidth: 1") == 6
    assert cond_block.count("Layout.fillWidth: true") >= 7  # GridLayout + 6 Readouts


# ---------- Offscreen Quickshell verification ----------

def _run_custom_scene(tmp_path: Path, shell_qml: str, theme: str = "hornero-signal-night") -> str:
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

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

    cfg = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
    cfg["appearance"]["theme"] = theme
    cfg["services"]["weatherLocation"] = ""
    cfg["services"]["useTwelveHourClock"] = True
    (xdg / "config" / "hornero" / "shell.json").write_text(json.dumps(cfg), encoding="utf-8")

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
    assert proc.returncode == 0, f"qs exited with {proc.returncode}:\n{combined[-2500:]}"
    return combined


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
@pytest.mark.parametrize("theme", ["hornero-signal-night", "hornero-signal-day"])
def test_offscreen_hourly_chart_fileviews_32cores_and_weather_sunrise(tmp_path, theme):
    scene = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.dashboard as Dash
import qs.modules.dashboard.weather as DashWeather
import qs.modules.controlcenter as Cc
import qs.modules.controlcenter.state as CcState
import qs.modules.controlcenter.displays as CcDisplays

ShellRoot {
    id: harness

    function makeEntries(count) {
        const out = [];
        for (let i = 0; i < count; i++) {
            out.push({ hour: i % 24, tempC: 18 + (i % 5), tempF: 64 + (i % 9), weatherCode: 0, icon: "sun", precipProb: 0, windSpeed: 10 });
        }
        return out;
    }

    function makeCores(count) {
        const out = [];
        for (let i = 0; i < count; i++)
            out.push((i % 10) / 10.0);
        return out;
    }

    function findItem(rootItem, pred) {
        if (!rootItem)
            return null;
        if (pred(rootItem))
            return rootItem;
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = findItem(kids[i], pred);
            if (found)
                return found;
        }
        return null;
    }

    function collectTexts(rootItem, out) {
        if (!rootItem)
            return;
        if (rootItem.hasOwnProperty("text") && rootItem.hasOwnProperty("truncated")) {
            out.push(rootItem);
        }
        const kids = rootItem.children || [];
        for (let i = 0; i < kids.length; i++)
            collectTexts(kids[i], out);
    }

    function seedData(coreCount, sunriseIso) {
        SystemUsage.refCount = 0;
        if (Config.services.weatherLocation !== "La Plata")
            Config.services.weatherLocation = "La Plata";
        Weather._requestGeneration += 1;
        Weather.lastFetchMs = Date.now();
        Weather.loading = false;
        Config.services.useTwelveHourClock = true;
        Weather.city = "La Plata";
        Weather.cc = {
            tempC: 20, tempF: 68, feelsLikeC: 19, feelsLikeF: 66,
            humidity: 85, windSpeed: 17, weatherCode: 0,
            sunrise: sunriseIso,
            sunset: "2026-12-02T19:51:00"
        };
        Weather.forecast = [{ date: "2026-12-02", icon: "sun", maxTempC: 21, minTempC: 13, maxTempF: 70, minTempF: 55, weatherCode: 0 }];
        Weather.hourlyForecast = makeEntries(24);
        SystemUsage.cpuCores = makeCores(coreCount);
    }

    Window {
        id: win

        visible: true
        width: 1200
        height: 900

        Cc.Session {
            id: ccSession

            root: win
        }

        CcState.BluetoothState { id: btState }

        CcDisplays.DisplaysPane {
            id: displaysPane

            session: ccSession
            width: 800
            height: 600
        }

        DashWeather.HourlyChart {
            id: chart
            width: 560
            entries: harness.makeEntries(24)
        }

        Dash.Performance {
            id: perf
            width: 968
            height: 760
        }

        Dash.Weather {
            id: weatherTab
            width: 968
        }
    }

    property int phase: 0

    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: {
            harness.phase += 1;
            if (harness.phase === 1) {
                harness.seedData(32, "2026-12-02T05:31:00");
            } else if (harness.phase === 2) {
                // Verify 32-core layout inside Performance
                const core31 = harness.findItem(perf, it => (it.Accessible && it.Accessible.name && it.Accessible.name.indexOf("Core 31 ") === 0));
                const coresParent = core31 ? core31.parent : null;
                const coresCol = coresParent ? coresParent.parent : null;
                const fits32 = !!core31 && !!coresParent && !!coresCol && (core31.x + core31.width <= coresCol.width + 0.5) && (coresParent.implicitWidth <= coresCol.width + 0.5);

                // Count visible core labels for 32 cores (should be sparse: 0,4,8,12,16,20,24,28,31 = 9)
                let visibleCoreLabels = 0;
                if (coresParent) {
                    const cols = coresParent.children || [];
                    for (let i = 0; i < cols.length; i++) {
                        const kids = cols[i].children || [];
                        for (let j = 0; j < kids.length; j++) {
                            if (kids[j].hasOwnProperty("text") && kids[j].visible)
                                visibleCoreLabels++;
                        }
                    }
                }

                // Verify Weather Sunrise / Sunset not truncated
                const texts = [];
                harness.collectTexts(weatherTab, texts);
                let sunriseOk = false;
                let sunsetOk = false;
                for (let i = 0; i < texts.length; i++) {
                    if (texts[i].text === Weather.sunrise && Weather.sunrise.indexOf("5:31") === 0)
                        sunriseOk = !texts[i].truncated && texts[i].width >= texts[i].implicitWidth - 0.5;
                    if (texts[i].text === Weather.sunset && Weather.sunset.indexOf("7:51") === 0)
                        sunsetOk = !texts[i].truncated && texts[i].width >= texts[i].implicitWidth - 0.5;
                }

                console.info("PROBE32 fits=" + fits32 + " labels=" + visibleCoreLabels + " sunriseOk=" + sunriseOk + " sunsetOk=" + sunsetOk + " sr=" + Weather.sunrise + " ss=" + Weather.sunset);

                // Also verify 16-core layout keeps full labels & 14px bars, and 12:45 PM sunrise
                harness.seedData(16, "2026-12-02T12:45:00");
            } else if (harness.phase >= 4) {
                const core15 = harness.findItem(perf, it => (it.Accessible && it.Accessible.name && it.Accessible.name.indexOf("Core 15 ") === 0));
                const coresParent16 = core15 ? core15.parent : null;
                let labels16 = 0;
                if (coresParent16) {
                    const cols = coresParent16.children || [];
                    for (let i = 0; i < cols.length; i++) {
                        const kids = cols[i].children || [];
                        for (let j = 0; j < kids.length; j++) {
                            if (kids[j].hasOwnProperty("text") && kids[j].visible)
                                labels16++;
                        }
                    }
                }
                const texts = [];
                harness.collectTexts(weatherTab, texts);
                let noonSunriseOk = false;
                for (let i = 0; i < texts.length; i++) {
                    if (texts[i].text === Weather.sunrise && Weather.sunrise.indexOf("12:45") === 0)
                        noonSunriseOk = !texts[i].truncated && texts[i].width >= texts[i].implicitWidth - 0.5;
                }
                console.info("PROBE16 labels16=" + labels16 + " noonSunriseOk=" + noonSunriseOk + " sr=" + Weather.sunrise + " dp=" + (typeof displaysPane !== "undefined" && displaysPane !== null));
                Qt.quit();
            }
        }
    }
}
"""
    log = _run_custom_scene(tmp_path, scene, theme=theme)
    assert "Cannot anchor to an item that isn't a parent or sibling" not in log, f"anchor warning leaked:\n{log[-2500:]}"
    assert "Required property" not in log, f"uninitialized required property in log:\n{log[-2500:]}"
    assert "request-current.json" not in log, f"BluetoothState FileView warning leaked:\n{log[-2500:]}"
    assert "pending-rollback.json" not in log, f"DisplaysPane FileView warning leaked:\n{log[-2500:]}"
    assert "PROBE32 fits=true labels=9 sunriseOk=true sunsetOk=true" in log, f"32-core/weather probe failed:\n{log[-2500:]}"
    assert "PROBE16 labels16=16 noonSunriseOk=true" in log and "dp=true" in log, f"16-core/noon/displays probe failed:\n{log[-2500:]}"
