"""Wave 2E Living Surfaces contracts & offscreen QML checks:
1. Unified Temporal Clock + Orbital Hourly Weather + Animated Calendar + Bar Popouts
2. Workstation Insights (Performance.qml: AnimatedBarChart, AnimatedNumber, local windows, honest Unavailable)
3. Safe Display Configuration (DisplaysPane.qml: interactive visual monitor map, 15s countdown & auto-rollback)
4. Bar, Apps, Launcher, Notifications & OSD Choreography Polish
5. Hornero Welcome Interactive Animated Module Explorer & FlightRail active indicator
6. Zero unfinished es_AR translations
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

from chromatic_ui_harness import _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ── 1. OrbitalClockWeather, Calendar, Dashboard Weather & Bar Popouts ──────────


def test_orbital_clock_weather_contracts():
    src = _read("components/widgets/OrbitalClockWeather.qml")
    assert "Weather.hourlyForecast" in src
    assert "Config.dashboard.orbitalWeather" in src
    assert "Choreography.reducedMotion" in src
    assert "AnimatedNumber {" in src
    assert "Time.hourStr" in src and "Time.minuteStr" in src
    assert "resetSelection()" in src
    # Zero idle timers or infinite animations
    assert "Animation.Infinite" not in src
    assert "Timer {" not in src


def test_calendar_and_datetime_living_upgrades():
    cal = _read("modules/dashboard/dash/Calendar.qml")
    assert "playMonthTransition()" in cal
    assert "selectedDate" in cal
    assert "TactileLayer {" in cal
    assert "goToToday()" in cal

    dt = _read("modules/dashboard/dash/DateTime.qml")
    assert "OrbitalClockWeather {" in dt
    assert "Config.dashboard.orbitalWeather" in dt
    assert "model: root.graduations ? 60 : 0" in dt
    assert "Animation" not in dt

    dw = _read("modules/dashboard/dash/Weather.qml")
    assert "OrbitalClockWeather {" in dw
    assert "Weather.sunrise" in dw and "Weather.sunset" in dw
    assert "Weather.humidity" in dw and "Weather.windSpeed" in dw

    tab = _read("modules/dashboard/Weather.qml")
    assert "OrbitalClockWeather {" in tab
    assert "HourlyChart {" in tab


def test_bar_clock_and_weather_popouts_wired():
    content = _read("modules/bar/popouts/Content.qml")
    assert 'name: "clock"' in content and "ClockCalendar {" in content
    assert 'name: "weather"' in content and "WeatherPopout {" in content
    assert "import qs.services as Services" in content

    cc = _read("modules/bar/popouts/ClockCalendar.qml")
    assert "Dash.Calendar {" in cc
    assert "Time.hourStr" in cc

    wp = _read("modules/bar/popouts/WeatherPopout.qml")
    assert "OrbitalClockWeather {" in wp
    assert "Weather.refreshIfStale()" in wp
    assert "Weather.reload()" in wp

    clock = _read("modules/bar/components/Clock.qml")
    assert "signal popoutRequested(string how)" in clock
    assert "TactileLayer {" in clock

    chip = _read("modules/bar/components/WeatherChip.qml")
    assert "signal popoutRequested(string how)" in chip
    assert "TactileLayer {" in chip

    bar = _read("modules/bar/Bar.qml")
    assert 'openPopout("clock", item, "hover")' in bar
    assert 'openPopout("weather", item, "hover")' in bar
    assert 'togglePopout("clock"' in bar and 'togglePopout("weather"' in bar


# ── 2. Workstation Insights (Performance.qml) ──────────────────────────────────


def test_performance_insights_use_charts_numbers_and_honest_unavailable():
    perf = _read("modules/dashboard/Performance.qml")
    assert perf.count("AnimatedBarChart {") >= 5
    assert perf.count("AnimatedNumber {") >= 4
    assert "SegmentedControl {" in perf
    assert "sampleWindow" in perf and "viewMode" in perf
    assert "GPU & VRAM telemetry unavailable" in perf
    assert "VRAM: Unavailable" in perf
    assert "Battery / power sensor unavailable" in perf
    # Must preserve existing polish invariants
    assert perf.count("secondsPerSample: Experience.telemetryIntervalMs / 1000") == 2


# ── 3. Safe Display Configuration (DisplaysPane.qml) ───────────────────────────


def test_displays_pane_has_visual_map_and_15s_auto_rollback():
    dp = _read("modules/controlcenter/displays/DisplaysPane.qml")
    assert "property bool safetyActive: false" in dp
    assert "property int countdownSeconds: 15" in dp
    assert "function captureSnapshot()" in dp
    assert "function confirmSafetyChanges()" in dp
    assert "function rollbackNow()" in dp
    assert "function rollbackDetached()" in dp
    assert 'qsTr("Keep changes")' in dp
    assert 'qsTr("Revert now")' in dp
    assert "interval: 1000" in dp and "running: root.safetyActive && root.visible" in dp
    assert "Component.onDestruction:" in dp and "safetyTimer.stop()" in dp
    # Interactive visual map + drag/snap/nudge
    assert "function snapSelectedTo(" in dp
    assert "function nudgeSelected(" in dp
    assert "drag.target: tile" in dp
    assert 'name: "star"' in dp


# ── 4. Bar, Apps, Launcher, Notifications, OSD Choreography ────────────────────


def test_bar_apps_launcher_notifs_osd_choreography():
    bar = _read("modules/bar/Bar.qml")
    assert "Behavior on width {" in bar and 'kind: "settleFast"' in bar

    apps = _read("modules/apps/AppsWindow.qml")
    assert "component ChoreographedView: Loader" in apps
    assert "Choreography.effectiveTravel(" in apps
    assert apps.count("ChoreographedView {") >= 10

    launcher_list = _read("modules/launcher/ContentList.qml")
    assert "scale: 0.5" not in launcher_list and "0.5" not in launcher_list
    assert "Choreography.effectiveTravel(" in launcher_list

    wp_item = _read("modules/launcher/items/WallpaperItem.qml")
    assert "scale: 0.5" not in wp_item
    assert "Choreography.morph" in wp_item

    notif = _read("modules/notifications/Notification.qml")
    assert "id: actionsBox" in notif
    assert "Behavior on implicitHeight {" in notif
    assert 'kind: "settleFast"' in notif

    osd = _read("modules/osd/Wrapper.qml")
    assert "scale: Choreography.morph ?" in osd
    assert "enabled: Choreography.morph" in osd
    assert "Choreography.fade" in osd


# ── 5. Hornero Welcome Interactive Module Explorer & FlightRail ────────────────


def test_welcome_explorer_and_flight_rail_choreography():
    explore = _read("modules/welcome/views/ExploreView.qml")
    assert "id: moduleExplorer" in explore
    assert "readonly property var explorerModules:" in explore
    assert "Actions.executeTypedAction(root.activeExplorerModule.action)" in explore
    # Covers all 8 advertised Living Surfaces + #764 additions
    for mid in ("temporal", "audio", "workspaces", "wallpapers", "insights", "signal", "companions", "apps", "launcher", "capture"):
        assert f'id: "{mid}"' in explore, mid

    rail = _read("modules/welcome/components/FlightRail.qml")
    assert "id: chapterIndicator" in rail
    assert "MotionAnim {" in rail and 'kind: "settle"' in rail


def test_welcome_m1_5_polish_and_a11y_contracts():
    explore = _read("modules/welcome/views/ExploreView.qml")
    assert "id: modChipInteractive" in explore
    assert "TactileLayer {\n                                        width: modChip.width" in explore
    assert "color: modChip.selected ? Signal.palette.onSignalWell : Signal.palette.inkMuted" in explore
    assert "verticalPadding: Appearance.padding.small" in explore
    assert "Choreography.ambientIntensity > 0" in explore
    assert "Choreography.ambientIntensity <= 0" in explore
    assert "WelcomeModel.describeShortcut(e)" in explore
    assert "localizedUnavailableReason(" in explore

    sc_list = _read("modules/welcome/ShortcutList.qml")
    chip_block = sc_list.split("component FilterChip:")[1]
    assert "Interactive {" in chip_block
    assert "MouseArea" not in chip_block
    assert "Math.max(28," in chip_block

    win = _read("modules/welcome/Window.qml")
    assert "implicitWidth: 32\n        implicitHeight: 32" in win

    rail = _read("modules/welcome/components/FlightRail.qml")
    assert "_manualDeepDivesSet" in rail
    assert "on_InDeepDiveRangeChanged: _manualDeepDivesSet = false" in rail
    assert "Accessible.role: Accessible.CheckBox" in rail

    arrival = _read("modules/welcome/scenes/ArrivalScene.qml")
    assert "onParallaxActiveChanged:" in arrival
    assert "root.pointerOffsetX = 0" in arrival and "root.pointerOffsetY = 0" in arrival

    actions = _read("modules/welcome/Actions.qml")
    assert "UPower.displayDevice?.isLaptopBattery ?? false" in actions
    assert "TrustDiagnostics.compositionPlugins" in actions

    diag = _read("modules/welcome/TrustDiagnostics.qml")
    assert '"horneroctl", "--json", "plugin", "composition"' in diag

    ext = _read("modules/welcome/scenes/ExtensionsScene.qml")
    assert "WelcomeModel.buildWelcomeExtensions(" in ext
    assert "Actions.extensionProgressText" in ext
    assert "Actions.extensionOutcome(" in ext

    tx = _read("modules/welcome/PreviewTransaction.qml")
    preview_fn = tx.split("function previewChromaticVariant(")[1].split("function apply(")[0]
    assert "ChromaticPreview.set" not in preview_fn
    assert "ChromaticPreview.cancel" in tx
    assert "_inferDefaultLayoutPreset()" in tx
    assert "Wallpapers.actualCurrent || \"\"" in tx


# ── 6. i18n es_AR completeness ─────────────────────────────────────────────────


def test_es_ar_catalog_has_zero_unfinished_translations():
    ts_path = ROOT / "i18n" / "hornero_es_AR.ts"
    root = ET.parse(ts_path).getroot()
    unfinished = [
        (ctx.findtext("name"), msg.findtext("source"))
        for ctx in root.iter("context")
        for msg in ctx.iter("message")
        if msg.find("translation") is not None and msg.find("translation").get("type") == "unfinished"
    ]
    assert not unfinished, f"Unfinished es_AR translations: {unfinished[:10]}"


# ── 7. Offscreen Quickshell load check for new/updated components ──────────────


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_living_surfaces_compile_in_quickshell(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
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
import qs.components.widgets
import qs.modules.bar.components as BarComponents
import qs.modules.bar.popouts as Popouts
import qs.modules.dashboard as Dashboard
import qs.modules.dashboard.dash as Dash
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.displays as Displays
import qs.modules.welcome.views as WelcomeViews
import qs.modules.welcome.components as WelcomeComp

ShellRoot {
    id: shellRoot
    property bool phase1Ok: false
    Window {
        id: win
        width: 960
        height: 640
        visible: true

        Item {
            id: host
            anchors.fill: parent
            OrbitalClockWeather { id: ocw }
            Dash.Calendar { state: QtObject { property date currentDate: new Date() } }
            Dash.DateTime {}
            Dash.Weather {}
            Dashboard.Weather {}
            Dashboard.Performance {}
            Popouts.ClockCalendar { wrapper: host }
            Popouts.WeatherPopout { wrapper: host }
            BarComponents.Clock { screen: win.screen }
            BarComponents.WeatherChip { vertical: false }
            Displays.DisplaysPane { session: CC.Session {} }
            WelcomeViews.ExploreView {}
            WelcomeComp.FlightRail { currentScene: "arrival"; sceneIndex: 0 }
        }
    }

    Timer {
        interval: 400
        running: true
        onTriggered: {
            console.log("LIVING_SURFACES_OK", ocw.orbitalActive, ocw.hours.length);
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
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"))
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
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert "LIVING_SURFACES_OK" in log, log[-2500:]
    assert "Binding loop detected" not in log, log[-2500:]


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_m1_5_companion_and_welcome_runtime_behaviors_in_quickshell(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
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
import qs.modules.companion as Comp
import qs.modules.welcome as WelcomeMod
import qs.modules.welcome.components as WelcomeComp
import qs.modules.welcome.scenes as WelcomeScenes
import qs.modules.welcome.views as WelcomeViews

ShellRoot {
    id: shellRoot
    property bool phase1Ok: false
    Window {
        id: win
        width: 1024
        height: 680
        visible: true

        property bool simSleeping: false
        property string simAction: "idle"
        property bool simPlaying: true
        property int finishedCalls: 0
        property int greetFinishedCount: 0
        property int fpInitFinCount: 0
        property string fpInitFinAct: ""
        property int fpQueuedReducedFin: 0
        property int fpQueuedSingleFin: 0
        property int fpRaceFin: 0
        property int pRaceFin: 0
        property int pPlayLaterFin: 0
        property var normal3Frames: []
        property var normal3Fin: []
        property int normal3StartIdx: -1
        property string normal3StartLayer: ""
        property int toggleInitIdx: -1
        property string toggleInitLayer: ""
        property int toggleIdxSync: -1
        property int toggleIdxAfterCallLater: -1
        property string toggleLayerAfterCallLater: ""

        readonly property var bitinDef: ({
            id: "bitin",
            defaultSkin: "default",
            canvas: { width: 64, height: 64, pixelArt: true, anchors: { ground: [32, 63], center: [32, 32] } },
            skins: {
                "default": {
                    accessories: [],
                    animations: {
                        "idle": { loop: true, frames: [{ file: "idle.png", ms: 400 }, { file: "idle2.png", ms: 400 }] },
                        "sleep": { loop: true, frames: [{ file: "sleep.png", ms: 600 }] },
                        "greet": { loop: false, next: "idle", frames: [{ file: "greet.png", ms: 200 }, { file: "greet2.png", ms: 200 }] },
                        "hop": { loop: false, next: "idle", frames: [{ file: "hop.png", ms: 200 }] }
                    }
                }
            }
        })

        readonly property var threeFrameDef: ({
            id: "bitin3",
            defaultSkin: "default",
            canvas: { width: 64, height: 64, pixelArt: true, anchors: { ground: [32, 63], center: [32, 32] } },
            skins: {
                "default": {
                    accessories: [],
                    animations: {
                        "idle": { loop: true, frames: [{ file: "idle.png", layers: ["idle.png"], ms: 400 }] },
                        "greet": { loop: false, next: "idle", reducedMotionFrame: 2, frames: [{ file: "g0.png", layers: ["g0.png"], ms: 40 }, { file: "g1.png", layers: ["g1.png"], ms: 40 }, { file: "g2.png", layers: ["g2.png"], ms: 40 }] }
                    }
                }
            }
        })

        readonly property var threeFrameSlowDef: ({
            id: "bitin3slow",
            defaultSkin: "default",
            canvas: { width: 64, height: 64, pixelArt: true, anchors: { ground: [32, 63], center: [32, 32] } },
            skins: {
                "default": {
                    accessories: [],
                    animations: {
                        "idle": { loop: true, frames: [{ file: "idle.png", layers: ["idle.png"], ms: 400 }] },
                        "greet": { loop: false, next: "idle", reducedMotionFrame: 2, frames: [{ file: "g0.png", layers: ["g0.png"], ms: 400 }, { file: "g1.png", layers: ["g1.png"], ms: 400 }, { file: "g2.png", layers: ["g2.png"], ms: 400 }] }
                    }
                }
            }
        })

        // 1. Declarative initial greet + reducedMotion: true (Component.onCompleted)
        Comp.CompanionFramePlayer {
            id: fpInit
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.bitinDef
            action: "greet"
            reducedMotion: true
            onFinished: act => {
                win.fpInitFinCount += 1;
                win.fpInitFinAct = act;
            }
        }

        // 2. Runtime "idle" -> "greet" under reducedMotion: true + mirror + sleeping binding
        Comp.CompanionFramePlayer {
            id: framePlayer
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.bitinDef
            action: win.simSleeping ? "sleep" : win.simAction
            reducedMotion: true
            mirror: true
            onFinished: act => {
                if (act === "greet")
                    win.greetFinishedCount += 1;
                if (act !== "idle")
                    win.simAction = "idle";
            }
        }

        // 3. Queued one-shot while playing: false -> true (reducedMotion: true, multi-frame)
        Comp.CompanionFramePlayer {
            id: fpQueuedReduced
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.bitinDef
            action: "greet"
            playing: false
            reducedMotion: true
            onFinished: act => {
                if (act === "greet")
                    win.fpQueuedReducedFin += 1;
            }
        }

        // 4. Queued single-frame one-shot while playing: false -> true (reducedMotion: false)
        Comp.CompanionFramePlayer {
            id: fpQueuedSingle
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.bitinDef
            action: "hop"
            playing: false
            reducedMotion: false
            onFinished: act => {
                if (act === "hop")
                    win.fpQueuedSingleFin += 1;
            }
        }

        // 5. Rapid reel switch cancellation on CompanionFramePlayer (greet -> idle synchronously)
        Comp.CompanionFramePlayer {
            id: fpRace
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.bitinDef
            action: "idle"
            reducedMotion: true
            onFinished: () => {
                win.fpRaceFin += 1;
            }
        }

        Comp.Player {
            id: javiPlayer
            playing: win.simPlaying
            holdStill: true
            onFinished: {
                win.finishedCalls += 1;
                javiPlayer.setReel(["a.png", "b.png"], 200, true, []);
            }
        }

        // 6. Rapid setReel cancellation on Player (holdStill: true)
        Comp.Player {
            id: pRace
            playing: true
            holdStill: true
            onFinished: () => {
                win.pRaceFin += 1;
            }
        }

        // 7. Player playing: false -> true on single-frame one-shot
        Comp.Player {
            id: pPlayLater
            playing: false
            holdStill: false
            onFinished: () => {
                win.pPlayLaterFin += 1;
            }
        }

        // 8. 3-frame loop: false reel (reducedMotionFrame: 2) under reducedMotion: false must traverse 0 -> 1 -> 2
        Comp.CompanionFramePlayer {
            id: fpNormal3
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.threeFrameDef
            action: "idle"
            reducedMotion: false
            onFrameChanged: {
                if (action === "greet" && frame && frame.layers.length)
                    win.normal3Frames.push(frameIndex + ":" + frame.layers[0]);
            }
            onFinished: act => {
                if (act === "greet")
                    win.normal3Fin.push(act);
            }
        }

        // 9. Toggling reducedMotion: true -> false must settle at frameIndex === 0 after Qt.callLater drains
        Comp.CompanionFramePlayer {
            id: fpToggleReduced
            width: 64
            height: 64
            basePath: "/tmp"
            definition: win.threeFrameSlowDef
            action: "greet"
            reducedMotion: true
        }

        WelcomeComp.FlightRail {
            id: rail
            currentScene: sceneIndex === 4 ? "practice" : "arrival"
            sceneIndex: 0
        }

        WelcomeViews.ExploreView { id: explore }
        WelcomeMod.ShortcutList { id: scList }
        WelcomeScenes.CompanionScene { id: compScene }
        WelcomeScenes.ExtensionsScene { id: extScene }

        Component.onCompleted: {
            javiPlayer.setReel(["f1.png", "f2.png", "f3.png"], 120, false, []);
            fpRace.action = "greet";
            fpRace.action = "idle";
            pRace.setReel(["a.png"], 100, false, []);
            pRace.setReel(["idle0.png", "idle1.png"], 100, true, []);
            pPlayLater.setReel(["a.png"], 100, false, []);
            fpNormal3.action = "greet";
            win.normal3StartIdx = fpNormal3.frameIndex;
            win.normal3StartLayer = fpNormal3.frame ? fpNormal3.frame.layers[0] : "";
        }
    }

    Timer {
        id: step1Timer
        interval: 60
        running: true
        onTriggered: {
            // Verify Phase 1 outcomes before Phase 2 mutations:
            // - fpInit completed declaratively
            // - fpQueuedReduced / fpQueuedSingle / pPlayLater have NOT fired while playing: false
            // - fpRace & pRace canceled stale Qt.callLater on rapid switch to idle
            shellRoot.phase1Ok =
                win.fpInitFinCount === 1 && win.fpInitFinAct === "greet"
                && win.fpQueuedReducedFin === 0
                && win.fpQueuedSingleFin === 0
                && win.pPlayLaterFin === 0
                && win.fpRaceFin === 0
                && win.pRaceFin === 0;
            // Now trigger runtime "idle" -> "greet" under reducedMotion: true
            win.simAction = "greet";
            // And toggle playing: false -> true on queued one-shots
            fpQueuedReduced.playing = true;
            fpQueuedSingle.playing = true;
            pPlayLater.playing = true;
            // Toggle reducedMotion: true -> false on 3-frame reel with reducedMotionFrame: 2
            win.toggleInitIdx = fpToggleReduced.frameIndex;
            win.toggleInitLayer = fpToggleReduced.frame ? fpToggleReduced.frame.layers[0] : "";
            fpToggleReduced.reducedMotion = false;
            win.toggleIdxSync = fpToggleReduced.frameIndex;
            Qt.callLater(function() {
                win.toggleIdxAfterCallLater = fpToggleReduced.frameIndex;
                win.toggleLayerAfterCallLater = fpToggleReduced.frame ? fpToggleReduced.frame.layers[0] : "";
            });
            step2Timer.start();
        }
    }

    Timer {
        id: step2Timer
        interval: 220
        running: false
        onTriggered: {
            // 1. Check horizontal-only mirror (x flipped, y upright)
            const tl = framePlayer.mapToItem(win.contentItem, 0, 0);
            const bl = framePlayer.mapToItem(win.contentItem, 0, 64);
            const mirrorUpright = (tl.x > bl.x - 1) && (tl.y < bl.y);
            // 2. "idle" -> "greet" under reducedMotion: true MUST have invoked onFinished("greet") & reset simAction to "idle"
            const greetResetOk = win.greetFinishedCount === 1 && win.simAction === "idle" && framePlayer.action === "idle";
            // 3. Queued playing: false -> true one-shots MUST have completed once each
            const queuedOk = win.fpQueuedReducedFin === 1 && win.fpQueuedSingleFin === 1 && win.pPlayLaterFin === 1;
            // 4. Rapid switch cancellations remain 0
            const raceOk = win.fpRaceFin === 0 && win.pRaceFin === 0;
            // 5. After greet completed, sleeping binding must still switch to "sleep"
            win.simSleeping = true;
            const sleepAction = framePlayer.action;
            // 6. Player holdStill multi-frame one-shot must complete & keep win.simPlaying binding
            const playerOk = win.finishedCalls === 1 && javiPlayer.playing === true && javiPlayer.loop === true;
            // 7. CompanionRegistry traversal guard in legacy fallback
            const regUnsafeEmpty = Comp.CompanionRegistry._pluginBaseDir("../evil") === ""
                && Comp.CompanionRegistry._pluginBaseDir("a/b") === ""
                && Comp.CompanionRegistry._pluginBaseDir("hornero-bitin") !== "";
            // 8. FlightRail manual toggle + boundary auto-reset
            const beforeToggle = rail.showDeepDives;
            rail._manualDeepDivesValue = true;
            rail._manualDeepDivesSet = true;
            const afterManual = rail.showDeepDives;
            rail.sceneIndex = 4;
            const inRange = rail.showDeepDives;
            rail.sceneIndex = 1;
            const afterLeave = rail.showDeepDives;
            // 9. 3-frame reducedMotion: false reel traverses 0 -> 1 -> 2 (never skipping to reducedMotionFrame: 2)
            const normal3Ok = win.normal3StartIdx === 0
                && win.normal3StartLayer === "g0.png"
                && JSON.stringify(win.normal3Frames) === '["0:g0.png","1:g1.png","2:g2.png"]'
                && JSON.stringify(win.normal3Fin) === '["greet"]';
            // 10. Toggling reducedMotion: true -> false starts at 2:g2.png and settles at 0:g0.png after Qt.callLater
            const toggleReducedOk = win.toggleInitIdx === 2
                && win.toggleInitLayer === "g2.png"
                && win.toggleIdxSync === 0
                && win.toggleIdxAfterCallLater === 0
                && win.toggleLayerAfterCallLater === "g0.png";
            console.log(
                "M15_RUNTIME_OK",
                shellRoot.phase1Ok,
                mirrorUpright,
                greetResetOk,
                queuedOk,
                raceOk,
                sleepAction,
                playerOk,
                regUnsafeEmpty,
                beforeToggle,
                afterManual,
                inRange,
                afterLeave,
                compScene !== null,
                extScene !== null,
                scList !== null,
                explore !== null,
                normal3Ok,
                toggleReducedOk
            );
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
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"))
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
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert "M15_RUNTIME_OK true true true true true sleep true true false true true false true true true true true true" in log, log[-2500:]
    assert "Binding loop detected" not in log, log[-2500:]
