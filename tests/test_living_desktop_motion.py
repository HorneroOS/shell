"""Living Desktop Motion System, GPU shaders, Light Theme polish & PluginKit inheritance."""
import json
import os
import re
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_global_motion_profiles_and_config_tokens():
    app_cfg = _read("config/AppearanceConfig.qml")
    bg_cfg = _read("config/BackgroundConfig.qml")
    dash_cfg = _read("config/DashboardConfig.qml")
    default_json = json.loads(_read("config/shell.default.json"))

    assert 'property string motionProfile: "balanced"' in app_cfg
    assert default_json["appearance"]["motionProfile"] == "balanced"

    assert 'property string wallpaperTransition: "circular"' in bg_cfg
    assert 'property string wallpaperTransitionOrigin: "cursor"' in bg_cfg
    assert "property int wallpaperTransitionMs: 650" in bg_cfg
    assert default_json["background"]["wallpaperTransition"] == "circular"
    assert default_json["background"]["wallpaperTransitionOrigin"] == "cursor"
    assert default_json["background"]["wallpaperTransitionMs"] == 650

    assert "property bool vinylMode: true" in dash_cfg
    assert "property bool orbitalWeather: true" in dash_cfg
    assert default_json["dashboard"]["vinylMode"] is True
    assert default_json["dashboard"]["orbitalWeather"] is True

    app = _read("config/Appearance.qml")
    for profile in ('"expressive"', '"balanced"', '"performance"', '"reduced"'):
        assert profile in app
    assert "Config.appearance.reducedMotion || SystemMotion.reduced" in app
    assert 'motionProfile === "expressive" ? 1.15 : motionProfile === "performance" ? 0.6 : motionProfile === "reduced" ? 0 : 1.0' in app
    assert 'motionProfile === "expressive" ? 1.0 : motionProfile === "balanced" ? 0.6 : 0.0' in app
    assert "motionProfile === \"expressive\" ? 420 : motionProfile === \"balanced\" ? 320 : 160" in app
    assert "motionProfile === \"expressive\" ? 700 : motionProfile === \"balanced\" ? 600 : 280" in app
    assert "Math.max(1.0, Math.min(2.5, Config.appearance.anim.trailRatio))" in app

    # WAL-03 BackgroundConfig schema + Config.qml serialization + shell.default.json defaults
    for key in ("property Slideshow slideshow:", "property bool pauseOnOccluded: true", "property int intervalMs: 300000", 'property string order: "sequential"', 'property string scope: "focused"', "property bool pauseOnBattery: true", "property bool pauseOnFullscreen: true"):
        assert key in bg_cfg, key
    assert default_json["background"]["video"]["pauseOnOccluded"] is True
    assert default_json["background"]["slideshow"] == {
        "enabled": False,
        "intervalMs": 300000,
        "order": "sequential",
        "scope": "focused",
        "pauseOnBattery": True,
        "pauseOnFullscreen": True,
    }

    choreo = _read("components/motion/Choreography.qml")
    for token in ("motionProfile", "spatial", "morph", "ambientIntensity", "ambientActive", "themeTransitionMs", "wallpaperRevealMs", "dataMs"):
        assert "readonly property" in choreo and token in choreo
    assert 'motionProfile !== "performance" && motionProfile !== "reduced"' in choreo

    anim_sec = _read("modules/controlcenter/appearance/sections/AnimationsSection.qml")
    for label in ("Expressive", "Balanced", "Performance", "Reduced Motion", "Wallpaper transition", "Reveal origin"):
        assert label in anim_sec


def test_compiled_gpu_shaders_present_and_valid_qsb():
    shaders = {
        "wallpapertransition.frag": ("progress", "aspect", "originX", "originY", "feather", "mode", "fromTex", "toTex"),
        "parallelogrammask.frag": ("skew", "cornerRadius", "borderWidth", "borderColor", "dimAmount", "source"),
        "liquidwave.frag": ("level", "phase", "amplitude", "fillColor", "crestColor", "bgColor", "borderColor", "muted"),
    }
    for name, uniforms in shaders.items():
        frag_path = ROOT / "assets" / "shaders" / name
        qsb_path = ROOT / "assets" / "shaders" / f"{name}.qsb"
        assert frag_path.is_file(), f"missing {frag_path}"
        assert qsb_path.is_file(), f"missing compiled {qsb_path}"

        src = frag_path.read_text(encoding="utf-8")
        assert "#version 440" in src
        for u in uniforms:
            assert u in src, f"{name} missing uniform {u}"

        data = qsb_path.read_bytes()
        assert len(data) > 512, f"{qsb_path} unexpectedly small ({len(data)} B)"
        # Qt 6 qsb wraps a serialized QShader stream (version >= 1) in a 4-byte
        # uncompressed size header followed by zlib stream (0x78 0x9c/0xda/0x01)
        # or starts directly with the QSB magic (0x50425351).
        magic_le = struct.unpack("<I", data[:4])[0]
        if magic_le != 0x50425351:
            assert data[4] == 0x78 and data[5] in (0x01, 0x5E, 0x9C, 0xDA), f"{qsb_path} invalid zlib/qsb header"
            raw = zlib.decompress(data[4:])
            qshader_ver = struct.unpack(">I", raw[:4])[0]
            assert 1 <= qshader_ver <= 32, f"{qsb_path} unexpected QShader version {qshader_ver}"


def test_living_desktop_motion_and_widget_primitives():
    anim_num = _read("components/motion/AnimatedNumber.qml")
    assert "Choreography.dataMs" in anim_num
    assert "StyledText" in anim_num and "tabular:" in anim_num
    assert "property real value:" in anim_num and "property real displayValue:" in anim_num

    crossfade = _read("components/motion/CrossfadeImage.qml")
    assert crossfade.count("Image {") >= 2
    assert "asynchronous: true" in crossfade and "sourceSize:" in crossfade
    assert "Choreography.brief" in crossfade and "Choreography.fade" in crossfade
    assert 'outgoing.source = ""' in crossfade

    tactile = _read("components/motion/TactileLayer.qml")
    assert "0.97" in tactile and "Choreography.quick" in tactile and "Choreography.spatial" in tactile

    liquid = _read("components/widgets/LiquidGauge.qml")
    assert "liquidwave.frag.qsb" in liquid
    assert "running: root.visible && root.waveActive && !Choreography.reducedMotion && Choreography.ambientIntensity > 0" in liquid
    assert "duration: 1100" in liquid or "Choreography.effectiveDuration(1100)" in liquid
    assert "onWheel:" in liquid and "Keys.onUpPressed:" in liquid and "Keys.onSpacePressed:" in liquid
    assert "Accessible.role: Accessible.Slider" in liquid and "Accessible.name:" in liquid

    radar = _read("components/widgets/RadarOrbit.qml")
    assert "Shape.CurveRenderer" in radar and "asynchronous: true" in radar
    assert "running: root.visible && root.scanning && !Choreography.reducedMotion" in radar
    assert "Math.cos(angleRad)" in radar and "Math.sin(angleRad)" in radar

    chart = _read("components/widgets/AnimatedBarChart.qml")
    assert "Behavior on height" in chart and 'kind: "settleFast"' in chart
    assert "enabled: root.visible && Choreography.animated" in chart
    assert "tabular: true" in chart and "root.emptyText" in chart

    vinyl = _read("components/widgets/VinylDisc.qml")
    assert "OpacityMask" in vinyl and "CrossfadeImage" in vinyl and "Shape {" in vinyl
    assert "running: root.visible && root.playing && root.spinEnabled && !Choreography.reducedMotion" in vinyl
    assert "settleAnim" in vinyl


def test_light_theme_polish_and_theme_tween_coordination():
    signal = _read("services/Signal.qml")
    assert "light ? -0.04" not in signal
    assert re.search(r"const lift = \(light \? 0\.0\d+ : 0\.05\) \* depth;", signal)
    assert "Appearance.anim.themeTransitionMs" in signal

    atm_js = _read("services/atmosphere.js")
    m = re.search(r"light \? (0\.\d+) : 1", atm_js)
    assert m and float(m.group(1)) <= 0.25, "light mode lamp wash must be restrained"

    bubble = _read("modules/companion/Bubble.qml")
    for literal in ("#fffdf7", "#d8d2c4", "#faf3e3"):
        assert literal not in bubble.lower()
    assert "Signal.palette." in bubble


def test_pluginkit_motion_inheritance():
    theme = _read("plugin/qml/Hornero/PluginKit/Theme.qml")
    for prop in ("motionProfile", "spatial", "animated", "ambientIntensity", "ambientActive"):
        assert "property " in theme and prop in theme
    assert "readonly property bool reducedMotion: root.motionLevel === \"off\" || Appearance.anim.reduced" in theme
    assert "function effectiveDuration(ms: int): int" in theme
    assert "function effectiveTravel(px: real): real" in theme


def test_signal_contrast_and_themepipeline_empty_wallpaper_contract():
    signal = _read("services/Signal.qml")
    contrast_block = signal.split('"hornero-signal-contrast": {', 1)[1].split("})", 1)[0]
    # Synced non-cover.js roles & full 16-entry terminal table from HorneroOS/config.
    for needle in ('"cueWell": "#0B2B3D"', '"phosphorWell": "#0E3319"', '"alertWell": "#45120A"', '"inverseSignal": "#7A4A00"', '"#22272E", "#FF8A73", "#8CF0A4"'):
        assert needle in contrast_block, needle

    pipeline = _read("services/ThemePipeline.qml")
    assert 'wallpaper === "" ? "" : (wallpaper || defaultWallpaper)' in pipeline

    for rel in ("components/StateLayer.qml", "components/motion/TactileLayer.qml"):
        src = _read(rel)
        for prop in ("property bool focusable: false", 'property string accessibleName: ""', 'property string accessibleDescription: ""', "property int accessibleRole: Accessible.Button"):
            assert prop in src, f"{rel} missing {prop}"


def test_d16_oklab_transition_gates_color_behavior():
    signal = _read("services/Signal.qml")
    assert "readonly property bool transitionActive: _tween.active" in signal

    targets = (
        ("components/StyledRect.qml", 1),
        ("components/StyledClippingRect.qml", 1),
        ("components/StyledText.qml", 1),
        ("components/controls/StyledTextField.qml", 2),
    )
    for rel, expected_count in targets:
        src = _read(rel)
        assert "import qs.services" in src, f"{rel} must import qs.services"
        count = src.count("enabled: !Signal.transitionActive")
        assert count == expected_count, f"{rel}: expected {expected_count} Signal.transitionActive gates, got {count}"


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_motion_profiles_placement_a11y_and_services_offscreen(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.components
import qs.components.controls
import qs.components.motion
import qs.components.placement
import Hornero.PluginKit 1.0 as PluginKit

ShellRoot {
    id: shellRoot

    Window {
        id: win
        width: 1280
        height: 800
        visible: true

        Item {
            id: anchorBtn
            x: 100; y: 20; width: 40; height: 24
        }

        AnchoredSurface {
            id: surface
            anchorItem: anchorBtn
            bounds: Qt.rect(0, 0, 1280, 800)
            preferredWidth: 260
            preferredHeight: 160
        }

        AnchoredSurface {
            id: zeroPrefSurface
            anchorItem: anchorBtn
            bounds: Qt.rect(0, 0, 1280, 800)
            preferredWidth: 0
            preferredHeight: 0
        }

        MotionAnim {
            id: settleAnim
            kind: "settle"
        }

        MotionAnim {
            id: settleExplicitAnim
            kind: "settle"
            speed: "settle"
        }

        MotionAnim {
            id: settleFastExplicitAnim
            kind: "settleFast"
            speed: "settleFast"
        }

        Menu {
            id: probeMenu
            items: [
                MenuItem {
                    text: "Action"
                    icon: "check"
                }
            ]
        }

        Item {
            id: focusContainer
            width: 240; height: 120

            Rectangle {
                id: slHost
                width: 100; height: 32; radius: 3
                property int clicks: 0
                StateLayer {
                    id: slNonFocus
                    onClicked: slHost.clicks++
                }
            }

            Rectangle {
                id: slFocusHost
                y: 40; width: 100; height: 32; radius: 3
                property int clicks: 0
                StateLayer {
                    id: slFocus
                    focusable: true
                    accessibleName: "Focusable Wash"
                    accessibleDescription: "Activates action"
                    onClicked: slFocusHost.clicks++
                }
            }

            TactileLayer {
                id: tlNonFocus
                x: 120; width: 100; height: 32
                interactive: true
            }

            TactileLayer {
                id: tlFocus
                x: 120; y: 40; width: 100; height: 32
                interactive: true
                focusable: true
                accessibleName: "Focusable Tactile"
                accessibleDescription: "Tactile action"
            }
        }

        Item {
            id: colorProbeHost
            y: 130; width: 140; height: 80

            StyledRect {
                id: probeRect
                width: 20; height: 20
                color: Signal.palette.panel
            }

            StyledClippingRect {
                id: probeClip
                x: 24; width: 20; height: 20
                color: Signal.palette.panel
            }

            StyledText {
                id: probeText
                x: 48; text: "probe"
                color: Signal.palette.ink
            }

            StyledTextField {
                id: probeField
                y: 24; width: 80; height: 24
                text: "probe"
            }

            StyledRect {
                id: animProbeRect
                y: 52; width: 20; height: 20
                color: "#112233"
            }

            StyledClippingRect {
                id: animProbeClip
                x: 24; y: 52; width: 20; height: 20
                color: "#112233"
            }

            StyledText {
                id: animProbeText
                x: 48; y: 52; text: "a"
                color: "#112233"
            }

            StyledTextField {
                id: animProbeField
                x: 72; y: 52; width: 40; height: 20
                color: "#112233"
                placeholderTextColor: "#223344"
            }
        }
    }

    property bool _d16InFlight: false
    property string _d16Phase: ""
    property int _d16StepChecks: 0
    property int _d16RevBefore: 0
    property bool _revisionFiredWhileActive: false

    function _fail(msg) {
        console.error("OFFSCREEN_FAIL: " + msg);
        Qt.exit(1);
    }

    function _assertEq(name, got, exp) {
        if (got !== exp) {
            _fail(name + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
            throw new Error(name + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
        }
    }

    function _startMidflightPhase(phaseName) {
        Signal.cancelPreview();
        Config.appearance.reducedMotion = false;
        Config.appearance.highContrast = false;
        Signal.applyBuiltInTheme("hornero-signal-night");
        shellRoot._d16StepChecks = 0;
        shellRoot._d16Phase = phaseName;
        shellRoot._d16InFlight = true;
        if (!Signal.beginPreview(Signal.builtInThemes["hornero-signal-day"]))
            throw new Error(phaseName + ": Signal.beginPreview failed");
        shellRoot._assertEq(phaseName + ".active.start", Signal.transitionActive, true);
    }

    function _runThemePipelineChecks() {
        // ThemePipeline empty "" preserve-current vs null defaultWallpaper & gtkColorScheme "follow"
        // Run after D16 midflight checks so async Config.save() / FileView.reload() never races with highContrast.
        ThemeCatalogue.themes = [{
            id: "test-pack",
            name: "Test Pack",
            mode: "dark",
            colorOnly: false,
            defaultWallpaper: "w.png",
            wallpaperPath: "/tmp/test-pack-default.png",
            palette: Signal.builtInThemes["hornero-signal-night"].palette
        }, {
            id: "follow-light",
            name: "Follow Light",
            mode: "light",
            colorOnly: true,
            gtkColorScheme: "follow",
            palette: Signal.builtInThemes["hornero-signal-day"].palette
        }, {
            id: "follow-dark",
            name: "Follow Dark",
            mode: "dark",
            colorOnly: true,
            gtkColorScheme: "follow",
            palette: Signal.builtInThemes["hornero-signal-night"].palette
        }];
        ThemePipeline._applyTheme("test-pack", "");
        _assertEq("pipeline.preserve", ThemePipeline._pendingWallpaper, "");
        ThemePipeline._applyTheme("test-pack", null);
        _assertEq("pipeline.default", ThemePipeline._pendingWallpaper, "/tmp/test-pack-default.png");
        _assertEq("pipeline.resolveFollowLight", ThemePipeline.resolveGtkPreferDark({ gtkColorScheme: "follow" }, false), "false");
        _assertEq("pipeline.resolveFollowDark", ThemePipeline.resolveGtkPreferDark({ gtkColorScheme: "follow" }, true), "true");
        ThemePipeline._applyTheme("follow-light", "");
        _assertEq("pipeline.followLight", ThemePipeline._pendingGtkPreferDark, "false");
        ThemePipeline._applyTheme("follow-dark", "");
        _assertEq("pipeline.followDark", ThemePipeline._pendingGtkPreferDark, "true");
    }

    Timer {
        id: d16MidflightTimer
        interval: 25
        running: false
        repeat: false
        onTriggered: {
            if (shellRoot._d16Phase === "midflight_reduced") {
                shellRoot._d16RevBefore = Signal.paletteRevision;
                Config.appearance.reducedMotion = true;
                shellRoot._assertEq("d16.midReduced.inactive", Signal.transitionActive, false);
                shellRoot._assertEq("d16.midReduced.rev", Signal.paletteRevision, shellRoot._d16RevBefore + 1);
                shellRoot._assertEq("d16.midReduced.panel", String(Signal.palette.panel), "#f5f8fc");
                shellRoot._assertEq("d16.midReduced.revWhileActive", shellRoot._revisionFiredWhileActive, false);
                d16OrphanTimer.restart();
            } else if (shellRoot._d16Phase === "midflight_hc") {
                shellRoot._d16RevBefore = Signal.paletteRevision;
                Config.appearance.highContrast = true;
                shellRoot._assertEq("d16.midHc.inactive", Signal.transitionActive, false);
                shellRoot._assertEq("d16.midHc.rev", Signal.paletteRevision, shellRoot._d16RevBefore + 1);
                shellRoot._assertEq("d16.midHc.panel", String(Signal.palette.panel), "#101317");
                shellRoot._assertEq("d16.midHc.currentPanel", String(Signal.current.panel), "#f5f8fc");
                shellRoot._assertEq("d16.midHc.revWhileActive", shellRoot._revisionFiredWhileActive, false);
                d16OrphanTimer.restart();
            }
        }
    }

    Timer {
        id: d16OrphanTimer
        interval: 80
        running: false
        repeat: false
        onTriggered: {
            if (shellRoot._d16Phase === "midflight_reduced") {
                shellRoot._assertEq("d16.midReduced.orphanInactive", Signal.transitionActive, false);
                shellRoot._assertEq("d16.midReduced.noExtraRev", Signal.paletteRevision, shellRoot._d16RevBefore + 1);
                shellRoot._assertEq("d16.midReduced.noRevWhileActive", shellRoot._revisionFiredWhileActive, false);
                shellRoot._startMidflightPhase("midflight_hc");
            } else if (shellRoot._d16Phase === "midflight_hc") {
                shellRoot._assertEq("d16.midHc.orphanInactive", Signal.transitionActive, false);
                shellRoot._assertEq("d16.midHc.noExtraRev", Signal.paletteRevision, shellRoot._d16RevBefore + 1);
                shellRoot._assertEq("d16.midHc.noRevWhileActive", shellRoot._revisionFiredWhileActive, false);
                Config.appearance.highContrast = false;
                Signal.cancelPreview();
                Signal.applyBuiltInTheme("hornero-signal-night");
                shellRoot._runThemePipelineChecks();
                console.log("M1_3_OFFSCREEN_OK");
                Qt.quit();
            }
        }
    }

    Connections {
        target: Signal

        function onTransitionStepsChanged(): void {
            if (!shellRoot._d16InFlight || Signal.transitionSteps < 1)
                return;
            if (shellRoot._d16Phase === "oklab") {
                shellRoot._assertEq("d16.step.rect", String(probeRect.color), String(Signal.palette.panel));
                shellRoot._assertEq("d16.step.clip", String(probeClip.color), String(Signal.palette.panel));
                shellRoot._assertEq("d16.step.text", String(probeText.color), String(Signal.palette.ink));
                shellRoot._assertEq("d16.step.field", String(probeField.color), String(Signal.palette.ink));
                shellRoot._assertEq("d16.step.placeholder", String(probeField.placeholderTextColor), String(Signal.palette.ruleStrong));
                shellRoot._d16StepChecks++;
            } else if ((shellRoot._d16Phase === "midflight_reduced" || shellRoot._d16Phase === "midflight_hc") && shellRoot._d16StepChecks === 0) {
                shellRoot._d16StepChecks++;
                d16MidflightTimer.restart();
            }
        }

        function onPaletteRevisionChanged(): void {
            if (Signal.transitionActive)
                shellRoot._revisionFiredWhileActive = true;
            if (!shellRoot._d16InFlight || Signal.transitionActive)
                return;
            if (shellRoot._d16Phase === "oklab") {
                shellRoot._d16InFlight = false;
                if (shellRoot._d16StepChecks < 2)
                    shellRoot._fail("d16.steps: expected >= 2 OKLab step checks, got " + shellRoot._d16StepChecks);
                shellRoot._assertEq("d16.done.inactive", Signal.transitionActive, false);
                shellRoot._assertEq("d16.done.rect", String(probeRect.color), "#f5f8fc");
                shellRoot._assertEq("d16.done.clip", String(probeClip.color), "#f5f8fc");
                shellRoot._assertEq("d16.done.text", String(probeText.color), "#283344");
                shellRoot._assertEq("d16.done.field", String(probeField.color), "#283344");
                shellRoot._assertEq("d16.done.placeholder", String(probeField.placeholderTextColor), "#7a8798");
                shellRoot._startMidflightPhase("midflight_reduced");
            }
        }
    }

    Timer {
        interval: 4000
        running: true
        repeat: false
        onTriggered: {
            shellRoot._fail("M1_3_OFFSCREEN_TIMEOUT (d16InFlight=" + shellRoot._d16InFlight + ", steps=" + shellRoot._d16StepChecks + ", active=" + Signal.transitionActive + ", rev=" + Signal.paletteRevision + ")");
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            const results = {};
            const assertEq = (name, got, exp) => {
                shellRoot._assertEq(name, got, exp);
            };

            // 1. Default Balanced + Everyday
            assertEq("bal.profile", Appearance.anim.motionProfile, "balanced");
            assertEq("bal.level", Appearance.anim.effectiveLevel, "standard");
            assertEq("bal.scale", Appearance.anim.profileScale, 1.0);
            assertEq("bal.ambient", Appearance.anim.ambientIntensity, 0.6);
            assertEq("bal.themeMs", Appearance.anim.themeTransitionMs, 320);
            assertEq("bal.wallMs", Appearance.anim.wallpaperRevealMs, 600);
            assertEq("bal.style", Appearance.anim.curves.style, "smooth");
            assertEq("bal.choreo.quick", Choreography.quick, 90);
            assertEq("bal.choreo.settle", Choreography.settle, 320);
            assertEq("bal.choreo.ambientActive", Choreography.ambientActive, true);
            assertEq("bal.theme.reduced", PluginKit.Theme.reducedMotion, false);
            assertEq("bal.theme.ambientActive", PluginKit.Theme.ambientActive, true);

            // 2. Expressive
            Config.appearance.motionProfile = "expressive";
            assertEq("exp.level", Appearance.anim.effectiveLevel, "full");
            assertEq("exp.scale", Appearance.anim.profileScale, 1.15);
            assertEq("exp.ambient", Appearance.anim.ambientIntensity, 1.0);
            assertEq("exp.themeMs", Appearance.anim.themeTransitionMs, 420);
            assertEq("exp.wallMs", Appearance.anim.wallpaperRevealMs, 700);
            assertEq("exp.style", Appearance.anim.curves.style, "lively");
            assertEq("exp.choreo.quick", Choreography.quick, 103);
            assertEq("exp.choreo.settle", Choreography.settle, 368);
            assertEq("exp.theme.dur", PluginKit.Theme.effectiveDuration(100), 115);

            // 3. Performance (0.6x scale without double-halving, 0% overshoot, smooth MotionAnim settle fallback)
            Config.appearance.motionProfile = "performance";
            assertEq("perf.level", Appearance.anim.effectiveLevel, "reduced");
            assertEq("perf.spatial", Appearance.anim.spatial, false);
            assertEq("perf.scale", Appearance.anim.profileScale, 0.6);
            assertEq("perf.ambient", Appearance.anim.ambientIntensity, 0.0);
            assertEq("perf.themeMs", Appearance.anim.themeTransitionMs, 160);
            assertEq("perf.wallMs", Appearance.anim.wallpaperRevealMs, 280);
            assertEq("perf.style", Appearance.anim.curves.style, "snappy");
            assertEq("perf.overshoot", Appearance.anim.curves.settleOvershoot, 0);
            assertEq("perf.choreo.morph", Choreography.morph, false);
            assertEq("perf.choreo.ambientActive", Choreography.ambientActive, false);
            assertEq("perf.choreo.quick", Choreography.quick, 54);
            assertEq("perf.choreo.medium", Choreography.medium, 144);
            assertEq("perf.choreo.settle", Choreography.settle, 0);
            assertEq("perf.choreo.settleFast", Choreography.settleFast, 0);
            assertEq("perf.anim.settle.dur", settleAnim.duration, 144);
            assertEq("perf.anim.settleExplicit.dur", settleExplicitAnim.duration, 144);
            assertEq("perf.anim.settleFastExplicit.dur", settleFastExplicitAnim.duration, 96);
            assertEq("perf.theme.settle", PluginKit.Theme.duration("settle"), 192);
            assertEq("perf.theme.settleFast", PluginKit.Theme.duration("settleFast"), 132);
            assertEq("perf.theme.reduced", PluginKit.Theme.reducedMotion, false);
            assertEq("perf.theme.spatial", PluginKit.Theme.spatial, false);
            assertEq("perf.theme.travel", PluginKit.Theme.effectiveTravel(16), 4);
            assertEq("perf.choreo.negTravel", Choreography.effectiveTravel(-16), -4);
            assertEq("perf.choreo.smallNegTravel", Choreography.effectiveTravel(-2), -2);
            assertEq("perf.theme.negTravel", PluginKit.Theme.effectiveTravel(-16), -4);
            assertEq("perf.theme.dur", PluginKit.Theme.effectiveDuration(100), 60);
            probeMenu.expanded = true;
            assertEq("perf.menu.expanded", probeMenu.expanded, true);
            probeMenu.expanded = false;

            // 4. Focus Experience mode with Balanced (0.5x scale, reducedMotion stays false) + Focus + Expressive
            Config.appearance.motionProfile = "balanced";
            Experience.set("focus", "user");
            assertEq("focus.level", Appearance.anim.effectiveLevel, "reduced");
            assertEq("focus.choreo.quick", Choreography.quick, 45);
            assertEq("focus.choreo.fade", Choreography.fade, 45);
            assertEq("focus.app.fade", Appearance.anim.durations.fade, 45);
            assertEq("focus.theme.fade", PluginKit.Theme.duration("fade"), 45);
            assertEq("focus.choreo.fadeIn", Choreography.fadeIn, 80);
            assertEq("focus.choreo.settle", Choreography.settle, 0);
            assertEq("focus.choreo.ambientActive", Choreography.ambientActive, false);
            assertEq("focus.anim.settle.dur", settleAnim.duration, 120);
            assertEq("focus.anim.settleExplicit.dur", settleExplicitAnim.duration, 120);
            assertEq("focus.choreo.eff", Choreography.effectiveDuration(100), 50);
            assertEq("focus.theme.reduced", PluginKit.Theme.reducedMotion, false);
            assertEq("focus.theme.ambientActive", PluginKit.Theme.ambientActive, false);
            assertEq("focus.theme.settle", PluginKit.Theme.duration("settle"), 160);
            assertEq("focus.theme.dur", PluginKit.Theme.effectiveDuration(100), 50);
            assertEq("focus.theme.travel", PluginKit.Theme.effectiveTravel(16), 4);
            assertEq("focus.theme.negTravel", PluginKit.Theme.effectiveTravel(-16), -4);

            Config.appearance.motionProfile = "expressive";
            assertEq("focusExp.choreo.fade", Choreography.fade, 52);
            assertEq("focusExp.app.fade", Appearance.anim.durations.fade, 52);
            assertEq("focusExp.theme.fade", PluginKit.Theme.duration("fade"), 52);
            assertEq("focusExp.app.short", Appearance.anim.durations.short, 92);
            assertEq("focusExp.choreo.fadeIn", Choreography.fadeIn, 92);
            assertEq("focusExp.ambient", Appearance.anim.ambientIntensity, 0.0);
            assertEq("focusExp.choreo.ambientActive", Choreography.ambientActive, false);
            assertEq("focusExp.theme.ambientActive", PluginKit.Theme.ambientActive, false);
            Config.appearance.motionProfile = "balanced";

            // 5. Gaming Experience lock & restore without mutating saved Config.appearance.motionProfile
            Config.appearance.motionProfile = "expressive";
            Experience.set("gaming", "user");
            assertEq("gaming.saved", Config.appearance.motionProfile, "expressive");
            assertEq("gaming.profile", Appearance.anim.motionProfile, "reduced");
            assertEq("gaming.level", Appearance.anim.effectiveLevel, "off");
            assertEq("gaming.reduced", Appearance.anim.reduced, true);
            assertEq("gaming.fade", Choreography.fade, 90);
            assertEq("gaming.fadeIn", Choreography.fadeIn, 90);
            assertEq("gaming.settleAnim", settleAnim.duration, 0);
            assertEq("gaming.theme.profile", PluginKit.Theme.motionProfile, "reduced");
            assertEq("gaming.theme.reduced", PluginKit.Theme.reducedMotion, true);
            Experience.set("everyday", "user");
            assertEq("gaming.restore.profile", Appearance.anim.motionProfile, "expressive");
            Config.appearance.motionProfile = "balanced";

            // 6. SystemMotion & bouncy normalization & clamps
            SystemMotion._parse("false");
            assertEq("sys.reduced", Appearance.anim.reduced, true);
            assertEq("sys.profile", Appearance.anim.motionProfile, "reduced");
            SystemMotion._parse("true");
            assertEq("sys.restored", Appearance.anim.reduced, false);
            Config.appearance.anim.curveStyle = "bouncy";
            assertEq("bouncy.style", Appearance.anim.curves.style, "lively");
            Config.appearance.anim.curveStyle = "smooth";
            Config.appearance.anim.trailRatio = 9.0;
            assertEq("trail.max", Appearance.anim.trailRatio, 2.5);
            Config.appearance.anim.trailRatio = 0.2;
            assertEq("trail.min", Appearance.anim.trailRatio, 1.0);
            Config.appearance.anim.trailRatio = 1.6;
            Config.appearance.anim.durations.scale = -2.0;
            assertEq("scale.min", Appearance.anim.durations.scale, 0);
            Config.appearance.anim.durations.scale = 1.0;

            // 7. AnchoredSurface >200px enter fallback, <=8px cap, and _end() frameAnim stop
            assertEq("surf.250", JSON.stringify(surface._curveFor(false, 250)), JSON.stringify(Choreography.curves.enter));
            assertEq("surf.100", JSON.stringify(surface._curveFor(false, 100)), JSON.stringify(Choreography.curves.settle));
            Config.appearance.anim.curveStyle = "lively";
            assertEq("surf.160.lively", JSON.stringify(surface._curveFor(false, 160)), JSON.stringify(Choreography.curves.enter));
            Config.appearance.anim.curveStyle = "smooth";
            surface.open = true;
            surface.open = false;
            assertEq("surf.phase.closing", surface.phase, "closing");

            zeroPrefSurface.open = true;
            assertEq("surf.zeroPref._morphing", zeroPrefSurface._morphing, false);
            zeroPrefSurface.open = false;

            Config.appearance.anim.durations.scale = 0;
            surface.phase = "closed";
            surface.open = true;
            assertEq("surf.scale0._morphing", surface._morphing, false);
            surface.open = false;
            Config.appearance.anim.durations.scale = 1.0;

            // 8. StateLayer & TactileLayer opt-in focusable parity
            assertEq("sl.nonfocus.tab", slNonFocus.activeFocusOnTab, false);
            assertEq("sl.focus.tab", slFocus.activeFocusOnTab, true);
            assertEq("sl.focus.name", slFocus.Accessible.name, "Focusable Wash");
            slFocus.clicked(null);
            assertEq("sl.focus.clicks", slFocusHost.clicks, 1);
            assertEq("tl.nonfocus.tab", tlNonFocus.activeFocusOnTab, false);
            assertEq("tl.focus.tab", tlFocus.activeFocusOnTab, true);
            assertEq("tl.focus.name", tlFocus.Accessible.name, "Focusable Tactile");

            // 9. Niri live fullscreen detection & WindowOpenedOrChanged focus coherence
            Niri.consumeEventLine(JSON.stringify({
                WorkspacesChanged: { workspaces: [{ id: 1, output: "DP-1", idx: 1, is_active: true, is_focused: true }] }
            }));
            Niri.consumeEventLine(JSON.stringify({
                WindowsChanged: { windows: [
                    { id: 7, workspace_id: 1, is_focused: true, is_fullscreen: false },
                    { id: 10, workspace_id: 1, is_focused: false, is_fullscreen: false }
                ] }
            }));
            assertEq("niri.fs.false", Niri.hasFullscreenOnFocusedOutput(), false);
            Niri.consumeEventLine(JSON.stringify({
                WindowOpenedOrChanged: { window: { id: 7, workspace_id: 1, is_focused: true, is_fullscreen: true } }
            }));
            assertEq("niri.fs.true", Niri.hasFullscreenOnFocusedOutput(), true);
            assertEq("niri.fs.out", Niri.hasFullscreenOnOutput("DP-1"), true);
            Niri.consumeEventLine(JSON.stringify({ WindowFocusChanged: { id: 10 } }));
            assertEq("niri.focus.10", Niri.focusedWindow.id, 10);
            Niri.consumeEventLine(JSON.stringify({
                WindowOpenedOrChanged: { window: { id: 20, workspace_id: 1, is_focused: true, is_fullscreen: false } }
            }));
            assertEq("niri.focus.20", Niri.focusedWindow.id, 20);
            Niri.consumeEventLine(JSON.stringify({
                WindowOpenedOrChanged: { window: { id: 20, workspace_id: 1, is_focused: false, is_fullscreen: false } }
            }));
            assertEq("niri.focus.lost", Niri.focusedWindow, null);

            // 11. D16 OKLab transition gating vs normal CAnim behavior
            Config.appearance.motionProfile = "balanced";
            Config.appearance.reducedMotion = false;
            assertEq("d16.idle", Signal.transitionActive, false);
            assertEq("d16.canim.dur", Appearance.anim.durations.medium, 240);
            animProbeRect.color = "#cc4422";
            assertEq("d16.outside.rect.animated", String(animProbeRect.color), "#112233");
            animProbeClip.color = "#cc4422";
            assertEq("d16.outside.clip.animated", String(animProbeClip.color), "#112233");
            animProbeText.color = "#cc4422";
            assertEq("d16.outside.text.animated", String(animProbeText.color), "#112233");
            animProbeField.color = "#cc4422";
            assertEq("d16.outside.field.animated", String(animProbeField.color), "#112233");
            animProbeField.placeholderTextColor = "#44cc22";
            assertEq("d16.outside.placeholder.animated", String(animProbeField.placeholderTextColor), "#223344");

            Config.appearance.reducedMotion = true;
            assertEq("d16.reduced.dur", Appearance.anim.durations.medium, 0);
            Config.appearance.reducedMotion = false;

            Signal.applyBuiltInTheme("hornero-signal-night");
            assertEq("d16.night.rect", String(probeRect.color), "#1b2430");
            shellRoot._d16StepChecks = 0;
            shellRoot._d16Phase = "oklab";
            shellRoot._d16InFlight = true;
            if (!Signal.beginPreview(Signal.builtInThemes["hornero-signal-day"]))
                throw new Error("d16: Signal.beginPreview failed");
            assertEq("d16.active.start", Signal.transitionActive, true);
        }
    }
}
""",
        encoding="utf-8",
    )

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
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=120,
        env=env,
        cwd=tmp_path,
        check=False,
    )
    out = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    assert proc.returncode == 0, out[-3000:]
    assert "M1_3_OFFSCREEN_OK" in out, out[-3000:]
    assert "Binding loop detected" not in out, out[-3000:]


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_anchored_surface_async_resize_no_binding_loop(tmp_path):
    """M4 E2E regression: opening AnchoredSurface, resizing preferredWidth/Height
    asynchronously, triggering hysteresis flips, and rapid mid-open page switches
    must never trigger a QML `placement` binding loop while preserving previousSide."""
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.components.placement

ShellRoot {
    id: shellRoot

    function _fail(msg) {
        console.error("ANCHORED_RESIZE_FAIL: " + msg);
        Qt.exit(1);
    }

    function _assertEq(name, got, exp) {
        if (got !== exp) {
            _fail(name + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
            throw new Error(name);
        }
    }

    Window {
        id: win
        width: 800
        height: 600
        visible: true

        Item {
            id: trig
            x: 120
            y: 460
            width: 40
            height: 24
        }

        AnchoredSurface {
            id: surf
            anchorItem: trig
            bounds: Qt.rect(0, 0, 800, 600)
            preferredSide: "below"
            preferredWidth: 220
            preferredHeight: 60
        }

        AnchoredSurface {
            id: declOpenAnchored
            anchorItem: trig
            bounds: Qt.rect(0, 0, 800, 600)
            preferredSide: "below"
            preferredWidth: 160
            preferredHeight: 60
            key: "decl"
            open: true
        }

        AnchoredSurface {
            id: declOpenCentred
            centred: true
            bounds: Qt.rect(0, 0, 800, 600)
            preferredWidth: 200
            preferredHeight: 100
            open: true
        }
    }

    Component {
        id: dynSurfComp

        AnchoredSurface {
            anchorItem: trig
            bounds: Qt.rect(0, 0, 800, 600)
            preferredSide: "below"
            preferredWidth: 140
            preferredHeight: 50
            open: false
        }
    }

    property bool _awaitingClose: false
    property var _dynOpen: null

    Connections {
        target: surf

        function onClosed(): void {
            if (!shellRoot._awaitingClose)
                return;
            shellRoot._awaitingClose = false;
            shellRoot._assertEq("closed.phase", surf.phase, "closed");
            // Reopen with room on both sides: previousSide hysteresis must have reset -> "below".
            surf.preferredWidth = 240;
            surf.preferredHeight = 140;
            surf.open = true;
            shellRoot._assertEq("reopen.resetToBelow", surf.placement.side, "below");
            console.log("ANCHORED_RESIZE_OK");
            Qt.quit();
        }
    }

    Timer {
        id: step1
        interval: 120
        running: true
        repeat: false
        onTriggered: {
            shellRoot._assertEq("declOpenAnchored.shown", declOpenAnchored.shown, true);
            shellRoot._assertEq("declOpenAnchored.side", declOpenAnchored.placement.side, "below");
            shellRoot._assertEq("declOpenAnchored.targetW", declOpenAnchored.target.width, 160);
            shellRoot._assertEq("declOpenAnchored.targetH", declOpenAnchored.target.height, 60);
            shellRoot._assertEq("declOpenAnchored.geom", declOpenAnchored.width > 0 && declOpenAnchored.height > 0, true);

            shellRoot._assertEq("declOpenCentred.shown", declOpenCentred.shown, true);
            shellRoot._assertEq("declOpenCentred.side", declOpenCentred.placement.side, "center");
            shellRoot._assertEq("declOpenCentred.x", declOpenCentred.x, 300);
            shellRoot._assertEq("declOpenCentred.y", declOpenCentred.y, 250);
            shellRoot._assertEq("declOpenCentred.width", declOpenCentred.width, 200);
            shellRoot._assertEq("declOpenCentred.height", declOpenCentred.height, 100);

            shellRoot._dynOpen = dynSurfComp.createObject(win, { open: true });
            shellRoot._assertEq("dynOpen.created", shellRoot._dynOpen !== null, true);
            shellRoot._assertEq("dynOpen.shown", shellRoot._dynOpen.shown, true);
            shellRoot._assertEq("dynOpen.side", shellRoot._dynOpen.placement.side, "below");
            shellRoot._assertEq("dynOpen.targetW", shellRoot._dynOpen.target.width, 140);
            shellRoot._assertEq("dynOpen.targetH", shellRoot._dynOpen.target.height, 50);

            surf.open = true;
            shellRoot._assertEq("open.side", surf.placement.side, "below");
            step2.start();
        }
    }

    Timer {
        id: step2
        interval: 60
        running: false
        repeat: false
        onTriggered: {
            shellRoot._assertEq("dynOpen.geom", shellRoot._dynOpen.width > 0 && shellRoot._dynOpen.height > 0, true);
            // Async resize (e.g. WeatherPopout growth): exceeds room below -> flips to "above".
            surf.preferredWidth = 280;
            surf.preferredHeight = 140;
            shellRoot._assertEq("asyncResize.flipAbove", surf.placement.side, "above");
            step3.start();
        }
    }

    Timer {
        id: step3
        interval: 60
        running: false
        repeat: false
        onTriggered: {
            // Move trigger where both below and above fit: hysteresis keeps "above".
            trig.y = 260;
            surf.preferredWidth = 300;
            surf.preferredHeight = 140;
            shellRoot._assertEq("hysteresis.keepAbove", surf.placement.side, "above");
            step4.start();
        }
    }

    Timer {
        id: step4
        interval: 60
        running: false
        repeat: false
        onTriggered: {
            // Rapid mid-open page-to-page dimension transitions while open.
            surf.key = "audio";
            surf.preferredWidth = 320;
            surf.preferredHeight = 300;
            surf.key = "kblayout";
            surf.preferredWidth = 315;
            surf.preferredHeight = 243;
            surf.key = "network";
            surf.preferredWidth = 352;
            surf.preferredHeight = 306;
            surf.key = "compact";
            surf.preferredWidth = 240;
            surf.preferredHeight = 140;
            shellRoot._assertEq("rapid.finalBelow", surf.placement.side, "below");
            // Flip back to above via resize before closing, then verify close resets hysteresis.
            trig.y = 460;
            shellRoot._assertEq("rapid.backAbove", surf.placement.side, "above");
            trig.y = 260;
            shellRoot._assertEq("rapid.hysteresisAbove", surf.placement.side, "above");
            shellRoot._awaitingClose = true;
            surf.open = false;
        }
    }

    Timer {
        interval: 4000
        running: true
        repeat: false
        onTriggered: shellRoot._fail("ANCHORED_RESIZE_TIMEOUT (phase=" + surf.phase + ")")
    }
}
""",
        encoding="utf-8",
    )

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
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=120,
        env=env,
        cwd=tmp_path,
        check=False,
    )
    out = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    assert proc.returncode == 0, out[-3000:]
    assert "ANCHORED_RESIZE_OK" in out, out[-3000:]
    assert "Binding loop detected" not in out, out[-3000:]
