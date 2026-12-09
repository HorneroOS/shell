"""M2.3 contracts & behavioral tests: PipeWire 10-band EQ (#519),
Synchronized Lyrics, Media surfaces, Expressive Widgets, and BT/Net polish.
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
SERVICES = ROOT / "services"
CC = ROOT / "modules" / "controlcenter"
WIDGETS = ROOT / "components" / "widgets"
QS = shutil.which("qs")


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_js(path: Path, expr: str):
    node = shutil.which("node")
    assert node, "node is required"
    src = path.read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True,
        text=True,
        timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


# ── 1. profiles.js PipeWire EQ parser & preset catalog (#519) ────────────────


def test_profiles_js_audio_eq_presets_match_hornero_519():
    out = _run_js(
        SERVICES / "profiles.js",
        """
        return {
            presets: AUDIO_EQ_PRESETS,
            preampZero: computeAudioEqAutoPreampDb([0, -2, -5, 0, 0, 0, 0, 0, 0, 0]),
            preampBoost: computeAudioEqAutoPreampDb([6.0, 5.0, 3.5, 1.5, 0, 0, 0, 0, 0, 0]),
            preampEmpty: computeAudioEqAutoPreampDb([])
        };
        """,
    )
    by_id = {p["id"]: p["bands"] for p in out["presets"]}
    assert list(by_id.keys()) == ["flat", "warm", "vocal", "bass-boost", "studio-monitor", "late-night"]
    assert by_id["flat"] == [0.0] * 10
    assert by_id["warm"] == [3.0, 2.5, 1.5, 0.5, 0.0, -0.5, -1.0, -1.5, -2.0, -2.0]
    assert by_id["vocal"] == [-2.0, -1.5, -0.5, 1.0, 3.0, 4.0, 3.5, 2.0, 0.5, -0.5]
    assert by_id["bass-boost"] == [6.0, 5.0, 3.5, 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    assert by_id["studio-monitor"] == [0.0, 0.0, -0.5, 0.0, 0.0, 0.5, 0.5, 0.5, 0.0, 0.0]
    assert by_id["late-night"] == [-3.0, -2.0, -1.0, 1.0, 2.5, 3.0, 2.5, 1.0, -1.5, -3.0]
    assert out["preampZero"] == 0.0
    assert out["preampBoost"] == -6.0
    assert out["preampEmpty"] == 0.0


def test_profiles_js_parse_audio_eq_status_handles_519_map_and_studio_bypass():
    bands_objs = [
        {"index": i, "freq_hz": f, "gain_db": g}
        for i, (f, g) in enumerate(
            zip(
                [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000],
                [-2.0, -1.5, -0.5, 1.0, 3.0, 4.0, 3.5, 2.0, 0.5, -0.5],
            )
        )
    ]
    ok_env = {
        "command": "audio eq status",
        "ok": True,
        "message": "Audio EQ: enabled",
        "data": {
            "enabled": "true",
            "active": "false",
            "dropin_present": "true",
            "restart_required": "true",
            "preset": "vocal",
            "preamp_db": "-4.00",
            "balance": "-0.25",
            "mono": "true",
            "forced": "false",
            "studio_bypass": "false",
            "studio_reason": "",
            "backend": "pipewire-filter-chain+easyeffects",
            "pipewire_conf": "/home/u/.config/pipewire/pipewire.conf.d/99-hornero-eq.conf",
            "state_file": "/home/u/.config/hornero/audio-eq.json",
            "bands": json.dumps(bands_objs),
        },
    }
    bypass_env = {
        "command": "audio eq preset",
        "ok": False,
        "message": "Studio pro-audio bypass guard: Studio audio mode active\nExample: horneroctl audio eq preset --force --yes",
        "data": {
            "error": "studio-bypass",
            "enabled": "false",
            "active": "false",
            "dropin_present": "false",
            "restart_required": "false",
            "preset": "flat",
            "preamp_db": "0.00",
            "balance": "0.00",
            "mono": "false",
            "forced": "false",
            "studio_bypass": "true",
            "studio_reason": "Studio low-latency PipeWire profile is active",
            "backend": "pipewire-filter-chain",
            "bands": json.dumps([{"index": i, "freq_hz": 32, "gain_db": 0.0} for i in range(10)]),
        },
    }
    out = _run_js(
        SERVICES / "profiles.js",
        f"""
        return {{
            okRes: parseAudioEqStatus({json.dumps(json.dumps(ok_env))}),
            bypassRes: parseAudioEqStatus({json.dumps(bypass_env)}),
            badRes: parseAudioEqStatus("not-json"),
            emptyRes: parseAudioEqStatus("")
        }};
        """,
    )
    ok_res = out["okRes"]
    assert ok_res["available"] is True
    assert ok_res["ok"] is True
    assert ok_res["enabled"] is True
    assert ok_res["active"] is False
    assert ok_res["dropinPresent"] is True
    assert ok_res["restartRequired"] is True
    assert ok_res["preset"] == "vocal"
    assert ok_res["preampDb"] == -4.0
    assert ok_res["balance"] == -0.25
    assert ok_res["mono"] is True
    assert ok_res["forced"] is False
    assert ok_res["studioBypass"] is False
    assert ok_res["backend"] == "pipewire-filter-chain+easyeffects"
    assert ok_res["bands"] == [-2.0, -1.5, -0.5, 1.0, 3.0, 4.0, 3.5, 2.0, 0.5, -0.5]

    bp = out["bypassRes"]
    assert bp["available"] is True
    assert bp["ok"] is False
    assert bp["errorCode"] == "studio-bypass"
    assert bp["studioBypass"] is True
    assert "low-latency" in bp["studioReason"]

    assert out["badRes"]["available"] is False
    assert out["badRes"]["errorCode"] == "unavailable"
    assert out["emptyRes"]["available"] is False


# ── 2. AudioPane <-> #519 discrete CLI & section animation ───────────────────


def test_audio_pane_519_discrete_cli_and_section_filter():
    pane = _read("modules/controlcenter/audio/AudioPane.qml")
    assert '["horneroctl", "--json", "audio", "eq", "status"]' in pane
    assert '"sh", "-c"' not in pane
    assert '"audio", "eq", "apply"' not in pane
    for subcmd in ('["preset", matched.id]', '["set-band",', '["balance",', '["mono", root.eqMono ? "on" : "off"]', '["enable"]', '["disable"]', '["reset"]'):
        assert subcmd in pane, subcmd
    # disable and reset must NEVER receive --force
    assert '_eqArgsWithPolicy(["disable"], false)' in pane
    assert '_eqArgsWithPolicy(["reset"], false)' in pane
    assert 'parsed.errorCode === "studio-bypass"' in pane
    assert '["systemctl", "--user", "restart", "pipewire", "pipewire-pulse", "wireplumber"]' in pane
    assert "eqSafetyCap" not in pane
    assert "Automatic preamp headroom" in pane
    assert "SegmentedControl {" in pane
    assert "FadeAnim {}" in pane


# ── 3. Lyrics.js edge cases & Media UI wiring ────────────────────────────────


def test_lyrics_js_edge_cases():
    out = _run_js(
        SERVICES / "lyrics.js",
        """
        const offsetLrc = "[offset:-500]\\n[00:01.00]Start\\n[00:00.20]Earlier";
        const parsed = parseLrc(offsetLrc);
        const plainOnly = parseLrclibResponse(JSON.stringify({ plainLyrics: "Line 1\\nLine 2" }));
        return {
            times: parsed.lines.map(l => Math.round(l.timeSeconds * 100) / 100),
            texts: parsed.lines.map(l => l.text),
            badPct: sidecarPathForMedia("file:///Music/100%ZZ.mp3"),
            plainOk: plainOnly.ok,
            plainSynced: plainOnly.synced,
            plainText: plainOnly.plainText
        };
        """,
    )
    assert out["times"] == [0.0, 0.5]
    assert out["texts"] == ["Earlier", "Start"]
    assert out["badPct"] == "/Music/100%ZZ.lrc"
    assert out["plainOk"] is True
    assert out["plainSynced"] is False
    assert out["plainText"] == "Line 1\nLine 2"


def test_lyrics_and_media_glyphs_and_lease_symmetry():
    glyphs = set(_read("assets/fonts/hornero-glyphs.names").splitlines())
    for g in ("file-text", "world", "cloud-off", "arrows-exchange", "refresh", "photo", "circle-dot"):
        assert g in glyphs, f"missing glyph {g}"

    lyrics_qml = _read("services/Lyrics.qml")
    assert "if (root.onlineFallbackEnabled && (root.status === \"unavailable\" || root.status === \"idle\"))" in lyrics_qml

    for rel in ("modules/dashboard/Media.qml", "modules/dashboard/dash/Media.qml"):
        src = _read(rel)
        assert "_lyricsLeaseHeld" in src
        assert "Lyrics.acquire()" in src
        assert "Lyrics.release()" in src
        assert "Component.onDestruction:" in src


# ── 4. Control Center Bluetooth & Network regressions ────────────────────────


def test_control_center_bt_net_idle_and_a11y_regressions():
    wd = _read("modules/controlcenter/network/WirelessDetails.qml")
    timer_block = wd.split("id: connectionUpdateTimer", 1)[1].split("function updateDeviceDetails", 1)[0]
    assert "root.visible &&" in timer_block
    assert "!Network.wirelessDeviceDetails" in timer_block
    assert timer_block.count("connectionUpdateTimer.stop()") >= 3

    for rel in (
        "modules/controlcenter/network/WirelessPasswordDialog.qml",
        "modules/controlcenter/network/VpnDetails.qml",
        "modules/controlcenter/network/VpnList.qml",
    ):
        src = _read(rel)
        assert "Behavior on color {" not in src, f"redundant StyledRect color behavior in {rel}"

    for rel in (
        "modules/controlcenter/network/WirelessList.qml",
        "modules/controlcenter/network/EthernetList.qml",
        "modules/controlcenter/network/VpnList.qml",
        "modules/controlcenter/bluetooth/DeviceList.qml",
        "modules/controlcenter/bluetooth/Details.qml",
        "modules/controlcenter/bluetooth/Settings.qml",
    ):
        src = _read(rel)
        assert "Math.max(24," in src, f"missing 24px touch floor in {rel}"

    wl = _read("modules/controlcenter/network/WirelessList.qml")
    assert 'tooltip: qsTr("Toggle Wi-Fi")' in wl
    assert 'tooltip: qsTr("Scan for networks")' in wl
    assert 'tooltip: qsTr("Wireless settings")' in wl
    el = _read("modules/controlcenter/network/EthernetList.qml")
    assert 'tooltip: qsTr("Ethernet settings")' in el

    bt_dev = _read("modules/controlcenter/bluetooth/DeviceList.qml")
    assert 'qsTr("Paired")' in bt_dev and 'qsTr("Available")' in bt_dev

    bt_det = _read("modules/controlcenter/bluetooth/Details.qml")
    assert "Math.round(root.device.battery * 100)" in bt_det
    assert "audioProfileLabel" in bt_det and 'qsTr("Audio profile")' in bt_det


# ── 5. Offscreen Quickshell load & behavioral probe ──────────────────────────


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_m2_3_surfaces_and_lyrics_behavior_in_quickshell(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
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
import qs.components.widgets
import qs.components.motion
import qs.services as Services
import qs.modules.dashboard as Dashboard
import qs.modules.dashboard.dash as Dash
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.audio as AudioCC
import qs.modules.controlcenter.bluetooth as BtCC
import qs.modules.controlcenter.network as NetCC

ShellRoot {
    Window {
        id: win
        width: 1024
        height: 700
        visible: true

        Item {
            id: host
            anchors.fill: parent

            property PersistentProperties vis: PersistentProperties {
                property bool dashboard: true
            }

            RadarOrbit {
                id: radar
                scanning: true
                nodes: [{ angle: 45, distance: 0.6, active: true, label: "Headset" }]
            }
            LiquidGauge { id: liquid; value: 0.45 }
            VinylDisc { id: vinyl; playing: true; spinEnabled: true }
            AnimatedBarChart { id: chart; values: [10, 40, 80] }
            ExtraIndicator { id: extra; extra: 3 }
            Dashboard.Media { id: mediaTab; visibilities: host.vis }
            Dash.Media { id: mediaStrip; visibilities: host.vis; layout: "strip" }
            Dash.Media { id: mediaTower; visibilities: host.vis; layout: "tower"; lyricsOpen: true }
            AudioCC.AudioPane { session: CC.Session {} }
            BtCC.DeviceList { session: CC.Session {} }
            NetCC.WirelessDetails { session: CC.Session {} }
        }
    }

    Timer {
        interval: 350
        running: true
        onTriggered: {
            const visBefore = Services.Lyrics.visible;
            Services.Lyrics.acquire();
            const visDuring = Services.Lyrics.visible;
            Services.Lyrics.previewPosition(12.5);
            const posSet = Services.Lyrics.positionSeconds;
            Services.Lyrics.release();
            const visAfter = Services.Lyrics.visible;
            console.log(
                "M2_3_QS_OK",
                "visBefore=" + visBefore,
                "visDuring=" + visDuring,
                "visAfter=" + visAfter,
                "pos=" + posSet,
                "radarNodes=" + radar.nodes.length,
                "stripH=" + mediaStrip.implicitHeight,
                "chartMax=" + chart.resolvedMax
            );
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
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")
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
    assert "M2_3_QS_OK visBefore=false visDuring=true visAfter=false pos=12.5 radarNodes=1 stripH=60 chartMax=80" in log, log[-2500:]
    assert "Binding loop detected" not in log, log[-2500:]
    assert "TypeError:" not in log and "ReferenceError:" not in log, log[-2500:]


# ── 6. Iteration 2 regressions: D19 motion, async seek, Studio override ──────


def test_m2_3_iteration2_static_regressions():
    vpn_details = _read("modules/controlcenter/network/VpnDetails.qml")
    assert "import qs.components.motion" in vpn_details
    for block_pat in (r"enter:\s*Transition\s*\{(.*?)\n        \}", r"exit:\s*Transition\s*\{(.*?)\n        \}"):
        m = re.search(block_pat, vpn_details, re.S)
        assert m, f"missing transition block for {block_pat}"
        block = m.group(1)
        assert "FadeAnim" in block
        assert "Choreography.spatial" in block
        fade_chunk = block.split("FadeAnim", 1)[1].split("}", 1)[0]
        assert "settle" not in fade_chunk
        assert "durations.short" not in fade_chunk
    assert not re.search(
        r'(?:Behavior on opacity|property:\s*"opacity")[\s\S]{0,160}?(?:settleFast|settle|durations\.short)',
        vpn_details,
    )

    vpn_list = _read("modules/controlcenter/network/VpnList.qml")
    assert "import qs.components.motion" in vpn_list
    opacity_behaviors = re.findall(r"Behavior on opacity\s*\{([^}]*\{[^}]*\}|[^}]*)\}", vpn_list, re.S)
    assert len(opacity_behaviors) == 2
    for beh in opacity_behaviors:
        assert "FadeAnim" in beh
        assert "durations.short" not in beh
        assert "settle" not in beh

    media = _read("modules/dashboard/Media.qml")
    on_moved = media.split("onMoved: v => {", 1)[1].split("CustomMouseArea", 1)[0]
    assert "Lyrics.previewPosition(target);" in on_moved
    assert "Lyrics.refreshPosition()" not in on_moved
    on_wheel = media.split("function onWheel(", 1)[1].split("RowLayout {", 1)[0]
    assert "Lyrics.previewPosition(target);" in on_wheel
    assert "Lyrics.refreshPosition()" not in on_wheel

    audio_pane = _read("modules/controlcenter/audio/AudioPane.qml")
    guard_block = audio_pane.split('label: qsTr("Studio Pro-Audio Bypass Guard")', 1)[1].split("SettingRow {", 1)[0]
    assert "toggled: root.eqForced" in guard_block
    assert "root.eqStudioGuarded && !root.eqForced" not in guard_block


@pytest.mark.skipif(QS is None, reason="NOT RUN: quickshell (qs) is not installed")
def test_m2_3_iteration2_regressions_in_quickshell(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    # Allow an async mock player in Players.active inside the isolated test copy.
    players_qml = root / "services" / "Players.qml"
    players_src = players_qml.read_text(encoding="utf-8")
    players_src = players_src.replace(
        "readonly property MprisPlayer active: props.manualActive ?? list.find(p => getIdentity(p) === Config.services.defaultPlayer) ?? list[0] ?? null",
        "property var mockActive: null\n    readonly property var active: mockActive ?? props.manualActive ?? list.find(p => getIdentity(p) === Config.services.defaultPlayer) ?? list[0] ?? null",
    )
    players_src = players_src.replace(
        "function getIdentity(player: MprisPlayer): string {",
        "function getIdentity(player: var): string {",
    )
    players_qml.write_text(players_src, encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services as Services
import qs.modules.dashboard as Dashboard
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.audio as AudioCC
import qs.modules.controlcenter.network as NetCC

ShellRoot {
    function findByProp(item, pred) {
        if (!item)
            return null;
        if (pred(item))
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const found = findByProp(kids[i], pred);
            if (found)
                return found;
        }
        const data = item.data || [];
        for (let i = 0; i < data.length; i++) {
            const found = findByProp(data[i], pred);
            if (found)
                return found;
        }
        return null;
    }

    QtObject {
        id: asyncPlayer
        signal postTrackChanged()
        property string identity: "AsyncMockPlayer"
        property string trackTitle: "Mock Track"
        property string trackArtist: "Mock Artist"
        property string trackAlbum: ""
        property string trackArtUrl: ""
        property bool isPlaying: false
        property bool canSeek: true
        property bool positionSupported: true
        property bool canGoPrevious: false
        property bool canGoNext: false
        property bool canTogglePlaying: false
        property bool canRaise: false
        property bool canQuit: false
        property real length: 200.0
        property real _pos: 10.0
        property real lastRequestedSeek: -1.0
        // Async MPRIS simulation: setting position leaves readback at 10.0 synchronously.
        property real position: _pos
        onPositionChanged: {
            if (position !== 10.0) {
                lastRequestedSeek = position;
                _pos = 10.0;
                position = 10.0;
            }
        }
    }

    Window {
        id: win
        width: 1024
        height: 700
        visible: true

        Item {
            id: host
            anchors.fill: parent

            property PersistentProperties vis: PersistentProperties {
                property bool dashboard: true
            }
            property CC.Session ccSession: CC.Session {}

            Dashboard.Media {
                id: mediaTab
                width: 968
                visibilities: host.vis
            }

            AudioCC.AudioPane {
                id: audioPane
                session: host.ccSession
            }

            NetCC.VpnDetails {
                id: vpnDetails
                anchors.fill: parent
                session: host.ccSession
            }
        }
    }

    property real seekLyricsPos: -1
    property bool ovBeforeChecked: true
    property bool ovAfterChecked: false
    property string ovBeforeLabel: ""
    property string ovAfterLabel: ""
    property real vpnDialogOpacity: -1
    property real vpnDialogScale: -1
    property bool vpnDialogOpened: false

    Timer {
        id: step1
        interval: 250
        running: true
        onTriggered: {
            // 1. Seed async mock player and trigger seek.moved(0.5) -> target 100.0s.
            Services.Players.mockActive = asyncPlayer;
            Services.Lyrics.previewPosition(42.0);
            const slider = findByProp(mediaTab, it => it.accessibleName === "Playback position" && typeof it.moved === "function");
            if (slider)
                slider.moved(0.5);
            seekLyricsPos = Services.Lyrics.positionSeconds;

            // 2. Seed Studio-bypassed EQ state and toggle override.
            audioPane.applyEqStatusPayload({
                available: true,
                backend: "pipewire-filter-chain",
                enabled: false,
                active: false,
                dropinPresent: true,
                restartRequired: false,
                studioBypass: true,
                studioReason: "Studio low-latency mode active",
                forced: false,
                preset: "flat",
                bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                preampDb: 0.0,
                balance: 0.0,
                mono: false
            });
            const ovBtnBefore = findByProp(audioPane, it => it.label === "Override" || it.label === "Override active");
            if (ovBtnBefore) {
                ovBeforeChecked = !!ovBtnBefore.Accessible.checked && !!ovBtnBefore.toggled;
                ovBeforeLabel = ovBtnBefore.label;
            }
            audioPane.toggleStudioOverride();
            const ovBtnAfter = findByProp(audioPane, it => it.label === "Override" || it.label === "Override active");
            if (ovBtnAfter) {
                ovAfterChecked = !!ovBtnAfter.Accessible.checked && !!ovBtnAfter.toggled;
                ovAfterLabel = ovBtnAfter.label;
            }

            // 3. Seed VPN provider and open editVpnDialog.
            Config.utilities.vpn.provider = [{
                name: "wireguard",
                displayName: "Lab WireGuard",
                interface: "wg0",
                enabled: true
            }];
            host.ccSession.vpn.active = {
                index: 0,
                name: "wireguard",
                displayName: "Lab WireGuard",
                interface: "wg0"
            };
            const dlg = findByProp(vpnDetails, it => typeof it.closeWithAnimation === "function" && typeof it.open === "function");
            if (dlg) {
                dlg.editIndex = 0;
                dlg.providerName = "wireguard";
                dlg.displayName = "Lab WireGuard";
                dlg.interfaceName = "wg0";
                dlg.open();
            }
            step2.start();
        }
    }

    Timer {
        id: step2
        interval: 450
        running: false
        onTriggered: {
            const dlg = findByProp(vpnDetails, it => typeof it.closeWithAnimation === "function" && typeof it.open === "function");
            if (dlg) {
                vpnDialogOpened = !!dlg.opened;
                vpnDialogOpacity = dlg.opacity;
                vpnDialogScale = dlg.scale;
                dlg.closeWithAnimation();
            }
            step3.start();
        }
    }

    Timer {
        id: step3
        interval: 350
        running: false
        onTriggered: {
            console.log(
                "M2_3_R2_QS_OK",
                "seekPos=" + seekLyricsPos,
                "reqSeek=" + asyncPlayer.lastRequestedSeek,
                "ovBefore=" + ovBeforeChecked + ":" + ovBeforeLabel,
                "ovAfter=" + ovAfterChecked + ":" + ovAfterLabel,
                "vpnOpened=" + vpnDialogOpened,
                "vpnOpacity=" + vpnDialogOpacity,
                "vpnScale=" + vpnDialogScale
            );
            Services.Players.mockActive = null;
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )

    xdg = tmp_path / "xdg"
    for sub in ("bin", "config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    # Mock horneroctl so AudioPane.toggleStudioOverride() receives clean JSON without altering host state.
    mock_ctl = xdg / "bin" / "horneroctl"
    mock_ctl.write_text(
        """#!/usr/bin/env python3
import json, sys
args = sys.argv[1:]
forced = "--force" in args
payload = {
    "command": "audio eq",
    "ok": True,
    "message": "ok",
    "data": {
        "enabled": "true" if forced else "false",
        "active": "true" if forced else "false",
        "dropin_present": "true",
        "restart_required": "false",
        "preset": "flat",
        "preamp_db": "0.00",
        "balance": "0.00",
        "mono": "false",
        "forced": "true" if forced else "false",
        "studio_bypass": "true",
        "studio_reason": "Studio low-latency mode active",
        "backend": "pipewire-filter-chain",
        "bands": json.dumps([{"index": i, "freq_hz": 32, "gain_db": 0.0} for i in range(10)]),
    },
}
print(json.dumps(payload))
""",
        encoding="utf-8",
    )
    mock_ctl.chmod(0o755)

    env = {
        "PATH": str(xdg / "bin") + os.pathsep + os.environ["PATH"],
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
    assert "M2_3_R2_QS_OK seekPos=100 reqSeek=100 ovBefore=false:Override ovAfter=true:Override active vpnOpened=true vpnOpacity=1 vpnScale=1" in log, log[-2500:]
    assert "Binding loop detected" not in log, log[-2500:]
    assert "TypeError:" not in log and "ReferenceError:" not in log, log[-2500:]
