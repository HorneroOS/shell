"""IPC mapping: every IpcHandler target in QML must be documented in
docs/IPC.md, and every documented target must exist in QML."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QML_DIRS = [ROOT / d for d in ("modules", "services")]

TARGET_RE = re.compile(r'IpcHandler\s*\{\s*target:\s*"([^"]+)"')


def _qml_targets():
    found = {}
    for d in QML_DIRS:
        for path in d.rglob("*.qml"):
            for target in TARGET_RE.findall(path.read_text()):
                found.setdefault(target, []).append(
                    str(path.relative_to(ROOT))
                )
    return found


def _doc_targets():
    doc = (ROOT / "docs" / "IPC.md").read_text()
    return set(re.findall(r'`([a-zA-Z]+)`', doc))


def test_all_ipc_targets_documented():
    qml_targets = _qml_targets()
    doc = (ROOT / "docs" / "IPC.md").read_text()
    missing = [t for t in qml_targets if f'"{t}"' not in doc and f'`{t}`' not in doc]
    assert not missing, f"undocumented IPC targets: {missing}"
    assert len(qml_targets) >= 10, f"expected >=10 IPC targets, got {len(qml_targets)}"


def test_documented_targets_exist():
    qml_targets = _qml_targets()
    doc_targets = _doc_targets()
    known = set(qml_targets)
    orphans = [
        t
        for t in ("wallpaper", "appearance", "mpris", "notifs", "hypr",
                  "experience", "signal", "brightness", "drawers", "lock",
                  "welcome")
        if t not in known
    ]
    assert not orphans, f"documented IPC targets missing from QML: {orphans}"
    assert known & doc_targets, "no overlap between QML targets and IPC.md"


def test_process_contract_documents_the_configured_terminal():
    doc = (ROOT / "docs" / "IPC.md").read_text()
    assert "Config.general.apps.terminal" in doc
    assert "Witty by default" in doc
    assert "foot -e" not in doc


def test_debug_bars_report_every_screen_and_keep_local_geometry():
    source = (ROOT / "modules" / "drawers" / "Drawers.qml").read_text()
    functions = _handler_functions(source, "debug")
    bars = functions["bars"][1]

    assert "for (const outputScreen of Quickshell.screens)" in bars
    assert "Visibilities.bars.get(outputScreen)" in bars
    assert "screen: outputScreen.name" in bars
    assert "outputBar.x + i.x" in bars
    assert "outputBar.y + i.y" in bars
    assert "outputBar.x + i.x + g.x" in bars
    assert "outputBar.y + i.y + g.y" in bars
    ipc = (ROOT / "docs" / "IPC.md").read_text()
    assert "`debug bars()` returns bar geometry for every connected screen" in ipc
    assert "bar, island, group, and visual rectangle coordinates are local" in ipc


def test_debug_handler_answers_for_every_output():
    source = (ROOT / "modules" / "drawers" / "Drawers.qml").read_text()
    assert 'scope.modelData.name ? "debug" : `debug.${scope.modelData.name}`' in source
    assert "`debug.<output>`" in (ROOT / "docs" / "IPC.md").read_text()


def _handler_functions(source, target):
    m = re.search(r'target:[^\n]*"' + re.escape(target) + r'"[^\n]*\n(.*?)(?=\n\s*target:|\Z)',
                  source, re.S)
    assert m, f"no IpcHandler for target {target!r}"
    functions = {}
    body = m.group(1)
    pattern = re.compile(
        r'function\s+(\w+)\s*\([^)]*\)\s*(?::\s*(\w+))?\s*\{'
    )
    for match in pattern.finditer(body):
        start = match.end() - 1
        depth = 0
        for index in range(start, len(body)):
            if body[index] == "{":
                depth += 1
            elif body[index] == "}":
                depth -= 1
                if depth == 0:
                    functions[match.group(1)] = (
                        match.group(2) or "",
                        body[start : index + 1],
                    )
                    break
    return functions


def test_controlcenter_keyboard_roundtrip():
    """Settings must open AND close programmatically.

    Regression: `controlCenter` only exposed `open([pane])`, so every
    open stacked a new floating window nothing could dismiss except the
    WM. `open` + `close` + single-window reuse close the loop.
    """
    shortcuts = (ROOT / "modules" / "Shortcuts.qml").read_text()
    funcs = _handler_functions(shortcuts, "controlCenter")
    assert {"open", "close"} <= funcs.keys(), (
        f"controlCenter IPC must expose open+close, found: {sorted(funcs)}"
    )

    factory = (ROOT / "modules" / "controlcenter" / "WindowFactory.qml").read_text()
    assert "function closeAll()" in factory, "WindowFactory must track and close windows"
    assert 'sequences: ["Escape"]' in factory, "Settings window must close on Escape"

    doc = (ROOT / "docs" / "IPC.md").read_text()
    assert "controlCenter close" in doc, "IPC.md must document controlCenter close"


def test_drawers_ipc_tolerates_no_active_screen():
    """drawers IPC must not throw before a screen is active (issue #97):
    every Visibilities.getForActive() result is null-checked before use."""
    src = (ROOT / "modules" / "Shortcuts.qml").read_text()
    block = src[src.index('target: "drawers"'):]
    block = block[: block.index("IpcHandler", 1)] if "IpcHandler" in block[1:] else block
    calls = [m.end() for m in re.finditer(r"Visibilities\.getForActive\(\);", block)]
    assert calls, "drawers handler no longer reads Visibilities"
    for end in calls:
        following = block[end : end + 200]
        assert re.search(r"if \(!visibilities\)|visibilities &&", following), following
    state_fn = block[block.index("function state(") :]
    state_fn = state_fn[: state_fn.index("}", state_fn.index("{")) + 1]
    assert 'drawer !== ""' in state_fn, "state() must reject empty drawer names"


def test_control_center_open_rejects_unknown_pane():
    source = (ROOT / "modules" / "Shortcuts.qml").read_text()
    handler = _handler_functions(source, "controlCenter")
    assert handler["open"][0] == "string"
    assert "error: unknown control-center pane" in handler["open"][1]
    assert "opening default" not in handler["open"][1]
    assert "error: could not create Settings window" in handler["open"][1]


def test_popouts_ipc_and_lookup_stay_aligned():
    shortcuts = (ROOT / "modules" / "Shortcuts.qml").read_text()
    m = re.search(r"_knownPopouts:\s*\[([^\]]+)\]", shortcuts)
    assert m, "Shortcuts.qml missing _knownPopouts"
    known = set(re.findall(r'"([^"]+)"', m.group(1)))
    assert {"mode", "resources", "battery", "kblayout", "audio", "weather", "clock", "activewindow"} <= known

    lookup = (ROOT / "modules" / "popoutlookup.js").read_text()
    assert '"mode": "modeIndicator"' in lookup
    assert '"resources": "resources"' in lookup

    doc = (ROOT / "docs" / "IPC.md").read_text()
    for name in ("mode", "resources"):
        assert name in doc, f"{name} missing from docs/IPC.md popouts list"
