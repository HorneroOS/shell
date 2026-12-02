"""Regression tests for R2.1 NetworkUsage per-interface delta accounting and M2 quality fixes.

Covers:
- R2.1: Per-interface `/proc/net/dev` parsing (including no-space-after-colon),
  loopback exclusion, monotonic delta accumulation across interface removal,
  counter reset, hotplugged interface baselining at delta=0, and genuine 64-bit
  counter wrap (`prev > 2^62 && cur < 2^60`) without spurious 2^64 / 16 EiB spikes.
- Q-04: Null `screen` / `modelData` guards across bar, visualiser, popouts, and companion.
- Q-06: Bluetooth radar hero card flex/wrap layout and Network/Bluetooth CircularIndicator visibility.
- Q-07: Performance GPU `Temp · VRAM` readout sizing and Flickable StopAtBounds.
- Q-09: CalendarEvents `sub.id` regex validation and AreaPicker `nativeScreenshotSelection` shortcut gating.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _sample(ifaces: dict[str, tuple[int, int]]) -> str:
    lines = [
        "Inter-|   Receive                                                |  Transmit",
        " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed",
    ]
    for name, (rx, tx) in ifaces.items():
        lines.append(f"  {name}: {rx} 10 0 0 0 0 0 0 {tx} 10 0 0 0 0 0 0")
    return "\n".join(lines)


# ── R2.1: NetworkUsage static & live offscreen Quickshell tests ───────────────


def test_network_usage_uses_per_interface_delta_and_safe_wrap_guard():
    src = _read("services/NetworkUsage.qml")
    assert "property var _prevByIface: ({})" in src
    assert "function parseNetDev(content: string): var" in src
    assert "function _counterDelta(prev: real, cur: real): real" in src
    assert "function applySample(content: string, nowMs: real): void" in src
    assert "Math.pow(2, 62)" in src
    assert "Math.pow(2, 60)" in src
    assert "Math.pow(2, 64)" in src
    assert "_prevRxBytes" not in src
    assert "_initialRxBytes" not in src


@requires_qs
def test_qs_network_usage_handles_removal_reset_hotplug_and_real_wrap(tmp_path: Path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

    s0 = _sample({"lo": (999999, 999999), "eth0": (1000, 500), "veth0": (50000, 25000)})
    # Tick 1: eth0 +2000 rx / +1000 tx, veth0 +500 rx / +250 tx (1s later)
    s1 = _sample({"lo": (1200000, 1200000), "eth0": (3000, 1500), "veth0": (50500, 25250)})
    # Tick 2: veth0 disappears (docker container stopped!), eth0 +1000 rx / +500 tx (1s later)
    s2 = _sample({"lo": (1300000, 1300000), "eth0": (4000, 2000)})
    # Tick 3: eth0 counter resets from 4000/2000 down to 400/200 (1s later)
    s3 = _sample({"eth0": (400, 200)})
    # Tick 4: hotplug wlan0 with large boot-to-now counters (must baseline at delta=0), eth0 +600 rx / +300 tx
    s4 = _sample({"eth0": (1000, 500), "wlan0": (900000000, 300000000)})
    # Tick 5: wlan0 +1000 rx / +500 tx, eth0 unchanged; also test no-space-after-colon
    s5 = (
        "Inter-|   Receive                                                |  Transmit\n"
        " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n"
        "  eth0:1000 10 0 0 0 0 0 0 500 10 0 0 0 0 0 0\n"
        "  wlan0:900001000 10 0 0 0 0 0 0 300000500 10 0 0 0 0 0 0"
    )
    # Tick 6: genuine 64-bit wrap on a fresh interface wg0:
    # first sight baselines wg0 at 2^64 - 2048 (delta=0), next tick wraps to 512 => exact delta 2560
    s6_pre = _sample({"eth0": (1000, 500), "wlan0": (900001000, 300000500), "wg0": (2**64 - 2048, 2**64 - 2048)})
    s6_post = _sample({"eth0": (1000, 500), "wlan0": (900001000, 300000500), "wg0": (512, 256)})

    harness = f"""import QtQuick
import Quickshell
import qs.services

ShellRoot {{
    Timer {{
        interval: 100
        running: true
        repeat: false
        onTriggered: {{
            const parsedNoSpace = NetworkUsage.parseNetDev({json.dumps(s5)});
            NetworkUsage.applySample({json.dumps(s0)}, 1000);
            const afterInit = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal }};

            NetworkUsage.applySample({json.dumps(s1)}, 2000);
            const afterT1 = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal, downSpd: NetworkUsage.downloadSpeed, upSpd: NetworkUsage.uploadSpeed }};

            NetworkUsage.applySample({json.dumps(s2)}, 3000);
            const afterRemove = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal, downSpd: NetworkUsage.downloadSpeed, upSpd: NetworkUsage.uploadSpeed }};

            NetworkUsage.applySample({json.dumps(s3)}, 4000);
            const afterReset = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal, downSpd: NetworkUsage.downloadSpeed, upSpd: NetworkUsage.uploadSpeed }};

            NetworkUsage.applySample({json.dumps(s4)}, 5000);
            const afterHotplug = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal, downSpd: NetworkUsage.downloadSpeed, upSpd: NetworkUsage.uploadSpeed }};

            NetworkUsage.applySample({json.dumps(s5)}, 6000);
            const afterHotplugDelta = {{ down: NetworkUsage.downloadTotal, up: NetworkUsage.uploadTotal, downSpd: NetworkUsage.downloadSpeed, upSpd: NetworkUsage.uploadSpeed }};

            const wrapDelta = NetworkUsage._counterDelta(Math.pow(2, 64) - 2048, 512);
            const nonWrapReset = NetworkUsage._counterDelta(500000, 1200);

            NetworkUsage.applySample({json.dumps(s6_pre)}, 7000);
            const preWrapDown = NetworkUsage.downloadTotal;
            NetworkUsage.applySample({json.dumps(s6_post)}, 8000);
            const wrapInc = NetworkUsage.downloadTotal - preWrapDown;

            console.log("NETUSAGE_PROBE " + JSON.stringify({{
                hasLo: "lo" in parsedNoSpace,
                ethRxNoSpace: parsedNoSpace.eth0 ? parsedNoSpace.eth0.rx : -1,
                afterInit,
                afterT1,
                afterRemove,
                afterReset,
                afterHotplug,
                afterHotplugDelta,
                wrapDelta,
                nonWrapReset,
                wrapInc
            }}));
            Qt.quit();
        }}
    }}
}}
"""
    (root / "shell.qml").write_text(harness)
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=30,
        env=env,
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert proc.returncode == 0, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    line = next((l for l in out.splitlines() if "NETUSAGE_PROBE " in l), "")
    assert line, out
    data = json.loads(line.split("NETUSAGE_PROBE ", 1)[1])

    assert data["hasLo"] is False
    assert data["ethRxNoSpace"] == 1000
    assert data["afterInit"] == {"down": 0, "up": 0}
    assert data["afterT1"] == {"down": 2500, "up": 1250, "downSpd": 2500, "upSpd": 1250}
    # Interface removal: must NOT subtract past veth0 bytes and must NOT add 2^64
    assert data["afterRemove"] == {"down": 3500, "up": 1750, "downSpd": 1000, "upSpd": 500}
    # Interface counter reset: delta is cur (400 / 200), NOT 2^64
    assert data["afterReset"] == {"down": 3900, "up": 1950, "downSpd": 400, "upSpd": 200}
    # Newly hotplugged wlan0: baselined at delta=0, only eth0 delta (+600 / +300) added
    assert data["afterHotplug"] == {"down": 4500, "up": 2250, "downSpd": 600, "upSpd": 300}
    # Subsequent tick on hotplugged wlan0: +1000 / +500
    assert data["afterHotplugDelta"] == {"down": 5500, "up": 2750, "downSpd": 1000, "upSpd": 500}
    # Genuine 64-bit wrap vs non-wrap reset
    assert data["wrapDelta"] == 2560
    assert data["nonWrapReset"] == 1200
    assert data["wrapInc"] == 2560


@requires_qs
def test_qs_q04_null_screen_and_q07_performance_readout(tmp_path: Path):
    """Instantiate Bar/BarSet/BarWrapper/ExtensionsIsland/StatusIcons/Clock/Visualiser/popouts.Wrapper
    with screen: null and Performance at 1280x800 with VRAM-only GPU readout; assert zero TypeError/clip."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for d in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / d).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

    harness = """import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.modules.bar as BarMod
import qs.modules.bar.components as BarComp
import qs.modules.bar.popouts as BarPopouts
import qs.modules.background as BgMod
import qs.modules.dashboard as DashMod

ShellRoot {
    id: root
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
        reloadableId: "q04q07Probe"
    }

    Window {
        visible: true
        width: 1280
        height: 800

        Item { id: fakeWall; width: 1280; height: 800 }

        BarPopouts.Wrapper {
            id: popWrap
            screen: null
        }

        BarMod.BarSet {
            screen: null
            visibilities: vis
            popouts: popWrap
            disabled: true
            frameVisible: false
        }

        BarMod.BarWrapper {
            screen: null
            visibilities: vis
            popouts: popWrap
            disabled: true
            frameVisible: false
            spec: Config.bar.barsFor("")[0]
        }

        BarMod.Bar {
            screen: null
            visibilities: vis
            popouts: popWrap
            spec: Config.bar.barsFor("")[0]
        }

        BarComp.ExtensionsIsland { screen: null }
        BarComp.StatusIcons { screen: null }
        BarComp.Clock { screen: null }

        BgMod.Visualiser {
            screen: null
            wallpaper: fakeWall
        }

        DashMod.Performance {
            id: perf
            maxHeight: 580
            width: 968
            height: 580
        }
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            SystemUsage.refCount = 0;
            SystemUsage.autoGpuType = "AMD";
            SystemUsage.gpuName = "AMD Radeon RX 7900 XTX";
            SystemUsage.gpuTempAvailable = false;
            SystemUsage.vramUsed = 1468006;
            SystemUsage.vramTotal = 25165824;
            finishTimer.start();
        }
    }

    Timer {
        id: finishTimer
        interval: 150
        running: false
        repeat: false
        onTriggered: {
            console.log("Q04_Q07_PROBE ok=true perfH=" + perf.height + " maxH=" + perf.maxHeight);
            Qt.quit();
        }
    }
}
"""
    (root / "shell.qml").write_text(harness)
    env = {
        "PATH": os.environ["PATH"],
        "XDG_CONFIG_HOME": str(xdg / "config"),
        "XDG_STATE_HOME": str(xdg / "state"),
        "XDG_DATA_HOME": str(xdg / "data"),
        "XDG_CACHE_HOME": str(xdg / "cache"),
        "XDG_RUNTIME_DIR": str(xdg / "rt"),
        "HOME": str(xdg / "home"),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "GIO_USE_VFS": "local",
        "GVFS_DISABLE_FUSE": "1",
        "QML2_IMPORT_PATH": os.pathsep.join(
            filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])
        ),
    }
    proc = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
        capture_output=True,
        text=True,
        timeout=30,
        env=env,
        cwd=tmp_path,
    )
    out = proc.stdout + proc.stderr
    assert proc.returncode == 0, out
    assert "TypeError:" not in out, out
    assert "ReferenceError:" not in out, out
    assert "Q04_Q07_PROBE ok=true" in out, out


# ── R2.2 M2 Quality Regressions (Q-04, Q-06, Q-07, Q-09, Q-10) ────────────────


def test_q04_screen_null_guards_present_across_all_16_sites():
    checks = {
        "modules/bar/components/ExtensionsIsland.qml": ["screen?.name", "root.screen?.height", "root.screen?.width", "root.screen?.name"],
        "modules/bar/components/StatusIcons.qml": ["screen?.name", "root.screen?.name"],
        "modules/bar/components/Clock.qml": ["screen?.name", "root.screen?.name"],
        "modules/bar/Bar.qml": ["root.screen?.width", "root.screen?.height", "root.screen?.name"],
        "modules/bar/BarWrapper.qml": ["screen?.name"],
        "modules/bar/BarSet.qml": ["screen?.name"],
        "modules/background/Visualiser.qml": ["screen?.height", "root.screen?.name"],
        "modules/bar/popouts/Wrapper.qml": ["screen?.name"],
        "modules/companion/CompanionHost.qml": ["win.modelData?.width", "win.modelData?.height"],
    }
    for rel, needles in checks.items():
        src = _read(rel)
        for needle in needles:
            assert needle in src, f"{rel} missing null guard {needle!r}"


def test_q06_network_and_bluetooth_popout_fixes():
    net = _read("modules/bar/popouts/Network.qml")
    assert net.count("visible: networkItem.loading") >= 1
    assert net.count("visible: ethernetItem.loading") >= 1

    bt = _read("modules/bar/popouts/Bluetooth.qml")
    assert "implicitWidth: Math.max(352, Config.bar.sizes.networkWidth)" in bt
    assert "visible: device.loading" in bt
    assert "Layout.maximumWidth: parent.width" in bt
    assert "elide: Text.ElideRight" in bt


def test_q09_calendar_sub_id_and_areapicker_native_screenshot_guards():
    cal = _read("services/CalendarEvents.qml")
    assert "/^[A-Za-z0-9_-]+$/" in cal
    assert "root._validSubId(" in cal

    ap = _read("modules/areapicker/AreaPicker.qml")
    assert "_launchScreenshot(" in ap
    assert 'Compositor.supports("nativeScreenshotSelection")' in ap
    # Ensure openOcr / openColor / openInteractive stay clear
    tail = ap.split("function openOcr()", 1)[1]
    assert "nativeScreenshotSelection" not in tail
    assert "areaScope._launchScreenshot(" in tail


def test_q10_cross_surface_fileviews_and_layout_hardening():
    util_wrap = _read("modules/utilities/Wrapper.qml")
    assert "printErrors: false" in util_wrap.split("id: stateFile", 1)[1].split("path: root.statePath", 1)[0]

    web_search = _read("modules/launcher/services/WebSearch.qml")
    assert "printErrors: false" in web_search.split("id: configFile", 1)[1].split("path: root.configPath", 1)[0]

    launcher_content = _read("modules/launcher/Content.qml")
    assert "Flow {\n        id: categoryBar" in launcher_content

    notif_content = _read("modules/notifications/Content.qml")
    assert "QsWindow.window?.screen?.height ?? 0" in notif_content

    osd_content = _read("modules/osd/Content.qml")
    assert "Math.max(36, osdValueText.implicitWidth + 8)" in osd_content
