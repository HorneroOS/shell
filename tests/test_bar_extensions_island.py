"""Extensions bar island (shell#441): extension indicators get their own
island that looks and behaves like the system tray island, configurable in
Control Center the same way, in the default layout and the presets next to
the tray; layouts without it keep the historic end placement.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def test_island_mirrors_the_tray_island():
    island = read("modules/bar/components/ExtensionsIsland.qml")
    for needle in ("Config.bar.extensions.background", "Config.bar.extensions.compact",
                   "radius: Appearance.rounding.small", "Signal.tPalette.panel",
                   "settle", 'section: "end"', "fallbackSections",
                   # structural copy of Tray.qml: Column/Row with scale-in add and
                   # animated move, bar-driven expansion, the tray chevron
                   "add: Transition", "move: Transition", "property bool expanded",
                   "readonly property real nonAnimHeight", "id: expandIcon", "centerChildren: true"):
        assert needle in island, needle


def test_bar_renders_the_island_and_gates_the_legacy_block():
    bar = read("modules/bar/Bar.qml")
    assert 'roleValue: "extensions"' in bar and "ExtensionsIsland {" in bar
    assert '"extensions": "end"' in bar
    assert 'surfaceActive: group.name === "end" && !root.presentSections.includes("end")' in bar


def test_island_is_configurable_and_persisted():
    cfg = read("config/BarConfig.qml")
    assert "property Extensions extensions: Extensions {}" in cfg
    assert '{id: "extensions", enabled: true}' in cfg
    assert "extensions: {" in read("config/Config.qml")
    pane = read("modules/controlcenter/taskbar/TaskbarPane.qml")
    assert 'qsTr("Extensions Settings")' in pane
    assert "Config.bar.extensions.compact = root.extensionsCompact" in pane


def test_presets_with_a_tray_also_get_the_island():
    for path in sorted((ROOT / "presets").glob("*.json")):
        text = path.read_text(encoding="utf-8")
        if '"tray"' in text:
            assert '"extensions"' in text, path.name
            json.loads(text)


def test_extensions_config_mirrors_tray_keys_and_defaults():
    cfg = read("config/BarConfig.qml")
    tray = cfg.split("component Tray: JsonObject {")[1].split("}")[0]
    ext = cfg.split("component Extensions: JsonObject {")[1].split("\n    }")[0]
    for key in ("background", "recolour", "compact", "iconSubs", "hiddenIcons"):
        assert key in tray and key in ext, key
    assert "property bool background: false" in ext
    persisted = read("config/Config.qml")
    for key in ("background", "recolour", "compact", "iconSubs", "hiddenIcons"):
        assert f"bar.extensions.{key}" in persisted, key
    import json as _json
    factory = _json.loads(read("config/shell.default.json"))
    # The island adds only the overflow limits (shell#531) to the tray's keys.
    limits = {"itemMaxWidth", "sectionBudget", "islandBudget"}
    assert {k: v for k, v in factory["bar"]["extensions"].items() if k not in limits} == factory["bar"]["tray"]
    assert limits <= set(factory["bar"]["extensions"])


def test_control_center_extensions_settings_match_tray():
    pane = read("modules/controlcenter/taskbar/TaskbarPane.qml")
    for name in ("extensionsBackground", "extensionsCompact", "extensionsRecolour"):
        assert f"property bool {name}" in pane, name
        assert f"Config.bar.extensions.{name.removeprefix('extensions').lower()} = root.{name}" in pane, name
    assert pane.count('label: qsTr("Recolour")') == 2  # tray and extensions


def test_fallback_layouts_render_the_island_not_a_bare_stack():
    bar = read("modules/bar/Bar.qml")
    end_block = bar.split("render the same island here")[0].rsplit("ExtensionsIsland {", 1)
    assert len(end_block) == 2 and 'group.name === "end"' in end_block[1][:700]
    island = read("modules/bar/components/ExtensionsIsland.qml")
    assert "surfaceActive" in island
    assert "Config.bar.extensions.hiddenIcons" in island
    assert "Config.bar.extensions.recolour" in island
    widgets = read("modules/plugins/PluginBarWidgets.qml")
    assert "hiddenIds" in widgets


def test_every_extensions_island_gets_the_shared_island_cross_size():
    """The end-group fallback island once skipped `cross`, so it filled the
    whole cell and sat wider than the other islands, without the edge inset."""
    bar = read("modules/bar/Bar.qml")
    blocks = bar.split("ExtensionsIsland {")[1:]
    assert len(blocks) >= 2
    for block in blocks:
        head = block.split("\n            }")[0] if "\n            }" in block else block[:600]
        assert "cross: root.islandCross" in head[:700], head[:200]


def test_layout_clip_reserves_expand_icon_and_scrolls_overflow():
    """Regression: layoutClip must end strictly before expandIcon in both
    vertical and horizontal bars so the chevron never overlaps the bottom/last
    extension or tray icon, and overflow inside maxMain scrolls cleanly."""
    for rel in ("modules/bar/components/ExtensionsIsland.qml", "modules/bar/components/Tray.qml"):
        src = read(rel)
        assert "readonly property int expandSpacing: Appearance.spacing.small" in src, rel
        assert "readonly property real expandReserveMain:" in src, rel
        assert "root.width - root.padding * 2 - root.expandReserveMain" in src, rel
        assert "root.height - root.padding * 2 - root.expandReserveMain" in src, rel
        assert "clip: true" in src, rel

    ext = read("modules/bar/components/ExtensionsIsland.qml")
    assert "Flickable {" in ext
    assert "boundsBehavior: Flickable.StopAtBounds" in ext
    assert "function scrollBy(angleDelta: point): bool" in ext

    bar = read("modules/bar/Bar.qml")
    # closeExtensionIslands must collapse crowded-compacted islands even when
    # Config.bar.extensions.compact is false.
    close_fn = bar.split("function closeExtensionIslands(keep: var): void {", 1)[1].split("function resetPopout", 1)[0]
    assert "if (!Config.bar.extensions.compact)" not in close_fn
    assert "island.compact" in close_fn
    assert "extIsland.scrollBy(angleDelta)" in bar
    plugin_at = bar.split("function pluginLoaderAt(container: Item, lx: real, ly: real): var {", 1)[1].split("function isOwnLoader", 1)[0]
    assert "if (it.clip)" in plugin_at
    assert "cp.x < 0 || cp.x > it.width || cp.y < 0 || cp.y > it.height" in plugin_at
    ext_choice = bar.split('roleValue: "extensions"', 1)[1].split("DelegateChoice {", 1)[0]
    for prop in ("hostEdge: root.edge", "hostThickness: root.spec.thickness", "hostCompact: root.compact", "hostScreenName:"):
        assert prop in ext_choice, prop
