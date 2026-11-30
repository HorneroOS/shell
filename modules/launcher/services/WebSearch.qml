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
        configWriteProc.payload = JSON.stringify({
            defaultEngine: root.defaultEngine,
            customEngines: root.customEngines
        }, null, 2);
        if (!configWriteProc.running)
            configWriteProc.running = true;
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

        property string payload: ""

        command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_WEBSEARCH_CFG")"; tmp="$HORNERO_WEBSEARCH_CFG.tmp.$$"; printf "%s" "$HORNERO_WEBSEARCH_BODY" > "$tmp"; mv -f "$tmp" "$HORNERO_WEBSEARCH_CFG"']
        environment: ({
                "HORNERO_WEBSEARCH_CFG": root.configPath,
                "HORNERO_WEBSEARCH_BODY": configWriteProc.payload
            })
    }
}
