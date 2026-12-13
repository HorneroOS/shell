"""Tests for M2 Hornero Welcome Interactive Desktop Builder & Personalities:
- services/welcome_preview_tx.js (personality + experienceMode state machine, pre-2.0.0 crash recovery)
- PersonalizeScene, WorkstationScene, ReadyScene, LiveDesktopMini, Welcome, Window contracts
- Offscreen Quickshell runtime verification (LiveDesktopMini, PreviewTransaction, leave guard, Escape/close revert, pre-2.0.0 recovery)
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs

WELCOME = ROOT / "modules" / "welcome"


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _run_tx_js(expr: str):
    node = shutil.which("node")
    assert node, "node is required for welcome_preview_tx.js tests"
    src = _read("services/welcome_preview_tx.js").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [node, "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, check=True, timeout=20,
    )
    return json.loads(proc.stdout)


def test_preview_tx_tracks_personality_and_experience_mode():
    res = _run_tx_js("""
        let tx = createInitialTx();
        tx = begin(tx, {
            themeId: "hornero-signal-night",
            themeMode: "dark",
            wallpaperPath: "/w/night.png",
            layoutPreset: "hornero-left",
            chromaticActive: false,
            personality: "cozy",
            experienceMode: "everyday",
            workspaceFace: "plate"
        }, 1000, "2026-12-02T00:00:00Z");
        const cleanAtStart = tx.dirty;

        tx = update(tx, { personality: "kawaii" });
        const dirtyPers = tx.dirty;

        tx = update(tx, { experienceMode: "studio", workspaceFace: "trace" });
        const dirtyBoth = tx.dirty;
        const committed = commit(tx);
        const reverted = revert(tx);

        tx = update(tx, { personality: "cozy", experienceMode: "everyday", workspaceFace: "plate" });
        const cleanAfterReset = tx.dirty;

        const invalid = update(tx, { personality: "unknown-pers", experienceMode: "unknown-mode" });
        return { cleanAtStart, dirtyPers, dirtyBoth, committed, reverted, cleanAfterReset, invalid };
    """)
    assert res["cleanAtStart"] is False
    assert res["dirtyPers"] is True
    assert res["dirtyBoth"] is True
    assert res["committed"]["persistPersonality"] is True
    assert res["committed"]["targetPersonality"] == "kawaii"
    assert res["committed"]["persistExperienceMode"] is True
    assert res["committed"]["targetExperienceMode"] == "studio"
    assert res["committed"]["persistWorkspaceFace"] is True
    assert res["committed"]["targetWorkspaceFace"] == "trace"
    assert res["reverted"]["restorePersonality"] is True
    assert res["reverted"]["restoreExperienceMode"] is True
    assert res["reverted"]["restoreWorkspaceFace"] is True
    assert res["reverted"]["baseline"]["personality"] == "cozy"
    assert res["reverted"]["baseline"]["experienceMode"] == "everyday"
    assert res["reverted"]["baseline"]["workspaceFace"] == "plate"
    assert res["cleanAfterReset"] is False
    assert res["invalid"]["staged"]["personality"] == "cozy"
    assert res["invalid"]["staged"]["experienceMode"] == "everyday"


def test_preview_tx_handles_pre_2_0_0_crash_recovery_payloads():
    res = _run_tx_js("""
        const pre200Raw = JSON.stringify({
            schemaVersion: 1,
            active: true,
            dirty: true,
            txId: "tx-170000",
            startedAt: "2026-11-28T00:00:00Z",
            baseline: {
                themeId: "hornero-signal-night",
                themeMode: "dark",
                wallpaperPath: "/usr/share/hornero/wallpapers/hornero-signal-night/hornero-signal-night-01.png",
                layoutPreset: "cockpit",
                chromaticActive: false
            },
            staged: {
                themeId: "hornero-signal-day",
                themeMode: "light",
                wallpaperPath: "/usr/share/hornero/wallpapers/hornero-signal-day/hornero-signal-day-01.png",
                layoutPreset: "hornero-left",
                chromaticActive: false
            }
        });
        const parsed = parse(pre200Raw);
        const needs = needsCrashRecovery(pre200Raw);
        const rev = revert(parsed);
        const malformed = parse("{bad json");
        const empty = parse("");
        return { parsed, needs, rev, malformed, empty };
    """)
    assert res["parsed"]["active"] is True
    assert res["parsed"]["dirty"] is True
    assert res["parsed"]["baseline"]["personality"] == ""
    assert res["parsed"]["baseline"]["experienceMode"] == ""
    assert res["parsed"]["baseline"]["workspaceFace"] == ""
    assert res["parsed"]["staged"]["personality"] == ""
    assert res["parsed"]["staged"]["experienceMode"] == ""
    assert res["parsed"]["staged"]["workspaceFace"] == ""
    assert res["needs"] is True
    assert res["rev"]["restoreTheme"] is True
    assert res["rev"]["restorePersonality"] is False
    assert res["rev"]["restoreExperienceMode"] is False
    assert res["rev"]["restoreWorkspaceFace"] is False
    assert res["malformed"]["active"] is False
    assert res["empty"]["active"] is False


def test_welcome_personalities_and_compositions_static_contracts():
    pers_scene = _read("modules/welcome/scenes/PersonalizeScene.qml")
    for pid in ("cozy", "signal", "kawaii", "quiet", "neo", "arcade"):
        assert f'id: "{pid}"' in pers_scene, f"PersonalizeScene missing personality {pid}"
    assert "Cozy + Signal" in pers_scene

    for comp in ("Cozy Desktop", "Kawaii Desktop", "Signal Night", "Professional Light", "Studio", "Gaming"):
        assert comp in pers_scene, f"PersonalizeScene missing composition {comp}"

    # Verify all wallpapers referenced in PersonalizeScene exist in the verified MIT/CC BY 2.0 tier
    verified_paths = {w["path"] for w in json.loads(_read("modules/welcome/data/wallpapers.json"))["wallpapers"]}
    scene_paths = set(re.findall(r'/usr/share/hornero/wallpapers/[^"\s]+', pers_scene))
    assert scene_paths, "PersonalizeScene must reference verified wallpapers"
    assert scene_paths.issubset(verified_paths), f"Unverified wallpaper paths in PersonalizeScene: {scene_paths - verified_paths}"

    assert "PreviewTransaction.previewPersonality(" in pers_scene
    assert "PreviewTransaction.previewComposition(" in pers_scene
    assert "PreviewTransaction.staged.workspaceFace" in pers_scene
    assert "Config.bar.workspaces.face" in pers_scene
    assert "personalityId: root.activePersonalityId" in pers_scene
    assert "experienceMode: root.activeExperienceMode" in pers_scene
    assert "workspaceFace: root.activeWorkspaceFace" in pers_scene

    prev_tx = _read("modules/welcome/PreviewTransaction.qml")
    assert "comp.workspaceFace" in prev_tx
    assert "Config.bar.workspaces.face" in prev_tx
    assert "_committedWorkspaceFaceToKeep" in prev_tx
    assert "keepSettleTimer" in prev_tx

    mini_qml = _read("modules/welcome/components/LiveDesktopMini.qml")
    assert "Appearance.personality.chipStyle" in mini_qml

    ws_scene = _read("modules/welcome/scenes/WorkstationScene.qml")
    assert "PreviewTransaction.previewExperienceMode(" in ws_scene
    assert "PreviewTxBar" in ws_scene
    assert "Appearance.rounding.small" not in ws_scene
    assert "border.width: 1" not in ws_scene

    ready_scene = _read("modules/welcome/scenes/ReadyScene.qml")
    assert 'qsTr("Visual Personality")' in ready_scene
    assert 'qsTr("Experience Mode")' in ready_scene
    assert 'qsTr("Workspace Face")' in ready_scene
    assert "Welcome.completeFirstFlight()" in ready_scene

    welcome_qml = _read("modules/welcome/Welcome.qml")
    for sym in ("leavePromptVisible", "keepAndContinue", "revertAndContinue", "cancelPendingNavigation"):
        assert sym in welcome_qml, f"Welcome.qml missing {sym}"

    win_qml = _read("modules/welcome/Window.qml")
    assert "Welcome.leavePromptVisible" in win_qml
    assert "PreviewTransaction.revert()" in win_qml


@requires_qs
def test_qs_welcome_builder_runtime_offscreen(tmp_path: Path):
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
    for sub in ("config/hornero", "state/hornero/welcome", "state/hornero/signal", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    # Seed a pre-2.0.0 crash-recovery transaction file (missing personality & experienceMode)
    tx_file = xdg / "state/hornero/welcome-preview-tx.json"
    tx_file.write_text(json.dumps({
        "schemaVersion": 1,
        "active": True,
        "dirty": True,
        "txId": "tx-pre200",
        "startedAt": "2026-11-28T00:00:00Z",
        "baseline": {
            "themeId": "hornero-signal-night",
            "themeMode": "dark",
            "wallpaperPath": "",
            "layoutPreset": "",
            "chromaticActive": False
        },
        "staged": {
            "themeId": "hornero-signal-day",
            "themeMode": "light",
            "wallpaperPath": "",
            "layoutPreset": "",
            "chromaticActive": False
        }
    }), encoding="utf-8")

    (root / "shell.qml").write_text(
        """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.welcome as WelcomeMod
import qs.modules.welcome.components as WelcomeComp

ShellRoot {
    id: shellRoot

    property var _pt: WelcomeMod.PreviewTransaction
    property var _cfg: Config
    property bool _ran: false

    function fail(msg) {
        console.error("WELCOME_M2_FAIL: " + msg);
        Qt.exit(1);
    }

    function assertTrue(cond, msg) {
        if (!cond) {
            fail(msg);
            throw new Error(msg);
        }
    }

    function assertEq(got, exp, msg) {
        if (got !== exp) {
            fail(msg + ": expected " + JSON.stringify(exp) + ", got " + JSON.stringify(got));
            throw new Error(msg);
        }
    }

    Window {
        id: hostWin
        width: 640
        height: 420
        visible: true

        WelcomeComp.LiveDesktopMini {
            id: mini
            anchors.fill: parent
            personalityId: "cozy"
            experienceMode: "everyday"
            layoutPreset: "hornero-left"
            themeName: "hornero-signal-night"
        }
    }

    function runTests() {
        if (shellRoot._ran || !WelcomeMod.PreviewTransaction.ready)
            return;
        shellRoot._ran = true;

        // 1. Pre-2.0.0 crash recovery runs cleanly without corrupting personality
        assertEq(WelcomeMod.PreviewTransaction.ready, true, "PreviewTransaction ready");
        assertEq(WelcomeMod.PreviewTransaction.checkAndRecoverOnStartup(), true, "pre-2.0.0 recovery succeeded");
        assertEq(WelcomeMod.PreviewTransaction.dirty, false, "tx clean after recovery");
        assertEq(Config.appearance.personality, "cozy", "cozy personality preserved after pre-2.0.0 recovery");

        // 2. LiveDesktopMini reflects personality geometry, borders, faces, and experience modes
        mini.personalityId = "kawaii";
        const kawaiiR = mini.miniNormalRadius;
        assertEq(mini.chipStyle, "kawaii", "kawaii chipStyle");
        assertEq(mini.effectiveFace, "morph", "kawaii face");

        mini.personalityId = "arcade";
        const arcadeR = mini.miniNormalRadius;
        assertEq(mini.miniBorderWidth, 2, "arcade 2px bezel");
        assertEq(mini.chipStyle, "stepped", "arcade stepped chips");
        assertEq(mini.effectiveFace, "cockpit", "arcade face");
        assertTrue(kawaiiR > arcadeR, "kawaii radius > arcade radius");

        mini.personalityId = "signal";
        mini.experienceMode = "signal";
        assertEq(mini.effectiveFace, "plate", "signal face");
        assertEq(mini.showInstruments, true, "signal mode shows instruments");

        mini.experienceMode = "focus";
        assertEq(mini.suppressAtmosphere, true, "focus suppresses atmosphere");

        mini.layoutPreset = "dock-bottom";
        assertEq(mini.isBottomDock, true, "dock-bottom topology");
        mini.layoutPreset = "islands";
        assertEq(mini.isIslands, true, "islands topology");

        // 3. PreviewTransaction live preview + revert for personality & experience mode
        WelcomeMod.PreviewTransaction.previewPersonality("neo");
        assertEq(WelcomeMod.PreviewTransaction.dirty, true, "dirty after previewPersonality");
        assertEq(Config.appearance.personality, "neo", "live personality updated");
        assertEq(Appearance.personality.id, "neo", "resolved personality updated");

        WelcomeMod.PreviewTransaction.previewExperienceMode("studio");
        assertEq(Experience.mode, "studio", "live experience mode updated");

        WelcomeMod.PreviewTransaction.revert();
        assertEq(WelcomeMod.PreviewTransaction.dirty, false, "clean after revert");
        assertEq(Config.appearance.personality, "cozy", "personality reverted");
        assertEq(Experience.mode, "everyday", "experience mode reverted");

        // 3b. previewComposition wires workspaceFace (e.g. Studio -> "trace") and reverts cleanly
        WelcomeMod.PreviewTransaction.previewComposition({
            id: "studio",
            name: "Studio",
            personality: "signal",
            experienceMode: "studio",
            workspaceFace: "trace"
        });
        assertEq(WelcomeMod.PreviewTransaction.dirty, true, "dirty after previewComposition(studio)");
        assertEq(WelcomeMod.PreviewTransaction.staged.workspaceFace, "trace", "staged workspaceFace is trace");
        assertEq(Config.bar.workspaces.face, "trace", "live workspaceFace updated to trace");
        mini.personalityId = WelcomeMod.PreviewTransaction.staged.personality;
        mini.workspaceFace = WelcomeMod.PreviewTransaction.staged.workspaceFace;
        assertEq(mini.effectiveFace, "trace", "LiveDesktopMini previews trace for Studio");
        WelcomeMod.PreviewTransaction.revert();
        mini.workspaceFace = "";
        assertEq(Config.bar.workspaces.face, "cozy", "workspaceFace reverted to baseline");
        assertEq(Config.appearance.personality, "cozy", "personality reverted after Studio");

        // 3c. Revert retains _committedPersonalityToKeep / _committedWorkspaceFaceToKeep across PresetApply async finish
        WelcomeMod.PreviewTransaction.previewComposition({
            id: "gaming",
            name: "Gaming",
            personality: "arcade",
            experienceMode: "gaming",
            workspaceFace: "cockpit",
            layoutPreset: "cockpit"
        });
        WelcomeMod.PreviewTransaction.revert();
        assertEq(WelcomeMod.PreviewTransaction._committedPersonalityToKeep, "cozy", "retained baseline personality across PresetApply");
        assertEq(WelcomeMod.PreviewTransaction._committedWorkspaceFaceToKeep, "cozy", "retained baseline workspaceFace across PresetApply");
        Config.appearance.personality = "arcade";
        Config.bar.workspaces.face = "cockpit";
        PresetApply.finished(true, "cockpit");
        assertEq(Config.appearance.personality, "cozy", "PresetApply finish restores baseline personality");
        assertEq(Config.bar.workspaces.face, "cozy", "PresetApply finish restores baseline workspaceFace");

        // 4. Leaving PersonalizeScene while dirty triggers leave prompt & revertAndContinue
        WelcomeMod.Welcome.open("personalize");
        assertEq(WelcomeMod.Welcome.opened, true, "welcome opened");
        assertEq(WelcomeMod.Welcome.currentScene, "personalize", "on personalize");

        WelcomeMod.PreviewTransaction.previewPersonality("arcade");
        assertEq(WelcomeMod.PreviewTransaction.dirty, true, "dirty on personalize");

        WelcomeMod.Welcome.goToScene("ready");
        assertEq(WelcomeMod.Welcome.leavePromptVisible, true, "leave prompt shown when advancing dirty");
        assertEq(WelcomeMod.Welcome.currentScene, "personalize", "still on personalize while prompt open");

        WelcomeMod.Welcome.revertAndContinue();
        assertEq(WelcomeMod.Welcome.leavePromptVisible, false, "prompt dismissed");
        assertEq(WelcomeMod.PreviewTransaction.dirty, false, "reverted on continue");
        assertEq(Config.appearance.personality, "cozy", "personality reverted on continue");
        assertEq(WelcomeMod.Welcome.currentScene, "ready", "advanced to ready");

        // 5. Closing Welcome while dirty auto-reverts
        WelcomeMod.Welcome.goToScene("personalize");
        WelcomeMod.PreviewTransaction.previewPersonality("quiet");
        assertEq(WelcomeMod.PreviewTransaction.dirty, true, "dirty before close");
        WelcomeMod.Welcome.close();
        assertEq(WelcomeMod.Welcome.opened, false, "welcome closed");
        assertEq(WelcomeMod.PreviewTransaction.dirty, false, "clean after close");
        assertEq(Config.appearance.personality, "cozy", "auto-reverted on close");

        console.log("WELCOME_M2_OFFSCREEN_OK");
        Qt.quit();
    }

    Timer {
        interval: 100
        running: true
        repeat: true
        onTriggered: shellRoot.runTests()
    }

    Timer {
        interval: 8000
        running: true
        repeat: false
        onTriggered: {
            if (!shellRoot._ran)
                shellRoot.fail("timed out waiting for PreviewTransaction.ready");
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
        "QML2_IMPORT_PATH": os.pathsep.join(filter(None, [str(root / "plugin" / "qml"), os.environ.get("HORNERO_PLUGIN_QML", "")])),
        "QT_QPA_PLATFORM": "offscreen",
        "LIBGL_ALWAYS_SOFTWARE": "1",
        "QT_QUICK_BACKEND": "software",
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
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log[-2000:]}"
    assert "WELCOME_M2_OFFSCREEN_OK" in log, log[-2000:]
    assert "Binding loop" not in log, log[-2000:]
    assert "TypeError:" not in log, log[-2000:]
    assert "ReferenceError:" not in log, log[-2000:]
