"""Adversarial offscreen regression tests for direct bar UX & extensions island."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

import pluginkit_harness as pk_harness
from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs
from signal_tokens import built_in_themes


def _prep_shell(tmp_path: Path) -> tuple[Path, Path, Path]:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero/plugins", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())
    theme = built_in_themes()["hornero-signal-night"]
    (xdg / "state/hornero/signal/scheme.json").write_text(
        json.dumps(
            {
                "schemaVersion": 2,
                "id": theme["id"],
                "mode": theme["mode"],
                "palette": theme["palette"],
                "terminal": theme["terminal"],
            }
        )
    )
    bindir = tmp_path / "bin"
    bindir.mkdir(exist_ok=True)
    return root, xdg, bindir


def _run_qs(root: Path, xdg: Path, bindir: Path, tmp_path: Path, harness_qml: str, marker: str) -> tuple[dict, str]:
    (root / "shell.qml").write_text(harness_qml)
    env = {
        "PATH": f"{bindir}:{os.environ['PATH']}",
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
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin/qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=90,
        env=env,
        cwd=tmp_path,
    )
    out = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in out.splitlines() if f"{marker} " in ln]
    assert lines, f"Harness produced no {marker}:\n{out[-2500:]}"
    return json.loads(lines[-1].split(f"{marker} ", 1)[1]), out


def _make_bar_plugin(plugins_dir: Path, idx: int) -> str:
    pid = f"adv-ext-{idx:02d}"
    d = plugins_dir / pid
    d.mkdir(parents=True, exist_ok=True)
    (d / "manifest.json").write_text(
        json.dumps(
            {
                "schemaVersion": 3,
                "id": pid,
                "name": pid,
                "version": "1.0.0",
                "description": "Adversarial bar extension fixture",
                "entrypoint": "Main.qml",
                "placement": "bar",
                "files": ["Main.qml"],
                "surfaces": {"bar": {"entrypoint": "Main.qml", "section": "end"}},
            }
        )
    )
    (d / "Main.qml").write_text(
        "import QtQuick\n"
        "import Hornero.PluginKit\n"
        "Item {\n"
        "    id: root\n"
        "    implicitWidth: 28\n"
        "    implicitHeight: 28\n"
        "    Rectangle { anchors.fill: parent; color: '#3a7' }\n"
        "    UiPopover {\n"
        "        id: pop\n"
        "        target: root\n"
        f'        UiText {{ text: "Popover {idx}" }}\n'
        "    }\n"
        "}\n"
    )
    return pid


@requires_qs
@pytest.mark.parametrize(
    ("edge", "compact_cfg", "bg_cfg"),
    [
        ("left", True, False),
        ("left", False, True),
        ("right", False, False),
        ("top", True, False),
        ("top", False, True),
        ("bottom", False, False),
    ],
)
def test_extensions_island_never_overlaps_expand_icon_and_scroll_hit_tests(
    tmp_path: Path, edge: str, compact_cfg: bool, bg_cfg: bool
):
    root, xdg, bindir = _prep_shell(tmp_path)
    ids = [_make_bar_plugin(xdg / "data/hornero/plugins", i) for i in range(8)]
    cfg = json.loads((ROOT / "config/shell.default.json").read_text())
    cfg["bar"]["extensions"]["compact"] = compact_cfg
    cfg["bar"]["extensions"]["background"] = bg_cfg
    cfg["bar"]["extensions"]["islandBudget"] = 10
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg))

    listing = json.dumps(
        [{"id": i, "name": i, "version": "1.0.0", "installed": True, "enabled": True, "trust": "official"} for i in ids]
    )
    payload = json.dumps({"command": "plugin list", "ok": True, "message": "8", "data": {"plugins": listing}})
    ctl = bindir / "horneroctl"
    ctl.write_text(
        '#!/bin/sh\nif [ "$1 $2" = "plugin list" ]; then\n'
        f"cat <<'JSON'\n{payload}\nJSON\nexit 0\nfi\nexit 0\n"
    )
    ctl.chmod(0o755)

    vertical = edge in ("left", "right")
    sw, sh = 1280, 800
    harness = f"""import QtQuick
import Quickshell
import qs.modules.plugins
import qs.modules.bar as BarMod
import qs.modules.bar.components as BarComp
import qs.modules.bar.popouts as BarPopouts

ShellRoot {{
    id: shell
    PluginHost {{}}

    readonly property var testSpec: ({{
        edge: {json.dumps(edge)},
        style: "attached",
        backdrop: "solid",
        reserve: false,
        margin: 0,
        thickness: 40,
        radius: 0,
        density: "values",
        groups: {{
            start: [{{ id: "logo", enabled: true, options: ({{}}) }}],
            center: [],
            end: [
                {{ id: "clock", enabled: true, options: ({{}}) }},
                {{ id: "extensions", enabled: true, options: ({{}}) }}
            ]
        }}
    }})

    Window {{
        visible: true
        width: {sw}
        height: {sh}

        BarPopouts.Wrapper {{
            id: popouts
            screen: Quickshell.screens[0]
            bounds: Qt.rect(0, 0, {sw}, {sh})
            reserved: ({{ top: 0, bottom: 0, left: 0, right: 0 }})
        }}

        BarMod.Bar {{
            id: bar
            x: {f"({sw} - 40)" if edge == "right" else "0"}
            y: {f"({sh} - 40)" if edge == "bottom" else "0"}
            width: {40 if vertical else sw}
            height: {sh if vertical else 40}
            screen: Quickshell.screens[0]
            visibilities: null
            popouts: popouts
            spec: shell.testSpec
        }}

        BarComp.ExtensionsIsland {{
            id: standaloneIsland
            x: 100
            y: 100
            screen: Quickshell.screens[0]
            vertical: {json.dumps(vertical)}
            barEdge: {json.dumps(edge)}
            hostEdge: {json.dumps(edge)}
            hostScreenName: "standalone"
            maxMain: 140
            expanded: false
        }}
    }}

    function findClip(rootItem) {{
        for (let i = 0; i < rootItem.children.length; i++) {{
            const c = rootItem.children[i];
            if (c && c.clip === true && !(c instanceof Flickable)) return c;
        }}
        return null;
    }}

    function collectLoaders(rootItem, out) {{
        if (!rootItem) return;
        if ("hostRegisterPopout" in rootItem) out.push(rootItem);
        for (let i = 0; i < rootItem.children.length; i++)
            collectLoaders(rootItem.children[i], out);
    }}

    function measure(isl) {{
        const clip = findClip(isl);
        const exp = isl.expandIcon;
        const cr = clip ? clip.mapToItem(isl, 0, 0) : {{x: -1, y: -1}};
        const er = exp ? exp.mapToItem(isl, 0, 0) : {{x: -1, y: -1}};
        return {{
            compact: isl.compact,
            crowded: isl.crowded,
            expanded: isl.expanded,
            count: isl.count,
            scrollable: isl.scrollable,
            clipRect: clip ? [cr.x, cr.y, clip.width, clip.height] : null,
            expandRect: exp ? [er.x, er.y, exp.width, exp.height, exp.active] : null
        }};
    }}

    property var snapshots: ({{}})

    Timer {{
        interval: 2200
        running: true
        onTriggered: {{
            let barIsland = null;
            for (const g of bar.allGroups()) {{
                for (const c of g.layout.children) {{
                    const isl = bar.extensionIslandOf(c);
                    if (isl) {{ barIsland = isl; break; }}
                }}
            }}
            snapshots.collapsed = measure(standaloneIsland);
            standaloneIsland.expanded = true;
            if (barIsland) barIsland.expanded = true;
            midTimer.barIsland = barIsland;
            midTimer.start();
        }}
    }}

    Timer {{
        id: midTimer
        property var barIsland: null
        interval: 60
        running: false
        onTriggered: {{
            snapshots.midExpand = measure(standaloneIsland);
            settledTimer.barIsland = barIsland;
            settledTimer.start();
        }}
    }}

    Timer {{
        id: settledTimer
        property var barIsland: null
        interval: 650
        running: false
        onTriggered: {{
            snapshots.expanded = measure(standaloneIsland);
            if (barIsland) barIsland.maxMain = 140;
            scrollTimer.barIsland = barIsland;
            scrollTimer.start();
        }}
    }}

    Timer {{
        id: scrollTimer
        property var barIsland: null
        interval: 400
        running: false
        onTriggered: {{
            snapshots.barClamped = barIsland ? measure(barIsland) : null;
            if (barIsland) {{
                barIsland.scrollBy(Qt.point(-240, -240));
                barIsland.scrollBy(Qt.point(-240, -240));
                const expPt = barIsland.expandIcon.mapToItem(bar, barIsland.expandIcon.width / 2, barIsland.expandIcon.height / 2);
                const hitOnExpand = bar.pluginLoaderAt(barIsland, expPt.x, expPt.y);

                const loaders = [];
                collectLoaders(barIsland, loaders);
                const clip = findClip(barIsland);
                const clipTL = clip.mapToItem(bar, 0, 0);
                const offHits = [];
                const visibleHits = [];
                for (let i = 0; i < loaders.length; i++) {{
                    const l = loaders[i];
                    const lp = l.mapToItem(bar, l.width / 2, l.height / 2);
                    const inClip = lp.x >= clipTL.x && lp.x <= clipTL.x + clip.width && lp.y >= clipTL.y && lp.y <= clipTL.y + clip.height;
                    const hit = bar.pluginLoaderAt(barIsland, lp.x, lp.y);
                    if (!inClip) offHits.push(hit ? hit.modelData.id : null);
                    else visibleHits.push({{ want: l.modelData.id, got: hit ? hit.modelData.id : null }});
                }}

                let clockEntry = null;
                for (const g of bar.allGroups())
                    for (const c of g.layout.children)
                        if (c.id === "clock") clockEntry = c;
                const cp = clockEntry.mapToItem(bar, clockEntry.width / 2, clockEntry.height / 2);
                bar.checkPopoutAt(cp.x, cp.y);
                const expandedAfterClock = barIsland.expanded;

                barIsland.expanded = true;
                bar.closeTray();
                const expandedAfterCloseTray = barIsland.expanded;

                snapshots.hitTest = {{
                    hitOnExpand: hitOnExpand ? hitOnExpand.modelData.id : null,
                    offHits: offHits,
                    visibleHits: visibleHits,
                    expandedAfterClock: expandedAfterClock,
                    expandedAfterCloseTray: expandedAfterCloseTray
                }};
            }}
            console.log("EXT_ADV " + JSON.stringify(snapshots));
            Qt.quit();
        }}
    }}
}}
"""
    data, _ = _run_qs(root, xdg, bindir, tmp_path, harness, "EXT_ADV")
    for phase in ("collapsed", "midExpand", "expanded", "barClamped"):
        s = data[phase]
        cr, er = s["clipRect"], s["expandRect"]
        assert er[4] is True and s["count"] == 8 and s["compact"] is True
        if vertical:
            assert cr[1] + cr[3] <= er[1] + 0.01, (phase, cr, er)
        else:
            assert cr[0] + cr[2] <= er[0] + 0.01, (phase, cr, er)
    ht = data["hitTest"]
    assert ht["hitOnExpand"] is None
    assert ht["offHits"] and all(h is None for h in ht["offHits"]), ht["offHits"]
    assert ht["visibleHits"] and all(v["want"] == v["got"] for v in ht["visibleHits"]), ht["visibleHits"]
    assert ht["expandedAfterClock"] is False
    assert ht["expandedAfterCloseTray"] is False


@requires_qs
def test_extensions_island_collapsed_does_not_scroll_or_consume_wheel(tmp_path: Path):
    """Regression: a collapsed compact ExtensionsIsland has layoutFlick.height === 0,
    so scrollBy() must NOT consume wheel events or pre-scroll before expansion."""
    root, xdg, bindir = _prep_shell(tmp_path)
    ids = [_make_bar_plugin(xdg / "data/hornero/plugins", i) for i in range(8)]
    listing = json.dumps(
        [{"id": i, "name": i, "version": "1.0.0", "installed": True, "enabled": True, "trust": "official"} for i in ids]
    )
    payload = json.dumps({"command": "plugin list", "ok": True, "message": "8", "data": {"plugins": listing}})
    ctl = bindir / "horneroctl"
    ctl.write_text(
        '#!/bin/sh\nif [ "$1 $2" = "plugin list" ]; then\n'
        f"cat <<'JSON'\n{payload}\nJSON\nexit 0\nfi\nexit 0\n"
    )
    ctl.chmod(0o755)
    cfg = json.loads((ROOT / "config/shell.default.json").read_text())
    cfg["bar"]["extensions"]["compact"] = True
    (xdg / "config/hornero/shell.json").write_text(json.dumps(cfg))

    harness = """import QtQuick
import Quickshell
import qs.modules.plugins
import qs.modules.bar.components as BarComp

ShellRoot {
    PluginHost {}
    Window {
        visible: true
        width: 300
        height: 400
        BarComp.ExtensionsIsland {
            id: isl
            x: 20; y: 20
            screen: Quickshell.screens[0]
            vertical: true
            barEdge: "left"
            hostEdge: "left"
            maxMain: 140
            expanded: false
        }
    }
    function findFlick(item) {
        if (!item) return null;
        if (item instanceof Flickable) return item;
        for (let i = 0; i < item.children.length; i++) {
            const f = findFlick(item.children[i]);
            if (f) return f;
        }
        return null;
    }
    Timer {
        interval: 2000
        running: true
        onTriggered: {
            const consumed = isl.scrollBy(Qt.point(0, -120));
            const flick = findFlick(isl);
            console.log("COLLAPSED_SCROLL " + JSON.stringify({
                consumed: consumed,
                contentY: flick ? flick.contentY : -1
            }));
            Qt.quit();
        }
    }
}
"""
    data, _ = _run_qs(root, xdg, bindir, tmp_path, harness, "COLLAPSED_SCROLL")
    assert data["consumed"] is False, data
    assert data["contentY"] == 0, data


@requires_qs
def test_active_window_capabilities_and_close_arm_timeout(tmp_path: Path):
    """ActiveWindow.qml must show Float/Fullscreen/Close on both Niri and Hyprland
    capabilities, reset closeArmed on window change, AND reset closeArmed on timeout."""
    root, xdg, bindir = _prep_shell(tmp_path)
    (root / "services/Compositor.qml").write_text(
        """pragma Singleton
import QtQuick
QtObject {
    id: root
    property string backendId: "niri"
    property bool isNiri: backendId === "niri"
    property bool isHyprland: backendId === "hyprland"
    property var activeWindow: ({ id: 1, title: "Term", app_id: "foot" })
    readonly property string activeWindowTitle: activeWindow ? activeWindow.title : ""
    readonly property string activeWindowAppId: activeWindow ? activeWindow.app_id : ""
    readonly property var activeWindowWayland: null
    readonly property string focusedOutputName: "HDMI-A-1"
    readonly property bool capsLock: false
    readonly property bool numLock: false
    readonly property bool hasScreencastSession: false
    readonly property bool hasActiveScreencast: false
    readonly property string keyboardLayoutName: "English"
    readonly property string keyboardLayoutShort: "EN"
    readonly property bool keyboardLayoutIsDefault: true
    property var calls: []
    function supports(cap) {
        if (cap === "nativeWindowThumbnails") return isHyprland;
        return cap === "windowFloatingToggle" || cap === "fullscreen" || cap === "windowClose";
    }
    function toggleWindowFloating(w) { calls.push("float:" + (w ? w.id : "null")); return true; }
    function toggleFullscreen() { calls.push("fullscreen"); return true; }
    function closeWindowFor(w) { calls.push("close:" + (w ? w.id : "null")); return true; }
    function hasFullscreenOnFocusedOutput() { return false; }
    function hasFullscreenOnScreen() { return false; }
    function workspacesForScreen() { return []; }
    function allWindowSummaries() { return []; }
}
"""
    )
    harness = """import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    Window {
        id: win
        visible: true
        width: 500
        height: 400
        Item { id: fakeWrapper; function detach(m) {} function close() {} }
        BarPopouts.ActiveWindow { id: aw; wrapper: fakeWrapper; x: 10; y: 10 }
        TestCase { id: tc; name: "AWProbe"; when: false }
    }
    function findBtn(label) {
        const stack = [aw];
        while (stack.length) {
            const it = stack.pop();
            if (!it) continue;
            if (it.text === label) return it;
            for (const c of it.children) stack.push(c);
        }
        return null;
    }
    property var report: ({})
    Timer {
        interval: 400
        running: true
        onTriggered: {
            win.requestActivate();
            const fBtn = findBtn("Float");
            const fsBtn = findBtn("Fullscreen");
            const cBtn = findBtn("Close");
            report.niri = { f: fBtn.visible, fs: fsBtn.visible, c: cBtn.visible };
            tc.mouseClick(cBtn, cBtn.width / 2, cBtn.height / 2);
            report.armed1 = aw.closeArmed;
            Compositor.activeWindow = ({ id: 2, title: "Browser", app_id: "firefox" });
            report.afterWinChange = aw.closeArmed;
            Compositor.backendId = "hyprland";
            report.hypr = { f: fBtn.visible, fs: fsBtn.visible, c: cBtn.visible };
            tc.mouseClick(cBtn, cBtn.width / 2, cBtn.height / 2);
            report.armed2 = aw.closeArmed;
            waitTimer.start();
        }
    }
    Timer {
        id: waitTimer
        interval: 4500
        running: false
        onTriggered: {
            report.afterTimeout = aw.closeArmed;
            console.log("AW_ADV " + JSON.stringify(report));
            Qt.quit();
        }
    }
}
"""
    data, _ = _run_qs(root, xdg, bindir, tmp_path, harness, "AW_ADV")
    assert data["niri"] == {"f": True, "fs": True, "c": True}
    assert data["hypr"] == {"f": True, "fs": True, "c": True}
    assert data["armed1"] is True
    assert data["afterWinChange"] is False
    assert data["armed2"] is True
    assert data["afterTimeout"] is False, "ActiveWindow.closeArmed never timed out after 4.5s"


@requires_qs
def test_dash_weather_has_no_undefined_layout_anchors_warnings(tmp_path: Path):
    """dash/Weather.qml must not place anchored Interactive inside RowLayout."""
    root, xdg, bindir = _prep_shell(tmp_path)
    harness = """import QtQuick
import Quickshell
import qs.modules.dashboard.dash as Dash

ShellRoot {
    Window {
        visible: true
        width: 480
        height: 400
        Dash.Weather { strip: true; x: 10; y: 10; width: 360 }
        Dash.Weather { strip: false; x: 10; y: 80; width: 360 }
    }
    Timer {
        interval: 500
        running: true
        onTriggered: {
            console.log("DASH_WEATHER_OK {}");
            Qt.quit();
        }
    }
}
"""
    _, out = _run_qs(root, xdg, bindir, tmp_path, harness, "DASH_WEATHER_OK")
    anchor_warns = [ln for ln in out.splitlines() if "Detected anchors on an item that is managed by a layout" in ln]
    assert anchor_warns == [], anchor_warns


@requires_qs
def test_audio_eq_non_optimistic_and_reactive_switch_offscreen(tmp_path: Path):
    """Audio.qml eqForced must not flip before eqMutProc confirms success, and
    eqSwitch must keep its reactive binding to eqSwitchState across toggles."""
    root, xdg, bindir = _prep_shell(tmp_path)
    ctl = bindir / "horneroctl"
    ctl.write_text(
        """#!/bin/sh
if [ "$1 $2 $3 $4" = "--json audio eq status" ]; then
  echo '{"command":"audio eq status","ok":true,"message":"ok","data":{"available":true,"backend":"pipewire-filter-chain","enabled":true,"active":false,"dropin_present":true,"restart_required":false,"preset":"warm","bands":[0,0,0,0,0,0,0,0,0,0],"forced":false,"studio_bypass":true,"studio_reason":"studio"}}'
  exit 0
fi
if [ "$1 $2 $3" = "--json audio eq" ]; then
  sleep 0.3
  echo '{"command":"audio eq","ok":false,"message":"refused by probe","data":{"error":"refused"}}'
  exit 1
fi
exit 0
"""
    )
    ctl.chmod(0o755)
    (root / "services/Audio.qml").write_text(
        """pragma Singleton
import QtQuick
QtObject {
    property var sink: QtObject {
        property int id: 1
        property string description: "Monitor"
        property string nickname: ""
        property string name: "mon"
        property bool ready: true
        property var audio: QtObject { property bool muted: false; property real volume: 0.5 }
    }
    property var source: null
    property var sinks: [sink]
    property var sources: []
    property var streams: []
    readonly property bool muted: false
    readonly property real volume: 0.5
    readonly property bool sourceMuted: false
    readonly property real sourceVolume: 0
    readonly property var cava: QtObject { property var values: [0, 0, 0] }
    function setVolume(v) {}
    function incrementVolume() {}
    function decrementVolume() {}
    function setSourceVolume() {}
    function incrementSourceVolume() {}
    function decrementSourceVolume() {}
    function setAudioSink() {}
    function setAudioSource() {}
    function getStreamName() { return ""; }
    function getStreamMuted() { return false; }
}
"""
    )
    harness = """import QtQuick
import QtTest
import Quickshell
import qs.modules.bar.popouts as BarPopouts

ShellRoot {
    Window {
        id: win
        visible: true
        width: 1200
        height: 800
        Rectangle { id: slab; width: 1200; height: 40; Rectangle { id: trig; x: 800; y: 6; width: 28; height: 28; property int audioTab: 1 } }
        BarPopouts.Wrapper {
            id: popouts
            screen: Quickshell.screens[0]
            bounds: Qt.rect(0, 0, 1200, 800)
            reserved: ({ top: 40, bottom: 0, left: 0, right: 0 })
        }
        TestCase { id: tc; name: "AudioEqAdv"; when: false }
    }
    function findSwitch(rootItem) {
        if (!rootItem) return null;
        if (rootItem.Accessible && rootItem.Accessible.name === "Toggle PipeWire equalizer") return rootItem;
        for (const c of rootItem.children) {
            const r = findSwitch(c);
            if (r) return r;
        }
        return null;
    }
    property var report: ({})
    Timer {
        interval: 400
        running: true
        onTriggered: {
            win.requestActivate();
            popouts.openFor("audio", trig, ({ edge: "top", style: "attached", thickness: 40, margin: 0, floating: false, clear: false, item: slab }), "click");
            step2.start();
        }
    }
    Timer {
        id: step2
        interval: 700
        running: false
        onTriggered: {
            const p = popouts.current;
            report.activeTab = p.activeTab;
            p.toggleStudioOverride();
            report.eqForcedMidFlight = p.eqForced;
            step3.p = p;
            step3.start();
        }
    }
    Timer {
        id: step3
        property var p: null
        interval: 500
        running: false
        onTriggered: {
            report.eqForcedAfterFail = p.eqForced;
            p.eqStudioBypass = false;
            p.eqStudioReason = "";
            const sw = findSwitch(p);
            tc.mouseClick(sw, sw.width / 2, sw.height / 2);
            step4.p = p;
            step4.sw = sw;
            step4.start();
        }
    }
    Timer {
        id: step4
        property var p: null
        property var sw: null
        interval: 500
        running: false
        onTriggered: {
            report.swCheckedAfterFail = sw.checked;
            p.eqEnabled = false;
            report.swCheckedAfterExtFalse = sw.checked;
            p.eqEnabled = true;
            report.swCheckedAfterExtTrue = sw.checked;
            console.log("AUDIO_ADV " + JSON.stringify(report));
            Qt.quit();
        }
    }
}
"""
    data, _ = _run_qs(root, xdg, bindir, tmp_path, harness, "AUDIO_ADV")
    assert data["activeTab"] == 1
    assert data["eqForcedMidFlight"] is False
    assert data["eqForcedAfterFail"] is False
    assert data["swCheckedAfterFail"] is True
    assert data["swCheckedAfterExtFalse"] is False
    assert data["swCheckedAfterExtTrue"] is True


def test_pluginkit7_empty_disabled_and_invalid_args_offscreen(tmp_path: Path):
    if pk_harness.qmltestrunner() is None:
        pytest.skip("qmltestrunner not available")
    pk_harness.build(tmp_path)
    kit_dir = tmp_path / "Hornero" / "PluginKit"
    for fname in ("UiSegmentedControl.qml", "Power.qml", "Audio.qml", "Weather.qml"):
        shutil.copy(ROOT / "plugin/qml/Hornero/PluginKit" / fname, kit_dir / fname)
    qmldir_text = (kit_dir / "qmldir").read_text(encoding="utf-8")
    for decl in (
        "UiSegmentedControl 1.0 UiSegmentedControl.qml",
        "singleton Power 1.0 Power.qml",
        "singleton Audio 1.0 Audio.qml",
        "singleton Weather 1.0 Weather.qml",
    ):
        if decl not in qmldir_text:
            qmldir_text += decl + "\n"
    (kit_dir / "qmldir").write_text(qmldir_text, encoding="utf-8")

    (tmp_path / "qs/config/Config.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    readonly property QtObject appearance: QtObject { property bool highContrast: false }\n"
        "    readonly property QtObject services: QtObject { property bool useFahrenheit: false; property string weatherLocation: '' }\n"
        "    function save() {}\n}\n"
    )
    (tmp_path / "qs/services/Audio.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    property var sinkA: QtObject { property int id: 10; property string description: 'A'; property string nickname: ''; property string name: 'a'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.5 } }\n"
        "    property var sourceA: QtObject { property int id: 20; property string description: 'Mic'; property string nickname: ''; property string name: 'mic'; property bool ready: true; property var audio: QtObject { property bool muted: false; property real volume: 0.5 } }\n"
        "    property var sinks: [sinkA]\n    property var sources: [sourceA]\n    property var streams: []\n    property var sink: sinkA\n    property var source: sourceA\n"
        "    readonly property bool muted: false\n    readonly property real volume: sink.audio.volume\n"
        "    readonly property bool sourceMuted: false\n    readonly property real sourceVolume: source.audio.volume\n"
        "    readonly property var cava: QtObject { property var values: [0, 0, 0] }\n"
        "    function setVolume(v) { sink.audio.volume = Math.max(0, Math.min(1.5, v)); }\n"
        "    function incrementVolume() {}\n    function decrementVolume() {}\n"
        "    function setSourceVolume(v) { source.audio.volume = Math.max(0, Math.min(1.5, v)); }\n"
        "    function incrementSourceVolume() {}\n    function decrementSourceVolume() {}\n"
        "    function setAudioSink(n) { sink = n; }\n    function setAudioSource(n) { source = n; }\n}\n"
    )
    (tmp_path / "qs/services/Weather.qml").write_text(
        "pragma Singleton\nimport QtQuick\nimport qs.config\nQtObject {\n"
        "    readonly property bool locationConfigured: !!(Config.services.weatherLocation || '').trim()\n"
        "    property bool ready: false\n    readonly property string temp: '22°C'\n"
        "    property string description: ''\n    property int humidity: 0\n    property real windSpeed: 0\n"
        "    property string sunrise: ''\n    property string sunset: ''\n    property string lastError: ''\n"
        "    property var forecast: []\n    function reload() {}\n}\n"
    )
    svc_qmldir = (tmp_path / "qs/services/qmldir").read_text(encoding="utf-8")
    svc_qmldir += "singleton Audio 1.0 Audio.qml\nsingleton Weather 1.0 Weather.qml\n"
    (tmp_path / "qs/services/qmldir").write_text(svc_qmldir, encoding="utf-8")

    upower_dir = tmp_path / "Quickshell/Services/UPower"
    upower_dir.mkdir(parents=True)
    (upower_dir / "qmldir").write_text(
        "module Quickshell.Services.UPower\nsingleton UPower 1.0 UPower.qml\n"
        "singleton PowerProfiles 1.0 PowerProfiles.qml\nPowerProfile 1.0 PowerProfile.qml\nUPowerDeviceState 1.0 UPowerDeviceState.qml\n"
    )
    (upower_dir / "PowerProfile.qml").write_text("import QtQuick\nQtObject { enum Value { PowerSaver = 0, Balanced = 1, Performance = 2 } }\n")
    (upower_dir / "UPowerDeviceState.qml").write_text("import QtQuick\nQtObject { enum Value { Charging = 1, Discharging = 2 } }\n")
    (upower_dir / "UPower.qml").write_text("pragma Singleton\nimport QtQuick\nQtObject { property var displayDevice: null; property bool onBattery: false }\n")
    (upower_dir / "PowerProfiles.qml").write_text("pragma Singleton\nimport QtQuick\nimport Quickshell.Services.UPower\nQtObject { property int profile: PowerProfile.Balanced }\n")

    test_qml = tmp_path / "tst_pk7_adv.qml"
    test_qml.write_text(
        "import QtQuick\nimport QtTest\nimport Hornero.PluginKit\n"
        "Item {\n    width: 320; height: 200\n"
        "    property var fired: []\n"
        "    UiSegmentedControl { id: emptySeg; model: []; onActivated: i => fired.push(i) }\n"
        "    UiSegmentedControl { id: disabledSeg; y: 50; width: 200; model: [{ id: 'a', label: 'A', enabled: false }, { id: 'b', label: 'B', enabled: false }]; onActivated: i => fired.push(i) }\n"
        "    TestCase {\n        name: 'PK7Adv'\n        when: windowShown\n"
        "        function test_edge_cases() {\n"
        "            emptySeg.forceActiveFocus(); keyClick(Qt.Key_Right); keyClick(Qt.Key_Space);\n"
        "            disabledSeg.forceActiveFocus(); keyClick(Qt.Key_Right); mouseClick(disabledSeg, 40, 14);\n"
        "            compare(fired.length, 0);\n"
        "            verify(!Power.setProfile(''));\n"
        "            verify(!Power.setProfile('invalid'));\n"
        "            verify(!Audio.setOutputDevice(-1));\n"
        "            verify(!Audio.setInputDevice(-1));\n"
        "            Audio.setSourceVolume(-1); compare(Audio.sourceVolume, 0);\n"
        "            Audio.setSourceVolume(5); compare(Audio.sourceVolume, 1.5);\n"
        "            Weather.setLocation('   '); compare(Weather.location, '');\n"
        "        }\n    }\n}\n"
    )
    res = pk_harness.run(test_qml, tmp_path)
    out = res.stdout + res.stderr
    assert res.returncode == 0 and ", 0 failed" in out, out
