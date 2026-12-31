"""Wave 4: World-Class Control Center Customization UX & Global Look-and-Feel Polish."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
from test_customisation_overview import run_js

CC = ROOT / "modules" / "controlcenter"
SECTIONS = CC / "appearance" / "sections"


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def test_border_section_frame_zero_ranges_and_reset():
    src = _read(SECTIONS / "BorderSection.qml")
    assert 'qsTr("Screen bezel frame")' in src
    assert 'qsTr("Draw a continuous frame around the screen edge")' in src
    assert "Config.border.frameEnabled" in src

    # Both Border rounding and Border thickness allow true 0px sharp/frameless values.
    rounding_block = src.split('qsTr("Border rounding")', 1)[1].split("onValueModified", 1)[0]
    thickness_block = src.split('qsTr("Border thickness")', 1)[1].split("onValueModified", 1)[0]
    assert "from: 0\n" in rounding_block and "bottom: 0\n" in rounding_block
    assert "from: 0\n" in thickness_block and "bottom: 0\n" in thickness_block

    assert 'qsTr("Reset border")' in src
    assert 'Undo.offerValues("border-reset"' in src


def test_scales_section_zero_rounding_five_presets_and_reset():
    src = _read(SECTIONS / "ScalesSection.qml")

    # 5 corner-radius presets promoted above AdvancedDisclosure
    before_adv = src.split("AdvancedDisclosure {", 1)[0]
    for label in ("Sharp 0×", "Crisp 0.5×", "Default 1×", "Soft 1.4×", "Plush 1.8×"):
        assert f'qsTr("{label}")' in before_adv, f"missing corner radius preset {label}"

    # Rounding scale slider allows 0
    rounding_block = src.split('qsTr("Rounding scale")', 1)[1].split("onValueModified", 1)[0]
    assert "from: 0\n" in rounding_block and "bottom: 0\n" in rounding_block

    assert 'qsTr("Reset scales")' in src
    assert 'Undo.offerValues("scales-reset"' in src


def test_animations_and_look_deduplicated_unified_reduced_motion_and_test_strip():
    anim = _read(SECTIONS / "AnimationsSection.qml")
    look = _read(SECTIONS / "LookSection.qml")
    bg = _read(SECTIONS / "BackgroundSection.qml")

    # Unified Reduce motion binds Config.appearance.reducedMotion
    rm_block = anim.split('qsTr("Reduce motion")', 1)[1].split("SectionContainer", 1)[0]
    assert "checked: Config.appearance.reducedMotion" in rm_block
    assert "Config.appearance.reducedMotion = checked" in rm_block

    # Interactive motion-feel test strip uses live curves, durations & trailRatio
    assert 'qsTr("Test motion feel")' in anim
    assert "Appearance.anim.curves.settle" in anim
    assert "Appearance.anim.durations.settle" in anim
    assert "Appearance.anim.trailRatio" in anim

    # Reset animations backed by Undo
    assert 'qsTr("Reset animations")' in anim
    assert 'Undo.offerValues("animations-reset"' in anim

    # Deduplicated: Curve style lives in AnimationsSection, LookSection links to it
    assert 'qsTr("Curve style")' in anim
    assert 'id: "lively"' in anim
    assert 'id: "lively"' not in look
    assert 'revealSection("animations")' in look

    # Deduplicated: Wallpaper transition + Reveal origin live in BackgroundSection;
    # AnimationsSection links to Background
    assert 'id: "fade-black"' in bg
    assert "Config.background.wallpaperTransitionOrigin" in bg
    assert 'id: "fade-black"' not in anim
    assert 'revealSection("background")' in anim


def test_fonts_section_search_monospace_weight_specimen_and_reset():
    fonts = _read(SECTIONS / "FontsSection.qml")
    look = _read(SECTIONS / "LookSection.qml")

    # Search filter and Monospace only toggle
    assert "SearchBar {" in fonts
    assert 'qsTr("Monospace only")' in fonts
    assert "Qt.fontFamilies()" in fonts
    assert "model: root.filteredFamilies" in fonts

    # Text weight shift moved from LookSection into FontsSection
    assert 'target: Config.appearance.font.weight' in fonts and 'key: "shift"' in fonts
    assert 'target: Config.appearance.font.weight' not in look

    # Live typography specimen card
    assert 'qsTr("Typography specimen")' in fonts
    assert "font.family: rootPane.fontFamilyDisplay" in fonts
    assert "font.family: rootPane.fontFamilySans" in fonts
    assert "font.family: rootPane.fontFamilyMono" in fonts

    # Reset fonts with Undo
    assert 'qsTr("Reset fonts")' in fonts
    assert 'Undo.offerValues("fonts-reset"' in fonts


def test_transparency_section_legibility_warning_desktop_studio_and_reset():
    src = _read(SECTIONS / "TransparencySection.qml")
    assert "rootPane.transparencyEnabled && rootPane.transparencyBase < 0.35" in src
    assert 'name: "alert-triangle"' in src
    assert "Accessible.AlertMessage" in src
    assert "Plugins.setDesktopEditing(true)" in src
    assert 'qsTr("Reset transparency")' in src
    assert 'Undo.offerValues("transparency-reset"' in src


def test_chromatic_specimen_board_live_tokens_and_footer():
    src = _read(SECTIONS / "ChromaticSpecimenBoard.qml")
    for token in (
        "VisualTokens.surfaceRadius",
        "VisualTokens.cardRadius",
        "VisualTokens.borderWidth",
        "Config.appearance.rounding.scale",
        "Config.border.frameEnabled",
        "Config.border.thickness",
        "Config.border.rounding",
        "Config.appearance.transparency.enabled",
        "Config.appearance.transparency.base",
        "Config.appearance.transparency.layers",
        "Config.appearance.spacing.scale",
        "Config.appearance.padding.scale",
        "Config.appearance.font.size.scale",
        "Appearance.font.weight.regular",
        "liveReadoutFooter",
    ):
        assert token in src, f"ChromaticSpecimenBoard missing live token {token}"
    # Hardcoded radius: 2 literals replaced by live scaled radius tokens
    assert not re.search(r"^\s*radius:\s*2\s*$", src, re.M)


def test_visual_studio_quick_bar_wired_across_key_panes():
    qb = _read(CC / "components" / "VisualStudioQuickBar.qml")
    assert 'qsTr("Desktop Studio Canvas")' in qb
    assert "Plugins.setDesktopEditing(true)" in qb
    assert 'qsTr("Screen & Panel Map")' in qb
    assert 'navigateTo("layout"' in qb
    assert 'qsTr("Bars & Modules")' in qb
    assert 'navigateTo("taskbar"' in qb

    for rel in (
        "appearance/AppearancePane.qml",
        "layout/LayoutPane.qml",
        "customisation/CustomisationPane.qml",
    ):
        pane = _read(CC / rel)
        assert "VisualStudioQuickBar {" in pane, f"{rel} missing VisualStudioQuickBar"


def test_pane_registry_new_search_targets_and_customisation_routes():
    reg = _read(CC / "PaneRegistry.qml")
    for target_id in (
        "desktop-studio",
        "desktop-clock",
        "visualiser",
        "border",
        "rounding",
        "personality",
        "popout-sizes",
        "controlcenter-window",
        "dashboard-workspaces",
        "sidebar",
    ):
        assert f'id: "{target_id}"' in reg, f"PaneRegistry missing searchTarget {target_id}"

    routes = run_js(
        """
        return {
            anim: whereFor("appearance.anim.curveStyle"),
            animScale: whereFor("appearance.anim.durations.scale"),
            personality: whereFor("appearance.personality"),
            atmosphere: whereFor("appearance.atmosphere.lamp"),
            motionProfile: whereFor("appearance.motionProfile"),
            reducedMotion: whereFor("appearance.reducedMotion")
        };
        """,
        {},
    )
    assert routes["anim"] == {"pane": "appearance", "section": "animations"}
    assert routes["animScale"] == {"pane": "appearance", "section": "animations"}
    assert routes["personality"] == {"pane": "appearance", "section": ""}
    assert routes["atmosphere"] == {"pane": "appearance", "section": "atmosphere"}
    assert routes["motionProfile"] == {"pane": "appearance", "section": "animations"}
    assert routes["reducedMotion"] == {"pane": "appearance", "section": "animations"}


@requires_qs
def test_offscreen_control_center_ux_panes_and_sections_load_cleanly(tmp_path: Path):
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
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read(ROOT / "config" / "shell.default.json"), encoding="utf-8")

    probe = root / "shell.qml"
    probe.write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.appearance as CCAppearance
import qs.modules.controlcenter.appearance.sections as AppSections
import qs.modules.controlcenter.layout as CCLayout
import qs.modules.controlcenter.customisation as CCCustom

ShellRoot {
    id: harness

    Window {
        id: win
        width: 1100
        height: 800
        visible: true

        CC.Session {
            id: mockSession
            root: win
            active: "appearance"
        }

        CCAppearance.AppearancePane {
            id: appearancePane
            width: 1000
            height: 700
            session: mockSession
        }

        CCLayout.LayoutPane {
            id: layoutPane
            width: 900
            height: 700
            session: mockSession
        }

        CCCustom.CustomisationPane {
            id: customPane
            width: 900
            height: 700
            session: mockSession
        }

        Column {
            width: 500
            AppSections.BorderSection { id: borderSec; width: 480; rootPane: appearancePane; expanded: true }
            AppSections.ScalesSection { id: scalesSec; width: 480; rootPane: appearancePane; expanded: true }
            AppSections.AnimationsSection { id: animSec; width: 480; rootPane: appearancePane; expanded: true }
            AppSections.FontsSection { id: fontsSec; width: 480; rootPane: appearancePane; expanded: true }
            AppSections.TransparencySection { id: transSec; width: 480; rootPane: appearancePane; expanded: true }
            AppSections.ChromaticSpecimenBoard {
                id: specimen
                width: 480
                height: 360
                palette: appearancePane.liveColors()
            }
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            function fail(msg) {
                console.error("WAVE4_FAIL:", msg);
                Qt.exit(1);
            }

            // Border 0px + reset
            Config.border.frameEnabled = false;
            appearancePane.borderRounding = 0;
            appearancePane.borderThickness = 0;
            appearancePane.saveConfig();
            if (specimen.bezelInset !== 0)
                fail("specimen bezelInset should be 0 when frameEnabled is false");
            borderSec.resetBorder();
            if (!Config.border.frameEnabled || appearancePane.borderRounding !== 25 || appearancePane.borderThickness !== 6)
                fail("resetBorder did not restore factory values");

            // Scales 0x sharp preset + reset
            scalesSec.applyRoundingPreset(0.0);
            if (appearancePane.roundingScale !== 0.0 || specimen.chipRadius !== 0)
                fail("0x sharp rounding preset did not propagate to specimen");
            scalesSec.resetScales();
            if (appearancePane.roundingScale !== 1.0)
                fail("resetScales did not restore 1.0");

            // Transparency legibility + live specimen alpha + reset
            appearancePane.transparencyEnabled = true;
            appearancePane.transparencyBase = 0.25;
            appearancePane.saveConfig();
            if (specimen.surface("panel").a > 0.35)
                fail("specimen surface alpha did not respond to transparencyBase");
            transSec.resetTransparency();
            if (appearancePane.transparencyEnabled || Math.abs(appearancePane.transparencyBase - 0.85) > 0.01)
                fail("resetTransparency did not restore factory values");

            // Fonts search filter + reset
            fontsSec.monoOnly = true;
            const monoCount = fontsSec.filteredFamilies.length;
            fontsSec.fontQuery = "zzzz-definitely-not-a-font";
            if (fontsSec.filteredFamilies.length !== 0)
                fail("fontQuery filter did not narrow fontFamilies");
            fontsSec.fontQuery = "";
            fontsSec.monoOnly = false;
            appearancePane.fontSizeScale = 1.25;
            Config.appearance.font.weight.shift = 100;
            fontsSec.resetFonts();
            if (appearancePane.fontSizeScale !== 1.0 || Config.appearance.font.weight.shift !== 0)
                fail("resetFonts did not restore factory values");

            // Animations unified reducedMotion + reset
            Config.appearance.reducedMotion = true;
            if (!Appearance.anim.reduced)
                fail("reducedMotion did not activate Appearance.anim.reduced");
            animSec.resetAnimations();
            if (Config.appearance.reducedMotion && !SystemMotion.reduced)
                fail("resetAnimations did not clear reducedMotion");

            console.log("WAVE4_OFFSCREEN_OK " + JSON.stringify({ monoCount: monoCount }));
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )

    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
        "QT_QPA_PLATFORM": "offscreen",
        "QT_FORCE_STDERR_LOGGING": "1",
        "QT_LOGGING_RULES": "qt.qml.binding.removal.info=false",
    }
    res = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(probe)],
        cwd=str(root),
        env=env,
        capture_output=True,
        text=True,
        timeout=45,
    )
    combined = (res.stdout or "") + "\n" + (res.stderr or "")
    assert res.returncode == 0, f"qs exited {res.returncode}:\n{combined}"
    assert "WAVE4_OFFSCREEN_OK" in combined, f"Missing marker:\n{combined}"
    for bad in ("TypeError", "ReferenceError", "Binding loop", "Cannot assign to non-existent property"):
        assert bad not in combined, f"QML runtime error `{bad}` in output:\n{combined}"
