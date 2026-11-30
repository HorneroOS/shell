#!/usr/bin/env bash
# Runtime AT-SPI probe for M2.5 panes: CapturePane, LauncherPane,
# AgentCenterPane, ExtensionsPane, and Dashboard Performance.
#
# Uses isolated XDG/HOME directories under $HOME/.cache, --no-duplicate,
# and a read-only horneroctl fixture that rejects any mutating CLI call.
# Usage: tests/atspi/run-m2-5-probe.sh
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "${HOME}/.cache"
scratch="$(mktemp -d "${HOME}/.cache/hornero-m25-atspi.XXXXXX")"
qpid=""
cleanup() {
    if [[ -n "$qpid" ]]; then
        kill "$qpid" 2>/dev/null || true
        wait "$qpid" 2>/dev/null || true
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT

if [[ -z "${WAYLAND_DISPLAY:-}" || -z "${XDG_RUNTIME_DIR:-}" ]]; then
    echo "FAIL: a Wayland session is required" >&2
    exit 1
fi
command -v qs >/dev/null || { echo "FAIL: qs is required" >&2; exit 1; }
command -v python3 >/dev/null || { echo "FAIL: python3 is required" >&2; exit 1; }

mkdir -p "$scratch/bin" "$scratch/test-home" "$scratch/user-config/hornero" \
    "$scratch/user-data/hornero" "$scratch/user-state/hornero" "$scratch/user-cache"
for d in assets components config services utils modules plugin; do
    [[ -e "$repo/$d" ]] && ln -sfn "$repo/$d" "$scratch/$d"
done
cp "$repo/config/shell.default.json" "$scratch/user-config/hornero/shell.json"
cp "$repo/tests/atspi/m2-5-panes-harness.qml" "$scratch/shell.qml"

cat >"$scratch/bin/horneroctl" <<'EOF'
#!/usr/bin/env python3
import json
import os
import sys

args = sys.argv[1:]
log = os.path.join(os.environ["XDG_STATE_HOME"], "hornero", "atspi-cli.log")
os.makedirs(os.path.dirname(log), exist_ok=True)
with open(log, "a", encoding="utf-8") as f:
    f.write(json.dumps(args) + "\n")

mutating = {
    "apply", "set", "install", "update", "remove", "enable", "disable", "trust",
    "add", "restore", "upgrade", "create", "delete", "write", "purge",
    "start", "stop", "pause", "color", "ocr", "screenshot",
}
if "--yes" in args or any(a in mutating for a in args):
    with open(log, "a", encoding="utf-8") as f:
        f.write("MUTATION_ATTEMPT\n")
    print("The M2.5 AT-SPI fixture refuses mutating CLI requests", file=sys.stderr)
    raise SystemExit(2)

clean = [a for a in args if a != "--json"]
if clean == ["capture", "status"]:
    print(json.dumps({
        "ok": True,
        "command": "capture status",
        "message": "Capture probe ready",
        "data": {
            "screenshot_backend_name": "fixture",
            "screenshot_backend": "fixture",
            "screenshot_backend_present": "true",
            "recorder_backend": "gpu-screen-recorder",
            "recorder_backend_present": "false",
            "recorder_running": "false",
            "recorder_paused": "false",
            "recorder_current_file": "",
            "pictures_dir": "/tmp",
            "recordings_dir": "/tmp",
            "clipboard_copyq_present": "false",
            "clipboard_cliphist_present": "false",
            "clipboard_wl_paste_present": "true",
        },
    }))
elif clean == ["capture", "ocr-langs", "list"]:
    print(json.dumps({
        "ok": True,
        "command": "capture ocr-langs list",
        "message": "Installed OCR languages (2): eng, spa",
        "data": {
            "languages": json.dumps(["eng", "spa"]),
            "locations": json.dumps({"eng": "/usr/share/tessdata", "spa": "/usr/share/tessdata"}),
            "user_dir": os.path.join(os.environ["XDG_DATA_HOME"], "hornero", "tessdata"),
            "count": "2",
            "tesseract_present": "true",
        },
    }))
elif clean == ["agent", "list"]:
    print(json.dumps({
        "ok": True,
        "command": "agent list",
        "message": "Agents",
        "data": {
            "agents": "claude",
            "default": "claude",
            "agent.claude.exec": "claude",
            "agent.claude.installed": "true",
        },
    }))
elif clean[:2] == ["agent", "status"]:
    agent_id = clean[2] if len(clean) > 2 else "claude"
    print(json.dumps({
        "ok": True,
        "command": "agent status",
        "message": "OK",
        "data": {
            "name": agent_id,
            "exec": agent_id,
            "installed": "true",
            "auth": "present",
            "config_present": "true",
            "resolved_path": f"/usr/bin/{agent_id}",
            "is_default": "true",
        },
    }))
elif clean == ["agent", "default", "show"]:
    print(json.dumps({
        "ok": True,
        "command": "agent default show",
        "message": "Default: claude",
        "data": {"state": "selected", "default": "claude"},
    }))
elif clean == ["assistant", "status"]:
    print(json.dumps({
        "ok": True,
        "command": "assistant status",
        "message": "Assistant ready",
        "data": {"enabled": "false", "gateway": "local", "hermes": "stopped"},
    }))
elif clean == ["agent", "config", "status"]:
    print(json.dumps({
        "ok": True,
        "command": "agent config status",
        "message": "OK",
        "data": {"entries": "1", "targets": "1", "issues": "0"},
    }))
elif clean == ["plugin", "list"]:
    print(json.dumps({"ok": True, "command": "plugin list", "message": "OK", "data": {"plugins": "[]"}}))
elif clean == ["plugin", "catalog"]:
    print(json.dumps({
        "ok": True,
        "command": "plugin catalog",
        "message": "OK",
        "data": {"revision": "fixture-1", "plugins": "[]"},
    }))
else:
    print(json.dumps({"ok": True, "command": " ".join(clean), "message": "", "data": {}}))
EOF
chmod +x "$scratch/bin/horneroctl"

QT_ACCESSIBILITY=1 QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 \
HOME="$scratch/test-home" \
XDG_CONFIG_HOME="$scratch/user-config" \
XDG_DATA_HOME="$scratch/user-data" \
XDG_STATE_HOME="$scratch/user-state" \
XDG_CACHE_HOME="$scratch/user-cache" \
PATH="$scratch/bin:$PATH" \
QML2_IMPORT_PATH="$repo/plugin/qml${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}" \
    qs -p "$scratch/shell.qml" --no-duplicate >"$scratch/qs.log" 2>&1 &
qpid=$!

expected=(
    "push button: Take screenshot"
    "push button: Select region"
    "push button: Pick screen color"
    "push button: Refresh OCR languages"
    "push button: Launcher settings"
    "push button: Refresh agent, default, config and assistant state"
    "push button: Export Workstation Insights ledger as local JSON"
    "push button: Reload plugin list"
    "push button: Enable local Workstation Insights"
    "radio button: Live"
    "radio button: Recent bars"
)

out=""
for _ in $(seq 1 45); do
    if ! kill -0 "$qpid" 2>/dev/null; then
        echo "FAIL: quickshell exited prematurely" >&2
        cat "$scratch/qs.log" >&2
        exit 1
    fi
    out="$(python3 "$repo/tests/atspi/probe.py" --pid "$qpid" 2>/dev/null || true)"
    ready=true
    for item in "${expected[@]}"; do
        if ! grep -Fq "$item" <<<"$out"; then
            ready=false
            break
        fi
    done
    if [[ "$ready" == true ]]; then
        echo "$out"
        if grep -q '^MUTATION_ATTEMPT$' "$scratch/user-state/hornero/atspi-cli.log" 2>/dev/null; then
            echo "FAIL: fixture observed a mutating CLI request" >&2
            cat "$scratch/user-state/hornero/atspi-cli.log" >&2
            exit 1
        fi
        echo "PASS: M2.5 panes expose expected AT-SPI controls with zero mutating CLI calls"
        exit 0
    fi
    sleep 1
done

echo "FAIL: expected M2.5 AT-SPI accessibles did not appear" >&2
cat "$scratch/qs.log" >&2
echo "$out" >&2
exit 1
