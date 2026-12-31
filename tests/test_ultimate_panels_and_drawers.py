"""Wave 2: Ultimate Customization for Every Panel, Drawer & Popout.

Covers:
- P0 live visual & dead-control fixes (Backgrounds.qml alignment tracking for
  OSD, Launcher, Dashboard & Session; Session button sizing wired into width
  and row height; Dashboard live sizing, alignment, columns & QuickToggles).
- Dedicated Utilities / Quick Settings Control Center pane + utilitiescustomize.js
  tab/toggle/card helpers + flickable viewport clamp + toastCorner placement.
- Full customization for Session, Launcher, Sidebar, Notifications, OSD &
  Bar Popouts + unified per-surface transparency keys + expanded 7-panel
  ScreenPlacementMap.
- Offscreen Quickshell live load & binding probe across UtilitiesPane,
  DashboardPane, SessionPane, OsdPane, NotificationsPane & ScreenPlacementMap.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
FACTORY = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
RANGES = json.loads((ROOT / "config" / "ranges.json").read_text(encoding="utf-8"))["ranges"]
QS = shutil.which("qs")
NODE = shutil.which("node")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(js_path: Path, expr: str):
    assert NODE, "node is required to execute pure JS helper modules"
    src = js_path.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [NODE, "-e", src + f"\nconsole.log(JSON.stringify({expr}));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# ── 1. P0 Visual Alignment Fixes (Backgrounds.qml & Panels.qml) ───────────────


def test_backgrounds_tracks_wrapper_position_for_osd_launcher_dashboard_session():
    bg = _read("modules/drawers/Backgrounds.qml")
    assert "(root.height - wrapper.height) / 2 - rounding" not in bg
    assert "(root.width - wrapper.width) / 2 - rounding" not in bg
    # OSD & Session track wrapper.y - rounding; Launcher & Dashboard track wrapper.x - rounding
    assert bg.count("startY: wrapper.y - rounding") >= 2
    assert bg.count("startX: wrapper.x - rounding") >= 2
    # Edge/align mirroring wired into Background shapes
    assert 'edge: Config.osd.edge === "left" ? "left" : "right"' in bg
    assert 'edge: ["top", "center"].includes(Config.launcher.edge)' in bg
    assert 'align: Config.utilities.align === "left" ? "left" : "right"' in bg
    assert 'edge: Config.sidebar.edge === "left" ? "left" : "right"' in bg

    for shape_rel in (
        "modules/osd/Background.qml",
        "modules/sidebar/Background.qml",
        "modules/utilities/Background.qml",
        "modules/launcher/Background.qml",
    ):
        src = _read(shape_rel)
        assert "dirX" in src or "dirY" in src, shape_rel


# ── 2. Session Sizing, Action Order/Hide & confirmDestructiveOnly ─────────────


def test_session_sizing_actions_and_confirm_destructive_only():
    assert FACTORY["session"]["align"] == "center"
    assert FACTORY["session"]["confirmDestructiveOnly"] is False
    assert FACTORY["session"]["actionsOrder"] == [
        "lock", "suspend", "logout", "shutdown", "hibernate", "reboot"
    ]
    assert FACTORY["session"]["hiddenActions"] == []

    content = _read("modules/session/Content.qml")
    assert "Config.session.sizes.button" in content
    assert "buttonSize * 3.5" in content
    assert "buttonSize * 0.55" in content
    assert "Config.session.actionsOrder" in content
    assert "Config.session.hiddenActions" in content
    assert "Config.session.confirmDestructiveOnly" in content
    assert "filtered.length > 0 ? filtered : [orderedActions[0]" in content

    pane = _read("modules/controlcenter/session/SessionPane.qml")
    assert "Config.session.confirmDestructiveOnly" in pane
    assert 'key: "align"' in pane
    assert "Config.session.actionsOrder" in pane
    assert "Config.session.hiddenActions" in pane


# ── 3. Dashboard Sizing, Alignment, Columns, QuickToggles & Full Pane ─────────


def test_dashboard_sizing_alignment_columns_quick_toggles_and_pane():
    dash_fac = FACTORY["dashboard"]
    assert dash_fac["align"] == "center"
    assert dash_fac["scale"] == 1.0
    assert dash_fac["paneWidth"] == 968
    assert dash_fac["columns"] == 3
    assert dash_fac["quickTogglesOrder"] == ["night", "game", "record"]
    assert dash_fac["hiddenQuickToggles"] == []

    panels = _read("modules/drawers/Panels.qml")
    assert "Config.dashboard.align" in panels

    interactions = _read("modules/drawers/Interactions.qml")
    assert "Config.dashboard.align" in interactions

    for rel in (
        "modules/dashboard/Content.qml",
        "modules/dashboard/Dash.qml",
        "modules/dashboard/dash/CustomTileGrid.qml",
        "modules/dashboard/Media.qml",
        "modules/dashboard/Performance.qml",
        "modules/dashboard/Weather.qml",
        "modules/dashboard/Workspaces.qml",
        "modules/dashboard/Extensions.qml",
    ):
        src = _read(rel)
        assert "paneWidth" in src, rel

    qt = _read("modules/dashboard/dash/QuickToggles.qml")
    assert "Config.dashboard.quickTogglesOrder" in qt
    assert "Config.dashboard.hiddenQuickToggles" in qt

    grid = _read("modules/dashboard/dash/CustomTileGrid.qml")
    assert "Config.dashboard.columns" in grid
    assert "quickActions" in grid

    comp_sec = _read("modules/controlcenter/dashboard/CompositionSection.qml")
    for key in ("align", "scale", "paneWidth", "columns"):
        assert f'key: "{key}"' in comp_sec

    cust_sec = _read("modules/controlcenter/dashboard/CustomizationSection.qml")
    assert "quickActions" in cust_sec
    assert "Plugins.dashboardTabList()" in cust_sec
    assert "Config.dashboard.quickTogglesOrder" in cust_sec
    assert "Config.dashboard.hiddenQuickToggles" in cust_sec

    media_sec = _read("modules/controlcenter/dashboard/MediaDeckSection.qml")
    assert "Config.dashboard.vinylMode" in media_sec
    assert 'key: "mediaUpdateInterval"' in media_sec

    ws_sec = _read("modules/controlcenter/dashboard/WorkspacesSection.qml")
    for prop in (
        "showLivePreview",
        "showSpecialWorkspaces",
        "showWindowBadges",
        "showMonitorBadge",
        "enableWindowActions",
        "maxAppIcons",
        "previewHeight",
    ):
        assert prop in ws_sec, prop


# ── 4. Utilities Pane, utilitiescustomize.js, Flickable Clamp & toastCorner ───


def test_utilities_customize_js_toggles_and_tabs_helpers():
    js = ROOT / "modules" / "utilities" / "utilitiescustomize.js"

    # Toggle ordering & hiding
    assert _run_js(js, "visibleToggles([], [])") == [
        "wifi", "bluetooth", "microphone", "networkSettings", "gaming", "dnd", "vpn"
    ]
    moved_t = _run_js(js, "moveToggle([], 'dnd', -2)")
    assert moved_t.index("dnd") == 3
    hidden_t = _run_js(js, "setToggleHidden([], 'vpn', true)")
    assert "vpn" not in _run_js(js, f"visibleToggles([], {json.dumps(hidden_t)})")

    # Tab ordering & hiding (always keeps at least 1 tab visible)
    assert _run_js(js, "visibleTabs([], [])") == ["controls", "tools", "window"]
    moved_tab = _run_js(js, "moveTab([], 'window', -2)")
    assert moved_tab == ["window", "controls", "tools"]
    # Hiding 2 tabs leaves 1 visible; hiding the last tab is refused
    h1 = _run_js(js, "setTabHidden([], [], 'tools', true)")
    h2 = _run_js(js, f"setTabHidden([], {json.dumps(h1)}, 'window', true)")
    h3 = _run_js(js, f"setTabHidden([], {json.dumps(h2)}, 'controls', true)")
    assert _run_js(js, f"visibleTabs([], {json.dumps(h3)})") == ["controls"]
    # Even if raw config hid all 3 tabs, visibleTabs falls back to 1
    assert _run_js(js, "visibleTabs([], ['controls', 'tools', 'window'])") == ["controls"]


def test_utilities_pane_registration_routing_and_drawer_wiring():
    reg = _read("modules/controlcenter/PaneRegistry.qml")
    assert 'readonly property string id: "utilities"' in reg
    assert '"utilities/UtilitiesPane.qml"' in reg
    assert 'id: "utilities-drawer"' in reg
    assert 'id: "toast-corner"' in reg

    panes = _read("modules/controlcenter/Panes.qml")
    assert 'import "utilities"' in panes

    cust_js = _read("services/customisation.js")
    assert '["utilities", "utilities", ""]' in cust_js

    assert "utilities.sizes.width" in RANGES
    assert RANGES["utilities.sizes.width"]["min"] == 320
    assert RANGES["utilities.sizes.width"]["max"] == 640
    assert "utilities.toggleColumns" in RANGES
    assert RANGES["utilities.toggleColumns"]["min"] == 2
    assert RANGES["utilities.toggleColumns"]["max"] == 6

    util_content = _read("modules/utilities/Content.qml")
    assert "StyledFlickable {" in util_content
    assert "maxBodyHeight" in util_content
    assert "Config.utilities.tabOrder" in util_content
    assert "Config.utilities.hiddenTabs" in util_content

    toggles = _read("modules/utilities/cards/Toggles.qml")
    assert "Config.utilities.toggleOrder" in toggles
    assert "Config.utilities.hiddenToggles" in toggles
    assert "Config.utilities.toggleColumns" in toggles
    assert "Config.utilities.showCaptureStrip" in toggles

    panels = _read("modules/drawers/Panels.qml")
    assert "Config.utilities.align" in panels
    assert "Config.utilities.toastCorner" in panels

    interactions = _read("modules/drawers/Interactions.qml")
    assert "Config.utilities.showOnHover" in interactions


# ── 5. Launcher, Sidebar/Notifs, OSD, Popouts & Unified Transparency ──────────


def test_launcher_sidebar_notifs_osd_and_popouts_contracts():
    # Launcher
    assert FACTORY["launcher"]["edge"] == "bottom"
    assert FACTORY["launcher"]["searchPosition"] == "bottom"
    assert FACTORY["launcher"]["showCategoryBar"] is True
    launcher_content = _read("modules/launcher/Content.qml")
    assert "Config.launcher.searchPosition" in launcher_content
    assert "Config.launcher.showCategoryBar" in launcher_content
    launcher_cc = _read("modules/controlcenter/launcher/Settings.qml")
    assert 'key: "edge"' in launcher_cc
    assert 'key: "searchPosition"' in launcher_cc
    assert "Config.launcher.showCategoryBar" in launcher_cc
    assert "StyledTextField {" in launcher_cc
    # itemWidth & itemHeight promoted above AdvancedDisclosure
    adv_idx = launcher_cc.index("AdvancedDisclosure {")
    assert launcher_cc.index('key: "itemWidth"') < adv_idx
    assert launcher_cc.index('key: "itemHeight"') < adv_idx

    # Sidebar & Notifications
    assert FACTORY["sidebar"]["edge"] == "right"
    assert FACTORY["notifs"]["edge"] == "top"
    dock = _read("modules/sidebar/NotifDock.qml")
    assert "dndBtn" in dock and "Notifs.dnd" in dock
    notifs_cc = _read("modules/controlcenter/notifications/NotificationsPane.qml")
    for needle in (
        "Config.sidebar.enabled",
        "Config.sidebar",
        'key: "hoverIntentMs"',
        'key: "dragThreshold"',
        'key: "edge"',
        "Config.notifs.openExpanded",
        'key: "clearThreshold"',
        'key: "badge"',
    ):
        assert needle in notifs_cc, needle

    # OSD
    assert FACTORY["osd"]["edge"] == "right"
    assert FACTORY["osd"]["enableVolume"] is True
    assert "osd.hideDelay" in RANGES
    assert "osd.sizes.sliderWidth" in RANGES
    assert "osd.sizes.sliderHeight" in RANGES
    osd_wrap = _read("modules/osd/Wrapper.qml")
    osd_content = _read("modules/osd/Content.qml")
    osd_cc = _read("modules/controlcenter/osd/OsdPane.qml")
    assert "Config.osd.enableVolume" in osd_wrap
    assert "Config.osd.enableVolume" in osd_content
    assert "Config.osd.enableVolume" in osd_cc
    assert 'key: "edge"' in osd_cc
    assert osd_cc.count("SizeSlider {") >= 4

    # Popouts scale & network/bluetooth anti-clipping floor alignment
    assert FACTORY["bar"]["sizes"]["popoutScale"] == 1.0
    assert "bar.sizes.popoutScale" in RANGES
    pop_content = _read("modules/bar/popouts/Content.qml")
    assert "Config.bar.sizes.popoutScale" in pop_content
    assert "Math.max(296, Config.bar.sizes.networkWidth)" in _read("modules/bar/popouts/Network.qml")
    assert "Math.max(352, Config.bar.sizes.networkWidth)" in _read("modules/bar/popouts/Bluetooth.qml")

    # Unified transparency keys
    assert 'Signal.surface(Signal.palette.panel, "popouts")' in _read("modules/bar/popouts/Wrapper.qml")
    assert 'Signal.surface(Signal.palette.panel, "toasts")' in _read("modules/utilities/toasts/ToastItem.qml")
    assert 'Signal.surface(Signal.palette.panel, "overlays")' in _read("modules/clipboard/ClipboardWindow.qml")
    assert 'Signal.surface(Signal.palette.panel, "overlays")' in _read("modules/overview/OverviewWindow.qml")
    assert 'Signal.surface(Signal.palette.panel, "overlays")' in _read("modules/keybinds/KeybindsOverlay.qml")
    assert 'Signal.surface(Signal.palette.base, "controlcenter")' in _read("modules/controlcenter/ControlCenter.qml")


def test_screen_placement_map_visualizes_all_7_edge_panels_and_jumps():
    smap = _read("modules/controlcenter/layout/ScreenPlacementMap.qml")
    for panel_id in ("dashboard", "notifications", "osd", "session", "sidebar", "utilities", "launcher"):
        assert f'id: "{panel_id}"' in smap, panel_id
    assert "function openPane(" in smap
    assert 'root.openPane("utilities"' in smap
    assert 'root.openPane("dashboard"' in smap
    assert 'root.openPane("session"' in smap


# ── 6. Offscreen Quickshell Load & Live Interaction Probe ─────────────────────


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
def test_offscreen_quickshell_wave2_panes_and_panels_load_cleanly(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    plugin_candidates = [
        os.environ.get("HORNERO_PLUGIN_QML", ""),
        str(ROOT / "build" / "qml"),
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
import qs.modules.session as SessionMod
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.utilities as UtilitiesCC
import qs.modules.controlcenter.dashboard as DashCC
import qs.modules.controlcenter.session as SessionCC
import qs.modules.controlcenter.osd as OsdCC
import qs.modules.controlcenter.notifications as NotifsCC
import qs.modules.controlcenter.layout as LayoutCC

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
                property bool session: true
                property bool dashboard: false
                property bool utilities: false
                property bool sidebar: false
            }

            CC.Session { id: ccSession }

            SessionMod.Content {
                id: sessionContent
                visibilities: host.vis
            }

            UtilitiesCC.UtilitiesPane {
                id: utilitiesPane
                width: 760
                height: 680
                session: ccSession
            }

            DashCC.DashboardPane {
                id: dashPane
                width: 760
                height: 680
                session: ccSession
            }

            SessionCC.SessionPane {
                id: sessionPane
                width: 760
                height: 680
                session: ccSession
            }

            OsdCC.OsdPane {
                id: osdPane
                width: 760
                height: 680
                session: ccSession
            }

            NotifsCC.NotificationsPane {
                id: notifsPane
                width: 760
                height: 680
                session: ccSession
            }

            LayoutCC.ScreenPlacementMap {
                id: screenMap
                width: 720
            }
        }
    }

    Timer {
        interval: 450
        running: true
        onTriggered: {
            const wDefault = sessionContent.width;
            const hDefault = sessionContent.rowHeight;
            Config.session.sizes.button = 120;
            const wLarge = sessionContent.width;
            const hLarge = sessionContent.rowHeight;
            Config.session.hiddenActions = ["lock", "suspend", "logout", "shutdown", "hibernate", "reboot"];
            const fallbackCount = sessionContent.visibleActions.length;

            console.log("WAVE2_PANELS_PROBE", JSON.stringify({
                wDefault: wDefault,
                hDefault: hDefault,
                wLarge: wLarge,
                hLarge: hLarge,
                fallbackCount: fallbackCount,
                utilitiesLoaded: utilitiesPane.width > 0 && utilitiesPane.orderedToggles.length === 7,
                dashLoaded: dashPane.width > 0,
                sessionLoaded: sessionPane.width > 0,
                osdLoaded: osdPane.width > 0,
                notifsLoaded: notifsPane.width > 0,
                screenMapBadges: screenMap.panelBadges.length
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
        "QT_FORCE_STDERR_LOGGING": "1",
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

    lines = [ln for ln in log.splitlines() if "WAVE2_PANELS_PROBE " in ln]
    assert lines, f"probe never reported WAVE2_PANELS_PROBE:\n{log[-3000:]}"
    probe = json.loads(lines[-1].split("WAVE2_PANELS_PROBE ", 1)[1])

    assert probe["wDefault"] == 280 and probe["hDefault"] == 44
    assert probe["wLarge"] == 420 and probe["hLarge"] == 66
    assert probe["fallbackCount"] == 1
    assert probe["utilitiesLoaded"] is True
    assert probe["dashLoaded"] is True
    assert probe["sessionLoaded"] is True
    assert probe["osdLoaded"] is True
    assert probe["notifsLoaded"] is True
    assert probe["screenMapBadges"] == 7
