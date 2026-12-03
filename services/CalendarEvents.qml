pragma Singleton

import "calendarevents.js" as Model
import qs.utils
import Hornero
import Quickshell
import Quickshell.Io
import QtQuick

// Shared local-first Calendar Events service.
//
// Reads RFC 5545 (.ics) VEVENTs from:
//   1. Local user events file (`~/.local/share/hornero/calendar/local.ics`)
//   2. Local calendar / vdirsyncer CalDAV synced directories
//      (`~/.local/share/hornero/calendar/calendars/` and configurable extraPaths)
//   3. Explicitly opt-in read-only `.ics` subscription URLs with offline cache
//      under `$XDG_CACHE_HOME/hornero/calendar/subscriptions/`.
//
// Never fabricates events: empty sources yield empty arrays.
Singleton {
    id: root

    readonly property string localIcsPath: `${Paths.data}/calendar/local.ics`
    readonly property string calendarsDir: `${Paths.data}/calendar/calendars`
    readonly property string subscriptionsCacheDir: `${Paths.cache}/calendar/subscriptions`
    readonly property string configPath: `${Paths.state}/calendar/config.json`

    // Configurable sources and opt-in subscription gate.
    property var extraPaths: []
    property bool subscriptionsEnabled: false
    property var subscriptions: []
    property bool remindersEnabled: true

    // Public read state.
    property var calendars: []
    property var events: []
    readonly property bool hasEvents: events.length > 0
    property string syncStatus: "idle" // idle | syncing | offline | error
    property string lastError: ""
    property double lastSyncMs: 0

    // Internal source buckets keyed by source id: { calendar, events, status, error }.
    property var _localEvents: []
    property var _localCalendar: null
    property var _dirCalendars: []
    property var _dirEvents: []
    property var _subBuckets: ({})
    property string _localRaw: ""
    property bool _configLoaded: false
    property int _pendingSubs: 0
    property int _subGen: 0
    property var _notifiedReminders: ({})

    function eventsForDate(date: var): var {
        return Model.eventsForDate(root.events, date);
    }

    function upcomingEvents(limit: var, atMs: var): var {
        const n = typeof limit === "number" && limit > 0 ? limit : 10;
        const at = typeof atMs === "number" ? atMs : Date.now();
        return Model.upcomingEvents(root.events, at, n);
    }

    function nextEvent(atMs: var): var {
        const list = upcomingEvents(1, atMs);
        return list.length > 0 ? list[0] : null;
    }

    function redactedTitle(event: var, locked: bool): string {
        if (locked)
            return qsTr("Private event");
        return (event && event.title) ? String(event.title) : qsTr("Untitled event");
    }

    function refresh(): void {
        root.syncStatus = "syncing";
        root.lastError = "";
        localFile.reload();
        root._scanDirectories();
        if (root.subscriptionsEnabled)
            root._refreshSubscriptions();
        else
            root._loadCachedSubscriptionsOnly();
    }

    function isLocalEvent(event: var): bool {
        return Model.isLocalEvent(event);
    }

    function _applyLocalIcs(nextText: string): bool {
        if (!nextText)
            return false;
        root._localRaw = nextText;
        localWriteProc.payload = nextText;
        if (!localWriteProc.running)
            localWriteProc.running = true;
        else
            localWriteProc.pending = true;
        const parsed = Model.parseIcs(nextText, {
            id: "local",
            name: qsTr("Personal"),
            color: Model.DEFAULT_COLORS[0]
        });
        root._localCalendar = parsed.calendar;
        root._localEvents = parsed.events;
        root._rebuildMerged();
        return true;
    }

    function addLocalEvent(spec: var): bool {
        return root._applyLocalIcs(Model.appendLocalEvent(root._localRaw, spec));
    }

    function updateLocalEvent(uid: string, spec: var): bool {
        const cleanUid = String(uid || "").trim();
        if (!cleanUid || !root._localEvents.some(e => e && e.uid === cleanUid))
            return false;
        return root._applyLocalIcs(Model.updateLocalEvent(root._localRaw, cleanUid, spec));
    }

    function editLocalEvent(uid: string, spec: var): bool {
        return root.updateLocalEvent(uid, spec);
    }

    function deleteLocalEvent(uid: string): bool {
        const cleanUid = String(uid || "").trim();
        if (!cleanUid || !root._localEvents.some(e => e && e.uid === cleanUid))
            return false;
        return root._applyLocalIcs(Model.deleteLocalEvent(root._localRaw, cleanUid));
    }

    function removeLocalEvent(uid: string): bool {
        return root.deleteLocalEvent(uid);
    }

    function setSubscriptionsEnabled(enabled: bool): void {
        root.subscriptionsEnabled = !!enabled;
        root._persistConfig();
        root.refresh();
    }

    function addCalendarPath(path: string): void {
        const clean = Paths.absolutePath((path || "").trim());
        if (!clean)
            return;
        if (root.extraPaths.indexOf(clean) >= 0)
            return;
        root.extraPaths = root.extraPaths.concat([clean]);
        root._persistConfig();
        root._scanDirectories();
    }

    function removeCalendarPath(path: string): void {
        const clean = Paths.absolutePath((path || "").trim());
        root.extraPaths = root.extraPaths.filter(p => p !== clean);
        root._persistConfig();
        root._scanDirectories();
    }

    function addSubscription(name: string, url: string, color: string): string {
        const cleanUrl = (url || "").trim();
        if (!/^https?:\/\//i.test(cleanUrl))
            return "";
        const id = "sub-" + Date.now() + "-" + Math.floor(Math.random() * 10000);
        const entry = {
            id: id,
            name: (name || "").trim() || qsTr("Subscription"),
            url: cleanUrl,
            color: (color || "").trim() || Model.DEFAULT_COLORS[(root.subscriptions.length + 2) % Model.DEFAULT_COLORS.length],
            enabled: true
        };
        root.subscriptions = root.subscriptions.concat([entry]);
        root._persistConfig();
        if (root.subscriptionsEnabled)
            root._refreshSubscriptions();
        return id;
    }

    function removeSubscription(id: string): void {
        root.subscriptions = root.subscriptions.filter(s => s.id !== id);
        const nextBuckets = Object.assign({}, root._subBuckets);
        delete nextBuckets[id];
        root._subBuckets = nextBuckets;
        root._persistConfig();
        root._rebuildMerged();
    }

    function _rebuildMerged(): void {
        const cals = [];
        const evs = [];

        if (root._localCalendar) {
            cals.push(root._localCalendar);
            for (let i = 0; i < root._localEvents.length; i++)
                evs.push(root._localEvents[i]);
        }
        for (let i = 0; i < root._dirCalendars.length; i++)
            cals.push(root._dirCalendars[i]);
        for (let i = 0; i < root._dirEvents.length; i++)
            evs.push(root._dirEvents[i]);

        const subKeys = Object.keys(root._subBuckets);
        for (let i = 0; i < subKeys.length; i++) {
            const b = root._subBuckets[subKeys[i]];
            if (!b)
                continue;
            if (b.calendar)
                cals.push(b.calendar);
            if (Array.isArray(b.events)) {
                for (let j = 0; j < b.events.length; j++)
                    evs.push(b.events[j]);
            }
        }

        evs.sort(Model.compareEvents);
        root.calendars = cals;
        root.events = evs;

        if (root._pendingSubs === 0) {
            let status = "idle";
            let err = "";
            for (let i = 0; i < subKeys.length; i++) {
                const b = root._subBuckets[subKeys[i]];
                if (b && b.status === "error") {
                    status = "error";
                    err = b.error || err;
                } else if (b && b.status === "offline" && status !== "error") {
                    status = "offline";
                    err = b.error || err;
                }
            }
            root.syncStatus = status;
            root.lastError = err;
            root.lastSyncMs = Date.now();
        }
    }

    function _scanDirectories(): void {
        if (dirScanProc.running)
            return;
        const dirs = [root.calendarsDir];
        for (let i = 0; i < root.extraPaths.length; i++) {
            const p = String(root.extraPaths[i] || "").trim();
            if (p)
                dirs.push(p);
        }
        dirScanProc.out = "";
        dirScanProc.command = [
            "sh", "-c",
            'sep="$(printf \\036)"; fsep="$(printf \\037)"; for target in "$@"; do '
            + 'if [ -f "$target" ]; then printf "%s%s%s%s" "$sep" "$target" "$fsep" ""; cat "$target" 2>/dev/null || true; '
            + 'elif [ -d "$target" ]; then find "$target" -maxdepth 4 -type f -name "*.ics" 2>/dev/null | sort | while IFS= read -r f; do '
            + 'printf "%s%s%s" "$sep" "$f" "$fsep"; cat "$f" 2>/dev/null || true; done; fi; done',
            "--", ...dirs
        ];
        dirScanProc.running = true;
    }

    function _validSubId(id: var): bool {
        return typeof id === "string" && /^[A-Za-z0-9_-]+$/.test(id);
    }

    function _refreshSubscriptions(): void {
        root._subGen++;
        const gen = root._subGen;
        const enabledSubs = root.subscriptions.filter(s => s && s.enabled !== false && s.url && root._validSubId(s.id));
        if (enabledSubs.length === 0) {
            root._pendingSubs = 0;
            root._rebuildMerged();
            return;
        }
        root._pendingSubs = enabledSubs.length;
        root.syncStatus = "syncing";

        for (let i = 0; i < enabledSubs.length; i++) {
            const sub = enabledSubs[i];
            if (!root._validSubId(sub.id))
                continue;
            const cachePath = `${root.subscriptionsCacheDir}/${sub.id}.ics`;
            Requests.get(sub.url, text => {
                if (gen !== root._subGen || !root.subscriptionsEnabled)
                    return;
                const parsed = Model.parseIcs(text, {
                    id: sub.id,
                    name: sub.name,
                    color: sub.color,
                    customName: !!sub.name,
                    customColor: !!sub.color
                });
                if (parsed.valid) {
                    root._writeSubCache(cachePath, text);
                    const next = Object.assign({}, root._subBuckets);
                    next[sub.id] = {
                        calendar: parsed.calendar,
                        events: parsed.events,
                        status: "idle",
                        error: ""
                    };
                    root._subBuckets = next;
                } else {
                    root._fallbackToCachedSub(sub, cachePath, qsTr("Invalid calendar feed"));
                }
                root._pendingSubs = Math.max(0, root._pendingSubs - 1);
                root._rebuildMerged();
            }, err => {
                if (gen !== root._subGen || !root.subscriptionsEnabled)
                    return;
                root._fallbackToCachedSub(sub, cachePath, err ? String(err) : qsTr("Offline"));
                root._pendingSubs = Math.max(0, root._pendingSubs - 1);
                root._rebuildMerged();
            }, "HorneroOS Shell Calendar");
        }
    }

    function _loadCachedSubscriptionsOnly(): void {
        root._subGen++;
        root._pendingSubs = 0;
        const enabledSubs = root.subscriptions.filter(s => s && s.enabled !== false && root._validSubId(s.id));
        if (enabledSubs.length === 0) {
            root._subBuckets = ({});
            root._rebuildMerged();
            return;
        }
        if (subCacheReadProc.running)
            return;
        const pairs = [];
        for (let i = 0; i < enabledSubs.length; i++) {
            const id = enabledSubs[i].id;
            if (!root._validSubId(id))
                continue;
            pairs.push(`${id}|${root.subscriptionsCacheDir}/${id}.ics`);
        }
        if (pairs.length === 0) {
            root._subBuckets = ({});
            root._rebuildMerged();
            return;
        }
        subCacheReadProc.out = "";
        subCacheReadProc.command = [
            "sh", "-c",
            'sep="$(printf \\036)"; fsep="$(printf \\037)"; for entry in "$@"; do id="${entry%%|*}"; p="${entry#*|}"; '
            + 'if [ -f "$p" ]; then printf "%s%s%s" "$sep" "$id" "$fsep"; cat "$p" 2>/dev/null || true; fi; done',
            "--", ...pairs
        ];
        subCacheReadProc.running = true;
    }

    function _fallbackToCachedSub(sub: var, cachePath: string, errMsg: string): void {
        // Read cache synchronously via single-shot subCacheReadProc if available or mark offline.
        const next = Object.assign({}, root._subBuckets);
        const existing = next[sub.id];
        if (existing && Array.isArray(existing.events)) {
            next[sub.id] = {
                calendar: existing.calendar,
                events: existing.events,
                status: "offline",
                error: errMsg
            };
        } else {
            next[sub.id] = {
                calendar: { id: sub.id, name: sub.name, color: sub.color, eventCount: 0 },
                events: [],
                status: "offline",
                error: errMsg
            };
        }
        root._subBuckets = next;
        root._readSingleSubCache(sub, cachePath, errMsg);
    }

    function _readSingleSubCache(sub: var, cachePath: string, errMsg: string): void {
        const proc = subSingleCacheComponent.createObject(root, {
            subEntry: sub,
            cacheFile: cachePath,
            errMsg: errMsg
        });
        if (proc)
            proc.running = true;
    }

    function _writeSubCache(cachePath: string, content: string): void {
        const proc = subCacheWriteComponent.createObject(root, {
            targetPath: cachePath,
            payload: content
        });
        if (proc)
            proc.running = true;
    }

    function _persistConfig(): void {
        const obj = {
            extraPaths: root.extraPaths,
            subscriptionsEnabled: root.subscriptionsEnabled,
            subscriptions: root.subscriptions,
            remindersEnabled: root.remindersEnabled
        };
        configWriteProc.payload = JSON.stringify(obj, null, 2);
        if (!configWriteProc.running)
            configWriteProc.running = true;
        else
            configWriteProc.pending = true;
    }

    function _checkDueReminders(): void {
        if (!root.remindersEnabled || root.events.length === 0)
            return;
        const due = Model.dueReminders(root.events, Date.now(), 60000);
        for (let i = 0; i < due.length; i++) {
            const ev = due[i];
            if (root._notifiedReminders[ev.id])
                continue;
            root._notifiedReminders[ev.id] = true;
            Toaster.toast(qsTr("Upcoming event"), ev.title, "calendar");
        }
    }

    Component.onCompleted: {
        configFile.reload();
        root.refresh();
    }

    // Reminder evaluation runs at most once per minute and stays off when
    // reminders are disabled or there are no loaded events (0% idle cost).
    Timer {
        id: reminderTimer

        interval: 60000
        repeat: true
        running: root.remindersEnabled && root.events.length > 0
        onTriggered: root._checkDueReminders()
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
                if (Array.isArray(cfg.extraPaths))
                    root.extraPaths = cfg.extraPaths.map(String);
                if (typeof cfg.subscriptionsEnabled === "boolean")
                    root.subscriptionsEnabled = cfg.subscriptionsEnabled;
                if (Array.isArray(cfg.subscriptions))
                    root.subscriptions = cfg.subscriptions.filter(s => s && typeof s === "object" && root._validSubId(s.id));
                if (typeof cfg.remindersEnabled === "boolean")
                    root.remindersEnabled = cfg.remindersEnabled;
                root._configLoaded = true;
                if (root.subscriptionsEnabled)
                    root._refreshSubscriptions();
                else
                    root._loadCachedSubscriptionsOnly();
            } catch (e) {
                root._configLoaded = true;
            }
        }
        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn(`[calendar] could not read ${root.configPath}: ${FileViewError.toString(err)}`);
            root._configLoaded = true;
        }
    }

    FileView {
        id: localFile

        // Optional local .ics: missing is normal, onLoadFailed handles it.
        printErrors: false
        path: root.localIcsPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const raw = text();
            root._localRaw = raw;
            const parsed = Model.parseIcs(raw, {
                id: "local",
                name: qsTr("Personal"),
                color: Model.DEFAULT_COLORS[0]
            });
            root._localCalendar = parsed.calendar;
            root._localEvents = parsed.events;
            root._rebuildMerged();
        }
        onLoadFailed: err => {
            root._localRaw = "";
            root._localCalendar = null;
            root._localEvents = [];
            root._rebuildMerged();
            if (err !== FileViewError.FileNotFound) {
                console.warn(`[calendar] could not read ${root.localIcsPath}: ${FileViewError.toString(err)}`);
                root.lastError = qsTr("Could not read local calendar");
            }
        }
    }

    Process {
        id: dirScanProc

        property string out: ""

        stdout: StdioCollector {
            onStreamFinished: dirScanProc.out = text
        }
        onExited: (exitCode, exitStatus) => {
            const calsById = ({});
            const evs = [];
            const records = dirScanProc.out.split("\u001E");
            let colorIdx = 1;

            for (let i = 0; i < records.length; i++) {
                const rec = records[i];
                if (!rec)
                    continue;
                const sepIdx = rec.indexOf("\u001F");
                if (sepIdx <= 0)
                    continue;
                const filePath = rec.slice(0, sepIdx);
                const content = rec.slice(sepIdx + 1);
                // Group vdirsyncer directories by parent folder name.
                const parts = filePath.split("/");
                const dirName = parts.length >= 2 ? parts[parts.length - 2] : "calendar";
                const calId = "dir:" + dirName;
                if (!calsById[calId]) {
                    calsById[calId] = {
                        id: calId,
                        name: dirName === "calendars" ? qsTr("Local calendars") : dirName,
                        color: Model.DEFAULT_COLORS[colorIdx % Model.DEFAULT_COLORS.length],
                        eventCount: 0
                    };
                    colorIdx++;
                }
                const parsed = Model.parseIcs(content, calsById[calId]);
                if (parsed.valid) {
                    calsById[calId].name = parsed.calendar.name;
                    calsById[calId].color = parsed.calendar.color;
                    calsById[calId].eventCount += parsed.events.length;
                    for (let j = 0; j < parsed.events.length; j++)
                        evs.push(parsed.events[j]);
                }
            }

            const dirCals = [];
            const keys = Object.keys(calsById);
            for (let k = 0; k < keys.length; k++)
                dirCals.push(calsById[keys[k]]);

            root._dirCalendars = dirCals;
            root._dirEvents = evs;
            root._rebuildMerged();
        }
    }

    Process {
        id: subCacheReadProc

        property string out: ""

        stdout: StdioCollector {
            onStreamFinished: subCacheReadProc.out = text
        }
        onExited: {
            const next = ({});
            const records = subCacheReadProc.out.split("\u001E");
            for (let i = 0; i < records.length; i++) {
                const rec = records[i];
                if (!rec)
                    continue;
                const sepIdx = rec.indexOf("\u001F");
                if (sepIdx <= 0)
                    continue;
                const subId = rec.slice(0, sepIdx);
                const content = rec.slice(sepIdx + 1);
                const sub = root.subscriptions.find(s => s.id === subId);
                if (!sub)
                    continue;
                const parsed = Model.parseIcs(content, {
                    id: sub.id,
                    name: sub.name,
                    color: sub.color,
                    customName: !!sub.name,
                    customColor: !!sub.color
                });
                next[subId] = {
                    calendar: parsed.calendar,
                    events: parsed.events,
                    status: root.subscriptionsEnabled ? "offline" : "idle",
                    error: ""
                };
            }
            root._subBuckets = next;
            root._rebuildMerged();
        }
    }

    Process {
        id: localWriteProc

        property string payload: ""
        property bool pending: false

        command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_CAL_LOCAL")"; tmp="$HORNERO_CAL_LOCAL.tmp.$$"; printf "%s" "$HORNERO_CAL_PAYLOAD" > "$tmp"; mv -f "$tmp" "$HORNERO_CAL_LOCAL"']
        environment: ({
                "HORNERO_CAL_LOCAL": root.localIcsPath,
                "HORNERO_CAL_PAYLOAD": localWriteProc.payload
            })
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.lastError = qsTr("Could not save local calendar");
            if (localWriteProc.pending) {
                localWriteProc.pending = false;
                localWriteProc.payload = root._localRaw;
                localWriteProc.running = true;
            }
        }
    }

    Process {
        id: configWriteProc

        property string payload: ""
        property bool pending: false

        command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_CAL_CFG")"; tmp="$HORNERO_CAL_CFG.tmp.$$"; printf "%s" "$HORNERO_CAL_CFG_PAYLOAD" > "$tmp"; mv -f "$tmp" "$HORNERO_CAL_CFG"']
        environment: ({
                "HORNERO_CAL_CFG": root.configPath,
                "HORNERO_CAL_CFG_PAYLOAD": configWriteProc.payload
            })
        onExited: {
            if (configWriteProc.pending) {
                configWriteProc.pending = false;
                configWriteProc.running = true;
            }
        }
    }

    Component {
        id: subCacheWriteComponent

        Process {
            property string targetPath: ""
            property string payload: ""

            command: ["sh", "-c", 'set -e; mkdir -p "$(dirname "$HORNERO_CAL_CACHE")"; tmp="$HORNERO_CAL_CACHE.tmp.$$"; printf "%s" "$HORNERO_CAL_CACHE_BODY" > "$tmp"; mv -f "$tmp" "$HORNERO_CAL_CACHE"']
            environment: ({
                    "HORNERO_CAL_CACHE": targetPath,
                    "HORNERO_CAL_CACHE_BODY": payload
                })
            onExited: destroy()
        }
    }

    Component {
        id: subSingleCacheComponent

        Process {
            property var subEntry: null
            property string cacheFile: ""
            property string errMsg: ""
            property string out: ""

            command: ["cat", cacheFile]
            stdout: StdioCollector {
                onStreamFinished: out = text
            }
            onExited: (exitCode, exitStatus) => {
                if (exitCode === 0 && out && subEntry) {
                    const parsed = Model.parseIcs(out, {
                        id: subEntry.id,
                        name: subEntry.name,
                        color: subEntry.color,
                        customName: !!subEntry.name,
                        customColor: !!subEntry.color
                    });
                    if (parsed.valid) {
                        const next = Object.assign({}, root._subBuckets);
                        next[subEntry.id] = {
                            calendar: parsed.calendar,
                            events: parsed.events,
                            status: "offline",
                            error: errMsg
                        };
                        root._subBuckets = next;
                        root._rebuildMerged();
                    }
                }
                destroy();
            }
        }
    }
}
