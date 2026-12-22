import importlib.util
import json
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "hornero_plugin_validator", ROOT / "scripts/validate_plugin.py"
)
assert SPEC and SPEC.loader
VALIDATOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VALIDATOR)


def make_plugin(tmp_path: Path, qml: str = "import QtQuick\nItem {}", providers: list | None = None) -> Path:
    plugin = tmp_path / "example-clock"
    plugin.mkdir()
    manifest = {
        "schemaVersion": 3,
        "id": "example-clock",
        "name": "Example Clock",
        "version": "1.0.0",
        "description": "A sample clock card.",
        "author": "Example Author",
        "license": "MIT",
        "entrypoint": "Main.qml",
        "files": ["Main.qml", "README.md", "LICENSE"],
        "capabilities": {
            "processCommands": [],
            "networkHosts": [],
            "settings": {"twentyFourHour": {"type": "boolean", "default": True}},
        },
    }
    if providers is not None:
        manifest["capabilities"]["providers"] = providers
    (plugin / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (plugin / "Main.qml").write_text(qml, encoding="utf-8")
    (plugin / "README.md").write_text("# Example Clock\n", encoding="utf-8")
    (plugin / "LICENSE").write_text("MIT\n", encoding="utf-8")
    return plugin


def test_schema_declares_the_same_required_manifest_contract():
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())
    Draft202012Validator.check_schema(schema)
    assert schema["$schema"] == "https://json-schema.org/draft/2020-12/schema"
    assert set(schema["required"]) == {
        "schemaVersion", "id", "name", "version", "description", "author",
        "license", "entrypoint", "files", "capabilities",
    }
    assert schema["additionalProperties"] is False


def test_capabilities_actions_declaration_is_optional_and_typed(tmp_path):
    # horneroctl plugin-broker declarations (HorneroOS/hornero#408):
    # optional snake_case action names; the broker enforces catalogue
    # membership at call time, schema+validator enforce the shape.
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["actions"] = ["system_info", "notify"]
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert not list(Draft202012Validator(schema).iter_errors(manifest))
    VALIDATOR.validate_plugin(plugin)


@pytest.mark.parametrize(
    "actions",
    [
        ["SystemInfo"],                 # not snake_case
        ["system-info"],                # dashes are not action ids
        ["system_info", "system_info"],  # duplicates
        [f"action_{i}" for i in range(33)],  # over the 32 cap
        "system_info",                  # not a list
        [42],                           # not strings
    ],
)
def test_capabilities_actions_reject_malformed_declarations(tmp_path, actions):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["actions"] = actions
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert list(Draft202012Validator(schema).iter_errors(manifest))
    with pytest.raises(VALIDATOR.ValidationError):
        VALIDATOR.validate_plugin(plugin)


def test_capabilities_unknown_key_still_rejected(tmp_path):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["shellCommands"] = []
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert list(Draft202012Validator(schema).iter_errors(manifest))
    with pytest.raises(VALIDATOR.ValidationError):
        VALIDATOR.validate_plugin(plugin)


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("name", "   "),
        ("description", "\t"),
        ("author", "  "),
        ("license", "\n"),
        ("homepage", "http://example.test"),
        ("entrypoint", "./Main.qml"),
        ("entrypoint", "sub//Main.qml"),
    ],
)
def test_schema_and_validator_reject_noncanonical_metadata(tmp_path, field, value):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest[field] = value
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert list(Draft202012Validator(schema).iter_errors(manifest))
    with pytest.raises(VALIDATOR.ValidationError):
        VALIDATOR.validate_plugin(plugin)


@pytest.mark.parametrize(
    "setting",
    [
        {"type": "boolean", "default": "true"},
        {"type": "integer", "default": 1.5},
        {"type": "number", "default": False},
        {"type": "string", "default": 1},
    ],
)
def test_schema_and_validator_reject_mismatched_setting_types(tmp_path, setting):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["settings"]["twentyFourHour"] = setting
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert list(Draft202012Validator(schema).iter_errors(manifest))
    with pytest.raises(VALIDATOR.ValidationError, match="does not match"):
        VALIDATOR.validate_plugin(plugin)


@pytest.mark.parametrize(
    "mutate",
    [
        lambda manifest: manifest["capabilities"]["settings"].update(
            {"twentyFourHour": {"type": "boolean", "default": True, "description": "  "}}
        ),
        lambda manifest: manifest["capabilities"]["processCommands"].append("BASH"),
        lambda manifest: manifest.update({"placement": "sidebar"}),
    ],
)
def test_schema_and_validator_reject_review_hazards(tmp_path, mutate):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    mutate(manifest)
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())

    assert list(Draft202012Validator(schema).iter_errors(manifest))
    with pytest.raises(VALIDATOR.ValidationError):
        VALIDATOR.validate_plugin(plugin)


def test_valid_package_passes(tmp_path):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())
    Draft202012Validator(schema).validate(manifest)
    VALIDATOR.validate_plugin(plugin)


def test_signed_package_passes(tmp_path):
    # shell#251 phase 2: the optional author-signature block is a
    # legal manifest field. Shape is schema-checked here; the
    # cryptographic verification itself is horneroctl's job.
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["signing"] = {
        "publicKey": "Ulcr" + "A" * 52,
        "signature": "RWQ" + "B" * 96,
    }
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())
    Draft202012Validator(schema).validate(manifest)
    VALIDATOR.validate_plugin(plugin)


def test_in_tree_example_passes_schema_and_static_validation():
    plugin = ROOT / "examples/plugins/example-clock"
    manifest = json.loads((plugin / "manifest.json").read_text())
    schema = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text())
    Draft202012Validator(schema).validate(manifest)
    VALIDATOR.validate_plugin(plugin)


def test_public_plugin_kit_import_is_accepted(tmp_path):
    plugin = make_plugin(tmp_path, "import QtQuick\nimport Hornero.PluginKit\nItem {}")
    VALIDATOR.validate_plugin(plugin)


FACADES = {
    "System": (["cpuPerc", "cpuTemp", "gpuPerc", "gpuTemp", "memUsed", "memTotal", "memPerc", "storagePerc", "disks"], "SystemUsage"),
    "Network": (["downloadSpeed", "uploadSpeed", "downloadTotal", "uploadTotal"], "NetworkUsage"),
    "Media": (["hasPlayer", "identity", "title", "artist", "isPlaying"], "Players"),
    "Weather": (["ready", "locationConfigured", "temp", "description", "humidity", "windSpeed", "sunrise", "sunset", "lastError", "forecast"], "Weather"),
    "Time": (["date", "hours", "minutes", "seconds", "timeStr"], "Time"),
    # Power is the documented exception: it delegates to Quickshell's
    # UPower service (Quickshell.Services.UPower), not a qs.services
    # singleton, mirroring modules/bar/components/Battery.qml.
    "Power": (["hasBattery", "percentage", "charging", "onBattery", "stateText"], "UPower"),
    "Audio": (["volume", "muted", "sourceVolume", "sourceMuted", "hasSink", "hasSource"], "Audio"),
}


def test_qmldir_registers_seven_data_facades():
    kit = ROOT / "plugin/qml/Hornero/PluginKit"
    qmldir = (kit / "qmldir").read_text()
    for name in FACADES:
        assert f"singleton {name} 1.0 {name}.qml" in qmldir
        assert (kit / f"{name}.qml").is_file()


def test_data_facades_are_readonly_and_delegate_to_services():
    kit = ROOT / "plugin/qml/Hornero/PluginKit"
    for name, (props, service) in FACADES.items():
        src = (kit / f"{name}.qml").read_text()
        assert "pragma Singleton" in src
        if name == "Power":
            # Exception (see FACADES): Power delegates to Quickshell's
            # UPower, so it imports that module instead of qs.services.
            assert "Quickshell.Services.UPower" in src and service in src
            assert "qs.services" not in src
        else:
            assert "qs.services" in src and service in src
        for prop in props:
            if name == "Media":
                # Media derives its scalars from the active player object.
                assert "Services.Players.active" in src, (name, prop)
            elif name == "Power":
                # Power derives its scalars from UPower.displayDevice /
                # UPower.onBattery, as in Battery.qml.
                assert "property" in src and f" {prop}:" in src, (name, prop)
            elif name == "Audio":
                # Audio derives hasSink/hasSource from the service's
                # sink/source presence; the nodes themselves are not exposed.
                assert "property" in src and f" {prop}:" in src, (name, prop)
            else:
                assert f"Services.{service}.{prop}" in src, (name, prop)
        # No writable facade props, setters, or shell/process internals.
        for line in src.splitlines():
            stripped = line.strip()
            if "property " in stripped and "function" not in stripped:
                assert stripped.startswith("readonly property"), (name, stripped)
        # Audio, Power, and Weather are the documented exceptions with explicit
        # user-initiated controls (PluginKit 7); every other facade bans
        # `function set*` outright.
        allows_setters = name in ("Audio", "Power", "Weather")
        banned = ("Process", "Quickshell.Io", "setValue") if allows_setters else ("Process", "Quickshell.Io", "setValue", "function set")
        for item in banned:
            assert item not in src, (name, item)


def test_power_facade_delegates_to_upower_display_device():
    src = (ROOT / "plugin/qml/Hornero/PluginKit/Power.qml").read_text()
    # Same source of truth as modules/bar/components/Battery.qml.
    assert "readonly property var _device: UPower.displayDevice" in src
    assert "_device.isPresent" in src
    assert "_device.isLaptopBattery" in src
    assert "_device?.percentage" in src and "* 100" in src
    assert "readonly property int percentage" in src
    assert "UPower.onBattery" in src
    assert "UPowerDeviceState.Charging" in src
    assert "UPowerDeviceState.FullyCharged" in src
    assert "UPowerDeviceState.Discharging" in src
    # Health is exposed only behind its availability flag.
    assert "readonly property bool healthAvailable: hasBattery && (_device.healthSupported ?? false)" in src
    assert "healthAvailable ? Math.round" in src
    # Power profile availability and bounded profile switcher (PluginKit 7).
    assert 'readonly property bool profileAvailable: profile !== ""' in src
    assert "function setProfile(profileId: string): bool" in src
    for token in ("PowerProfile.PowerSaver", "PowerProfile.Balanced", "PowerProfile.Performance"):
        assert token in src, token
    # Every property is readonly and only setProfile is exposed.
    props = [line.strip() for line in src.splitlines() if "property " in line]
    assert props and all(p.startswith("readonly property") for p in props)
    fns = [line.strip() for line in src.splitlines() if line.strip().startswith("function ")]
    assert fns == ["function setProfile(profileId: string): bool {"]
    for banned in ("Process", "Quickshell.Io", "setValue"):
        assert banned not in src, banned


def test_audio_facade_only_delegates_user_controls_to_audio():
    src = (ROOT / "plugin/qml/Hornero/PluginKit/Audio.qml").read_text()
    assert "readonly property real volume: Services.Audio.volume" in src
    assert "readonly property bool muted: Services.Audio.muted" in src
    assert "readonly property real sourceVolume: Services.Audio.sourceVolume" in src
    assert "readonly property bool sourceMuted: Services.Audio.sourceMuted" in src
    assert "Services.Audio.sink !== null && Services.Audio.sink !== undefined" in src
    assert "Services.Audio.source !== null && Services.Audio.source !== undefined" in src
    assert "readonly property var sinks: _mapNodes(Services.Audio.sinks)" in src
    assert "readonly property var sources: _mapNodes(Services.Audio.sources)" in src
    assert "readonly property int defaultSinkId: Services.Audio.sink?.id ?? -1" in src
    assert "readonly property int defaultSourceId: Services.Audio.source?.id ?? -1" in src
    assert "function setVolume(v: real): void" in src
    assert "Services.Audio.setVolume(v)" in src
    assert "function incrementVolume(): void" in src
    assert "Services.Audio.incrementVolume(0)" in src
    assert "function decrementVolume(): void" in src
    assert "Services.Audio.decrementVolume(0)" in src
    assert "function setSourceVolume(v: real): void" in src
    assert "Services.Audio.setSourceVolume(v)" in src
    assert "function incrementSourceVolume(): void" in src
    assert "Services.Audio.incrementSourceVolume(0)" in src
    assert "function decrementSourceVolume(): void" in src
    assert "Services.Audio.decrementSourceVolume(0)" in src
    assert "function setOutputDevice(nodeId: int): bool" in src
    assert "Services.Audio.setAudioSink(node)" in src
    assert "function setInputDevice(nodeId: int): bool" in src
    assert "Services.Audio.setAudioSource(node)" in src
    assert "function toggleMute(): void" in src
    assert "Services.Audio.sink.audio.muted = !Services.Audio.muted" in src
    assert "function toggleSourceMute(): void" in src
    assert "Services.Audio.source.audio.muted = !Services.Audio.sourceMuted" in src
    # Readonly scalars/snapshots plus the shared spectrum; no PwNode/node leak,
    # no stream/arbitrary setters, and no process internals.
    props = [line.strip() for line in src.splitlines() if "property " in line]
    assert len(props) == 14 and all(p.startswith("readonly property") for p in props)
    assert "readonly property var spectrum: Services.Audio.cava.values" in src
    for banned in ("PwNode", "Process", "Quickshell.Io", "setStreamVolume", "setValue"):
        assert banned not in src, banned


def test_weather_facade_delegates_to_weather_and_config_services():
    src = (ROOT / "plugin/qml/Hornero/PluginKit/Weather.qml").read_text()
    assert "import qs.config" in src
    assert "readonly property bool useFahrenheit: Config.services.useFahrenheit" in src
    assert "readonly property string location: Config.services.weatherLocation" in src
    assert "function setUseFahrenheit(enabled: bool): void" in src
    assert "function setLocation(loc: string): void" in src
    assert "function refresh(): void" in src
    assert "Config.save()" in src
    assert "Services.Weather.reload()" in src
    props = [line.strip() for line in src.splitlines() if "property " in line]
    assert props and all(p.startswith("readonly property") for p in props)
    for banned in ("Process", "Quickshell.Io", "setValue"):
        assert banned not in src, banned


def test_media_facade_only_delegates_transport_to_players():
    src = (ROOT / "plugin/qml/Hornero/PluginKit/Media.qml").read_text()
    for fn in ("function playPause()", "function previous()", "function next()"):
        assert fn in src
    assert "togglePlaying()" in src and ".previous()" in src and ".next()" in src


def test_time_facade_format_delegates():
    src = (ROOT / "plugin/qml/Hornero/PluginKit/Time.qml").read_text()
    assert "function format(fmt: string): string" in src
    assert "return Services.Time.format(fmt);" in src
    assert "new Date(Services.Time.date)" in src


def test_sample_plugin_importing_pluginkit_passes_validator(tmp_path):
    plugin = make_plugin(tmp_path, "import QtQuick\nimport Hornero.PluginKit\nItem { property real c: System.cpuPerc }",
                         providers=["system"])
    VALIDATOR.validate_plugin(plugin)


def test_undeclared_provider_use_is_rejected(tmp_path):
    plugin = make_plugin(tmp_path, "import QtQuick\nimport Hornero.PluginKit\nItem { property real c: System.cpuPerc }")
    with pytest.raises(VALIDATOR.ValidationError, match="capabilities.providers"):
        VALIDATOR.validate_plugin(plugin)


def test_plugin_theme_reports_effective_palette_mode():
    theme = (ROOT / "plugin/qml/Hornero/PluginKit/Theme.qml").read_text()
    assert "property bool light: Signal.light" in theme
    assert "Signal.themeMode" not in theme, "extensions see the effective mode, incl. high contrast"


def test_internal_shell_import_is_rejected(tmp_path):
    plugin = make_plugin(tmp_path, "import Hornero.Services\nItem {}")
    with pytest.raises(VALIDATOR.ValidationError, match="unsupported module"):
        VALIDATOR.validate_plugin(plugin)


def test_unrecognized_plugin_kit_submodules_are_rejected(tmp_path):
    plugin = make_plugin(tmp_path, "import Hornero.PluginKit.Internal\nItem {}")
    with pytest.raises(VALIDATOR.ValidationError, match="unsupported module"):
        VALIDATOR.validate_plugin(plugin)


def test_undeclared_process_command_is_rejected(tmp_path):
    plugin = make_plugin(tmp_path, 'import Quickshell.Io\nProcess { command: ["curl", "example.test"] }')
    with pytest.raises(VALIDATOR.ValidationError, match="undeclared or disallowed command"):
        VALIDATOR.validate_plugin(plugin)


def test_process_without_literal_argv_is_rejected(tmp_path):
    plugin = make_plugin(tmp_path, 'import Quickshell.Io\nProcess { command: commandFromSettings }')
    with pytest.raises(VALIDATOR.ValidationError, match="literal argv array"):
        VALIDATOR.validate_plugin(plugin)


def test_declared_process_command_and_network_host_are_accepted(tmp_path):
    plugin = make_plugin(
        tmp_path,
        'import QtQuick\nimport Quickshell.Io\nItem {\n'
        ' Process { command: ["gh", "api", "https://api.example.test/status"] }\n'
        ' property string endpoint: "https://api.example.test/status"\n}',
    )
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["processCommands"] = ["gh"]
    manifest["capabilities"]["networkHosts"] = ["api.example.test"]
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    VALIDATOR.validate_plugin(plugin)


def test_shell_interpreter_and_privilege_escalation_are_rejected(tmp_path):
    plugin = make_plugin(tmp_path, 'import QtQuick\nItem { property string command: "sudo reboot" }')
    with pytest.raises(VALIDATOR.ValidationError, match="forbidden"):
        VALIDATOR.validate_plugin(plugin)


def test_manifest_rejects_path_traversal(tmp_path):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["entrypoint"] = "../outside.qml"
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    with pytest.raises(VALIDATOR.ValidationError, match="safe relative path"):
        VALIDATOR.validate_plugin(plugin)


def test_package_requires_readme_and_license(tmp_path):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["files"].remove("LICENSE")
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    with pytest.raises(VALIDATOR.ValidationError, match="README.md and LICENSE"):
        VALIDATOR.validate_plugin(plugin)


def test_unlisted_files_are_rejected(tmp_path):
    plugin = make_plugin(tmp_path)
    (plugin / "extra.qml").write_text("import QtQuick\nItem {}")
    with pytest.raises(VALIDATOR.ValidationError, match="unlisted files"):
        VALIDATOR.validate_plugin(plugin)


def test_symlinked_files_are_rejected(tmp_path):
    plugin = make_plugin(tmp_path)
    (plugin / "link.qml").symlink_to(plugin / "Main.qml")
    with pytest.raises(VALIDATOR.ValidationError, match="symbolic links"):
        VALIDATOR.validate_plugin(plugin)


def test_settings_defaults_must_match_the_declared_type(tmp_path):
    plugin = make_plugin(tmp_path)
    manifest = json.loads((plugin / "manifest.json").read_text())
    manifest["capabilities"]["settings"]["twentyFourHour"]["default"] = "yes"
    (plugin / "manifest.json").write_text(json.dumps(manifest))
    with pytest.raises(VALIDATOR.ValidationError, match="does not match"):
        VALIDATOR.validate_plugin(plugin)


def test_duplicate_manifest_keys_are_rejected(tmp_path):
    plugin = make_plugin(tmp_path)
    (plugin / "manifest.json").write_text('{"schemaVersion": 3, "schemaVersion": 3}')
    with pytest.raises(VALIDATOR.ValidationError, match="duplicate key"):
        VALIDATOR.validate_plugin(plugin)


def test_plugin_host_repeater_has_a_visual_root():
    # Regression: a Repeater placed directly under PluginHost's Scope
    # (a non-visual QObject) never materialises its delegates in
    # Quickshell — they are counted but never complete, so manifests
    # were never read and every plugin stayed "pending" forever.
    # The host must wrap the Repeater in a (hidden) Item root.
    host = (ROOT / "modules/plugins/PluginHost.qml").read_text(encoding="utf-8")
    item_at = host.find("Item {")
    repeater_at = host.find("Repeater {")
    assert item_at != -1 and repeater_at != -1
    assert item_at < repeater_at, "Repeater must be nested inside an Item root"
    header = host[item_at:repeater_at]
    assert "visible: false" in header, "the delegate root Item must stay invisible"


def test_extensions_pane_surfaces_trust_state():
    # shell#251: installed rows show the horneroctl trust state and
    # offer the two-step Trust… → Confirm trust flow for untrusted or
    # stale-trust plugins. The pane only invokes horneroctl; it never
    # writes receipts itself.
    pane = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text(encoding="utf-8")
    assert 'qsTr("Trust: %1")' in pane
    assert 'qsTr("Trust…")' in pane
    assert 'qsTr("Confirm trust")' in pane
    assert 'runLifecycle("trust", row.entry.id)' in pane
    assert "pendingTrust" in pane


# --- Accessibility warnings (#376) -----------------------------------
# Mouse-only actions warn but never fail validation: shipped plugins
# predate the keyboard contract and stay valid.

MOUSE_ONLY_QML = (
    "import QtQuick\nimport Hornero.PluginKit\nItem {\n"
    "    MouseArea { anchors.fill: parent; onClicked: print(1) }\n}\n"
)
KEYBOARD_QML = (
    "import QtQuick\nimport Hornero.PluginKit\nItem {\n"
    '    UiButton { text: "Go"; onClicked: print(1) }\n}\n'
)
CUSTOM_KEYBOARD_QML = (
    "import QtQuick\nItem {\n"
    "    activeFocusOnTab: true\n"
    "    Accessible.role: Accessible.Button\n"
    '    Accessible.name: "Go"\n'
    "    Keys.onReturnPressed: print(1)\n"
    "    MouseArea { anchors.fill: parent; onClicked: print(1) }\n}\n"
)


def test_mouse_only_plugin_still_validates_but_warns(tmp_path):
    plugin = make_plugin(tmp_path, MOUSE_ONLY_QML)
    VALIDATOR.validate_plugin(plugin)  # backward compatible: no raise
    warnings = VALIDATOR.accessibility_warnings(plugin)
    assert len(warnings) == 1
    assert "Main.qml" in warnings[0]
    assert "UiButton" in warnings[0]


def test_pluginkit_control_plugin_has_no_accessibility_warnings(tmp_path):
    plugin = make_plugin(tmp_path, KEYBOARD_QML)
    VALIDATOR.validate_plugin(plugin)
    assert VALIDATOR.accessibility_warnings(plugin) == []


def test_custom_surface_with_keyboard_evidence_has_no_warnings(tmp_path):
    plugin = make_plugin(tmp_path, CUSTOM_KEYBOARD_QML)
    VALIDATOR.validate_plugin(plugin)
    assert VALIDATOR.accessibility_warnings(plugin) == []


def test_in_tree_examples_have_no_accessibility_warnings():
    examples = ROOT / "examples" / "plugins"
    for plugin in sorted(p for p in examples.iterdir() if p.is_dir()):
        assert VALIDATOR.accessibility_warnings(plugin) == [], plugin.name


def test_oversized_source_and_payload_are_refused(tmp_path):
    """A 5 MiB QML file or a >8 MiB package is a start-up cost for every session."""
    import shutil
    import importlib.util

    spec = importlib.util.spec_from_file_location("validate_plugin_size", ROOT / "scripts" / "validate_plugin.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    source = ROOT / "examples" / "plugins" / "example-clock"
    package = tmp_path / "example-clock"
    shutil.copytree(source, package)
    module.validate_plugin(package)
    (package / "Main.qml").write_text("import QtQuick\nItem {}\n" + "// x\n" * 80000, encoding="utf-8")
    try:
        module.validate_plugin(package)
    except module.ValidationError as error:
        assert "source files are limited" in str(error)
    else:
        raise AssertionError("oversized QML accepted")
