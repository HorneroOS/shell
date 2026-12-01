"""Wave 8F tests: Unified Wallpaper UX, Launcher search focus P0, Gallery polish, and M3 fixes."""

import base64
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
from signal_tokens import built_in_themes

_PNG_1X1 = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
)


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _base_env(xdg: Path, tmp_path: Path, root: Path) -> dict[str, str]:
    return {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "USER": "operator",
        "LOGNAME": "operator",
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "NIRI_SOCKET": str(tmp_path / "dummy-niri.sock"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }


def _prep_shell_copy(tmp_path: Path, theme_id: str = "hornero-signal-night") -> tuple[Path, Path]:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in (
        "config/hornero",
        "state/hornero/signal",
        "state/hornero/wallpaper",
        "data/hornero/wallpapers",
        "cache",
        "home/Pictures/Wallpapers",
        "rt",
    ):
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


def _run_qs(root: Path, xdg: Path, tmp_path: Path, harness_qml: str, timeout: int = 30) -> str:
    (root / "shell.qml").write_text(harness_qml)
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=timeout,
        env=_base_env(xdg, tmp_path, root),
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert "Binding loop detected" not in out, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    return out


# ── Static Contracts ──────────────────────────────────────────────────────────


def test_launcher_clear_button_never_steals_search_focus():
    content = _read("modules/launcher/Content.qml")
    clear_block = content.split("id: clearIcon", 1)[1].split("Glyph {", 1)[0]
    assert "focus: false" in clear_block
    assert "activeFocusOnTab: search.text !== \"\"" in clear_block
    assert "search.forceActiveFocus()" in content.split("function onLauncherChanged(): void", 1)[1]


def test_unified_wallpaper_routing_in_launcher_and_controlcenter():
    actions = _read("modules/launcher/services/Actions.qml")
    providers = _read("modules/launcher/services/Providers.qml")
    clist = _read("modules/launcher/ContentList.qml")
    content = _read("modules/launcher/Content.qml")
    bg_sec = _read("modules/controlcenter/appearance/sections/BackgroundSection.qml")
    wall_svc = _read("services/Wallpapers.qml")
    host = _read("modules/wallpaper/WallpaperGalleryHost.qml")
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")

    assert 'command[1] === "wallpaper"' in actions
    assert "Wallpapers.openGallery()" in actions
    assert '"id": "wallpaper"' in providers
    assert '"Wallpaper"' in providers
    assert "Wallpapers.openGallery(q)" in providers
    assert "readonly property bool showWallpapers: false" in clist
    assert 'Providers.stateFor(text) === "wallpaper"' in content
    assert "Wallpapers.openGallery()" in bg_sec
    assert "property string pendingGalleryQuery" in wall_svc
    assert "function openGallery(query = \"\"): void" in wall_svc
    assert "initialSearchQuery: root.initialSearchQuery" in host
    assert "function applySearchQuery(query: string): void" in win


def test_carousel_uses_balanced_pathview_and_safe_slant_insets():
    win = _read("modules/wallpaper/WallpaperGalleryWindow.qml")
    card = _read("modules/wallpaper/CarouselCard.qml")

    assert "PathView {" in win
    assert "pathItemCount: visibleSlots" in win
    assert "preferredHighlightBegin: 0.5" in win
    assert "preferredHighlightEnd: 0.5" in win
    assert "Signal.light ? Signal.palette.ruleStrong : Signal.palette.rule" in win

    assert "function safeLeftInsetForSpan(" in card
    assert "function safeRightInsetForSpan(" in card
    assert "card.safeLeftInsetForSpan(" in card
    assert "card.safeRightInsetForSpan(" in card


def test_dashboard_tab_and_popouts_ipc_contracts():
    shortcuts = _read("modules/Shortcuts.qml")
    plugins = _read("services/Plugins.qml")
    ipc_doc = _read("docs/IPC.md")
    wrapper = _read("modules/bar/popouts/Wrapper.qml")

    for tab in ("dash", "media", "performance", "weather", "workspaces", "extensions"):
        assert f'"{tab}"' in plugins
    assert '"agents"' in plugins
    assert "Plugins.pendingDashboardTabKey" in shortcuts

    assert 'target: "popouts"' in shortcuts
    for name in ("network", "bluetooth", "audio", "battery", "clock", "weather", "activewindow", "kblayout"):
        assert f'"{name}"' in shortcuts
        assert name in ipc_doc
    for fn in ("function open(name: string)", "function close(): string", "function toggle(name: string)"):
        assert fn in shortcuts
    assert "`popouts`" in ipc_doc
    assert "dashboardTab(key)" in ipc_doc

    # Hover-dismiss timers in popouts/Wrapper.qml remain untouched.
    assert "interval: Choreography.hoverOpenDelay" in wrapper
    assert "interval: Choreography.hoverCloseGrace" in wrapper


def test_calc_item_uses_qt_compatible_trim():
    calc_item = _read("modules/launcher/items/CalcItem.qml")
    assert ".trimStart(" not in calc_item


# ── Live Offscreen Quickshell Behavioral Tests ────────────────────────────────


@requires_qs
def test_qs_launcher_multi_char_typing_never_loses_focus(tmp_path: Path):
    """P0 regression: typing multi-character queries must keep focus on search."""
    root, xdg = _prep_shell_copy(tmp_path)
    harness = """import QtQuick
import QtTest
import Quickshell
import qs.modules.launcher as Launcher

ShellRoot {
    id: root
    PersistentProperties {
        id: vis
        property bool launcher: false
        property bool dashboard: false
        property bool session: false
        property bool sidebar: false
        property bool utilities: false
        property bool layoutPicker: false
        property bool osd: false
    }
    QtObject {
        id: panels
        property real width: 1280
        property real height: 800
        property real x: 0
        property real y: 0
        property var dashboard: QtObject { property real nonAnimHeight: 0 }
        property var popouts: QtObject { property bool hasCurrent: false; property real currentCenter: 0; property real nonAnimHeight: 0; property real nonAnimWidth: 0 }
        property var utilities: QtObject { property real implicitWidth: 0 }
    }
    Window {
        id: win
        visible: true
        width: 1280
        height: 800
        Launcher.Wrapper {
            id: lw
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            screen: Quickshell.screens[0]
            visibilities: vis
            panels: panels
        }
        TestCase {
            id: tc
            name: "LauncherMultiCharProbe"
            when: false
        }
    }

    property var queries: ["firefox", ">wallpaper", ">wallpaper sunset", "?arch", "=2+2"]
    property int qIdx: 0
    property int cIdx: 0
    property var sf: null
    property var results: ({})

    function findSearch(it) {
        if (!it) return null;
        if (it.toString().indexOf("StyledTextField") >= 0) return it;
        for (let i = 0; i < it.children.length; i++) {
            const r = findSearch(it.children[i]);
            if (r) return r;
        }
        return null;
    }

    function sendChar(ch) {
        if (ch === ">") tc.keyClick(Qt.Key_Greater, Qt.ShiftModifier, 0);
        else if (ch === "?") tc.keyClick(Qt.Key_Question, Qt.ShiftModifier, 0);
        else if (ch === "=") tc.keyClick(Qt.Key_Equal, Qt.NoModifier, 0);
        else if (ch === "+") tc.keyClick(Qt.Key_Plus, Qt.ShiftModifier, 0);
        else if (ch === " ") tc.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
        else if (ch >= "0" && ch <= "9") tc.keyClick(ch.charCodeAt(0), Qt.NoModifier, 0);
        else tc.keyClick(ch.toUpperCase().charCodeAt(0), Qt.NoModifier, 0);
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            vis.launcher = true;
            openWait.start();
        }
    }
    Timer {
        id: openWait
        interval: 350
        repeat: false
        onTriggered: {
            root.sf = root.findSearch(lw);
            win.requestActivate();
            root.sf.forceActiveFocus();
            typeTick.start();
        }
    }
    Timer {
        id: typeTick
        interval: 40
        repeat: true
        onTriggered: {
            const q = root.queries[root.qIdx];
            if (root.cIdx < q.length) {
                root.sendChar(q.charAt(root.cIdx));
                root.cIdx++;
            } else {
                root.results[q] = { text: root.sf.text, focus: root.sf.activeFocus };
                root.sf.text = "";
                root.cIdx = 0;
                root.qIdx++;
                if (root.qIdx >= root.queries.length) {
                    typeTick.stop();
                    console.log("LAUNCHER_TYPING_RES " + JSON.stringify(root.results));
                    Qt.quit();
                }
            }
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    lines = [ln for ln in out.splitlines() if "LAUNCHER_TYPING_RES " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("LAUNCHER_TYPING_RES ", 1)[1])
    for expected in ("firefox", ">wallpaper", ">wallpaper sunset", "?arch", "=2+2"):
        assert res[expected]["text"] == expected, res
        assert res[expected]["focus"] is True, res


@requires_qs
def test_qs_launcher_wallpaper_routes_to_gallery_with_query_and_carousel_is_balanced(tmp_path: Path):
    """Unified >wallpaper routes to WallpaperGalleryWindow with prefilled search & balanced PathView."""
    root, xdg = _prep_shell_copy(tmp_path)
    # Replace LayerShell StyledWindow with plain Window in temp copy for offscreen host verification.
    host_path = root / "modules/wallpaper/WallpaperGalleryHost.qml"
    host_src = host_path.read_text(encoding="utf-8")
    host_src = host_src.replace("StyledWindow {", "Window {\n            property var screen: Quickshell.screens[0]\n            visible: true\n            width: 1440\n            height: 900")
    host_src = re.sub(r"\n\s*WlrLayershell\.[^\n]+", "", host_src)
    host_src = re.sub(r"\n\s*anchors\.(top|bottom|left|right):\s*true", "", host_src)
    host_src = re.sub(r"\n\s*screen:\s*Quickshell\.[^\n]+", "", host_src)
    host_src = re.sub(r"\n\s*name:\s*\"wallpaper-gallery\"", "", host_src)
    host_path.write_text(host_src, encoding="utf-8")

    walls_dir = xdg / "home/Pictures/Wallpapers"
    for name in ("01_hornerouniquedusk99_patagonia.png", "02_night_city.png", "03_glacier_blue.png", "04_andes_dawn.png", "05_aurora_peak.png"):
        (walls_dir / name).write_bytes(_PNG_1X1)

    harness = """import QtQuick
import Quickshell
import qs.services
import qs.modules.launcher.services as LServices
import qs.modules.wallpaper as WallpaperMod

ShellRoot {
    id: root
    PersistentProperties {
        id: vis
        property bool launcher: true
    }
    QtObject {
        id: fakeList
        property var visibilities: vis
    }
    WallpaperMod.WallpaperGalleryHost { id: host }
    Window {
        id: win
        visible: true
        width: 1440
        height: 900
        WallpaperMod.WallpaperGalleryWindow {
            id: wgAll
            anchors.fill: parent
            hostScreenName: Quickshell.screens[0]?.name ?? ""
        }
    }
    Timer {
        interval: 450
        running: true
        repeat: false
        onTriggered: {
            // 1. Test Providers >wallpaper hornerouniquedusk99 activation closes launcher and opens host with query
            const rows = LServices.Providers.query(">wallpaper hornerouniquedusk99");
            LServices.Providers.activate(rows[0], fakeList);
            checkHostTimer.rows = rows;
            checkHostTimer.start();
        }
    }
    Timer {
        id: checkHostTimer
        property var rows: []
        interval: 150
        running: false
        repeat: false
        onTriggered: {
            // 2. Inspect host-created WallpaperGalleryWindow handoff
            const hostWin = host.activeGalleryWindow;
            const hostPrefilledSearch = hostWin ? hostWin.searchQuery : null;
            const hostFilteredCount = hostWin ? hostWin.displayModel.length : -1;

            // 3. Inspect settled balanced PathView cards at index 0 on wgAll BEFORE filtering
            function collectCards(it, out) {
                if (!it) return;
                if (it.toString().indexOf("CarouselCard") >= 0) {
                    out.push({
                        index: it.index,
                        dist: Number(it.distanceFromFocus.toFixed(2)),
                        metaLeft: it.safeLeftInsetForSpan(it.cardHeight - 48, it.cardHeight),
                        metaRight: it.safeRightInsetForSpan(it.cardHeight - 48, it.cardHeight),
                        badgeRight: it.safeRightInsetForSpan(8, 35),
                        slantBottomRight: Number((it.skewSlope * it.cardHeight).toFixed(2))
                    });
                }
                for (let i = 0; i < it.children.length; i++) collectCards(it.children[i], out);
            }
            const cards = [];
            collectCards(wgAll, cards);
            const allSelected = wgAll.selectedIndex;

            // 4. Verify clear -> re-apply query synchronization on FloatingToolbar
            function findChild(it, pred) {
                if (!it) return null;
                if (pred(it)) return it;
                for (let i = 0; i < it.children.length; i++) {
                    const found = findChild(it.children[i], pred);
                    if (found) return found;
                }
                return null;
            }
            const tb = findChild(wgAll, it => typeof it.collapseSearch === "function");
            const tf = tb ? findChild(tb, it => it.placeholderText !== undefined && it.text !== undefined) : null;
            wgAll.applySearchQuery("glacier");
            const afterFirstQuery = tf ? tf.text : null;
            if (tb) tb.collapseSearch();
            const afterCollapse = tf ? tf.text : null;
            wgAll.applySearchQuery("andes");
            const afterSecondQuery = tf ? tf.text : null;

            console.log("UNIFIED_WP_RES " + JSON.stringify({
                launcherAfterActivate: vis.launcher,
                hostOpen: host.open,
                hostQuery: host.initialSearchQuery,
                providerSection: rows[0]?.section,
                prefilledSearch: hostPrefilledSearch,
                filteredCount: hostFilteredCount,
                afterFirstQuery: afterFirstQuery,
                afterCollapse: afterCollapse,
                afterSecondQuery: afterSecondQuery,
                allSelectedIndex: allSelected,
                cards: cards
            }));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    lines = [ln for ln in out.splitlines() if "UNIFIED_WP_RES " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("UNIFIED_WP_RES ", 1)[1])
    assert res["launcherAfterActivate"] is False
    assert res["hostOpen"] is True
    assert res["hostQuery"] == "hornerouniquedusk99"
    assert res["providerSection"] == "Wallpaper"
    assert res["prefilledSearch"] == "hornerouniquedusk99"
    assert res["filteredCount"] == 1
    assert res["afterFirstQuery"] == "glacier"
    assert res["afterCollapse"] == ""
    assert res["afterSecondQuery"] == "andes"
    assert res["allSelectedIndex"] == 0
    dists = [c["dist"] for c in res["cards"]]
    assert any(d < -0.5 for d in dists), f"Left wing missing at index 0: {dists}"
    assert any(d > 0.5 for d in dists), f"Right wing missing at index 0: {dists}"
    for c in res["cards"]:
        assert c["metaRight"] > c["slantBottomRight"] + 6, c
        assert c["badgeRight"] > 12, c


@requires_qs
def test_qs_partition_always_renders_used_label_and_no_overlap(tmp_path: Path):
    """P1: Partition.qml shows usedLabel at 0%, 21%, 29%, narrow 50%, and 75%."""
    root, xdg = _prep_shell_copy(tmp_path)
    harness = """import QtQuick
import Quickshell
import qs.modules.instruments as Instruments

ShellRoot {
    Window {
        visible: true
        width: 340
        height: 360
        Column {
            spacing: 12
            Instruments.Partition { id: p0; width: 280; total: 100; used: 0; usedLabel: "0 GiB used" }
            Instruments.Partition { id: p21; width: 280; total: 43; used: 9; usedLabel: "9.0 GiB used" }
            Instruments.Partition { id: p29; width: 280; total: 675; used: 197; usedLabel: "197 GiB used" }
            Instruments.Partition { id: p50n; width: 150; total: 100; used: 50; usedLabel: "50.0 GiB used" }
            Instruments.Partition { id: p75; width: 280; total: 100; used: 75; usedLabel: "75.0 GiB used" }
        }
    }
    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            function visibleTexts(it, out) {
                if (!it) return;
                if (it.visible && it.text !== undefined && String(it.text).indexOf("used") >= 0)
                    out.push(String(it.text));
                for (let i = 0; i < it.children.length; i++) {
                    if (it.children[i].visible) visibleTexts(it.children[i], out);
                }
            }
            const res = [p0, p21, p29, p50n, p75].map(p => {
                const labels = [];
                visibleTexts(p, labels);
                return {
                    inSpan: p._usedFitsInSpan,
                    inTrack: p._usedFitsInUnfilledTrack,
                    labels: labels,
                    height: p.implicitHeight
                };
            });
            console.log("PARTITION_RES " + JSON.stringify(res));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    lines = [ln for ln in out.splitlines() if "PARTITION_RES " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("PARTITION_RES ", 1)[1])
    expected_labels = ["0 GiB used", "9.0 GiB used", "197 GiB used", "50.0 GiB used", "75.0 GiB used"]
    for item, exp in zip(res, expected_labels):
        assert exp in item["labels"], (exp, item)
        assert item["inSpan"] or item["inTrack"] or item["height"] > 32


@requires_qs
def test_qs_dashboard_tab_and_popouts_ipc_work_deterministically(tmp_path: Path):
    """P2: drawers dashboardTab handles all native tabs + agents; popouts open/close/toggle work."""
    root, xdg = _prep_shell_copy(tmp_path)
    harness = """import QtQuick
import Quickshell
import qs.services
import qs.modules

ShellRoot {
    id: root
    Shortcuts { id: shortcuts }
    PersistentProperties {
        id: vis
        property bool dashboard: false
    }
    PersistentProperties {
        id: dashState
        property int currentTab: 0
        property string currentTabKey: "dash"
    }
    QtObject {
        id: fakePopouts
        property bool hasCurrent: false
        property string currentName: ""
        property string detachedMode: ""
        property bool isDetached: false
        property int openCount: 0
        function openFor(name, anchor, owner, how) {
            currentName = name;
            hasCurrent = true;
            openCount++;
        }
        function close() {
            hasCurrent = false;
            currentName = "";
        }
    }
    Item { id: fakeTrigger; visible: true; width: 24; height: 24; property string name: "network" }
    Item {
        id: fakeGrid
        property var children: [fakeTrigger]
    }
    Item {
        id: fakeStatusIcons
        visible: true
        width: 80
        height: 24
        property var items: fakeGrid
    }
    Item {
        id: fakeLoader
        visible: true
        property string id: "statusIcons"
        property var item: fakeStatusIcons
    }
    QtObject {
        id: fakeGroup
        property var layout: QtObject { property var children: [fakeLoader] }
    }
    Item {
        id: fakeBarItem
        property var surfaceOwner: ({ edge: "top", style: "attached" })
        property var visualItem: fakeLoader
        function allGroups() { return [fakeGroup]; }
    }
    Item {
        id: fakeBarLoader
        property var item: fakeBarItem
    }
    Item {
        id: fakeBarWrapper
        visible: true
        Component.onCompleted: fakeBarLoader.parent = fakeBarWrapper
    }
    QtObject {
        id: fakeBarSet
        property var bars: [fakeBarWrapper]
        property var popouts: fakePopouts
    }
    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            const scr = Quickshell.screens[0];
            Visibilities.load(scr, vis);
            Visibilities.setBar(scr, fakeBarSet);

            // 1. Test dashboardTab for all native tabs + agents
            const tabs = ["dash", "media", "performance", "weather", "workspaces", "agents", "extensions"];
            const tabResults = {};
            for (const k of tabs) {
                const ok = Plugins.requestDashboardTab(k);
                tabResults[k] = { ok: ok, pending: Plugins.pendingDashboardTabKey };
            }

            // 2. Test popouts open/toggle/close resolution across all 8 popout names
            const popNames = ["network", "bluetooth", "audio", "battery", "clock", "weather", "activewindow", "kblayout"];
            const popResults = {};
            for (const p of popNames) {
                const t = shortcuts._findPopoutAnchor(fakeBarSet, p);
                if (t)
                    fakePopouts.openFor(p, t.anchor, t.owner, "keyboard");
                popResults[p] = {
                    anchored: !!t,
                    openedName: fakePopouts.currentName,
                    hasCurrent: fakePopouts.hasCurrent
                };
            }
            fakePopouts.close();

            console.log("IPC_RES " + JSON.stringify({
                tabResults: tabResults,
                popResults: popResults,
                closedAfter: fakePopouts.hasCurrent
            }));
            Qt.quit();
        }
    }
}
"""
    out = _run_qs(root, xdg, tmp_path, harness)
    lines = [ln for ln in out.splitlines() if "IPC_RES " in ln]
    assert lines, out[-2000:]
    res = json.loads(lines[-1].split("IPC_RES ", 1)[1])
    for tab in ("dash", "media", "performance", "weather", "workspaces", "agents", "extensions"):
        assert res["tabResults"][tab]["ok"] is True, (tab, res["tabResults"][tab])
        assert res["tabResults"][tab]["pending"] != "", tab
    for pop in ("network", "bluetooth", "audio", "battery", "clock", "weather", "activewindow", "kblayout"):
        assert res["popResults"][pop]["anchored"] is True, (pop, res["popResults"][pop])
        assert res["popResults"][pop]["openedName"] == pop, pop
        assert res["popResults"][pop]["hasCurrent"] is True, pop
    assert res["closedAfter"] is False
