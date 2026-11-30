"""Lock surface accessibility contract.

The lock is the one surface a screen-reader user cannot bypass, so
its two controls must keep their Accessible declarations: the
password field (editable text, named, with instructions) and the
Unlock button. Runtime exposure is probed separately by
tests/atspi/run-lock-probe.sh (needs a Wayland session).
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INPUT_FIELD = ROOT / "modules" / "lock" / "InputField.qml"
CENTER = ROOT / "modules" / "lock" / "Center.qml"


def test_password_field_is_named_editable_text():
    src = INPUT_FIELD.read_text()
    assert "Accessible.role: Accessible.EditableText" in src
    assert 'Accessible.name: qsTr("Password")' in src
    assert "Accessible.description:" in src


def test_unlock_button_is_named():
    src = CENTER.read_text()
    assert "Accessible.role: Accessible.Button" in src
    assert 'Accessible.name: qsTr("Unlock")' in src


def test_lock_card_is_large_calm_and_never_crossed_by_the_hairline():
    """VA-14: bigger module, 12 px alert with glyph and alert role, num lock
    never announced, diagonal clipped to the strip left of the centre."""
    from pathlib import Path
    root = Path(__file__).resolve().parent.parent / "modules" / "lock"
    center = (root / "Center.qml").read_text()
    content = (root / "Content.qml").read_text()
    assert "Math.max(520, Config.lock.sizes.centerWidth * centerScale)" in center
    assert "Accessible.role: Accessible.AlertMessage" in center and '"alert-triangle"' in center
    assert "Num lock is ON" not in center and "Num lock and" not in center
    assert "(root.width - center.implicitWidth) / 2" in content, "hairline clipped beside the centre column"


def test_lock_pam_clears_buffer_and_stops_retry_on_unlock():
    pam = (ROOT / "modules" / "lock" / "Pam.qml").read_text()
    unlock_block = pam.split("function onUnlock(): void {", 1)[1].split("}", 1)[0]
    for needle in (
        'root.buffer = ""',
        'root.state = ""',
        'root.fprintState = ""',
        'root.lockMessage = ""',
        "errorRetry.stop()",
        "stateReset.stop()",
        "fprintStateReset.stop()",
        "fprint.abort()",
    ):
        assert needle in unlock_block, needle
    retry_block = pam.split("id: errorRetry", 1)[1].split("Timer {", 1)[0]
    assert "if (root.lock.secure)" in retry_block


def test_lock_unlock_and_media_controls_use_interactive_without_focus_hijack():
    center = CENTER.read_text()
    media = (ROOT / "modules" / "lock" / "Media.qml").read_text()
    assert "if (!activeFocus)\n                            forceActiveFocus();" not in center
    assert "if (!activeFocus)\n                        forceActiveFocus();" not in center
    assert "Interactive {" in center
    assert "activeFocusOnTab: true" in center
    assert "Interactive {" in media
    assert "StateLayer {" not in media
    interactive_block = media.split("Interactive {", 1)[1].split("Glyph {", 1)[0]
    assert "Accessible.role: Accessible.Button" in interactive_block
    assert "Accessible.name: ctl.name" in interactive_block
    outer_before_interactive = media.split("component Control: Rectangle {", 1)[1].split("Interactive {", 1)[0]
    assert "Accessible.role" not in outer_before_interactive
    assert "Accessible.name" not in outer_before_interactive


def test_lock_notif_dock_unloads_when_hidden():
    dock = (ROOT / "modules" / "lock" / "NotifDock.qml").read_text()
    assert "active: !root.contentHidden" in dock
    assert "visible: !root.contentHidden" in dock
    assert "if (root.contentHidden)\n                            return [];" in dock


def test_lock_surface_stops_entrance_anims_and_skips_blur_in_high_contrast():
    surface = (ROOT / "modules" / "lock" / "LockSurface.qml").read_text()
    assert "initAnim.stop();" in surface
    assert "contentInitAnim.stop();" in surface
    assert "unlockAnim.restart();" in surface
    assert "FadeAnim {" in surface
    assert "active: !Config.appearance.highContrast" in surface
    assert "Loader {" in surface
