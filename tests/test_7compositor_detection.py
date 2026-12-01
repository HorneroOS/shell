"""M7.2 PR-COMP-3: modular compositor facade + detection contracts."""
import json
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FACADE = (ROOT / "services/Compositor.qml").read_text(encoding="utf-8")
DETECTION = ROOT / "services/compositor/detection.js"
BACKENDS = ["HyprBackend", "NiriBackend", "MangoBackend", "I3Backend", "LabwcBackend"]
CANONICAL_CAPS = [
    "workspaces", "tags", "specialWorkspaces", "scratchpad", "overview",
    "windowGeometry", "focusedWindowRect", "keyboardLayoutRead",
    "keyboardLayoutSwitch", "dpms", "gamma", "outputManagement",
    "windowRules", "compositorTuning", "extWorkspace",
]


def _run_detection(calls: str) -> dict:
    node = shutil.which("node")
    assert node, "Node.js is required"
    src = DETECTION.read_text(encoding="utf-8").replace(".pragma library", "")
    script = src + "\n" + calls
    proc = subprocess.run([node, "-e", script], capture_output=True, text=True, check=False)
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout.strip().splitlines()[-1])


def test_detection_socket_owner_and_env_fallback_with_fake_sockets():
    out = _run_detection(r"""
const procNet = [
 'Num       RefCount Protocol Flags    Type St Inode Path',
 '00000001: 00000002 00000000 00010002 0001 01 4242 /run/user/1000/wayland-0',
 '00000002: 00000002 00000000 00010002 0001 01 4243 /run/user/1000/niri.123.sock'
].join('\n');
const result = {
  socketOwner: detectBackend({procNetUnix: procNet, waylandSocketPath: '/run/user/1000/wayland-0', socketOwnerByInode: {'4242': 'niri'}}),
  scrollNotSway: envFallback({SCROLLSOCK: '/tmp/scroll.sock', SWAYSOCK: '/tmp/sway.sock'}, {SCROLLSOCK: true, SWAYSOCK: true}, 'sway'),
  staleHyprSkipped: envFallback({HYPRLAND_INSTANCE_SIGNATURE: 'stale', SWAYSOCK: '/tmp/sway.sock'}, {HYPRLAND_INSTANCE_SIGNATURE: false, SWAYSOCK: true}, ''),
  labwc: commToBackend('labwc'),
  miracle: commToBackend('miracle-wm'),
  mango: commToBackend('mangowc')
};
console.log(JSON.stringify(result));
""")
    assert out["socketOwner"] == {"backendId": "niri", "source": "socket-owner"}
    assert out["scrollNotSway"] == "scroll"
    assert out["staleHyprSkipped"] == "sway"
    assert out["labwc"] == "labwc"
    assert out["miracle"] == "miracle"
    assert out["mango"] == "mango"


def test_backends_exist_with_canonical_caps_and_honest_unavailable():
    for name in BACKENDS:
        src = (ROOT / f"services/compositor/{name}.qml").read_text(encoding="utf-8")
        assert "backendId" in src and "capabilities" in src and "function unavailable(" in src
        for cap in CANONICAL_CAPS:
            assert f"{cap}:" in src, f"{name} missing canonical cap {cap}"
        assert "dux" not in src.lower() and "dank" not in src.lower()
    # Labwc stays honestly unavailable (no ext-workspace in Quickshell 0.3.2);
    # Mango/I3 availability is dynamic behind the facade liveness probe.
    labwc = (ROOT / "services/compositor/LabwcBackend.qml").read_text(encoding="utf-8")
    assert "available: false" in labwc and "ext-workspace" in labwc
    for name in ("MangoBackend", "I3Backend"):
        src = (ROOT / f"services/compositor/{name}.qml").read_text(encoding="utf-8")
        assert "property bool live" in src and "available:" in src
        assert "workspacesForScreen" in src


def test_facade_delegates_to_modular_backends():
    assert "import qs.services.compositor" in FACADE
    for ident in ("hyprBackend", "niriBackend", "mangoBackend", "i3Backend", "labwcBackend", "activeBackend", "detectedBackendId", "socketBackendId", "function unavailable("):
        assert ident in FACADE, ident
    assert 'Detection.envFallback' in FACADE
    assert '"/proc/net/unix"' in FACADE
    # Hyprland/Niri parity: legacy dispatch paths stay in the facade.
    assert "Hypr.dispatch" in FACADE and "Niri.focusWorkspace" in FACADE
