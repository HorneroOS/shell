"""M7.5 / M3: Experimental compositor (Sway, Scroll, MiracleWM, MangoWC, labwc)
stream normalisers, capability gating, and offscreen mock-IPC backend tests."""
import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

import pluginkit_harness as harness

ROOT = Path(__file__).resolve().parents[1]
STREAMS = ROOT / "services/compositor/streams.js"
DETECTION = ROOT / "services/compositor/detection.js"
COMPOSITOR_DIR = ROOT / "services/compositor"


def _run(calls: str) -> dict:
    node = shutil.which("node")
    assert node, "Node.js is required"
    src = STREAMS.read_text(encoding="utf-8").replace(".pragma library", "")
    proc = subprocess.run(
        [node, "-e", src + "\n" + calls],
        capture_output=True, text=True, check=False,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout.strip().splitlines()[-1])


def test_i3_fake_workspace_and_output_fixtures():
    out = _run(r"""
const ws = normalizeI3Workspaces([
  {id: 11, name: '1', num: 1, output: 'DP-1', visible: true, focused: true, urgent: false},
  {id: 12, name: '2', num: 2, output: 'HDMI-A-1', visible: false, focused: false, urgent: true},
  {bogus: true}
]);
const outs = normalizeI3Outputs([
  {name: '__i3', active: false},
  {name: 'DP-1', active: true, focused: true, current_workspace: '1', rect: {x: 0, y: 0, width: 1920, height: 1080}, scale: 1.5}
]);
console.log(JSON.stringify({ws, outs}));
""")
    assert [w["name"] for w in out["ws"]] == ["1", "2"]
    assert out["ws"][0]["focused"] is True and out["ws"][1]["urgent"] is True
    assert len(out["outs"]) == 1 and out["outs"][0]["name"] == "DP-1"
    assert out["outs"][0]["currentWorkspace"] == "1" and out["outs"][0]["scale"] == 1.5


def test_i3_focused_rect_from_fake_tree_and_honest_empties():
    out = _run(r"""
const tree = {type: 'root', nodes: [{type: 'output', nodes: [{type: 'con', nodes: [
  {type: 'con', focused: false, rect: {x: 0, y: 0, width: 10, height: 10}, app_id: 'a'},
  {type: 'con', focused: true, rect: {x: 5, y: 6, width: 800, height: 600}, app_id: 'kitty', name: 'shell'}
]}]}]};
console.log(JSON.stringify({
  rect: focusedRectFromTree(tree),
  noFocus: focusedRectFromTree({type: 'root', nodes: []}),
  badWs: normalizeI3Workspaces('not-json'),
  badOut: normalizeI3Outputs(null),
  badMango: parseMangoLine('not json at all'),
  emptyMango: parseMangoLine(JSON.stringify({unrelated: 1}))
}));
""")
    assert out["rect"] == {
        "x": 5, "y": 6, "width": 800, "height": 600,
        "appId": "kitty", "title": "shell",
    }
    assert out["noFocus"] is None and out["badWs"] == [] and out["badOut"] == []
    assert out["badMango"] is None and out["emptyMango"] is None


def test_mango_fake_monitor_and_client_fixtures():
    out = _run(r"""
const mon = parseMangoLine(JSON.stringify({monitors: [
  {name: 'DP-1', focused: true, layout: 'tile', tags: [
    {id: 1, active: true, clients: 2}, {id: 2, urgent: true}, {id: 3}
  ]}
]}));
const cli = parseMangoLine(JSON.stringify({clients: [
  {id: 7, app_id: 'kitty', title: 'shell', tag: 1, output: 'DP-1', focused: true, rect: {x: 1, y: 2, width: 3, height: 4}}
]}));
console.log(JSON.stringify({mon, cli}));
""")
    assert out["mon"]["kind"] == "monitors"
    tags = out["mon"]["monitors"][0]["tags"]
    assert tags[0] == {"id": 1, "index": 1, "active": True, "occupied": True, "urgent": False}
    assert tags[1]["urgent"] is True and tags[2]["occupied"] is False
    client = out["cli"]["clients"][0]
    assert client["appId"] == "kitty" and client["focused"] is True
    assert client["rect"]["width"] == 3


def test_backends_gate_streams_behind_live_flag_and_caps():
    facade = (ROOT / "services/Compositor.qml").read_text(encoding="utf-8")
    mango = (ROOT / "services/compositor/MangoBackend.qml").read_text(encoding="utf-8")
    i3 = (ROOT / "services/compositor/I3Backend.qml").read_text(encoding="utf-8")
    labwc = (ROOT / "services/compositor/LabwcBackend.qml").read_text(encoding="utf-8")
    assert 'live: root.backendId === "mango" && root.mangoLive' in facade
    assert "root.scrollLive" in facade and "root.miracleLive" in facade and "root.swayLive" in facade
    assert '"mmsg", "watch", "all-clients"' in mango and "running: root.live" in mango
    assert "tags: connected" in mango and "snapshotReceived" in mango
    assert "import Quickshell.I3" in i3 and "I3.workspaces.values" in i3
    assert "available: live && socketPath" in i3
    assert "allWindowSummaries" in i3  # honest empty: Quickshell.I3 has no window list
    assert "ext-workspace-unsupported-by-quickshell" in labwc
    for banned in ("dux", "dank", "dcommon", "serpantinum", "imperative"):
        for src in (mango, i3, labwc):
            assert banned not in src.lower()


def test_consumers_gate_on_canonical_supports():
    game_mode = (ROOT / "services/GameMode.qml").read_text(encoding="utf-8")
    idle = (ROOT / "modules/IdleMonitors.qml").read_text(encoding="utf-8")
    keybinds = (ROOT / "modules/controlcenter/keybinds/KeybindsPane.qml").read_text(encoding="utf-8")
    displays = (ROOT / "modules/controlcenter/displays/DisplaysPane.qml").read_text(encoding="utf-8")
    area = (ROOT / "modules/areapicker/AreaPicker.qml").read_text(encoding="utf-8")
    assert 'Compositor.supports("compositorTuning")' in game_mode
    assert "if (Compositor.isHyprland)" in idle  # facade gate, unchanged contract
    assert 'Compositor.supports("windowRules")' in keybinds
    assert 'Compositor.supports("outputManagement")' in displays
    assert 'Compositor.supports("nativeScreenshotSelection")' in area
    facade = (ROOT / "services/Compositor.qml").read_text(encoding="utf-8")
    assert 'if (!supports("specialWorkspaces"))' in facade
    assert 'if (!supports("workspaceRename")' in facade
    assert 'if (!supports("workspaceCreate"))' in facade


def _run_detection(calls: str) -> dict:
    node = shutil.which("node")
    assert node, "Node.js is required"
    src = DETECTION.read_text(encoding="utf-8").replace(".pragma library", "")
    proc = subprocess.run(
        [node, "-e", src + "\n" + calls],
        capture_output=True, text=True, check=False,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout.strip().splitlines()[-1])


def test_i3_workspace_switching_urgent_and_multi_output_mapping():
    out = _run(r"""
const tick1 = normalizeI3Workspaces([
  {id: 1, name: '1', num: 1, output: 'DP-1', visible: true, focused: true, urgent: false},
  {id: 2, name: '2', num: 2, output: 'DP-1', visible: false, focused: false, urgent: true},
  {id: 3, name: '3', num: 3, output: 'HDMI-A-1', visible: true, focused: false, urgent: false}
]);
const tick2 = normalizeI3Workspaces([
  {id: 1, name: '1', num: 1, output: 'DP-1', visible: false, focused: false, urgent: false},
  {id: 2, name: '2', num: 2, output: 'DP-1', visible: true, focused: true, urgent: false},
  {id: 3, name: '3', num: 3, output: 'HDMI-A-1', visible: true, focused: false, urgent: true}
]);
const outs = normalizeI3Outputs([
  {name: '__i3', active: false},
  {name: 'DP-1', active: true, focused: true, current_workspace: '2', rect: {x: 0, y: 0, width: 1920, height: 1080}, scale: 1},
  {name: 'HDMI-A-1', active: true, focused: false, current_workspace: '3', rect: {x: 1920, y: 0, width: 1920, height: 1080}, scale: 2}
]);
const floatingTree = {
  type: 'root',
  nodes: [{type: 'output', nodes: []}],
  floating_nodes: [
    {type: 'floating_con', focused: true, rect: {x: 120, y: 80, width: 640, height: 480}, window_properties: {class: 'Alacritty'}, name: 'float-term'}
  ]
};
console.log(JSON.stringify({tick1, tick2, outs, floating: focusedRectFromTree(floatingTree)}));
""")
    assert out["tick1"][0]["focused"] is True and out["tick1"][1]["urgent"] is True
    assert out["tick2"][0]["focused"] is False and out["tick2"][1]["focused"] is True
    assert out["tick2"][1]["urgent"] is False and out["tick2"][2]["urgent"] is True
    assert [o["name"] for o in out["outs"]] == ["DP-1", "HDMI-A-1"]
    assert out["outs"][0]["currentWorkspace"] == "2"
    assert out["outs"][1]["currentWorkspace"] == "3" and out["outs"][1]["scale"] == 2
    assert out["floating"] == {
        "x": 120, "y": 80, "width": 640, "height": 480,
        "appId": "Alacritty", "title": "float-term",
    }


def test_mango_tag_switching_urgent_and_multi_output_mapping():
    out = _run(r"""
const snap1 = parseMangoLine(JSON.stringify({
  outputs: [
    {name: 'DP-1', active: true, layout: 'tile', tags: [
      {id: 1, selected: true, occupied: true},
      {id: 2, selected: false, urgent: true, numClients: 1}
    ]},
    {name: 'HDMI-A-1', active: false, layout: 'scroller', tags: [
      {id: 3, focused: true, clients: 2}
    ]}
  ]
}));
const snap2 = parseMangoLine(JSON.stringify({
  monitors: [
    {name: 'DP-1', focused: true, layout: 'tile', tags: [
      {id: 1, active: false, occupied: true},
      {id: 2, active: true, urgent: false, clients: 1}
    ]}
  ]
}));
const directTags = parseMangoLine(JSON.stringify({
  tags: [{id: 1, active: true, clients: 1}, {id: 2, urgent: true}]
}));
console.log(JSON.stringify({snap1, snap2, directTags}));
""")
    assert out["snap1"]["monitors"][0]["tags"][0]["active"] is True
    assert out["snap1"]["monitors"][0]["tags"][1]["urgent"] is True
    assert out["snap1"]["monitors"][1]["name"] == "HDMI-A-1"
    assert out["snap2"]["monitors"][0]["tags"][0]["active"] is False
    assert out["snap2"]["monitors"][0]["tags"][1]["active"] is True
    assert out["snap2"]["monitors"][0]["tags"][1]["urgent"] is False
    assert out["directTags"]["kind"] == "tags" and out["directTags"]["tags"][1]["urgent"] is True


def test_absent_sockets_fallback_and_experimental_capability_gating():
    det = _run_detection(r"""
console.log(JSON.stringify({
  absent: detectBackend({procNetUnix: '', waylandSocketPath: '', env: {}, live: {}, desktop: ''}),
  allStale: detectBackend({
    procNetUnix: '',
    waylandSocketPath: '/run/user/1000/wayland-0',
    env: {
      MANGO_INSTANCE_SIGNATURE: '/tmp/dead-mango',
      SCROLLSOCK: '/tmp/dead-scroll',
      MIRACLESOCK: '/tmp/dead-miracle',
      SWAYSOCK: '/tmp/dead-sway',
      LABWC_PID: '999999'
    },
    live: {
      MANGO_INSTANCE_SIGNATURE: false,
      SCROLLSOCK: false,
      MIRACLESOCK: false,
      SWAYSOCK: false,
      LABWC_PID: false
    },
    desktop: 'sway'
  }),
  miracleViaSwaySock: envFallback(
    {SWAYSOCK: '/tmp/miracle-i3.sock'},
    {SWAYSOCK: true},
    'miracle-wm'
  )
}));
""")
    assert det["absent"] == {"backendId": "unknown", "source": "none"}
    assert det["allStale"] == {"backendId": "unknown", "source": "none"}
    assert det["miracleViaSwaySock"] == "miracle"

    for name in ("I3Backend", "MangoBackend", "LabwcBackend"):
        src = (COMPOSITOR_DIR / f"{name}.qml").read_text(encoding="utf-8")
        assert "specialWorkspaces: false" in src, name
        assert "windowRules: false" in src, name
        assert "liveWorkspaceMutations: true" not in src, name


def _build_compositor_stub_tree(base: Path) -> None:
    qs_mod = base / "Quickshell"
    qs_io = qs_mod / "Io"
    qs_i3 = qs_mod / "I3"
    comp = base / "qs" / "services" / "compositor"
    for d in (qs_mod, qs_io, qs_i3, comp):
        d.mkdir(parents=True, exist_ok=True)

    (qs_mod / "qmldir").write_text("module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\n", encoding="utf-8")
    (qs_mod / "Quickshell.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    property var envMap: ({})\n"
        "    function env(name) { return envMap.hasOwnProperty(name) ? envMap[name] : null; }\n"
        "}\n",
        encoding="utf-8",
    )

    (qs_io / "qmldir").write_text(
        "module Quickshell.Io\nProcess 1.0 Process.qml\nSplitParser 1.0 SplitParser.qml\nStdioCollector 1.0 StdioCollector.qml\n",
        encoding="utf-8",
    )
    (qs_io / "Process.qml").write_text(
        "import QtQuick\nQtObject {\n"
        "    property bool running: false\n"
        "    property var command: []\n"
        "    property var stdout: null\n"
        "    property var stderr: null\n"
        "    signal exited(int exitCode, int exitStatus)\n"
        "}\n",
        encoding="utf-8",
    )
    (qs_io / "SplitParser.qml").write_text("import QtQuick\nQtObject { signal read(string data) }\n", encoding="utf-8")
    (qs_io / "StdioCollector.qml").write_text("import QtQuick\nQtObject { property string text: ''; signal streamFinished() }\n", encoding="utf-8")

    (qs_i3 / "qmldir").write_text("module Quickshell.I3\nsingleton I3 1.0 I3.qml\n", encoding="utf-8")
    (qs_i3 / "I3.qml").write_text(
        "pragma Singleton\nimport QtQuick\nQtObject {\n"
        "    property string socketPath: ''\n"
        "    property var dispatches: []\n"
        "    property QtObject workspaces: QtObject { property var values: [] }\n"
        "    property QtObject monitors: QtObject { property var values: [] }\n"
        "    function dispatch(request) { dispatches = dispatches.concat([request]); }\n"
        "}\n",
        encoding="utf-8",
    )

    for fname in ("I3Backend.qml", "MangoBackend.qml", "LabwcBackend.qml", "streams.js", "detection.js"):
        shutil.copy(COMPOSITOR_DIR / fname, comp / fname)
    (comp / "qmldir").write_text(
        "module qs.services.compositor\n"
        "I3Backend 1.0 I3Backend.qml\n"
        "MangoBackend 1.0 MangoBackend.qml\n"
        "LabwcBackend 1.0 LabwcBackend.qml\n",
        encoding="utf-8",
    )


def test_experimental_compositor_backends_offscreen(tmp_path):
    runner = harness.qmltestrunner()
    if runner is None:
        pytest.skip("NOT RUN (offscreen): Qt6 qmltestrunner not available")
    _build_compositor_stub_tree(tmp_path)
    test_qml = ROOT / "tests" / "qa" / "tst_compositor_backends.qml"
    proc = subprocess.run(
        [str(runner), "-import", str(tmp_path), "-input", str(test_qml)],
        capture_output=True, text=True, timeout=120,
        env=dict(os.environ, QT_QPA_PLATFORM="offscreen", LIBGL_ALWAYS_SOFTWARE="1"),
    )
    out = proc.stdout + proc.stderr
    assert "CompositorBackends" in out, out
    assert ", 0 failed" in out, out
    assert proc.returncode == 0, out
