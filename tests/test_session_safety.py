"""Session-menu safety contract: every session button shows a text label
and destructive actions never fire on a single keypress — Enter, Return
and click must route through the two-step runOrArm confirm, with an
armed state, a Confirm label swap, and Escape/focus-loss disarm."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTENT = ROOT / "modules" / "session" / "Content.qml"


def _text():
    return CONTENT.read_text()


def test_session_buttons_have_labels():
    text = _text()
    buttons = re.findall(r"SessionButton\s*\{", text)
    labels = re.findall(r"label:\s*qsTr\(", text)
    assert len(buttons) == 4, f"expected 4 session buttons, found {len(buttons)}"
    assert len(labels) == 4, f"every session button needs a label, found {len(labels)}"


def test_session_actions_require_arm():
    text = _text()
    assert "armedAction" in text
    # The armed row names the action it will run ("Confirm shut down").
    assert 'qsTr("Confirm %1")' in text
    # No raw execution path on keypress/click: everything goes via runOrArm.
    assert text.count("runOrArm") >= 4
    assert "execDetached" in text
    for pat in ["onEnterPressed: Quickshell", "onReturnPressed: Quickshell",
                "onClicked(): void {\n                Quickshell"]:
        assert pat not in text, f"unconfirmed execution path: {pat!r}"


def test_session_tab_navigation_and_focus_contract():
    text = _text()
    assert "activeFocusOnTab: true" in text
    assert "Keys.onSpacePressed: root.runOrArm(entry.action, entry.command)" in text
    assert "FocusRing {" in text
    assert "FocusMode.reportFocus" in text
    assert "FocusMode.reportPointer" in text
    clicked_block = text.split("function onClicked(): void {", 1)[1].split("}", 1)[0]
    assert "entry.forceActiveFocus(Qt.MouseFocusReason)" in clicked_block
    assert clicked_block.index("entry.forceActiveFocus(Qt.MouseFocusReason)") < clicked_block.index("FocusMode.reportPointer()")
    # Tab/Backtab must be handled before the vimKeybinds guard.
    assert text.index("Qt.Key_Tab") < text.index("if (!Config.session.vimKeybinds)")
    assert "KeyNavigation.up: reboot" in text
    assert "KeyNavigation.down: logout" in text


def test_session_disarms_on_close_and_never_hooks_launcher():
    text = _text()
    assert "onLauncherChanged" not in text
    assert 'root.armedAction = ""' in text
    session_handler = text.split("function onSessionChanged(): void {", 1)[1].split("function runOrArm", 1)[0]
    assert 'root.armedAction = ""' in session_handler


def test_session_wrapper_uses_motion_anim_and_retained_fade():
    wrapper = (ROOT / "modules" / "session" / "Wrapper.qml").read_text()
    assert 'kind: "settle"' in wrapper
    assert 'kind: "exit"' in wrapper
    assert "Choreography.fadeIn" in wrapper
    assert "Choreography.fade" in wrapper
    assert "curves.settle" not in wrapper
