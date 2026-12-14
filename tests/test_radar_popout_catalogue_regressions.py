"""Pelicano visible-bug regressions (live shell 1.10.0-2 log):

1. RadarOrbit: 'Delegate must be of Item type' — a Repeater lived inside a
   Shape with a ShapePath delegate; Shape only accepts ShapePath children.
   Rings must be Item delegates (their own Shape), sweep gating untouched.
2. Bar: 'Cannot assign to non-existent property "hostPopoutOpen"' — the
   popout-state sync assigned the plugin bridge property to anchors that
   never declared it. Assignments must be guarded by `in`, like every
   other host-bridge access in the tree.
3. Wallpaper catalogue: CachingImage tried to decode
   wallpaper-collection.json / wallpaper-provenance.json as images. The
   catalogue source (Wallpapers.list) must only carry image/video files.
"""
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


# ---------- 1. RadarOrbit ----------

def _shape_blocks(src):
    for m in re.finditer(r"\bShape\s*\{", src):
        depth, i = 1, m.end()
        while depth and i < len(src):
            depth += (src[i] == "{") - (src[i] == "}")
            i += 1
        yield src[m.end():i - 1]


def test_radar_rings_are_item_delegates_not_shapepath_delegates():
    src = read("components/widgets/RadarOrbit.qml")
    # Rings: Repeater whose delegate is a Shape Item holding one ShapePath
    # (a ShapePath used directly as the delegate is not an Item).
    m = re.search(r"Repeater\s*\{\s*model:\s*Math\.max\(1, root\.ringCount\)(.*?)"
                  r"ShapePath\s*\{", src, re.S)
    assert m, "ring Repeater with ShapePath not found"
    assert re.search(r"\bShape\s*\{", m.group(1)), "ring delegate must be a Shape (Item)"
    # No Repeater nested inside any Shape block.
    for block in _shape_blocks(src):
        assert "Repeater" not in block, "Repeater inside Shape warns: Delegate must be of Item type"


def test_radar_sweep_stays_visibility_and_motion_gated():
    src = read("components/widgets/RadarOrbit.qml")
    assert "running: root.visible && root.scanning && !Choreography.reducedMotion" in src
    assert "Choreography.ambientIntensity > 0" in src
    assert "ringCount" in src and "PathAngleArc" in src


# ---------- 2. Bar hostPopoutOpen ----------

def test_bar_never_assigns_hostpopoutopen_to_foreign_anchors():
    bar = read("modules/bar/Bar.qml")
    sync = re.search(r"function syncPluginPopoutState\(\).*?\n    \}", bar, re.S)
    assert sync, "syncPluginPopoutState not found"
    body = sync.group(0)
    assert '"hostPopoutOpen" in candidate' in body
    assert '"hostPopoutOpen" in root.openPluginLoader' in body
    assert body.count("hostPopoutOpen =") == 2
    assert "hostPopoutOpen = true" in body and "hostPopoutOpen = false" in body


def test_popout_bridge_property_still_lives_on_the_host_loader():
    loader = read("modules/plugins/PluginBarWidgets.qml")
    assert "property bool hostPopoutOpen: false" in loader
    pop = read("plugin/qml/Hornero/PluginKit/UiPopover.qml")
    assert "root.hostPopout.hostPopoutOpen === true" in pop


# ---------- 3. Wallpaper catalogue ----------

IMAGE_EXTS = {"jpg", "jpeg", "png", "webp", "tif", "tiff", "svg", "gif", "apng"}
VIDEO_EXTS = {"mp4", "mkv", "webm", "avi", "mov"}


def _catalogue_keeps(name, is_dir=False):
    """Python mirror of Wallpapers._isCatalogueEntry + Images helpers."""
    if is_dir or not name:
        return False
    lower = name.lower()
    ext = lower.rsplit(".", 1)[-1] if "." in lower else ""
    return ext in IMAGE_EXTS or ext in VIDEO_EXTS


def test_catalogue_filter_excludes_non_images():
    for bad in ("wallpaper-collection.json", "wallpaper-provenance.json",
                "README.md", "notes.txt", "scheme.json", "noext"):
        assert not _catalogue_keeps(bad), bad
    assert not _catalogue_keeps("folder", is_dir=True)


def test_catalogue_filter_keeps_images_and_videos():
    for good in ("hornero-os-dark.png", "Distance.gif", "loop.mp4",
                 "clip.WEBM", "photo.JPEG", "anim.apng", "still.svg"):
        assert _catalogue_keeps(good), good


def test_wallpapers_list_is_filtered_at_the_source():
    svc = read("services/Wallpapers.qml")
    assert "function _isCatalogueEntry(entry" in svc
    assert "function _dedupeCatalogueEntries(entries" in svc
    assert "if (!root._isCatalogueEntry(e) || seen[e.path])" in svc
    assert ("list: root._dedupeCatalogueEntries(wallpapers.entries.concat(factoryWallpapers.entries)"
            ".concat(dataWallpapers.entries)"
            ".concat(discoveredWallpapers.entries))") in svc
    assert '`${Paths.data}/wallpapers`' in svc
    assert "path: root.dataWallsdir" in svc
    assert "Images.isValidImageByName(name)" in svc


# ---------- Offscreen scene: zero RadarOrbit warnings ----------

QS = shutil.which("qs")


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_radar_orbit_scene_has_no_delegate_warnings(tmp_path):
    from chromatic_ui_harness import _strip_panel_windows  # noqa: PLC0415

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    shutil.copy(ROOT / "tests" / "qml" / "radar" / "harness.qml", root / "shell.qml")
    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config" / "hornero" / "shell.json").write_text(
        (ROOT / "config" / "shell.default.json").read_text())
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
    log = proc.stdout + proc.stderr
    assert "RADAROK" in log, f"scene produced no result:\n{log[-2000:]}"
    assert "Delegate must be of Item type" not in log
    assert "RadarOrbit" not in log, f"RadarOrbit warning in scene log:\n{log[-2000:]}"
