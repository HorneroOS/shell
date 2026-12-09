"""Wave 2B contracts: radial Bluetooth/Wi-Fi headers, circular BatteryGauge,
LiquidGauge multi-tab Audio mixer, and Vinyl/Crossfade/Cava Media players.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _strip_comments(src: str) -> str:
    return "\n".join(line.split("//", 1)[0] for line in src.splitlines())


def test_bluetooth_concentric_radar_and_no_scale_fight():
    bt = _read("modules/bar/popouts/Bluetooth.qml")
    # Old conflicting row animation removed so SurfacePage Stagger owns reveal.
    assert "scale: 0.7" not in bt
    assert "Component.onCompleted" not in bt

    # RadarOrbit header with strict visibility + discovering + reduced-motion + ambient gate.
    assert "RadarOrbit {" in bt
    assert "scanning: root.visible && root.discovering && !Appearance.anim.reduced && Choreography.ambientIntensity > 0" in bt
    assert 'qsTr("Scanning…")' in bt
    assert "primaryDevice" in bt
    assert "AnimatedNumber {" in bt
    assert "batteryAvailable" in bt
    assert "TactileLayer {" in bt
    assert "FocusRing {" in bt
    # Paired vs Available grouping without hard 5-item cap + PipeWire profile switcher + >=24px target.
    assert "sortedDevices.slice(0, 5)" not in bt
    assert "pairedDevices" in bt and "availableDevices" in bt
    assert "pactl" in bt and "set-card-profile" in bt
    assert "Math.max(24, connectIcon.implicitHeight" in bt


def test_network_radial_signal_panel_honest_states():
    net = _read("modules/bar/popouts/Network.qml")
    # Old conflicting row animations removed from both wireless and ethernet delegates.
    assert "scale: 0.7" not in net
    assert "Component.onCompleted" not in net

    # Radial signal header using RadarOrbit + real signal strength arc + AnimatedNumber.
    assert "RadarOrbit {" in net
    assert "scanning: root.visible && root.view === \"wireless\" && Network.wifiEnabled && Network.scanning && !Appearance.anim.reduced && Choreography.ambientIntensity > 0" in net
    assert "PathAngleArc {" in net
    assert "AnimatedNumber {" in net
    assert "Network.active.strength" in net
    assert "bandLabel(" in net
    assert "TactileLayer {" in net
    # Ethernet delegate focus/keyboard parity and >=24px connect targets.
    assert "id: ethActionTactile" in net
    assert 'activeFocusOnTab: root.view === "ethernet" && enabled' in net
    assert "FocusMode.handleTab(ethActionTactile" in net
    assert "Math.max(24, wirelessConnectIcon.implicitHeight" in net
    assert "Math.max(24, connectIcon.implicitHeight" in net
    # Honest offline and Ethernet states.
    assert 'qsTr("Wi-Fi is off")' in net
    assert 'qsTr("Not connected")' in net
    assert 'qsTr("Ethernet disconnected")' in net
    assert "Network.activeEthernet" in net


def test_battery_circular_ring_and_no_false_low_flash():
    gauge = _read("modules/bar/popouts/BatteryGauge.qml")
    pop = _read("modules/bar/popouts/Battery.qml")

    # Circular Shape ring + MotionAnim interpolation + AnimatedNumber telemetry.
    assert "Shape {" in gauge and "Shape.CurveRenderer" in gauge
    assert "PathAngleArc {" in gauge
    assert 'MotionAnim {' in gauge
    assert gauge.count("AnimatedNumber {") >= 3  # percentage, wattage, health
    assert "animateOnMount: false" in gauge
    assert "device?.changeRate" in gauge
    assert "device?.healthPercentage" in gauge

    # Low threshold must depend on authoritative ready + level, never interpolated values.
    assert "readonly property bool low: root.ready && !root.charging && root.level <= 0.2" in gauge
    assert "shownLevel" in gauge
    # Charging sheen gated by visibility, reducedMotion, and ambientIntensity using Choreography curve.
    assert "visible: root.charging && !root.reducedMotion && root.visible && Choreography.ambientIntensity > 0" in gauge
    assert "running: root.visible && root.charging && !root.reducedMotion && Choreography.ambientIntensity > 0" in gauge
    assert "Choreography.curves.standard" in gauge
    assert "Easing.InOutQuad" not in gauge

    # Power profile switching preserved with TactileLayer + keyboard radio a11y.
    assert "PowerProfile.PowerSaver" in pop
    assert "PowerProfile.Balanced" in pop
    assert "PowerProfile.Performance" in pop
    assert "TactileLayer" in pop
    assert "Accessible.RadioButton" in pop
    assert "Choreography.medium" in pop


def test_audio_liquid_gauge_slider_fallback_and_coherent_tabs():
    audio = _read("modules/bar/popouts/Audio.qml")

    # LiquidGauge hero + amplification indicator + auto/manual slider fallback.
    assert "LiquidGauge {" in audio
    assert "autoSliderFallback: Choreography.reducedMotion || Appearance.anim.motionProfile === \"performance\"" in audio
    assert "manualSliderMode" in audio
    assert "amplified: Audio.volume > 1.005" in audio
    assert "StyledSlider {" in audio
    assert 'qsTr("Volume")' in audio

    # Coherent 3-tab switcher with crossfade in the same surface (no blank Loader frames).
    assert "SegmentedControl {" in audio
    assert "FadeAnim {" in audio
    assert "showReadout: !root.amplified || Audio.muted" in audio
    assert 'qsTr("Studio · EQ bypassed")' in audio
    assert "horneroctl" in audio and "audio" in audio and "eq" in audio
    for tab_label in ('qsTr("Outputs")', 'qsTr("Inputs")', 'qsTr("Apps")'):
        assert tab_label in audio
    assert "Audio.sinks" in audio
    assert "Audio.sources" in audio
    assert "Audio.streams" in audio
    assert 'qsTr("No applications playing audio")' in audio

    # Semantic Signal.palette only (works across Dark and Light themes).
    assert "Signal.palette." in audio
    assert not re.search(r'"#[0-9a-fA-F]{3,8}"', _strip_comments(audio))


def test_dashboard_media_vinyl_crossfade_and_cava_gating():
    tab = _read("modules/dashboard/Media.qml")
    deck = _read("modules/dashboard/dash/Media.qml")

    for src in (tab, deck):
        assert "VinylDisc {" in src
        assert "CrossfadeImage {" in src
        assert "Config.dashboard.vinylMode" in src
        assert "Config.save()" in src
        assert "TactileLayer" in src
        assert "active: root.visible && root.playing && " in src
        assert "!Appearance.anim.reduced" in src

    # Tab offers bar vs radial/arc spectrum toggle driven by real Audio.cava.values.
    assert "spectrumMode" in tab
    assert "Instruments.Spectrum {" in tab
    assert "PathAngleArc {" in tab
    assert "Audio.cava.values" in tab
    assert 'qsTr("Switch to radial spectrum")' in tab
    assert 'qsTr("Switch to bar spectrum")' in tab

    # Synchronized Lyrics wiring, leak-proof refcounting, WCAG target & FocusRing.
    assert "Lyrics.acquire()" in tab
    assert "Lyrics.release()" in tab
    assert "Lyrics.refreshPosition()" in tab
    assert "Lyrics.previewPosition(" in tab
    assert "Lyrics.setOnlineFallbackEnabled(" in tab
    assert "Component.onDestruction:" in tab
    assert "Math.max(24," in tab
    assert "FocusMode.reportFocus(" in tab
    assert "FocusRing {" in tab

    # Dash media deck supports multi-player switching & opt-in tower lyrics.
    assert "Players.list.length > 1" in deck
    assert "property bool lyricsOpen: false" in deck
    assert "Lyrics.acquire()" in deck
    assert "Lyrics.release()" in deck
    assert "FocusRing {" in deck


def test_expressive_widgets_motion_accessibility_and_api():
    liquid = _read("components/widgets/LiquidGauge.qml")
    for prop in ("value", "muted", "stepSize", "showReadout", "fillColor", "crestColor", "bgColor", "borderColor", "accessibleName", "waveActive"):
        assert prop in liquid
    assert "signal valueModified(real newValue)" in liquid
    assert "signal muteToggled" in liquid
    assert "FocusMode.reportFocus(pointerArea.pressed)" in liquid
    assert "FocusMode.handleTab(" in liquid
    for key in ("Qt.Key_PageUp", "Qt.Key_PageDown", "Qt.Key_Home", "Qt.Key_End"):
        assert key in liquid
    assert "Choreography.effectiveDuration(1400)" in liquid
    assert "Choreography.effectiveDuration(1100)" in liquid
    assert "Choreography.curves.standard" in liquid
    assert "Easing.OutQuad" not in liquid

    radar = _read("components/widgets/RadarOrbit.qml")
    for prop in ("scanning", "nodes", "ringCount", "ringColor", "sweepColor", "nodeColor", "sweepDurationMs", "accessibleName"):
        assert prop in radar
    assert "signal nodeClicked(int index, var node)" in radar
    assert "Choreography.ambientIntensity > 0" in radar
    assert "Choreography.effectiveDuration(root.sweepDurationMs)" in radar
    assert "width: 24" in radar and "height: 24" in radar
    assert "activeFocusOnTab:" in radar
    assert "FocusRing {" in radar

    vinyl = _read("components/widgets/VinylDisc.qml")
    for prop in ("source", "playing", "spinEnabled", "rpm", "accessibleName", "shouldSpin"):
        assert prop in vinyl
    assert "Choreography.ambientIntensity > 0" in vinyl

    extra = _read("components/widgets/ExtraIndicator.qml")
    assert "required property int extra" in extra
    assert "FadeAnim {}" in extra
    assert "enabled: Choreography.spatial" in extra
    assert "MotionAnim {" in extra

    chart = _read("components/widgets/AnimatedBarChart.qml")
    assert "Accessible.description:" in chart
    assert "enabled: root.visible && Choreography.animated" in chart
    assert "ColorAnimation {" in chart
