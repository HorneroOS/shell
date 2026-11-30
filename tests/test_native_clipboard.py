"""Hornero Clipboard native Wayland clipboard manager tests:
- Pure JS logic in services/clipboard.js (rich classification, pin preservation,
  eviction, clearUnpinned, disk serialization/deserialization, 7-mode filtering,
  sensitive MIME blocking for both text and images).
- QML/IPC/ADR-002/Signal Bezel contracts across services/Clipboard.qml,
  modules/clipboard/ClipboardHost.qml, modules/clipboard/ClipboardWindow.qml,
  modules/launcher/items/ClipboardItem.qml, Providers.qml, and shell.qml.
"""
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from chromatic_ui_harness import QS, _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
NODE = pytest.mark.skipif(shutil.which("node") is None, reason="node not installed")


def _run_js(expr: str):
    src = (ROOT / "services" / "clipboard.js").read_text(encoding="utf-8").replace(".pragma library", "", 1)
    proc = subprocess.run(
        [shutil.which("node"), "-e", src + "\nconsole.log(JSON.stringify((() => {" + expr + "})()));"],
        capture_output=True, text=True, timeout=30,
    )
    assert proc.returncode == 0, proc.stderr
    return json.loads(proc.stdout)


@NODE
def test_max_entries_raised_to_150():
    out = _run_js("return { max: MAX_ENTRIES, maxImg: MAX_IMAGE_BYTES };")
    assert out["max"] == 150
    assert out["maxImg"] == 8 * 1024 * 1024


@NODE
def test_rich_content_classification():
    out = _run_js("""
        return {
            hex3: classifyEntry("#f80", "text/plain"),
            hex6: classifyEntry("  #F2AC52  ", "text/plain"),
            hex8: classifyEntry("#1b2430cc", "text/plain"),
            rgb: classifyEntry("rgb(242, 172, 82)", "text/plain"),
            rgba: classifyEntry("rgba(10, 20, 30, 0.5)", "text/plain"),
            hsl: classifyEntry("hsl(120, 100%, 50%)", "text/plain"),
            hsla: classifyEntry("hsla(240, 100%, 50%, 0.5)", "text/plain"),
            badColor: classifyEntry("rgb(300, 0, 0)", "text/plain"),
            urlHttps: classifyEntry("https://www.github.com/HorneroOS/shell", "text/plain"),
            urlHttp: classifyEntry("http://localhost:8080/status", "text/plain"),
            badUrl: classifyEntry("javascript:alert(1)", "text/plain"),
            jsonCode: classifyEntry('{"hello": "world"}', "text/plain"),
            jsonMime: classifyEntry("42", "application/json"),
            cmdCode: classifyEntry("git status --short", "text/plain"),
            multilineCode: classifyEntry("function add(a, b) {\\n  return a + b;\\n}", "text/plain"),
            plainSingle: classifyEntry("hola mundo", "text/plain"),
            plainMulti: classifyEntry("first line\\nsecond line", "text/plain"),
            imgPng: classifyEntry("", "image/png"),
            imgWebp: classifyEntry("", "image/webp")
        };
    """)
    assert out["hex3"] == {"kind": "color", "colorHex": "#ff8800", "domain": ""}
    assert out["hex6"] == {"kind": "color", "colorHex": "#f2ac52", "domain": ""}
    assert out["hex8"] == {"kind": "color", "colorHex": "#1b2430cc", "domain": ""}
    assert out["rgb"] == {"kind": "color", "colorHex": "#f2ac52", "domain": ""}
    assert out["rgba"] == {"kind": "color", "colorHex": "#0a141e80", "domain": ""}
    assert out["hsl"] == {"kind": "color", "colorHex": "#00ff00", "domain": ""}
    assert out["hsla"] == {"kind": "color", "colorHex": "#0000ff80", "domain": ""}
    assert out["badColor"]["kind"] == "text"
    assert out["urlHttps"] == {"kind": "url", "colorHex": "", "domain": "github.com"}
    assert out["urlHttp"] == {"kind": "url", "colorHex": "", "domain": "localhost"}
    assert out["badUrl"]["kind"] == "text"
    assert out["jsonCode"]["kind"] == "code"
    assert out["jsonMime"]["kind"] == "code"
    assert out["cmdCode"]["kind"] == "code"
    assert out["multilineCode"]["kind"] == "code"
    assert out["plainSingle"]["kind"] == "text"
    assert out["plainMulti"]["kind"] == "text"
    assert out["imgPng"]["kind"] == "image"
    assert out["imgWebp"]["kind"] == "image"


@NODE
def test_sensitive_mime_blocks_text_and_images():
    out = _run_js("""
        return {
            hintText: shouldSkipMimeTypes(["text/plain", "x-kde-passwordManagerHint"]),
            hintImg: shouldCaptureImage(["image/png", "x-kde-passwordManagerHint"]),
            bitwardenImg: shouldCaptureImage(["image/png", "application/x-bitwarden"]),
            onepassImg: shouldCaptureImage(["image/png", "1password"]),
            browserImg: shouldCaptureImage(["text/html", "image/png"]),
            pureImg: shouldCaptureImage(["image/webp"]),
            imgPlusPlain: shouldCaptureImage(["image/png", "text/plain"]),
            binaryOnly: shouldSkipMimeTypes(["image/png", "application/octet-stream"])
        };
    """)
    assert out == {
        "hintText": True,
        "hintImg": False,
        "bitwardenImg": False,
        "onepassImg": False,
        "browserImg": True,
        "pureImg": True,
        "imgPlusPlain": False,
        "binaryOnly": True,
    }


@NODE
def test_pin_preservation_across_eviction_and_clear_unpinned():
    out = _run_js("""
        const p1 = normalizeEntry("secret-pin", "text/plain", 1000, 1);
        const u1 = normalizeEntry("old-unpinned", "text/plain", 2000, 2);
        const u2 = normalizeEntry("mid-unpinned", "text/plain", 3000, 3);
        const img1 = normalizeImageEntry("/tmp/state/img-1.png", "image/png", 3500, 4, 2048);
        const u3 = normalizeEntry("new-unpinned", "text/plain", 4000, 5);

        let list = upsertEntry([], p1, 3);
        list = togglePin(list, 1);
        list = upsertEntry(list, u1, 3);
        list = upsertEntry(list, u2, 3);
        list = upsertEntry(list, img1, 3);
        // Cap is 3: p1 stays pinned at front, u1 should be evicted, img1 + u2 stay
        const afterCapIds = list.map(x => x.id);
        const afterCapPinned = list.map(x => x.pinned);

        list = upsertEntry(list, u3, 3);
        const afterU3Ids = list.map(x => x.id);

        // Re-copying an already pinned text preserves pinned state
        const p1Dup = normalizeEntry("secret-pin", "text/plain", 5000, 6);
        list = upsertEntry(list, p1Dup, 3);
        const dupPinned = list[0].pinned;

        // Clear unpinned leaves only pinned and reports removed image paths
        const beforeClear = list.slice();
        const cleared = clearUnpinned(list);
        const removedImgs = removedImagePaths(beforeClear, cleared);

        return {
            afterCapIds: afterCapIds,
            afterCapPinned: afterCapPinned,
            afterU3Ids: afterU3Ids,
            dupPinned: dupPinned,
            clearedIds: cleared.map(x => x.id),
            removedImgs: removedImgs
        };
    """)
    assert out["afterCapIds"] == [1, 4, 3]
    assert out["afterCapPinned"] == [True, False, False]
    assert out["afterU3Ids"] == [1, 5, 4]
    assert out["dupPinned"] is True
    assert out["clearedIds"] == [6]
    assert out["removedImgs"] == ["/tmp/state/img-1.png"]


@NODE
def test_history_serialization_and_corruption_tolerance():
    out = _run_js("""
        const t = normalizeEntry("hello", "text/plain", 1000, 1);
        const c = normalizeEntry("#8BCEF0", "text/plain", 2000, 2);
        const u = normalizeEntry("https://hornero.os/docs", "text/plain", 3000, 3);
        const img = normalizeImageEntry("/home/user/.local/state/hornero/clipboard/images/img-1.png", "image/png", 4000, 4, 4096);
        let list = [t, c, u, img];
        list = togglePin(list, 2);
        const json = serializeHistory(list);
        const restored = deserializeHistory(json, 150);

        const corruptEmpty = deserializeHistory("");
        const corruptBadJson = deserializeHistory("{not valid json");
        const corruptWrongShape = deserializeHistory('{"entries": "nope"}');
        const corruptTraversal = deserializeHistory(JSON.stringify({
            entries: [
                { id: 1, kind: "image", imagePath: "/etc/../passwd", mime: "image/png", timestamp: 10 },
                { id: 2, kind: "text", text: "secret", mime: "x-kde-passwordManagerHint", timestamp: 20 },
                { id: 9, kind: "text", text: "valid item", mime: "text/plain", pinned: true, timestamp: 30 }
            ]
        }));

        return {
            restoredCount: restored.length,
            firstPinned: restored[0].pinned,
            firstKind: restored[0].kind,
            firstColorHex: restored[0].colorHex,
            nextId: nextIdForEntries(restored),
            corruptEmpty: corruptEmpty,
            corruptBadJson: corruptBadJson,
            corruptWrongShape: corruptWrongShape,
            corruptTraversal: corruptTraversal.map(e => ({ id: e.id, text: e.text, pinned: e.pinned }))
        };
    """)
    assert out["restoredCount"] == 4
    assert out["firstPinned"] is True
    assert out["firstKind"] == "color"
    assert out["firstColorHex"] == "#8bcef0"
    assert out["nextId"] == 5
    assert out["corruptEmpty"] == []
    assert out["corruptBadJson"] == []
    assert out["corruptWrongShape"] == []
    assert out["corruptTraversal"] == [{"id": 9, "text": "valid item", "pinned": True}]


@NODE
def test_filter_entries_all_seven_modes():
    out = _run_js("""
        const t = normalizeEntry("plain note", "text/plain", 1000, 1);
        const c = normalizeEntry("#F2AC52", "text/plain", 2000, 2);
        const u = normalizeEntry("https://github.com/HorneroOS/shell", "text/plain", 3000, 3);
        const k = normalizeEntry("const x = 1;\\nreturn x;", "text/plain", 4000, 4);
        const i = normalizeImageEntry("/tmp/img.png", "image/png", 5000, 5, 1024);
        let list = [i, k, u, c, t];
        list = togglePin(list, 3);

        return {
            twoArg: filterEntries(list, "github").map(e => e.id),
            all: filterEntries(list, "", "all").map(e => e.id),
            pinned: filterEntries(list, "", "pinned").map(e => e.id),
            text: filterEntries(list, "", "text").map(e => e.id),
            image: filterEntries(list, "", "image").map(e => e.id),
            url: filterEntries(list, "", "url").map(e => e.id),
            color: filterEntries(list, "", "color").map(e => e.id),
            code: filterEntries(list, "", "code").map(e => e.id),
            urlQuery: filterEntries(list, "horneroos", "url").map(e => e.id)
        };
    """)
    assert out["twoArg"] == [3]
    assert set(out["all"]) == {1, 2, 3, 4, 5}
    assert out["pinned"] == [3]
    assert out["text"] == [1]
    assert out["image"] == [5]
    assert out["url"] == [3]
    assert out["color"] == [2]
    assert out["code"] == [4]
    assert out["urlQuery"] == [3]


def test_clipboard_service_contracts():
    svc = (ROOT / "services" / "Clipboard.qml").read_text(encoding="utf-8")
    assert "property bool paused: false" in svc
    assert "function togglePin(id: int): void" in svc
    assert "function clearUnpinned(): void" in svc
    assert "function togglePaused(): void" in svc
    assert "function copyEntry(entry: var): void" in svc
    assert "function copyImage(imagePath: string, mime: string): void" in svc
    assert "if (root.paused)" in svc
    assert "8388608" in svc
    assert "FileView {" in svc
    assert "history.json" in svc
    assert 'command: ["wl-copy"]' in svc
    assert "stdinEnabled: true" in svc
    assert "copyProc.write(copyProc.sending)" in svc


def test_clipboard_host_and_window_contracts():
    host = (ROOT / "modules" / "clipboard" / "ClipboardHost.qml").read_text(encoding="utf-8")
    win = (ROOT / "modules" / "clipboard" / "ClipboardWindow.qml").read_text(encoding="utf-8")
    shell = (ROOT / "shell.qml").read_text(encoding="utf-8")

    # Host wiring & IPC
    assert 'import "modules/clipboard"' in shell
    assert "ClipboardHost {}" in shell
    assert 'target: "clipboard"' in host
    for fn in ("toggle(", "open(", "close(", "pause(", "clearUnpinned(", "status("):
        assert f"function {fn}" in host, fn
    assert "Compositor.hasFullscreenOnFocusedOutput()" in host
    assert "LazyLoader {" in host
    assert "Process {" not in host and "Process {" not in win
    assert "execDetached" not in host and "execDetached" not in win

    # Signal Bezel & Keyboard UX
    assert 'channel: "09"' in win
    assert 'label: qsTr("Clipboard")' in win
    assert "Signal.palette" in win
    for tab in ('"All"', '"Pinned"', '"Text"', '"Images"', '"Links"', '"Colors"'):
        assert tab in win, tab
    assert "Clipboard.copyEntry(" in win
    assert "Clipboard.togglePin(" in win
    assert "Clipboard.removeEntry(" in win
    assert "Clipboard.clearUnpinned()" in win
    assert "Clipboard.togglePaused()" in win
    assert "Clipboard.isSafeHttpUrl(" in win
    assert "Qt.openUrlExternally(" in win
    assert "Accessible.name" in win
    assert "Tooltip {" in win


def test_launcher_clipboard_item_and_provider_use_copy_entry():
    item = (ROOT / "modules" / "launcher" / "items" / "ClipboardItem.qml").read_text(encoding="utf-8")
    providers = (ROOT / "modules" / "launcher" / "services" / "Providers.qml").read_text(encoding="utf-8")
    assert "Clipboard.copyEntry(root.modelData)" in item
    assert "Clipboard.qtColorFor(" in item
    assert "imageThumbComponent" in item
    assert 'qsTr("PINNED")' in item
    assert "Clipboard.copyEntry(result?.payload)" in providers


@NODE
def test_image_path_containment_rejects_paths_outside_images_dir():
    out = _run_js("""
        const imagesDir = "/home/user/.local/state/hornero/clipboard/images";
        const valid = imagesDir + "/img-100-1.png";
        const craftedHistory = JSON.stringify({
            entries: [
                { id: 1, kind: "image", imagePath: "/etc/passwd", mime: "image/png", timestamp: 10 },
                { id: 2, kind: "image", imagePath: imagesDir + "/../secret.png", mime: "image/png", timestamp: 20 },
                { id: 3, kind: "image", imagePath: imagesDir + "-evil/img.png", mime: "image/png", timestamp: 30 },
                { id: 4, kind: "image", imagePath: "img-rel.png", mime: "image/png", timestamp: 40 },
                { id: 5, kind: "image", imagePath: valid, mime: "image/png", timestamp: 50 }
            ]
        });
        const restored = deserializeHistory(craftedHistory, 150, imagesDir);
        return {
            checks: {
                valid: isSafeImagePath(valid, imagesDir),
                etcPasswd: isSafeImagePath("/etc/passwd", imagesDir),
                dotDot: isSafeImagePath(imagesDir + "/../secret.png", imagesDir),
                siblingPrefix: isSafeImagePath(imagesDir + "-evil/img.png", imagesDir),
                emptyDir: isSafeImagePath(valid, ""),
                relative: isSafeImagePath("img-rel.png", imagesDir)
            },
            rejectedNormalize: normalizeImageEntry("/etc/passwd", "image/png", 1000, 1, 512, imagesDir),
            acceptedNormalize: normalizeImageEntry(valid, "image/png", 1000, 2, 512, imagesDir) !== null,
            restoredPaths: restored.map(e => e.imagePath)
        };
    """)
    assert out["checks"] == {
        "valid": True,
        "etcPasswd": False,
        "dotDot": False,
        "siblingPrefix": False,
        "emptyDir": False,
        "relative": False,
    }
    assert out["rejectedNormalize"] is None
    assert out["acceptedNormalize"] is True
    assert out["restoredPaths"] == ["/home/user/.local/state/hornero/clipboard/images/img-100-1.png"]


def test_clipboard_qml_enforces_images_dir_containment():
    svc = (ROOT / "services" / "Clipboard.qml").read_text(encoding="utf-8")
    win = (ROOT / "modules" / "clipboard" / "ClipboardWindow.qml").read_text(encoding="utf-8")
    item = (ROOT / "modules" / "launcher" / "items" / "ClipboardItem.qml").read_text(encoding="utf-8")

    assert "function isSafeImagePath(imagePath: string): bool" in svc
    assert "Model.isSafeImagePath(imagePath, root.imagesDirPath)" in svc
    assert 'path.startsWith(root.imagesDirPath + "/")' in svc
    assert 'path.indexOf("..") !== -1' in svc
    assert "Model.deserializeHistory(text(), Model.MAX_ENTRIES, root.imagesDirPath)" in svc
    assert "Model.normalizeImageEntry(imagePath, mime, Date.now(), root.nextId, byteSize, root.imagesDirPath)" in svc
    assert win.count("Clipboard.isSafeImagePath(") >= 4
    assert "Clipboard.isSafeImagePath(" in item


def test_clipboard_retained_exit_contrast_and_targets():
    host = (ROOT / "modules" / "clipboard" / "ClipboardHost.qml").read_text(encoding="utf-8")
    win = (ROOT / "modules" / "clipboard" / "ClipboardWindow.qml").read_text(encoding="utf-8")

    # Retained exit choreography & profile parity
    assert "active: root.open || root._retained" in host
    assert "onExited:" in host
    assert "Choreography.morph" in win
    assert "Choreography.fadeIn" in win
    assert "Choreography.fade" in win
    assert 'kind: "settleFast"' in win

    # Contrast AA: no inkFaint text on sunken/panel in ClipboardWindow
    assert "inkFaint" not in win

    # Minimum 24x24 targets on IconButton instances, FocusRing on search, live nowMs dependency
    assert win.count("Math.max(24,") >= 4
    assert "FocusRing {" in win
    assert "sheet.nowMs" in win.split("formatRelativeTime", 1)[0].rsplit("text:", 1)[-1]
    # searchField uses StyledTextField's FocusMode.handleTab instead of trapping Tab back to sheet
    search_block = win.split("id: searchField", 1)[1].split("IconButton {", 1)[0]
    assert "trapTab: false" not in search_block
    assert "Qt.Key_Tab" not in search_block
    assert "Qt.Key_Backtab" not in search_block


@pytest.mark.skipif(not QS, reason="NOT RUN: quickshell (qs) is not installed")
def test_clipboard_host_retained_lifecycle_offscreen(tmp_path):
    """Both same-turn show(); hide(); and mid-fade reopen-close must release _retained."""
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)
    (root / "components" / "containers" / "StyledWindow.qml").write_text(
        "import QtQuick\nWindow {\n    required property string name\n    width: 1280\n    height: 800\n    visible: true\n    color: \"transparent\"\n}\n"
    )
    host_p = root / "modules" / "clipboard" / "ClipboardHost.qml"
    ht = host_p.read_text(encoding="utf-8")
    ht = re.sub(r"^\s*WlrLayershell\..*$", "", ht, flags=re.M)
    ht = re.sub(r"^\s*anchors\.(top|bottom|left|right): true$", "", ht, flags=re.M)
    ht = re.sub(r"^\s*screen: .*$", "", ht, flags=re.M)
    host_p.write_text(ht, encoding="utf-8")

    (root / "shell.qml").write_text("""import qs.modules.clipboard
import Quickshell
import QtQuick

ShellRoot {
    ClipboardHost { id: clipHost }
    property var res: ({})

    function step1() {
        clipHost.show();
        clipHost.hide();
        t1.start();
    }
    Timer { id: t1; interval: 350; onTriggered: {
        res.instant = { open: clipHost.open, retained: clipHost._retained };
        clipHost.show();
        t2.start();
    }}
    Timer { id: t2; interval: 80; onTriggered: {
        clipHost.hide();
        t3.start();
    }}
    Timer { id: t3; interval: 50; onTriggered: {
        clipHost.show();
        t4.start();
    }}
    Timer { id: t4; interval: 200; onTriggered: {
        res.reopen = { open: clipHost.open, retained: clipHost._retained };
        clipHost.hide();
        t5.start();
    }}
    Timer { id: t5; interval: 350; onTriggered: {
        res.final = { open: clipHost.open, retained: clipHost._retained };
        console.log("CLIP_LIFECYCLE " + JSON.stringify(res));
        Qt.quit();
    }}
    Component.onCompleted: Qt.callLater(step1)
}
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
    }
    try:
        proc = subprocess.run(["dbus-run-session", "--", QS, "-p", str(root), "--no-duplicate"],
                              capture_output=True, text=True, timeout=60, env=env, cwd=tmp_path)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", proc.stdout + proc.stderr)
    lines = [ln for ln in log.splitlines() if "CLIP_LIFECYCLE " in ln]
    assert lines, f"clipboard lifecycle harness failed:\n{log[-2500:]}"
    res = json.loads(lines[-1].split("CLIP_LIFECYCLE ", 1)[1])
    assert res["instant"] == {"open": False, "retained": False}
    assert res["reopen"] == {"open": True, "retained": True}
    assert res["final"] == {"open": False, "retained": False}
