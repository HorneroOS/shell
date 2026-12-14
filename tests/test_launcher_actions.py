"""Launcher actions: shipped defaults stay visible despite persisted overrides.

Static QML contract tests (no compositor needed): shell.json
wholesale-replaces Config.launcher.actions, so Actions.qml must merge
baked-in defaults by name instead of trusting the persisted list.
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ACTIONS = (ROOT / "modules" / "launcher" / "services" / "Actions.qml").read_text()
DEFAULTS = (ROOT / "config" / "LauncherConfig.qml").read_text()


def test_welcome_action_shipped_in_defaults():
    assert re.search(r'name:\s*"Welcome"', DEFAULTS), "no Welcome default action"
    # The welcome IPC handler requires its page argument: an arg-less
    # open is rejected ("Too few arguments"), so the shipped command
    # must name the start page explicitly.
    m = re.search(r'name:\s*"Welcome".*?command:\s*\[(.*?)\]',
                  DEFAULTS, re.DOTALL)
    assert m, "Welcome default has no command"
    assert '"start"' in m.group(1), \
        "Welcome command must pass the start page explicitly"


def test_actions_merge_baked_defaults_by_name():
    # A pristine defaults instance must exist alongside the live config.
    assert "bakedDefaults" in ACTIONS, "no baked-defaults instance"
    assert re.search(r"LauncherConfig\s*\{", ACTIONS), \
        "baked defaults must come from LauncherConfig"
    # Merge keyed by action name: persisted edits win, new defaults appear.
    assert "byName" in ACTIONS or "by_name" in ACTIONS, "no by-name merge"
    assert "bakedDefaults.actions" in ACTIONS, "defaults list not merged"


def test_actions_never_trust_persisted_list_alone():
    # The old wholesale-replace expression must be gone: every shipped
    # default would otherwise stay invisible for existing users.
    bare = re.search(r"model:\s*Config\.launcher\.actions\.filter", ACTIONS)
    assert bare is None, "persisted list used without defaults merge"


CONTENT = (ROOT / "modules" / "launcher" / "Content.qml").read_text()


def test_ask_hornero_action_and_ai_prompt_route():
    m = re.search(r'name:\s*"Ask Hornero".*?command:\s*\[(.*?)\]',
                  DEFAULTS, re.DOTALL)
    assert m and '"autocomplete", "ai"' in m.group(1)
    # `>ai <prompt>` asks inline (slice 3): Content.qml activates the
    # AiItem and never talks to Hermes/horneroctl or the companion IPC
    # directly — InlineAsk owns the horneroctl call.
    assert '"companion", "ask", prompt' not in CONTENT
    assert '"horneroctl", "assistant"' not in CONTENT


APPLIST = (ROOT / "modules" / "launcher" / "AppList.qml").read_text()


def test_windows_provider_shipped_and_focuses_via_compositor():
    m = re.search(r'name:\s*"Windows".*?command:\s*\[(.*?)\]',
                  DEFAULTS, re.DOTALL)
    assert m and '"autocomplete", "win"' in m.group(1)
    # `>win <query>` state is routed by the provider registry
    # (shell#250 slice 1); filtering moved from AppList into the
    # Windows provider, which reads compositor-agnostic window summaries…
    assert '"win"' in APPLIST
    assert "Windows.query" in APPLIST
    windows = (ROOT / "modules" / "launcher" / "services" / "Windows.qml").read_text()
    assert "Compositor.allWindowSummaries()" in windows
    # …and activation focuses through the Compositor service only.
    assert "Compositor.focusWindow(" in windows
    assert "Hypr." not in windows
    item = (ROOT / "modules" / "launcher" / "items" / "WindowItem.qml").read_text()
    assert "Windows.activate" in item
    assert "horneroctl" not in item and "horneroctl" not in windows


def test_file_provider_bounded_and_opens_via_xdg():
    m = re.search(r'name:\s*"Files".*?command:\s*\[(.*?)\]',
                  DEFAULTS, re.DOTALL)
    assert m and '"autocomplete", "file"' in m.group(1)
    assert '"file"' in APPLIST
    # Slice 2 registry migration: the bounded logic moved from
    # AppList into the Files provider service (contract preserved,
    # see tests/test_launcher_files.py for executable bounds).
    files = (ROOT / "modules" / "launcher" / "services" / "Files.qml").read_text()
    assert "buildFindArgs" in files and "rankResults" in files
    assert '"xdg-open"' in files
    item = (ROOT / "modules" / "launcher" / "items" / "FileItem.qml").read_text()
    assert "Providers.activate" in item


def test_transition_never_snapshots_model_values():
    # Async providers (file search) fill model.values after the state
    # transition; a PropertyAction on "values" re-applied the empty
    # state-entry snapshot and emptied the list (live regression).
    assert 'properties: "values,delegate"' not in APPLIST
    assert 'properties: "delegate"' in APPLIST


def test_launcher_ai_inline_provider():
    app_list = (ROOT / "modules/launcher/AppList.qml").read_text()
    assert '"ai"' in app_list
    assert 'name: "ai"' in app_list
    assert "aiItem" in app_list
    item = (ROOT / "modules/launcher/items/AiItem.qml").read_text()
    assert 'InlineAsk.ask(root.question, "launcher")' in item
    assert 'InlineAsk.cancel("launcher")' in item
    service = (ROOT / "services/InlineAsk.qml").read_text()
    assert "pragma Singleton" in service
    assert '"horneroctl", "assistant", "ask"' in service
    assert '"--stream"' in service
    # The launcher never talks to Hermes directly and never approves.
    assert "8642" not in service
    assert '"assistant", "approve"' not in service
    assert '"assistant", "clarify"' not in service


def test_launcher_ai_enter_stays_inline():
    content = (ROOT / "modules/launcher/Content.qml").read_text()
    # Enter on >ai activates the inline item; it must not forward to
    # the companion chat IPC or close the launcher anymore.
    assert "currentItem.onClicked();" in content
    assert 'companion", "ask"' not in content


def test_launcher_ai_list_grows_with_answer():
    app_list = (ROOT / "modules/launcher/AppList.qml").read_text()
    # Fixed-height rows would clip the streamed answer (found live).
    assert 'state === "ai"' in app_list
    assert "currentItem?.implicitHeight" in app_list


def test_random_wallpaper_action_uses_internal_wallpapers_service():
    import json

    m = re.search(r'name:\s*"Random".*?command:\s*\[(.*?)\]', DEFAULTS, re.DOTALL)
    assert m, "Random default action not found"
    assert '"wallpaper", "random"' in m.group(1)

    factory = json.loads((ROOT / "config" / "shell.default.json").read_text(encoding="utf-8"))
    random_actions = [a for a in factory["launcher"]["actions"] if a.get("name") == "Random"]
    assert len(random_actions) == 1
    assert random_actions[0]["command"] == ["wallpaper", "random"]

    random_branch = 'command[0] === "wallpaper" && command.length > 1 && command[1] === "random"'
    gallery_branch = 'command[0] === "wallpaper" || (command[0] === "autocomplete" && command.length > 1 && command[1] === "wallpaper")'
    assert random_branch in ACTIONS
    assert gallery_branch in ACTIONS
    assert ACTIONS.index(random_branch) < ACTIONS.index(gallery_branch)
    assert "Wallpapers.randomWallpaper()" in ACTIONS
