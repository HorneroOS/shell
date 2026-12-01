pragma Singleton

import "calcparser.js" as CalcParser
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

// Calculator provider logic (shell#250 slice 1): evaluates the
// query with the shell's own safe arithmetic parser
// (calcparser.js). No eval, no Process, no external calculator
// is involved in evaluation; Qalculator/libqalculate is no
// longer consulted for launcher results.
//
// Currency FX rates are strictly opt-in (`fxOnlineEnabled: false` default)
// and cached daily at `${Paths.cache}/launcher/fx-rates.json`.
Singleton {
    id: root

    readonly property string configPath: `${Paths.state}/launcher/calc-fx.json`
    readonly property string cachePath: `${Paths.cache}/launcher/fx-rates.json`
    readonly property real staleMs: 86400000

    property bool fxOnlineEnabled: false
    readonly property bool fxEnabled: fxOnlineEnabled
    property string fxStatus: "offline"
    property real fxFetchedAt: 0
    property bool fxLoading: false
    property int fxRevision: 0

    property bool _configDone: false
    property bool _cacheDone: false

    // { ok, value, text } on success, { ok: false, error } else.
    function evaluate(expr: string): var {
        const _rev = root.fxRevision;
        return CalcParser.evaluate(expr);
    }

    function format(value: real): string {
        return CalcParser.format(value);
    }

    function looksLikeExpression(text: string): bool {
        const _rev = root.fxRevision;
        return CalcParser.looksLikeExpression(text);
    }

    function _saveConfig(): void {
        configFile.setText(JSON.stringify({
            fxOnlineEnabled: root.fxOnlineEnabled
        }, null, 2));
    }

    function _applyRatesPayload(payload: var): bool {
        if (!CalcParser.setFxRates(payload))
            return false;
        root.fxRevision++;
        return true;
    }

    function _maybeAutoRefresh(): void {
        if (!root._configDone || !root._cacheDone || !root.fxOnlineEnabled)
            return;
        if (root.fxFetchedAt <= 0 || (Date.now() - root.fxFetchedAt) > root.staleMs)
            root.refreshFxRates();
    }

    function setFxEnabled(enabled: bool): void {
        const next = !!enabled;
        if (root.fxOnlineEnabled === next)
            return;
        root.fxOnlineEnabled = next;
        root._saveConfig();
        if (next) {
            if (root.fxFetchedAt <= 0 || (Date.now() - root.fxFetchedAt) > root.staleMs)
                root.refreshFxRates();
        } else {
            root.fxLoading = false;
            root.fxStatus = root.fxFetchedAt > 0 ? "cached" : "offline";
        }
    }

    function refreshFxRates(): void {
        if (!root.fxOnlineEnabled || root.fxLoading)
            return;
        root.fxLoading = true;
        root.fxStatus = "refreshing";
        Requests.get("https://open.er-api.com/v6/latest/USD", text => {
            root.fxLoading = false;
            if (!root.fxOnlineEnabled)
                return;
            try {
                const obj = JSON.parse(text);
                const rates = obj && typeof obj.rates === "object" ? obj.rates : null;
                if (!rates) {
                    root.fxStatus = "error";
                    return;
                }
                const normalized = {
                    base: obj.base_code || obj.base || "USD",
                    rates: rates,
                    fetchedAt: Date.now()
                };
                if (root._applyRatesPayload(normalized)) {
                    root.fxFetchedAt = normalized.fetchedAt;
                    root.fxStatus = "cached";
                    cacheFile.setText(JSON.stringify(normalized, null, 2));
                } else {
                    root.fxStatus = "error";
                }
            } catch (e) {
                root.fxStatus = "error";
            }
        }, err => {
            root.fxLoading = false;
            root.fxStatus = root.fxFetchedAt > 0 ? "cached" : "error";
        }, "HorneroOS Shell Launcher FX (https://horneroos.com)");
    }

    Component.onCompleted: {
        configFile.reload();
        cacheFile.reload();
    }

    FileView {
        id: configFile

        // Optional state file: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.configPath
        watchChanges: false
        onLoaded: {
            try {
                const cfg = JSON.parse(text());
                if (typeof cfg.fxOnlineEnabled === "boolean")
                    root.fxOnlineEnabled = cfg.fxOnlineEnabled;
            } catch (e) {
            }
            root._configDone = true;
            root._maybeAutoRefresh();
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[calc] could not read ${root.configPath}: ${FileViewError.toString(err)}`);
            root._configDone = true;
            root._maybeAutoRefresh();
        }
    }

    FileView {
        id: cacheFile

        // Optional FX cache: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.cachePath
        watchChanges: false
        onLoaded: {
            try {
                const obj = JSON.parse(text());
                if (root._applyRatesPayload(obj)) {
                    root.fxFetchedAt = typeof obj.fetchedAt === "number" ? obj.fetchedAt : Date.now();
                    root.fxStatus = "cached";
                }
            } catch (e) {
            }
            root._cacheDone = true;
            root._maybeAutoRefresh();
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[calc] could not read ${root.cachePath}: ${FileViewError.toString(err)}`);
            root._cacheDone = true;
            root._maybeAutoRefresh();
        }
    }
}
