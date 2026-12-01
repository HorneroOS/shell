pragma ComponentBehavior: Bound

import qs.services
import Quickshell
import Quickshell.Io
import QtQuick
import "discoverhelpers.js" as DiscoverHelpers

// Offline-safe remote wallpaper discovery & download service.
// M2.2 extends `sources` with CC0 collections (AIC, NASA, Met) without modifying
// WallpaperGalleryWindow.qml or FloatingToolbar.qml.
Item {
    id: service

    readonly property var sources: [
        { id: "wikimedia", label: qsTr("Wikimedia"), shortLabel: qsTr("Wikimedia"), license: qsTr("Open licenses") },
        { id: "wallhaven", label: qsTr("Wallhaven"), shortLabel: qsTr("Wallhaven"), license: qsTr("Uploader terms") },
        { id: "aic", label: qsTr("Art Institute of Chicago"), shortLabel: qsTr("AIC"), license: "CC0 1.0" },
        { id: "nasa", label: qsTr("NASA"), shortLabel: qsTr("NASA"), license: qsTr("Public Domain") },
        { id: "met", label: qsTr("The Met"), shortLabel: qsTr("Met"), license: "CC0 1.0" },
        { id: "all", label: qsTr("All CC0 / open"), shortLabel: qsTr("All"), license: qsTr("CC0 / open") }
    ]

    property string activeSource: "wikimedia"
    property var results: []
    property bool loading: false
    property string error: ""
    property string lastQuery: ""
    property string downloadingUrl: ""
    property real pendingOriginX: 0.5
    property real pendingOriginY: 0.5
    property int _discoverSeq: 0
    property int _downloadSeq: 0
    property var thumbCache: ({})
    property var thumbPending: ({})
    property var _thumbQueue: []

    signal downloadCompleted(string localPath, real originX, real originY)
    signal resultsUpdated()
    signal thumbReady(string url, string localPath)

    visible: false
    width: 0
    height: 0

    function isSafeSourceUrl(url: string): bool {
        return DiscoverHelpers.isSafeSourceUrl(url);
    }

    function sourceLicense(sourceId: string): string {
        for (let i = 0; i < sources.length; i++) {
            if (sources[i].id === sourceId)
                return sources[i].license || "";
        }
        return "";
    }

    function isAllowlistedThumbUrl(url: string): bool {
        return DiscoverHelpers.isAllowlistedThumbUrl(url);
    }

    function thumbLocalSource(url: string): string {
        const p = thumbCache[url] || "";
        return p ? `file://${p}` : "";
    }

    function parseThumbEnvelope(rawStdout: string): var {
        const raw = String(rawStdout || "").trim();
        if (!raw)
            return { ok: false, error: qsTr("Thumbnail cache failed."), path: "" };
        try {
            const parsed = JSON.parse(raw);
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed) || parsed.ok === false)
                return { ok: false, error: qsTr("Thumbnail cache failed."), path: "" };
            const candidate = parsed?.data?.path ?? parsed?.path ?? "";
            const p = typeof candidate === "string" ? candidate.trim() : "";
            if (!p.startsWith("/") || p.includes("\n") || p.includes("\r"))
                return { ok: false, error: qsTr("Thumbnail cache failed."), path: "" };
            return { ok: true, error: "", path: p };
        } catch (e) {
            return { ok: false, error: qsTr("Thumbnail cache failed."), path: "" };
        }
    }

    function ensureThumb(url: string): void {
        if (!DiscoverHelpers.isAllowlistedThumbUrl(url))
            return;
        if (thumbCache[url] || thumbPending[url] || _thumbQueue.indexOf(url) >= 0)
            return;
        _thumbQueue = _thumbQueue.concat([url]);
        _pumpThumb();
    }

    function _pumpThumb(): void {
        if (thumbProc.running || _thumbQueue.length === 0)
            return;
        const next = _thumbQueue[0];
        _thumbQueue = _thumbQueue.slice(1);
        const pending = Object.assign({}, thumbPending);
        pending[next] = true;
        thumbPending = pending;
        thumbProc.targetUrl = next;
        thumbProc.running = true;
    }

    function sourceLabel(sourceId: string): string {
        for (let i = 0; i < sources.length; i++) {
            if (sources[i].id === sourceId)
                return sources[i].label;
        }
        return sourceId || qsTr("Wikimedia");
    }

    function cycleSource(): string {
        if (!sources || sources.length === 0)
            return activeSource;
        let idx = 0;
        for (let i = 0; i < sources.length; i++) {
            if (sources[i].id === activeSource) {
                idx = i;
                break;
            }
        }
        activeSource = sources[(idx + 1) % sources.length].id;
        return activeSource;
    }

    function extractCliError(stdoutText: string, stderrText: string, fallback: string): string {
        const out = String(stdoutText || "").trim();
        const err = String(stderrText || "").trim();
        if (out) {
            try {
                const parsed = JSON.parse(out);
                if (parsed && typeof parsed.message === "string" && parsed.message.trim() !== "")
                    return parsed.message.trim();
                const parsedErr = parsed?.data?.error ?? parsed?.error;
                if (typeof parsedErr === "string" && parsedErr.trim() !== "")
                    return parsedErr.trim();
            } catch (e) {
            }
        }
        if (err) {
            try {
                const parsedErr = JSON.parse(err);
                if (parsedErr && typeof parsedErr.message === "string" && parsedErr.message.trim() !== "")
                    return parsedErr.message.trim();
                const nestedErr = parsedErr?.data?.error ?? parsedErr?.error;
                if (typeof nestedErr === "string" && nestedErr.trim() !== "")
                    return nestedErr.trim();
            } catch (e) {
            }
            return err;
        }
        if (out)
            return out;
        return fallback;
    }

    function parseDiscoverEnvelope(rawStdout: string, fallbackSource: string): var {
        try {
            const trimmedInput = String(rawStdout || "").trim();
            const parsed = JSON.parse(trimmedInput || "[]");
            if (!Array.isArray(parsed) && parsed && parsed.ok === false) {
                const msg = (typeof parsed.message === "string" && parsed.message.trim())
                    ? parsed.message.trim()
                    : ((typeof parsed?.data?.error === "string" && parsed.data.error.trim())
                        ? parsed.data.error.trim()
                        : ((typeof parsed?.error === "string" && parsed.error.trim())
                            ? parsed.error.trim()
                            : qsTr("Remote discovery failed.")));
                return {
                    ok: false,
                    error: msg,
                    items: []
                };
            }
            let rawResults = Array.isArray(parsed)
                ? parsed
                : (parsed?.data?.results ?? parsed?.data?.items ?? parsed?.data?.wallpapers ?? parsed?.results ?? parsed?.items ?? parsed?.wallpapers ?? []);
            for (let depth = 0; depth < 3 && typeof rawResults === "string"; depth++) {
                const trimmedResults = rawResults.trim();
                if (!trimmedResults) {
                    rawResults = [];
                    break;
                }
                rawResults = JSON.parse(trimmedResults);
            }
            if (!Array.isArray(rawResults))
                rawResults = [];

            const validItems = rawResults.filter(item => item && typeof item === "object" && !Array.isArray(item));
            const mapped = validItems.map((item, idx) => {
                const rawImageUrl = item.image_url ?? item.url ?? item.downloadUrl ?? item.imageUrl ?? "";
                const imageUrl = DiscoverHelpers.isSafeSourceUrl(rawImageUrl) ? rawImageUrl : "";
                const rawThumbUrl = item.thumb_url ?? item.thumbUrl ?? item.thumbnailUrl ?? item.previewUrl ?? item.thumb ?? imageUrl;
                const thumbUrl = DiscoverHelpers.isSafeSourceUrl(rawThumbUrl) ? rawThumbUrl : imageUrl;
                const rawSourceUrl = item.source_url ?? item.sourceUrl ?? "";
                const sourceUrl = DiscoverHelpers.isSafeSourceUrl(rawSourceUrl) ? rawSourceUrl : "";
                const sourceName = String(item.source ?? fallbackSource ?? "");
                const numWidth = Number(item.width ?? 0);
                const numHeight = Number(item.height ?? 0);
                const rawTags = Array.isArray(item.tags) ? item.tags.join(" ") : String(item.tags ?? "");
                return {
                    "id": String(item.id ?? (imageUrl || idx)),
                    "path": String(item.path ?? ""),
                    "name": String(item.title ?? item.name ?? item.id ?? qsTr("Discovered wallpaper")),
                    "url": imageUrl,
                    "thumbUrl": thumbUrl,
                    "sourceUrl": sourceUrl,
                    "source": sourceName,
                    "author": String(item.author ?? item.creator ?? item.artist ?? ""),
                    "license": String(item.license ?? item.licenseShort ?? ""),
                    "width": Number.isFinite(numWidth) ? numWidth : 0,
                    "height": Number.isFinite(numHeight) ? numHeight : 0,
                    "tags": rawTags,
                    "color": String(item.color ?? ""),
                    "isRemote": true
                };
            });
            return { ok: true, error: "", items: mapped };
        } catch (e) {
            return { ok: false, error: qsTr("Could not parse discovery results."), items: [] };
        }
    }

    function parseDownloadEnvelope(rawStdout: string): var {
        const raw = String(rawStdout || "").trim();
        if (!raw)
            return { ok: false, error: qsTr("Download completed without output."), path: "" };
        try {
            const parsed = JSON.parse(raw);
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
                return { ok: false, error: qsTr("Wallpaper download failed."), path: "" };
            if (parsed.ok === false) {
                const msg = (typeof parsed.message === "string" && parsed.message.trim())
                    ? parsed.message.trim()
                    : ((typeof parsed?.data?.error === "string" && parsed.data.error.trim())
                        ? parsed.data.error.trim()
                        : ((typeof parsed?.error === "string" && parsed.error.trim())
                            ? parsed.error.trim()
                            : qsTr("Wallpaper download failed.")));
                return {
                    ok: false,
                    error: msg,
                    path: ""
                };
            }
            const candidate = parsed?.data?.path ?? parsed?.data?.file ?? parsed?.data?.wallpaper ?? parsed?.path ?? parsed?.file ?? parsed?.wallpaper ?? "";
            const p = typeof candidate === "string" ? candidate.trim() : "";
            if (!p)
                return { ok: false, error: qsTr("Download completed without a local wallpaper path."), path: "" };
            return { ok: true, error: "", path: p };
        } catch (e) {
            return { ok: false, error: qsTr("Wallpaper download failed."), path: "" };
        }
    }

    function search(query: string, sourceId: string): void {
        const trimmed = String(query || "").trim();
        if (!trimmed) {
            error = qsTr("Enter a search query first.");
            return;
        }
        const src = sourceId || activeSource;
        lastQuery = trimmed;
        error = "";
        loading = true;
        _discoverSeq++;
        if (discoverProc.running) {
            discoverProc.pendingSeq = _discoverSeq;
            discoverProc.pendingQuery = trimmed;
            discoverProc.pendingSource = src;
            discoverProc.hasPending = true;
            discoverProc.running = false;
            return;
        }
        discoverProc.hasPending = false;
        discoverProc.activeSeq = _discoverSeq;
        discoverProc.queryText = trimmed;
        discoverProc.sourceProvider = src;
        discoverProc.running = true;
    }

    function cancelSearch(): void {
        _discoverSeq++;
        loading = false;
        discoverProc.hasPending = false;
        discoverProc.running = false;
    }

    function cancelDownload(): void {
        _downloadSeq++;
        downloadingUrl = "";
        downloadProc.hasPending = false;
        downloadProc.running = false;
    }

    function cancelAll(): void {
        cancelSearch();
        cancelDownload();
        _thumbQueue = [];
        thumbPending = ({});
        thumbProc.running = false;
    }

    function download(entry: var, nx: real, ny: real): void {
        const url = entry?.url || entry?.image_url || entry?.thumbUrl || entry?.thumb_url || "";
        if (!DiscoverHelpers.isSafeSourceUrl(url))
            return;
        _downloadSeq++;
        downloadingUrl = url;
        pendingOriginX = nx;
        pendingOriginY = ny;
        error = "";
        if (downloadProc.running) {
            downloadProc.pendingSeq = _downloadSeq;
            downloadProc.pendingTargetUrl = url;
            downloadProc.pendingOriginX = nx;
            downloadProc.pendingOriginY = ny;
            downloadProc.hasPending = true;
            downloadProc.running = false;
            return;
        }
        downloadProc.hasPending = false;
        downloadProc.activeSeq = _downloadSeq;
        downloadProc.targetUrl = url;
        downloadProc.activeOriginX = nx;
        downloadProc.activeOriginY = ny;
        downloadProc.running = true;
    }

    Process {
        id: discoverProc

        property int activeSeq: 0
        property string queryText: ""
        property string sourceProvider: "wikimedia"
        property bool hasPending: false
        property int pendingSeq: 0
        property string pendingQuery: ""
        property string pendingSource: "wikimedia"

        command: ["horneroctl", "--json", "wallpaper", "discover", discoverProc.queryText, "--source", discoverProc.sourceProvider, "--limit", "16"]
        running: false
        stdout: StdioCollector { id: discoverStdout }
        stderr: StdioCollector { id: discoverStderr }
        onExited: (exitCode, exitStatus) => {
            const exitedSeq = discoverProc.activeSeq;
            if (discoverProc.hasPending) {
                const nextSeq = discoverProc.pendingSeq;
                const nextQuery = discoverProc.pendingQuery;
                const nextSource = discoverProc.pendingSource;
                discoverProc.hasPending = false;
                if (nextSeq === service._discoverSeq) {
                    Qt.callLater(() => {
                        if (discoverProc.hasPending || nextSeq !== service._discoverSeq || discoverProc.running)
                            return;
                        discoverProc.activeSeq = nextSeq;
                        discoverProc.queryText = nextQuery;
                        discoverProc.sourceProvider = nextSource;
                        discoverProc.running = true;
                    });
                }
            }
            if (exitedSeq !== service._discoverSeq)
                return;
            service.loading = false;
            if (exitCode !== 0) {
                service.error = service.extractCliError(
                    discoverStdout.text,
                    discoverStderr.text,
                    qsTr("Remote discovery failed (exit %1)").arg(exitCode)
                );
                return;
            }
            const res = service.parseDiscoverEnvelope(discoverStdout.text, discoverProc.sourceProvider);
            if (!res.ok) {
                service.error = res.error;
                return;
            }
            service.results = res.items;
            service.resultsUpdated();
            for (let i = 0; i < res.items.length; i++)
                service.ensureThumb(res.items[i].thumbUrl || res.items[i].url || "");
        }
    }

    Process {
        id: thumbProc

        property string targetUrl: ""

        command: ["horneroctl", "--json", "wallpaper", "thumb", thumbProc.targetUrl]
        running: false
        stdout: StdioCollector { id: thumbStdout }
        stderr: StdioCollector { id: thumbStderr }
        onExited: (exitCode, exitStatus) => {
            const url = thumbProc.targetUrl;
            const pending = Object.assign({}, service.thumbPending);
            delete pending[url];
            service.thumbPending = pending;
            if (exitCode === 0) {
                const res = service.parseThumbEnvelope(thumbStdout.text);
                if (res.ok && res.path) {
                    const cache = Object.assign({}, service.thumbCache);
                    cache[url] = res.path;
                    service.thumbCache = cache;
                    service.thumbReady(url, res.path);
                }
            }
            service._pumpThumb();
        }
    }

    Process {
        id: downloadProc

        property int activeSeq: 0
        property string targetUrl: ""
        property real activeOriginX: 0.5
        property real activeOriginY: 0.5
        property bool hasPending: false
        property int pendingSeq: 0
        property string pendingTargetUrl: ""
        property real pendingOriginX: 0.5
        property real pendingOriginY: 0.5

        command: ["horneroctl", "--json", "wallpaper", "download", "--yes", downloadProc.targetUrl]
        running: false
        stdout: StdioCollector { id: downloadStdout }
        stderr: StdioCollector { id: downloadStderr }
        onExited: (exitCode, exitStatus) => {
            const exitedSeq = downloadProc.activeSeq;
            const originX = downloadProc.activeOriginX;
            const originY = downloadProc.activeOriginY;
            if (downloadProc.hasPending) {
                const nextSeq = downloadProc.pendingSeq;
                const nextTarget = downloadProc.pendingTargetUrl;
                const nextOriginX = downloadProc.pendingOriginX;
                const nextOriginY = downloadProc.pendingOriginY;
                downloadProc.hasPending = false;
                if (nextSeq === service._downloadSeq) {
                    Qt.callLater(() => {
                        if (downloadProc.hasPending || nextSeq !== service._downloadSeq || downloadProc.running)
                            return;
                        downloadProc.activeSeq = nextSeq;
                        downloadProc.targetUrl = nextTarget;
                        downloadProc.activeOriginX = nextOriginX;
                        downloadProc.activeOriginY = nextOriginY;
                        downloadProc.running = true;
                    });
                }
            }
            if (exitedSeq !== service._downloadSeq)
                return;
            service.downloadingUrl = "";
            if (exitCode !== 0) {
                service.error = service.extractCliError(
                    downloadStdout.text,
                    downloadStderr.text,
                    qsTr("Wallpaper download failed (exit %1)").arg(exitCode)
                );
                return;
            }
            const res = service.parseDownloadEnvelope(downloadStdout.text);
            if (!res.ok) {
                service.error = res.error;
                return;
            }
            if (res.path) {
                Wallpapers.refreshDiscovered();
                service.downloadCompleted(res.path, originX, originY);
            } else {
                service.error = qsTr("Download completed without a local wallpaper path.");
            }
        }
    }
}
