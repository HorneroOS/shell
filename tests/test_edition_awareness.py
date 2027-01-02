"""Edition maturity, awareness, and cleanup contracts (C4 / H6 / M7)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_sysinfo_exposes_readonly_edition_properties_from_os_release():
    src = _read("utils/SysInfo.qml")
    assert "readonly property string editionId:" in src
    assert "readonly property string editionName:" in src
    assert 'fd("HORNERO_EDITION")' in src
    assert 'fd("VARIANT_ID")' in src
    assert ".toLowerCase()" in src


def test_extensions_pane_wires_composition_edition_badges_and_filter():
    src = _read("modules/controlcenter/extensions/ExtensionsPane.qml")
    assert "ExtensionStore.compositionEdition" in src
    assert "ExtensionStore.compositionPlugins" in src
    assert "ExtensionStore.compositionEditionProfiles" in src
    assert "property bool compositionFilterOnly: false" in src
    assert "function compositionBadge(" in src
    assert 'qsTr("Edition: %1")' in src
    assert 'qsTr("Included in %1")' in src
    assert 'qsTr("Edition pack")' in src
    assert 'qsTr("Recommended")' in src
    assert "ExtensionStore.refreshComposition();" in src
    # Both installed and catalogue filters enforce compositionFilterOnly.
    filt_installed = src.split("function filteredPlugins(): var {", 1)[1].split("function placementIcon(", 1)[0]
    filt_catalog = src.split("function filteredCatalogEntries(): var {", 1)[1].split("function declaredCapabilities(", 1)[0]
    assert "if (root.compositionFilterOnly && !root.compositionEntryFor(entry.id))" in filt_installed
    assert "if (root.compositionFilterOnly && !root.compositionEntryFor(entry.id))" in filt_catalog
    # Jump-to-plugin actions clear compositionFilterOnly so non-composition plugins stay visible.
    assert src.count("root.compositionFilterOnly = false;") >= 5


def test_welcome_trust_surfaces_edition_and_edition_panel_is_removed():
    trust = _read("modules/welcome/scenes/TrustScene.qml")
    assert "TrustDiagnostics.editionName" in trust
    assert "TrustDiagnostics.compositorName" in trust
    assert not (ROOT / "modules/welcome/EditionPanel.qml").exists()


def test_extensions_scene_pluginkit8_and_agent_center_local_framing():
    ext_scene = _read("modules/welcome/scenes/ExtensionsScene.qml")
    assert "PluginKit 8 lets community extensions" in ext_scene
    assert "PluginKit 3 lets community extensions" not in ext_scene

    agents = _read("modules/controlcenter/agents/AgentCenterPane.qml")
    assert "Local desktop AI" in agents
    assert "headless HorneroOS Agents server edition" in agents
