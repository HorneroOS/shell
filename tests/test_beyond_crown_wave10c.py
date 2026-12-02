"""Wave 10C tests: Beyond Serpantinum Crown Jewel Upgrade.

Covers all 4 pillars:
1. Cinematic Diagonal Wallpaper Carousel sizing, center emphasis (1.16x / 0.86x / 0.72x),
   z-order (10 / 5 / 2), sharp 1.2x DPR sourceSize, and zero-overlap tight slotStride.
2. 5 Hornero-native Signal workspace faces (plate, morph, trace, cockpit, minimal),
   zero idle cost, reduced motion & vertical/horizontal orientation support, Control Center
   UI & i18n coverage.
3. Smart right-edge hover for Sidebar (240ms intent, strict safe zones y<96 / Utilities /
   OSD / Bar, #785 click-latch & resize-grace stability, grab-free hover open).
4. Welcome Window.qml responsive fill + ExploreView editorial width, and ThemePipeline.qml
   IPC catalogue theme delegation without recursion.
"""
from __future__ import annotations

import json
import math
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
from signal_tokens import built_in_themes

WS = ROOT / "modules" / "bar" / "components" / "workspaces"


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _code(src: str) -> str:
    return re.sub(r"//[^\n]*", "", src)


# ── Pillar 1: Cinematic Diagonal Wallpaper Carousel ───────────────────────────


def _compute_carousel_geometry(w: float, h: float, morph: bool = True) -> dict[str, float]:
    portrait = h > w
    stage_h = max(240.0, h - 200.0)
    max_w_stage = max(200.0, w - 24.0 * 4.0)
    max_h_stage = max(150.0, (stage_h - 16.0 * 2.0) / 1.18)
    target_h = round(min(460.0, w * 0.72) * 0.62) if portrait else max(210.0, min(360.0, stage_h * 0.34))
    target_w = min(460.0, w * 0.72) if portrait else min(620.0, w * 0.36, round(target_h * 1.62))
    card_w = round(min(target_w, max_w_stage, max_h_stage * 1.62))
    card_h = round(card_w * 0.62) if portrait else round(card_w / 1.62)
    slant = card_h * 0.20 if morph else 0.0
    eff_span = max(120.0, card_w - slant)
    stride = max(1.0, round(eff_span * 1.01 + 22.0))
    # Actual gap between focused center card (1.16x) and adjacent card (0.86x, y-shifted 11px)
    half_vis = eff_span * 0.5
    gap = stride - (1.16 + 0.86) * half_vis - (0.20 * 11.0 if morph else 0.0)
    return {
        "card_w": card_w,
        "card_h": card_h,
        "center_w": round(card_w * 1.16),
        "center_h": round(card_h * 1.16),
        "max_scaled_h": card_h * 1.18,
        "stage_h": stage_h,
        "stride": stride,
        "gap": gap,
    }


@pytest.mark.parametrize(
    "dims,min_center_w,min_center_h",
    [
        ((1920, 1080), 530, 325),
        ((2560, 1600), 650, 400),
        ((3840, 2160), 650, 400),
        ((1080, 1920), 510, 315),
    ],
)
def test_carousel_geometry_hero_scale_clearances_and_gap(dims, min_center_w, min_center_h):
    g = _compute_carousel_geometry(dims[0], dims[1], morph=True)
    assert g["center_w"] >= min_center_w, g
    assert g["center_h"] >= min_center_h, g
    # Must leave clear margin below headerPill and above floatingToolbar even at 1.18x
    assert g["max_scaled_h"] <= g["stage_h"] - 24.0, g
    # Diagonal edge gap between 1.16x center and 0.86x neighbor stays in 16..28 px with zero overlap
    assert 16.0 <= g["gap"] <= 28.0, g
    # Tighter than old 1.08 * cardWidth stride
    assert g["stride"] < g["card_w"] * 1.0, g


def test_carousel_qml_contracts():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    card = _read("modules/wallpaper/CarouselCard.qml")

    assert "Math.min(420, gallery.width * 0.26)" not in win
    assert "maxCardHByStage" in win and "/ 1.18" in win
    assert "Math.min(620, gallery.width * 0.36" in win
    assert "Math.min(460, gallery.width * 0.72)" in win
    assert "effectiveCardSpan * 1.01 + 22" in win
    assert "z: slotCard.z" in win
    assert "(PathView.edgeOpacity ?? 1.0) * slotCard.depthOpacity" in win

    assert "absDistance < 0.5 ? 10 : (absDistance < 1.5 ? 5 : 2)" in card
    assert "0.86 + 0.30 * focusProximity" in card
    assert "0.72 + 0.14 * peripheralProximity" in card
    assert "0.86 + 0.14 * focusProximity" in card
    assert "0.55 + 0.31 * peripheralProximity" in card
    assert "card.cardWidth * 1.2 * card.dpr" in card
    assert "card.cardHeight * 1.2 * card.dpr" in card
    assert "id: focusHalo" in card


# ── Pillar 2: 5 Hornero-Native Signal Workspace Faces ─────────────────────────


def test_five_workspace_faces_wired_in_strip_config_and_controlcenter():
    strip = _read("modules/bar/components/workspaces/Workspaces.qml")
    pane = _read("modules/controlcenter/taskbar/TaskbarPane.qml")
    cfg = _read("config/BarConfig.qml")

    for face_id, label in (
        ("plate", "Plate"),
        ("morph", "Morph"),
        ("trace", "Trace"),
        ("cockpit", "Cockpit"),
        ("minimal", "Minimal"),
    ):
        assert f'"{face_id}"' in strip
        assert f'id: "{face_id}"' in pane
        assert f'qsTr("{label}")' in pane
        assert f'"{face_id}"' in cfg


@pytest.mark.parametrize("filename", ["TraceIndicator.qml", "CockpitIndicator.qml", "MinimalIndicator.qml"])
def test_new_workspace_face_components_zero_idle_no_shader_and_motion_gated(filename):
    raw = (WS / filename).read_text(encoding="utf-8")
    c = _code(raw)
    assert "Timer" not in c
    assert "ShaderEffect" not in c and ".frag" not in c
    assert "Animation.Infinite" not in c and "loops:" not in c
    assert "Appearance.rounding.full" not in c
    assert '"#' not in c and "Material" not in c
    assert "Appearance.anim.reduced" in raw
    assert "onVisibleChanged" in raw
    assert "vertical" in raw
    assert "edge" in raw
    assert "root.receded" in raw
    assert "root.tone.signal" in raw
    assert "activeWsId === null || activeWsId === undefined" in raw
    assert "visible: !!root.target" in raw


# ── Pillar 3: Smart Right-Edge Hover for Sidebar ──────────────────────────────


def test_sidebar_hover_config_and_interactions_contracts():
    scfg = _read("config/SidebarConfig.qml")
    assert "property bool showOnHover: true" in scfg
    assert "property int hoverIntentMs: 240" in scfg

    defaults = json.loads(_read("config/shell.default.json"))
    assert defaults["sidebar"]["showOnHover"] is True
    assert defaults["sidebar"]["hoverIntentMs"] == 240

    cfg_qml = _read("config/Config.qml")
    assert "showOnHover: sidebar.showOnHover" in cfg_qml
    assert "hoverIntentMs: sidebar.hoverIntentMs" in cfg_qml

    inter = _read("modules/drawers/Interactions.qml")
    for sym in (
        "function inSidebarRevealStrip(",
        "sidebarHoverIntentTimer",
        "sidebarResizeGraceTimer",
        "sidebarLeaveTimer",
        "sidebarClickLatched",
        "sidebarShortcutActive",
        "sidebarKeyboardIntent",
        "noteSidebarInteraction",
        "noteSidebarResize",
        "isTextInputFocused(panels.sidebar)",
    ):
        assert sym in inter, sym

    # Strict exclusions on reveal strip: top-right close zone (y < 96), Utilities, OSD, Bar
    reveal_block = inter.split("function inSidebarRevealStrip(", 1)[1].split("function _pointerInSidebarRevealStrip", 1)[0]
    assert "y < 96" in reveal_block
    assert "inBarArea(x, y)" in reveal_block
    assert "inBottomPanel(root.panels.utilities, x, y)" in reveal_block
    assert "inRightPanel(root.panels.osd, x, y)" in reveal_block

    intent_block = inter.split("id: sidebarHoverIntentTimer", 1)[1].split("}", 2)[0]
    assert "repeat: false" in intent_block and "running: false" in intent_block
    assert "Config.sidebar.hoverIntentMs" in intent_block
    assert "!root.pressed" in inter.split("id: sidebarHoverIntentTimer", 1)[1].split("id: sidebarResizeGraceTimer", 1)[0]
    assert "_sidebarOpeningByHover" in inter

    leave_block = inter.split("id: sidebarLeaveTimer", 1)[1].split("}", 1)[0]
    assert "interval: 260" in leave_block
    assert "repeat: false" in leave_block and "running: false" in leave_block

    drawers = _read("modules/drawers/Drawers.qml")
    ki_line = next(ln for ln in drawers.splitlines() if "property bool keyboardIntent:" in ln)
    kr_line = next(ln for ln in drawers.splitlines() if "property Item keyboardRoot:" in ln)
    assert "!Config.sidebar.showOnHover || interactions.sidebarKeyboardIntent" in ki_line
    assert "!Config.sidebar.showOnHover || interactions.sidebarKeyboardIntent" in kr_line

    npane = _read("modules/controlcenter/notifications/NotificationsPane.qml")
    assert "Config.sidebar.showOnHover" in npane


# ── Pillar 4: Welcome Responsive Fill & ThemePipeline IPC Fix ─────────────────


def test_welcome_window_responsive_fill_and_theme_pipeline_contracts():
    win = _read("modules/welcome/Window.qml")
    assert "id: windowRoot" in win
    assert "width: win.width > 0 ? win.width : win.implicitWidth" in win
    assert "height: win.height > 0 ? win.height : win.implicitHeight" in win

    explore = _read("modules/welcome/views/ExploreView.qml")
    assert "1440" in explore
    assert "columnsCount" in explore

    sig = _read("services/Signal.qml")
    assert "function diskSchemeId(): string" in sig

    pipe = _read("services/ThemePipeline.qml")
    assert "property string _cliDelegatedId" in pipe
    assert "Signal.diskSchemeId() === id" in pipe
    assert "root._cliApplying && root._cliThemeId === id" in pipe
    assert "root.applyTheme(id," in pipe
    assert "(root._busy || root._cliApplying)" in pipe


# ── Live Offscreen Quickshell Behavioral Probes ───────────────────────────────


def _prep_shell(tmp_path: Path, theme_id: str = "hornero-signal-night") -> tuple[Path, Path]:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in ("config/hornero", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())
    theme = built_in_themes()[theme_id]
    (xdg / "state/hornero/signal/scheme.json").write_text(
        json.dumps(
            {
                "schemaVersion": 2,
                "id": theme["id"],
                "mode": theme["mode"],
                "palette": theme["palette"],
                "terminal": theme["terminal"],
            },
            indent=2,
        )
    )
    return root, xdg


def _run_qs(root: Path, xdg: Path, tmp_path: Path, shell_qml: str, extra_path: Path | None = None) -> str:
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")
    path_env = f"{extra_path}:{os.environ['PATH']}" if extra_path else os.environ["PATH"]
    env = {
        "PATH": path_env,
        "SHELL": "/bin/sh",
        "USER": "operator",
        "LOGNAME": "operator",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=60,
        env=env,
        cwd=tmp_path,
    )
    out = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert "Binding loop detected" not in out, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    return out


@requires_qs
def test_qs_five_workspace_faces_and_sidebar_hover_zones(tmp_path: Path):
    root, xdg = _prep_shell(tmp_path)
    harness = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.bar.components.workspaces as WsMod
import qs.modules.drawers as Drawers

ShellRoot {
    id: shell
    property var report: ({})

    PersistentProperties {
        id: vis
        property bool bar: false
        property bool osd: false
        property bool session: false
        property bool launcher: false
        property bool dashboard: false
        property bool utilities: false
        property bool sidebar: false
        property bool layoutPicker: false
        reloadableId: "wave10cProbeVis"
    }

    Window {
        id: win
        width: 1920
        height: 1080
        visible: true

        Item {
            id: barMock
            anchors.fill: parent
            readonly property var specs: []
            readonly property int marginLeft: 0
            readonly property int marginRight: 0
            readonly property int marginTop: 0
            readonly property int marginBottom: 0
            readonly property var visualRects: []
            property bool isHovered: false
            readonly property bool shouldBeVisible: false
            readonly property Item primary: null
            function containsVisualPoint(x, y) { return false; }
            function checkPopout(x, y) {}
            function closeTray() {}
            function handleWheel(x, y, d) {}
            function barAt(x, y) { return null; }
            function openOn(edge) { return false; }
            function filletOn(edge) { return 0; }
            function filletRule(edge) { return 0; }
        }

        WsMod.Workspaces {
            id: wsH
            screen: Quickshell.screens[0]
            vertical: false
            edge: "bottom"
        }

        WsMod.Workspaces {
            id: wsV
            screen: Quickshell.screens[0]
            vertical: true
            edge: "left"
        }

        Drawers.Panels {
            id: panels
            screen: Quickshell.screens[0]
            visibilities: vis
            bar: barMock
        }

        Drawers.Interactions {
            id: interactions
            screen: Quickshell.screens[0]
            popouts: panels.popouts
            visibilities: vis
            panels: panels
            bar: barMock
        }
    }

    property int idx: 0
    readonly property var faces: ["plate", "morph", "trace", "cockpit", "minimal"]
    property var faceSizes: ({})

    Timer {
        interval: 80
        repeat: true
        running: true
        onTriggered: {
            if (shell.idx < shell.faces.length) {
                const f = shell.faces[shell.idx];
                Config.bar.workspaces.face = f;
                shell.faceSizes[f] = {
                    hw: wsH.implicitWidth,
                    hh: wsH.implicitHeight,
                    vw: wsV.implicitWidth,
                    vh: wsV.implicitHeight
                };
                shell.idx++;
            } else {
                stop();
                Config.sidebar.enabled = true;
                Config.sidebar.showOnHover = true;
                // Verify safe-zone exclusions on 1920x1080
                const topRightSafe = interactions.inSidebarRevealStrip(1918, 40);
                const validRightEdge = interactions.inSidebarRevealStrip(1918, 220);
                const osdMidSafe = interactions.inSidebarRevealStrip(1918, panels.y + panels.osd.y);
                const utilBotSafe = interactions.inSidebarRevealStrip(1918, 1070);
                shell.report = {
                    faceSizes: shell.faceSizes,
                    topRightSafe: topRightSafe,
                    validRightEdge: validRightEdge,
                    osdMidSafe: osdMidSafe,
                    utilBotSafe: utilBotSafe
                };
                console.log("WAVE10C_PROBE " + JSON.stringify(shell.report));
                Qt.quit();
            }
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    lines = [ln for ln in out.splitlines() if "WAVE10C_PROBE " in ln]
    assert lines, out[-2000:]
    data = json.loads(lines[-1].split("WAVE10C_PROBE ", 1)[1])
    for f in ("plate", "morph", "trace", "cockpit", "minimal"):
        sz = data["faceSizes"][f]
        assert sz["hw"] > 0 and sz["hh"] > 0 and sz["vw"] > 0 and sz["vh"] > 0, (f, sz)
    assert data["topRightSafe"] is False
    assert data["validRightEdge"] is True
    assert data["osdMidSafe"] is False
    assert data["utilBotSafe"] is False


@requires_qs
def test_qs_theme_pipeline_ipc_delegates_catalogue_theme_without_recursion(tmp_path: Path):
    root, xdg = _prep_shell(tmp_path, theme_id="hornero-signal-night")
    mock_bin = tmp_path / "mock_bin"
    mock_bin.mkdir()
    call_log = tmp_path / "horneroctl_calls.log"
    day_palette = built_in_themes()["hornero-signal-day"]["palette"]
    alabaster_scheme = {
        "schemaVersion": 2,
        "id": "hornero-signal-alabaster",
        "name": "Hornero Signal Alabaster",
        "mode": "light",
        "palette": day_palette,
        "terminal": built_in_themes()["hornero-signal-day"]["terminal"],
    }
    catalogue_json = json.dumps([
        {
            "id": "hornero-signal-alabaster",
            "name": "Hornero Signal Alabaster",
            "mode": "light",
            "colorOnly": True,
            "swatch": {"panel": day_palette["panel"], "signal": day_palette["signal"]},
        },
        {
            "id": "alabaster-prewritten",
            "name": "Prewritten Alabaster",
            "mode": "light",
            "colorOnly": True,
            "swatch": {"panel": day_palette["panel"], "signal": day_palette["signal"]},
        },
    ])
    mock_cli = mock_bin / "horneroctl"
    mock_cli.write_text(
        f"""#!/usr/bin/env python3
import json, pathlib, sys
args = sys.argv[1:]
with open({json.dumps(str(call_log))}, "a") as f:
    f.write(" ".join(args) + "\\n")
if args[:4] == ["appearance", "theme", "list", "--full"]:
    print({json.dumps(catalogue_json)})
    sys.exit(0)
if args[:4] == ["appearance", "theme", "apply", "hornero-signal-alabaster"]:
    p = pathlib.Path({json.dumps(str(xdg / "state/hornero/signal/scheme.json"))})
    p.write_text({json.dumps(json.dumps(alabaster_scheme))})
    sys.exit(0)
sys.exit(0)
""",
        encoding="utf-8",
    )
    mock_cli.chmod(0o755)

    harness = """import QtQuick
import Quickshell
import qs.services

ShellRoot {
    id: shell
    property int phase: 0

    Connections {
        target: ThemePipeline
        function onApplyFinished(ok: bool): void {
            if (shell.phase === 1) {
                shell.phase = 2;
                finishCheck.restart();
            }
        }
    }

    Timer {
        id: startTimer
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            if (!ThemeCatalogue.loaded) {
                startTimer.restart();
                return;
            }
            shell.phase = 1;
            ThemePipeline.applyThemeFromIpc("hornero-signal-alabaster", "");
        }
    }

    Timer {
        id: finishCheck
        interval: 150
        running: false
        repeat: false
        onTriggered: {
            console.log("THEME_IPC_PROBE " + JSON.stringify({
                themeId: Signal.themeId,
                light: Signal.light,
                themeMode: Signal.themeMode,
                delegated: ThemePipeline._cliDelegatedId,
                busy: ThemePipeline.busy
            }));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness, extra_path=mock_bin)
    lines = [ln for ln in out.splitlines() if "THEME_IPC_PROBE " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("THEME_IPC_PROBE ", 1)[1])
    assert res["themeId"] == "hornero-signal-alabaster", res
    assert res["light"] is True, res
    assert res["themeMode"] == "light", res
    assert res["delegated"] == "", res
    assert res["busy"] is False, res

    calls = call_log.read_text(encoding="utf-8").splitlines()
    apply_calls = [c for c in calls if "appearance theme apply hornero-signal-alabaster" in c]
    assert len(apply_calls) == 1, f"expected 1 horneroctl apply call (no recursion), got: {calls}"
