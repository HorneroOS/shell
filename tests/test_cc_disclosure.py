"""Control Center Progressive Disclosure (R1.5, R5.2) & Visual Personality selector contracts."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, ROOT, _strip_panel_windows, requires_qs


AUDITED_PANES = (
    "modules/controlcenter/appearance/AppearancePane.qml",
    "modules/controlcenter/appearance/sections/LookSection.qml",
    "modules/controlcenter/appearance/sections/AnimationsSection.qml",
    "modules/controlcenter/appearance/sections/AtmosphereSection.qml",
    "modules/controlcenter/appearance/sections/ChromaticSection.qml",
    "modules/controlcenter/appearance/sections/TransparencySection.qml",
    "modules/controlcenter/appearance/sections/BorderSection.qml",
    "modules/controlcenter/appearance/sections/FontsSection.qml",
    "modules/controlcenter/appearance/sections/ScalesSection.qml",
    "modules/controlcenter/appearance/sections/BackgroundSection.qml",
    "modules/controlcenter/windows/WindowsPane.qml",
    "modules/controlcenter/displays/DisplaysPane.qml",
    "modules/controlcenter/experience/ExperiencePane.qml",
    "modules/controlcenter/system/SystemPane.qml",
    "modules/controlcenter/studio/StudioPane.qml",
    "modules/controlcenter/gaming/GamingPane.qml",
    "modules/controlcenter/taskbar/TaskbarPane.qml",
    "modules/controlcenter/taskbar/PopoutSizes.qml",
    "modules/controlcenter/launcher/Settings.qml",
    "modules/controlcenter/updates/UpdatesPane.qml",
    "modules/controlcenter/keybinds/KeybindsPane.qml",
)

JARGON_RE = re.compile(
    r"\b(QML|systemd|hyprctl|Hyprland|JSON|PipeWire\s+quantum|XDG|bezier|trailRatio|horneroctl)\b",
    re.IGNORECASE,
)

UI_STRING_PROP_RE = re.compile(
    r'(?:^|\s)(?:text|label|title|description|summary|intro|Accessible\.name)\s*:\s*(.+)'
)


def _read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def _strip_comments(src: str) -> str:
    out: list[str] = []
    i = 0
    n = len(src)
    in_str: str | None = None
    while i < n:
        ch = src[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(src[i + 1])
                i += 2
                continue
            if ch == in_str:
                in_str = None
            i += 1
            continue
        if ch in ('"', "'", "`"):
            in_str = ch
            out.append(ch)
            i += 1
            continue
        if src.startswith("//", i):
            end = src.find("\n", i)
            i = n if end == -1 else end
            continue
        if src.startswith("/*", i):
            end = src.find("*/", i + 2)
            i = n if end == -1 else end + 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _remove_advanced_disclosure_blocks(src: str) -> str:
    """Remove `AdvancedDisclosure { ... }` subtrees, leaving only Essentials UI."""
    cleaned = _strip_comments(src)
    out: list[str] = []
    idx = 0
    pattern = re.compile(r"\bAdvancedDisclosure\s*\{")
    while idx < len(cleaned):
        m = pattern.search(cleaned, idx)
        if not m:
            out.append(cleaned[idx:])
            break
        out.append(cleaned[idx:m.start()])
        # Preserve the disclosure header metadata (`title:` / `summary:`) up to the first
        # child item or brace while skipping all disclosed inner controls.
        pos = m.end()
        depth = 1
        in_str: str | None = None
        while pos < len(cleaned) and depth > 0:
            ch = cleaned[pos]
            if in_str:
                if ch == "\\" and pos + 1 < len(cleaned):
                    pos += 2
                    continue
                if ch == in_str:
                    in_str = None
                pos += 1
                continue
            if ch in ('"', "'", "`"):
                in_str = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            pos += 1
        idx = pos
    return "".join(out)


def test_advanced_disclosure_component_contracts():
    src = _read("modules/controlcenter/components/AdvancedDisclosure.qml")
    interactive_src = _read("components/controls/Interactive.qml")
    for token in (
        "Accessible.role: Accessible.Button",
        "Accessible.expanded:",
        "Interactive",
        "MotionAnim",
        "FadeAnim",
        "forceExpanded",
        "sectionId",
        "matchSections",
        "requestedSection",
        "qsTr(",
    ):
        assert token in src, f"AdvancedDisclosure.qml missing {token}"

    for key_handler in (
        "Keys.onSpacePressed",
        "Keys.onReturnPressed",
        "Keys.onEnterPressed",
    ):
        assert key_handler in interactive_src, f"Interactive.qml missing {key_handler}"

    # Zero hardcoded hex colors or hardcoded animation durations.
    no_comments = _strip_comments(src)
    assert not re.search(r"#[0-9a-fA-F]{3,8}\b", no_comments), "Hardcoded hex color in AdvancedDisclosure.qml"
    assert not re.search(r"duration\s*:\s*\d+", no_comments), "Hardcoded duration in AdvancedDisclosure.qml"
    assert "StyledRect" not in no_comments


def test_appearance_essentials_has_visual_personality_selector():
    src = _read("modules/controlcenter/appearance/AppearancePane.qml")
    essentials = _remove_advanced_disclosure_blocks(src)
    assert "Config.appearance.personality" in essentials
    assert "Appearance.personality.suggestedWorkspaceFace" in essentials
    assert "Cozy + Signal (Default)" in essentials
    for pid in ("cozy", "signal", "kawaii", "quiet", "neo", "arcade"):
        assert f'id: "{pid}"' in essentials, f"Personality choice {pid} missing from Appearance Essentials"


@pytest.mark.parametrize("rel", AUDITED_PANES)
def test_primary_non_disclosure_labels_have_no_technical_jargon(rel: str):
    essentials = _remove_advanced_disclosure_blocks(_read(rel))
    offenders: list[str] = []
    for lineno, line in enumerate(essentials.splitlines(), start=1):
        m = UI_STRING_PROP_RE.search(line)
        if not m:
            continue
        rhs = m.group(1)
        if "qsTr(" not in rhs and '"' not in rhs and "'" not in rhs:
            continue
        # Only inspect quoted string literals in UI display expressions.
        literals = re.findall(r'"([^"\\]*(?:\\.[^"\\]*)*)"', rhs)
        for lit in literals:
            # Skip single-token identifiers like `paneId` / property names if matched unexpectedly.
            jm = JARGON_RE.search(lit)
            if jm:
                offenders.append(f"L{lineno}: `{jm.group(0)}` in {lit!r}")
    assert not offenders, f"{rel} has technical jargon in primary Essentials UI:\n" + "\n".join(offenders)


@pytest.mark.parametrize("rel", [p for p in AUDITED_PANES if p != "modules/controlcenter/appearance/AppearancePane.qml"])
def test_panes_adopt_advanced_disclosure(rel: str):
    src = _read(rel)
    assert "AdvancedDisclosure" in src, f"{rel} expected to tuck advanced controls inside AdvancedDisclosure"


def test_pane_registry_search_targets_resolve_to_disclosure_sections():
    registry = _read("modules/controlcenter/PaneRegistry.qml")
    targets_block = registry.split("readonly property list<QtObject> searchTargets", 1)[1]
    targets = {
        tid: (pane, section)
        for tid, pane, section in re.findall(
            r'string id:\s*"([^"]+)";\s*readonly property string title:\s*[^;]+;\s*readonly property string pane:\s*"([^"]+)";\s*readonly property string section:\s*"([^"]*)"',
            targets_block,
        )
    }
    expected = {
        "launcher-sizes": ("launcher", "modules/controlcenter/launcher/Settings.qml", "launcher-advanced"),
        "compositor-layout": ("displays", "modules/controlcenter/displays/DisplaysPane.qml", "compositor-layout"),
        "diagnostics": ("system", "modules/controlcenter/system/SystemPane.qml", "diagnostics"),
        "dependencies-recovery": ("updates", "modules/controlcenter/updates/UpdatesPane.qml", "dependencies-recovery"),
    }
    for tid, (pane, pane_file, expected_section) in expected.items():
        assert tid in targets, f"{tid} missing from PaneRegistry.searchTargets"
        got_pane, got_section = targets[tid]
        assert got_pane == pane
        assert got_section == expected_section and got_section != "", f"{tid} section must be {expected_section!r}, got {got_section!r}"
        pane_src = _read(pane_file)
        section_ids = set(re.findall(r'sectionId:\s*"([^"]+)"', pane_src))
        assert got_section in section_ids, f"{pane_file} missing AdvancedDisclosure sectionId {got_section!r} (found {sorted(section_ids)})"


@requires_qs
def test_advanced_disclosure_and_refactored_panes_offscreen_runtime(tmp_path: Path):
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
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config/hornero/shell.json").write_text(_read("config/shell.default.json"), encoding="utf-8")

    probe = root / "shell.qml"
    probe_src = """import QtQuick
import QtQuick.Window
import Quickshell
import qs.config
import qs.services
import qs.modules.controlcenter as CC
import qs.modules.controlcenter.components as CCComp
import qs.modules.controlcenter.appearance as CCAppearance
import qs.modules.controlcenter.windows as CCWindows
import qs.modules.controlcenter.system as CCSystem
import qs.modules.controlcenter.updates as CCUpdates
import qs.modules.controlcenter.keybinds as CCKeybinds

ShellRoot {
    id: shellRoot

    Window {
        id: win
        width: 900
        height: 700
        visible: true

        CC.Session {
            id: mockSession
            root: win
            active: "appearance"
        }

        CCComp.AdvancedDisclosure {
            id: disc
            session: mockSession
            sectionId: "test-advanced"
            title: "Advanced"
            summary: "Test summary"

            Item {
                id: innerChild
                implicitHeight: 24
            }
        }

        CCAppearance.AppearancePane {
            id: appearancePane
            width: 800
            height: 600
            session: mockSession
        }

        CCWindows.WindowsPane {
            id: windowsPane
            width: 800
            height: 600
            session: mockSession
        }

        CCSystem.SystemPane {
            id: systemPane
            width: 800
            height: 600
            session: mockSession
        }

        CCUpdates.UpdatesPane {
            id: updatesPane
            width: 800
            height: 600
            session: mockSession
        }

        CCKeybinds.KeybindsPane {
            id: keybindsPane
            width: 800
            height: 600
            session: mockSession
        }
    }

    Timer {
        interval: 200
        running: true
        repeat: false
        onTriggered: {
            function fail(msg) {
                console.error("CC_DISCLOSURE_FAIL:", msg);
                Qt.exit(1);
            }
            if (disc.expanded !== false || disc.isExpanded !== false)
                fail("AdvancedDisclosure should start collapsed");
            disc.toggle();
            if (disc.expanded !== true || disc.isExpanded !== true)
                fail("toggle() did not expand AdvancedDisclosure");
            disc.toggle();
            if (disc.expanded !== false)
                fail("second toggle() did not collapse AdvancedDisclosure");

            disc.forceExpanded = true;
            if (disc.isExpanded !== true)
                fail("forceExpanded=true did not expand AdvancedDisclosure");
            disc.forceExpanded = false;

            mockSession.navigateTo("appearance", "test-advanced");
            if (disc.expanded !== true)
                fail("session.navigateTo did not auto-expand matching sectionId");

            for (const pid of ["cozy", "signal", "kawaii", "quiet", "neo", "arcade"]) {
                Config.appearance.personality = pid;
                if (Appearance.personality.id !== pid)
                    fail("personality did not switch to " + pid);
            }

            console.log("CC_DISCLOSURE_OFFSCREEN_OK");
            Qt.quit();
        }
    }
}
"""
    probe.write_text(probe_src, encoding="utf-8")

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
        "QT_LOGGING_RULES": "qt.qml.binding.removal.info=false",
    }
    res = subprocess.run(
        ["dbus-run-session", "--", QS, "-p", str(probe)],
        cwd=str(root),
        env=env,
        capture_output=True,
        text=True,
        timeout=30,
    )
    combined = (res.stdout or "") + "\n" + (res.stderr or "")
    assert res.returncode == 0, f"qs exited {res.returncode}:\n{combined}"
    assert "CC_DISCLOSURE_OFFSCREEN_OK" in combined, f"Missing marker:\n{combined}"
    for bad in ("TypeError", "ReferenceError", "Binding loop"):
        assert bad not in combined, f"QML runtime error `{bad}` in output:\n{combined}"
