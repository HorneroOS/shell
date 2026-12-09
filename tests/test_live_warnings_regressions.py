"""Live shell 1.13.0-2 journal regressions (hornero, 2026-12-01):

1. Network popout: an orange CircularIndicator arc lingered in the
   popout after scanning ended. The Completing animation must always
   reach Stopped (explicit start, never a 0 duration), and the rescan
   spinner only paints while Network.scanning, inside the Rescan button.
2. VinylDisc: 'Delegate must be of Item type' x9+ per session — a
   Repeater lived inside a Shape with a ShapePath delegate (same
   pattern fixed for RadarOrbit in #779). Grooves are Shape Items.
3. dashboard/Tabs: 'Cannot read property currentItem of null' at
   startup — TabBar.tabBar is null until a tab is attached.
4. PluginBarWidgets: natWidth/natHeight binding loops — the Loader
   read back item.width/height, the size it assigns itself.
5. Wallpapers: missing optional state files (monitors.json & friends)
   logged FileView warnings on every start; they are handled via
   onLoadFailed and must not print errors.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
QS = shutil.which("qs")


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def _shape_blocks(src):
    for m in re.finditer(r"\bShape\s*\{", src):
        depth, i = 1, m.end()
        while depth and i < len(src):
            depth += (src[i] == "{") - (src[i] == "}")
            i += 1
        yield src[m.end():i - 1]


# ---------- 1. CircularIndicator / Network ----------

def test_completing_animation_is_explicitly_started_and_never_zero_duration():
    src = read("components/controls/CircularIndicator.qml")
    assert "id: completeAnim" in src
    assert "completeAnim.restart()" in src
    # No `running:` binding self-terminated by its own onFinished.
    assert "running: root.animState === CircularIndicator.Completing" not in src
    assert "duration: Math.max(1, Choreography.effectiveDuration(manager.completeEndDuration))" in src
    assert "duration: Math.max(1, Choreography.effectiveDuration(manager.duration))" in src
    assert "root.animState = CircularIndicator.Stopped" in src


def test_rescan_spinner_only_paints_while_scanning():
    src = read("modules/bar/popouts/Network.qml")
    rescan = src[src.index("CircularIndicator {", src.index("id: rescanSurface")):]
    rescan = rescan[:rescan.index("}")]
    assert "visible: Network.scanning" in rescan
    assert "running: Network.scanning" in rescan


# ---------- 2. VinylDisc ----------

def test_vinyl_grooves_are_item_delegates_not_shapepath_delegates():
    src = read("components/widgets/VinylDisc.qml")
    m = re.search(r"Repeater\s*\{\s*model:\s*\[0\.45, 0\.39, 0\.33\](.*?)ShapePath\s*\{", src, re.S)
    assert m, "groove Repeater with ShapePath not found"
    assert re.search(r"\bShape\s*\{", m.group(1)), "groove delegate must be a Shape (Item)"
    for block in _shape_blocks(src):
        assert "Repeater" not in block, "Repeater inside Shape warns: Delegate must be of Item type"


# ---------- 3. Tabs ----------

def test_tabs_current_guards_unattached_tabbar():
    src = read("modules/dashboard/Tabs.qml")
    assert "TabBar.tabBar?.currentItem" in src
    assert "TabBar.tabBar.currentItem ===" not in src.replace("TabBar.tabBar?.currentItem", "")


# ---------- 4. PluginBarWidgets ----------

def test_plugin_nat_size_never_reads_back_loader_assigned_size():
    src = read("modules/plugins/PluginBarWidgets.qml")
    assert "readonly property real natWidth: pluginLoader.item ? pluginLoader.item.implicitWidth : 0" in src
    assert "readonly property real natHeight: pluginLoader.item ? pluginLoader.item.implicitHeight : 0" in src
    assert "pluginLoader.item.width" not in src
    assert "pluginLoader.item.height" not in src
    # Overflow contract untouched: clamping still uses nat + availableMain.
    assert "Math.min(pluginLoader.natWidth, root.availableMain)" in src
    assert "Math.min(pluginLoader.natHeight, root.availableMain)" in src


# ---------- 5. Wallpapers ----------

def test_optional_wallpaper_state_files_do_not_print_errors():
    src = read("services/Wallpapers.qml")
    for view in ("favoritesView", "slideshowView", "monitorsView"):
        block = src[src.index(f"id: {view}"):src.index(f"id: {view}") + 200]
        assert "printErrors: false" in block, view
    assert src.count("printErrors: false") >= 4  # + the pointer FileView


def test_wallpaper_set_path_still_reaches_theme_pipeline():
    svc = read("services/Wallpapers.qml")
    assert "ThemePipeline.setWallpaper(path)" in svc
    pipe = read("services/ThemePipeline.qml")
    assert "writeWallpaperPointer.running = true" in pipe


# ---------- Offscreen scene: zero warnings, indicator settles ----------

def _run_scene(tmp_path: Path, reduced: bool) -> str:
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    shutil.copy(ROOT / "tests" / "qml" / "circular" / "harness.qml", root / "shell.qml")
    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    cfg = json.loads((ROOT / "config" / "shell.default.json").read_text())
    if reduced:
        cfg["appearance"]["reducedMotion"] = True
    (xdg / "config" / "hornero" / "shell.json").write_text(json.dumps(cfg))
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"), "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"), "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"), "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True, text=True, timeout=90, env=env, cwd=tmp_path)
    return re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
@pytest.mark.parametrize("reduced", [False, True], ids=["balanced", "reduced"])
def test_circular_and_vinyl_scene_is_warning_free(tmp_path, reduced):
    log = _run_scene(tmp_path, reduced)
    assert "CIRCOK ind=0 ind2=0" in log, f"indicator never settled:\n{log[-2000:]}"
    assert "Delegate must be of Item type" not in log
    assert "VinylDisc" not in log, f"VinylDisc warning in scene log:\n{log[-2000:]}"
    assert "CircularIndicator" not in log, f"CircularIndicator warning in scene log:\n{log[-2000:]}"
    assert "Binding loop" not in log, f"binding loop in scene log:\n{log[-2000:]}"


# ---------- 6. I3Backend gated behind Compositor Loader ----------

def test_compositor_gates_i3_backend_behind_loader():
    src = read("services/Compositor.qml")
    assert "id: i3BackendLoader" in src
    assert 'source: active ? Qt.resolvedUrl("compositor/I3Backend.qml") : ""' in src
    assert 'active: root.backendId === "sway" || root.backendId === "scroll" || root.backendId === "miracle"' in src
    assert "I3Backend {" not in src


# ---------- 7. Optional FileViews quiet on missing state files ----------

@pytest.mark.parametrize(
    "rel,view_ids",
    [
        ("modules/utilities/cards/TimerNotesCard.qml", ("notesFile",)),
        ("services/Lyrics.qml", ("configFile", "sidecarFile", "cacheFile")),
        ("services/CalendarEvents.qml", ("configFile", "localFile")),
        ("modules/launcher/services/Calc.qml", ("configFile", "cacheFile")),
        ("modules/welcome/PreviewTransaction.qml", ("txFile", "presetPointerFile")),
        ("services/AssistantBridge.qml", ("pendingReader", "historyReader")),
        ("services/WorkstationInsights.qml", ("ledgerFile",)),
    ],
)
def test_optional_fileviews_disable_error_printing(rel, view_ids):
    src = read(rel)
    for vid in view_ids:
        idx = src.index(f"id: {vid}")
        block = src[idx:idx + 240]
        assert "printErrors: false" in block, f"{rel} ({vid}) missing printErrors: false"


# ---------- 8. Invalid-context & memory/GPU leak guards ----------

def test_invalid_context_and_leak_guards():
    tray_menu = read("modules/bar/popouts/TrayMenu.qml")
    assert "root.push(subMenuComp," in tray_menu
    assert "subMenuComp.createObject(null" not in tray_menu

    content = read("modules/bar/popouts/Content.qml")
    assert "trayMenu.sourceComponent = null;" not in content
    assert "trayMenu.item.pop(null)" in content

    panes = read("modules/controlcenter/Panes.qml")
    assert "property bool _destroyed: false" in panes
    assert "Component.onDestruction: _destroyed = true" in panes
    assert "if (pane._destroyed)" in panes

    vis = read("modules/background/Visualiser.qml")
    assert "layer.enabled: root.opacity > 0 && Config.background.visualiser.blur" in vis

    popover = read("plugin/qml/Hornero/PluginKit/UiPopover.qml")
    assert "property bool _destroyed: false" in popover
    assert "if (root._destroyed)" in popover

    chromatic = read("services/ChromaticPreview.qml")
    assert "comp.destroy();" in chromatic


def _run_custom_scene(tmp_path: Path, shell_qml: str, seed_notifs: list | None = None) -> str:
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")
    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    if seed_notifs is not None:
        (xdg / "state" / "hornero" / "notifs.json").write_text(json.dumps(seed_notifs), encoding="utf-8")
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"), "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"), "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"), "HOME": str(xdg / "home"),
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen", "LIBGL_ALWAYS_SOFTWARE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True, text=True, timeout=90, env=env, cwd=tmp_path)
    combined = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    assert proc.returncode == 0, f"qs exited with {proc.returncode}:\n{combined[-2500:]}"
    return combined


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_startup_services_and_teardown_emit_no_i3_fileview_or_context_warnings(tmp_path):
    scene = """import QtQuick
import Quickshell
import qs.services
import qs.modules.background
import qs.modules.utilities.cards
import qs.modules.launcher.services
import qs.modules.welcome

ShellRoot {
    Item {
        property var _c: Compositor
        property var _l: Lyrics
        property var _ce: CalendarEvents
        property var _ca: Calc
        property var _pt: PreviewTransaction
        property var _wi: WorkstationInsights
        AssistantBridge { id: ab; Component.onCompleted: loadHistory() }
        TimerNotesCard { width: 200; height: 200 }
        Loader {
            id: wpTeardown
            active: true
            sourceComponent: Wallpaper {
                width: 320
                height: 180
                source: "/tmp/nonexistent-wallpaper-teardown-check.png"
            }
            Component.onCompleted: wpTeardown.active = false
        }
    }
    Timer {
        interval: 800
        running: true
        onTriggered: {
            console.info("HYGIENEOK");
            Qt.quit();
        }
    }
}
"""
    log = _run_custom_scene(tmp_path, scene)
    assert "HYGIENEOK" in log, f"hygiene scene did not finish:\n{log[-2000:]}"
    assert "quickshell.I3.ipc" not in log, f"I3 IPC warning leaked:\n{log[-2000:]}"
    assert "$I3SOCK" not in log and "$SWAYSOCK" not in log
    for needle in (
        "quickactions/notes.txt",
        "lyrics/config.json",
        "calendar/local.ics",
        "calendar/config.json",
        "fx-rates.json",
        "calc-fx.json",
        "welcome-preview-tx.json",
        "current-shell-preset",
        "chat-history.json",
        "insights/usage.json",
        "Cannot create a component in an invalid context",
        "Cannot set context object on invalid context",
    ):
        assert needle not in log, f"unexpected warning '{needle}' in log:\n{log[-2000:]}"


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_notifs_caps_oversized_history_and_deactivates_failed_image_loader(tmp_path):
    oversized = [
        {
            "id": str(i),
            "summary": f"Item {i}",
            "body": "",
            "appIcon": "",
            "appName": "test",
            "image": "",
            "time": f"2026-12-01T12:{i // 60:02d}:{i % 60:02d}.000Z",
            "expireTimeout": 5000,
            "urgency": 1,
            "resident": False,
            "hasActionIcons": False,
            "actions": [],
        }
        for i in range(115)
    ]
    scene = """import QtQuick
import Quickshell
import qs.services

ShellRoot {
    property var _n: Notifs
    property var probeNotif: null

    Component.onCompleted: {
        Notifs.promoteCritical("Live alert", "Must survive merge", "");
        if (Notifs.list.length > 0) {
            probeNotif = Notifs.list[0];
            probeNotif.image = "/tmp/nonexistent-notif-image-check.png";
            probeNotif.dummyImageLoader.active = true;
        }
    }

    Timer {
        interval: 900
        running: true
        onTriggered: {
            const hasLive = Notifs.list.some(n => n.summary === "Live alert");
            const loaderActive = probeNotif ? probeNotif.dummyImageLoader.active : true;
            console.info("NOTIFSOK len=" + Notifs.list.length + " max=" + Notifs.maxListSize + " live=" + hasLive + " loader=" + loaderActive);
            Qt.quit();
        }
    }
}
"""
    log = _run_custom_scene(tmp_path, scene, seed_notifs=oversized)
    assert "NOTIFSOK len=100 max=100 live=true loader=false" in log, f"unexpected Notifs behavior:\n{log[-2000:]}"
