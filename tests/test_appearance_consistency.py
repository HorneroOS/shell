"""Appearance consistency: QML applies theming through native layers first —
GtkSettings (gsettings) for GTK application and the ImageAnalyser plugin
for wallpaper tone analysis — and reaches outside the repo only through
`horneroctl` verbs owned by HorneroOS/hornero. No `dots-*` wrapper may
remain in QML; QML must never call gtk-theme-manager.sh directly, never
run bare `python3 generate-m3-colors`, and never spawn bare `python3`
for theme listing (theme packs list via
`horneroctl appearance theme list --full`)."""
import base64
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

from chromatic_ui_harness import QS, _strip_panel_windows, requires_qs, seed_xdg

ROOT = Path(__file__).resolve().parent.parent
QML_DIRS = [ROOT / d for d in ("modules", "services", "config", "utils", "components")]

# Every dots-* wrapper the shell ever shelled out to. All retired: the
# native horneroctl verbs cover each one (see docs/PROVENANCE.md).
RETIRED_WRAPPERS = [
    "dots-gtk-theme",
    "dots-m3-colors",
    "dots-color-scheme",
    "dots-appearance",
    "dots-accent-override",
    "dots-night-mode",
    "dots-wallpaper-current",
    "dots-wallpaper-set",
    "dots-recorder",
    "dots-screenshooter",
    "dots-settings-gui",
    "dots-snappy-switcher",
    "dots-hyprlock-theme",
    "dots-lockscreen",
    "dots-sysupdate",
    "dots-keyboard-help",
    "dots-theme-selector",
]


def _qml_files():
    for d in QML_DIRS:
        yield from d.rglob("*.qml")


def _hits(needle):
    return [p for p in _qml_files() if needle in p.read_text()]


def test_no_direct_gtk_theme_manager():
    hits = _hits("gtk-theme-manager.sh")
    assert not hits, f"direct gtk-theme-manager.sh calls in: {hits}"


def test_no_bare_generate_m3_colors():
    hits = _hits("generate-m3-colors")
    assert not hits, f"bare generate-m3-colors calls in: {hits}"


def test_no_retired_dots_wrappers_in_qml():
    hits = []
    for path in _qml_files():
        text = path.read_text()
        for dead in RETIRED_WRAPPERS:
            if dead in text:
                hits.append(f"{path.relative_to(ROOT)}: {dead}")
    assert not hits, f"retired wrappers referenced by QML:\n" + "\n".join(hits)


def test_canonical_cli_calls_present():
    # Only files that actually spawn processes count (AppList.qml routes a
    # "scheme" launcher keyword without spawning anything).
    def _spawning():
        for p in _qml_files():
            text = p.read_text()
            if "execDetached" in text or "command:" in text:
                yield p, text

    spawning = list(_spawning())
    gtk = [p for p, text in spawning if '"gtk"' in text]
    assert gtk, "expected horneroctl appearance gtk calls in QML"
    theme = [p for p, text in spawning if '"appearance", "theme", "apply"' in text]
    assert theme, "expected horneroctl appearance theme apply calls in QML"
    # Hornero Signal: no wallpaper colour synthesis or scheme variants.
    retired = [p for p, text in spawning
               if '"colors", "m3"' in text or '"scheme", "set-variant"' in text
               or '"scheme", "regenerate"' in text]
    assert not retired, f"retired colour-synthesis calls: {retired}"
    for path in gtk + theme:
        assert '"horneroctl"' in path.read_text(), (
            f"{path.relative_to(ROOT)}: appearance calls must go through horneroctl"
        )


def test_no_bare_python_theme_loader():
    py_hits = [p for p in _qml_files()
               if '"python3"' in p.read_text() or "'python3'" in p.read_text()]
    assert not py_hits, f"bare python3 spawn in QML: {py_hits}"
    loader_hits = _hits("list-themes")
    assert not loader_hits, f"list-themes.py references in QML: {loader_hits}"


def test_theme_listing_uses_cli():
    hits = [p for p in _qml_files() if '"horneroctl"' in p.read_text()]
    assert hits, "expected horneroctl calls in QML"
    list_hits = [p for p in hits
                 if '"theme"' in p.read_text() and '"list"' in p.read_text()
                 and '"--full"' in p.read_text()]
    assert list_hits, (
        f"theme listing must use `horneroctl appearance theme list --full`: {hits}"
    )


def test_native_gtk_layer_present():
    layer = ROOT / "services" / "GtkSettings.qml"
    assert layer.exists(), "services/GtkSettings.qml native layer missing"
    text = layer.read_text()
    assert "gsettings" in text, "GtkSettings must drive gsettings natively"
    assert "toGsettingsScheme" in text, "GtkSettings must map policy deterministically"
    pipeline = (ROOT / "services" / "ThemePipeline.qml").read_text()
    assert "GtkSettings.applyFull" in pipeline, "ThemePipeline finalize must use GtkSettings"
    assert "GtkSettings.applyGtkTheme" in pipeline, "ThemePipeline setGtk must use GtkSettings"
    assert "GtkSettings.applyColorScheme" in pipeline, "ThemePipeline color-scheme must use GtkSettings"
    assert "GtkSettings.applyIconTheme" in pipeline, "ThemePipeline setIcons must use GtkSettings"


def test_theme_pack_apply_uses_registry_and_propagates_errors():
    text = (ROOT / "services" / "GtkSettings.qml").read_text()
    assert 'if (kind === "full" && _themeId)' in text, (
        "a selected pack id must use the shared GTK pack resolver even when "
        "the pack also declares an explicit GTK theme name"
    )
    compat = text[text.index("function _compatFor"):text.index("// Native apply:")]
    assert 'if [[ -n "\\${HORNERO_THEME_ID:-}" ]]; then' in compat
    assert "|| true" not in compat, "failed GTK operations must reach the caller"
    assert "exitCode === 0" in text and "root._finishApply(false" in text, (
        "the compatibility process must not report success after a failed command"
    )


def test_native_gtk_apply_persists_gsettings_to_gtk_ini():
    text = (ROOT / "services" / "GtkSettings.qml").read_text()
    native = text.split("id: nativeProc", 1)[1].split("id: compatProc", 1)[0]
    assert "if (exitCode === 0)" in native
    assert "root._compatKind = root._nativeKind" in native
    assert "compatProc.running = true" in native, (
        "successful gsettings writes must also persist GTK theme/icon/scheme "
        "to settings.ini through the horneroctl adapter"
    )


def test_theme_pipeline_uses_installed_catalogue_metadata():
    catalogue = (ROOT / "services" / "ThemeCatalogue.qml").read_text()
    pipeline = (ROOT / "services" / "ThemePipeline.qml").read_text()
    launcher = (ROOT / "modules" / "launcher" / "services" / "Themes.qml").read_text()
    assert '\"list\", \"--full\"' in catalogue
    assert "ThemeCatalogue.themeById(id)" in pipeline
    assert "cfg.wallpaperPath" in pipeline
    assert "ThemeCatalogue.reload()" in launcher


def test_color_only_theme_preview_preserves_the_current_wallpaper():
    launcher = (ROOT / "modules" / "launcher" / "services" / "Themes.qml").read_text()
    pane = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePane.qml").read_text()
    section = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()
    preview = pane.split("function startThemePreview(modelData: var, resolvedWallpaper: string, readinessDetails: string): void", 1)[1].split(
        "function clearPreviewFor", 1
    )[0]

    assert "readonly property bool colorOnly: modelData.colorOnly === true" in launcher
    assert 'previewWallpaperPath = resolvedWallpaper || Wallpapers.actualCurrent || "";' in preview
    # the applied look is named by the preview banner ("Now using …")
    assert 'previewIsApplied ? "now" : "previewing"' in pane
    assert "!Themes.hasAvailableWallpaper(modelData)" in preview
    assert "previewing with your current wallpaper" in preview
    theme_preview_path = launcher.split("function previewPathFor(theme: var): string", 1)[1].split(
        "function palettePreviewPathFor", 1
    )[0]
    palette_preview_path = launcher.split("function palettePreviewPathFor", 1)[1].split(
        "list: themes.instances", 1
    )[0]
    assert "if (defaultWallpaper && wallpaperPaths[defaultWallpaper])" in palette_preview_path
    assert "if (wallpaperPaths[wallpaper])" in palette_preview_path
    assert "if (useCurrentFallback)" in palette_preview_path
    assert 'return Wallpapers.actualCurrent || "";' in palette_preview_path
    assert 'return palettePreviewPathFor(theme, false) || theme.preview || Wallpapers.actualCurrent || "";' in theme_preview_path
    assert "startThemePreview(themeItem.modelData, Themes.palettePreviewPathFor(themeItem.modelData, true), themeItem.readinessDetails)" in section
    assert 'startThemePreview(theme, Themes.palettePreviewPathFor(theme, true), "")' in pane


def test_recipe_without_wallpaper_uses_the_current_wallpaper_when_applying():
    pane = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePane.qml").read_text()
    section = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()
    launcher = (ROOT / "modules" / "launcher" / "services" / "Themes.qml").read_text()

    override = launcher.split("function wallpaperOverrideFor(theme: var): string", 1)[1].split(
        "list: themes.instances", 1
    )[0]
    assert "function wallpaperOverrideFor(theme: var): string" in launcher
    assert "function hasAvailableWallpaper(theme: var): bool" in launcher
    assert "if (!theme || hasAvailableWallpaper(theme))" in override
    assert "wallpaperPath may be the canonical target for absent pack media" in launcher
    assert "return !!theme && Object.keys(theme.wallpaperPaths ?? {}).length > 0;" in launcher
    assert "theme.colorOnly" not in override
    assert 'return Wallpapers.actualCurrent || "";' in launcher
    assert 'stagedThemeWallpaper = Themes.wallpaperOverrideFor(theme);' in pane
    assert "!Signal.isBuiltInTheme(modelData.id) && !modelData.colorOnly" in section
    assert 'ThemePipeline.applyTheme(id, Themes.wallpaperOverrideFor(modelData));' in launcher
    assert "&& !Wallpapers.actualCurrent" in section
    assert "Choose a wallpaper in Appearance → Background before applying this theme." in section
    assert "disabled: themeItem.cannotApply" in section


def test_theme_without_media_explains_current_wallpaper_preview():
    pane = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePane.qml").read_text()
    grid = (ROOT / "modules" / "controlcenter" / "components" / "WallpaperGrid.qml").read_text()

    assert "wallpaperUsesCurrentThemeFallback:" in pane
    assert "!Themes.hasAvailableWallpaper(Themes.themeById(root.previewThemeId))" in pane
    assert "No bundled wallpapers. Using your current wallpaper for preview." in grid


def test_factory_wallpapers_are_browsable_without_copying_them_to_home():
    paths = (ROOT / "utils" / "Paths.qml").read_text()
    service = (ROOT / "services" / "Wallpapers.qml").read_text()
    grid = (ROOT / "modules" / "controlcenter" / "components" / "WallpaperGrid.qml").read_text()

    assert '"/usr/share/hornero/wallpapers"' in paths
    assert '`${Paths.data}/wallpapers`' in service
    assert "path: root.dataWallsdir" in service
    assert "wallpapers.entries.concat(factoryWallpapers.entries).concat(dataWallpapers.entries).concat(discoveredWallpapers.entries)" in service
    assert "function _dedupeCatalogueEntries(entries: var): var" in service
    assert "path: Paths.systemWallsdir" in service
    assert "scopeSystemPath" in grid
    assert "p.startsWith(`${scopeSystemPath}/`)" in grid


def test_shared_fallback_wallpaper_dir_does_not_hide_catalogue():
    pane = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePane.qml").read_text()
    grid = (ROOT / "modules" / "controlcenter" / "components" / "WallpaperGrid.qml").read_text()

    assert "wallpaperUsesSharedFallback" in pane
    assert "theme.wallpaperDir !== themeId" in pane
    assert "wallpaperShowAll = sharedFallback || !Themes.hasAvailableWallpaper(theme);" in pane
    assert "wallpaperUsesSharedFallback: root.wallpaperUsesSharedFallback" in pane
    assert "property bool wallpaperUsesSharedFallback: false" in grid
    assert "readonly property var displayModel: (showAllWallpapers || !wallpaperScopeDir) ? filteredEntries : scopedEntries" in grid


def test_appearance_shares_installed_styles_for_theme_readiness():
    catalogue = (ROOT / "services" / "ThemeCatalogue.qml").read_text()
    themes = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()
    gtk = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "GtkThemeSection.qml").read_text()
    icons = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "IconThemeSection.qml").read_text()

    assert "function loadAppearanceChoices(): void" in catalogue
    assert '"appearance", "gtk", "list"' in catalogue
    assert '"appearance", "gtk", "icons"' in catalogue
    assert "ThemeCatalogue.loadAppearanceChoices()" in themes
    assert "ThemeCatalogue.gtkThemes.indexOf(modelData.gtkTheme) < 0" in themes
    assert "ThemeCatalogue.iconThemes.indexOf(modelData.iconTheme) < 0" in themes
    assert "ThemeCatalogue.gtkThemes" in gtk and "Process {" not in gtk
    assert "ThemeCatalogue.iconThemes" in icons and "Process {" not in icons
    assert "Install it to use this theme." in themes


def test_appearance_choice_catalogues_can_start_before_they_are_loaded():
    catalogue = (ROOT / "services" / "ThemeCatalogue.qml").read_text()
    loader = catalogue.split("function loadAppearanceChoices(): void", 1)[1].split(
        "function _finishAppearanceChoices", 1
    )[0]

    # The view-level loading property is true before the first request, so it
    # must not be used as the process-start guard.
    assert "if (gtkListProc.running || iconListProc.running)" in loader
    assert "if (appearanceChoicesLoaded && !appearanceChoicesFailed)" in loader
    assert "gtkListProc.running = true;" in loader
    assert "iconListProc.running = true;" in loader
    assert "if (appearanceChoicesLoading" not in loader


def test_theme_collection_metadata_reaches_appearance_cards():
    catalogue = (ROOT / "services" / "ThemeCatalogue.qml").read_text()
    themes = (ROOT / "modules" / "launcher" / "services" / "Themes.qml").read_text()
    cards = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()

    assert 'collection: "hornero-originals"' in catalogue
    assert all(f"collectionOrder: {n}" in catalogue for n in (1, 2, 3))
    assert 'readonly property string collection: modelData.collection || ""' in themes
    assert "readonly property int collectionOrder:" in themes
    sorting = catalogue.split("function _withBuiltIns(items: var): var", 1)[1].split(
        "function themeById", 1
    )[0]
    assert "return builtIns.concat(catalogue.sort((a, b) =>" in sorting
    assert 'theme.collection === "hornero-originals"' in cards and 'theme.collection === "user"' in cards
    assert "collectionId !== sectionRoot.groupOf(sectionRoot.orderedThemes[index - 1]" in cards
    assert 'qsTr("Your palettes")' in cards
    assert 'qsTr("Hornero Originals")' in cards
    assert 'qsTr("First-party Hornero Signal looks' in cards
    assert "Eight first-party looks" not in cards
    assert 'qsTr("Other looks")' in cards


def test_theme_cards_distinguish_unverified_gtk_and_icon_dependencies():
    themes = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()
    gtk = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "GtkThemeSection.qml").read_text()
    icons = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "IconThemeSection.qml").read_text()

    assert "readonly property bool gtkAvailabilityUnknown: ThemeCatalogue.gtkThemesFailed" in themes
    assert "readonly property bool iconAvailabilityUnknown: ThemeCatalogue.iconThemesFailed" in themes
    assert "Couldn't verify GTK and icon styles" in themes
    assert "appearanceChoicesLoading || hasUnavailableStyle || missingWallpaper || missingCurrentWallpaper" in themes
    assert "disabled: themeItem.cannotApply" in themes
    assert "ThemeCatalogue.loadAppearanceChoices()" in gtk
    assert "ThemeCatalogue.loadAppearanceChoices()" in icons
    assert "Checking installed GTK styles…" in gtk
    assert "Checking installed icon styles…" in icons
    assert "!ThemeCatalogue.appearanceChoicesLoading" in gtk
    assert "!ThemeCatalogue.appearanceChoicesLoading" in icons


def test_theme_readiness_keeps_theme_rows_compact_and_explains_requirements_in_preview():
    themes = (ROOT / "modules" / "controlcenter" / "appearance" / "sections" / "ThemesSection.qml").read_text()
    pane = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePane.qml").read_text()
    preview = (ROOT / "modules" / "controlcenter" / "appearance" / "AppearancePreviewPane.qml").read_text()

    assert "text: themeItem.readinessText" in themes
    assert "maximumLineCount: 1" in themes
    assert "Accessible.description: themeItem.readinessDetails" in themes
    assert "themeItem.readinessText + (themeItem.readinessDetails" not in themes
    assert "themeItem.readinessDetails);" in themes
    assert 'property string previewReadinessDetails: ""' in pane
    assert "previewReadinessDetails = readinessDetails;" in pane
    assert "readinessDetails: root.previewReadinessDetails" in pane
    assert "root.readinessDetails" in preview
    assert 'qsTr("Theme requirements")' in preview






def test_custom_appearance_cannot_claim_a_catalogue_theme():
    signal = (ROOT / "services" / "Signal.qml").read_text()
    themes = (ROOT / "modules/controlcenter/appearance/sections/ThemesSection.qml").read_text()
    pane = (ROOT / "modules/controlcenter/appearance/AppearancePane.qml").read_text()

    assert 'themeId = scheme.id || ""' in signal
    assert "Signal.themeStateReady && !!appliedId" in themes
    assert "savedThemeMissing" in themes
    assert "Following your wallpaper" not in themes + pane
    assert 'previewSource = "current"' in pane
    assert 'previewTitle = qsTr("Custom appearance")' in pane
    assert 'if (previewActive && previewSource !== "current")' in pane


def test_wallpaper_never_recolours_the_shell():
    wallpapers = (ROOT / "services" / "Wallpapers.qml").read_text()
    pane = (ROOT / "modules/controlcenter/appearance/AppearancePane.qml").read_text()
    assert "Signal" not in wallpapers and "ImageAnalyser" not in wallpapers
    assert "ImageAnalyser" not in pane
    assert not (ROOT / "services" / "WallpaperAnalysis.qml").exists()


@requires_qs
def test_qs_data_wallpapers_discovery_dedup_and_fallback_scope(tmp_path: Path):
    if shutil.which("dbus-run-session") is None:
        import pytest
        pytest.skip("NOT RUN: dbus-run-session is not installed")

    png_bytes = base64.b64decode(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    seed_xdg(xdg)
    data_custom = xdg / "data" / "hornero" / "wallpapers" / "custom-pack"
    data_disc = xdg / "data" / "hornero" / "wallpapers" / "discovered"
    pics_ded = xdg / "home" / "Pictures" / "Wallpapers" / "dedicated-pack"
    for d in (data_custom, data_disc, pics_ded):
        d.mkdir(parents=True, exist_ok=True)
    wall_a = data_custom / "a.png"
    wall_r = data_disc / "remote.png"
    wall_b = pics_ded / "b.png"
    for f in (wall_a, wall_r, wall_b):
        f.write_bytes(png_bytes)

    themes_payload = [
        {
            "id": "dedicated-pack",
            "name": "Dedicated Pack",
            "mode": "dark",
            "wallpaperDir": "dedicated-pack",
            "defaultWallpaper": "b.png",
            "wallpaperPath": str(wall_b),
            "wallpaperPaths": {"b.png": str(wall_b)},
            "swatch": {"base": "#111318"},
        },
        {
            "id": "jacaranda",
            "name": "Jacaranda",
            "mode": "light",
            "wallpaperDir": "hornero-signal-day",
            "defaultWallpaper": "hornero-signal-day-01.png",
            "swatch": {"base": "#f4f4f6"},
        },
    ]
    bindir = tmp_path / "bin"
    bindir.mkdir()
    ctl = bindir / "horneroctl"
    ctl.write_text(
        "#!/usr/bin/env python3\n"
        "import json, sys\n"
        "args = sys.argv[1:]\n"
        "if args[:4] == ['appearance', 'theme', 'list', '--full']:\n"
        f"    print(json.dumps({themes_payload!r}))\n"
        "elif args[:2] == ['wallpaper', 'current']:\n"
        f"    print({str(wall_b)!r})\n"
        "elif args[:3] == ['appearance', 'gtk', 'list']:\n"
        "    print('Adwaita')\n"
        "elif args[:3] == ['appearance', 'gtk', 'icons']:\n"
        "    print('Papirus')\n"
        "else:\n"
        "    print('')\n",
        encoding="utf-8",
    )
    ctl.chmod(0o755)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.services
import qs.modules.controlcenter
import qs.modules.controlcenter.appearance
import qs.modules.controlcenter.components

ShellRoot {
    id: harness

    property var _wc: Wallpapers
    property var _tc: ThemeCatalogue
    property bool _done: false

    Session {
        id: sess
        active: "appearance"
        activeIndex: 0
    }

    Window {
        width: 1200
        height: 800
        visible: true

        AppearancePane {
            id: pane
            anchors.fill: parent
            session: sess
        }

        WallpaperGrid {
            id: grid
            width: 400
            height: 300
            session: sess
            previewController: pane
            wallpaperScopeDir: pane.wallpaperScopeDir
            wallpaperUsesSharedFallback: pane.wallpaperUsesSharedFallback
            showAllWallpapers: pane.wallpaperShowAll
            onToggleShowAllRequested: pane.wallpaperShowAll = !pane.wallpaperShowAll
        }
    }

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            if (harness._done || !ThemeCatalogue.loaded)
                return;
            const paths = Wallpapers.list.map(e => e.path);
            if (paths.indexOf("__WALL_A__") < 0 || paths.indexOf("__WALL_R__") < 0 || paths.indexOf("__WALL_B__") < 0)
                return;
            harness._done = true;

            const remoteCount = paths.filter(p => p === "__WALL_R__").length;
            const playablePaths = Wallpapers._playableWallpapers().map(e => e.path);
            const playableRemoteCount = playablePaths.filter(p => p === "__WALL_R__").length;

            pane.stageThemeApply("dedicated-pack");
            const dedShowAll = pane.wallpaperShowAll;
            const dedShared = pane.wallpaperUsesSharedFallback;
            const dedModels = grid.displayModel.map(e => e.path);

            pane.stageThemeApply("jacaranda");
            const jacShowAll = pane.wallpaperShowAll;
            const jacShared = pane.wallpaperUsesSharedFallback;
            const jacModels = grid.displayModel.map(e => e.path);

            grid.toggleShowAllRequested();
            const jacToggledShowAll = pane.wallpaperShowAll;

            console.log("R3_DISCOVERY_RES " + JSON.stringify({
                remoteCount,
                playableRemoteCount,
                dedShowAll,
                dedShared,
                dedModels,
                jacShowAll,
                jacShared,
                jacHasA: jacModels.indexOf("__WALL_A__") >= 0,
                jacHasR: jacModels.indexOf("__WALL_R__") >= 0,
                jacHasB: jacModels.indexOf("__WALL_B__") >= 0,
                jacToggledShowAll
            }));
            Qt.quit();
        }
    }

    Timer {
        interval: 8000
        running: true
        repeat: false
        onTriggered: {
            if (!harness._done) {
                console.error("R3_DISCOVERY_TIMEOUT paths=" + JSON.stringify(Wallpapers.list.map(e => e.path)));
                Qt.exit(1);
            }
        }
    }
}
""".replace("__WALL_A__", str(wall_a)).replace("__WALL_R__", str(wall_r)).replace("__WALL_B__", str(wall_b)),
        encoding="utf-8",
    )

    env = {
        "PATH": f"{bindir}:{os.environ['PATH']}",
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
        capture_output=True, text=True, timeout=45, env=env, cwd=tmp_path,
    )
    out = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{out[-2000:]}"
    assert "Binding loop" not in out, out[-2000:]
    assert "TypeError:" not in out, out[-2000:]
    assert "ReferenceError:" not in out, out[-2000:]
    lines = [ln for ln in out.splitlines() if "R3_DISCOVERY_RES " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("R3_DISCOVERY_RES ", 1)[1])
    assert res["remoteCount"] == 1, res
    assert res["playableRemoteCount"] == 1, res
    assert res["dedShowAll"] is False, res
    assert res["dedShared"] is False, res
    assert res["dedModels"] == [str(wall_b)], res
    assert res["jacShowAll"] is True, res
    assert res["jacShared"] is True, res
    assert res["jacHasA"] and res["jacHasR"] and res["jacHasB"], res
    assert res["jacToggledShowAll"] is False, res
