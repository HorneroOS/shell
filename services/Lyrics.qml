pragma Singleton

import "lyrics.js" as Model
import qs.services
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

// Synced Lyrics Service.
//
// Resolution order:
//   1. Local `.lrc` sidecar file next to the playing media path (zero network).
//   2. Local cache under `$XDG_CACHE_HOME/hornero/lyrics/<key>.json`.
//   3. Opt-in LRCLIB API fallback (`onlineFallbackEnabled: false` by default).
//
// Idle-budget safe: zero timers run while hidden or paused.
Singleton {
    id: root

    readonly property string cacheDir: `${Paths.cache}/lyrics`
    readonly property string configPath: `${Paths.state}/lyrics/config.json`

    // Strictly opt-in: never makes network calls unless explicitly enabled.
    property bool onlineFallbackEnabled: false
    // Consumers (lyrics pane/overlay) toggle `visible` or call acquire()/release().
    property int _leases: 0
    property bool visible: _leases > 0

    readonly property var player: Players.active
    readonly property bool hasPlayer: player !== null && player !== undefined
    readonly property bool isPlaying: player?.isPlaying ?? false
    readonly property string trackTitle: player?.trackTitle ?? ""
    readonly property string trackArtist: player?.trackArtist ?? ""
    readonly property string trackAlbum: player?.trackAlbum ?? ""
    readonly property real trackLength: player?.length ?? 0
    readonly property string mediaUrl: (player?.metadata?.["xesam:url"] ?? "").toString()
    readonly property string sidecarPath: Model.sidecarPathForMedia(mediaUrl)
    readonly property string cacheKey: (trackArtist && trackTitle) ? Model.cacheKey(trackArtist, trackTitle, trackAlbum, trackLength) : ""
    readonly property string cachePath: cacheKey ? `${cacheDir}/${cacheKey}.json` : ""
    readonly property string trackKey: `${mediaUrl}|${trackArtist}|${trackTitle}|${trackAlbum}`

    property string status: "idle" // idle | loading | synced | plain | unavailable
    property string source: "none" // none | local | cache | lrclib
    property var lines: []
    property string plainText: ""
    property bool synced: false
    property string lastError: ""
    property real positionSeconds: 0

    readonly property int currentLineIndex: activeLineIndex(positionSeconds)

    property int _gen: 0
    property bool _sidecarChecked: false
    property bool _cacheChecked: false

    function acquire(): void {
        _leases++;
        if (_leases === 1)
            root.refreshPosition();
    }

    function release(): void {
        _leases = Math.max(0, _leases - 1);
    }

    function setOnlineFallbackEnabled(enabled: bool): void {
        root.onlineFallbackEnabled = !!enabled;
        configWriteProc.payload = JSON.stringify({ onlineFallbackEnabled: root.onlineFallbackEnabled }, null, 2);
        if (!configWriteProc.running)
            configWriteProc.running = true;
        if (root.onlineFallbackEnabled && (root.status === "unavailable" || root.status === "idle"))
            root.refresh();
    }

    function activeLineIndex(posSeconds: real): int {
        return Model.activeLineIndex(root.lines, posSeconds);
    }

    function previewPosition(seconds: real): void {
        const val = Number(seconds);
        root.positionSeconds = isFinite(val) ? Math.max(0, val) : 0;
    }

    function refreshPosition(): void {
        if (!root.hasPlayer) {
            root.positionSeconds = 0;
            return;
        }
        root.player.positionChanged();
        root.positionSeconds = Number(root.player.position) || 0;
    }

    function refresh(): void {
        root._gen++;
        root._sidecarChecked = false;
        root._cacheChecked = false;
        root.lines = [];
        root.plainText = "";
        root.synced = false;
        root.source = "none";
        root.lastError = "";

        if (!root.hasPlayer || (!root.sidecarPath && !root.trackTitle)) {
            root.status = "idle";
            return;
        }

        root.status = "loading";
        if (root.sidecarPath) {
            sidecarFile.reload();
        } else {
            root._sidecarChecked = true;
            root._tryCacheOrOnline(root._gen);
        }
    }

    function _applyResult(res: var, srcName: string): void {
        root.source = srcName;
        if (res.synced && res.lines.length > 0) {
            root.lines = res.lines;
            root.plainText = res.plainText || res.lines.map(l => l.text).filter(Boolean).join("\n");
            root.synced = true;
            root.status = "synced";
            root.lastError = "";
        } else if (res.plainText && res.plainText.length > 0) {
            root.lines = [];
            root.plainText = res.plainText;
            root.synced = false;
            root.status = "plain";
            root.lastError = "";
        } else {
            root.lines = [];
            root.plainText = "";
            root.synced = false;
            root.source = "none";
            root.status = "unavailable";
        }
    }

    function _tryCacheOrOnline(gen: int): void {
        if (gen !== root._gen)
            return;
        if (root.cachePath) {
            cacheFile.reload();
            return;
        }
        root._cacheChecked = true;
        root._tryOnline(gen);
    }

    function _tryOnline(gen: int): void {
        if (gen !== root._gen)
            return;
        if (!root.onlineFallbackEnabled || !root.trackArtist || !root.trackTitle) {
            root.status = "unavailable";
            root.source = "none";
            return;
        }
        const url = Model.buildLrclibUrl(root.trackArtist, root.trackTitle, root.trackAlbum, root.trackLength);
        if (!url) {
            root.status = "unavailable";
            root.source = "none";
            return;
        }
        Requests.get(url, text => {
            if (gen !== root._gen || !root.onlineFallbackEnabled)
                return;
            const res = Model.parseLrclibResponse(text);
            if (res.ok) {
                root._applyResult(res, "lrclib");
                if (root.cachePath)
                    root._writeCache(root.cachePath, text);
            } else {
                root.status = "unavailable";
                root.source = "none";
                root.lastError = qsTr("Lyrics not found");
            }
        }, err => {
            if (gen !== root._gen)
                return;
            root.status = "unavailable";
            root.source = "none";
            root.lastError = err ? String(err) : qsTr("Offline");
        }, "HorneroOS Shell Lyrics (https://horneroos.com)");
    }

    function _writeCache(path: string, body: string): void {
        const proc = cacheWriteComponent.createObject(root, {
            targetPath: path,
            payload: body
        });
        if (proc)
            proc.running = true;
    }

    onTrackKeyChanged: root.refresh()

    Component.onCompleted: {
        configFile.reload();
        root.refresh();
    }

    // Zero timers when hidden or paused (`test_idle_budget.py` safe).
    Timer {
        id: positionTimer

        interval: 400
        repeat: true
        running: root.visible && root.isPlaying && root.synced
        onTriggered: root.refreshPosition()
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
                if (typeof cfg.onlineFallbackEnabled === "boolean") {
                    root.onlineFallbackEnabled = cfg.onlineFallbackEnabled;
                    if (root.onlineFallbackEnabled && (root.status === "unavailable" || root.status === "idle"))
                        root.refresh();
                }
            } catch (e) {
            }
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[lyrics] could not read ${root.configPath}: ${FileViewError.toString(err)}`);
        }
    }

    FileView {
        id: sidecarFile

        // Optional sidecar .lrc: missing falls back to cache / online.
        printErrors: false
        path: root.sidecarPath
        watchChanges: false
        onLoaded: {
            const gen = root._gen;
            root._sidecarChecked = true;
            const parsed = Model.parseLrc(text());
            if (parsed.synced || parsed.plainLines.length > 0) {
                root._applyResult({
                    synced: parsed.synced,
                    lines: parsed.lines,
                    plainText: parsed.plainLines.join("\n")
                }, "local");
            } else {
                root._tryCacheOrOnline(gen);
            }
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[lyrics] could not read ${root.sidecarPath}: ${FileViewError.toString(err)}`);
            root._sidecarChecked = true;
            root._tryCacheOrOnline(root._gen);
        }
    }

    FileView {
        id: cacheFile

        // Optional cache entry: missing falls back to online / unavailable.
        printErrors: false
        path: root.cachePath
        watchChanges: false
        onLoaded: {
            const gen = root._gen;
            root._cacheChecked = true;
            const res = Model.parseLrclibResponse(text());
            if (res.ok)
                root._applyResult(res, "cache");
            else
                root._tryOnline(gen);
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[lyrics] could not read ${root.cachePath}: ${FileViewError.toString(err)}`);
            root._cacheChecked = true;
            root._tryOnline(root._gen);
        }
    }

    Process {
        id: configWriteProc

        property string payload: ""

        command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_LYRICS_CFG")"; tmp="$HORNERO_LYRICS_CFG.tmp.$$"; printf "%s" "$HORNERO_LYRICS_CFG_BODY" > "$tmp"; mv -f "$tmp" "$HORNERO_LYRICS_CFG"']
        environment: ({
                "HORNERO_LYRICS_CFG": root.configPath,
                "HORNERO_LYRICS_CFG_BODY": configWriteProc.payload
            })
    }

    Component {
        id: cacheWriteComponent

        Process {
            property string targetPath: ""
            property string payload: ""

            command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_LYRICS_CACHE")"; tmp="$HORNERO_LYRICS_CACHE.tmp.$$"; printf "%s" "$HORNERO_LYRICS_CACHE_BODY" > "$tmp"; mv -f "$tmp" "$HORNERO_LYRICS_CACHE"']
            environment: ({
                    "HORNERO_LYRICS_CACHE": targetPath,
                    "HORNERO_LYRICS_CACHE_BODY": payload
                })
            onExited: destroy()
        }
    }
}
