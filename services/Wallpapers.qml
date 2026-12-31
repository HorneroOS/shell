pragma Singleton

import qs.config
import qs.services
import qs.utils
import Hornero.Internal
import Hornero.Models
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick

Searcher {
    id: root

    readonly property string wallpaperPointerPath: Paths.wallpaperPointer
    readonly property string dataWallsdir: `${Paths.data}/wallpapers`
    readonly property string discoveredWallsdir: `${Paths.data}/wallpapers/discovered`
    readonly property string favoritesPath: `${Paths.state}/wallpaper/favorites.json`
    readonly property string slideshowPath: `${Paths.state}/wallpaper/slideshow.json`
    readonly property string monitorsPath: `${Paths.state}/wallpaper/monitors.json`
    readonly property string videoPosterCacheDir: `${Paths.imagecache}/video-thumbs`
    readonly property var slideshowIntervals: [60000, 300000, 900000, 1800000, 3600000]
    readonly property var slideshowOrders: ["sequential", "random"]
    readonly property var slideshowScopes: ["all", "favorites"]

    property bool showPreview: false
    readonly property string current: showPreview ? previewPath : actualCurrent
    property string previewPath
    property string previewScreen: ""
    property string actualCurrent
    property string colorFilter: ""

    // Normalized (0..1) reveal origin set by cursor or thumbnail click.
    property real transitionOriginX: 0.5
    property real transitionOriginY: 0.5
    property real transitionOriginSetAt: 0

    // Per-monitor wallpaper overrides: screenName -> file path.
    property var screenWallpapers: ({})
    property bool monitorsLoaded: false

    // Persisted favorite wallpaper paths + slideshow rotation state.
    property var favorites: []
    property bool favoritesLoaded: false
    property bool slideshowEnabled: false
    property int slideshowIntervalMs: 300000
    property bool slideshowLoaded: false
    property string slideshowOrder: "sequential" // "sequential" | "random"
    property string slideshowScope: "all"        // "all" | "favorites"
    property bool slideshowPauseOnBattery: true
    property bool slideshowPauseOnFullscreen: true
    property bool slideshowPauseOnOccluded: true
    property bool videoPauseOnOccluded: true
    property bool sessionLocked: false

    // Cached pixel dimensions for local wallpapers: path -> { width, height }.
    property var resolutionMap: ({})
    property bool _probingResolutions: false

    // Cached video poster thumbnails: videoPath -> posterFilePath.
    property var videoPosterMap: ({})
    property var _videoPosterQueue: []
    property var _failedVideoPosters: ({})
    property bool _generatingPoster: false

    readonly property bool _batteryDischarging: !!(UPower.displayDevice
        && UPower.displayDevice.isPresent
        && UPower.displayDevice.isLaptopBattery
        && UPower.displayDevice.state === UPowerDeviceState.Discharging)

    readonly property bool _fullscreenActive: {
        if (Compositor.hasFullscreenOnFocusedOutput())
            return true;
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; i++) {
            if (Compositor.hasFullscreenOnScreen(screens[i]))
                return true;
        }
        return false;
    }

    readonly property bool _allScreensOccluded: {
        if (!Compositor.connected)
            return false;
        const screens = Quickshell.screens || [];
        if (screens.length === 0)
            return false;
        for (let i = 0; i < screens.length; i++) {
            if (Compositor.hasOnlyFloatingWindowsOnScreen(screens[i]))
                return false;
        }
        return true;
    }

    readonly property string slideshowPausedReason: {
        if (!slideshowEnabled)
            return "";
        if (sessionLocked)
            return "locked";
        if (Experience.gaming)
            return "gaming";
        if (slideshowPauseOnBattery && _batteryDischarging)
            return "battery";
        if (slideshowPauseOnFullscreen && _fullscreenActive)
            return "fullscreen";
        if (slideshowPauseOnOccluded && _allScreensOccluded)
            return "occluded";
        return "";
    }
    readonly property bool slideshowPaused: slideshowPausedReason !== ""

    property string pendingGalleryQuery: ""
    signal galleryRequested()

    function openGallery(query = ""): void {
        root.pendingGalleryQuery = (query ?? "").toString().trim();
        root.galleryRequested();
    }

    function setSessionLocked(locked: bool): void {
        root.sessionLocked = !!locked;
    }

    function refreshDiscovered(): void {
        dataWallpapers.path = "";
        dataWallpapers.path = root.dataWallsdir;
        discoveredWallpapers.path = "";
        discoveredWallpapers.path = root.discoveredWallsdir;
    }

    function setTransitionOrigin(nx: real, ny: real): void {
        const clampedX = Math.max(0.0, Math.min(1.0, Number(nx)));
        const clampedY = Math.max(0.0, Math.min(1.0, Number(ny)));
        transitionOriginX = isFinite(clampedX) ? clampedX : 0.5;
        transitionOriginY = isFinite(clampedY) ? clampedY : 0.5;
        transitionOriginSetAt = Date.now();
    }

    function wallpaperFor(screenName: string): string {
        return wallpaperForScreen(screenName);
    }

    function wallpaperForScreen(screenName: string): string {
        if (showPreview && (!previewScreen || previewScreen === screenName))
            return previewPath;
        const cfgMap = Config.background?.perScreenWallpapers;
        if (screenName && cfgMap && typeof cfgMap === "object" && cfgMap[screenName])
            return String(cfgMap[screenName]);
        if (screenName && screenWallpapers && screenWallpapers[screenName])
            return screenWallpapers[screenName];
        return actualCurrent;
    }

    function setWallpaper(path: string): void {
        if (!path)
            return;
        actualCurrent = path;
        ThemePipeline.setWallpaper(path);
    }

    function setWallpaperForScreen(arg1: string, arg2: string): void {
        let path = arg1;
        let screenName = arg2;
        if (arg2 && (arg2.includes("/") || arg2.startsWith("file://")) && !(arg1.includes("/") || arg1.startsWith("file://"))) {
            screenName = arg1;
            path = arg2;
        }
        if (path && path.startsWith("file://"))
            path = Paths.toLocalFile(path) || path.replace(/^file:\/\//, "");
        if (!path)
            return;
        if (!screenName) {
            screenWallpapers = ({});
            if (Config.background && typeof Config.background.perScreenWallpapers === "object") {
                Config.background.perScreenWallpapers = ({});
                Config.save();
            }
            monitorsSaveTimer.restart();
            setWallpaper(path);
            return;
        }
        const nextMap = Object.assign({}, screenWallpapers);
        nextMap[screenName] = path;
        screenWallpapers = nextMap;
        if (Config.background) {
            const nextCfg = Object.assign({}, Config.background.perScreenWallpapers || {});
            nextCfg[screenName] = path;
            Config.background.perScreenWallpapers = nextCfg;
            Config.save();
        }
        monitorsSaveTimer.restart();
        const primaryName = Compositor.focusedOutputName || (Quickshell.screens.length > 0 ? (Quickshell.screens[0]?.name ?? "") : "");
        if (screenName === primaryName || !actualCurrent)
            setWallpaper(path);
    }

    function clearScreenWallpaper(screenName: string): void {
        if (!screenName)
            return;
        let changed = false;
        if (screenWallpapers && screenWallpapers[screenName]) {
            const nextMap = Object.assign({}, screenWallpapers);
            delete nextMap[screenName];
            screenWallpapers = nextMap;
            monitorsSaveTimer.restart();
            changed = true;
        }
        const cfgMap = Config.background?.perScreenWallpapers;
        if (cfgMap && typeof cfgMap === "object" && cfgMap[screenName]) {
            const nextCfg = Object.assign({}, cfgMap);
            delete nextCfg[screenName];
            Config.background.perScreenWallpapers = nextCfg;
            Config.save();
            changed = true;
        }
        if (!changed)
            return;
    }

    function clearWallpaperForScreen(screenName: string): void {
        clearScreenWallpaper(screenName);
    }

    function preview(path: string): void {
        previewPath = path;
        previewScreen = "";
        showPreview = true;
    }

    function stopPreview(): void {
        showPreview = false;
        previewScreen = "";
    }

    function isFavorite(path: string): bool {
        return !!path && Array.isArray(favorites) && favorites.indexOf(path) >= 0;
    }

    function toggleFavorite(path: string): bool {
        if (!path)
            return false;
        const next = Array.isArray(favorites) ? favorites.slice() : [];
        const idx = next.indexOf(path);
        let added = false;
        if (idx >= 0) {
            next.splice(idx, 1);
        } else {
            next.push(path);
            added = true;
        }
        favorites = next;
        favoritesSaveTimer.restart();
        return added;
    }

    function _slideshowConfigDefault(key: string, fallback: var): var {
        const cfg = Config.background?.slideshow;
        return (cfg && cfg[key] !== undefined) ? cfg[key] : fallback;
    }

    function _applyDefaultSlideshowConfig(): void {
        const cfgEnabled = _slideshowConfigDefault("enabled", undefined);
        if (typeof cfgEnabled === "boolean")
            slideshowEnabled = cfgEnabled;
        const cfgInt = Number(_slideshowConfigDefault("intervalMs", slideshowIntervalMs));
        if (slideshowIntervals.indexOf(cfgInt) >= 0)
            slideshowIntervalMs = cfgInt;
        const cfgOrder = _slideshowConfigDefault("order", slideshowOrder);
        if (slideshowOrders.indexOf(cfgOrder) >= 0)
            slideshowOrder = cfgOrder;
        const cfgScope = _slideshowConfigDefault("scope", slideshowScope);
        if (slideshowScopes.indexOf(cfgScope) >= 0)
            slideshowScope = cfgScope;
        const cfgBattery = _slideshowConfigDefault("pauseOnBattery", undefined);
        if (typeof cfgBattery === "boolean")
            slideshowPauseOnBattery = cfgBattery;
        const cfgFullscreen = _slideshowConfigDefault("pauseOnFullscreen", undefined);
        if (typeof cfgFullscreen === "boolean")
            slideshowPauseOnFullscreen = cfgFullscreen;
        const cfgOccluded = _slideshowConfigDefault("pauseOnOccluded", undefined);
        if (typeof cfgOccluded === "boolean")
            slideshowPauseOnOccluded = cfgOccluded;
        const cfgVideoOccluded = Config.background?.video?.pauseOnOccluded;
        if (typeof cfgVideoOccluded === "boolean")
            videoPauseOnOccluded = cfgVideoOccluded;
    }

    function setSlideshowEnabled(enabled: bool): void {
        slideshowEnabled = !!enabled;
        slideshowSaveTimer.restart();
    }

    function toggleSlideshow(): bool {
        setSlideshowEnabled(!slideshowEnabled);
        return slideshowEnabled;
    }

    function setSlideshowInterval(ms: int): void {
        const valid = slideshowIntervals.indexOf(ms) >= 0 ? ms : 300000;
        slideshowIntervalMs = valid;
        slideshowSaveTimer.restart();
    }

    function cycleSlideshowInterval(): int {
        const idx = slideshowIntervals.indexOf(slideshowIntervalMs);
        const nextMs = slideshowIntervals[(idx + 1) % slideshowIntervals.length];
        setSlideshowInterval(nextMs);
        return nextMs;
    }

    function setSlideshowOrder(order: string): void {
        slideshowOrder = slideshowOrders.indexOf(order) >= 0 ? order : "sequential";
        slideshowSaveTimer.restart();
    }

    function toggleSlideshowOrder(): string {
        setSlideshowOrder(slideshowOrder === "random" ? "sequential" : "random");
        return slideshowOrder;
    }

    function setSlideshowScope(scope: string): void {
        slideshowScope = slideshowScopes.indexOf(scope) >= 0 ? scope : "all";
        slideshowSaveTimer.restart();
    }

    function toggleSlideshowScope(): string {
        setSlideshowScope(slideshowScope === "favorites" ? "all" : "favorites");
        return slideshowScope;
    }

    function setSlideshowPausePolicy(key: string, enabled: bool): void {
        const val = !!enabled;
        if (key === "battery")
            slideshowPauseOnBattery = val;
        else if (key === "fullscreen")
            slideshowPauseOnFullscreen = val;
        else if (key === "occluded")
            slideshowPauseOnOccluded = val;
        else if (key === "videoOccluded") {
            videoPauseOnOccluded = val;
            if (Config.background?.video && typeof Config.background.video.pauseOnOccluded === "boolean") {
                Config.background.video.pauseOnOccluded = val;
                Config.save();
            }
        } else
            return;
        slideshowSaveTimer.restart();
    }

    // Catalogue entries are wallpapers only: image or video files.
    // Anything else shipped next to them (collection/provenance JSON,
    // docs) must never reach an image consumer such as CachingImage.
    function _isCatalogueEntry(entry: var): bool {
        if (!entry || entry.isDir || !entry.path)
            return false;
        const name = String(entry.name || entry.path).toLowerCase();
        return Images.isValidImageByName(name) || Images.isAnimatedImage(name);
    }

    function _dedupeCatalogueEntries(entries: var): var {
        const out = [];
        const seen = ({});
        for (let i = 0; i < entries.length; i++) {
            const e = entries[i];
            if (!root._isCatalogueEntry(e) || seen[e.path])
                continue;
            seen[e.path] = true;
            out.push(e);
        }
        return out;
    }

    function _playableWallpapers(): var {
        const out = [];
        const seen = ({});
        const entries = root.list || [];
        for (let i = 0; i < entries.length; i++) {
            const e = entries[i];
            if (!e || e.isDir || !e.path || seen[e.path])
                continue;
            seen[e.path] = true;
            const name = String(e.name || e.path).toLowerCase();
            if (Images.isValidImageByName(name) || Images.isAnimatedImage(name))
                out.push(e);
        }
        return out;
    }

    function advanceSlideshow(): string {
        let pool = _playableWallpapers();
        if (slideshowScope === "favorites")
            pool = pool.filter(e => isFavorite(e.path));
        if (pool.length === 0)
            return "";
        const focusedOut = Compositor.focusedOutputName || "";
        const focusedOverride = (Config.background?.slideshow?.scope === "focused" && focusedOut && screenWallpapers && screenWallpapers[focusedOut])
            ? focusedOut
            : "";
        const curPath = focusedOverride ? screenWallpapers[focusedOverride] : root.actualCurrent;
        let target = pool[0];
        if (slideshowOrder === "random") {
            if (pool.length > 1) {
                let pick = Math.floor(Math.random() * pool.length);
                if (pool[pick].path === curPath)
                    pick = (pick + 1 + Math.floor(Math.random() * (pool.length - 1))) % pool.length;
                target = pool[pick];
            }
        } else {
            const idx = pool.findIndex(e => e.path === curPath);
            target = pool[(idx + 1 + pool.length) % pool.length];
        }
        setTransitionOrigin(0.5, 0.5);
        if (focusedOverride)
            setWallpaperForScreen(target.path, focusedOverride);
        else
            setWallpaper(target.path);
        return target.path;
    }

    function _posterCachePath(videoPath: string): string {
        const s = String(videoPath || "");
        let h1 = 2166136261;
        let h2 = 5381;
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i);
            h1 = ((h1 ^ c) * 16777619) >>> 0;
            h2 = (((h2 << 5) + h2) ^ c) >>> 0;
        }
        const rawBase = s.split("/").pop() || "video";
        const slug = rawBase.replace(/[^A-Za-z0-9._-]/g, "_").slice(-32);
        return `${root.videoPosterCacheDir}/${h1.toString(16)}_${h2.toString(16)}_${slug}.jpg`;
    }

    function ensureVideoPoster(path: string): void {
        const p = String(path || "");
        if (!p || !Images.isVideo(p.toLowerCase()))
            return;
        if (videoPosterMap[p] || _failedVideoPosters[p])
            return;
        if (_videoPosterQueue.indexOf(p) >= 0)
            return;
        _videoPosterQueue = _videoPosterQueue.concat([p]);
        _pumpVideoPosterQueue();
    }

    function _pumpVideoPosterQueue(): void {
        if (_generatingPoster || _videoPosterQueue.length === 0)
            return;
        const nextPath = _videoPosterQueue[0];
        _videoPosterQueue = _videoPosterQueue.slice(1);
        _generatingPoster = true;
        posterProc.videoPath = nextPath;
        posterProc.posterPath = _posterCachePath(nextPath);
        posterProc.running = true;
    }

    function nextWallpaper(): string {
        const items = _playableWallpapers();
        if (items.length === 0)
            return "";
        const idx = items.findIndex(e => e.path === root.actualCurrent);
        const target = items[(idx + 1 + items.length) % items.length];
        root.setWallpaper(target.path);
        return target.path;
    }

    function prevWallpaper(): string {
        const items = _playableWallpapers();
        if (items.length === 0)
            return "";
        const idx = items.findIndex(e => e.path === root.actualCurrent);
        const target = idx <= 0 ? items[items.length - 1] : items[idx - 1];
        root.setWallpaper(target.path);
        return target.path;
    }

    function randomWallpaper(): string {
        const items = _playableWallpapers();
        if (items.length === 0)
            return "";
        if (items.length === 1) {
            root.setWallpaper(items[0].path);
            return items[0].path;
        }
        let pick = Math.floor(Math.random() * items.length);
        if (items[pick].path === root.actualCurrent)
            pick = (pick + 1 + Math.floor(Math.random() * (items.length - 1))) % items.length;
        root.setWallpaper(items[pick].path);
        return items[pick].path;
    }

    function resolutionFor(path: string): var {
        if (!path)
            return null;
        if (resolutionMap && resolutionMap[path])
            return resolutionMap[path];
        const m = String(path).match(/[_-](\d{3,5})x(\d{3,5})(?:\.[A-Za-z0-9]+)?$/);
        if (m)
            return { "width": parseInt(m[1], 10), "height": parseInt(m[2], 10) };
        return null;
    }

    function probeResolutions(): void {
        if (_probingResolutions)
            return;
        const items = _playableWallpapers();
        const missing = [];
        for (let i = 0; i < items.length; i++) {
            const p = items[i].path;
            if (!resolutionFor(p))
                missing.push(p);
        }
        if (missing.length === 0)
            return;
        _probingResolutions = true;
        probeProc.targetPaths = missing;
        probeProc.running = true;
    }

    function reloadWallpaperPath(): void {
        resolveProc.running = true;
    }

    /** Raw pointer file content; avoids empty UI if the wallpaper query fails (env/PATH). */
    function applyPointerFromFileView(pointerReadout: string): void {
        let t = pointerReadout.trim();
        if (!t.length) {
            actualCurrent = "";
            return;
        }
        // Normalize file:// URIs written by some tools / drag-drop paths.
        if (t.startsWith("file://"))
            t = Paths.toLocalFile(t) || t.replace(/^file:\/\//, "");
        // Reject self-referential pointer corruption (pointer path written into itself).
        if (t === root.wallpaperPointerPath || t === Paths.wallpaperPointer)
            return;
        actualCurrent = t;
    }

    // User wallpapers remain writable and separate from the package; factory
    // art is read from its system-owned path; user-space Hornero wallpapers
    // live under ${Paths.data}/wallpapers (including remote downloads under
    // ${Paths.data}/wallpapers/discovered). Deduplicate by path so overlapping
    // roots present all wallpapers in one clean catalogue.
    list: root._dedupeCatalogueEntries(wallpapers.entries.concat(factoryWallpapers.entries).concat(dataWallpapers.entries).concat(discoveredWallpapers.entries))
    key: "relativePath"
    useFuzzy: Config.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    LogindManager {
        id: logindManager

        onLockRequested: root.setSessionLocked(true)
        onUnlockRequested: root.setSessionLocked(false)
        onAboutToSleep: {
            root.setSessionLocked(true);
            logindManager.releaseSleepInhibitor();
        }
        onResumed: root.setSessionLocked(false)
    }

    Timer {
        id: slideshowTimer

        interval: Math.max(60000, root.slideshowIntervalMs)
        repeat: true
        running: root.slideshowEnabled && !root.slideshowPaused
        onTriggered: root.advanceSlideshow()
    }

    Timer {
        id: favoritesSaveTimer

        interval: 250
        onTriggered: favoritesWriteProc.running = true
    }

    Timer {
        id: slideshowSaveTimer

        interval: 250
        onTriggered: slideshowWriteProc.running = true
    }

    Timer {
        id: monitorsSaveTimer

        interval: 250
        onTriggered: monitorsWriteProc.running = true
    }

    FileView {
        id: favoritesView

        // Optional state file: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.favoritesPath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (Array.isArray(parsed))
                    root.favorites = parsed.filter(p => typeof p === "string" && p.length > 0);
            } catch (e) {
                root.favorites = [];
            }
            root.favoritesLoaded = true;
        }
        onLoadFailed: {
            root.favoritesLoaded = true;
        }
    }

    FileView {
        id: slideshowView

        printErrors: false
        path: root.slideshowPath
        onLoaded: {
            root._applyDefaultSlideshowConfig();
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    if (typeof parsed.enabled === "boolean")
                        root.slideshowEnabled = parsed.enabled;
                    const parsedInt = Number(parsed.intervalMs);
                    if (root.slideshowIntervals.indexOf(parsedInt) >= 0)
                        root.slideshowIntervalMs = parsedInt;
                    if (root.slideshowOrders.indexOf(parsed.order) >= 0)
                        root.slideshowOrder = parsed.order;
                    if (root.slideshowScopes.indexOf(parsed.scope) >= 0)
                        root.slideshowScope = parsed.scope;
                    if (typeof parsed.pauseOnBattery === "boolean")
                        root.slideshowPauseOnBattery = parsed.pauseOnBattery;
                    if (typeof parsed.pauseOnFullscreen === "boolean")
                        root.slideshowPauseOnFullscreen = parsed.pauseOnFullscreen;
                    if (typeof parsed.pauseOnOccluded === "boolean")
                        root.slideshowPauseOnOccluded = parsed.pauseOnOccluded;
                    if (typeof parsed.videoPauseOnOccluded === "boolean")
                        root.videoPauseOnOccluded = parsed.videoPauseOnOccluded;
                }
            } catch (e) {
                root._applyDefaultSlideshowConfig();
            }
            root.slideshowLoaded = true;
        }
        onLoadFailed: {
            root._applyDefaultSlideshowConfig();
            root.slideshowLoaded = true;
        }
    }

    FileView {
        id: monitorsView

        printErrors: false
        path: root.monitorsPath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                const rawScreens = (parsed && typeof parsed === "object" && parsed.screens && typeof parsed.screens === "object")
                    ? parsed.screens
                    : parsed;
                const clean = ({});
                if (rawScreens && typeof rawScreens === "object" && !Array.isArray(rawScreens)) {
                    const keys = Object.keys(rawScreens);
                    for (let i = 0; i < keys.length; i++) {
                        const k = keys[i];
                        if (k === "schemaVersion")
                            continue;
                        const v = rawScreens[k];
                        if (typeof v === "string" && v.length > 0)
                            clean[k] = v;
                    }
                }
                const cfgMap = Config.background?.perScreenWallpapers;
                if (cfgMap && typeof cfgMap === "object" && !Array.isArray(cfgMap)) {
                    for (const k of Object.keys(cfgMap)) {
                        if (!clean[k] && typeof cfgMap[k] === "string" && cfgMap[k].length > 0)
                            clean[k] = cfgMap[k];
                    }
                }
                root.screenWallpapers = clean;
            } catch (e) {
                root.screenWallpapers = ({});
            }
            root.monitorsLoaded = true;
        }
        onLoadFailed: {
            const cfgMap = Config.background?.perScreenWallpapers;
            if (cfgMap && typeof cfgMap === "object" && !Array.isArray(cfgMap))
                root.screenWallpapers = Object.assign({}, cfgMap);
            root.monitorsLoaded = true;
        }
    }

    Process {
        id: favoritesWriteProc

        command: ["sh", "-c", 'mkdir -p "$(dirname "$HORNERO_FAVS_PATH")" && tmp="$HORNERO_FAVS_PATH.tmp.$$" && printf "%s" "$HORNERO_FAVS_JSON" > "$tmp" && mv -f "$tmp" "$HORNERO_FAVS_PATH"']
        environment: ({
            "HORNERO_FAVS_PATH": root.favoritesPath,
            "HORNERO_FAVS_JSON": JSON.stringify(root.favorites)
        })
    }

    Process {
        id: slideshowWriteProc

        command: ["sh", "-c", 'mkdir -p "$(dirname "$HORNERO_SLIDE_PATH")" && tmp="$HORNERO_SLIDE_PATH.tmp.$$" && printf "%s" "$HORNERO_SLIDE_JSON" > "$tmp" && mv -f "$tmp" "$HORNERO_SLIDE_PATH"']
        environment: ({
            "HORNERO_SLIDE_PATH": root.slideshowPath,
            "HORNERO_SLIDE_JSON": JSON.stringify({
                "schemaVersion": 1,
                "enabled": root.slideshowEnabled,
                "intervalMs": root.slideshowIntervalMs,
                "order": root.slideshowOrder,
                "scope": root.slideshowScope,
                "pauseOnBattery": root.slideshowPauseOnBattery,
                "pauseOnFullscreen": root.slideshowPauseOnFullscreen,
                "pauseOnOccluded": root.slideshowPauseOnOccluded,
                "videoPauseOnOccluded": root.videoPauseOnOccluded
            })
        })
    }

    Process {
        id: monitorsWriteProc

        command: ["sh", "-c", 'mkdir -p "$(dirname "$HORNERO_MON_PATH")" && tmp="$HORNERO_MON_PATH.tmp.$$" && printf "%s" "$HORNERO_MON_JSON" > "$tmp" && mv -f "$tmp" "$HORNERO_MON_PATH"']
        environment: ({
            "HORNERO_MON_PATH": root.monitorsPath,
            "HORNERO_MON_JSON": JSON.stringify({
                "schemaVersion": 1,
                "screens": root.screenWallpapers
            })
        })
    }

    Process {
        id: posterProc

        property string videoPath: ""
        property string posterPath: ""

        command: ["sh", "-c", 'if [ -s "$HORNERO_VID_DST" ]; then exit 0; fi; mkdir -p "$(dirname "$HORNERO_VID_DST")"; if command -v ffmpegthumbnailer >/dev/null 2>&1; then ffmpegthumbnailer -i "$HORNERO_VID_SRC" -o "$HORNERO_VID_DST" -s 640 -q 8; elif command -v ffmpeg >/dev/null 2>&1; then ffmpeg -y -loglevel error -ss 00:00:01 -i "$HORNERO_VID_SRC" -vframes 1 -vf "scale=640:-1" "$HORNERO_VID_DST"; else exit 127; fi']
        environment: ({
            "HORNERO_VID_SRC": posterProc.videoPath,
            "HORNERO_VID_DST": posterProc.posterPath
        })
        running: false
        onExited: (exitCode, exitStatus) => {
            const vp = posterProc.videoPath;
            const pp = posterProc.posterPath;
            if (vp) {
                if (exitCode === 0 && pp) {
                    const nextMap = Object.assign({}, root.videoPosterMap);
                    nextMap[vp] = pp;
                    root.videoPosterMap = nextMap;
                } else {
                    const nextFailed = Object.assign({}, root._failedVideoPosters);
                    nextFailed[vp] = true;
                    root._failedVideoPosters = nextFailed;
                }
            }
            root._generatingPoster = false;
            Qt.callLater(() => root._pumpVideoPosterQueue());
        }
    }

    Process {
        id: probeProc

        property var targetPaths: []

        command: ["file", "-L", "-F", "\t", "--"].concat(probeProc.targetPaths)
        running: false
        stdout: StdioCollector { id: probeOut }
        onExited: (exitCode, exitStatus) => {
            root._probingResolutions = false;
            if (exitCode !== 0)
                return;
            const parsed = ({});
            const lines = (probeOut.text || "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i];
                const tab = line.indexOf("\t");
                if (tab <= 0)
                    continue;
                const p = line.slice(0, tab).trim();
                const desc = line.slice(tab + 1);
                const m = desc.match(/(\d{3,5})\s*x\s*(\d{3,5})/);
                if (m)
                    parsed[p] = { "width": parseInt(m[1], 10), "height": parseInt(m[2], 10) };
            }
            if (Object.keys(parsed).length > 0)
                root.resolutionMap = Object.assign({}, root.resolutionMap, parsed);
        }
    }

    // Native current-wallpaper read; FileView pointer fallback below.
    Process {
        id: resolveProc

        command: ["horneroctl", "wallpaper", "current"]
        running: false
        stdout: StdioCollector { id: resolveOutput }
        onExited: (exitCode, exitStatus) => {
            // `wallpaper current` reports the unconfigured case with a
            // non-zero exit. Never treat its diagnostic text as an image
            // path; preserve the FileView pointer fallback when available.
            if (exitCode === 0) {
                const path = resolveOutput.text.trim();
                if (path.length > 0)
                    root.actualCurrent = path;
            }
        }
    }

    FileView {
        printErrors: false
        path: root.wallpaperPointerPath
        watchChanges: true
        onFileChanged: {
            root.applyPointerFromFileView(text());
            reloadWallpaperPath();
        }
        onLoaded: {
            root.applyPointerFromFileView(text());
            reloadWallpaperPath();
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.applyPointerFromFileView("");
                reloadWallpaperPath();
            }
        }
    }

    FileSystemModel {
        id: wallpapers

        recursive: true
        path: Paths.wallsdir
        filter: FileSystemModel.Files
    }

    FileSystemModel {
        id: factoryWallpapers

        recursive: true
        path: Paths.systemWallsdir
        filter: FileSystemModel.Files
    }

    FileSystemModel {
        id: dataWallpapers

        recursive: true
        path: root.dataWallsdir
        filter: FileSystemModel.Files
    }

    FileSystemModel {
        id: discoveredWallpapers

        recursive: true
        path: root.discoveredWallsdir
        filter: FileSystemModel.Files
    }

    Component.onCompleted: {
        _applyDefaultSlideshowConfig();
        Qt.callLater(() => reloadWallpaperPath());
    }
}
