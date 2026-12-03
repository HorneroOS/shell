"""Keep-awake (`general.idle.keepAwake`, IdleInhibitor, IdleMonitors, LogindManager) tests.

Verifies that native keep-awake disables Hornero's IdleMonitor timers
(lock, DPMS off, suspend), exposes a mapped 1x1 Wayland.IdleInhibitor
window for Hyprland and Niri, acquires a native systemd-logind idle:sleep
block inhibitor without external daemons, and stays synchronized with
Control Center and Utilities controls.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import tempfile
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


def test_keep_awake_static_architecture_and_compositor_contracts():
    shell_qml = _read("shell.qml")
    assert "IdleInhibitor.enabled" in shell_qml
    assert "IdleMonitors {" in shell_qml

    inhibitor_qml = _read("services/IdleInhibitor.qml")
    assert "Config.general.idle.keepAwake" in inhibitor_qml
    assert "function setKeepAwake(" in inhibitor_qml
    assert "onKeepAwakeChanged" in inhibitor_qml
    # Wayland.IdleInhibitor needs a non-zero mapped surface on Hyprland/Niri.
    assert "implicitWidth: 1" in inhibitor_qml
    assert "implicitHeight: 1" in inhibitor_qml
    assert "visible: props.enabled" in inhibitor_qml
    assert "exclusionMode: ExclusionMode.Ignore" in inhibitor_qml
    # Preserve _strip_panel_windows compatibility.
    assert re.search(r"window: PanelWindow \{.*?\n        \}\n", inhibitor_qml, re.S)

    experience_qml = _read("services/Experience.qml")
    assert "implicitWidth: 1" in experience_qml
    assert "implicitHeight: 1" in experience_qml
    assert "visible: root.idleInhibit" in experience_qml
    assert re.search(r"window: PanelWindow \{.*?\n        \}\n", experience_qml, re.S)

    monitors_qml = _read("modules/IdleMonitors.qml")
    assert "IdleInhibitor.enabled" in monitors_qml
    assert "Experience.idleInhibit" in monitors_qml
    assert "keepAwakeActive" in monitors_qml
    assert "enabled: !keepAwakeActive" in monitors_qml
    assert "blockIdleSleep: !root.lockOnly && root.keepAwakeActive" in monitors_qml

    hdr = _read("plugin/src/Hornero/Internal/logindmanager.hpp")
    cpp = _read("plugin/src/Hornero/Internal/logindmanager.cpp")
    assert "blockIdleSleep" in hdr
    assert '"Inhibit", "idle:sleep"' in cpp
    assert '"block"' in cpp
    assert "releaseIdleSleepBlockInhibitor()" in cpp

    # Control Center & Utilities keep-awake switches stay synchronized.
    card_qml = _read("modules/utilities/cards/IdleInhibit.qml")
    assert "IdleInhibitor.setKeepAwake(checked, true)" in card_qml
    idle_panel_qml = _read("modules/controlcenter/power/IdleBatteryPanel.qml")
    assert "IdleInhibitor.enabled" in idle_panel_qml
    assert "IdleInhibitor.setKeepAwake(checked, true)" in idle_panel_qml
    lock_pane_qml = _read("modules/controlcenter/lockscreen/LockScreenPane.qml")
    assert "IdleInhibitor.enabled" in lock_pane_qml
    assert "IdleInhibitor.setKeepAwake(checked, true)" in lock_pane_qml


def _run_keep_awake_probe(tmp_path: Path, shell_qml: str) -> dict:
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "shell.qml").write_text(shell_qml, encoding="utf-8")

    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as xdg_raw:
        xdg = Path(xdg_raw)
        for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
            (xdg / sub).mkdir(parents=True)
        (xdg / "rt").chmod(0o700)
        (xdg / "config/hornero/shell.json").write_text((ROOT / "config/shell.default.json").read_text())

        qml_paths = []
        build_qml = ROOT / "build" / "qml"
        if build_qml.is_dir():
            qml_paths.append(str(build_qml))
        qml_paths.append(str(root / "plugin" / "qml"))
        if os.environ.get("HORNERO_PLUGIN_QML"):
            qml_paths.append(os.environ["HORNERO_PLUGIN_QML"])

        env = {
            "PATH": os.environ["PATH"],
            "XDG_CONFIG_HOME": str(xdg / "config"),
            "XDG_STATE_HOME": str(xdg / "state"),
            "XDG_DATA_HOME": str(xdg / "data"),
            "XDG_CACHE_HOME": str(xdg / "cache"),
            "XDG_RUNTIME_DIR": str(xdg / "rt"),
            "HOME": str(xdg / "home"),
            "QML2_IMPORT_PATH": os.pathsep.join(qml_paths),
            "QT_QPA_PLATFORM": "offscreen",
            "LIBGL_ALWAYS_SOFTWARE": "1",
        }
        proc = subprocess.run(
            ["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
            capture_output=True,
            text=True,
            timeout=30,
            env=env,
            cwd=tmp_path,
        )
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    shutil.rmtree(root, ignore_errors=True)
    lines = [ln for ln in log.splitlines() if "KEEP_AWAKE_PROBE " in ln]
    assert lines, f"probe never reported KEEP_AWAKE_PROBE:\n{log[-3000:]}"
    return json.loads(lines[-1].split("KEEP_AWAKE_PROBE ", 1)[1])


@requires_qs
def test_keep_awake_disables_idle_lock_dpms_and_suspend_monitors(tmp_path):
    shell_qml = """import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.modules as Modules
import qs.modules.lock as LockMod

ShellRoot {
    id: shell

    property var report: ({})

    LockMod.Lock {
        id: realLock
        lockOwner: false
    }

    Modules.IdleMonitors {
        id: monitors
        lock: realLock
    }

    Timer {
        interval: 220
        running: true
        onTriggered: {
            try {
                function findInScope(obj, prefix) {
                    const out = [];
                    if (!obj)
                        return out;
                    const dataList = obj.data;
                    if (dataList) {
                        for (let i = 0; i < dataList.length; i++) {
                            const k = dataList[i];
                            if (!k)
                                continue;
                            if (String(k).indexOf(prefix) === 0)
                                out.push(k);
                            const sub = findInScope(k, prefix);
                            for (let j = 0; j < sub.length; j++)
                                out.push(sub[j]);
                        }
                    }
                    if (obj.instances) {
                        for (let i = 0; i < obj.instances.length; i++) {
                            const inst = obj.instances[i];
                            if (inst && String(inst).indexOf(prefix) === 0)
                                out.push(inst);
                        }
                    }
                    return out;
                }

                const initActive = IdleInhibitor.enabled;
                const initKeepAwakeActive = monitors.keepAwakeActive;
                const initMonitorsEnabled = monitors.enabled;

                const initBlockProp = monitors.logindManager ? monitors.logindManager.blockIdleSleep : null;

                const idleMons = [];
                if (monitors.idleVariants && monitors.idleVariants.instances) {
                    for (let i = 0; i < monitors.idleVariants.instances.length; i++)
                        idleMons.push(monitors.idleVariants.instances[i]);
                }
                const activeWhileAwake = idleMons.filter(m => m.enabled).length;

                // Turn Keep Awake OFF -> monitors must re-enable.
                IdleInhibitor.setKeepAwake(false, false);
                const afterOffInhibitor = IdleInhibitor.enabled;
                const afterOffKeepAwakeActive = monitors.keepAwakeActive;
                const afterOffMonitorsEnabled = monitors.enabled;
                const afterOffBlockProp = monitors.logindManager ? monitors.logindManager.blockIdleSleep : null;

                // Turn Keep Awake back ON via Config -> monitors must disable again.
                Config.general.idle.keepAwake = false;
                Config.general.idle.keepAwake = true;
                const afterConfigOnInhibitor = IdleInhibitor.enabled;
                const afterConfigOnKeepAwakeActive = monitors.keepAwakeActive;
                const afterConfigOnMonitorsEnabled = monitors.enabled;
                const afterConfigOnBlockProp = monitors.logindManager ? monitors.logindManager.blockIdleSleep : null;

                // Ensure unauthenticated unlock action is never honored.
                monitors.handleIdleAction("unlock");

                shell.report = {
                    initActive: initActive,
                    initKeepAwakeActive: initKeepAwakeActive,
                    initMonitorsEnabled: initMonitorsEnabled,
                    initBlockProp: initBlockProp,
                    monitorCount: idleMons.length,
                    activeWhileAwake: activeWhileAwake,
                    afterOffInhibitor: afterOffInhibitor,
                    afterOffKeepAwakeActive: afterOffKeepAwakeActive,
                    afterOffMonitorsEnabled: afterOffMonitorsEnabled,
                    afterOffBlockProp: afterOffBlockProp,
                    afterConfigOnInhibitor: afterConfigOnInhibitor,
                    afterConfigOnKeepAwakeActive: afterConfigOnKeepAwakeActive,
                    afterConfigOnMonitorsEnabled: afterConfigOnMonitorsEnabled,
                    afterConfigOnBlockProp: afterConfigOnBlockProp,
                    lockedState: realLock.lock.locked
                };
                console.log("KEEP_AWAKE_PROBE " + JSON.stringify(shell.report));
            } finally {
                Qt.quit();
            }
        }
    }
}
"""
    rep = _run_keep_awake_probe(tmp_path / "probe", shell_qml)
    assert rep["initActive"] is True, rep
    assert rep["initKeepAwakeActive"] is True, rep
    assert rep["initMonitorsEnabled"] is False, rep
    assert rep["initBlockProp"] is True, rep
    assert rep["monitorCount"] == 3, rep
    assert rep["activeWhileAwake"] == 0, rep

    assert rep["afterOffInhibitor"] is False, rep
    assert rep["afterOffKeepAwakeActive"] is False, rep
    assert rep["afterOffMonitorsEnabled"] is True, rep
    assert rep["afterOffBlockProp"] is False, rep

    assert rep["afterConfigOnInhibitor"] is True, rep
    assert rep["afterConfigOnKeepAwakeActive"] is True, rep
    assert rep["afterConfigOnMonitorsEnabled"] is False, rep
    assert rep["afterConfigOnBlockProp"] is True, rep
    assert rep["lockedState"] is False, rep
