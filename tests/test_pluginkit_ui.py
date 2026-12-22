"""PluginKit 3 (Hornero Signal) component contract.

Static checks pin the public API and the Signal Bezel rules (roles only,
no Material names, no ripple/pill shapes, real-data instruments); the
offscreen runtime probes run the REAL Theme and Ui* files over stub shell
modules (tests/pluginkit_harness.py) for keyboard operation, reduced
motion and the instrument specimen.
"""

import re
from pathlib import Path

import pytest

import pluginkit_harness as harness

ROOT = Path(__file__).resolve().parents[1]
KIT = ROOT / "plugin/qml/Hornero/PluginKit"

UI_TYPES = [
    "UiText", "UiEyebrow", "UiIcon", "UiCard", "UiWell", "UiButton", "UiToggle",
    "UiSegmentedControl", "UiSlider", "UiTextField", "UiTextArea", "UiSpinBox", "UiComboBox", "UiMetric", "UiDetailRow", "UiActionRow", "UiChip",
    "UiProgress", "UiSegmentMeter", "UiMeterRow", "UiSparkline", "UiScope",
    "UiPartition", "UiState", "UiTooltip", "UiPopover", "UiStack", "UiScrollArea",
]
INTERACTIVE = ["UiButton", "UiToggle", "UiSegmentedControl", "UiSlider", "UiActionRow", "UiTextField", "UiTextArea",
               "UiSpinBox", "UiComboBox"]
ALLOWED_IMPORTS = {"QtQuick", "QtQuick.Controls", "QtQuick.Layouts", "QtQuick.Shapes",
                   "QtQuick.Effects", "qs.utils"}
HEX_COLOR = re.compile(r"#[0-9a-fA-F]{3,8}\b")
IMPORT_RE = re.compile(r"^\s*import\s+([A-Za-z0-9_.]+)", re.MULTILINE)
MATERIAL_THEME = re.compile(
    r"\bTheme\.(primary|onPrimary|surface\w*|onSurface\w*|secondary\w*|tertiary\w*|"
    r"error\w*|outline\w*|background|componentBorder|success|focusRing|fontFamily|"
    r"fontSize\w*|iconSize\w*|spacingSmall|spacingLarge|roundingSmall|duration[A-Z]\w*|"
    r"curve[A-Z]\w*|state\w*Opacity)\b")


def _src(name: str) -> str:
    return (KIT / f"{name}.qml").read_text(encoding="utf-8")


def _code(name: str) -> str:
    """Source without // comments (comments may name retired APIs)."""
    return re.sub(r"//[^\n]*", "", _src(name))


def test_qmldir_declares_all_ui_types():
    qmldir = (KIT / "qmldir").read_text(encoding="utf-8")
    assert "module Hornero.PluginKit" in qmldir
    for name in UI_TYPES:
        assert f"{name} 1.0 {name}.qml" in qmldir, name
        assert (KIT / f"{name}.qml").is_file(), name
    # Retired Material-era files stay gone.
    for retired in ("UiStateLayer", "ThemeBase"):
        assert not (KIT / f"{retired}.qml").exists(), retired
        assert retired not in qmldir, retired


def test_ui_files_import_only_allowed_modules():
    for name in UI_TYPES:
        imports = IMPORT_RE.findall(_src(name))
        assert imports, name
        for imported in imports:
            assert imported in ALLOWED_IMPORTS, (name, imported)


def test_ui_files_use_signal_roles_only():
    for name in UI_TYPES:
        src = _code(name)
        assert not HEX_COLOR.search(src), name
        assert "Theme." in src, name
        assert not MATERIAL_THEME.search(src), (name, MATERIAL_THEME.search(src))


def test_theme_exposes_signal_tokens():
    src = _src("Theme")
    for token in ("readonly property var palette: Signal.palette",
                  "readonly property var font: Appearance.font",
                  "readonly property var rounding: Appearance.rounding",
                  "readonly property var spacing: Appearance.spacing",
                  "readonly property var padding: Appearance.padding",
                  "readonly property var anim: Appearance.anim",
                  "readonly property bool highContrast: Config.appearance.highContrast",
                  "readonly property bool keyboardFocus: FocusMode.keyboard",
                  "function duration(name: string): int"):
        assert token in src, token
    # Experience-driven motion level, glow gate and telemetry cadence.
    # Mode, motion, glow, density and cadence come from the shell's
    # Experience service (one owner), never re-derived in PluginKit.
    assert "readonly property string experience: ExperienceBridge.mode" in src
    assert "readonly property string motionLevel: Appearance.anim.effectiveLevel" in src
    assert "readonly property bool glowEnabled: ExperienceBridge.glow" in src
    assert "readonly property bool scanlines: ExperienceBridge.scanlines" in src
    assert "readonly property int telemetryIntervalMs: ExperienceBridge.telemetryIntervalMs" in src
    assert "readonly property real glowBlur: 4" in src
    assert "readonly property real glowAlpha: Math.min(1, 0.4 * ExperienceBridge.glowIntensity)" in src
    bridge = _src("ExperienceBridge")
    for token in ("Experience.mode", "Experience.glow", "Experience.scanlines",
                  "Experience.telemetryIntervalMs", "Experience.density"):
        assert token in bridge, token
    # No Material aliases and no on*-beside-base trap: roles live on palette.
    assert not re.search(r"property\s+color\s+", src)


def test_interactive_ui_types_declare_accessible_name_and_focus():
    for name in INTERACTIVE:
        src = _src(name)
        assert "Accessible.name" in src, name
        assert "activeFocus" in src, name
        assert "activeFocusOnTab: enabled" in src, name
        assert "Theme.palette.focus" in src, name
        assert "Theme.keyboardFocus" in src, name


def test_no_ripple_scale_or_pill_shapes():
    for name in UI_TYPES:
        src = _code(name)
        assert "UiStateLayer" not in src and "ripple" not in src.lower(), name
        assert "radius: height / 2" not in src, name
        assert "radius: width / 2" not in src, name
        assert "scale:" not in src, name
        assert "Animation.Infinite" not in src, name


def test_uibutton_contract():
    src = _src("UiButton")
    assert 'property string variant: "secondary"' in src
    for variant in ("primary", "secondary", "quiet", "danger"):
        assert f'"{variant}"' in src, variant
    assert 'property string glyph: ""' in src and "property bool open" in src
    assert "iconName" not in src
    assert "Theme.palette.onSignal" in src and "Theme.palette.signal" in src
    # Rest → hover raised → pressed lifted; open = raised + signal underline.
    assert "Theme.palette.lifted" in src and "Theme.palette.raised" in src
    assert (
        "radius: Theme.rounding.small" in src
        or (
            "Theme.personalityMeta?.chipRadius ?? Theme.rounding.small" in src
            and "radius:" in src
        )
    )
    # Bar rails: quiet segment, narrow-rail fit, island styling.
    assert 'root.inBar ? "quiet"' in src
    assert "Text.Fit" in src and "Math.min(root.railWidth" in src
    assert "islandColoured" in src and "hostIconColor.a > 0" in src
    assert "Keys.onReturnPressed" in src and "Keys.onEnterPressed" in src


def test_text_roles_and_tabular_figures():
    src = _src("UiText")
    for role in ("body", "caption", "subtitle", "title", "eyebrow", "value", "readout", "display"):
        assert f'"{role}"' in src, role
    assert '"tnum": 1' in src
    assert "Font.AllUppercase" in src and "0.08" in src
    assert "Theme.font.family.mono" in src and "Theme.font.family.display" in src


def test_icon_takes_glyph_names_without_fill_axis():
    icon = _code("UiIcon")
    assert 'property string name: ""' in icon
    assert "Glyphs.glyph(root.name)" in icon
    assert "fill" not in icon.lower()
    for name in ("UiButton", "UiChip", "UiCard", "UiDetailRow"):
        assert 'property string glyph: ""' in _src(name), name
    action = _src("UiActionRow")
    assert 'property string glyph: ""' in action and 'property string trailingGlyph: ""' in action


def test_toggle_is_a_rocker():
    src = _src("UiToggle")
    assert "property bool value" in src and "signal toggled" not in src
    assert "root.value = checked" in src and "checked = root.value" in src
    assert "Theme.palette.signalWell" in src and "Theme.palette.sunken" in src
    assert "Theme.anim.curves.settleFast" in src


def test_segmented_control_contract():
    src = _src("UiSegmentedControl")
    assert "property var model: []" in src
    assert "property int currentIndex: 0" in src
    assert "activeFocusOnTab: enabled" in src
    assert 'property string accessibleName: ""' in src
    assert "property bool busy: false" in src
    assert "signal activated(int index)" in src
    assert "Accessible.role: Accessible.RadioButton" in src
    assert "Accessible.checked:" in src
    assert "Keys.onReturnPressed:" in src
    assert "Keys.onEnterPressed:" in src
    assert "Keys.onSpacePressed:" in src
    assert "Keys.onLeftPressed:" in src
    assert "Keys.onRightPressed:" in src
    assert "Theme.palette.sunken" in src
    assert "Theme.palette.signalWell" in src
    assert "Theme.palette.signal" in src
    assert "Theme.palette.onSignalWell" in src
    assert "Theme.palette.inkMuted" in src


def test_slider_is_a_fader():
    src = _src("UiSlider")
    assert 'property string accessibleName: "Slider"' in src
    assert "stepSize: (to - from) / 20" in src
    for key in ("Qt.Key_Home", "Qt.Key_End", "Qt.Key_PageUp", "Qt.Key_PageDown"):
        assert key in src, key
    assert "implicitWidth: 6" in src and "implicitHeight: 16" in src


def test_chip_tones_and_on_air():
    src = _src("UiChip")
    for tone in ("neutral", "signal", "cue", "phosphor", "alert", "live"):
        assert f'"{tone}"' in src, tone
    assert (
        "radius: Theme.rounding.small" in src
        or (
            "Theme.personalityMeta?.chipRadius ?? Theme.rounding.small" in src
            and "radius:" in src
        )
    )
    assert "Theme.palette.onSignal" in src


def test_personality_meta_preserves_radius_and_contrast_contracts():
    theme_src = _src("Theme")
    assert "readonly property var personalityMeta:" in theme_src
    assert "root.rounding.small * bias" in theme_src
    assert "root.rounding.normal * bias" in theme_src
    assert "root.rounding.full" not in theme_src.split("readonly property var personalityMeta:", 1)[1].split("return {", 1)[0]
    assert (
        'const borderColor = (root.highContrast || id === "neo" || id === "arcade") '
        '? root.palette.ruleStrong : root.palette.rule;'
    ) in theme_src
    for comp in ("UiButton", "UiChip", "UiCard", "UiWell", "UiScope"):
        code = _code(comp)
        assert "Theme.rounding.full" not in code, comp
        assert "radius: height / 2" not in code and "radius: width / 2" not in code, comp


def test_progress_never_pulses():
    src = _src("UiProgress")
    assert "indeterminate" in src and "SequentialAnimation" not in src and "Timer" not in src


def test_card_is_an_instrument_module():
    src = _src("UiCard")
    assert "Theme.palette.panel" in src and "Theme.palette.rule" in src
    assert "UiEyebrow" in src and "property int channel" in src
    assert 'p.hostSurface === "dashboard" || p.hostSurface === "desktop"' in src
    # Registration tick: 2 × 10 signal on focus, not a glow.
    assert "width: 2" in src and "height: 10" in src


def test_instruments_follow_the_real_data_rule():
    meter = _src("UiSegmentMeter")
    assert "property bool available: true" in meter
    assert "root.available && isFinite(root.value)" in meter
    assert "Theme.palette.rule" in meter and "Theme.palette.phosphor" in meter
    scope = _src("UiScope")
    assert "property bool available: true" in scope
    assert "opacity: 0.22" in scope  # persistence
    assert "Theme.scanlines" in scope and "Theme.glowEnabled" in scope
    assert "GlowBudget.acquire(root)" in scope
    assert '"—"' in scope
    for name in ("UiMetric", "UiDetailRow", "UiMeterRow"):
        assert '"—"' in _src(name), name
    spark = _src("UiSparkline")
    assert "n < 2" in spark  # fewer than two real samples draws nothing


def test_glow_budget_rations_three_items():
    src = _src("GlowBudget")
    assert "readonly property int limit: 3" in src
    for name in ("UiScope", "UiSparkline"):
        body = _src(name)
        assert "layer.enabled: root.glowing" in body, name
        assert "shadowOpacity: Theme.glowAlpha" in body and "blurMax: Theme.glowBlur" in body, name


def test_popover_and_tooltip_use_signal_motion():
    popover = _src("UiPopover")
    assert "Theme.anim.curves.enter" in popover and "Theme.anim.curves.exit" in popover
    assert 'Theme.duration("short")' in popover and 'Theme.duration("quick")' in popover
    assert "from: Theme.effectiveTravel(6)" in popover  # 6 px scan-in travel
    assert "to: Theme.effectiveTravel(4)" in popover
    assert "id: notch" in popover and "Theme.palette.signal" in popover
    assert "Theme.palette.panel" in popover
    tooltip = _src("UiTooltip")
    assert 'Theme.duration("fade")' in tooltip
    assert "Theme.palette.lifted" in tooltip and "Theme.palette.ruleStrong" in tooltip


def test_reference_examples_are_keyboard_operable():
    examples = ROOT / "examples" / "plugins"
    for main in sorted(examples.glob("*/Main.qml")):
        src = main.read_text(encoding="utf-8")
        if "onClicked" not in src:
            continue
        assert "MouseArea {" not in src, f"{main}: mouse-only action; use a PluginKit control"
        assert "UiButton" in src, main


SHELL_SINGLETONS = {
    "Signal": "qs.services",
    "Glyphs": "qs.utils",
    "Appearance": "qs.config",
    "Config": "qs.config",
}


def test_pluginkit_files_import_the_module_defining_each_shell_singleton():
    for path in sorted(KIT.glob("*.qml")):
        src = path.read_text(encoding="utf-8")
        imports = set(IMPORT_RE.findall(src))
        for name, module in SHELL_SINGLETONS.items():
            if re.search(rf"(?<![.\w]){name}\.", src):
                assert module in imports, (path.name, name, module)


def test_bar_and_dashboard_hosts_advertise_their_surface():
    bar_host = (ROOT / "modules/plugins/PluginBarWidgets.qml").read_text(encoding="utf-8")
    assert 'readonly property string hostSurface: "bar"' in bar_host
    assert "readonly property int hostAvailableWidth: root.availableWidth" in bar_host
    dash_host = (ROOT / "modules/plugins/PluginDashboardCards.qml").read_text(encoding="utf-8")
    assert 'readonly property string hostSurface: "dashboard"' in dash_host


def _runner_or_skip():
    if harness.qmltestrunner() is None:
        pytest.skip("NOT RUN (offscreen): Qt6 qmltestrunner not available")


def test_keyboard_only_operation_offscreen(tmp_path):
    """Runtime probe (#376) with the real Theme: tab order, Enter/Space,
    slider keys, popover focus restore, reduced-motion inheritance.
    QML-level evidence only — no compositor grab or AT-SPI claim."""
    _runner_or_skip()
    harness.build(tmp_path)
    result = harness.run(ROOT / "tests/qa/tst_pluginkit_keyboard.qml", tmp_path)
    out = result.stdout + result.stderr
    assert "PluginKitKeyboard" in out, out
    assert ", 0 failed" in out, out
    assert result.returncode == 0, out


@pytest.mark.parametrize("experience,light", [("everyday", False), ("signal", False), ("signal", True)])
def test_specimen_renders_offscreen(tmp_path, experience, light):
    """Every Signal component renders with fixture data; unavailable
    instruments show no value; glow only in the signal experience on dark
    themes. Set SPECIMEN_OUT=<dir> to keep the PNGs for review."""
    import os

    _runner_or_skip()
    harness.build(tmp_path, experience=experience)
    if light:
        signal = tmp_path / "qs/services/Signal.qml"
        signal.write_text(signal.read_text().replace("property bool light: false", "property bool light: true"))
    out_dir = os.environ.get("SPECIMEN_OUT", "")
    out = str(Path(out_dir) / f"pluginkit-{experience}-{'day' if light else 'night'}.png") if out_dir else ""
    fixture = tmp_path / "tst_specimen.qml"
    fixture.write_text((ROOT / "tests/qa/tst_pluginkit_specimen.qml").read_text(encoding="utf-8")
                       .replace('property string specimenPath: ""', f"property string specimenPath: {out!r}".replace("'", '"')),
                       encoding="utf-8")
    result = harness.run(fixture, tmp_path)
    text = result.stdout + result.stderr
    assert "PluginKitSpecimen" in text, text
    assert ", 0 failed" in text, text
    expected_glow = experience == "signal" and not light
    assert f"glow {experience} {str(expected_glow).lower()}" in text, text


def test_pluginkit_colour_js_is_a_byte_copy_of_the_shell_model():
    shell = (ROOT / "services/chromatic.js").read_bytes()
    assert (KIT / "Colour.js").read_bytes() == shell, "re-copy services/chromatic.js to PluginKit/Colour.js"


def test_detail_row_value_elides_instead_of_overprinting_the_label():
    source = (KIT / "UiDetailRow.qml").read_text(encoding="utf-8")
    assert "elide: Text.ElideMiddle" in source
    assert "root.width * 0.6" in source
    assert "root.width - valueItem.width" in source


def test_metric_label_elides_inside_a_narrow_tile():
    source = (KIT / "UiMetric.qml").read_text(encoding="utf-8")
    assert "elide: Text.ElideRight" in source
    assert "root.width - (root.well" in source


def test_calendar_translations_and_popover_runtime_offscreen(tmp_path):
    """Runtime probe for PluginKit/Calendar.qml, Translations.qml multi-root
    payloadDir resolution, and Theme.effectiveTravel integration."""
    import json
    import os
    import shutil
    import subprocess

    _runner_or_skip()
    harness.build(tmp_path)

    # Stage real Calendar.qml, Translations.qml, and Format.js in harness kit.
    kit_dir = tmp_path / "Hornero" / "PluginKit"
    for fname in ("Calendar.qml", "Translations.qml", "Format.js"):
        shutil.copy(KIT / fname, kit_dir / fname)
    qmldir_text = (kit_dir / "qmldir").read_text(encoding="utf-8")
    for decl in ("singleton Calendar 1.0 Calendar.qml", "Translations 1.0 Translations.qml"):
        if decl not in qmldir_text:
            qmldir_text += decl + "\n"
    (kit_dir / "qmldir").write_text(qmldir_text, encoding="utf-8")

    # Stage system-root plugin translation catalog under tmp_path.
    sys_plugin = tmp_path / "sys_plugins" / "store" / "hornero-calendar" / "translations"
    sys_plugin.mkdir(parents=True)
    (sys_plugin / "es_AR.json").write_text(json.dumps({"Calendar": "Calendario"}), encoding="utf-8")

    services_dir = tmp_path / "qs" / "services"
    (services_dir / "CalendarEvents.qml").write_text(
        "pragma Singleton\n"
        "import QtQuick\n"
        "QtObject {\n"
        "    property var calendars: [{id: 'local', name: 'Personal', color: '#D98A3A'}]\n"
        "    property string syncStatus: 'idle'\n"
        "    property bool hasEvents: true\n"
        "    property string lastError: ''\n"
        "    property var _events: [{id: 'e1', title: 'Standup', startMs: 1796036400000}]\n"
        "    function eventsForDate(d) { return _events; }\n"
        "    function upcomingEvents(limit) { return _events.slice(0, limit || 10); }\n"
        "    function redactedTitle(ev, locked) { return locked ? 'Private event' : ev.title; }\n"
        "}\n",
        encoding="utf-8",
    )
    (services_dir / "Plugins.qml").write_text(
        "pragma Singleton\n"
        "import QtQuick\n"
        "QtObject {\n"
        f"    readonly property string pluginsDir: {json.dumps(str(tmp_path / 'user_plugins'))}\n"
        f"    readonly property string sysRoot: {json.dumps(str(tmp_path / 'sys_plugins' / 'store'))}\n"
        "    function payloadDir(id) { return id === 'hornero-calendar' ? `${sysRoot}/${id}` : `${pluginsDir}/${id}`; }\n"
        "    function translationDeclaration(id) {\n"
        "        return id === 'hornero-calendar' ? {sourceLocale: 'en', locales: ['es_AR'], directory: 'translations'} : null;\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    svc_qmldir = (services_dir / "qmldir").read_text(encoding="utf-8")
    svc_qmldir += "singleton CalendarEvents 1.0 CalendarEvents.qml\nsingleton Plugins 1.0 Plugins.qml\n"
    (services_dir / "qmldir").write_text(svc_qmldir, encoding="utf-8")

    # Minimal Quickshell.Io FileView stub for Translations.qml in offscreen qmltestrunner.
    qs_io = tmp_path / "Quickshell" / "Io"
    qs_io.mkdir(parents=True)
    (qs_io / "qmldir").write_text("module Quickshell.Io\nFileView 1.0 FileView.qml\n", encoding="utf-8")
    (qs_io / "FileView.qml").write_text(
        "import QtQuick\n"
        "QtObject {\n"
        "    property string path: ''\n"
        "    property bool printErrors: false\n"
        "    property string _content: ''\n"
        "    signal loaded()\n"
        "    signal loadFailed(int err)\n"
        "    function text() { return _content; }\n"
        "    onPathChanged: {\n"
        "        if (!path) return;\n"
        "        const xhr = new XMLHttpRequest();\n"
        "        xhr.open('GET', 'file://' + path, false);\n"
        "        xhr.send();\n"
        "        if (xhr.status === 200 || xhr.status === 0) { _content = xhr.responseText; loaded(); }\n"
        "        else { loadFailed(1); }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )

    test_qml = tmp_path / "tst_pluginkit_m1_2.qml"
    test_qml.write_text(
        "import QtQuick\n"
        "import QtTest\n"
        "import Hornero.PluginKit\n"
        "import qs.services as Services\n"
        "Item {\n"
        "    width: 200; height: 200\n"
        "    Translations { id: i18n; pluginId: 'hornero-calendar'; localeName: 'es_AR' }\n"
        "    TestCase {\n"
        "        name: 'PluginKitM12Runtime'\n"
        "        function test_calendar_facade_clones_and_reads_events() {\n"
        "            verify(Calendar.hasEvents);\n"
        "            compare(Calendar.syncStatus, 'idle');\n"
        "            compare(Calendar.calendars.length, 1);\n"
        "            const up = Calendar.upcomingEvents(5);\n"
        "            compare(up.length, 1);\n"
        "            compare(up[0].title, 'Standup');\n"
        "            up[0].title = 'Mutated';\n"
        "            compare(Services.CalendarEvents._events[0].title, 'Standup');\n"
        "            compare(Calendar.redactedTitle(up[0], true), 'Private event');\n"
        "        }\n"
        "        function test_translations_loads_from_payload_dir() {\n"
        "            tryCompare(i18n, 'ready', true);\n"
        "            compare(i18n.resolvedLocale, 'es_AR');\n"
        "            compare(i18n.tr('Calendar'), 'Calendario');\n"
        "        }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    runner = harness.qmltestrunner()
    assert runner is not None
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_XHR_ALLOW_FILE_READ="1")
    result = subprocess.run(
        [str(runner), "-import", str(tmp_path), "-input", str(test_qml)],
        capture_output=True, text=True, env=env, timeout=180,
    )
    out = result.stdout + result.stderr
    assert "PluginKitM12Runtime" in out, out
    assert ", 0 failed" in out, out
    assert result.returncode == 0, out


def test_pluginkit7_controls_and_facades_offscreen(tmp_path):
    """Runtime probe for PluginKit 7 additions: UiSegmentedControl,
    Power.setProfile, Audio device/source setters, and Weather setters."""
    import os
    import shutil
    import subprocess

    _runner_or_skip()
    harness.build(tmp_path)

    kit_dir = tmp_path / "Hornero" / "PluginKit"
    for fname in ("UiSegmentedControl.qml", "Power.qml", "Audio.qml", "Weather.qml"):
        shutil.copy(KIT / fname, kit_dir / fname)
    qmldir_text = (kit_dir / "qmldir").read_text(encoding="utf-8")
    for decl in (
        "UiSegmentedControl 1.0 UiSegmentedControl.qml",
        "singleton Power 1.0 Power.qml",
        "singleton Audio 1.0 Audio.qml",
        "singleton Weather 1.0 Weather.qml",
    ):
        if decl not in qmldir_text:
            qmldir_text += decl + "\n"
    (kit_dir / "qmldir").write_text(qmldir_text, encoding="utf-8")

    # Extend qs.config Config stub with services settings + save() spy.
    config_dir = tmp_path / "qs" / "config"
    (config_dir / "Config.qml").write_text(
        "pragma Singleton\n"
        "import QtQuick\n"
        "QtObject {\n"
        "    property int saveCalls: 0\n"
        "    readonly property QtObject appearance: QtObject { property bool highContrast: false }\n"
        "    readonly property QtObject services: QtObject {\n"
        "        property bool useFahrenheit: false\n"
        "        property string weatherLocation: ''\n"
        "    }\n"
        "    function save() { saveCalls++; }\n"
        "}\n",
        encoding="utf-8",
    )

    # Extend qs.services with Audio and Weather stubs.
    services_dir = tmp_path / "qs" / "services"
    (services_dir / "Audio.qml").write_text(
        "pragma Singleton\n"
        "import QtQuick\n"
        "QtObject {\n"
        "    id: root\n"
        "    property var sinkA: QtObject { property int id: 101; property string description: 'Speakers'; property string nickname: ''; property string name: 'spk'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.5 } }\n"
        "    property var sinkB: QtObject { property int id: 102; property string description: 'Headphones'; property string nickname: ''; property string name: 'hp'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.4 } }\n"
        "    property var sourceA: QtObject { property int id: 201; property string description: 'Built-in Mic'; property string nickname: ''; property string name: 'mic1'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.6 } }\n"
        "    property var sourceB: QtObject { property int id: 202; property string description: 'USB Mic'; property string nickname: ''; property string name: 'mic2'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.8 } }\n"
        "    property var sinks: [sinkA, sinkB]\n"
        "    property var sources: [sourceA, sourceB]\n"
        "    property var streams: []\n"
        "    property var sink: sinkA\n"
        "    property var source: sourceA\n"
        "    readonly property bool muted: !!sink.audio.muted\n"
        "    readonly property real volume: sink.audio.volume\n"
        "    readonly property bool sourceMuted: !!source.audio.muted\n"
        "    readonly property real sourceVolume: source.audio.volume\n"
        "    readonly property var cava: QtObject { property var values: [0, 0, 0] }\n"
        "    function setVolume(v) { sink.audio.volume = Math.max(0, Math.min(1.5, v)); }\n"
        "    function incrementVolume(a) { setVolume(volume + (a || 0.05)); }\n"
        "    function decrementVolume(a) { setVolume(volume - (a || 0.05)); }\n"
        "    function setSourceVolume(v) { source.audio.volume = Math.max(0, Math.min(1.5, v)); }\n"
        "    function incrementSourceVolume(a) { setSourceVolume(sourceVolume + (a || 0.05)); }\n"
        "    function decrementSourceVolume(a) { setSourceVolume(sourceVolume - (a || 0.05)); }\n"
        "    function setAudioSink(node) { sink = node; }\n"
        "    function setAudioSource(node) { source = node; }\n"
        "}\n",
        encoding="utf-8",
    )
    (services_dir / "Weather.qml").write_text(
        "pragma Singleton\n"
        "import QtQuick\n"
        "import qs.config\n"
        "QtObject {\n"
        "    property int reloadCalls: 0\n"
        "    readonly property bool locationConfigured: !!(Config.services.weatherLocation || '').trim()\n"
        "    property bool ready: false\n"
        "    readonly property string temp: Config.services.useFahrenheit ? '72°F' : '22°C'\n"
        "    property string description: 'Clear'\n"
        "    property int humidity: 50\n"
        "    property real windSpeed: 10\n"
        "    property string sunrise: '06:30'\n"
        "    property string sunset: '19:30'\n"
        "    property string lastError: ''\n"
        "    property var forecast: []\n"
        "    function reload() { reloadCalls++; }\n"
        "}\n",
        encoding="utf-8",
    )
    svc_qmldir = (services_dir / "qmldir").read_text(encoding="utf-8")
    svc_qmldir += "singleton Audio 1.0 Audio.qml\nsingleton Weather 1.0 Weather.qml\n"
    (services_dir / "qmldir").write_text(svc_qmldir, encoding="utf-8")

    # Stub Quickshell.Services.UPower for Power.qml.
    upower_dir = tmp_path / "Quickshell" / "Services" / "UPower"
    upower_dir.mkdir(parents=True)
    (upower_dir / "qmldir").write_text(
        "module Quickshell.Services.UPower\n"
        "singleton UPower 1.0 UPower.qml\n"
        "singleton PowerProfiles 1.0 PowerProfiles.qml\n"
        "PowerProfile 1.0 PowerProfile.qml\n"
        "UPowerDeviceState 1.0 UPowerDeviceState.qml\n",
        encoding="utf-8",
    )
    (upower_dir / "PowerProfile.qml").write_text(
        "import QtQuick\n"
        "QtObject { enum Value { PowerSaver = 0, Balanced = 1, Performance = 2 } }\n",
        encoding="utf-8",
    )
    (upower_dir / "UPowerDeviceState.qml").write_text(
        "import QtQuick\n"
        "QtObject { enum Value { Charging = 1, Discharging = 2, FullyCharged = 4, PendingCharge = 5 } }\n",
        encoding="utf-8",
    )
    (upower_dir / "UPower.qml").write_text(
        "pragma Singleton\nimport QtQuick\n"
        "QtObject { property var displayDevice: null; property bool onBattery: false }\n",
        encoding="utf-8",
    )
    (upower_dir / "PowerProfiles.qml").write_text(
        "pragma Singleton\nimport QtQuick\nimport Quickshell.Services.UPower\n"
        "QtObject { property int profile: PowerProfile.Balanced }\n",
        encoding="utf-8",
    )

    test_qml = tmp_path / "tst_pluginkit7.qml"
    test_qml.write_text(
        "import QtQuick\n"
        "import QtTest\n"
        "import Hornero.PluginKit\n"
        "import Quickshell.Services.UPower\n"
        "import qs.config\n"
        "import qs.services as Services\n"
        "Item {\n"
        "    width: 400; height: 200\n"
        "    property var fired: []\n"
        "    property var strFired: []\n"
        "    property int externalMode: 0\n"
        "    property bool rejectModeChange: false\n"
        "    property int externalUnit: 0\n"
        "    UiSegmentedControl {\n"
        "        id: seg\n"
        "        width: 320\n"
        "        accessibleName: 'Audio mode'\n"
        "        currentIndex: externalMode\n"
        "        model: [\n"
        "            { id: 'balanced', label: 'Balanced', glyph: 'scale' },\n"
        "            { id: 'disabled', label: 'Disabled', enabled: false },\n"
        "            { id: 'studio', label: 'Studio', glyph: 'wave-sine', accessibleName: 'Studio mode' }\n"
        "        ]\n"
        "        onActivated: index => {\n"
        "            fired.push(index);\n"
        "            if (!rejectModeChange)\n"
        "                externalMode = index;\n"
        "        }\n"
        "    }\n"
        "    UiSegmentedControl {\n"
        "        id: strSeg\n"
        "        y: 60\n"
        "        width: 200\n"
        "        accessibleName: 'Units'\n"
        "        currentIndex: externalUnit\n"
        "        model: ['°C', '°F']\n"
        "        onActivated: index => strFired.push(index)\n"
        "    }\n"
        "    TestCase {\n"
        "        name: 'PluginKit7Runtime'\n"
        "        when: windowShown\n"
        "        function test_segmented_control_keyboard_and_busy() {\n"
        "            compare(seg.Accessible.name, 'Audio mode');\n"
        "            verify(seg.activeFocusOnTab);\n"
        "            verify(seg.height >= 24);\n"
        "            compare(strSeg.currentIndex, 0);\n"
        "            seg.forceActiveFocus();\n"
        "            verify(seg.activeFocus);\n"
        "            keyClick(Qt.Key_Right);\n"
        "            compare(seg.currentIndex, 2, 'Right skips disabled segment');\n"
        "            compare(fired, [2]);\n"
        "            keyClick(Qt.Key_Left);\n"
        "            compare(seg.currentIndex, 0, 'Left skips disabled segment');\n"
        "            keyClick(Qt.Key_Space);\n"
        "            compare(fired, [2, 0, 0]);\n"
        "            seg.busy = true;\n"
        "            keyClick(Qt.Key_Right);\n"
        "            compare(seg.currentIndex, 0, 'busy ignores activation');\n"
        "            seg.busy = false;\n"
        "            seg.enabled = false;\n"
        "            verify(!seg.activeFocusOnTab, 'disabled segmented control is not a tab stop');\n"
        "            keyClick(Qt.Key_Right);\n"
        "            compare(seg.currentIndex, 0, 'disabled ignores activation');\n"
        "            seg.enabled = true;\n"
        "            seg.forceActiveFocus();\n"
        "            // Reactive binding preservation: rejected activation keeps external state,\n"
        "            // and subsequent external updates still propagate to currentIndex.\n"
        "            rejectModeChange = true;\n"
        "            keyClick(Qt.Key_Right);\n"
        "            compare(fired, [2, 0, 0, 2]);\n"
        "            compare(seg.currentIndex, 0, 'rejected activation does not break currentIndex binding');\n"
        "            externalMode = 2;\n"
        "            compare(seg.currentIndex, 2, 'external state change updates bound currentIndex');\n"
        "            rejectModeChange = false;\n"
        "            mouseClick(strSeg, strSeg.width * 0.75, strSeg.height / 2);\n"
        "            compare(strFired, [1], 'click emits activated for string segment');\n"
        "            compare(strSeg.currentIndex, 0, 'unaccepted click preserves bound currentIndex');\n"
        "            externalUnit = 1;\n"
        "            compare(strSeg.currentIndex, 1, 'external unit change updates bound currentIndex');\n"
        "        }\n"
        "        function test_power_facade_set_profile() {\n"
        "            verify(Power.profileAvailable);\n"
        "            compare(Power.profile, 'balanced');\n"
        "            verify(Power.setProfile('performance'));\n"
        "            compare(Power.profile, 'performance');\n"
        "            verify(Power.setProfile('power-saver'));\n"
        "            compare(Power.profile, 'power-saver');\n"
        "            verify(!Power.setProfile('unknown'));\n"
        "            PowerProfiles.profile = -1;\n"
        "            verify(!Power.profileAvailable);\n"
        "            verify(!Power.setProfile('balanced'));\n"
        "        }\n"
        "        function test_audio_facade_devices_and_source_volume() {\n"
        "            compare(Audio.sinks.length, 2);\n"
        "            compare(Audio.sources.length, 2);\n"
        "            compare(Audio.defaultSinkId, 101);\n"
        "            compare(Audio.defaultSourceId, 201);\n"
        "            verify(Audio.setOutputDevice(102));\n"
        "            compare(Audio.defaultSinkId, 102);\n"
        "            compare(Audio.outputName, 'Headphones');\n"
        "            verify(!Audio.setOutputDevice(999));\n"
        "            verify(Audio.setInputDevice(202));\n"
        "            compare(Audio.defaultSourceId, 202);\n"
        "            compare(Audio.inputName, 'USB Mic');\n"
        "            verify(!Audio.setInputDevice(999));\n"
        "            Audio.setSourceVolume(0.4);\n"
        "            verify(Math.abs(Audio.sourceVolume - 0.4) < 0.001);\n"
        "            Audio.incrementSourceVolume();\n"
        "            verify(Math.abs(Audio.sourceVolume - 0.45) < 0.001);\n"
        "            Audio.decrementSourceVolume();\n"
        "            verify(Math.abs(Audio.sourceVolume - 0.4) < 0.001);\n"
        "        }\n"
        "        function test_weather_facade_setters() {\n"
        "            const saves = Config.saveCalls;\n"
        "            const reloads = Services.Weather.reloadCalls;\n"
        "            verify(!Weather.useFahrenheit);\n"
        "            Weather.setUseFahrenheit(true);\n"
        "            verify(Weather.useFahrenheit);\n"
        "            compare(Config.saveCalls, saves + 1);\n"
        "            Weather.setLocation('  Buenos Aires  ');\n"
        "            compare(Weather.location, 'Buenos Aires');\n"
        "            verify(Weather.locationConfigured);\n"
        "            compare(Config.saveCalls, saves + 2);\n"
        "            compare(Services.Weather.reloadCalls, reloads + 1);\n"
        "            Weather.refresh();\n"
        "            compare(Services.Weather.reloadCalls, reloads + 2);\n"
        "        }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    runner = harness.qmltestrunner()
    assert runner is not None
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    result = subprocess.run(
        [str(runner), "-import", str(tmp_path), "-input", str(test_qml)],
        capture_output=True, text=True, env=env, timeout=180,
    )
    out = result.stdout + result.stderr
    assert "PluginKit7Runtime" in out, out
    assert ", 0 failed" in out, out
    assert result.returncode == 0, out
