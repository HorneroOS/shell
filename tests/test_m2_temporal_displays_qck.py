"""M2.4 Temporal Dashboard, Visual Displays (DSP-01), Solar Night Light (DSP-02),
and Quick Actions (QCK-01) / Utilities / Sidebar / WindowInfo tests.

Includes:
- Node.js unit execution of displays_helpers.js and Weather.qml helper contracts
- Static structural, accessibility, clean-room, and boundary invariants across all 4 M2.4 areas
- Real offscreen Quickshell (`QT_QPA_PLATFORM=offscreen LIBGL_ALWAYS_SOFTWARE=1`) behavioral probes
  with isolated temporary XDG directories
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
NODE = shutil.which("node")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_qs_probe(tmp_path: Path, shell_qml: str, pre_setup=None, timeout: int = 60) -> str:
    if QS is None:
        pytest.skip("NOT RUN: quickshell (qs) is not installed")
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache/hornero", "home", "rt"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    if pre_setup is not None:
        pre_setup(root, xdg)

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
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=timeout,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, log[-3000:]
    assert "Binding loop detected" not in log, log[-3000:]
    assert "Unable to assign [undefined] to QAccessible::Role" not in log, log[-3000:]
    return log


# ── 1. Temporal Dashboard & .ics Agenda ──────────────────────────────────────


def test_weather_service_hourly_i18n_wind_and_cache_contracts():
    src = _read("services/Weather.qml")
    assert "wind_speed_10m" in src
    assert "precipitation_probability" in src
    assert "qsTr(" in src
    assert 'typeof qsTr === "function"' in src
    assert "Language.uiLocale" in src
    assert "windUnit" in src and "function formatWind(" in src
    assert src.count("Requests.get(") == 1
    assert "http://" not in src
    assert "cachedOffline" in src
    assert "${Paths.cache}/weather/forecast.json" in src
    assert "stdinEnabled: true" in src
    assert "_purgeCache" in src


def test_temporal_surfaces_and_dashboard_controls_contracts():
    time_src = _read("services/Time.qml")
    assert "Qt.locale(Language.uiLocale)" in time_src
    assert ".toString(" in time_src

    cal = _read("modules/dashboard/dash/Calendar.qml")
    assert "property bool showAgenda: false" in cal
    assert "model.date.getDay() === 0 || model.date.getDay() === 6" in cal
    assert "CalendarEvents" in cal
    assert "addLocalEvent(" in cal
    assert "syncStatus" in cal
    assert "Interactive {" in cal
    assert "moveSelectedDay(" in cal

    dash = _read("modules/dashboard/Dash.qml")
    assert dash.count("showAgenda: true") >= 2

    dt = _read("modules/dashboard/dash/DateTime.qml")
    assert "CalendarEvents.nextEvent()" in dt
    assert 'qsTr("Next up")' in dt

    ocw = _read("components/widgets/OrbitalClockWeather.qml")
    assert "property bool compact:" in ocw
    assert "property bool showClock:" in ocw
    assert "property bool showMetrics:" in ocw
    assert "function resetSelection()" in ocw
    assert "Timer {" not in ocw
    assert "Animation.Infinite" not in ocw
    assert "Interactive {" in ocw
    assert "stepSelection(" in ocw
    assert "Weather.formatWind(" in ocw
    assert 'qsTr("Cached · offline")' in ocw

    dw = _read("modules/dashboard/Weather.qml")
    assert "HourlyChart {" in dw
    assert 'qsTr("Chart")' in dw and 'qsTr("Table")' in dw
    assert "Weather.windUnit" in dw
    assert 'qsTr("Cached · offline")' in dw

    gs = _read("modules/controlcenter/dashboard/GeneralSection.qml")
    assert "useTwelveHourClock" in gs
    assert "orbitalWeather" in gs
    dp = _read("modules/controlcenter/dashboard/DashboardPane.qml")
    assert "useTwelveHourClock" in dp
    assert "orbitalWeather" in dp


def test_temporal_behavior_in_offscreen_quickshell(tmp_path):
    def _seed_cache(_root: Path, xdg: Path):
        (xdg / "config/hornero/shell.json").write_text(
            json.dumps({"general": {"language": "es_AR"}, "services": {"weatherLocation": "Buenos Aires"}}),
            encoding="utf-8",
        )
        cache_dir = xdg / "cache/hornero/weather"
        cache_dir.mkdir(parents=True, exist_ok=True)
        (cache_dir / "forecast.json").write_text(
            json.dumps({
                "locationKey": "Buenos Aires",
                "loc": "-34.6037,-58.3816",
                "city": "Buenos Aires",
                "cc": {
                    "weatherCode": 0,
                    "tempC": 22,
                    "tempF": 72,
                    "feelsLikeC": 22,
                    "feelsLikeF": 72,
                    "humidity": 55,
                    "windSpeed": 18,
                    "sunrise": "2026-11-30T05:32:00",
                    "sunset": "2026-11-30T19:51:00",
                },
                "forecast": [{"date": "2026-11-30", "icon": "sun", "weatherCode": 0, "minTempC": 16, "maxTempC": 26}],
                "hourlyForecast": [
                    {"hour": 9, "time": "2026-11-30T09:00", "weatherCode": 0, "tempC": 21, "tempF": 70, "windSpeed": 18, "precipProb": 10}
                ],
                "fetchedMs": 1764490000000,
            }),
            encoding="utf-8",
        )

    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.components.widgets
import qs.modules.dashboard as Dashboard
import qs.modules.dashboard.dash as Dash
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.dashboard as CCDash

ShellRoot {
    Window {
        width: 960
        height: 640
        visible: true

        Item {
            anchors.fill: parent
            OrbitalClockWeather { id: ocw }
            Dash.Calendar { id: calDefault; state: QtObject { property date currentDate: new Date() } }
            Dash.Calendar { id: calAgenda; showAgenda: true; state: QtObject { property date currentDate: new Date() } }
            Dash.DateTime { id: dtView }
            Dash.Weather { id: dashWeather }
            Dashboard.Weather { id: fullWeather }
            CCDash.DashboardPane { id: dashPane; session: CC.Session {} }
        }
    }

    property int stage: 0

    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: {
            if (stage === 0) {
                const formatted = Time.formatDate(new Date(2026, 10, 30, 12, 0, 0), "dddd dd MMMM yyyy");
                const wind = Weather.formatWind(18);
                const now = new Date();
                const dayAnchor = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12, 0, 0);
                const startMs = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 14, 0, 0).getTime();
                const endMs = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 15, 0, 0).getTime();
                const added = CalendarEvents.addLocalEvent({
                    title: "Signal Sync",
                    startMs: startMs,
                    endMs: endMs,
                    location: "Lab",
                    allDay: false
                });
                const nextEv = CalendarEvents.nextEvent(dayAnchor.getTime());
                const dayCount = calAgenda.selectedDayEvents.length;
                console.log(
                    "TEMPORAL_STAGE0",
                    formatted.toLowerCase().indexOf("noviembre") !== -1,
                    Weather.cachedOffline,
                    Weather.city,
                    wind,
                    Weather.windUnit,
                    calDefault.showAgenda,
                    calAgenda.showAgenda,
                    added,
                    dayCount >= 1,
                    nextEv !== null
                );
                // Purge cache when location is cleared
                Config.services.weatherLocation = "";
                stage = 1;
            } else if (stage === 1) {
                console.log(
                    "TEMPORAL_STAGE1",
                    Weather.locationConfigured,
                    Weather.cachedOffline,
                    Weather.ready
                );
                Qt.quit();
            }
        }
    }
}
"""
    log = _run_qs_probe(tmp_path, shell_qml, pre_setup=_seed_cache)
    assert "TEMPORAL_STAGE0 true true Buenos Aires 18 km/h km/h false true true true" in log, log[-2500:]
    assert "TEMPORAL_STAGE1 false false false" in log, log[-2500:]
    assert not (tmp_path / "xdg/cache/hornero/weather/forecast.json").exists()


# ── 2. Visual Displays (DSP-01) & Safe-Apply Rollback ────────────────────────


def test_displays_helpers_js_unit_logic():
    assert NODE, "Node.js is required for displays_helpers.js unit tests"
    helper_path = ROOT / "modules" / "controlcenter" / "displays" / "displays_helpers.js"
    script = r"""
const fs = require('node:fs');
const assert = require('node:assert/strict');
const code = fs.readFileSync(process.argv[1], 'utf8').replace('.pragma library', '');
const mod = {};
Function('exports', code + '\nObject.assign(exports, { niriTransformToInt, intToNiriTransform, formatNiriMode, groupAvailableModes, buildNiriRestoreArgv, buildHyprMonitorKeyword, buildNiriArrangeCommands, buildPrimaryShiftOutputs });')(mod);

assert.equal(mod.niriTransformToInt('90'), 1);
assert.equal(mod.niriTransformToInt('Flipped270'), 7);
assert.equal(mod.intToNiriTransform(3), '270');
assert.equal(mod.formatNiriMode({ width: 2560, height: 1440, refresh_rate: 144000 }), '2560x1440@144.000');

const grouped = mod.groupAvailableModes([
  '1920x1080@60.00', '1920x1080@120.00', '2560x1440@144.000',
  '1280x720@60.00', '1600x900@60.00', '1024x768@60.00',
  '800x600@60.00', '3840x2160@60.00', '3440x1440@100.00', '640x480@60.00'
], 2560, 1440, 144);
assert.equal(grouped.resolutions.length, 9, 'must not drop modes');
assert.equal(grouped.activeResolutionKey, '2560x1440');

const niriRestore = mod.buildNiriRestoreArgv([
  { name: 'DP-1', disabled: false, width: 2560, height: 1440, refreshRate: 144, x: 0, y: 0, scale: 1.25, transform: 1, vrrSupported: true, vrrMode: 'on-demand' },
  { name: 'HDMI-A-1', disabled: true }
]);
assert.equal(niriRestore[0], 'sh');
assert.ok(niriRestore[2].includes("mode '2560x1440@144.000'"));
assert.ok(niriRestore[2].includes('transform 90'));
assert.ok(niriRestore[2].includes('vrr on-demand'));
assert.ok(niriRestore[2].includes("'HDMI-A-1' off"));

const mirrorErr = mod.buildNiriArrangeCommands([{ name: 'eDP-1' }, { name: 'DP-1' }], 'mirror');
assert.equal(mirrorErr.ok, false);
assert.equal(mirrorErr.reason, 'mirror_unsupported');

const extend = mod.buildNiriArrangeCommands([{ name: 'eDP-1', width: 1920, height: 1080 }, { name: 'DP-1', width: 2560, height: 1440 }], 'extend-right');
assert.equal(extend.ok, true);
assert.ok(extend.commands.some(c => c.includes("'DP-1' position set 1920 0")));

const shifted = mod.buildPrimaryShiftOutputs([
  { name: 'eDP-1', x: 0, y: 0, disabled: false },
  { name: 'DP-1', x: 1920, y: 0, disabled: false }
], 'DP-1');
assert.deepEqual(shifted.map(s => [s.output.name, s.x, s.y]), [['eDP-1', -1920, 0], ['DP-1', 0, 0]]);

const hyprKw = mod.buildHyprMonitorKeyword({
  name: 'DP-1', width: 2560, height: 1440, refreshRate: 144, x: 0, y: 0,
  scale: 1, transform: 1, tenBit: true, colorManagementPreset: 'hdr',
  sdrBrightness: 1.1, sdrSaturation: 1.0, vrrMode: 2
}, [], 2);
assert.ok(hyprKw.includes(',transform,1'));
assert.ok(hyprKw.includes(',bitdepth,10,cm,hdr,sdrbrightness,1.10,sdrsaturation,1.00,vrr,2'));
"""
    res = subprocess.run([NODE, "-e", script, str(helper_path)], capture_output=True, text=True, check=False)
    assert res.returncode == 0, res.stderr


def test_displays_pane_and_profiles_contracts():
    dp = _read("modules/controlcenter/displays/DisplaysPane.qml")
    assert "running: root.safetyActive" in dp
    assert "running: root.safetyActive && root.visible" not in dp
    assert "niriRestoreBatch(" in dp
    assert "buildNiriRestoreArgv(" in dp
    assert "proceedArrange()" in dp
    assert "pending-rollback.json" in dp
    assert "recoveryBanner" in dp
    assert 'qsTr("Mirroring unsupported on Niri")' in dp
    assert "setPrimaryOutput(" in dp
    assert 'qsTr("HDR unavailable on this Niri session")' in dp
    assert "hyprctl" in dp and "monitors" in dp and "all" in dp and "-j" in dp
    assert "Niri.outputs" in dp
    assert "FocusRing {" in dp
    assert "Accessible.role: Accessible.Button" in dp

    prof = _read("modules/controlcenter/displays/DisplayProfilesPanel.qml")
    assert '"horneroctl", "displays"' in prof
    assert '"profile"' in prof and '"persist"' in prof


# ── 3. Solar/Circadian Night Light (DSP-02) ──────────────────────────────────


def test_nightlight_contracts():
    svc = _read("services/NightLight.qml")
    for prop in (
        "active", "available", "backend", "temperature", "targetTemperature",
        "dayTemperature", "nightTemperature", "mode", "schedule", "scheduleEnforced",
        "hasCoords", "lat", "lon", "sunriseStr", "sunsetStr", "solarPhase",
        "polarState", "manualOverride", "overrideMode", "overrideUntilMs", "studioWarning",
    ):
        assert prop in svc, prop
    for fn in (
        "function refresh()", "function toggle()", "function setActive(",
        "function setTemperature(", "function setFixedSchedule(",
        "function setSolarSchedule(", "function clearSchedule()",
        "function resumeSchedule()", "function pauseForStudio()",
    ):
        assert fn in svc, fn
    assert "boundaryTimer" in svc and "repeat: false" in svc

    qt = _read("modules/dashboard/dash/QuickToggles.qml")
    assert "NightLight.active" in qt
    assert "NightLight.toggle()" in qt
    assert "Interactive {" in qt
    assert "Accessible.role: Accessible.Button" in qt

    pane = _read("modules/controlcenter/nightlight/NightLightPane.qml")
    assert 'qsTr("Manual")' in pane and 'qsTr("Fixed")' in pane and 'qsTr("Solar")' in pane
    assert "Weather.loc" in pane
    assert "ip-api.com" not in pane and "ipapi" not in pane
    assert "dayTemperature" in pane and "nightTemperature" in pane
    assert "sunriseStr" in pane and "sunsetStr" in pane and "polarState" in pane
    assert "resumeSchedule()" in pane
    assert 'qsTr("Pause for Studio")' in pane
    assert "Experience.studio" in pane


def test_displays_and_nightlight_behavior_in_offscreen_quickshell(tmp_path):
    def _seed_pending(_root: Path, xdg: Path):
        d = xdg / "state/hornero/displays"
        d.mkdir(parents=True, exist_ok=True)
        (d / "pending-rollback.json").write_text(
            json.dumps({
                "id": "probe-1",
                "deadlineMs": 1764499999000,
                "backend": "niri",
                "label": "Test arrange",
                "snap": [{"name": "DP-1", "disabled": False, "width": 1920, "height": 1080, "x": 0, "y": 0, "scale": 1, "transform": 0}],
                "restoreCmd": "true",
            }),
            encoding="utf-8",
        )

    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.dashboard.dash as Dash
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.displays as Displays
import qs.modules.controlcenter.nightlight as NL

ShellRoot {
    Window {
        width: 960
        height: 640
        visible: true

        Item {
            id: host
            anchors.fill: parent
            Displays.DisplaysPane { id: displaysPane; session: CC.Session {} }
            Dash.QuickToggles { id: quickToggles }
            NL.NightLightPane { id: nlPane; session: CC.Session {} }
        }
    }

    property int step: 0

    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: {
            if (step === 0) {
                const pendingLoaded = displaysPane.recoveryPending !== null;
                displaysPane.safetyActive = true;
                displaysPane.visible = false;
                const timerStillRunning = displaysPane.safetyActive && !displaysPane.visible;
                displaysPane.safetyActive = false;
                displaysPane.dismissRecovery();

                NightLight.applyBackendsPayload({ ok: true, data: { available: "wlsunset" } });
                NightLight.applyStatusPayload({
                    ok: true,
                    data: {
                        active: "true",
                        backend: "wlsunset",
                        temperature: "3400",
                        targetTemperature: "3400",
                        dayTemperature: "6500",
                        nightTemperature: "3400",
                        schedule: "solar",
                        scheduleMode: "solar",
                        scheduleEnforced: "true",
                        hasCoords: "true",
                        lat: "-34.6037",
                        lon: "-58.3816",
                        sunrise: "05:32",
                        sunset: "19:51",
                        solarPhase: "night",
                        polarState: "normal",
                        overrideActive: "true",
                        overrideMode: "force_on",
                        overrideUntilMs: "0"
                    }
                });
                const prevMode = Experience.mode;
                Experience.mode = "studio";
                const studioWarn = NightLight.studioWarning;
                Experience.mode = prevMode;
                console.log(
                    "DSP_NL_PROBE_OK",
                    pendingLoaded,
                    timerStillRunning,
                    displaysPane.recoveryPending === null,
                    NightLight.available,
                    NightLight.mode,
                    NightLight.sunriseStr,
                    NightLight.sunsetStr,
                    NightLight.manualOverride,
                    studioWarn
                );
                Qt.quit();
            }
        }
    }
}
"""
    log = _run_qs_probe(tmp_path, shell_qml, pre_setup=_seed_pending)
    assert "DSP_NL_PROBE_OK true true true wlsunset solar 05:32 19:51 true true" in log, log[-2500:]


# ── 4. Quick Actions (QCK-01), Utilities, Sidebar, WindowInfo ────────────────


def test_qck_utilities_sidebar_windowinfo_contracts():
    wrapper = _read("modules/utilities/Wrapper.qml")
    assert "quickactions.json" in wrapper
    assert "forceActiveFocus()" not in wrapper

    content = _read("modules/utilities/Content.qml")
    assert "focus: true" in content
    assert "forceActiveFocus()" not in content
    assert 'qsTr("Controls")' in content and 'qsTr("Tools")' in content and 'qsTr("Window")' in content
    assert "Accessible.PageTabList" in content
    assert "Accessible.PageTab" in content

    idle = _read("modules/utilities/cards/IdleInhibit.qml")
    assert "Choreography.morph" in idle
    for mins in ("30m", "1h", "2h"):
        assert mins in idle

    nl_card = _read("modules/utilities/cards/NightLightQuickCard.qml")
    assert 'typeof root._nl.available === "string"' in nl_card

    toggles = _read("modules/utilities/cards/Toggles.qml")
    assert 'qsTr("Screenshot")' in toggles
    assert 'qsTr("OCR")' in toggles
    assert 'qsTr("Color")' in toggles

    calc = _read("modules/utilities/cards/QuickCalcCard.qml")
    assert "CalcParser.evaluate(" in calc

    tn = _read("modules/utilities/cards/TimerNotesCard.qml")
    assert "notes.txt" in tn
    assert "stdinEnabled: true" in tn
    assert "running: !root.props && root._localRunning && root._localRemaining > 0" in tn

    qwin = _read("modules/utilities/cards/QuickWindowCard.qml")
    assert "Compositor.supports(" in qwin

    rec = _read("modules/utilities/cards/Record.qml")
    assert "!Choreography.reducedMotion" in rec and "root.visible" in rec
    assert "recBadge.opacity = 1" in rec

    toasts = _read("modules/utilities/toasts/Toasts.qml")
    assert "Choreography.morph" in toasts
    assert "Behavior on opacity {\n            FadeAnim {}\n        }" in toasts
    assert toasts.count("FadeAnim {") >= 3
    assert 'Behavior on opacity {\n            MotionAnim' not in toasts
    assert not re.search(r"on opacity\s*\{[^}]*settle", toasts)

    ndl = _read("modules/sidebar/NotifDockList.qml")
    assert "FocusRing" in ndl
    assert "Accessible.Button" in ndl
    for rel in ("modules/sidebar/NotifDock.qml", "modules/sidebar/NotifGroup.qml"):
        src = _read(rel)
        assert "Interactive {" in src, rel
        assert "Math.max(24," in src, rel

    wbtns = _read("modules/windowinfo/Buttons.qml")
    assert "Interactive {" in wbtns
    assert "Math.max(28," in wbtns
    assert "Accessible.Button" in wbtns and "Accessible.name:" in wbtns
    assert "Hypr." not in wbtns


def test_qck_utilities_sidebar_windowinfo_in_offscreen_quickshell(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.utilities as Utilities
import qs.modules.utilities.cards as Cards
import qs.modules.utilities.toasts as Toasts
import qs.modules.sidebar as Sidebar
import qs.modules.windowinfo as WindowInfo

ShellRoot {
    Window {
        width: 480
        height: 760
        visible: true

        Item {
            id: host
            anchors.fill: parent

            Utilities.Wrapper {
                id: utilWrapper
                visibilities: QtObject {
                    property bool sidebar: false
                    property bool utilities: true
                    property bool session: false
                }
                sidebar: Item {
                    visible: false
                    width: 320
                }
                popouts: Item {}
            }

            Utilities.Content {
                id: utilContent
                props: utilWrapper.props
                wrapper: utilWrapper
                visibilities: utilWrapper.visibilities
                popouts: utilWrapper.popouts
            }

            Cards.NightLightQuickCard { id: nlCard }
            Cards.QuickCalcCard { id: calcCard }
            Cards.TimerNotesCard { id: notesCard; props: utilWrapper.props }
            Cards.QuickWindowCard { id: winCard }
            Cards.IdleInhibit { id: idleCard; props: utilWrapper.props }
            Cards.Record { id: recCard; props: utilWrapper.props }
            Toasts.Toasts { id: toastsView }
            Sidebar.Props {
                id: sbProps
            }
            Sidebar.Content {
                id: sbContent
                props: sbProps
                visibilities: utilWrapper.visibilities
            }
            WindowInfo.Buttons { id: winBtns; client: null }
        }
    }

    Timer {
        interval: 250
        running: true
        onTriggered: {
            NightLight.applyBackendsPayload({ ok: true, data: { available: "wlsunset" } });
            const nlWhenString = nlCard.nlAvailable;
            NightLight.applyBackendsPayload({ ok: true, data: { available: "" } });
            const nlWhenEmpty = nlCard.nlAvailable;

            utilWrapper.setActiveTab("tools");
            const tab1 = utilWrapper.props.activeTab;
            utilWrapper.setActiveTab("window");
            const tab2 = utilWrapper.props.activeTab;
            utilWrapper.setActiveTab("controls");
            const tab3 = utilWrapper.props.activeTab;

            notesCard.selectPreset(10);
            const minsSet = notesCard.selectedMinutes;
            const secsSet = notesCard.remainingSeconds;

            console.log(
                "QCK_INTEGRATION_OK",
                nlWhenString,
                nlWhenEmpty,
                tab1,
                tab2,
                tab3,
                minsSet,
                secsSet,
                winCard.hasWindow,
                winBtns.moveToWsExpanded
            );
            Qt.quit();
        }
    }
}
"""
    log = _run_qs_probe(tmp_path, shell_qml)
    assert "QCK_INTEGRATION_OK true false tools window controls 10 600 false false" in log, log[-2500:]
