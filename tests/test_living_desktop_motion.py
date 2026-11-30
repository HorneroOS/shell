"""Living Desktop Motion System, GPU shaders, Light Theme polish & PluginKit inheritance."""
import json
import re
import struct
import zlib
from pathlib import Path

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

    choreo = _read("components/motion/Choreography.qml")
    for token in ("motionProfile", "spatial", "morph", "ambientIntensity", "themeTransitionMs", "wallpaperRevealMs", "dataMs"):
        assert f"readonly property" in choreo and token in choreo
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
    assert "duration: 1100" in liquid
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
    for prop in ("motionProfile", "spatial", "animated", "ambientIntensity"):
        assert f"property " in theme and prop in theme
    assert "function effectiveDuration(ms: int): int" in theme
    assert "function effectiveTravel(px: real): real" in theme
