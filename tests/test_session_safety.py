"""Session-menu safety contract: every session button shows a text label
and destructive actions never fire on a single keypress — Enter, Return
and click must route through the two-step runOrArm confirm, with an
armed state, a Confirm label swap, and Escape/focus-loss disarm."""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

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
    space_block = text.split("Keys.onSpacePressed:", 1)[1].split("Keys.onEscapePressed:", 1)[0]
    assert "event.accepted = true" in space_block
    assert "!event.isAutoRepeat" in space_block
    assert "root.runOrArm(entry.action, entry.command)" in space_block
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


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_session_space_two_press_and_escape_offscreen(tmp_path):
    """Real modules/session/Content.qml under qs: runOrArm arms shutdown
    without executing on first call, visibilities.session=false disarms,
    and second call executes."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    marker = tmp_path / "shutdown.executed"
    (root / "shell.qml").write_text(f"""import qs.modules.session
import qs.config
import Quickshell
import QtQuick

ShellRoot {{
    Window {{
        id: win
        width: 400; height: 480; visible: true
        PersistentProperties {{
            id: vis
            property bool session: true
        }}
        Content {{
            id: sessionContent
            anchors.centerIn: parent
            visibilities: vis
        }}
        property var res: ({{}})
        Timer {{
            id: t1
            interval: 60
            onTriggered: {{
                const cmd = ["sh", "-c", "touch {marker}"];
                win.res.armedBefore = sessionContent.armedAction;
                sessionContent.runOrArm("shutdown", cmd);
                win.res.armedAfterFirst = sessionContent.armedAction;
                vis.session = false;
                win.res.armedAfterClose = sessionContent.armedAction;
                vis.session = true;
                sessionContent.runOrArm("shutdown", cmd);
                win.res.armedBeforeSecond = sessionContent.armedAction;
                sessionContent.runOrArm("shutdown", cmd);
                win.res.armedAfterSecond = sessionContent.armedAction;
                t2.start();
            }}
        }}
        Timer {{
            id: t2
            interval: 150
            onTriggered: {{
                console.log("SESSION_SPACE " + JSON.stringify(win.res));
                Qt.quit();
            }}
        }}
        Component.onCompleted: t1.start()
    }}
}}
""")
    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True)
    (xdg / "rt").chmod(0o700)
    (xdg / "config" / "hornero" / "shell.json").write_text((ROOT / "config" / "shell.default.json").read_text())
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
        "GVFS_DISABLE_FUSE": "1",
    }
    try:
        proc = subprocess.run(["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
                              capture_output=True, text=True, timeout=60, env=env, cwd=tmp_path)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "SESSION_SPACE " in ln]
    assert lines, f"session space harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("SESSION_SPACE ", 1)[1])
    assert res == {
        "armedBefore": "",
        "armedAfterFirst": "shutdown",
        "armedAfterClose": "",
        "armedBeforeSecond": "shutdown",
        "armedAfterSecond": "",
    }
    assert marker.exists(), "second runOrArm must execute shutdown command"


def test_session_space_autorepeat_ignored_via_qkeyevent(tmp_path):
    """Empirical Qt QKeyEvent regression: holding Space (isAutoRepeat=True)
    on Content.qml's Keys.onSpacePressed handler must accept the event and
    never execute an armed action without a second physical press."""
    PySide6 = pytest.importorskip("PySide6")
    from PySide6.QtCore import QCoreApplication, QEvent, QUrl, Qt  # noqa: PLC0415
    from PySide6.QtGui import QGuiApplication, QKeyEvent  # noqa: PLC0415
    from PySide6.QtQuick import QQuickView  # noqa: PLC0415

    src = CONTENT.read_text()
    space_handler = "Keys.onSpacePressed:" + src.split("Keys.onSpacePressed:", 1)[1].split("Keys.onEscapePressed:", 1)[0]
    run_or_arm_fn = "function runOrArm(" + src.split("function runOrArm(", 1)[1].split("SessionButton {", 1)[0]
    run_or_arm_fn = run_or_arm_fn.replace("Quickshell.execDetached(command);", "root.execCount += 1;")

    qml_file = tmp_path / "SpaceRepeatProbe.qml"
    qml_file.write_text(f"""import QtQuick

Item {{
    id: root
    width: 200; height: 200
    property string armedAction: ""
    property int execCount: 0

    {run_or_arm_fn}

    Item {{
        id: entry
        property string action: "shutdown"
        property var command: ["shutdown"]
        focus: true
        {space_handler}
    }}
}}
""")

    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    app = QGuiApplication.instance() or QGuiApplication([])
    view = QQuickView()
    view.setSource(QUrl.fromLocalFile(str(qml_file)))
    assert view.status() == QQuickView.Status.Ready, [e.toString() for e in view.errors()]
    view.show()
    app.processEvents()
    root_obj = view.rootObject()
    assert root_obj is not None

    # 1. Initial physical Space press arms shutdown, does not execute.
    ev1 = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Space, Qt.KeyboardModifier.NoModifier, " ", False)
    QCoreApplication.sendEvent(view, ev1)
    assert ev1.isAccepted()
    assert root_obj.property("armedAction") == "shutdown"
    assert root_obj.property("execCount") == 0

    # 2. Auto-repeat Space press MUST be accepted AND ignored (no execution).
    ev_repeat = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Space, Qt.KeyboardModifier.NoModifier, " ", True)
    QCoreApplication.sendEvent(view, ev_repeat)
    assert ev_repeat.isAccepted()
    assert root_obj.property("armedAction") == "shutdown"
    assert root_obj.property("execCount") == 0

    # 3. Second physical Space press confirms and executes.
    ev2 = QKeyEvent(QEvent.Type.KeyPress, Qt.Key.Key_Space, Qt.KeyboardModifier.NoModifier, " ", False)
    QCoreApplication.sendEvent(view, ev2)
    assert ev2.isAccepted()
    assert root_obj.property("armedAction") == ""
    assert root_obj.property("execCount") == 1
    view.close()
