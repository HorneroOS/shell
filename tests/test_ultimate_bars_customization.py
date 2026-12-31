"""Wave 1: World-Class Multi-Bar & Top-Bar Customization tests.

Covers:
1. Pure JS helpers (barorder.js & bargeometry.js): multi-bar CRUD, downward
   intra-group moveTo fix, removeEntry, repeatable spacer/divider, target-zone
   addEntry, setEntryOption, widened bounds, and all per-bar geometry/autoHide
   fields.
2. Config schema, serializer, and factory defaults sync for all new BarConfig
   properties.
3. Component & UI contracts across Bar.qml, BarWrapper.qml, BarSet.qml,
   BarContextMenu.qml, BarEntryOptionsSheet.qml, TaskbarPane.qml,
   BarOrderEditor.qml, BarGeometryEditor.qml, ScreenPlacementMap.qml,
   Drawers.qml, Interactions.qml, Density.qml, Compositor.qml, and bar
   components (Clock, ActiveWindow, Tray, TrayItem, WeatherChip, Media,
   Workspaces).
4. Offscreen Qt6/Quickshell load & interaction probe verifying zero QML errors
   or binding loops.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
FACTORY = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
ORDER_JS = ROOT / "modules" / "controlcenter" / "taskbar" / "barorder.js"
GEO_JS = ROOT / "modules" / "controlcenter" / "taskbar" / "bargeometry.js"
NODE = shutil.which("node")
QS = shutil.which("qs")


def _run_js(js_path: Path, expr: str):
    assert NODE, "node is required to execute JS helpers"
    src = js_path.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [NODE, "-e", src + f"\nconsole.log(JSON.stringify((() => {{ {expr} }})()));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# ── 1. barorder.js pure logic ────────────────────────────────────────────────


def test_barorder_moveTo_downward_and_upward_intra_group():
    bars = [{
        "edge": "top",
        "groups": {
            "start": [
                {"id": "logo", "enabled": True},
                {"id": "workspaces", "enabled": True},
                {"id": "activeWindow", "enabled": True},
                {"id": "media", "enabled": True},
            ],
            "center": [],
            "end": [],
        },
    }]
    b = json.dumps(bars)
    out = _run_js(ORDER_JS, f"""
        const b = {b};
        // Dragging index 0 down to insert before index 2 -> [workspaces, logo, activeWindow, media]
        const down2 = moveTo(b, 0, 'start', 0, 'start', 2)[0].groups.start.map(e => e.id);
        // Dragging index 0 down to end (index 4) -> [workspaces, activeWindow, media, logo]
        const downEnd = moveTo(b, 0, 'start', 0, 'start', 4)[0].groups.start.map(e => e.id);
        // Dragging index 3 up to index 1 -> [logo, media, workspaces, activeWindow]
        const up1 = moveTo(b, 0, 'start', 3, 'start', 1)[0].groups.start.map(e => e.id);
        // Cross-group move unaffected by intra-group adjustment
        const cross = moveTo(b, 0, 'start', 0, 'center', 0);
        return {{
            down2,
            downEnd,
            up1,
            crossStart: cross[0].groups.start.map(e => e.id),
            crossCenter: cross[0].groups.center.map(e => e.id),
        }};
    """)
    assert out["down2"] == ["workspaces", "logo", "activeWindow", "media"]
    assert out["downEnd"] == ["workspaces", "activeWindow", "media", "logo"]
    assert out["up1"] == ["logo", "media", "workspaces", "activeWindow"]
    assert out["crossStart"] == ["workspaces", "activeWindow", "media"]
    assert out["crossCenter"] == ["logo"]


def test_barorder_multi_bar_crud_enforces_unique_edges_and_min_one_bar():
    bars = [{
        "edge": "left",
        "groups": {"start": [{"id": "logo", "enabled": True}], "center": [], "end": []},
    }]
    b = json.dumps(bars)
    out = _run_js(ORDER_JS, f"""
        let cur = {b};
        // Cannot remove the only bar
        const blockedRemove = removeBar(cur, 0);
        // Add top, bottom, right (up to 4 unique edges)
        cur = addBar(cur, 'top');
        const dupTop = addBar(cur, 'top');
        cur = addBar(cur, 'bottom');
        cur = addBar(cur, 'right');
        const over4 = addBar(cur, 'left');
        const edgesAt4 = cur.map(x => x.edge);
        const freeAt4 = availableEdges(cur);
        const topHasGroups = cur[1].groups.start.length > 0 && cur[1].groups.center.length > 0;
        const afterRemoveTop = removeBar(cur, 1);
        return {{
            blockedLen: blockedRemove.length,
            dupLen: dupTop.length,
            over4Len: over4.length,
            edgesAt4,
            freeAt4,
            topHasGroups,
            afterRemoveEdges: afterRemoveTop.map(x => x.edge),
        }};
    """)
    assert out["blockedLen"] == 1
    assert out["dupLen"] == 2
    assert out["over4Len"] == 4
    assert out["edgesAt4"] == ["left", "top", "bottom", "right"]
    assert out["freeAt4"] == []
    assert out["topHasGroups"] is True
    assert out["afterRemoveEdges"] == ["left", "bottom", "right"]


def test_barorder_remove_entry_spacers_dividers_and_entry_options():
    bars = [{
        "edge": "top",
        "groups": {
            "start": [{"id": "logo", "enabled": True}],
            "center": [{"id": "clock", "enabled": True}],
            "end": [{"id": "power", "enabled": True}],
        },
    }]
    b = json.dumps(bars)
    out = _run_js(ORDER_JS, f"""
        let cur = {b};
        // Support both (bars, barIndex, group, id) and (bars, barIndex, id, group)
        cur = addEntry(cur, 0, 'start', 'spacer');
        cur = addEntry(cur, 0, 'spacer', 'start');
        cur = addEntry(cur, 0, 'center', 'divider');
        cur = addEntry(cur, 0, 'divider', 'end');
        const missingAfter = missingIds(cur, 0);
        // Set and clear options
        cur = setEntryOption(cur, 0, 'center', 0, 'showSeconds', true);
        cur = setEntryOption(cur, 0, 'start', 1, 'size', 24);
        const clockOpts = cur[0].groups.center[0].options;
        const spacerOpts = cur[0].groups.start[1].options;
        const cleared = setEntryOption(cur, 0, 'center', 0, 'showSeconds', null)[0].groups.center[0].options;
        // Remove an entry cleanly
        const removed = removeEntry(cur, 0, 'start', 1);
        return {{
            startIds: cur[0].groups.start.map(e => e.id),
            centerIds: cur[0].groups.center.map(e => e.id),
            endIds: cur[0].groups.end.map(e => e.id),
            spacerStillAddable: missingAfter.includes('spacer'),
            dividerStillAddable: missingAfter.includes('divider'),
            clockOpts,
            spacerOpts,
            cleared,
            removedStartIds: removed[0].groups.start.map(e => e.id),
        }};
    """)
    assert out["startIds"] == ["logo", "spacer", "spacer"]
    assert out["centerIds"] == ["clock", "divider"]
    assert out["endIds"] == ["power", "divider"]
    assert out["spacerStillAddable"] is True
    assert out["dividerStillAddable"] is True
    assert out["clockOpts"] == {"showSeconds": True}
    assert out["spacerOpts"] == {"size": 24}
    assert out["cleared"] == {}
    assert out["removedStartIds"] == ["logo", "spacer"]


# ── 2. bargeometry.js pure logic ─────────────────────────────────────────────


def test_bargeometry_widened_bounds_and_per_bar_fields():
    bars = [{
        "edge": "top",
        "style": "attached",
        "reserve": True,
        "margin": 6,
        "thickness": 36,
        "radius": -1,
        "density": "values",
        "backdrop": "solid",
        "groups": {"start": [], "center": [], "end": []},
    }]
    b = json.dumps(bars)
    out = _run_js(GEO_JS, f"""
        let cur = {b};
        cur = setBarField(cur, 0, 'thickness', 128);
        cur = setBarField(cur, 0, 'margin', 48);
        cur = setBarField(cur, 0, 'radius', 32);
        cur = setBarField(cur, 0, 'backdrop', 'clear');
        cur = setBarField(cur, 0, 'reserve', false);
        cur = setBarField(cur, 0, 'autoHide', 'dodge-active');
        cur = setBarField(cur, 0, 'opacity', 0.65);
        cur = setBarField(cur, 0, 'borderWidth', 3);
        cur = setBarField(cur, 0, 'showSeparators', false);
        cur = setBarField(cur, 0, 'paddingH', 20);
        cur = setBarField(cur, 0, 'paddingV', 10);
        const badAutoHide = setBarField(cur, 0, 'autoHide', 'bogus')[0].autoHide;
        const badBackdrop = setBarField(cur, 0, 'backdrop', 'glass')[0].backdrop;
        const inheritOpacity = setBarField(cur, 0, 'opacity', -0.2)[0].opacity;
        const clampedBorder = setBarField(cur, 0, 'borderWidth', 9)[0].borderWidth;
        const clampedPadH = setBarField(cur, 0, 'paddingH', 99)[0].paddingH;
        const clampedPadV = setBarField(cur, 0, 'paddingV', 99)[0].paddingV;
        const reset = resetBar(cur, 0, null)[0];
        const timings = [
            clamp('revealDelayMs', 999),
            clamp('hideDelayMs', 2000),
            clamp('revealEdgePx', 1),
            clamp('revealEdgePx', 50),
        ];
        return {{
            bar: cur[0],
            badAutoHide,
            badBackdrop,
            inheritOpacity,
            clampedBorder,
            clampedPadH,
            clampedPadV,
            reset,
            timings,
        }};
    """)
    bar = out["bar"]
    assert (bar["thickness"], bar["margin"], bar["radius"]) == (128, 48, 32)
    assert bar["backdrop"] == "clear"
    assert bar["reserve"] is False
    assert bar["autoHide"] == "dodge-active"
    assert bar["opacity"] == 0.65
    assert bar["borderWidth"] == 3
    assert bar["showSeparators"] is False
    assert (bar["paddingH"], bar["paddingV"]) == (20, 10)
    assert out["badAutoHide"] == "dodge-active"
    assert out["badBackdrop"] == "clear"
    assert out["inheritOpacity"] == -1
    assert out["clampedBorder"] == 4
    assert out["clampedPadH"] == 32
    assert out["clampedPadV"] == 24
    assert out["reset"]["autoHide"] == "inherit"
    assert out["reset"]["opacity"] == -1
    assert out["reset"]["borderWidth"] == -1
    assert out["reset"]["showSeparators"] is True
    assert out["reset"]["paddingH"] == -1 and out["reset"]["paddingV"] == -1
    assert out["timings"] == [600, 1200, 2, 24]


# ── 3. Config schema, serializer & factory defaults ──────────────────────────


def test_new_bar_config_properties_and_serialization():
    bar_cfg = (ROOT / "config" / "BarConfig.qml").read_text(encoding="utf-8")
    cfg_qml = (ROOT / "config" / "Config.qml").read_text(encoding="utf-8")

    # BarConfig.qml normalizes new per-bar properties and preserves spacer/divider
    assert 'entry.id === "spacer"' not in bar_cfg
    for field in ("autoHide:", "opacity:", "borderWidth:", "showSeparators:", "paddingH:", "paddingV:"):
        assert field in bar_cfg, field

    # New global bar schema keys + factory defaults + serializer
    checks = [
        ("bar.revealDelayMs", FACTORY["bar"]["revealDelayMs"], 0, "revealDelayMs: bar.revealDelayMs"),
        ("bar.hideDelayMs", FACTORY["bar"]["hideDelayMs"], 180, "hideDelayMs: bar.hideDelayMs"),
        ("bar.revealEdgePx", FACTORY["bar"]["revealEdgePx"], 6, "revealEdgePx: bar.revealEdgePx"),
        ("bar.activeWindow.compact", FACTORY["bar"]["activeWindow"]["compact"], False, "compact: bar.activeWindow.compact"),
        ("bar.activeWindow.maxWidth", FACTORY["bar"]["activeWindow"]["maxWidth"], 0, "maxWidth: bar.activeWindow.maxWidth"),
        ("bar.activeWindow.showIcon", FACTORY["bar"]["activeWindow"]["showIcon"], True, "showIcon: bar.activeWindow.showIcon"),
        ("bar.tray.iconSize", FACTORY["bar"]["tray"]["iconSize"], 0, "iconSize: bar.tray.iconSize"),
        ("bar.clock.showSeconds", FACTORY["bar"]["clock"]["showSeconds"], False, "showSeconds: bar.clock.showSeconds"),
        ("bar.clock.dateFormat", FACTORY["bar"]["clock"]["dateFormat"], "ddd d MMM", "dateFormat: bar.clock.dateFormat"),
        ("bar.workspaces.activeOnly", FACTORY["bar"]["workspaces"]["activeOnly"], False, "activeOnly: bar.workspaces.activeOnly"),
    ]
    for name, actual, expected, ser_needle in checks:
        assert actual == expected, f"{name}: got {actual!r}, expected {expected!r}"
        assert ser_needle in cfg_qml, f"Config.qml missing {ser_needle}"


# ── 4. Structural QML contracts ──────────────────────────────────────────────


def test_bar_components_and_runtime_contracts():
    bar = (ROOT / "modules" / "bar" / "Bar.qml").read_text(encoding="utf-8")
    wrapper = (ROOT / "modules" / "bar" / "BarWrapper.qml").read_text(encoding="utf-8")
    barset = (ROOT / "modules" / "bar" / "BarSet.qml").read_text(encoding="utf-8")
    drawers = (ROOT / "modules" / "drawers" / "Drawers.qml").read_text(encoding="utf-8")
    inter = (ROOT / "modules" / "drawers" / "Interactions.qml").read_text(encoding="utf-8")
    density = (ROOT / "services" / "Density.qml").read_text(encoding="utf-8")
    comp = (ROOT / "services" / "Compositor.qml").read_text(encoding="utf-8")

    # Spacers, dividers, per-bar styling & right-click menu signal
    assert 'roleValue: "spacer"' in bar
    assert 'roleValue: "divider"' in bar
    assert "contextMenuRequested(" in bar
    assert "spec.showSeparators !== false" in bar
    assert "spec.opacity" in bar and "spec.borderWidth" in bar
    assert "spec.paddingH" in bar and "spec.paddingV" in bar

    # Per-bar autoHide / dodge / reveal & hide timers
    assert "autoHideMode" in wrapper
    assert "Compositor.shouldDodgeBar(" in wrapper
    assert "Config.bar.revealDelayMs" in wrapper
    assert "Config.bar.hideDelayMs" in wrapper
    assert "function shouldDodgeBar(" in comp

    # Transparency fix for attached framed bars + BarContextMenu in Drawers
    assert "usesOwnSurface" in wrapper and "usesOwnSurface" in barset
    assert "BarContextMenu {" in drawers
    assert "Config.bar.revealEdgePx" in drawers and "Config.bar.revealEdgePx" in inter
    assert "bar.hoveredEdge = \"\"" in inter

    # Per-screen density
    assert "function factorFor(screen: var): real" in density
    assert "Density.thicknessFor(spec.thickness, root.screen)" in bar
    assert "Density.thicknessFor(spec.thickness, root.screen)" in wrapper

    # Module option wiring
    clock = (ROOT / "modules/bar/components/Clock.qml").read_text(encoding="utf-8")
    assert "showSeconds" in clock and "dateFormat" in clock and "Time.secondStr" in clock
    aw = (ROOT / "modules/bar/components/ActiveWindow.qml").read_text(encoding="utf-8")
    assert "maxWidthCap" in aw and "showIcon" in aw and "compactTitle" in aw
    tray = (ROOT / "modules/bar/components/Tray.qml").read_text(encoding="utf-8")
    assert "Config.bar.tray.hiddenIcons" in tray and "visibleTrayModel" in tray
    tray_item = (ROOT / "modules/bar/components/TrayItem.qml").read_text(encoding="utf-8")
    assert "Config.bar.tray.iconSize" in tray_item
    weather = (ROOT / "modules/bar/components/WeatherChip.qml").read_text(encoding="utf-8")
    assert "options?.compact === true" in weather
    media = (ROOT / "modules/bar/components/Media.qml").read_text(encoding="utf-8")
    assert "options?.compact === true" in media
    ws = (ROOT / "modules/bar/components/workspaces/Workspaces.qml").read_text(encoding="utf-8")
    assert "Config.bar.workspaces.activeOnly" in ws


def test_control_center_and_context_menu_contracts():
    ctx = (ROOT / "modules/bar/BarContextMenu.qml").read_text(encoding="utf-8")
    sheet = (ROOT / "modules/controlcenter/taskbar/BarEntryOptionsSheet.qml").read_text(encoding="utf-8")
    pane = (ROOT / "modules/controlcenter/taskbar/TaskbarPane.qml").read_text(encoding="utf-8")
    order = (ROOT / "modules/controlcenter/taskbar/BarOrderEditor.qml").read_text(encoding="utf-8")
    geom = (ROOT / "modules/controlcenter/taskbar/BarGeometryEditor.qml").read_text(encoding="utf-8")
    smap = (ROOT / "modules/controlcenter/layout/ScreenPlacementMap.qml").read_text(encoding="utf-8")

    for needle in ("Customize this bar…", "Hide %1", "Add module…", "Bar style", "Switch layout…", "ShellActions.openControlCenter"):
        assert needle in ctx, needle

    for mod_id in ("clock", "workspaces", "activeWindow", "audioSlider", "brightnessSlider",
                   "media", "resources", "weather", "modeIndicator", "pinnedApps", "quickActions", "spacer"):
        assert f'"{mod_id}"' in sheet, mod_id

    for needle in ("activeScope", "activeBarIndex", "addBarForActiveScope", "removeActiveBar",
                   "applyRequestedSection", "Config.bar.mark", "Config.bar.clock.showDate",
                   "Config.bar.clock.showSeconds", "Config.bar.clock.dateFormat", "Config.bar.clock.background",
                   "Config.bar.activeWindow.compact", "Config.bar.activeWindow.inverted",
                   "Config.bar.activeWindow.showIcon", "Config.bar.activeWindow.maxWidth",
                   "Config.bar.workspaces.activeOnly", "Config.bar.workspaces.label",
                   "Config.bar.workspaces.occupiedLabel", "Config.bar.workspaces.activeLabel",
                   "Config.bar.workspaces.capitalisation", "Config.bar.tray.iconSize", "Config.bar.tray.hiddenIcons"):
        assert needle in pane, needle

    assert "BarEntryOptionsSheet {" in order
    assert "removeEntry(" in order and "addTargetGroup" in order
    assert "LayoutPreview {" in geom
    assert "autoHide" in geom and "backdrop" in geom and "reserve" in geom
    assert "revealDelayMs" in geom and "hideDelayMs" in geom and "revealEdgePx" in geom
    assert "occupiedEdges" in geom
    assert "openBarSettings(" in smap and 'openBarSettings("top")' in smap and 'openBarSettings("right")' in smap


# ── 5. Offscreen Quickshell load & runtime interaction probe ─────────────────


def _strip_panel_windows(root: Path) -> None:
    for rel in ("services/Notifs.qml", "services/IdleInhibitor.qml", "services/Experience.qml"):
        p = root / rel
        if not p.exists():
            continue
        t = p.read_text(encoding="utf-8")
        t = re.sub(r"window: PanelWindow \{.*?\n        \}\n", "window: null\n", t, flags=re.S)
        t = t.replace("PanelWindow {", "Item {")
        t = re.sub(r'\n\s*color: "transparent"\n', "\n", t)
        t = re.sub(r"\n\s*mask: Region \{\}\n", "\n", t)
        p.write_text(t, encoding="utf-8")


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_offscreen_quickshell_ultimate_bars_load_and_interact(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    plugin_candidates = [
        os.environ.get("HORNERO_PLUGIN_QML", ""),
        str(ROOT / "build" / "qml"),
        "/usr/lib/qt6/qml",
    ]
    plugin_dir = next((p for p in plugin_candidates if p and Path(p.split(":")[0], "Hornero").is_dir()), "")
    if not plugin_dir:
        pytest.skip("NOT RUN: compiled Hornero plugin (build/qml or HORNERO_PLUGIN_QML) required")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services as Services
import qs.modules.bar as BarMod
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.taskbar as TaskbarCC

ShellRoot {
    Window {
        id: win
        width: 1280
        height: 900
        visible: true

        Item {
            id: host
            anchors.fill: parent

            property PersistentProperties vis: PersistentProperties {
                property bool bar: false
                property bool layoutPicker: false
                property bool session: false
            }

            TaskbarCC.TaskbarPane {
                id: taskbarPane
                width: 900
                height: 760
                session: CC.Session {
                    root: host
                    active: "taskbar"
                }
            }

            TaskbarCC.BarOrderEditor {
                id: standaloneOrder
                width: 720
            }

            TaskbarCC.BarGeometryEditor {
                id: standaloneGeo
                width: 720
            }

            TaskbarCC.BarEntryOptionsSheet {
                id: sheet
                width: 520
                open: true
                entryId: "clock"
                entryLabel: "Clock"
                options: ({ showSeconds: true, dateFormat: "d MMM" })
            }

            BarMod.BarContextMenu {
                id: ctxMenu
                screen: Quickshell.screens[0] ?? null
                visibilities: host.vis
                hostWidth: win.width
                hostHeight: win.height
            }
        }
    }

    Timer {
        interval: 450
        running: true
        onTriggered: {
            // 1. Add a top bar via TaskbarPane and verify shared scope/index
            const beforeCount = Config.bar.bars.length;
            taskbarPane.addBarForActiveScope("top");
            const afterAddCount = Config.bar.bars.length;

            // 2. Deep-link to top bar
            taskbarPane.applyRequestedSection("bar::top");
            const deepLinkedEdge = taskbarPane.activeScopeBars[taskbarPane.safeBarIndex]?.edge ?? "";

            // 3. Add spacer & divider and configure options
            standaloneOrder.barIndex = taskbarPane.safeBarIndex;
            standaloneOrder.addTargetGroup = "center";
            standaloneOrder.add("spacer");
            standaloneOrder.add("divider");

            // 4. Edit new geometry fields
            standaloneGeo.barIndex = taskbarPane.safeBarIndex;
            standaloneGeo.setField("autoHide", "dodge-active");
            standaloneGeo.setField("backdrop", "clear");
            standaloneGeo.setField("opacity", 0.75);
            standaloneGeo.setField("borderWidth", 2);
            standaloneGeo.setField("showSeparators", false);
            standaloneGeo.setField("paddingH", 16);
            standaloneGeo.setField("paddingV", 8);

            // 5. Open and interact with BarContextMenu
            ctxMenu.showForBar("top", 120, 40, { group: "center", index: 0, id: "clock" });
            const ctxOpen = ctxMenu.open;
            const ctxMainCount = ctxMenu.mainItems.length;
            ctxMenu.activateMain("add");
            const ctxSubmenu = ctxMenu.activeSubmenu;
            ctxMenu.close();

            // 6. Test Density.factorFor
            const df = Services.Density.factorFor({ height: 1440 });
            const norm = Config.bar.normalizeBar(Config.bar.bars[taskbarPane.safeBarIndex]);

            console.log("WAVE1_BARS_PROBE", JSON.stringify({
                beforeCount: beforeCount,
                afterAddCount: afterAddCount,
                deepLinkedEdge: deepLinkedEdge,
                centerIds: norm.groups.center.map(e => e.id),
                autoHide: norm.autoHide,
                backdrop: norm.backdrop,
                opacity: norm.opacity,
                borderWidth: norm.borderWidth,
                showSeparators: norm.showSeparators,
                paddingH: norm.paddingH,
                paddingV: norm.paddingV,
                ctxOpen: ctxOpen,
                ctxMainCount: ctxMainCount,
                ctxSubmenu: ctxSubmenu,
                sheetH: Math.round(sheet.implicitHeight),
                densityFactor1440: Math.round(df * 1000) / 1000,
                paneLoaded: taskbarPane.width > 0
            }));
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(
        (ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"),
        encoding="utf-8",
    )

    env = {
        "PATH": os.environ["PATH"],
        "SHELL": os.environ.get("SHELL", "/bin/sh"),
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), plugin_dir])),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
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
    shutil.rmtree(root, ignore_errors=True)

    bad_lines = [
        ln for ln in log.splitlines()
        if "@services/Time.qml" not in ln and any(err in ln for err in (
            "Binding loop detected",
            "ReferenceError:",
            "TypeError:",
            "is not a type",
            "Cannot assign",
            "Unable to assign",
        ))
    ]
    assert not bad_lines, "QML errors / binding loops detected:\n" + "\n".join(bad_lines)

    lines = [ln for ln in log.splitlines() if "WAVE1_BARS_PROBE " in ln]
    assert lines, f"probe never reported WAVE1_BARS_PROBE:\n{log[-3000:]}"
    probe = json.loads(lines[-1].split("WAVE1_BARS_PROBE ", 1)[1])

    assert probe["beforeCount"] == 1
    assert probe["afterAddCount"] == 2
    assert probe["deepLinkedEdge"] == "top"
    assert "spacer" in probe["centerIds"] and "divider" in probe["centerIds"]
    assert probe["autoHide"] == "dodge-active"
    assert probe["backdrop"] == "clear"
    assert probe["opacity"] == 0.75
    assert probe["borderWidth"] == 2
    assert probe["showSeparators"] is False
    assert probe["paddingH"] == 16 and probe["paddingV"] == 8
    assert probe["ctxOpen"] is True
    assert probe["ctxMainCount"] == 5
    assert probe["ctxSubmenu"] == "add"
    assert probe["sheetH"] > 0
    assert probe["densityFactor1440"] > 1.0
    assert probe["paneLoaded"] is True
