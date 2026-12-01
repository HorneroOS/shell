"""M7.5: I3/Mango stream normalisers with fake socket/output fixtures."""
import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STREAMS = ROOT / "services/compositor/streams.js"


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
