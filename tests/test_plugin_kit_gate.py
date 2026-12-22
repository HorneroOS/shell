"""PluginKit version gate: a stale Hornero.PluginKit must be refused plainly.

The shell resolves Hornero.PluginKit from the QML import path; a partial
package upgrade can leave the previous kit there. The host probes the
PluginKitInfo marker and refuses to host extensions instead of failing each
one with raw QML type errors.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

import pytest

from tests.pluginkit_harness import KIT, ROOT, qmltestrunner

PROBE = """import QtQuick
import QtTest
import Fake.Kit as Kit
TestCase {
  name: "gate"
  function test_level() {
    compare(Kit.PluginKitInfo ? Kit.PluginKitInfo.apiLevel : 0, %d)
  }
}
"""


def _kit(tmp_path: Path, name: str, with_info: bool) -> Path:
    module = tmp_path / name / "Fake" / "Kit"
    module.mkdir(parents=True)
    # The previous kit still exported its other singletons.
    (module / "Theme.qml").write_text("pragma Singleton\nimport QtQuick\nQtObject {}\n", encoding="utf-8")
    lines = ["module Fake.Kit", "singleton Theme 1.0 Theme.qml"]
    if with_info:
        (module / "PluginKitInfo.qml").write_text((KIT / "PluginKitInfo.qml").read_text(encoding="utf-8"), encoding="utf-8")
        lines.append("singleton PluginKitInfo 1.0 PluginKitInfo.qml")
    (module / "qmldir").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return tmp_path / name


def _run(import_path: Path, expected: int, tmp_path: Path) -> subprocess.CompletedProcess[str]:
    runner = qmltestrunner()
    assert runner is not None
    test = tmp_path / f"tst_gate_{expected}.qml"
    test.write_text(PROBE % expected, encoding="utf-8")
    return subprocess.run(
        [str(runner), "-import", str(import_path), "-input", str(test), "-o", "-,txt"],
        capture_output=True, text=True, timeout=60, env={"QT_QPA_PLATFORM": "offscreen", "PATH": "/usr/bin"})


def _level() -> int:
    source = (KIT / "PluginKitInfo.qml").read_text(encoding="utf-8")
    return int(re.search(r"apiLevel:\s*(\d+)", source).group(1))


def test_marker_is_registered_and_matches_validator():
    qmldir = (KIT / "qmldir").read_text(encoding="utf-8")
    assert "singleton PluginKitInfo 1.0 PluginKitInfo.qml" in qmldir
    assert "UiSegmentedControl 1.0 UiSegmentedControl.qml" in qmldir
    assert _level() >= 7
    out = subprocess.run([sys.executable, str(ROOT / "scripts/validate_plugin.py"), "--info"],
                         capture_output=True, text=True, check=True).stdout
    info = json.loads(out)
    assert info["pluginKit"] == _level()
    assert info["schemaVersions"] == [3]


def test_host_and_service_wire_the_gate():
    host = (ROOT / "modules/plugins/PluginHost.qml").read_text(encoding="utf-8")
    service = (ROOT / "services/Plugins.qml").read_text(encoding="utf-8")
    pane = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text(encoding="utf-8")
    assert "Plugins.kitLevel = Kit.PluginKitInfo ? Kit.PluginKitInfo.apiLevel : 0" in host
    assert "Plugins.hostingBlocked ? []" in host
    assert "readonly property bool kitBlocked" in service
    assert service.count("root.hostingBlocked") >= 4
    assert "Plugins.kitBlocked" in pane


@pytest.mark.skipif(qmltestrunner() is None, reason="qmltestrunner not installed")
def test_probe_reads_zero_on_a_kit_without_the_marker(tmp_path):
    result = _run(_kit(tmp_path, "old", with_info=False), 0, tmp_path)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout


@pytest.mark.skipif(qmltestrunner() is None, reason="qmltestrunner not installed")
def test_probe_reads_the_api_level_on_a_current_kit(tmp_path):
    result = _run(_kit(tmp_path, "new", with_info=True), _level(), tmp_path)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout


@pytest.mark.parametrize(
    ("qml_body", "providers"),
    [
        ("Item { UiSegmentedControl { model: ['A', 'B'] } }", []),
        ("Item { readonly property bool p: Power.profileAvailable }", ["power"]),
        ("Item { Component.onCompleted: Power.setProfile('balanced') }", ["power"]),
        ("Item { readonly property var s: Audio.sinks }", ["audio"]),
        ("Item { readonly property var s: Audio.sources }", ["audio"]),
        ("Item { readonly property int id: Audio.defaultSinkId }", ["audio"]),
        ("Item { readonly property int id: Audio.defaultSourceId }", ["audio"]),
        ("Item { Component.onCompleted: Audio.setOutputDevice(1) }", ["audio"]),
        ("Item { Component.onCompleted: Audio.setInputDevice(1) }", ["audio"]),
        ("Item { Component.onCompleted: Audio.setSourceVolume(0.5) }", ["audio"]),
        ("Item { Component.onCompleted: Audio.incrementSourceVolume() }", ["audio"]),
        ("Item { Component.onCompleted: Audio.decrementSourceVolume() }", ["audio"]),
        ("Item { readonly property bool f: Weather.useFahrenheit }", ["weather"]),
        ("Item { readonly property string l: Weather.location }", ["weather"]),
        ("Item { Component.onCompleted: Weather.setUseFahrenheit(true) }", ["weather"]),
        ("Item { Component.onCompleted: Weather.setLocation('Rosario') }", ["weather"]),
        ("Item { Component.onCompleted: Weather.refresh() }", ["weather"]),
    ],
)
def test_level_7_features_require_pluginkit_7(tmp_path, qml_body, providers):
    import importlib.util

    spec = importlib.util.spec_from_file_location("hornero_plugin_validator_gate", ROOT / "scripts/validate_plugin.py")
    assert spec and spec.loader
    validator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(validator)

    def make_pkg(subdir: str, level: int | None) -> Path:
        pkg = tmp_path / subdir
        pkg.mkdir()
        manifest = {
            "schemaVersion": 3,
            "id": "level-seven-check",
            "name": "Level Seven Check",
            "version": "1.0.0",
            "description": "Level 7 validation test package.",
            "author": "Test",
            "license": "MIT",
            "entrypoint": "Main.qml",
            "files": ["Main.qml", "README.md", "LICENSE"],
            "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}, "providers": providers},
        }
        if level is not None:
            manifest["pluginKit"] = level
        (pkg / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        (pkg / "Main.qml").write_text(f"import QtQuick\nimport Hornero.PluginKit\n{qml_body}\n", encoding="utf-8")
        (pkg / "README.md").write_text("# test\n", encoding="utf-8")
        (pkg / "LICENSE").write_text("MIT\n", encoding="utf-8")
        return pkg

    with pytest.raises(validator.ValidationError, match="PluginKit 7"):
        validator.validate_plugin(make_pkg("default-level", None))
    with pytest.raises(validator.ValidationError, match="PluginKit 7"):
        validator.validate_plugin(make_pkg("level-6", 6))
    validator.validate_plugin(make_pkg("level-7", 7))


def test_level_3_facades_do_not_trigger_level_7_gate(tmp_path):
    import importlib.util

    spec = importlib.util.spec_from_file_location("hornero_plugin_validator_gate", ROOT / "scripts/validate_plugin.py")
    assert spec and spec.loader
    validator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(validator)

    pkg = tmp_path / "level-3-ok"
    pkg.mkdir()
    manifest = {
        "schemaVersion": 3,
        "id": "level-three-ok",
        "name": "Level Three OK",
        "version": "1.0.0",
        "description": "Level 3 compatibility check.",
        "author": "Test",
        "license": "MIT",
        "entrypoint": "Main.qml",
        "files": ["Main.qml", "README.md", "LICENSE"],
        "capabilities": {
            "processCommands": [],
            "networkHosts": [],
            "settings": {},
            "providers": ["weather", "power", "audio"],
        },
    }
    (pkg / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    (pkg / "Main.qml").write_text(
        "import QtQuick\nimport Hornero.PluginKit\n"
        "// UiSegmentedControl and Power.setProfile in a comment should not trip level 7.\n"
        "Item {\n"
        "    readonly property bool ok: Weather.locationConfigured\n"
        "    readonly property string prof: Power.profile\n"
        "    readonly property real vol: Audio.volume\n"
        "}\n",
        encoding="utf-8",
    )
    (pkg / "README.md").write_text("# test\n", encoding="utf-8")
    (pkg / "LICENSE").write_text("MIT\n", encoding="utf-8")
    validator.validate_plugin(pkg)
