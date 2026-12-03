"""Hover-resize, click-latch, and tooltip/popout stability regression tests.

Covers the P0 UX bug where switching tabs in hover-opened drawers (e.g.
Utilities Controls | Tools | Window), resizing bar popouts (Audio/Network/
Bluetooth/Calendar), or resizing tooltip targets drops hover and closes the
surface prematurely. Static contracts always run; behavioral tests execute in
real offscreen Quickshell (`qs`) and are skipped (never faked) if unavailable.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
QS = shutil.which("qs")
requires_qs = pytest.mark.skipif(
    not QS or shutil.which("dbus-run-session") is None,
    reason="NOT RUN: quickshell (qs) or dbus-run-session is not installed",
)


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


# ── Static contracts ──────────────────────────────────────────────────────────


def test_interactions_has_one_shot_resize_grace_and_click_latch():
    src = _read("modules/drawers/Interactions.qml")
    for sym in (
        "dashboardClickLatched",
        "utilitiesClickLatched",
        "popoutsClickLatched",
        "dashboardResizeGraceTimer",
        "dashboardLeaveTimer",
        "utilitiesResizeGraceTimer",
        "utilitiesLeaveTimer",
        "popoutsResizeGraceTimer",
        "osdResizeGraceTimer",
        "osdLeaveTimer",
        "noteDashboardInteraction",
        "noteUtilitiesInteraction",
        "notePopoutInteraction",
        "isTextInputFocused",
    ):
        assert sym in src, f"{sym} missing from Interactions.qml"
    # Every grace/debounce timer must be one-shot, idle-off, and stopped on teardown.
    assert "_stopAllHoverTimers()" in src
    assert "Component.onDestruction: _stopAllHoverTimers()" in src
    for timer_id in (
        "dashboardResizeGraceTimer",
        "dashboardLeaveTimer",
        "utilitiesResizeGraceTimer",
        "utilitiesLeaveTimer",
        "popoutsResizeGraceTimer",
        "osdResizeGraceTimer",
        "osdLeaveTimer",
    ):
        block = src.split(f"id: {timer_id}", 1)[1].split("}", 1)[0]
        assert "repeat: false" in block, timer_id
        assert "running: false" in block, timer_id


def test_utilities_header_is_top_anchored_and_tab_body_animates_smoothly():
    content = _read("modules/utilities/Content.qml")
    wrapper = _read("modules/utilities/Wrapper.qml")
    header_block = content.split("id: deckHeader", 1)[1].split("RowLayout {", 1)[0]
    assert "anchors.top: parent.top" in header_block
    assert "id: tabBody" in content
    assert "anchors.top: deckHeader.bottom" in content
    assert "Behavior on implicitHeight {" in content
    assert 'kind: "settle"' in content
    assert "FadeAnim {" in content
    assert "signal interacted()" in wrapper
    assert "root.interacted()" in wrapper


def test_tooltip_debounces_leaves_and_holds_during_target_resize():
    tip = _read("components/controls/Tooltip.qml")
    for sym in ("leaveTimer", "resizeGraceTimer", "_stopAllTimers()", "onWidthChanged", "onHeightChanged"):
        assert sym in tip, f"{sym} missing from Tooltip.qml"
    for timer_id in ("showTimer", "hideTimer", "leaveTimer", "resizeGraceTimer"):
        block = tip.split(f"id: {timer_id}", 1)[1].split("}", 1)[0]
        assert "repeat: false" in block, timer_id
        assert "running: false" in block, timer_id


def test_animated_bar_chart_does_not_reflow_bars_on_hover():
    chart = _read("components/widgets/AnimatedBarChart.qml")
    readout = chart.split("RowLayout {", 1)[1].split("StyledText {", 1)[0]
    assert "visible:" not in readout
    assert "opacity:" in readout
    assert "FadeAnim {" in readout


# ── Offscreen Quickshell behavioral tests ─────────────────────────────────────


def _run_qs_probe(tmp_path: Path, shell_qml: str, marker: str) -> dict:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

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
        "LIBGL_ALWAYS_SOFTWARE": "1",
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=90,
        env=env,
        cwd=tmp_path,
    )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    lines = [ln for ln in log.splitlines() if f"{marker} " in ln]
    assert lines, f"probe never reported {marker}:\n{log[-3000:]}"
    return json.loads(lines[-1].split(f"{marker} ", 1)[1])


@requires_qs
def test_utilities_tab_switch_resize_preserves_panel_and_header(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.drawers as Drawers
import qs.modules.utilities as Utilities
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    id: shell

    property var report: ({})
    property int step: 0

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
        reloadableId: "hoverStabilityVis"
    }

    Window {
        id: win
        width: 1280
        height: 800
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

    Timer {
        id: driver
        interval: 250
        running: true
        onTriggered: {
            if (shell.step === 0) {
                Config.utilities.enabled = true;
                panels.utilities.setActiveTab("controls");
                // Open utilities by bottom-edge hover (pointer inside utilities area).
                vis.utilities = true;
                interactions.utilitiesHoverInside = true;
                interactions.utilitiesShortcutActive = false;
                shell.step = 1;
                driver.interval = 450;
                driver.restart();
            } else if (shell.step === 1) {
                shell.report.controlsHeight = panels.utilities.height;
                const loader = panels.utilities.children[0];
                const deckHdr = loader && loader.item ? loader.item.children[0] : null;
                shell.report.controlsHeaderY = deckHdr ? deckHdr.y : -1;
                // Simulate user clicking Tools tab near the top of the drawer,
                // then immediately switching to the shorter Window tab while
                // the panel shrinks out from under the pointer.
                interactions.noteUtilitiesInteraction();
                panels.utilities.setActiveTab("tools");
                shell.step = 2;
                driver.interval = 90;
                driver.restart();
            } else if (shell.step === 2) {
                shell.report.toolsMidHeight = panels.utilities.height;
                interactions.noteUtilitiesInteraction();
                panels.utilities.setActiveTab("window");
                // Simulate Wayland pointer leave because panel shrunk below cursor.
                interactions.handlePointerLeave();
                shell.step = 3;
                driver.interval = 850;
                driver.restart();
            } else if (shell.step === 3) {
                const loader2 = panels.utilities.children[0];
                const deckHdr2 = loader2 && loader2.item ? loader2.item.children[0] : null;
                shell.report.windowHeaderY = deckHdr2 ? deckHdr2.y : -1;
                shell.report.windowHeightAfterGrace = panels.utilities.height;
                shell.report.stillOpenAfterShrink = vis.utilities;
                shell.report.latchedAfterShrink = interactions.utilitiesClickLatched;
                shell.report.keyboardIntentAfterShrink = interactions.utilitiesKeyboardIntent;
                // Simulate pointer visiting the settled Window panel, then intentionally leaving.
                interactions.utilitiesPointerVisitedAfterGrace = true;
                interactions.handlePointerLeave();
                shell.report.stillOpenImmediatelyOnLeave = vis.utilities;
                shell.step = 4;
                driver.interval = 300;
                driver.restart();
            } else if (shell.step === 4) {
                shell.report.closedAfterLeaveDebounce = !vis.utilities;
                shell.report.latchClearedOnClose = !interactions.utilitiesClickLatched && !interactions.utilitiesKeyboardIntent;
                console.log("HOVER_UTIL " + JSON.stringify(shell.report));
                Qt.quit();
            }
        }
    }
}
"""
    rep = _run_qs_probe(tmp_path / "util", shell_qml, "HOVER_UTIL")
    assert rep["controlsHeaderY"] == 0 and rep["windowHeaderY"] == 0, rep
    assert rep["controlsHeight"] > rep["windowHeightAfterGrace"], rep
    assert rep["stillOpenAfterShrink"] is True, rep
    assert rep["latchedAfterShrink"] is True, rep
    assert rep["keyboardIntentAfterShrink"] is True, rep
    assert rep["stillOpenImmediatelyOnLeave"] is True, rep
    assert rep["closedAfterLeaveDebounce"] is True, rep
    assert rep["latchClearedOnClose"] is True, rep


@requires_qs
def test_popout_resize_and_click_latch_holds_open(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.drawers as Drawers
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    id: shell

    property var report: ({})
    property int step: 0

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
        reloadableId: "hoverPopoutVis"
    }

    Window {
        id: win
        width: 1280
        height: 800
        visible: true

        Item {
            id: barMock
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 40
            readonly property var specs: []
            readonly property int marginLeft: 0
            readonly property int marginRight: 0
            readonly property int marginTop: 0
            readonly property int marginBottom: 40
            readonly property var visualRects: []
            property bool isHovered: false
            readonly property bool shouldBeVisible: true
            readonly property Item primary: null
            readonly property var surfaceOwner: ({
                edge: "bottom",
                style: "attached",
                thickness: 40,
                margin: 0,
                floating: false,
                clear: false,
                item: barMock
            })
            Item { id: trigger; x: 600; y: 4; width: 32; height: 32 }
            function containsVisualPoint(x, y) { return y >= barMock.y; }
            function checkPopout(x, y) {}
            function closeTray() {}
            function handleWheel(x, y, d) {}
            function barAt(x, y) { return null; }
            function openOn(edge) { return false; }
            function filletOn(edge) { return 0; }
            function filletRule(edge) { return 0; }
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

    Timer {
        id: driver
        interval: 200
        running: true
        onTriggered: {
            if (shell.step === 0) {
                panels.popouts.openFor("audio", trigger, barMock.surfaceOwner, "hover");
                shell.step = 1;
                driver.interval = 220;
                driver.restart();
            } else if (shell.step === 1) {
                shell.report.openedByHover = panels.popouts.hasCurrent && panels.popouts.intent === "hover";
                // Simulate clicking inside hover-opened popout (e.g. Audio Inputs/Apps tab)
                // followed by a shrink & synthetic leave.
                interactions.notePopoutInteraction();
                panels.popouts.preferredHeight = 140;
                interactions.handlePointerLeave();
                shell.step = 2;
                driver.interval = 800;
                driver.restart();
            } else if (shell.step === 2) {
                shell.report.stillOpenAfterResize = panels.popouts.hasCurrent;
                shell.report.clickLatched = interactions.popoutsClickLatched;
                panels.popouts.close();
                shell.report.closedImmediately = !panels.popouts.hasCurrent;
                shell.report.latchCleared = !interactions.popoutsClickLatched && !panels.popouts.keyboardIntent;
                console.log("HOVER_POPO " + JSON.stringify(shell.report));
                Qt.quit();
            }
        }
    }
}
"""
    rep = _run_qs_probe(tmp_path / "popo", shell_qml, "HOVER_POPO")
    assert rep["openedByHover"] is True, rep
    assert rep["stillOpenAfterResize"] is True, rep
    assert rep["clickLatched"] is True, rep
    assert rep["closedImmediately"] is True, rep
    assert rep["latchCleared"] is True, rep


@requires_qs
def test_tooltip_holds_across_target_resize(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.components.controls

ShellRoot {
    id: shell

    property var report: ({})
    property int step: 0

    Window {
        id: win
        width: 400
        height: 300
        visible: true

        Rectangle {
            id: btn
            x: 120
            y: 120
            width: 140
            height: 36
        }

        Tooltip {
            id: tip
            target: btn
            text: "Quick toggle"
            delay: 30
        }
    }

    Timer {
        id: driver
        interval: 80
        running: true
        onTriggered: {
            if (shell.step === 0) {
                tip.tooltipVisible = true;
                shell.report.initiallyShown = tip.tooltipVisible;
                // Trigger target resize while tooltip is shown.
                btn.width = 64;
                shell.report.graceActiveOnResize = tip.resizeGraceActive;
                // Simulate transient leave while resizing.
                tip.handleHoverChanged(false);
                shell.report.stillVisibleDuringResize = tip.tooltipVisible;
                shell.step = 1;
                driver.interval = 750;
                driver.restart();
            } else if (shell.step === 1) {
                shell.report.hiddenAfterGraceAndLeave = !tip.tooltipVisible;
                console.log("HOVER_TIP " + JSON.stringify(shell.report));
                Qt.quit();
            }
        }
    }
}
"""
    rep = _run_qs_probe(tmp_path / "tip", shell_qml, "HOVER_TIP")
    assert rep["initiallyShown"] is True, rep
    assert rep["graceActiveOnResize"] is True, rep
    assert rep["stillVisibleDuringResize"] is True, rep
    assert rep["hiddenAfterGraceAndLeave"] is True, rep


@requires_qs
def test_dashboard_tab_switch_resize_holds_hover(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.drawers as Drawers

ShellRoot {
    id: shell

    property var report: ({})
    property int step: 0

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
        reloadableId: "hoverDashVis"
    }

    Window {
        id: win
        width: 1280
        height: 800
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

    Timer {
        id: driver
        interval: 250
        running: true
        onTriggered: {
            if (shell.step === 0) {
                Config.dashboard.enabled = true;
                Config.dashboard.showOnHover = true;
                vis.dashboard = true;
                interactions.dashboardHoverInside = true;
                interactions.dashboardShortcutActive = false;
                shell.step = 1;
                driver.interval = 450;
                driver.restart();
            } else if (shell.step === 1) {
                interactions.noteDashboardInteraction();
                panels.dashboard.dashState.currentTab = 2;
                panels.dashboard.dashState.currentTabKey = "performance";
                shell.step = 2;
                driver.interval = 120;
                driver.restart();
            } else if (shell.step === 2) {
                interactions.noteDashboardInteraction();
                panels.dashboard.dashState.currentTab = 0;
                panels.dashboard.dashState.currentTabKey = "dash";
                interactions.handlePointerLeave();
                shell.step = 3;
                driver.interval = 850;
                driver.restart();
            } else if (shell.step === 3) {
                shell.report.stillOpenAfterTabShrink = vis.dashboard;
                shell.report.latched = interactions.dashboardClickLatched;
                vis.dashboard = false;
                shell.report.closedImmediately = !vis.dashboard;
                shell.report.latchCleared = !interactions.dashboardClickLatched && !interactions.dashboardKeyboardIntent;
                console.log("HOVER_DASH " + JSON.stringify(shell.report));
                Qt.quit();
            }
        }
    }
}
"""
    rep = _run_qs_probe(tmp_path / "dash", shell_qml, "HOVER_DASH")
    assert rep["stillOpenAfterTabShrink"] is True, rep
    assert rep["latched"] is True, rep
    assert rep["closedImmediately"] is True, rep
    assert rep["latchCleared"] is True, rep


def test_interactions_uses_hoverhandler_and_wrapper_avoids_startup_race():
    inter = _read("modules/drawers/Interactions.qml")
    assert "HoverHandler {" in inter
    assert "id: pointerTracker" in inter
    assert "PointerDevice.Mouse | PointerDevice.TouchPad" in inter
    assert "root.containsMouse" not in inter
    assert "root.mouseX" not in inter
    assert "root.mouseY" not in inter
    assert "onContainsMouseChanged" not in inter
    assert "panel === panels.dashboard ? 720 : 0" in inter

    wrapper = _read("modules/dashboard/Wrapper.qml")
    assert "onContentHeightChanged" not in wrapper
    assert "cachedContentWidth" in wrapper
    assert "interval: Appearance.anim.durations.scan" not in wrapper
    assert "active: (root.visibilities.dashboard && Config.dashboard.enabled) || root.visible" in wrapper

    drawers = _read("modules/drawers/Drawers.qml")
    assert "readonly property int dragMaskPadding: 0" in drawers

    toasts = _read("modules/utilities/toasts/Toasts.qml")
    assert "visible: height > 0" in toasts
    assert "Math.max(0, h)" in toasts


@requires_qs
def test_dashboard_hover_cycles_and_empty_toasts_stability(tmp_path):
    shell_qml = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.drawers as Drawers
import qs.modules.utilities.toasts as Toasts

ShellRoot {
    id: shell

    property var report: ({
        cyclesCompleted: 0,
        prematureCloses: 0,
        cachedWidths: [],
        toastsEmptyHeight: -1,
        toastsEmptyVisible: true,
        closedCenterHit: false,
        closedEdgeMiss: true
    })
    property int cycle: 0
    property int phase: 0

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
        reloadableId: "hoverCyclesVis"
    }

    Window {
        id: win
        width: 1280
        height: 800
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

        Toasts.Toasts {
            id: emptyToasts
        }
    }

    Timer {
        id: driver
        interval: 180
        running: true
        onTriggered: {
            if (shell.cycle === 0 && shell.phase === 0) {
                Config.dashboard.enabled = true;
                Config.dashboard.showOnHover = true;
                shell.report.toastsEmptyHeight = emptyToasts.height;
                shell.report.toastsEmptyVisible = emptyToasts.visible;
                shell.report.closedCenterHit = interactions.inTopPanel(panels.dashboard, 640, 0);
                shell.report.closedEdgeMiss = interactions.inTopPanel(panels.dashboard, 50, 0);
                shell.phase = 1;
            }
            if (shell.phase === 1) {
                // Hover in along top edge
                interactions._updateHoverAt(640, 0);
                shell.phase = 2;
                driver.interval = 320;
                driver.restart();
            } else if (shell.phase === 2) {
                // Verify dashboard opened and remained stable even past leave-timer interval (220ms)
                if (!vis.dashboard)
                    shell.report.prematureCloses++;
                // Switch tab inside dashboard and keep pointer inside past the 500ms resize grace
                const targetTab = (shell.cycle % 2 === 0) ? 2 : 0;
                panels.dashboard.dashState.currentTab = targetTab;
                panels.dashboard.dashState.currentTabKey = targetTab === 2 ? "performance" : "dash";
                shell.phase = 3;
                driver.interval = 560;
                driver.restart();
            } else if (shell.phase === 3) {
                if (!vis.dashboard)
                    shell.report.prematureCloses++;
                // Pointer still inside panel after resize grace marks post-grace presence, then moves out
                interactions._updateHoverAt(640, 100);
                shell.report.cachedWidths.push(Math.round(panels.dashboard.cachedContentWidth));
                // Hover out (well outside centered dashboard horizontally & vertically)
                interactions._updateHoverAt(10, 780);
                interactions.handlePointerLeave();
                shell.phase = 4;
                driver.interval = 850;
                driver.restart();
            } else if (shell.phase === 4) {
                if (!vis.dashboard) {
                    shell.report.cyclesCompleted++;
                } else {
                    shell.report.stuckDebug = {
                        cycle: shell.cycle,
                        h: panels.dashboard.height,
                        shortcut: interactions.dashboardShortcutActive,
                        latch: interactions.dashboardClickLatched,
                        visited: interactions.dashboardPointerVisitedAfterGrace,
                        inside: interactions.dashboardHoverInside,
                        focus: interactions.isTextInputFocused(panels.dashboard)
                    };
                }
                shell.cycle++;
                if (shell.cycle < 5) {
                    shell.phase = 1;
                    driver.interval = 60;
                    driver.restart();
                } else {
                    console.log("HOVER_CYCLES " + JSON.stringify(shell.report));
                    Qt.quit();
                }
            }
        }
    }
}
"""
    rep = _run_qs_probe(tmp_path / "cycles", shell_qml, "HOVER_CYCLES")
    assert rep["toastsEmptyHeight"] == 0, rep
    assert rep["toastsEmptyVisible"] is False, rep
    assert rep["closedCenterHit"] is True, rep
    assert rep["closedEdgeMiss"] is False, rep
    assert rep["prematureCloses"] == 0, rep
    assert rep["cyclesCompleted"] == 5, rep
    assert all(w >= 720 for w in rep["cachedWidths"]), rep
