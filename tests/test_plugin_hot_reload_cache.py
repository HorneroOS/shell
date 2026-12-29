"""Regression tests for in-place plugin hot-reload QML cache invalidation.

Reproduces both production failures observed when updating plugins in-place
without restarting Quickshell:
1. Stale sibling QML component cache (e.g. hornero-ai-usage UsageData.qml):
   `Cannot assign to non-existent property "active"` when Main.qml/Bar.qml
   gets `?v=<new>` while sibling Helper.qml stayed cached without `?v=`.
2. Stale QQmlTypeLoader directory listing cache (e.g. hornero-studio-audio
   StudioAudioStore.js): `Script Store.js unavailable ... File name case mismatch`
   when a new JS/QML file is added to an already-loaded plugin directory until
   QQmlEngine::clearComponentCache() runs with plugin Loaders unmounted.
"""

from __future__ import annotations

import json
import os
import re
import select
import shutil
import signal
import subprocess
import time
from pathlib import Path

import pytest

from tests.e2e.conftest import _strip_panel_windows

ROOT = Path(__file__).resolve().parent.parent
SERVICE = (ROOT / "services" / "Plugins.qml").read_text(encoding="utf-8")
CUTILS_HPP = (ROOT / "plugin" / "src" / "Hornero" / "cutils.hpp").read_text(encoding="utf-8")
CUTILS_CPP = (ROOT / "plugin" / "src" / "Hornero" / "cutils.cpp").read_text(encoding="utf-8")

QS = shutil.which("qs")
DBUS_RUN_SESSION = shutil.which("dbus-run-session")


def test_cutils_exposes_clear_qml_component_cache():
    assert "Q_INVOKABLE void clearQmlComponentCache();" in CUTILS_HPP
    assert "void CUtils::clearQmlComponentCache()" in CUTILS_CPP
    assert "engine->clearComponentCache();" in CUTILS_CPP


def test_plugins_service_flushes_qml_cache_and_bumps_reload_epoch():
    assert "import Hornero" in SERVICE
    assert "property int reloadEpoch: 0" in SERVICE
    assert "property bool cacheFlushing: false" in SERVICE
    assert "root.cacheFlushing" in SERVICE and "hostingBlocked" in SERVICE
    assert "CUtils.clearQmlComponentCache()" in SERVICE
    assert "r=${root.reloadEpoch}" in SERVICE
    assert r"\?(?:v|r)=[^:\s]*" in SERVICE


def _write_plugin_files(
    plugin_dir: Path,
    *,
    version: str,
    helper_qml: str,
    main_qml: str,
    files: list[str],
    extra_files: dict[str, str] | None = None,
) -> None:
    plugin_dir.mkdir(parents=True, exist_ok=True)
    manifest = {
        "schemaVersion": 3,
        "id": "hot-reload-test",
        "name": "Hot Reload Test",
        "version": version,
        "pluginKit": 3,
        "placement": "background",
        "entrypoint": "Main.qml",
        "files": files,
    }
    (plugin_dir / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    (plugin_dir / "Helper.qml").write_text(helper_qml, encoding="utf-8")
    (plugin_dir / "Main.qml").write_text(main_qml, encoding="utf-8")
    for rel, content in (extra_files or {}).items():
        (plugin_dir / rel).write_text(content, encoding="utf-8")


def _write_horneroctl_list_shim(bindir: Path, list_json_path: Path) -> None:
    bindir.mkdir(parents=True, exist_ok=True)
    shim = bindir / "horneroctl"
    shim.write_text(
        f"""#!/usr/bin/env python3
import sys
from pathlib import Path

args = sys.argv[1:]
if args[:3] == ["plugin", "list", "--json"]:
    sys.stdout.write(Path({json.dumps(str(list_json_path))}).read_text(encoding="utf-8"))
    sys.exit(0)
sys.stdout.write('{{"ok": true, "data": {{}}}}\\n')
""",
        encoding="utf-8",
    )
    shim.chmod(0o755)


def _read_until_marker(proc: subprocess.Popen[str], marker: str, timeout_s: float = 30.0) -> list[str]:
    assert proc.stdout is not None
    fd = proc.stdout.fileno()
    os.set_blocking(fd, False)
    deadline = time.monotonic() + timeout_s
    buf = ""
    lines: list[str] = []
    while time.monotonic() < deadline:
        remaining = max(0.05, deadline - time.monotonic())
        ready, _, _ = select.select([fd], [], [], min(0.25, remaining))
        if ready:
            chunk = os.read(fd, 65536).decode("utf-8", errors="replace")
            if chunk == "":
                break
            buf += chunk
            while "\n" in buf:
                line, buf = buf.split("\n", 1)
                clean = re.sub(r"\x1b\[[0-9;]*m", "", line)
                lines.append(clean)
                if marker in clean:
                    return lines
        elif proc.poll() is not None:
            break
    raise AssertionError(f"Timed out waiting for {marker!r}; captured output:\n" + "\n".join(lines[-40:]))


@pytest.mark.skipif(not (QS and DBUS_RUN_SESSION), reason="NOT RUN: quickshell (qs) and dbus-run-session required")
def test_inplace_plugin_update_reloads_sibling_qml_and_new_js_without_restart(tmp_path):
    root = tmp_path / "root"

    def ignore(_dir, names):
        return [n for n in names if n in {".git", "tests", "docs", "build", "__pycache__", "assets", ".tmp"}]

    shutil.copytree(ROOT, root, ignore=ignore, symlinks=True, ignore_dangling_symlinks=True)
    if (ROOT / "assets").exists():
        os.symlink(ROOT / "assets", root / "assets")
    _strip_panel_windows(root)

    xdg = tmp_path / "xdg"
    for sub in ("config/hornero", "state/hornero", "data/hornero/plugins", "cache", "home", "rt"):
        (xdg / sub).mkdir(parents=True, exist_ok=True)
    (xdg / "rt").chmod(0o700)

    plugin_dir = xdg / "data" / "hornero" / "plugins" / "hot-reload-test"
    list_json = tmp_path / "plugins_list.json"
    cmd_file = tmp_path / "cmd.txt"
    cmd_file.write_text("", encoding="utf-8")

    def write_list_payload(version: str) -> None:
        payload = {
            "ok": True,
            "data": {
                "plugins": [
                    {
                        "id": "hot-reload-test",
                        "name": "Hot Reload Test",
                        "version": version,
                        "enabled": True,
                        "installed": True,
                        "trust": "official",
                        "scope": "user",
                        "path": str(plugin_dir),
                        "authorized": True,
                        "user_decision": "enabled",
                        "reauth_required": False,
                        "placement": "background",
                        "entrypoint": "Main.qml",
                    }
                ]
            },
        }
        list_json.write_text(json.dumps(payload), encoding="utf-8")

    # v1: Helper.qml has NO `property bool active`, and NO Store.js exists yet.
    write_list_payload("1.0.0")
    _write_plugin_files(
        plugin_dir,
        version="1.0.0",
        files=["Main.qml", "Helper.qml"],
        helper_qml='import QtQuick\nQtObject {\n    property string label: "v1"\n}\n',
        main_qml=(
            "import QtQuick\n"
            "Item {\n"
            "    Helper { id: h }\n"
            '    Component.onCompleted: console.info("PLUGIN_V1_LOADED=" + h.label)\n'
            "}\n"
        ),
    )

    bindir = tmp_path / "bin"
    _write_horneroctl_list_shim(bindir, list_json)

    (root / "shell.qml").write_text(
        f"""import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.plugins

ShellRoot {{
    id: testRoot

    property int stage: 0
    property int lastAttempts: 0
    property string lastHandledCmd: ""

    PluginHost {{}}

    FileView {{
        id: cmdView
        path: {json.dumps(str(cmd_file))}
        printErrors: false
        onLoaded: {{
            const cmd = cmdView.text().trim();
            if (cmd === "" || cmd === testRoot.lastHandledCmd)
                return;
            testRoot.lastHandledCmd = cmd;
            if (cmd === "reload_v2") {{
                testRoot.stage = 2;
                Plugins.reload();
            }} else if (cmd === "reload_v3") {{
                testRoot.stage = 4;
                Plugins.reloadPlugin("hot-reload-test");
            }}
        }}
    }}

    Timer {{
        interval: 30
        repeat: true
        running: true
        onTriggered: {{
            const entry = Plugins.entryFor("hot-reload-test");
            if (testRoot.stage === 0 && entry && entry.state === "loaded") {{
                testRoot.stage = 1;
                testRoot.lastAttempts = entry.attempts || 0;
                console.info("PHASE1_READY version=" + entry.version + " epoch=" + Plugins.reloadEpoch);
            }} else if (testRoot.stage === 1 || testRoot.stage === 3) {{
                cmdView.reload();
            }} else if (testRoot.stage === 2 && !Plugins.cacheFlushing && !Plugins.loading && entry && entry.version === "2.0.0" && entry.state === "loaded") {{
                testRoot.stage = 3;
                testRoot.lastAttempts = entry.attempts || 0;
                console.info("PHASE2_READY version=" + entry.version + " epoch=" + Plugins.reloadEpoch);
            }} else if (testRoot.stage === 2 && entry && entry.state === "failed") {{
                console.error("PHASE2_FAILED detail=" + entry.detail);
                Qt.quit();
            }} else if (testRoot.stage === 4 && !Plugins.cacheFlushing && entry && (entry.attempts || 0) > testRoot.lastAttempts && entry.state === "loaded") {{
                testRoot.stage = 5;
                console.info("PHASE3_READY version=" + entry.version + " epoch=" + Plugins.reloadEpoch);
                Qt.quit();
            }} else if (testRoot.stage === 4 && entry && entry.state === "failed") {{
                console.error("PHASE3_FAILED detail=" + entry.detail);
                Qt.quit();
            }}
        }}
    }}
}}
""",
        encoding="utf-8",
    )

    qml_paths = []
    if (ROOT / "build" / "qml" / "Hornero").is_dir():
        qml_paths.append(str(ROOT / "build" / "qml"))
    if os.environ.get("HORNERO_PLUGIN_QML"):
        qml_paths.append(os.environ["HORNERO_PLUGIN_QML"])
    qml_paths.append(str(root / "plugin" / "qml"))

    env = {
        "PATH": f"{bindir}{os.pathsep}{os.environ['PATH']}",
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

    proc = subprocess.Popen(
        [DBUS_RUN_SESSION, "--", QS, "-p", str(root), "--no-duplicate"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        env=env,
        cwd=tmp_path,
        start_new_session=True,
    )
    all_lines: list[str] = []
    try:
        all_lines.extend(_read_until_marker(proc, "PHASE1_READY"))

        # Mutate the SAME plugin directory on disk in-place to v2:
        # 1) Sibling Helper.qml adds `property bool active: true`
        # 2) Brand-new Store.js is created in the same directory
        # 3) Main.qml imports Store.js and binds Helper { active: true }
        write_list_payload("2.0.0")
        _write_plugin_files(
            plugin_dir,
            version="2.0.0",
            files=["Main.qml", "Helper.qml", "Store.js"],
            helper_qml=(
                "import QtQuick\n"
                "QtObject {\n"
                "    property bool active: false\n"
                '    property string label: "v2"\n'
                "}\n"
            ),
            extra_files={
                "Store.js": '.pragma library\nfunction tag() { return "store-v2"; }\n',
            },
            main_qml=(
                "import QtQuick\n"
                'import "Store.js" as Store\n'
                "Item {\n"
                "    Helper { id: h; active: true }\n"
                '    Component.onCompleted: console.info("PLUGIN_V2_LOADED=" + h.label + ":" + h.active + ":" + Store.tag())\n'
                "}\n"
            ),
        )
        cmd_file.write_text("reload_v2\n", encoding="utf-8")

        all_lines.extend(_read_until_marker(proc, "PHASE2_READY"))

        # Also verify same-version reloadPlugin() picks up in-place sibling/JS edits.
        _write_plugin_files(
            plugin_dir,
            version="2.0.0",
            files=["Main.qml", "Helper.qml", "Store.js", "StoreV3.js"],
            helper_qml=(
                "import QtQuick\n"
                "QtObject {\n"
                "    property bool active: false\n"
                '    property string label: "v3"\n'
                '    property string extra: "same-ver"\n'
                "}\n"
            ),
            extra_files={
                "Store.js": '.pragma library\nfunction tag() { return "store-v2"; }\n',
                "StoreV3.js": '.pragma library\nfunction tag() { return "store-v3"; }\n',
            },
            main_qml=(
                "import QtQuick\n"
                'import "Store.js" as Store\n'
                'import "StoreV3.js" as StoreV3\n'
                "Item {\n"
                "    Helper { id: h; active: true }\n"
                '    Component.onCompleted: console.info("PLUGIN_V3_LOADED=" + h.label + ":" + h.active + ":" + h.extra + ":" + Store.tag() + ":" + StoreV3.tag())\n'
                "}\n"
            ),
        )
        cmd_file.write_text("reload_v3\n", encoding="utf-8")

        all_lines.extend(_read_until_marker(proc, "PHASE3_READY"))
        stdout_rest, _ = proc.communicate(timeout=15)
        if stdout_rest:
            all_lines.extend(re.sub(r"\x1b\[[0-9;]*m", "", stdout_rest).splitlines())
    finally:
        if proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    log = "\n".join(all_lines)
    assert proc.returncode == 0, f"qs exited {proc.returncode}:\n{log}"
    assert "PLUGIN_V1_LOADED=v1" in log, log
    assert "PLUGIN_V2_LOADED=v2:true:store-v2" in log, log
    assert "PLUGIN_V3_LOADED=v3:true:same-ver:store-v2:store-v3" in log, log
    for err in (
        'Cannot assign to non-existent property "active"',
        "File name case mismatch",
        "PHASE2_FAILED",
        "PHASE3_FAILED",
    ):
        assert err not in log, f"Unexpected error {err!r} in log:\n{log}"
