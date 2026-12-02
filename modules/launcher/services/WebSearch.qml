pragma Singleton

import "websearch.js" as Model
import qs.utils
import Quickshell
import Quickshell.Io
import QtQuick

// Launcher `?` Web Search provider.
//
// Privacy contract:
//   - Zero remote autocomplete or keystroke network requests.
//   - Only opens the search URL via `xdg-open` on explicit user activation (Enter/click).
Singleton {
    id: root

    readonly property string configPath: `${Paths.state}/launcher/websearch.json`
    readonly property var availableEngines: Model.ENGINES

    property string defaultEngine: "duckduckgo"
    property var customEngines: []

    function effectiveEngines(): var {
        if (Array.isArray(root.customEngines) && root.customEngines.length > 0)
            return root.customEngines;
        return Model.ENGINES;
    }

    function setDefaultEngine(engineId: string): void {
        const found = Model.findEngine(engineId, root.effectiveEngines());
        if (!found)
            return;
        root.defaultEngine = found.id;
        const body = JSON.stringify({
            defaultEngine: root.defaultEngine,
            customEngines: root.customEngines
        }, null, 2);
        if (configWriteProc.running) {
            configWriteProc.pendingPayload = body;
            configWriteProc.pending = true;
            return;
        }
        configWriteProc.begin(body);
    }

    function query(text: string): var {
        return Model.buildResults(text, root.defaultEngine, root.effectiveEngines());
    }

    function activate(payload: var): bool {
        const url = payload && payload.url ? String(payload.url) : "";
        if (!Model.isSafeHttpUrl(url))
            return false;
        Quickshell.execDetached(["xdg-open", url]);
        return true;
    }

    Component.onCompleted: configFile.reload()

    FileView {
        id: configFile

        // Optional state file: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.configPath
        watchChanges: false
        onLoaded: {
            try {
                const cfg = JSON.parse(text());
                if (typeof cfg.defaultEngine === "string" && cfg.defaultEngine)
                    root.defaultEngine = cfg.defaultEngine;
                if (Array.isArray(cfg.customEngines))
                    root.customEngines = cfg.customEngines;
            } catch (e) {
            }
        }
        onLoadFailed: {
        }
    }

    Process {
        id: configWriteProc

        property string sending: ""
        property string pendingPayload: ""
        property bool pending: false

        function begin(jsonText: string): void {
            sending = jsonText;
            command = [
                "sh", "-c",
                'set -e; dir="$(dirname "$1")"; mkdir -p "$dir"; chmod 700 "$dir" 2>/dev/null || true; tmp="$(mktemp "$dir/.websearch.XXXXXX")"; chmod 600 "$tmp"; cat > "$tmp"; mv -f "$tmp" "$1"',
                "--",
                root.configPath
            ];
            stdinEnabled = true;
            running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            write(sending);
            sending = "";
            stdinEnabled = false;
        }
        onExited: {
            if (pending) {
                const next = pendingPayload;
                pendingPayload = "";
                pending = false;
                begin(next);
            }
        }
    }
}
