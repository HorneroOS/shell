pragma Singleton

import "clipboard.js" as Model
import qs.utils
import Quickshell
import Quickshell.Io
import QtQuick

// Wayland-native clipboard history, rich classification, image capture/restore,
// pinning, privacy pause, disk persistence, and safe wl-copy writer
// (HorneroOS/shell#737). Subprocesses live exclusively in this service
// (ADR-002); UI modules never spawn clipboard processes directly.
// Password-manager MIMEs (e.g. x-kde-passwordManagerHint) and the initial
// startup burst are skipped, and sensitive entries are never persisted.
Singleton {
    id: root

    property var entries: []
    property int nextId: 1
    property real startedAtMs: 0
    property bool active: false
    property bool paused: false
    property var pendingMimeTypes: []

    property bool _historyLoaded: false
    property bool _persistDirty: false
    property real _ignoreSelfImageUntil: 0
    property var _pendingDeleteImages: []

    readonly property bool hasWaylandDisplay: (Quickshell.env("WAYLAND_DISPLAY") ?? "") !== ""
        || (Quickshell.env("NIRI_SOCKET") ?? "") !== ""
        || (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "") !== ""

    readonly property string stateDir: Paths.state + "/clipboard"
    readonly property string historyFilePath: stateDir + "/history.json"
    readonly property string imagesDirPath: stateDir + "/images"
    readonly property int maxEntries: Model.MAX_ENTRIES
    readonly property int pinnedCount: {
        let count = 0;
        for (let i = 0; i < root.entries.length; i++) {
            if (root.entries[i]?.pinned === true)
                count += 1;
        }
        return count;
    }

    function query(text: string): var {
        return Model.filterEntries(root.entries, text, "all");
    }

    function queryFiltered(text: string, filterKind: string): var {
        return Model.filterEntries(root.entries, text, filterKind || "all");
    }

    function formatMeta(entry: var): string {
        if (!entry)
            return "";
        const kind = entry.kind || "text";
        if (kind === "image") {
            const label = entry.preview || Model.imagePreviewLabel(entry.mime);
            const sizeStr = Model.formatBytes(entry.bytes);
            return sizeStr.length > 0 ? `${label} · ${sizeStr}` : label;
        }
        if (kind === "color")
            return entry.colorHex || entry.preview || "";
        if (kind === "url")
            return entry.domain || entry.preview || "";
        const chars = Number(entry.chars) || 0;
        const lines = Number(entry.lines) || 1;
        if (lines > 1)
            return qsTr("%1 lines · %2 chars").arg(lines).arg(chars);
        return qsTr("%1 chars").arg(chars);
    }

    function formatRelativeTime(timestampMs: real): string {
        return Model.formatRelativeTime(timestampMs, Date.now());
    }

    function qtColorFor(colorHex: string): color {
        return Model.colorHexToQt(colorHex);
    }

    function isSafeHttpUrl(text: string): bool {
        return Model.isSafeHttpUrl(text);
    }

    function isSafeImagePath(imagePath: string): bool {
        return Model.isSafeImagePath(imagePath, root.imagesDirPath);
    }

    function _queueImageCleanup(paths: var): void {
        if (!root.hasWaylandDisplay || !Array.isArray(paths) || paths.length === 0)
            return;
        const prefix = root.imagesDirPath + "/";
        const queued = root._pendingDeleteImages.slice();
        for (let i = 0; i < paths.length; i++) {
            const p = String(paths[i] || "");
            if (p.startsWith(prefix) && p.indexOf("..") === -1 && !queued.includes(p))
                queued.push(p);
        }
        if (queued.length === 0)
            return;
        root._pendingDeleteImages = queued;
        if (!cleanupImagesProc.running)
            cleanupImagesProc.begin();
    }

    function _applyEntries(nextEntries: var): void {
        const removed = Model.removedImagePaths(root.entries, nextEntries);
        root.entries = nextEntries;
        if (removed.length > 0)
            root._queueImageCleanup(removed);
        if (root.hasWaylandDisplay) {
            root._persistDirty = true;
            if (root._historyLoaded)
                saveTimer.restart();
        }
    }

    function persistNow(): void {
        if (!root.hasWaylandDisplay || !root._persistDirty)
            return;
        if (persistProc.running)
            return;
        const payload = Model.serializeHistory(root.entries);
        root._persistDirty = false;
        persistProc.begin(payload);
    }

    function recordEntry(text: string, mime: string, mimeTypes: var): bool {
        if (mimeTypes !== undefined && Model.shouldSkipMimeTypes(mimeTypes))
            return false;
        const entry = Model.normalizeEntry(text, mime, Date.now(), root.nextId);
        if (!entry)
            return false;
        root.nextId += 1;
        root._applyEntries(Model.upsertEntry(root.entries, entry, Model.MAX_ENTRIES));
        return true;
    }

    function recordImageEntry(imagePath: string, mime: string, byteSize: int, mimeTypes: var): bool {
        if (mimeTypes !== undefined && (Model.hasSensitiveMime(mimeTypes) || Model.primaryImageMime(mimeTypes) === ""))
            return false;
        if (!root.isSafeImagePath(imagePath))
            return false;
        const entry = Model.normalizeImageEntry(imagePath, mime, Date.now(), root.nextId, byteSize, root.imagesDirPath);
        if (!entry)
            return false;
        root.nextId += 1;
        root._applyEntries(Model.upsertEntry(root.entries, entry, Model.MAX_ENTRIES));
        return true;
    }

    function togglePin(id: int): void {
        root._applyEntries(Model.togglePin(root.entries, id));
    }

    function removeEntry(id: int): void {
        root._applyEntries(root.entries.filter(e => e && e.id !== id));
    }

    function clearUnpinned(): void {
        root._applyEntries(Model.clearUnpinned(root.entries));
    }

    function clear(): void {
        root._applyEntries([]);
    }

    function togglePaused(): void {
        root.paused = !root.paused;
    }

    function setPaused(value: bool): void {
        root.paused = Boolean(value);
    }

    // Write clipboard text via wl-copy stdin so payloads such as "--clear"
    // can never be interpreted as CLI flags.
    function copyText(text: string): void {
        if (typeof text !== "string" || text.length === 0)
            return;
        copyProc.pending = text;
        if (!copyProc.running)
            copyProc.begin();
    }

    function copyImage(imagePath: string, mime: string): void {
        const path = String(imagePath || "").trim();
        if (!path.startsWith(root.imagesDirPath + "/") || path.indexOf("..") !== -1 || !root.isSafeImagePath(path))
            return;
        const cleanMime = Model.isImageMime(mime) ? Model.stripMimeParams(mime) : "image/png";
        root._ignoreSelfImageUntil = Date.now() + 1200;
        copyImageProc.pendingMime = cleanMime;
        copyImageProc.pendingPath = path;
        if (!copyImageProc.running)
            copyImageProc.begin();
    }

    function copyEntry(entry: var): void {
        if (!entry)
            return;
        if (entry.kind === "image" && (entry.imagePath ?? "") !== "") {
            root.copyImage(entry.imagePath, entry.mime || "image/png");
            return;
        }
        const text = entry.text ?? "";
        if (text.length > 0)
            root.copyText(text);
    }

    function handleWatchEvent(): void {
        if (root.paused)
            return;
        if (Model.isInitialBurst(Date.now(), root.startedAtMs))
            return;
        if (!typesProc.running && !readProc.running && !imageReadProc.running) {
            typesProc.out = "";
            typesProc.running = true;
        }
    }

    Component.onCompleted: {
        root.startedAtMs = Date.now();
        if (root.hasWaylandDisplay) {
            watchProc.running = true;
            root.active = true;
        }
    }

    FileView {
        id: historyFile

        path: root.hasWaylandDisplay ? root.historyFilePath : ""
        watchChanges: false
        onLoaded: {
            if (root._historyLoaded)
                return;
            root._historyLoaded = true;
            const loaded = Model.deserializeHistory(text(), Model.MAX_ENTRIES, root.imagesDirPath);
            if (loaded.length === 0) {
                if (root._persistDirty)
                    saveTimer.restart();
                return;
            }
            if (root.entries.length === 0) {
                root.entries = loaded;
                root.nextId = Model.nextIdForEntries(loaded);
            } else {
                let merged = loaded;
                for (let i = root.entries.length - 1; i >= 0; i--)
                    merged = Model.upsertEntry(merged, root.entries[i], Model.MAX_ENTRIES);
                root.entries = merged;
                root.nextId = Math.max(root.nextId, Model.nextIdForEntries(merged));
                root._persistDirty = true;
                saveTimer.restart();
            }
        }
        onLoadFailed: {
            root._historyLoaded = true;
            if (root._persistDirty)
                saveTimer.restart();
        }
    }

    Timer {
        id: saveTimer

        interval: 400
        repeat: false
        onTriggered: root.persistNow()
    }

    Process {
        id: persistProc

        property string sending: ""

        function begin(jsonText: string): void {
            persistProc.sending = jsonText;
            persistProc.command = [
                "sh", "-c",
                'mkdir -p "$1" && tmp="$(mktemp "$1/.history.XXXXXX")" && cat > "$tmp" && mv -f "$tmp" "$2"',
                "--",
                root.stateDir,
                root.historyFilePath
            ];
            persistProc.stdinEnabled = true;
            persistProc.running = true;
        }

        running: false
        stdinEnabled: true
        onStarted: {
            persistProc.write(persistProc.sending);
            persistProc.sending = "";
            persistProc.stdinEnabled = false;
        }
        onRunningChanged: {
            if (!persistProc.running && root._persistDirty)
                saveTimer.restart();
        }
    }

    Process {
        id: cleanupImagesProc

        function begin(): void {
            const batch = root._pendingDeleteImages.slice();
            root._pendingDeleteImages = [];
            if (batch.length === 0)
                return;
            cleanupImagesProc.command = ["rm", "-f", ...batch];
            cleanupImagesProc.running = true;
        }

        running: false
        onRunningChanged: {
            if (!cleanupImagesProc.running && root._pendingDeleteImages.length > 0)
                cleanupImagesProc.begin();
        }
    }

    Process {
        id: watchProc

        running: false
        command: ["wl-paste", "--watch", "echo", "changed"]
        stdout: SplitParser {
            onRead: data => {
                if (data.trim() !== "")
                    root.handleWatchEvent();
            }
        }
        onExited: root.active = false
    }

    Process {
        id: typesProc

        property string out: ""

        running: false
        command: ["wl-paste", "--list-types"]
        stdout: StdioCollector {
            onStreamFinished: typesProc.out = text
        }
        onExited: exitCode => {
            if (exitCode !== 0 || root.paused)
                return;
            const list = Model.normalizeMimeList(typesProc.out);
            if (Model.hasSensitiveMime(list))
                return;
            if (Model.shouldCaptureImage(list)) {
                if (Date.now() < root._ignoreSelfImageUntil)
                    return;
                const imgMime = Model.primaryImageMime(list);
                const ts = Date.now();
                const ext = Model.imageExtensionForMime(imgMime);
                imageReadProc.targetMime = imgMime;
                imageReadProc.targetPath = `${root.imagesDirPath}/img-${ts}-${root.nextId}.${ext}`;
                imageReadProc.targetMimeTypes = list;
                imageReadProc.out = "";
                imageReadProc.begin();
                return;
            }
            if (Model.shouldSkipMimeTypes(list) || Model.primaryTextMime(list) === "")
                return;
            root.pendingMimeTypes = list;
            readProc.out = "";
            readProc.running = true;
        }
    }

    Process {
        id: readProc

        property string out: ""

        running: false
        command: ["wl-paste", "--no-newline"]
        stdout: StdioCollector {
            onStreamFinished: readProc.out = text
        }
        onExited: exitCode => {
            if (exitCode !== 0 || root.paused)
                return;
            const mime = Model.primaryTextMime(root.pendingMimeTypes);
            root.recordEntry(readProc.out, mime, root.pendingMimeTypes);
            root.pendingMimeTypes = [];
        }
    }

    Process {
        id: imageReadProc

        property string targetMime: "image/png"
        property string targetPath: ""
        property var targetMimeTypes: []
        property string out: ""

        function begin(): void {
            imageReadProc.command = [
                "sh", "-c",
                'mkdir -p "$1" && tmp="$(mktemp "$1/.img.XXXXXX")" && trap \'rm -f "$tmp"\' EXIT && wl-paste --type "$2" | head -c 8388609 > "$tmp" && sz=$(wc -c < "$tmp") && [ "$sz" -gt 0 ] && [ "$sz" -le 8388608 ] && mv -f "$tmp" "$3" && trap - EXIT && printf "%s" "$sz"',
                "--",
                root.imagesDirPath,
                imageReadProc.targetMime,
                imageReadProc.targetPath
            ];
            imageReadProc.running = true;
        }

        running: false
        stdout: StdioCollector {
            onStreamFinished: imageReadProc.out = text
        }
        onExited: exitCode => {
            if (exitCode !== 0 || root.paused) {
                imageReadProc.targetMimeTypes = [];
                return;
            }
            const byteSize = parseInt(imageReadProc.out.trim(), 10) || 0;
            if (byteSize > 0 && byteSize <= Model.MAX_IMAGE_BYTES)
                root.recordImageEntry(imageReadProc.targetPath, imageReadProc.targetMime, byteSize, imageReadProc.targetMimeTypes);
            imageReadProc.targetMimeTypes = [];
        }
    }

    Process {
        id: copyProc

        property string pending: ""
        property string sending: ""

        function begin(): void {
            copyProc.sending = copyProc.pending;
            copyProc.pending = "";
            copyProc.stdinEnabled = true;
            copyProc.running = true;
        }

        running: false
        command: ["wl-copy"]
        stdinEnabled: true
        onStarted: {
            copyProc.write(copyProc.sending);
            copyProc.sending = "";
            copyProc.stdinEnabled = false;
        }
        onRunningChanged: {
            if (!copyProc.running && copyProc.pending !== "")
                copyProc.begin();
        }
    }

    Process {
        id: copyImageProc

        property string pendingMime: "image/png"
        property string pendingPath: ""
        property string sendingMime: "image/png"
        property string sendingPath: ""

        function begin(): void {
            copyImageProc.sendingMime = copyImageProc.pendingMime;
            copyImageProc.sendingPath = copyImageProc.pendingPath;
            copyImageProc.pendingPath = "";
            copyImageProc.command = [
                "sh", "-c",
                '[ -r "$2" ] && exec wl-copy --type "$1" < "$2"',
                "--",
                copyImageProc.sendingMime,
                copyImageProc.sendingPath
            ];
            copyImageProc.running = true;
        }

        running: false
        onRunningChanged: {
            if (!copyImageProc.running && copyImageProc.pendingPath !== "")
                copyImageProc.begin();
        }
    }
}
