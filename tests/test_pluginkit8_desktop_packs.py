"""PluginKit 8 multi-widget desktop packs (`contributes.desktopWidgets`).

Covers:
- JSON Schema & scripts/validate_plugin.py rules (valid pack, pluginKit >= 8,
  duplicate IDs, unsafe entrypoints, missing hostInstanceId when instances: true,
  backwards compatibility with surfaces.desktop, effective_surfaces bug fixes).
- config/PluginsConfig.qml behaviour under qmltestrunner (keys, enable map,
  per-instance styles, clamping, zOrder front/back, global style/snapGrid,
  add/rename/remove instances for `<pluginId>:<widgetId>` keys with style cleanup).
- Real offscreen Quickshell integration instantiating a 2-widget PluginKit 8 pack
  (one with `instances: true` + `variants` + extra instance `#i1`) through the
  real Plugins / PluginHost / PluginDesktopWidgets / DesktopWidgetFrame stack.
"""

from __future__ import annotations

import importlib.util
import json
import os
import re
import shutil
import stat
import subprocess
from pathlib import Path

import pytest

from tests.e2e.conftest import _strip_panel_windows
from tests.pluginkit_harness import ROOT, qmltestrunner

SPEC = importlib.util.spec_from_file_location("hornero_validator_pk8", ROOT / "scripts/validate_plugin.py")
assert SPEC and SPEC.loader
VALIDATOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VALIDATOR)

SCHEMA = json.loads((ROOT / "schemas/plugin-manifest.schema.json").read_text(encoding="utf-8"))
HOST = (ROOT / "modules/plugins/PluginHost.qml").read_text(encoding="utf-8")
SERVICE = (ROOT / "services/Plugins.qml").read_text(encoding="utf-8")
PANE = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text(encoding="utf-8")
CONFIG_QML = (ROOT / "config/Config.qml").read_text(encoding="utf-8")
DESKTOP_FACADE = (ROOT / "plugin/qml/Hornero/PluginKit/Desktop.qml").read_text(encoding="utf-8")

QS = shutil.which("qs") or shutil.which("quickshell")
requires_qs = pytest.mark.skipif(QS is None, reason="quickshell/qs not installed")


def _make_pack(
    tmp_path: Path,
    *,
    plugin_id: str = "demo-pack",
    plugin_kit: int | None = 8,
    widgets: list[dict] | None = None,
    files_extra: dict[str, str] | None = None,
    manifest_extra: dict | None = None,
) -> Path:
    root = tmp_path / plugin_id
    root.mkdir(parents=True, exist_ok=True)
    default_files = {
        "Main.qml": "import QtQuick\nItem {}\n",
        "Alpha.qml": (
            'import QtQuick\nimport Hornero.PluginKit\n'
            'Item {\n'
            '    property string hostInstanceId: ""\n'
            '    Settings { pluginId: "demo-pack"; instanceId: hostInstanceId }\n'
            '}\n'
        ),
        "Beta.qml": "import QtQuick\nItem {}\n",
        "README.md": "# demo pack\n",
        "LICENSE": "MIT\n",
    }
    if files_extra is not None:
        default_files.update(files_extra)
    for rel, content in default_files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    if widgets is None:
        widgets = [
            {
                "id": "alpha_1",
                "title": "Alpha Widget",
                "entrypoint": "Alpha.qml",
                "description": "Multi-instance alpha widget",
                "glyph": "clock",
                "width": 320,
                "height": 180,
                "minWidth": 160,
                "minHeight": 96,
                "resizable": True,
                "anchor": "top-left",
                "instances": True,
                "defaultEnabled": True,
                "variants": [
                    {"id": "compact", "label": "Compact", "width": 220, "height": 120},
                    {"id": "wide", "label": "Wide", "width": 440, "height": 180},
                ],
            },
            {
                "id": "beta-2",
                "title": "Beta Widget",
                "entrypoint": "Beta.qml",
                "defaultEnabled": False,
            },
        ]
    manifest: dict = {
        "schemaVersion": 3,
        "id": plugin_id,
        "name": "Demo Pack",
        "version": "1.0.0",
        "description": "Two desktop widgets in one pack.",
        "author": "HorneroOS",
        "license": "MIT",
        "entrypoint": "Main.qml",
        "placement": "background",
        "files": sorted(default_files.keys()),
        "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
        "contributes": {"desktopWidgets": widgets},
    }
    if plugin_kit is not None:
        manifest["pluginKit"] = plugin_kit
    if manifest_extra:
        manifest.update(manifest_extra)
    (root / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return root


def _jsonschema_validator():
    jsonschema = pytest.importorskip("jsonschema")
    return jsonschema.Draft202012Validator(SCHEMA)


def test_validator_and_schema_accept_valid_pack(tmp_path: Path):
    pack = _make_pack(tmp_path)
    VALIDATOR.validate_plugin(pack)
    manifest = json.loads((pack / "manifest.json").read_text(encoding="utf-8"))
    errors = list(_jsonschema_validator().iter_errors(manifest))
    assert not errors, [e.message for e in errors]


@pytest.mark.parametrize("bad_level", [None, 3, 4, 7])
def test_validator_rejects_desktop_widgets_below_pluginkit_8(tmp_path: Path, bad_level):
    pack = _make_pack(tmp_path / f"lvl-{bad_level}", plugin_kit=bad_level)
    with pytest.raises(VALIDATOR.ValidationError, match="PluginKit 8"):
        VALIDATOR.validate_plugin(pack)


def test_validator_rejects_invalid_desktop_widget_declarations(tmp_path: Path):
    # Duplicate widget IDs
    dup = _make_pack(
        tmp_path / "dup",
        widgets=[
            {"id": "dup", "title": "One", "entrypoint": "Beta.qml"},
            {"id": "dup", "title": "Two", "entrypoint": "Beta.qml"},
        ],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="duplicates"):
        VALIDATOR.validate_plugin(dup)

    # Unsafe entrypoint
    unsafe = _make_pack(
        tmp_path / "unsafe",
        widgets=[{"id": "w1", "title": "Bad", "entrypoint": "../evil.qml"}],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="safe relative path"):
        VALIDATOR.validate_plugin(unsafe)

    # Unlisted entrypoint
    unlisted = _make_pack(
        tmp_path / "unlisted",
        widgets=[{"id": "w1", "title": "Missing", "entrypoint": "Ghost.qml"}],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="must be listed in files"):
        VALIDATOR.validate_plugin(unlisted)

    # instances: true without hostInstanceId / instanceId:
    no_inst = _make_pack(
        tmp_path / "no-inst",
        widgets=[{"id": "w1", "title": "Bad Inst", "entrypoint": "Beta.qml", "instances": True}],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="hostInstanceId"):
        VALIDATOR.validate_plugin(no_inst)

    # Too many widgets (> 8)
    too_many = _make_pack(
        tmp_path / "too-many",
        widgets=[{"id": f"w{i}", "title": f"W{i}", "entrypoint": "Beta.qml"} for i in range(9)],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="1 to 8"):
        VALIDATOR.validate_plugin(too_many)

    # minWidth > width
    bad_min = _make_pack(
        tmp_path / "bad-min",
        widgets=[{"id": "w1", "title": "Bad Min", "entrypoint": "Beta.qml", "width": 200, "minWidth": 300}],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="minWidth must not exceed"):
        VALIDATOR.validate_plugin(bad_min)

    # Duplicate variant IDs
    dup_var = _make_pack(
        tmp_path / "dup-var",
        widgets=[
            {
                "id": "w1",
                "title": "Dup Var",
                "entrypoint": "Beta.qml",
                "variants": [
                    {"id": "v1", "label": "One"},
                    {"id": "v1", "label": "Two"},
                ],
            }
        ],
    )
    with pytest.raises(VALIDATOR.ValidationError, match="duplicates another variant"):
        VALIDATOR.validate_plugin(dup_var)

    # Schema rejects pluginKit: 7 with desktopWidgets
    manifest = json.loads((_make_pack(tmp_path / "schema-bad", plugin_kit=8) / "manifest.json").read_text())
    manifest["pluginKit"] = 7
    assert list(_jsonschema_validator().iter_errors(manifest))


def test_backwards_compatibility_and_effective_surfaces_preserve_hints(tmp_path: Path):
    # Legacy surfaces.desktop (level 3) stays valid.
    legacy = tmp_path / "legacy-desk"
    legacy.mkdir()
    for rel, content in {
        "Main.qml": "import QtQuick\nItem {}\n",
        "Bar.qml": "import QtQuick\nItem {}\n",
        "README.md": "# legacy\n",
        "LICENSE": "MIT\n",
    }.items():
        (legacy / rel).write_text(content, encoding="utf-8")
    manifest = {
        "schemaVersion": 3,
        "id": "legacy-desk",
        "name": "Legacy",
        "version": "1.0.0",
        "description": "Legacy desktop widget",
        "author": "Test",
        "license": "MIT",
        "entrypoint": "Main.qml",
        "placement": "desktop",
        "files": ["Main.qml", "Bar.qml", "README.md", "LICENSE"],
        "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
        "surfaces": {
            "desktop": {
                "entrypoint": "Main.qml",
                "width": 400,
                "height": 260,
                "minWidth": 200,
                "minHeight": 120,
                "resizable": False,
                "anchor": "top-right",
                "instances": False,
            },
            "bar": {
                "entrypoint": "Bar.qml",
                "section": "status",
            },
        },
    }
    (legacy / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
    VALIDATOR.validate_plugin(legacy)
    eff = VALIDATOR.effective_surfaces(manifest)
    assert eff["desktop"] == {
        "entrypoint": "Main.qml",
        "enabled": True,
        "width": 400,
        "height": 260,
        "minWidth": 200,
        "minHeight": 120,
        "resizable": False,
        "anchor": "top-right",
        "instances": False,
    }
    assert eff["bar"] == {
        "entrypoint": "Bar.qml",
        "enabled": True,
        "section": "status",
    }


def test_host_preview_and_control_center_wiring():
    preview_block = HOST.split("id: previewManifestView", 1)[1]
    for surface in ("commands", "quickSetting", "panel", "dashboardTab"):
        assert f'"{surface}"' in preview_block
    assert "Plugins.markContributes(previewSlot.modelData.id" in preview_block
    assert 'Plugins.hasSurface(row.entry.id, "desktop") || Plugins.desktopWidgetsForPlugin(row.entry.id).length > 0' in PANE
    assert 'qsTr("Edit desktop widgets")' in PANE
    assert "Plugins.setDesktopEditing(!Plugins.desktopEditing)" in PANE
    assert "Plugins.desktopWidgetsForPlugin(row.entry.id)" in PANE
    for prop in ("desktopWidgetEnabled", "desktopWidgetStyles", "desktopSurfaceStyle", "desktopSnapGrid"):
        assert f"{prop}: plugins.{prop}" in CONFIG_QML
    assert "readonly property string surfaceStyle: Config.plugins.desktopSurfaceStyle" in DESKTOP_FACADE
    assert "readonly property bool snapGrid: Config.plugins.desktopSnapGrid" in DESKTOP_FACADE
    assert "function allDesktopWidgetDescriptors()" in SERVICE


CONFIG_TESTS = """import QtQuick
import QtTest
import Fake 1.0

TestCase {
  name: "pluginkit8_config"
  PluginsConfig { id: c }

  function init() {
    c.settings = ({});
    c.instances = ({});
    c.desktopWidgets = ({});
    c.desktopWidgetSlots = ({});
    c.desktopWidgetEnabled = ({});
    c.desktopWidgetStyles = ({});
    c.desktopSurfaceStyle = "solid";
    c.desktopSnapGrid = true;
  }

  function test_key_validation() {
    verify(c.validWidgetKey("demo-pack"))
    verify(c.validWidgetKey("demo-pack:alpha_1"))
    verify(c.validWidgetKey("demo-pack:Beta-2"))
    verify(!c.validWidgetKey("demo-pack:alpha#i1"))
    verify(!c.validWidgetKey("demo-pack:"))
    verify(!c.validWidgetKey(":alpha"))
    verify(c.validPluginId("demo-pack"))
    verify(c.validPluginId("demo-pack#i1"))
    verify(c.validPluginId("demo-pack:alpha_1"))
    verify(c.validPluginId("demo-pack:alpha_1#i1"))
    verify(!c.validPluginId("demo-pack#i1:alpha"))
    verify(!c.validPluginId("demo-pack:alpha:beta"))
    verify(!c.validPluginId("demo-pack:alpha#"))
  }

  function test_enabled_overrides_and_globals() {
    verify(c.isDesktopWidgetEnabled("demo-pack:alpha", true))
    verify(!c.isDesktopWidgetEnabled("demo-pack:beta", false))
    verify(c.setDesktopWidgetEnabled("demo-pack:beta", true))
    verify(c.isDesktopWidgetEnabled("demo-pack:beta", false))
    verify(c.setDesktopWidgetEnabled("demo-pack:alpha", false))
    verify(!c.isDesktopWidgetEnabled("demo-pack:alpha", true))
    verify(!c.setDesktopWidgetEnabled("Bad Key", true))

    compare(c.desktopSurfaceStyle, "solid")
    verify(c.setDesktopSurfaceStyle("glass"))
    compare(c.desktopSurfaceStyle, "glass")
    verify(!c.setDesktopSurfaceStyle("glass"))
    verify(!c.setDesktopSurfaceStyle("neon"))
    compare(c.desktopSurfaceStyle, "glass")

    compare(c.desktopSnapGrid, true)
    verify(c.setDesktopSnapGrid(false))
    compare(c.desktopSnapGrid, false)
    verify(!c.setDesktopSnapGrid(false))
  }

  function test_widget_styles_clamp_and_clear() {
    var def = c.desktopWidgetStyle("demo-pack:alpha")
    compare(def.surface, "default")
    compare(def.opacity, 1)
    compare(def.accent, "default")
    compare(def.density, "cozy")
    compare(def.scale, 1)
    compare(def.locked, false)
    compare(def.zOrder, 0)
    compare(def.variant, "")
    compare(def.screen, "")

    verify(c.setDesktopWidgetStyle("demo-pack:alpha", {
      surface: "frosted",
      opacity: 0.1,
      accent: "cue",
      density: "compact",
      scale: 2.0,
      locked: true,
      zOrder: 1500,
      variant: "wide",
      screen: "DP-1"
    }))
    var st = c.desktopWidgetStyle("demo-pack:alpha")
    compare(st.surface, "frosted")
    compare(st.opacity, 0.3)
    compare(st.accent, "cue")
    compare(st.density, "compact")
    compare(st.scale, 1.5)
    compare(st.locked, true)
    compare(st.zOrder, 1000)
    compare(st.variant, "wide")
    compare(st.screen, "DP-1")

    // Invalid fields ignored without clobbering valid ones.
    verify(!c.setDesktopWidgetStyle("demo-pack:alpha", { surface: "bogus", accent: "pink" }))
    compare(c.desktopWidgetStyle("demo-pack:alpha").surface, "frosted")

    // Passing null clears a single field.
    verify(c.setDesktopWidgetStyle("demo-pack:alpha", { surface: null }))
    compare(c.desktopWidgetStyle("demo-pack:alpha").surface, "default")

    verify(c.clearDesktopWidgetStyle("demo-pack:alpha"))
    compare(c.desktopWidgetStyle("demo-pack:alpha").accent, "default")
    verify(!c.clearDesktopWidgetStyle("demo-pack:alpha"))
  }

  function test_z_order_front_and_back() {
    verify(c.bringDesktopWidgetToFront("demo-pack:a"))
    compare(c.desktopWidgetStyle("demo-pack:a").zOrder, 1)
    verify(c.bringDesktopWidgetToFront("demo-pack:b"))
    compare(c.desktopWidgetStyle("demo-pack:b").zOrder, 2)
    verify(c.sendDesktopWidgetToBack("demo-pack:b"))
    compare(c.desktopWidgetStyle("demo-pack:b").zOrder, 0)
    verify(c.desktopWidgetStyle("demo-pack:a").zOrder >= c.desktopWidgetStyle("demo-pack:b").zOrder)

    // Pushing an entry at zOrder 0 behind others shifts them up.
    c.setDesktopWidgetStyle("demo-pack:c", { zOrder: 0 })
    verify(c.sendDesktopWidgetToBack("demo-pack:a"))
    compare(c.desktopWidgetStyle("demo-pack:a").zOrder, 0)
    verify(c.desktopWidgetStyle("demo-pack:b").zOrder >= 1)
    verify(c.desktopWidgetStyle("demo-pack:c").zOrder >= 1)

    // Compacting when maxZ hits 1000 keeps target on top.
    c.setDesktopWidgetStyle("demo-pack:c", { zOrder: 1000 })
    verify(c.bringDesktopWidgetToFront("demo-pack:a"))
    verify(c.desktopWidgetStyle("demo-pack:a").zOrder > c.desktopWidgetStyle("demo-pack:c").zOrder)
  }

  function test_pack_widget_instances_and_cleanup() {
    var wk = "demo-pack:alpha_1"
    var id = c.addInstance(wk, "Left", "")
    compare(id, "i1")
    var key = c.instanceKey(wk, id)
    compare(key, "demo-pack:alpha_1#i1")
    verify(c.renameInstance(wk, id, "Right"))
    compare(c.instancesOf(wk)[0].label, "Right")
    verify(c.setSetting(key, "tz", "UTC"))
    verify(c.setDesktopWidgetGeometry(key, "DP-1", { fx: 0.2, fy: 0.3, width: 320, height: 180 }, true))
    verify(c.setDesktopWidgetSlot(key, "DP-1", "top-left"))
    verify(c.setDesktopWidgetStyle(key, { surface: "blur", opacity: 0.8 }))

    verify(c.removeInstance(wk, id))
    compare(c.instancesOf(wk).length, 0)
    verify(c.settings[key] === undefined)
    verify(c.desktopWidgetGeometry(key, "DP-1") === null)
    verify(c.desktopWidgetSlots["DP-1"][key] === undefined)
    verify(c.desktopWidgetStyles[key] === undefined)
  }
}
"""


@pytest.mark.skipif(qmltestrunner() is None, reason="qmltestrunner not installed")
def test_plugins_config_pack_widgets_behaviour(tmp_path: Path):
    module = tmp_path / "imports" / "Fake"
    module.mkdir(parents=True)
    source = (ROOT / "config/PluginsConfig.qml").read_text(encoding="utf-8")
    source = source.replace("import Quickshell.Io\n", "").replace("JsonObject {", "QtObject {", 1)
    (module / "PluginsConfig.qml").write_text(source, encoding="utf-8")
    (module / "qmldir").write_text("module Fake\nPluginsConfig 1.0 PluginsConfig.qml\n", encoding="utf-8")
    test = tmp_path / "tst_pk8_config.qml"
    test.write_text(CONFIG_TESTS, encoding="utf-8")
    result = subprocess.run(
        [str(qmltestrunner()), "-import", str(tmp_path / "imports"), "-input", str(test), "-o", "-,txt"],
        capture_output=True, text=True, timeout=120,
        env={"QT_QPA_PLATFORM": "offscreen", "PATH": "/usr/bin"},
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert "FAIL" not in result.stdout, result.stdout


@requires_qs
def test_qs_pluginkit8_pack_runtime_offscreen(tmp_path: Path):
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
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero/plugins", "cache", "home", "rt", "bin"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)

    # Install a real 2-widget PluginKit 8 pack into XDG_DATA_HOME/hornero/plugins
    pack_dir = _make_pack(
        xdg / "data/hornero/plugins",
        plugin_id="demo-pack",
        plugin_kit=8,
        files_extra={
            "Alpha.qml": """import QtQuick
import Hornero.PluginKit
Item {
    id: widget
    implicitWidth: 220
    implicitHeight: 120
    property string hostInstanceId: ""
    property string hostWidgetId: ""
    property string hostVariant: ""
    property real hostScale: 1
    property string hostDensity: ""
    property string hostAccent: ""
    property string hostSurfaceStyle: ""
    property bool hostLocked: false
    property bool hostEditing: false
    objectName: "alpha:" + hostWidgetId + ":" + hostInstanceId + ":" + hostVariant + ":" + hostSurfaceStyle + ":" + hostDensity + ":" + hostAccent + ":" + hostScale + ":" + hostLocked + ":" + hostEditing
    Text { text: widget.objectName }
    Settings { pluginId: "demo-pack"; instanceId: widget.hostInstanceId }
}
""",
            "Beta.qml": """import QtQuick
Item {
    id: widget
    implicitWidth: 200
    implicitHeight: 120
    property string hostWidgetId: ""
    property string hostVariant: ""
    property string hostSurfaceStyle: ""
    objectName: "beta:" + hostWidgetId + ":" + hostVariant + ":" + hostSurfaceStyle
    Text { text: widget.objectName }
}
""",
        },
        widgets=[
            {
                "id": "alpha",
                "title": "Alpha",
                "entrypoint": "Alpha.qml",
                "width": 320,
                "height": 200,
                "minWidth": 160,
                "minHeight": 96,
                "anchor": "top-left",
                "instances": True,
                "defaultEnabled": True,
                "variants": [
                    {"id": "compact", "label": "Compact", "width": 240, "height": 140},
                    {"id": "wide", "label": "Wide", "width": 420, "height": 200},
                ],
            },
            {
                "id": "beta",
                "title": "Beta",
                "entrypoint": "Beta.qml",
                "width": 300,
                "height": 180,
                "minWidth": 160,
                "minHeight": 96,
                "anchor": "top-right",
                "defaultEnabled": True,
            },
        ],
    )
    VALIDATOR.validate_plugin(pack_dir)

    # Shim horneroctl so Plugins.reload() discovers our local pack.
    shim = xdg / "bin" / "horneroctl"
    payload = {
        "ok": True,
        "data": {
            "plugins": [
                {
                    "id": "demo-pack",
                    "name": "Demo Pack",
                    "version": "1.0.0",
                    "installed": True,
                    "enabled": True,
                    "trust": "trusted",
                    "authorized": True,
                    "path": str(pack_dir),
                    "placement": "background",
                    "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}},
                }
            ]
        },
    }
    shim.write_text(f"#!/bin/sh\nprintf '%s\\n' '{json.dumps(payload)}'\n", encoding="utf-8")
    shim.chmod(shim.stat().st_mode | stat.S_IXUSR)

    cfg = json.loads((ROOT / "config/shell.default.json").read_text(encoding="utf-8"))
    cfg["plugins"]["instances"] = {"demo-pack:alpha": [{"id": "i1", "label": "Second"}]}
    cfg["plugins"]["desktopSurfaceStyle"] = "glass"
    cfg["plugins"]["desktopSnapGrid"] = False
    cfg["plugins"]["desktopWidgetStyles"] = {
        "demo-pack:alpha": {
            "surface": "frosted",
            "accent": "cue",
            "density": "compact",
            "scale": 1.25,
            "locked": True,
            "variant": "wide",
            "zOrder": 5,
        },
        "demo-pack:alpha#i1": {
            "surface": "blur",
            "accent": "signal",
            "density": "roomy",
            "scale": 0.85,
            "variant": "compact",
            "zOrder": 8,
        },
        "demo-pack:beta": {
            "surface": "default",
            "screen": "DP-1",
            "zOrder": 2,
        },
    }
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.plugins
import Hornero.PluginKit as Kit

ShellRoot {
    id: shellRoot

    function fail(msg) {
        console.error("PK8_FAIL: " + msg);
        Qt.exit(1);
    }

    function assertEq(got, exp, msg) {
        if (got !== exp) {
            fail(msg + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
            throw new Error(msg);
        }
    }

    PluginHost { id: host }

    Window {
        id: win
        width: 1920
        height: 1080
        visible: true

        PluginDesktopWidgets {
            id: dp1
            width: 1920
            height: 1080
            screenName: "DP-1"
        }

        PluginDesktopWidgets {
            id: dp2
            width: 1920
            height: 1080
            screenName: "DP-2"
        }
    }

    function collectNames(item, out) {
        if (!item) return;
        if (item.objectName && (item.objectName.startsWith("alpha:") || item.objectName.startsWith("beta:")))
            out.push(item.objectName);
        if (item.children) {
            for (let i = 0; i < item.children.length; i++)
                collectNames(item.children[i], out);
        }
    }

    Timer {
        interval: 200
        running: true
        repeat: false
        onTriggered: {
            Plugins.reload();
            checkTimer.start();
        }
    }

    property int tries: 0
    Timer {
        id: checkTimer
        interval: 200
        repeat: true
        onTriggered: {
            shellRoot.tries += 1;
            const names1 = [];
            shellRoot.collectNames(dp1, names1);
            if (names1.length < 3 && shellRoot.tries < 25)
                return;
            checkTimer.stop();
            assertEq(Kit.PluginKitInfo.apiLevel, 8, "apiLevel");
            assertEq(Kit.Desktop.surfaceStyle, "glass", "Desktop.surfaceStyle");
            assertEq(Kit.Desktop.snapGrid, false, "Desktop.snapGrid");

            const desc = Plugins.allDesktopWidgetDescriptors();
            assertEq(desc.length, 2, "descriptor count");
            assertEq(desc[0].widgetKey, "demo-pack:alpha", "desc 0 key");
            assertEq(desc[0].variants.length, 2, "desc 0 variants");
            assertEq(desc[1].widgetKey, "demo-pack:beta", "desc 1 key");

            names1.sort();
            const want1 = [
                "alpha:alpha::wide:frosted:compact:cue:1.25:true:false",
                "alpha:alpha:i1:compact:blur:roomy:signal:0.85:false:false",
                "beta:beta::glass"
            ];
            assertEq(JSON.stringify(names1), JSON.stringify(want1), "DP-1 widgets");

            // beta is pinned to DP-1, so DP-2 gets only alpha + alpha#i1.
            const names2 = [];
            shellRoot.collectNames(dp2, names2);
            names2.sort();
            const want2 = [
                "alpha:alpha::wide:frosted:compact:cue:1.25:true:false",
                "alpha:alpha:i1:compact:blur:roomy:signal:0.85:false:false"
            ];
            assertEq(JSON.stringify(names2), JSON.stringify(want2), "DP-2 pinned filter");

            console.log("PK8_OFFSCREEN_OK");
            Qt.exit(0);
        }
    }
}
""",
        encoding="utf-8",
    )

    env = {
        "PATH": f"{xdg / 'bin'}:{os.environ['PATH']}",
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
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-3000:]}"
    assert "PK8_OFFSCREEN_OK" in log, log[-3000:]
    assert "Binding loop" not in log, log[-3000:]
    assert "TypeError:" not in log, log[-3000:]
    assert "ReferenceError:" not in log, log[-3000:]
