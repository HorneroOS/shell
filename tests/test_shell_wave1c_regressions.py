"""Regression tests for Wave 1C shell UX, Niri parity, and efficiency fixes."""

import json
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
NODE = pytest.mark.skipif(shutil.which("node") is None, reason="node not installed")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(rel: str, expr: str):
    src = _read(rel).replace(".pragma library", "", 1)
    proc = subprocess.run(
        [shutil.which("node"), "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# --- 1. Launcher fixes & upgrades -------------------------------------------


def test_launcher_on_accepted_invokes_item_onclicked_before_prefix_fallback():
    content = _read("modules/launcher/Content.qml")
    idx_fn = content.index('typeof currentItem.onClicked === "function"')
    idx_prefix = content.index("text.startsWith(Config.launcher.actionPrefix)")
    assert idx_fn < idx_prefix, "item.onClicked() must run before prefix modelData fallback"
    assert "currentItem.onClicked();" in content
    assert "currentItem.modelData?.onClicked?.(list.currentList);" in content


def test_launcher_calc_uses_clipboard_service_and_safe_qalc_args():
    calc_item = _read("modules/launcher/items/CalcItem.qml")
    assert "Clipboard.copyText(root.result.text)" in calc_item
    assert "wl-copy" not in calc_item
    assert '"fish"' not in calc_item
    assert '["qalc", "-i", "--", expr]' in calc_item
    assert "Apps.runDetachedWithFallback(" in calc_item


def test_launcher_apps_multi_field_weighted_search_keeps_prefixes():
    apps = _read("modules/launcher/services/Apps.qml")
    assert 'keys = ["name", "genericName", "keywords", "comment"];' in apps
    assert "weights = [0.65, 0.15, 0.12, 0.08];" in apps
    assert 'search.startsWith(`${prefix}g `)' in apps
    assert 'search.startsWith(`${prefix}k `)' in apps


def test_launcher_bare_inline_math_wired():
    applist = _read("modules/launcher/AppList.qml")
    calc_item = _read("modules/launcher/items/CalcItem.qml")
    assert "Calc.looksLikeExpression(text)" in applist
    assert 'return "calc";' in applist
    assert "text.startsWith(calcPrefix)" in calc_item
    assert "return text;" in calc_item


# --- 2. Niri first-class parity ---------------------------------------------


def test_workspaces_needle_enabled_on_niri():
    workspaces = _read("modules/bar/components/workspaces/Workspaces.qml")
    indicator = _read("modules/bar/components/workspaces/ActiveIndicator.qml")
    assert "readonly property bool needleActive: Config.bar.workspaces.activeIndicator\n" in workspaces
    assert "markActive: !Config.bar.workspaces.activeIndicator" in workspaces
    assert "if (Compositor.isNiri)" in indicator
    assert "workspaces.itemAt(i)?.ws === activeWsId" in indicator


def test_windowinfo_buttons_use_niri_workspaces():
    buttons = _read("modules/windowinfo/Buttons.qml")
    windowinfo = _read("modules/windowinfo/WindowInfo.qml")
    assert "screen: root.screen" in windowinfo
    assert "Compositor.workspacesForScreen(root.targetScreen)" in buttons
    assert "Compositor.isNiri ? root.niriWorkspaces : 10" in buttons
    assert "Compositor.workspaceLabel(modelData" in buttons


def test_welcome_shortcut_hints_has_niri_fallback():
    hints = _read("modules/welcome/ShortcutHints.qml")
    assert "if (Compositor.isNiri)" in hints
    assert "root.loadNiriDefaults()" in hints
    for cid in ("exec-launcher", "ipc-dashboard-toggle", "scrolloverview-overview:toggle", "workspace:1"):
        assert f'"{cid}"' in hints


def test_controlcenter_windows_pane_niri_gated_and_deferred():
    pane = _read("modules/controlcenter/windows/WindowsPane.qml")
    assert 'Compositor.supports("hyprlandTuning")' in pane
    assert "root.hyprlandTuningSupported" in pane
    assert "Unavailable on this session" in pane
    assert "PaneRegistry.getIndexByLabel(\"windows\")" in pane
    assert "root.session.activeIndex === root.paneIndex" in pane
    assert "root.probeIfActive()" in pane
    assert "Component.onCompleted: root.refresh()" not in pane


# --- 3. Hornero Apps & Hornero Welcome UX polish ----------------------------


def test_apps_window_ux_and_scaling_fixes():
    win = _read("modules/apps/AppsWindow.qml")
    store = _read("modules/apps/AppsStore.qml")
    assert "root.clearSelectedApp();" in store
    assert "AppsStore.clearSelectedApp();" in win
    assert "Math.round(176 * Math.max(1, Appearance.font.size.scale))" in win
    assert win.count("cellHeight: win.cardCellHeight") == 3
    assert "cellHeight: 176" not in win
    assert "Ctrl+${index + 1}" in win
    # No duplicate refreshAll() in Component.onCompleted
    comp_block = win.split("Component.onCompleted:", 1)[1].split("Connections {", 1)[0]
    assert "refreshAll()" not in comp_block


def test_welcome_hierarchical_escape_and_shortcuts():
    win = _read("modules/welcome/Window.qml")
    explore = _read("modules/welcome/views/ExploreView.qml")
    shortcuts = _read("modules/welcome/views/ShortcutsView.qml")
    assert "sceneLoader.item?.clearSearch?.()" in win
    assert 'Welcome.exploreSubView === "shortcuts"' in win
    assert 'Welcome.exploreSubView = "features"' in win
    for seq, mode in (("Ctrl+1", "first-flight"), ("Ctrl+2", "explore"), ("Ctrl+3", "whats-new")):
        assert seq in win and mode in win
    assert "function clearSearch(): bool" in explore
    assert "function focusSearch(): void" in explore
    assert '"Ctrl+F"' in explore and '"/"' in explore
    assert "function focusSearch(): void" in shortcuts


# --- 4. Tray, Clipboard, OSD & Idle Efficiency ------------------------------


def test_tray_chevron_checks_item_count_not_loader_children():
    tray = _read("modules/bar/components/Tray.qml")
    assert "Config.bar.tray.compact && (items?.count ?? 0) > 0" in tray
    assert "layout.children.length" not in tray


@NODE
def test_clipboard_primary_text_mime_empty_for_binary():
    out = _run_js("services/clipboard.js", """
        return {
            png: primaryTextMime(["image/png", "application/octet-stream"]),
            plain: primaryTextMime(["image/png", "text/plain;charset=utf-8"]),
            empty: primaryTextMime([])
        };
    """)
    assert out == {
        "png": "",
        "plain": "text/plain;charset=utf-8",
        "empty": "",
    }


def test_clipboard_service_and_item_delete_shortcuts():
    clip_svc = _read("services/Clipboard.qml")
    clip_item = _read("modules/launcher/items/ClipboardItem.qml")
    content = _read("modules/launcher/Content.qml")
    assert 'Model.primaryTextMime(list) === ""' in clip_svc
    assert "function removeSelf(): void" in clip_item
    assert "Keys.onDeletePressed" in clip_item
    assert "Clipboard.removeEntry(" in clip_item
    assert "Clipboard.clear()" in clip_item
    assert "Qt.Key_Delete" in content
    assert "Clipboard.clear()" in content


def test_osd_audio_mic_gated_to_focused_screen():
    osd = _read("modules/osd/Wrapper.qml")
    assert "Compositor.isScreenFocused(root.screen)" in osd
    assert "Quickshell.screens[0] === root.screen" in osd
    assert osd.count("if (root.isTargetScreen)") >= 4


def test_sysinfo_uptime_no_idle_timer_and_on_demand_refresh():
    sysinfo = _read("utils/SysInfo.qml")
    session = _read("modules/session/Content.qml")
    user = _read("modules/dashboard/dash/User.qml")
    assert "Timer {" not in sysinfo
    assert "interval: 15000" not in sysinfo
    assert "function refreshUptime(): void" in sysinfo
    assert "SysInfo.refreshUptime()" in session
    assert "SysInfo.refreshUptime()" in user
