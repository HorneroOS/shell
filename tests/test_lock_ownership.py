"""Lock ownership: one session, one locker (shell#24).

All in-shell session-lock acquisition must route through
Lock.requestLock(); a raw `locked = true` write anywhere else is the
reentrant path that kills quickshell (upstream quickshell#1054).
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
LOCK_QML = ROOT / "modules" / "lock" / "Lock.qml"
IDLE_QML = ROOT / "modules" / "IdleMonitors.qml"
DOC = ROOT / "docs" / "LOCKING.md"


def test_single_acquisition_point():
    """Only Lock.qml writes `locked = true`, inside requestLock's probe."""
    src = LOCK_QML.read_text()
    assert "function requestLock()" in src
    assert "foreignLockerProbe" in src
    # Exactly one acquisition write, in the probe's onExited handler.
    assert src.count("lock.locked = true") + src.count("lock.locked=true") == 1
    assert "if (!lock.locked)" in src
    # Redundant-request and in-flight guards present.
    assert "lockRequestPending" in src
    # Fail-open on probe error, refuse on foreign locker.
    assert "fail-open" in src or "fail open" in src
    assert "hyprlock" in src


def test_no_bypass_writes():
    """No QML outside Lock.qml acquires the session lock."""
    offenders = []
    for path in list((ROOT / "modules").rglob("*.qml")) + list(
        (ROOT / "services").rglob("*.qml")
    ):
        if path == LOCK_QML:
            continue
        text = path.read_text(errors="ignore")
        if "locked = true" in text or "locked=true" in text:
            offenders.append(str(path.relative_to(ROOT)))
    assert not offenders, f"lock acquisition outside requestLock(): {offenders}"


def test_idle_routes_through_guard():
    """Idle/logind lock paths call requestLock, never write directly."""
    src = IDLE_QML.read_text()
    assert "requestLock()" in src
    assert "locked = true" not in src and "locked=true" not in src


def test_no_unauthenticated_unlock_path():
    """Unlocking requires PAM success inside Pam.qml (shell#257).

    Quickshell IPC and CustomShortcuts are reachable by any same-user
    process / keybind, so Lock.qml must not expose an `unlock` IPC
    function or shortcut that unlocks directly. Only successful PAM
    completion in Pam.qml may trigger authenticationSucceeded.
    """
    src = LOCK_QML.read_text()
    assert "function unlock()" not in src
    assert "signal unlock" not in src
    assert 'name: "unlock"' not in src
    # The lock IPC target stays, but read-only plus lock request only.
    assert "function isLocked()" in src
    assert "function lock()" in src
    pam = (ROOT / "modules" / "lock" / "Pam.qml").read_text()
    assert pam.count("root.completeAuthentication()") == 2  # passwd + fprint success
    assert "PamResult.Success" in pam


def test_unlock_requires_pam_success():
    """Public actions and idle/logind events cannot clear a session lock."""
    lock = LOCK_QML.read_text()
    pam_path = ROOT / "modules" / "lock" / "Pam.qml"
    pam = pam_path.read_text()
    surface = (ROOT / "modules" / "lock" / "LockSurface.qml").read_text()
    idle = IDLE_QML.read_text()

    assert 'name: "unlock"' not in lock
    assert "signal unlock" not in lock
    assert "function isLocked()" in lock
    lock_handler = lock.split('target: "lock"', 1)[1]
    assert re.findall(r"function\s+(\w+)\s*\(", lock_handler) == [
        "lock",
        "isLocked",
    ]
    assert "function onUnlockRequested" not in idle
    assert "onUnlockRequested: {}" in idle
    assert 'action === "unlock"' in idle
    assert "ignoring unauthenticated unlock idle action" in idle

    # Authentication success has a separate signal; never shadow or invoke
    # WlSessionLock.unlock() directly from a UI or IPC action.
    native_unlock_calls = []
    for path in list((ROOT / "modules").rglob("*.qml")) + list(
        (ROOT / "services").rglob("*.qml")
    ):
        matches = re.findall(
            r"(?:root\.)?lock(?:\.lock)?\.unlock\s*\(", path.read_text()
        )
        native_unlock_calls.extend([path] * len(matches))
    assert not native_unlock_calls, native_unlock_calls

    completions = pam.split("onCompleted: res =>")[1:]
    assert len(completions) == 2
    for completion in completions:
        assert "PamResult.Success" in completion
        assert (
            completion.index("PamResult.Success")
            < completion.index("root.completeAuthentication()")
        )
    assert pam.count("root.completeAuthentication()") == 2
    assert "signal authenticationSucceeded" in pam
    assert "function completeAuthentication()" in pam
    assert "authenticationSucceeded()" in pam
    assert "fprint.abort()" in pam
    assert "target: root.pam" in surface
    assert "function onAuthenticationSucceeded()" in surface
    assert 'property: "locked"' in surface

    auth_bypass_calls = []
    for path in ROOT.rglob("*.qml"):
        if path == pam_path:
            continue
        if re.search(
            r"\b(?:authenticationSucceeded|completeAuthentication)\s*\(",
            path.read_text(),
        ):
            auth_bypass_calls.append(str(path.relative_to(ROOT)))
    assert not auth_bypass_calls, (
        f"PAM success signals must only originate in the PAM component: {auth_bypass_calls}"
    )

    bypass_writes = []
    for path in list((ROOT / "modules").rglob("*.qml")) + list(
        (ROOT / "services").rglob("*.qml")
    ):
        if path == ROOT / "modules" / "lock" / "LockSurface.qml":
            continue
        if re.search(
            r"(?:root\.)?lock(?:\.lock)?\.locked\s*=\s*false",
            path.read_text(),
        ):
            bypass_writes.append(str(path.relative_to(ROOT)))
    assert not bypass_writes, (
        f"lock-clearing writes outside the PAM animation: {bypass_writes}"
    )


def test_policy_documented():
    """The ownership policy doc exists and names the upstream owner."""
    doc = " ".join(DOC.read_text().split())
    assert "requestLock" in doc
    assert "1054" in doc
    assert "single-locker" in doc
    assert "Quickshell 0.3.2" in doc
    assert "partial containment" in doc
    assert "read-only `secure`" in doc
    assert "ownership check or recovery guard" in doc
    assert "dangling manager pointer" in doc
    assert "WlSessionLock::updateSurfaces(true)" in doc
    assert "invalid-object Wayland protocol error" in doc
    assert "does not repair stale lock-manager or compositor state" in doc


def test_recovery_distinguishes_a_shell_exit_from_hyprlands_lock_fallback():
    """The crashed compositor lock must be restored without unlocking it."""
    doc = " ".join(DOC.read_text().split())
    assert "crashed-lockscreen" in doc
    assert "restarting Quickshell alone cannot repair" in doc
    assert "keyword misc:allow_session_lock_restore 1" in doc
    assert "dispatch exec hyprlock" in doc
    assert "Hyprland 0.55+" in doc
    assert "hl.config({misc = { allow_session_lock_restore = 1}})" in doc
    assert 'hl.dispatch(hl.dsp.exec_cmd("hyprlock"))' in doc
    assert "Do not use `hl.clear_crashed_lockscreen()`" in doc
    assert "Lua config manager" in doc
