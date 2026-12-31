"""Plugin runtime loader: static QML contract tests.

The loader must stay horneroctl-mediated for lifecycle state, isolate
faults per plugin, and never claim sandboxing it does not provide.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVICE = (ROOT / "services" / "Plugins.qml").read_text()
HOST = (ROOT / "modules" / "plugins" / "PluginHost.qml").read_text()
SHELL = (ROOT / "shell.qml").read_text()
DOCS = (ROOT / "docs" / "PLUGINS.md").read_text()
IPC = (ROOT / "docs" / "IPC.md").read_text()


def test_service_discovers_via_horneroctl_only():
    assert '"horneroctl", "plugin", "list", "--json"' in SERVICE
    # Lifecycle writes stay in horneroctl: the service never mutates
    # receipts or plugin payloads itself.
    for banned in ("plugin\", \"install", "plugin\", \"enable", "plugin\", \"remove",
                   "rmdir", "writeText"):
        assert banned not in SERVICE, f"service must stay read-only: {banned}"


def test_service_tracks_load_states():
    for state in ("pending", "loaded", "failed", "disabled"):
        assert f'"{state}"' in SERVICE


def test_host_fault_isolation_and_manifest_checks():
    # One Loader per plugin: a failing entrypoint cannot take down the
    # shell or its neighbours.
    assert "Loader" in HOST and "Loader.Error" in HOST
    assert "Plugins.markFailed" in HOST and "Plugins.markLoaded" in HOST
    # Entrypoint comes from the plugin's own manifest, id must match the
    # directory, and path traversal is rejected before loading.
    assert "manifest.json" in HOST
    assert "does not match its directory" in HOST
    assert 'includes("..")' in HOST


def test_host_wired_and_ipc_documented():
    assert "PluginHost {}" in SHELL
    assert 'target: "plugins"' in HOST
    for fn in ("status()", "reload()"):
        assert fn in HOST
    assert "`plugins`" in IPC and "reload()" in IPC


def test_trust_label_stays_honest():
    assert "NOT" in SERVICE and "sandboxed" in SERVICE
    assert "logged-in user's permissions" in DOCS
    assert "headless" in DOCS


BAR = (ROOT / "modules" / "bar" / "Bar.qml").read_text()
WIDGETS = (ROOT / "modules" / "plugins" / "PluginBarWidgets.qml").read_text()
SCHEMA = (ROOT / "schemas" / "plugin-manifest.schema.json").read_text()


def _loader_block(widgets: str) -> str:
    # The plugin Loader block: from its declaration to its status
    # handler. Properties elsewhere in the file must not satisfy the
    # placement contract by accident.
    start = widgets.index("Loader {")
    return widgets[start:widgets.index("onStatusChanged", start)]


def test_all_rendering_placements_inherit_themed_foreground_and_clip():
    # Regression for the black-on-dark plugin text bug: every rendering
    # placement Loader must give plugin default text the themed
    # foreground (palette.windowText) and clip oversized content,
    # instead of Qt's default black on dark surfaces.
    for widgets in (WIDGETS, CARDS, WIDGETS_DESKTOP):
        block = _loader_block(widgets)
        # Bar hosts may swap in the island's region ink (Cockpit Clear) but fall back to ink.
        assert (
            "palette.windowText: Signal.palette.ink" in block
            or "palette.windowText: root.iconColour.a > 0 ? root.iconColour : Signal.palette.ink" in block
            or "palette.windowText: root.textColour.a > 0 ? root.textColour : (root.iconColour.a > 0 ? root.iconColour : Signal.palette.ink)" in block
        )
        assert "clip: true" in block
    # Vertical bars cap plugin width so single-line bar plugins cannot
    # overflow the pill; horizontal bars get a sane maximum too. Since
    # #372 the caps are the host's reported available space (cross-axis
    # from the bar's real thickness, 64 fallback; main-axis the configurable item width), not
    # literals duplicated at the Loader.
    bar = _loader_block(WIDGETS)
    assert "Layout.maximumWidth: root.availableWidth" in bar
    assert "Layout.maximumHeight: root.availableHeight" in bar
    assert "thickness > 0 ? thickness : 64" in WIDGETS
    # main-axis: bar.extensions.itemMaxWidth (default 160, shell#531).
    assert "availableMain: Config.bar.extensions.itemMaxWidth" in WIDGETS


def test_bar_placement_contract():
    assert '"placement"' in SCHEMA and '"bar"' in SCHEMA
    assert 'placement !== "background" && placement !== "bar"' in HOST
    # Visible surfaces are not double-loaded by the headless host: it
    # loads only the effective background surface (shell#373).
    assert 'active: slot.backgroundEntrypoint !== ""' in HOST
    assert "function barPlugins()" in SERVICE
    assert "Plugins.barPlugins()" in WIDGETS
    assert "ExtensionsIsland" in BAR and 'group.name === "end"' in BAR  # island hosts PluginBarWidgets
    assert "Loader.Error" in WIDGETS and "Plugins.markFailed" in WIDGETS


CARDS = (ROOT / "modules" / "plugins" / "PluginDashboardCards.qml").read_text()
EXTENSIONS_PANE = (ROOT / "modules" / "dashboard" / "Extensions.qml").read_text()
DASH_CONTENT = (ROOT / "modules" / "dashboard" / "Content.qml").read_text()
DASH_TABS = (ROOT / "modules" / "dashboard" / "Tabs.qml").read_text()
VALIDATOR = (ROOT / "scripts" / "validate_plugin.py").read_text()


def test_dashboard_placement_contract():
    assert '"dashboard"' in SCHEMA
    assert '"dashboard"' in VALIDATOR
    assert 'placement !== "dashboard"' in HOST
    # Dashboard plugins are not double-loaded by the headless host
    # (it loads only the effective background surface, shell#373).
    assert 'active: slot.backgroundEntrypoint !== ""' in HOST
    assert "function dashboardPlugins()" in SERVICE
    assert "Plugins.dashboardPlugins()" in CARDS
    # Per-plugin Loader isolation and honest failure marking, same
    # contract as the bar placement.
    assert "Loader.Error" in CARDS and "Plugins.markFailed" in CARDS
    assert "Plugins.markLoaded" in CARDS
    # The dashboard exposes the placement as its own tab (index 5).
    assert "PluginDashboardCards" in EXTENSIONS_PANE
    assert "sourceComponent: Extensions {}" in DASH_CONTENT
    # shell#709: tab titles render through Tabs.labelFor (keyed model).
    assert 'return qsTr("Extensions");' in DASH_TABS
    # The shipped example validates the placement end to end.
    example = ROOT / "examples" / "plugins" / "example-dashboard-note" / "manifest.json"
    assert '"placement": "dashboard"' in example.read_text()


WIDGETS_DESKTOP = (ROOT / "modules" / "plugins" / "DesktopWidgetFrame.qml").read_text()
DESKTOP_HOST = (ROOT / "modules" / "plugins" / "PluginDesktopWidgets.qml").read_text()
BACKGROUND = (ROOT / "modules" / "background" / "Background.qml").read_text()


def test_desktop_placement_contract():
    assert '"desktop"' in SCHEMA
    assert '"desktop"' in VALIDATOR
    assert 'placement !== "desktop"' in HOST
    # Desktop plugins are not double-loaded by the headless host
    # (it loads only the effective background surface, shell#373).
    assert 'active: slot.backgroundEntrypoint !== ""' in HOST
    assert "function desktopPlugins()" in SERVICE
    assert "Plugins.desktopPlugins()" in DESKTOP_HOST
    assert "Loader.Error" in WIDGETS_DESKTOP and "Plugins.markFailed" in WIDGETS_DESKTOP
    assert "Plugins.markLoaded" in WIDGETS_DESKTOP
    # Rendered on the desktop background layer, per screen.
    assert "PluginDesktopWidgets" in BACKGROUND
    example = ROOT / "examples" / "plugins" / "example-desktop-note" / "manifest.json"
    assert '"placement": "desktop"' in example.read_text()


def test_public_plugin_kit_is_installed_and_exposes_only_reviewed_types():
    kit = ROOT / "plugin" / "qml" / "Hornero" / "PluginKit"
    qmldir = (kit / "qmldir").read_text()
    assert "module Hornero.PluginKit" in qmldir
    for public_type in ("Theme", "Notifications", "Desktop", "Settings", "System", "Network", "Media", "Weather", "Time", "Power", "Audio"):
        assert public_type in qmldir
        assert (kit / f"{public_type}.qml").is_file()
    assert "install(DIRECTORY qml/Hornero/PluginKit" in (ROOT / "plugin" / "CMakeLists.txt").read_text()
    assert "Hornero.PluginKit.Singletons" not in VALIDATOR


def test_plugin_settings_are_typed_namespaced_and_persisted_by_config():
    settings_api = (ROOT / "plugin/qml/Hornero/PluginKit/Settings.qml").read_text()
    plugin_config = (ROOT / "config/PluginsConfig.qml").read_text()
    config = (ROOT / "config/Config.qml").read_text()
    host = (ROOT / "modules/plugins/PluginHost.qml").read_text()
    service = (ROOT / "services/Plugins.qml").read_text()
    assert "Plugins.settingDeclaration(pluginId, key)" in settings_api
    assert "validValue(value, declaration.type)" in settings_api
    assert "next[pluginId][key] = value" in plugin_config
    assert "saveRequested()" in plugin_config and "root.save()" in config
    assert "serializePlugins()" in config
    assert "manifest.capabilities.settings" in host
    assert "function settingDeclaration" in service
    assert "Array.isArray(candidateValues)" in settings_api
    assert "Array.isArray(next[pluginId])" in plugin_config
    assert config.count("function onSaveRequested()") == 1
    notifications = (ROOT / "plugin/qml/Hornero/PluginKit/Notifications.qml").read_text()
    assert "import Hornero" in notifications


def test_desktop_widget_slots_persist_per_display_and_fallback_safely():
    plugin_config = (ROOT / "config/PluginsConfig.qml").read_text()
    desktop_api = (ROOT / "plugin/qml/Hornero/PluginKit/Desktop.qml").read_text()
    desktop_widgets = (ROOT / "modules/plugins/DesktopWidgetFrame.qml").read_text()
    extensions = (ROOT / "modules/controlcenter/extensions/ExtensionsPane.qml").read_text()
    position_picker = (ROOT / "modules/controlcenter/extensions/DesktopWidgetPosition.qml").read_text()
    assert '"top-left"' in plugin_config and '"bottom-right"' in plugin_config
    assert 'source[screenName || "default"]' in plugin_config
    assert '"bottom-right"' in plugin_config
    assert "Config.plugins.desktopWidgetSlot" in desktop_api
    assert "screenName" in desktop_widgets and "desktopWidgetSlots" in desktop_widgets
    # Free geometry (PluginKit 3): per screen, fraction of free space,
    # validated on read, reset when the person picks an anchor.
    assert "function desktopWidgetGeometry" in plugin_config
    assert "function setDesktopWidgetGeometry" in plugin_config
    assert "Config.plugins.desktopWidgetGeometry(root.instanceKey, root.screenName)" in desktop_widgets
    assert "Config.plugins.setDesktopWidgetGeometry(root.instanceKey, root.screenName" in desktop_widgets
    assert "desktopWidgets: plugins.desktopWidgets" in (ROOT / "config/Config.qml").read_text()
    assert "Quickshell.screens" in extensions and "DesktopWidgetPosition" in extensions
    assert "Config.plugins.setDesktopWidgetSlot" in position_picker
    assert "function setPosition" not in desktop_api
    assert "Users change placement in Control Center" in (ROOT / "docs/PLUGINS.md").read_text()
    assert "!Array.isArray(screenSlots)" in plugin_config
    assert "Array.isArray(next[screenId])" in plugin_config
    assert 'accessibleName: qsTr("%1 display, vertical widget position")' in position_picker
    assert 'accessibleName: qsTr("%1 display, horizontal widget position")' in position_picker
    assert "accessibleName: root.accessibleName" in (ROOT / "components/controls/SplitButtonRow.qml").read_text()


def test_all_placement_examples_use_only_public_plugin_api_and_qt():
    examples = {
        "bar": ROOT / "examples/plugins/example-clock/Main.qml",
        "dashboard": ROOT / "examples/plugins/example-dashboard-note/Main.qml",
        "desktop": ROOT / "examples/plugins/example-desktop-note/Main.qml",
    }
    for placement, path in examples.items():
        source = path.read_text()
        imports = [line.strip() for line in source.splitlines() if line.strip().startswith("import ")]
        assert "import Hornero.PluginKit" in imports, placement
        assert all(line == "import QtQuick" or line == "import Hornero.PluginKit" for line in imports), placement


def test_multi_root_host_and_desktop_a11y_contracts():
    assert 'readonly property string systemPluginsDir: "/usr/share/hornero/plugins"' in SERVICE
    assert "function payloadDir(id: string): string" in SERVICE
    assert "Plugins.pluginsDir" not in HOST
    assert "Plugins.payloadDir(modelData.id)" in HOST
    assert "Plugins.payloadDir(previewSlot.modelData.id)" in HOST
    assert "!entry || !entry.enabled || !entry.installed || entry.dataOnly !== true" in SERVICE

    # DesktopWidgetFrame: 24x24 resize grip + reactive hostCalendarEvents bridge.
    grip_block = WIDGETS_DESKTOP[WIDGETS_DESKTOP.index("id: grip"):WIDGETS_DESKTOP.index("Accessible.role: Accessible.Grip", WIDGETS_DESKTOP.index("id: grip"))]
    assert "width: 24" in grip_block and "height: 24" in grip_block
    assert 'property: "hostCalendarEvents"' in WIDGETS_DESKTOP
    assert "CalendarEvents.upcomingEvents" in WIDGETS_DESKTOP

    # DesktopStudioHud ToolbarButton: keyboard focusable, Enter/Return/Space, focus ring, >=24x24.
    hud_src = (ROOT / "modules" / "plugins" / "DesktopStudioHud.qml").read_text()
    tb = hud_src[hud_src.index("component ToolbarButton:"):]
    assert "activeFocusOnTab: true" in tb
    assert "Keys.onReturnPressed" in tb and "Keys.onEnterPressed" in tb and "Keys.onSpacePressed" in tb
    assert "Signal.palette.focus" in tb and "FocusMode.keyboard" in tb
    assert "height: 24" in tb and "width: Math.max(24," in tb


def test_plugins_service_multi_root_trust_and_deck_runtime_offscreen(tmp_path):
    """Execute the real services/Plugins.qml inside offscreen qmltestrunner to
    verify path confinement, 8-state trust & reauth_required gating,
    deckEligible consent enforcement, loaderError stripping, and
    companionAddonList installed guard."""
    import json
    import shutil
    import subprocess
    from tests.pluginkit_harness import qmltestrunner

    runner = qmltestrunner()
    if runner is None:
        import pytest
        pytest.skip("NOT RUN (offscreen): Qt6 qmltestrunner not available")

    imp = tmp_path / "imports"
    qs_dir = imp / "Quickshell"
    qs_io = qs_dir / "Io"
    cfg_dir = imp / "qs" / "config"
    utils_dir = imp / "qs" / "utils"
    svc_dir = imp / "qs" / "services"
    for d in (qs_io, cfg_dir, utils_dir, svc_dir):
        d.mkdir(parents=True)

    (qs_dir / "qmldir").write_text(
        "module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\nSingleton 1.0 Singleton.qml\n",
        encoding="utf-8",
    )
    (qs_dir / "Singleton.qml").write_text(
        "import QtQuick\nQtObject {\n    default property list<QtObject> resources\n}\n",
        encoding="utf-8",
    )
    (qs_dir / "Quickshell.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    property var _env: ({\n"
        "        'HORNERO_SAFE_MODE': '',\n"
        "        'HORNERO_SYSTEM_PLUGINS_DIR': '/opt/custom-hornero-plugins',\n"
        "        'XDG_DATA_DIRS': '/opt/xdg-share:/usr/share'\n"
        "    })\n"
        "    function env(k) { return _env[k] || ''; }\n"
        "}\n",
        encoding="utf-8",
    )
    (qs_io / "qmldir").write_text(
        "module Quickshell.Io\nProcess 1.0 Process.qml\nSplitParser 1.0 SplitParser.qml\n",
        encoding="utf-8",
    )
    (qs_io / "Process.qml").write_text(
        "import QtQuick\nQtObject {\n"
        "    property var command: []\n"
        "    property bool running: false\n"
        "    property QtObject stdout: null\n"
        "    signal exited(int exitCode, int exitStatus)\n"
        "    function feed(text, code) { if (stdout) stdout.read(text); exited(code === undefined ? 0 : code, 0); }\n"
        "}\n",
        encoding="utf-8",
    )
    (qs_io / "SplitParser.qml").write_text(
        "import QtQuick\nQtObject { signal read(string data) }\n",
        encoding="utf-8",
    )
    (cfg_dir / "qmldir").write_text("module qs.config\nsingleton Config 1.0 Config.qml\n", encoding="utf-8")
    (cfg_dir / "Config.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    readonly property QtObject plugins: QtObject {\n"
        "        property bool safeMode: false\n"
        "        function quickTilesList() { return []; }\n"
        "        function instancesOf(id) { return []; }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    (utils_dir / "qmldir").write_text("module qs.utils\nsingleton Paths 1.0 Paths.qml\n", encoding="utf-8")
    (utils_dir / "Paths.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    readonly property string data: '/home/test/.local/share/hornero'\n"
        "}\n",
        encoding="utf-8",
    )

    shutil.copy(ROOT / "services" / "Plugins.qml", svc_dir / "Plugins.qml")
    shutil.copy(ROOT / "services" / "deck.js", svc_dir / "deck.js")
    (svc_dir / "qmldir").write_text("module qs.services\nsingleton Plugins 1.0 Plugins.qml\n", encoding="utf-8")

    payload = json.dumps({
        "ok": True,
        "data": {
            "plugins": [
                {
                    "id": "hornero-calendar",
                    "name": "Calendar",
                    "version": "1.0.0",
                    "installed": True,
                    "enabled": True,
                    "trust": "official",
                    "scope": "system",
                    "path": "/usr/share/hornero/plugins/store/hornero-calendar",
                    "provenance": "bundled-official",
                    "authorized": True,
                    "user_decision": "enabled",
                    "update_available": False,
                    "reauth_required": False,
                    "placement": "desktop",
                    "entrypoint": "Main.qml",
                },
                {
                    "id": "hornero-agenda",
                    "name": "Agenda",
                    "version": "1.0.0",
                    "installed": True,
                    "enabled": False,
                    "trust": "official",
                    "scope": "system",
                    "path": "/usr/local/share/hornero/plugins/store/hornero-agenda",
                    "provenance": "bundled-official",
                    "authorized": False,
                    "user_decision": "unset",
                    "update_available": False,
                    "reauth_required": False,
                    "placement": "desktop",
                    "entrypoint": "Main.qml",
                },
                {
                    "id": "hornero-audio-deck",
                    "name": "Audio Deck",
                    "version": "1.1.0",
                    "installed": True,
                    "enabled": False,
                    "trust": "official",
                    "scope": "system",
                    "path": "/opt/custom-hornero-plugins/store/hornero-audio-deck",
                    "provenance": "bundled-official",
                    "authorized": False,
                    "user_decision": "enabled",
                    "update_available": True,
                    "reauth_required": True,
                    "placement": "desktop",
                    "entrypoint": "Main.qml",
                },
                {
                    "id": "hornero-network-scope",
                    "name": "Network Scope",
                    "version": "1.0.0",
                    "installed": True,
                    "enabled": False,
                    "trust": "official",
                    "scope": "system",
                    "path": "/tmp/evil/store/hornero-network-scope",
                    "provenance": "bundled-official",
                    "authorized": True,
                    "user_decision": "removed",
                    "update_available": False,
                    "reauth_required": False,
                    "placement": "desktop",
                    "entrypoint": "Main.qml",
                },
                {
                    "id": "addon-uninstalled",
                    "name": "Addon Uninstalled",
                    "version": "1.0.0",
                    "installed": False,
                    "enabled": True,
                    "trust": "official",
                    "scope": "user",
                    "path": "/home/test/.local/share/hornero/plugins/addon-uninstalled",
                    "dataOnly": True,
                    "contributes": {
                        "companionAddons": [{
                            "id": "party",
                            "title": "Party",
                            "definition": "addons/party.json",
                            "forCharacter": "capi",
                        }]
                    },
                },
            ]
        },
    })

    test_qml = tmp_path / "tst_plugins_service.qml"
    test_qml.write_text(
        "import QtQuick\n"
        "import QtTest\n"
        "import qs.services\n"
        "Item {\n"
        "    TestCase {\n"
        "        name: 'PluginsServiceM12'\n"
        "        function findListProc() {\n"
        "            for (let i = 0; i < Plugins.resources.length; i++) {\n"
        "                const r = Plugins.resources[i];\n"
        "                if (r && Array.isArray(r.command) && r.command.indexOf('list') >= 0) return r;\n"
        "            }\n"
        "            return null;\n"
        "        }\n"
        "        function test_multi_root_trust_and_deck() {\n"
        "            const proc = findListProc();\n"
        "            verify(proc !== null, 'listProcess exists');\n"
        f"            proc.feed({json.dumps(payload)}, 0);\n"
        "            compare(Plugins.payloadDir('hornero-calendar'), '/usr/share/hornero/plugins/store/hornero-calendar');\n"
        "            compare(Plugins.payloadDir('hornero-agenda'), '/usr/local/share/hornero/plugins/store/hornero-agenda');\n"
        "            compare(Plugins.payloadDir('hornero-audio-deck'), '/opt/custom-hornero-plugins/store/hornero-audio-deck');\n"
        "            // Arbitrary outside /tmp/evil path must be rejected and fall back to user pluginsDir.\n"
        "            compare(Plugins.payloadDir('hornero-network-scope'), '/home/test/.local/share/hornero/plugins/hornero-network-scope');\n"
        "            compare(Plugins.payloadDir('../etc'), '');\n"
        "            compare(Plugins.payloadDir('a/b'), '');\n"
        "            compare(Plugins.payloadDir('%2e%2e'), '');\n"
        "            compare(Plugins.payloadDir('foo#bar'), '');\n"
        "            compare(Plugins.payloadDir('foo?bar'), '');\n"
        "            compare(Plugins.entrypointUrl('hornero-calendar', 'Main.qml'), 'file:///usr/share/hornero/plugins/store/hornero-calendar/Main.qml?v=1.0.0');\n"
        "            compare(Plugins.entrypointUrl('hornero-calendar', '%2e%2e/%2e%2e/outside.qml'), '');\n"
        "            compare(Plugins.entrypointUrl('hornero-calendar', 'Main.qml#evil'), '');\n"
        "            compare(Plugins.entrypointUrl('hornero-calendar', 'Main.qml?v=evil'), '');\n"
        "            compare(Plugins.entrypointUrl('hornero-calendar', '../outside.qml'), '');\n"
        "            compare(Plugins.loaderError('file:///usr/share/hornero/plugins/store/hornero-calendar/Main.qml?v=1.0.0:3:1: bad', ''), 'Main.qml:3:1: bad');\n"
        "            const cal = Plugins.entryFor('hornero-calendar');\n"
        "            const ag = Plugins.entryFor('hornero-agenda');\n"
        "            const audio = Plugins.entryFor('hornero-audio-deck');\n"
        "            const net = Plugins.entryFor('hornero-network-scope');\n"
        "            compare(cal.enabled, true);\n"
        "            compare(cal.state, 'pending');\n"
        "            compare(ag.enabled, false);\n"
        "            compare(ag.state, 'disabled');\n"
        "            compare(audio.enabled, false);\n"
        "            compare(audio.reauthRequired, true);\n"
        "            compare(audio.reauth_required, true);\n"
        "            compare(audio.authorized, false);\n"
        "            compare(audio.state, 'blocked');\n"
        "            verify(audio.detail.length > 0);\n"
        "            compare(net.enabled, false);\n"
        "            compare(net.requestedEnabled, false);\n"
        "            compare(net.userDecision, 'removed');\n"
        "            compare(Plugins.deckEligible(cal), true);\n"
        "            compare(Plugins.deckEligible(ag), false);\n"
        "            compare(Plugins.deckEligible(audio), false);\n"
        "            compare(Plugins.deckEligible(net), false);\n"
        "            const avail = Plugins.deckAvailability();\n"
        "            compare(avail['hornero-calendar'], 'ready');\n"
        "            compare(avail['hornero-agenda'], 'disabled');\n"
        "            compare(avail['hornero-audio-deck'], 'reauth-required');\n"
        "            compare(avail['hornero-network-scope'], 'not-installed');\n"
        "            compare(avail['hornero-system-insight'], 'not-installed');\n"
        "            compare(Plugins.companionAddonList().length, 0);\n"
        "        }\n"
        "    }\n"
        "}\n",
        encoding="utf-8",
    )
    res = subprocess.run(
        [str(runner), "-import", str(imp), "-input", str(test_qml), "-o", "-,txt"],
        capture_output=True, text=True, timeout=120,
        env={"QT_QPA_PLATFORM": "offscreen", "PATH": "/usr/bin"},
    )
    out = res.stdout + res.stderr
    assert "PluginsServiceM12" in out, out
    assert ", 0 failed" in out, out
    assert res.returncode == 0, out
