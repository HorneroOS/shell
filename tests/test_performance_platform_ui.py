"""Hornero Performance Platform UI, Kernel Manager, 7 Profiles, Gaming & 6-Personality tests."""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs

CC = ROOT / "modules" / "controlcenter"


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_kernel_manager_ui_contract():
    km = _read("modules/controlcenter/updates/KernelManagerSection.qml")
    updates = _read("modules/controlcenter/updates/UpdatesPane.qml")
    system = _read("modules/controlcenter/system/SystemPane.qml")
    registry = _read("modules/controlcenter/PaneRegistry.qml")

    assert "KernelManagerSection {" in updates
    assert '"kernel-manager"' in registry
    assert 'Actions.openControlCenterSection("updates", "kernel-manager")' in system

    for verb in (
        '["horneroctl", "--json", "kernel", "list"]',
        '["horneroctl", "--json", "kernel", "status"]',
        '["horneroctl", "--json", "kernel", "recommend"]',
        '"horneroctl", "--json", "kernel", "plan"',
        '"horneroctl", "--json", "kernel", verb, root.planKernelId',
    ):
        assert verb in km, verb

    # Safety guards: running/last kernel removal blocked & zero auto-reboot.
    assert "isRemovalBlocked" in km
    assert "root.installedCount <= 1" in km
    assert "k.running" in km
    assert "Hornero never reboots automatically" in km
    for forbidden in ("systemctl reboot", "pacman ", "pkexec "):
        assert forbidden not in km, forbidden

    # Gate 2B/2C contract regressions:
    # - Never fall back d.headers || d.command_line under Headers:
    assert "d.headers || d.command_line" not in km
    assert 'String(d.headers || "")' in km
    assert "d.esp_free_mib" in km
    assert "d.esp_required_mib" in km
    # - Map default_boot_kernel (never catalogue raw.is_default) to Next boot:
    assert "raw.is_default" not in km
    assert "d.default_boot_kernel" in km
    assert "_matchesDefaultBootKernel" in km
    # - UpdatesPane honors session.requestedSection === "kernel-manager":
    assert 'section !== "kernel-manager"' in updates
    assert "session.requestedSection" in updates
    assert "revealSection" in updates


def test_seven_performance_profiles_and_scx_contract():
    perf = _read("modules/controlcenter/power/PerformanceProfilePanel.qml")
    power = _read("modules/controlcenter/power/PowerPane.qml")
    gaming = _read("modules/controlcenter/gaming/GamingPane.qml")
    exp = _read("modules/controlcenter/experience/ExperiencePane.qml")

    assert "PerformanceProfilePanel {" in power
    assert "PerformanceProfilePanel {" in gaming
    assert 'root.session.navigateTo("power", "performance-profiles")' in exp

    for pid in (
        "balanced",
        "performance",
        "development",
        "studio",
        "gaming",
        "competitive-gaming",
        "battery",
    ):
        assert f'"{pid}"' in perf, pid

    for cmd in (
        '["horneroctl", "--json", "perf", "status"]',
        '["horneroctl", "--json", "perf", "list"]',
        '"horneroctl", "--json", "perf", "set", profileId, "--yes"',
        '["horneroctl", "--json", "perf", "scheduler", "status"]',
        '"horneroctl", "--json", "perf", "scheduler", "set", schedId, "--yes"',
        '["horneroctl", "--json", "perf", "scheduler", "disable", "--yes"]',
    ):
        assert cmd in perf, cmd

    assert "Undo.offerCommand" in perf
    assert "Applies at runtime" in perf
    assert "Reboot required for EAC kernel" in perf

    # Gate 2B/2C contract regressions:
    # - Native EEVDF ("eevdf (native)" / "eevdf" / "") detected cleanly for Disable button & Undo:
    assert "_isNativeEevdf" in perf
    assert '"eevdf (native)"' in perf
    assert "!root._isNativeEevdf(root.activeScheduler)" in perf
    assert "!root._isNativeEevdf(prev)" in perf
    # - mutProc preserves reboot_required / reboot_actions / systemd_slice before refresh:
    mut_block = perf.split("id: mutProc", 1)[1].split("ChannelPanel {", 1)[0]
    for key in ("d.reboot_required", "d.reboot_actions", "d.systemd_slice"):
        assert key in mut_block, f"mutProc must read {key} before refreshing"


def test_gaming_epic_and_fortnite_contract():
    gaming = _read("modules/controlcenter/gaming/GamingPane.qml")
    detail = _read("modules/apps/AppDetailView.qml")
    showcase = _read("modules/welcome/scenes/ShowcaseScene.qml")

    assert '"epic-games-launcher"' in gaming
    assert '"fortnite"' in gaming
    assert 'AppsStore.open("epic-games-launcher")' in gaming
    assert 'AppsStore.open("fortnite")' in gaming
    assert "never guarantees upstream Epic/EAC server-side acceptance" in gaming
    assert "never overrides Epic's supported Proton runtime" in gaming

    # Gate 2B/2C GamingPane disclosure & EAC copy alignment:
    essentials, advanced = gaming.split("AdvancedDisclosure {", 1)
    assert "systemd-boot-cachyos-signed" not in essentials
    assert "systemd-boot-cachyos-signed" in advanced
    assert "linux-cachyos-eac" in advanced
    assert "Kernel-level anti-cheat is unsupported" not in gaming

    assert "launcherManaged" in detail
    assert "requiresLauncher" in detail
    assert "antiCheat" in detail
    assert "Hornero never bypasses authentication or invents deep links" in detail
    assert "Actions.openApps(\"collections\")" in showcase


def test_store_js_parses_launcher_managed_and_anticheat_metadata():
    node = shutil.which("node")
    if not node:
        pytest.skip("node required")
    src = _read("services/store.js").replace(".pragma library", "", 1)
    sample = {
        "command": "store list",
        "ok": True,
        "message": "ok",
        "data": {
            "apps": json.dumps([
                {
                    "id": "fortnite",
                    "name": "Fortnite",
                    "backend": "guided",
                    "provenance": "guided_setup_required",
                    "is_open_source": False,
                    "requires_account": True,
                    "launcher_managed": True,
                    "requires_launcher": "epic-games-launcher",
                    "anti_cheat": "eac-linux-v2",
                }
            ])
        },
    }
    proc = subprocess.run(
        [node, "-e", src + f"\nconsole.log(JSON.stringify(parseStoreList({json.dumps(sample)}, 'en')));"],
        capture_output=True,
        text=True,
        check=True,
        timeout=15,
    )
    out = json.loads(proc.stdout)
    app = out["apps"][0]
    assert app["requiresAccount"] is True
    assert app["launcherManaged"] is True
    assert app["requiresLauncher"] == "epic-games-launcher"
    assert app["antiCheat"] == "eac-linux-v2"
    assert out["apps"] and run_primary_kind(node, src, app) == "guide"


def run_primary_kind(node: str, src: str, app: dict) -> str:
    proc = subprocess.run(
        [node, "-e", src + f"\nconsole.log(JSON.stringify(primaryActionKind({json.dumps(app)}, null)));"],
        capture_output=True,
        text=True,
        check=True,
        timeout=15,
    )
    return json.loads(proc.stdout)


def test_deck_miniature_and_clearink_motion_and_software_guards():
    deck = _read("modules/controlcenter/experience/DeckMiniature.qml")
    assert "Easing.OutCubic" not in deck
    assert "Choreography.animated && !Choreography.reducedMotion" in deck
    assert 'kind: "enter"' in deck

    halo = _read("components/clearink/ClearInkHalo.qml")
    assert "GraphicsInfo.api !== GraphicsInfo.Software" in halo
    assert "ShaderEffect.Error" in halo


@requires_qs
def test_qs_control_center_new_surfaces_6_personalities_and_reduced_motion(tmp_path):
    if shutil.which("dbus-run-session") is None:
        pytest.skip("NOT RUN: dbus-run-session is not installed")

    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp", "examples"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.components.motion
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.updates as CCUpdates
import qs.modules.controlcenter.power as CCPower
import qs.modules.apps as AppsMod

ShellRoot {
    id: shell

    Window {
        id: win
        width: 960
        height: 720
        visible: true

        CC.Session {
            id: ccSession
            root: win
        }

        CCUpdates.KernelManagerSection {
            id: km
            width: 600
            session: ccSession
        }

        CCPower.PerformanceProfilePanel {
            id: perfPanel
            width: 600
        }

        AppsMod.AppCard {
            id: card
            width: 320
            app: ({
                id: "fortnite",
                name: "Fortnite",
                publisher: "Epic Games",
                summary: "Launcher-managed proprietary game",
                provenance: "guided_setup_required",
                backend: "guided",
                isOpenSource: false,
                installed: false,
                updateAvailable: false
            })
        }
    }

    Timer {
        interval: 250
        running: true
        onTriggered: {
            const report = { personalities: [], reduced: {} };
            for (const pid of ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"]) {
                Config.appearance.personality = pid;
                report.personalities.push({
                    id: Appearance.personality.id,
                    cardRadius: card.radius,
                    borderWidth: card.border.width
                });
            }
            Config.appearance.highContrast = true;
            report.highContrastBorder = card.border.width;
            Config.appearance.highContrast = false;
            Config.appearance.reducedMotion = true;
            report.reduced = {
                reducedMotion: Choreography.reducedMotion,
                quick: Choreography.quick,
                settle: Choreography.settle,
                fade: Choreography.fade,
                spatial: Choreography.spatial
            };
            console.log("PERF_UI " + JSON.stringify(report));
            Qt.quit();
        }
    }
}
""",
        encoding="utf-8",
    )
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
    lines = [ln for ln in log.splitlines() if "PERF_UI " in ln]
    assert lines, f"PERF_UI probe failed:\n{log[-3000:]}"
    rep = json.loads(lines[-1].split("PERF_UI ", 1)[1])
    assert [p["id"] for p in rep["personalities"]] == ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"]
    radii = {p["id"]: p["cardRadius"] for p in rep["personalities"]}
    assert radii["kawaii"] > radii["cozy"] > radii["signal"] > radii["arcade"], radii
    assert rep["highContrastBorder"] == 1
    assert rep["reduced"] == {
        "reducedMotion": True,
        "quick": 0,
        "settle": 0,
        "fade": 90,
        "spatial": False,
    }
    loops = [ln for ln in log.splitlines() if "Binding loop detected" in ln]
    assert not loops, "\n".join(loops[:20])
