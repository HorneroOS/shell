"""Visual Personalities (R1.1, R1.2, R1.3) & Q-09/Q-10 decoupling contracts."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
import pluginkit_harness as pk_harness

PERSONALITIES = ("cozy", "signal", "kawaii", "quiet", "neo", "arcade")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ── 1. Schema, Config Serialization & Factory Default Contracts ───────────────


def test_appearance_personality_schema_serialization_and_factory_default():
    cfg_schema = _read("config/AppearanceConfig.qml")
    assert 'property string personality: "cozy"' in cfg_schema

    config_qml = _read("config/Config.qml")
    serialize_fn = config_qml.split("function serializeAppearance(): var {", 1)[1].split("\n    }\n", 1)[0]
    assert "personality: appearance.personality" in serialize_fn

    factory = json.loads(_read("config/shell.default.json"))
    assert factory["appearance"]["personality"] == "cozy"

    ranges = json.loads(_read("config/ranges.json"))["ranges"]
    assert "appearance.personality" not in ranges


def test_appearance_and_visual_tokens_static_contracts():
    app = _read("config/Appearance.qml")
    for pid in PERSONALITIES:
        assert f'"{pid}"' in app
    for field in (
        "id",
        "roundingBias",
        "effectiveRounding",
        "borderWidth",
        "surfaceStyle",
        "atmosphereBias",
        "curveBias",
        "suggestedWorkspaceFace",
        "chipStyle",
    ):
        assert field in app, f"Appearance.personality missing {field}"

    tokens = _read("services/VisualTokens.qml")
    for tok in (
        "personality",
        "strokeWidth",
        "glowWeight",
        "crestContrast",
        "cornerRadius",
        "scanlineIntensity",
        "trackStyle",
        "bevelOpacity",
    ):
        assert f"readonly property" in tokens and tok in tokens, f"VisualTokens missing {tok}"
    assert "atmosphereBias.scanlines" in tokens, "VisualTokens.scanlineIntensity must read atmosphereBias.scanlines"

    atmo = _read("services/Atmosphere.qml")
    assert "Appearance.personality.atmosphereBias" in atmo
    for key in ("lamp", "grain", "scanlines", "mascot"):
        assert key in atmo, f"Atmosphere.qml missing {key} bias wiring"
    assert "effectiveLevels" in atmo

    mini = _read("modules/welcome/components/LiveDesktopMini.qml")
    assert "Appearance.personality.chipStyle" in mini

    ws = _read("modules/welcome/scenes/WorkstationScene.qml")
    assert "Appearance.rounding.small" not in ws


def test_widgets_and_q09_q10_decoupling_contracts():
    for rel in (
        "components/widgets/SignalSeekBar.qml",
        "components/widgets/SignalHistoryGraph.qml",
        "components/widgets/OrbitalClockWeather.qml",
        "components/widgets/LiquidGauge.qml",
        "components/clearink/ClearInkHalo.qml",
        "modules/wallpaper/CarouselCard.qml",
    ):
        src = _read(rel)
        assert "VisualTokens." in src, f"{rel} must consume VisualTokens"

    # Q-09: fallback seconds Shape isolated on !root.secondsArcShaderActive
    ocw = _read("components/widgets/OrbitalClockWeather.qml")
    assert "id: secondsArcFallbackShape" in ocw
    fallback_block = ocw.split("id: secondsArcFallbackShape", 1)[1].split("ShaderEffect {", 1)[0]
    assert "!root.secondsArcShaderActive" in fallback_block
    assert "secondsArcFallbackShape.visible ? ((Time.seconds * 6) - 90 - 30)" in fallback_block

    # Q-10: CarouselCard hidden pause guard
    card = _read("modules/wallpaper/CarouselCard.qml")
    assert "onVisibleChanged:" in card
    assert "shaderSettleTimer.stop()" in card
    assert "live: !card._shaderSettled ? card.visible :" in card


def test_pluginkit_personality_contracts():
    info = _read("plugin/qml/Hornero/PluginKit/PluginKitInfo.qml")
    assert "readonly property int apiLevel: 6" in info

    theme = _read("plugin/qml/Hornero/PluginKit/Theme.qml")
    for prop in ("readonly property string personality:", "readonly property var personalityMeta:", "readonly property var motion:"):
        assert prop in theme, prop
    for key in ("chipRadius", "cardRadius", "borderWidth", "borderColor", "accentWash", "subtleGlow", "cozyChips"):
        assert f'"{key}"' in theme, key

    for comp in ("UiCard.qml", "UiWell.qml", "UiChip.qml", "UiButton.qml", "UiScope.qml", "UiSparkline.qml"):
        src = _read(f"plugin/qml/Hornero/PluginKit/{comp}")
        assert "Theme.personality" in src, f"{comp} must consume Theme.personality / Theme.personalityMeta"


# ── 2. Offscreen Quickshell Runtime: Personalities, VisualTokens, Widgets ────


@requires_qs
def test_qs_personalities_visual_tokens_and_widget_decoupling(tmp_path: Path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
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
import qs.components.widgets
import qs.components.clearink
import qs.modules.wallpaper as WallMod
import Hornero.PluginKit 1.0 as PluginKit

ShellRoot {
    id: shellRoot

    function fail(msg) {
        console.error("PERSONALITY_FAIL: " + msg);
        Qt.exit(1);
    }

    function assertTrue(cond, msg) {
        if (!cond) {
            fail(msg);
            throw new Error(msg);
        }
    }

    function assertEq(got, exp, msg) {
        if (got !== exp) {
            fail(msg + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
            throw new Error(msg);
        }
    }

    Window {
        id: win
        width: 900
        height: 700
        visible: true

        SignalSeekBar {
            id: seek
            width: 240; height: 18
            value: 0.5
            playing: false
            available: true
        }

        SignalHistoryGraph {
            id: hist
            y: 30; width: 240; height: 60
            samples: [0.2, 0.4, 0.7, 0.5]
        }

        LiquidGauge {
            id: gauge
            y: 100; width: 64; height: 64
            value: 0.65
        }

        OrbitalClockWeather {
            id: ocw
            y: 180
            compact: true
            showCityHeader: false
        }

        Item {
            id: haloHost
            x: 300; y: 30; width: 40; height: 24
            Text { id: haloText; text: "12:00" }
            ClearInkHalo {
                id: halo
                sourceItem: haloText
                tone: ClearInk.neutral
                active: false
            }
        }

        WallMod.CarouselCard {
            id: card
            x: 300; y: 80
            index: 0
            isSelected: true
            carouselMode: true
            modelData: ({ path: "/tmp/nonexistent-wall.png", name: "Sample" })
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            // 1. Default factory personality is "cozy"
            assertEq(PluginKit.PluginKitInfo.apiLevel, 6, "PluginKit apiLevel preserved");
            assertEq(Config.appearance.personality, "cozy", "default config personality");
            assertEq(Appearance.personality.id, "cozy", "default resolved id");
            assertEq(Appearance.personality.surfaceStyle, "ceramic", "cozy surfaceStyle");
            assertEq(Appearance.personality.suggestedWorkspaceFace, "morph", "cozy face");
            assertEq(VisualTokens.trackStyle, "smooth", "cozy trackStyle");
            assertEq(PluginKit.Theme.personality, "cozy", "PluginKit Theme personality");
            assertEq(PluginKit.Theme.personalityMeta.cozyChips, true, "cozy chips default true");

            // 2. Unknown value falls back to "cozy"
            Config.appearance.personality = "not-a-real-personality";
            assertEq(Appearance.personality.id, "cozy", "unknown fallback id");
            assertEq(VisualTokens.personalityId, "cozy", "unknown fallback VisualTokens");

            // 3. Signal palette hexes remain unchanged across all 6 personalities
            const baseSignal = String(Signal.palette.signal);
            const basePanel = String(Signal.palette.panel);
            const expectedFaces = {
                cozy: "morph", signal: "plate", kawaii: "morph",
                quiet: "minimal", neo: "trace", arcade: "cockpit"
            };
            const expectedBias = {
                cozy: 1.25, signal: 1.0, kawaii: 1.6,
                quiet: 1.15, neo: 0.75, arcade: 0.5
            };
            const seenRadii = {};
            const seenStyles = {};
            for (const pid of ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"]) {
                Config.appearance.personality = pid;
                assertEq(Appearance.personality.id, pid, pid + ".id");
                assertEq(Appearance.personality.roundingBias, expectedBias[pid], pid + ".roundingBias");
                assertEq(Appearance.personality.suggestedWorkspaceFace, expectedFaces[pid], pid + ".face");
                assertEq(Config.appearance.rounding.scale, 1, pid + ".scale intact");
                assertEq(String(Signal.palette.signal), baseSignal, pid + ".palette.signal unchanged");
                assertEq(String(Signal.palette.panel), basePanel, pid + ".palette.panel unchanged");
                assertEq(PluginKit.Theme.personality, pid, pid + ".theme.personality");
                assertEq(PluginKit.Theme.personalityMeta.chipRadius, VisualTokens.cornerRadius, pid + ".chipRadius matches VisualTokens");
                assertTrue(VisualTokens.strokeWidth > 0, pid + ".strokeWidth > 0");
                assertTrue(VisualTokens.crestContrast > 0 && VisualTokens.crestContrast <= 1.0, pid + ".crestContrast bounded");
                assertEq(seek.visualCornerRadius, VisualTokens.cornerRadius, pid + ".seek.cornerRadius");
                assertEq(hist.strokeWidth > 0, true, pid + ".hist.strokeWidth");
                seenRadii[pid] = VisualTokens.cornerRadius;
                seenStyles[pid] = VisualTokens.trackStyle;
            }
            assertTrue(seenRadii.kawaii > seenRadii.signal && seenRadii.signal > seenRadii.arcade, "radius ordering kawaii > signal > arcade");
            assertEq(seenStyles.arcade, "stepped", "arcade trackStyle");

            // 4. Curve bias when curveStyle is factory "smooth"
            Config.appearance.anim.curveStyle = "smooth";
            Config.appearance.motionProfile = "balanced";
            Config.appearance.personality = "kawaii";
            assertEq(Appearance.anim.curves.style, "lively", "kawaii curveBias");
            Config.appearance.personality = "neo";
            assertEq(Appearance.anim.curves.style, "snappy", "neo curveBias");
            Config.appearance.personality = "cozy";
            assertEq(Appearance.anim.curves.style, "smooth", "cozy curveBias");

            // 5. High Contrast and Reduced Motion overrides stay authoritative
            Config.appearance.personality = "arcade";
            Config.appearance.highContrast = true;
            assertEq(VisualTokens.glowWeight, 0.0, "hc zeroes glowWeight");
            assertEq(VisualTokens.scanlineIntensity, 0.0, "hc zeroes scanlineIntensity");
            assertEq(VisualTokens.bevelOpacity, 0.0, "hc zeroes bevelOpacity");
            assertEq(VisualTokens.accentWash, 0.0, "hc zeroes accentWash");
            assertEq(VisualTokens.borderWidth, 1, "hc forces 1px borderWidth");
            assertEq(String(VisualTokens.borderColor), String(Signal.palette.ruleStrong), "hc uses ruleStrong");
            assertEq(PluginKit.Theme.personalityMeta.accentWash, 0.0, "hc PluginKit accentWash 0");
            Config.appearance.highContrast = false;

            Config.appearance.reducedMotion = true;
            assertEq(Appearance.anim.curves.style, "snappy", "reduced forces snappy");
            assertEq(Appearance.anim.durations.medium, 0, "reduced zeroes medium duration");
            assertEq(VisualTokens.glowWeight, 0.0, "reduced zeroes glowWeight");
            assertEq(PluginKit.Theme.motion.reducedMotion, true, "PluginKit Theme.motion.reducedMotion");
            assertEq(PluginKit.Theme.motion.effectiveDuration(200), 0, "PluginKit Theme.motion.effectiveDuration");
            Config.appearance.reducedMotion = false;

            // 6. Q-10 hidden pause in CarouselCard
            card.visible = false;
            assertEq(card._shaderSettled, true, "card hidden settles shader cache");

            console.log("PERSONALITIES_OFFSCREEN_OK");
            Qt.quit();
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
        "QT_QUICK_BACKEND": "software",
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
    assert "PERSONALITIES_OFFSCREEN_OK" in log, log[-2000:]
    assert "Binding loop" not in log, log[-2000:]
    assert "TypeError:" not in log, log[-2000:]
    assert "ReferenceError:" not in log, log[-2000:]


@pytest.mark.skipif(pk_harness.qmltestrunner() is None, reason="qmltestrunner not installed")
def test_pluginkit_personality_and_motion_runtime_offscreen(tmp_path: Path):
    pk_harness.build(tmp_path, experience="signal")
    test_qml = tmp_path / "tst_personality_pluginkit.qml"
    test_qml.write_text(
        """import QtQuick
import QtTest
import Hornero.PluginKit

Item {
    width: 420; height: 320

    UiCard {
        id: card
        channel: 1
        title: "Telemetry"
        context: "60 S"
        UiWell {
            id: well
            UiChip { id: chip; text: "LIVE"; tone: "live" }
        }
    }

    UiButton { id: btn; y: 120; text: "Apply"; variant: "secondary" }
    UiScope { id: scope; y: 160; width: 200; height: 80; samples: [0.2, 0.6, 0.4] }
    UiSparkline { id: spark; x: 220; y: 160; width: 120; height: 24; values: [0.1, 0.5, 0.8] }

    TestCase {
        name: "PluginKitPersonalityRuntime"
        function test_pluginkit_tokens_and_components() {
            compare(Theme.personality, "cozy");
            verify(Theme.personalityMeta.chipRadius > 0);
            verify(Theme.personalityMeta.cardRadius >= Theme.personalityMeta.chipRadius);
            compare(Theme.personalityMeta.borderWidth, 1);
            compare(Theme.personalityMeta.cozyChips, true);
            verify(Theme.motion.reducedMotion === false);
            verify(Theme.motion.effectiveDuration(100) > 0);
            compare(Theme.motion.effectiveTravel(12), 12);
            compare(card.radius, Theme.personalityMeta.cardRadius);
            compare(well.radius, Theme.personalityMeta.chipRadius);
            compare(scope.radius, Theme.personalityMeta.cardRadius);
            verify(chip.radius >= Theme.personalityMeta.chipRadius);
            verify(btn.implicitWidth > 0 && btn.implicitHeight > 0);
            verify(spark.traceStrokeWidth > 0);
        }
    }
}
""",
        encoding="utf-8",
    )
    res = pk_harness.run(test_qml, tmp_path)
    out = res.stdout + res.stderr
    assert "PluginKitPersonalityRuntime" in out, out
    assert ", 0 failed" in out, out
    assert res.returncode == 0, out
