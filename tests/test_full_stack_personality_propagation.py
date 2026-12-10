"""Full-stack Visual Personality, Nest, Atmosphere, Windows, Fonts, and Welcome propagation contracts."""
from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(rel: str, expr: str):
    node = shutil.which("node")
    assert node, "node is required to execute JS model tests"
    src = _read(rel).replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True,
        text=True,
        check=True,
        timeout=20,
    )
    return json.loads(proc.stdout)


def test_appearance_suggested_faces_and_curve_bias_contracts():
    app = _read("config/Appearance.qml")
    for pair in (
        'id === "cozy" ? "cozy"',
        'id === "kawaii" ? "morph"',
        'id === "signal" ? "plate"',
        'id === "quiet" ? "minimal"',
        'id === "neo" ? "trace"',
        'id === "arcade" ? "pixel"',
    ):
        assert pair in app, f"Appearance.qml missing suggestedWorkspaceFace mapping: {pair}"

    curves = app.split("component Curves: QtObject {", 1)[1].split("readonly property list<real> standard", 1)[0]
    assert 'if (normalized === "smooth")' in curves
    assert "root.personality.curveBias" in curves

    look = _read("modules/controlcenter/appearance/sections/LookSection.qml")
    cozy_block = look.split('id: "cozy"', 1)[1].split("}", 1)[0]
    assert 'curve: "smooth"' in cozy_block, "Cozy look must not lock curveStyle out of personality curveBias"


def test_atmosphere_scanline_personality_floor_contract():
    app = _read("config/Appearance.qml")
    for token in ('"scanlinesFloor": 0.333', '"scanlinesFloor": 0.583', '"scanlinesFloor": 0.833', '"scanlinesFloor": 0.0'):
        assert token in app, f"Appearance.qml missing {token}"

    atmo = _read("services/Atmosphere.qml")
    assert "_effectiveScanlineKnob" in atmo
    assert "_bias.scanlinesFloor" in atmo
    assert "active && !lowPower" in atmo

    # Verify floors land cleanly inside atmosphere.js hard ceilings (<= 0.06)
    res = _run_js(
        "services/atmosphere.js",
        """
        return {
            arcade: levels({ enabled: true, scanlines: 0.833 }, false, false).scanlines,
            neo: levels({ enabled: true, scanlines: 0.583 }, false, false).scanlines,
            signal: levels({ enabled: true, scanlines: 0.333 }, false, false).scanlines,
            cozy: levels({ enabled: true, scanlines: 0.0 }, false, false).scanlines,
            dayArcade: levels({ enabled: true, scanlines: 0.833 }, true, false).scanlines,
            lowPowerArcade: levels({ enabled: true, scanlines: 0.833 }, false, true).scanlines
        };
        """,
    )
    assert 0.045 <= res["arcade"] <= 0.06
    assert 0.030 <= res["neo"] <= 0.040
    assert 0.015 <= res["signal"] <= 0.025
    assert res["cozy"] == 0
    assert res["dayArcade"] == 0
    assert res["lowPowerArcade"] == 0


def test_shell_surfaces_and_controls_consume_visual_tokens():
    bar = _read("modules/bar/Bar.qml")
    assert "VisualTokens.surfaceRadius" in bar
    assert "VisualTokens.borderWidth" in bar
    assert "VisualTokens.softBorderColor" in bar

    border = _read("modules/drawers/Border.qml")
    assert "VisualTokens.softBorderColor" in border
    assert "VisualTokens.borderWidth" in border

    for rel in ("components/controls/ButtonBase.qml", "components/controls/TextButton.qml"):
        src = _read(rel)
        assert "Appearance.personality.chipStyle" in src, rel
        assert 'cs === "kawaii"' in src and "Math.round(height / 2)" in src, rel
        assert 'cs === "stepped"' in src, rel
        assert 'Appearance.personality.id === "neo"' in src, rel
        assert "Appearance.personality.effectiveRounding.normal" in src, rel
        assert "VisualTokens.borderWidth" in src, rel
        assert "VisualTokens.softBorderColor" in src, rel

    for rel in (
        "components/controls/CollapsibleSection.qml",
        "modules/controlcenter/components/ChannelPanel.qml",
        "modules/controlcenter/appearance/NowUsingStrip.qml",
    ):
        src = _read(rel)
        assert "VisualTokens.cardRadius" in src, rel
        assert "VisualTokens.borderWidth" in src, rel
        assert "VisualTokens.softBorderColor" in src, rel

    frame = _read("components/placement/SurfaceFrame.qml")
    assert "VisualTokens.personalityId" in frame
    assert "_shadowBlur" in frame and "_shadowColor" in frame
    assert "strokeWidth: VisualTokens.borderWidth" in frame


def test_appearance_pane_nests_personality_fonts_and_resync_contracts():
    cfg = _read("config/Config.qml")
    assert "signal reloaded()" in cfg
    assert "root.reloaded();" in cfg

    pane = _read("modules/controlcenter/appearance/AppearancePane.qml")
    assert "NestsSection {" in pane
    assert '"horneroctl", "appearance", "personality", "set", pid, "--yes"' in pane
    assert "root.syncVisualPersonality(modelData.id)" in pane
    assert '"horneroctl", "appearance", "fonts", "set", "--yes"' in pane
    assert '"--sans", sans' in pane and '"--mono", mono' in pane
    assert "function onReloaded(): void" in pane
    resync = pane.split("function resyncFromConfig(): void {", 1)[1].split("\n    }\n", 1)[0]
    for field in (
        "root.fontFamilyMono",
        "root.fontFamilySans",
        "root.transparencyEnabled",
        "root.transparencyBase",
        "root.borderRounding",
        "root.borderThickness",
    ):
        assert field in resync, f"resyncFromConfig missing {field}"
    assert "GTK, Qt6, KDE palettes, and icons sync automatically" in pane

    fonts = _read("modules/controlcenter/appearance/sections/FontsSection.qml")
    assert fonts.count("rootPane.syncDesktopFonts();") == 2

    nests = _read("modules/controlcenter/appearance/sections/NestsSection.qml")
    assert '"horneroctl", "nest", "list", "--json"' in nests
    assert '"horneroctl", "nest", "apply", String(nest.id), "--yes"' in nests
    for nid in ("kawaii-desktop", "cozy-desktop", "signal-night", "professional-light", "studio", "gaming"):
        assert f'id: "{nid}"' in nests, f"NestsSection fallback missing {nid}"
    assert "Toaster.toast(" in nests


def test_windows_pane_queue_refresh_and_effects_contracts():
    win = _read("modules/controlcenter/windows/WindowsPane.qml")
    assert "probedOnActive" not in win, "WindowsPane must refresh whenever opened/active, not once"
    assert "_pendingFlags" in win and "_drainSetQueue" in win
    assert "function onPersonalityChanged(): void" in win
    assert "d.blur" in win and "d.shadow" in win and "d.inactive_opacity" in win
    assert '"--blur"' in win and '"--shadow"' in win and '"--inactive-opacity"' in win


def test_welcome_preview_tx_preserves_cozy_pixel_and_defers_experience_mode():
    res = _run_js(
        "services/welcome_preview_tx.js",
        """
        let tx = createInitialTx();
        tx = begin(tx, {
            themeId: "hornero-signal-night",
            themeMode: "dark",
            wallpaperPath: "",
            layoutPreset: "hornero-left",
            chromaticActive: false,
            personality: "cozy",
            experienceMode: "everyday",
            workspaceFace: "cozy"
        }, 1000, "2026-12-10T00:00:00Z");
        tx = update(tx, { personality: "arcade", workspaceFace: "pixel", experienceMode: "gaming" });
        const committed = commit(tx);
        const reverted = revert(tx);
        return { committed, reverted };
        """,
    )
    assert res["committed"]["targetWorkspaceFace"] == "pixel"
    assert res["reverted"]["baseline"]["workspaceFace"] == "cozy"
    assert res["reverted"]["restoreWorkspaceFace"] is True

    tx_qml = _read("modules/welcome/PreviewTransaction.qml")
    assert '"cozy", "pixel"' in tx_qml
    assert 'property string _previewCompId: ""' in tx_qml
    assert '"horneroctl", "nest", "apply", compId, "--yes"' in tx_qml
    comp_fn = tx_qml.split("function previewComposition(comp: var): void {", 1)[1].split("\n    }\n", 1)[0]
    assert "Experience.set(" not in comp_fn, "previewComposition must not mutate live Experience mode before apply()"

    pipeline = _read("services/ThemePipeline.qml")
    cli_exit = pipeline.split("id: applyThemeCliProc", 1)[1].split("Connections {", 1)[0]
    assert "Config.appearance.theme = finishedId;" in cli_exit
    assert "Config.save();" in cli_exit
