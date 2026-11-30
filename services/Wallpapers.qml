pragma Singleton

import qs.config
import qs.services
import qs.utils
import Hornero.Models
import Quickshell
import Quickshell.Io
import QtQuick

Searcher {
    id: root

    readonly property string wallpaperPointerPath: Paths.wallpaperPointer
    readonly property string favoritesPath: `${Paths.state}/wallpaper/favorites.json`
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

    // Persisted favorite wallpaper paths + slideshow rotation state.
    property var favorites: []
    property bool favoritesLoaded: false
    property bool slideshowEnabled: false
    property int slideshowIntervalMs: 300000

    // Cached pixel dimensions for local wallpapers: path -> { width, height }.
    property var resolutionMap: ({})
    property bool _probingResolutions: false

    signal galleryRequested()

    function openGallery(): void {
        root.galleryRequested();
    }

    function setTransitionOrigin(nx: real, ny: real): void {
        const clampedX = Math.max(0.0, Math.min(1.0, Number(nx)));
        const clampedY = Math.max(0.0, Math.min(1.0, Number(ny)));
        transitionOriginX = isFinite(clampedX) ? clampedX : 0.5;
        transitionOriginY = isFinite(clampedY) ? clampedY : 0.5;
        transitionOriginSetAt = Date.now();
    }

    function wallpaperFor(screenName: string): string {
        if (showPreview && (!previewScreen || previewScreen === screenName))
            return previewPath;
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

    function setWallpaperForScreen(path: string, screenName: string): void {
        if (!path)
            return;
        if (!screenName) {
            screenWallpapers = ({});
            setWallpaper(path);
            return;
        }
        const nextMap = Object.assign({}, screenWallpapers);
        nextMap[screenName] = path;
        screenWallpapers = nextMap;
        if (Quickshell.screens.length <= 1)
            setWallpaper(path);
    }

    function clearScreenWallpaper(screenName: string): void {
        if (!screenName || !screenWallpapers || !screenWallpapers[screenName])
            return;
        const nextMap = Object.assign({}, screenWallpapers);
        delete nextMap[screenName];
        screenWallpapers = nextMap;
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

    function toggleSlideshow(): bool {
        slideshowEnabled = !slideshowEnabled;
        return slideshowEnabled;
    }

    function _playableWallpapers(): var {
        const out = [];
        const entries = root.list || [];
        for (let i = 0; i < entries.length; i++) {
            const e = entries[i];
            if (!e || e.isDir || !e.path)
                continue;
            const name = String(e.name || e.path).toLowerCase();
            if (Images.isValidImageByName(name) || Images.isAnimatedImage(name))
                out.push(e);
        }
        return out;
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
    // art is read from its system-owned path. Present both in one catalogue.
    list: wallpapers.entries.concat(factoryWallpapers.entries)
    key: "relativePath"
    useFuzzy: Config.launcher.useFuzzy.wallpapers
    extraOpts: useFuzzy ? ({}) : ({
            forward: false
        })

    Timer {
        id: slideshowTimer

        interval: Math.max(1000, root.slideshowIntervalMs)
        repeat: true
        running: root.slideshowEnabled && !Compositor.hasFullscreenOnFocusedOutput()
        onTriggered: root.nextWallpaper()
    }

    Timer {
        id: favoritesSaveTimer

        interval: 250
        onTriggered: favoritesWriteProc.running = true
    }

    FileView {
        id: favoritesView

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

    Process {
        id: favoritesWriteProc

        command: ["sh", "-c", 'mkdir -p "$(dirname "$HORNERO_FAVS_PATH")" && tmp="$HORNERO_FAVS_PATH.tmp.$$" && printf "%s" "$HORNERO_FAVS_JSON" > "$tmp" && mv -f "$tmp" "$HORNERO_FAVS_PATH"']
        environment: ({
            "HORNERO_FAVS_PATH": root.favoritesPath,
            "HORNERO_FAVS_JSON": JSON.stringify(root.favorites)
        })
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

    Component.onCompleted: Qt.callLater(() => reloadWallpaperPath())
}
