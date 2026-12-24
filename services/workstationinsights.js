.pragma library

// Local-first, opt-in Workstation Insights ledger and analytics engine.
//
// Privacy invariants:
//   - Only stores normalized application IDs/classes, categories, durations,
//     and autonomous agent execution seconds.
//   - NEVER stores window titles, URLs, keystrokes, screenshots, prompts,
//     browser history, passwords, or credentials.

var DEFAULT_RETENTION_DAYS = 30;
var MAX_RETENTION_DAYS = 365;
var MIN_RETENTION_DAYS = 1;
var MIN_APP_LIMIT_MINUTES = 1;
var MAX_APP_LIMIT_MINUTES = 1440;

var DEFAULT_EXCLUDED_SUGGESTIONS = [
    "keepassxc",
    "bitwarden",
    "1password",
    "polkit-gnome-authentication-agent-1"
];

var CATEGORIES = [
    "development",
    "creative",
    "gaming",
    "communication",
    "browsing",
    "system",
    "other"
];

var COLLECTION_DISCLOSURE = "Workstation Insights is off by default. When enabled, it stores only active application IDs, categories, session durations, and local AI agent run time on this device in $XDG_STATE_HOME/hornero/insights/usage.json. It never collects keystrokes, window titles, screen contents, browser history, prompts, or cloud telemetry.";

var APP_CATEGORY_PATTERNS = [
    {
        category: "development",
        patterns: [
            "code", "vscodium", "codium", "cursor", "zed", "neovim", "nvim",
            "vim", "emacs", "sublime", "jetbrains", "idea", "pycharm",
            "clion", "rustrover", "webstorm", "goland", "android-studio",
            "witty", "kitty", "alacritty", "wezterm", "foot", "ghostty", "konsole",
            "gnome-terminal", "xterm", "tilix", "rio", "godot", "eclipse",
            "dbeaver", "insomnia", "postman"
        ]
    },
    {
        category: "creative",
        patterns: [
            "gimp", "krita", "blender", "inkscape", "kdenlive", "obs",
            "audacity", "ardour", "reaper", "darktable", "rawtherapee",
            "figma", "aseprite", "lmms", "shotcut", "davinci", "scribus"
        ]
    },
    {
        category: "gaming",
        patterns: [
            "steam", "lutris", "heroic", "retroarch", "bottles", "gamescope",
            "prismlauncher", "prism-launcher", "minecraft", "wine", "proton"
        ]
    },
    {
        category: "communication",
        patterns: [
            "slack", "discord", "vesktop", "telegram", "signal", "element",
            "thunderbird", "teams", "zoom", "mattermost", "fractal", "webcord",
            "armcord", "cinny"
        ]
    },
    {
        category: "browsing",
        patterns: [
            "firefox", "chromium", "google-chrome", "chrome", "brave",
            "vivaldi", "librewolf", "zen", "floorp", "epiphany", "falkon",
            "qutebrowser", "tor-browser", "opera", "microsoft-edge"
        ]
    },
    {
        category: "system",
        patterns: [
            "thunar", "dolphin", "nautilus", "nemo", "pcmanfm", "pavucontrol",
            "btop", "htop", "gparted", "quickshell", "hornero", "systemsettings",
            "nm-connection-editor", "blueman", "easyeffects", "helvum", "qpwgraph"
        ]
    }
];

function clampRetention(days) {
    var n = typeof days === "number" ? Math.round(days) : parseInt(days, 10);
    if (isNaN(n))
        return DEFAULT_RETENTION_DAYS;
    return Math.max(MIN_RETENTION_DAYS, Math.min(MAX_RETENTION_DAYS, n));
}

function clampAppLimit(minutes) {
    var n = typeof minutes === "number" ? Math.round(minutes) : parseInt(minutes, 10);
    if (isNaN(n))
        return MIN_APP_LIMIT_MINUTES;
    return Math.max(MIN_APP_LIMIT_MINUTES, Math.min(MAX_APP_LIMIT_MINUTES, n));
}

function emptyLedger() {
    return {
        version: 1,
        enabled: false,
        retentionDays: DEFAULT_RETENTION_DAYS,
        excludedApps: [],
        appLimits: {},
        days: {}
    };
}

function normalizeAppId(raw) {
    if (typeof raw !== "string")
        return "";
    var cleaned = raw.trim().toLowerCase();
    if (!cleaned)
        return "";
    // Guard against accidentally passing a multi-word string or path before suffix stripping.
    cleaned = cleaned.split(/\s+/)[0] || "";
    var slash = cleaned.lastIndexOf("/");
    if (slash >= 0)
        cleaned = cleaned.slice(slash + 1);
    // Strip desktop suffix if present and keep reverse-DNS or binary class only.
    cleaned = cleaned.replace(/\.desktop$/i, "");
    return cleaned.slice(0, 128);
}

function categorizeApp(appId) {
    var norm = normalizeAppId(appId);
    if (!norm)
        return "other";
    for (var i = 0; i < APP_CATEGORY_PATTERNS.length; i++) {
        var entry = APP_CATEGORY_PATTERNS[i];
        for (var j = 0; j < entry.patterns.length; j++) {
            if (norm === entry.patterns[j] || norm.indexOf(entry.patterns[j]) !== -1)
                return entry.category;
        }
    }
    return "other";
}

function pad2(n) {
    return n < 10 ? "0" + n : String(n);
}

function dateKey(input) {
    var d = input instanceof Date ? input : new Date(input || Date.now());
    if (isNaN(d.getTime()))
        d = new Date();
    return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
}

function parseDateKey(key) {
    var m = String(key || "").match(/^(\d{4})-(\d{2})-(\d{2})$/);
    if (!m)
        return null;
    var y = parseInt(m[1], 10);
    var mo = parseInt(m[2], 10);
    var day = parseInt(m[3], 10);
    var d = new Date(y, mo - 1, day, 0, 0, 0, 0);
    if (isNaN(d.getTime()) || d.getFullYear() !== y || d.getMonth() !== mo - 1 || d.getDate() !== day)
        return null;
    return d;
}

function emptyHours() {
    var arr = [];
    for (var i = 0; i < 24; i++)
        arr.push(0);
    return arr;
}

function emptyCategories() {
    var out = {};
    for (var i = 0; i < CATEGORIES.length; i++)
        out[CATEGORIES[i]] = 0;
    return out;
}

function ensureDay(ledger, key) {
    if (!ledger.days || typeof ledger.days !== "object")
        ledger.days = {};
    if (!ledger.days[key]) {
        ledger.days[key] = {
            totalSeconds: 0,
            agentActivitySeconds: 0,
            apps: {},
            hours: emptyHours(),
            categories: emptyCategories()
        };
    }
    return ledger.days[key];
}

function sanitizeLedger(raw) {
    var base = emptyLedger();
    if (!raw || typeof raw !== "object")
        return base;
    base.enabled = raw.enabled === true;
    base.retentionDays = clampRetention(raw.retentionDays);
    if (Array.isArray(raw.excludedApps)) {
        var seen = {};
        var ex = [];
        for (var i = 0; i < raw.excludedApps.length; i++) {
            var norm = normalizeAppId(String(raw.excludedApps[i] || ""));
            if (norm && !seen[norm]) {
                seen[norm] = true;
                ex.push(norm);
            }
        }
        base.excludedApps = ex;
    }
    if (raw.appLimits && typeof raw.appLimits === "object" && !Array.isArray(raw.appLimits)) {
        var limitKeys = Object.keys(raw.appLimits);
        for (var l = 0; l < limitKeys.length; l++) {
            var lApp = normalizeAppId(limitKeys[l]);
            var lMin = Number(raw.appLimits[limitKeys[l]]);
            if (lApp && isFinite(lMin) && lMin >= MIN_APP_LIMIT_MINUTES)
                base.appLimits[lApp] = Math.min(MAX_APP_LIMIT_MINUTES, Math.round(lMin));
        }
    }
    if (raw.days && typeof raw.days === "object") {
        var keys = Object.keys(raw.days);
        for (var k = 0; k < keys.length; k++) {
            var dk = keys[k];
            if (!parseDateKey(dk))
                continue;
            var srcDay = raw.days[dk];
            if (!srcDay || typeof srcDay !== "object")
                continue;
            var dayObj = {
                totalSeconds: Math.max(0, Number(srcDay.totalSeconds) || 0),
                agentActivitySeconds: Math.max(0, Number(srcDay.agentActivitySeconds) || 0),
                apps: {},
                hours: emptyHours(),
                categories: emptyCategories()
            };
            if (srcDay.apps && typeof srcDay.apps === "object") {
                var appKeys = Object.keys(srcDay.apps);
                for (var a = 0; a < appKeys.length; a++) {
                    var ak = normalizeAppId(appKeys[a]);
                    var sec = Math.max(0, Number(srcDay.apps[appKeys[a]]) || 0);
                    if (ak && sec > 0)
                        dayObj.apps[ak] = (dayObj.apps[ak] || 0) + sec;
                }
            }
            if (Array.isArray(srcDay.hours)) {
                for (var h = 0; h < 24; h++)
                    dayObj.hours[h] = Math.max(0, Number(srcDay.hours[h]) || 0);
            }
            if (srcDay.categories && typeof srcDay.categories === "object") {
                for (var c = 0; c < CATEGORIES.length; c++) {
                    var cat = CATEGORIES[c];
                    dayObj.categories[cat] = Math.max(0, Number(srcDay.categories[cat]) || 0);
                }
            }
            base.days[dk] = dayObj;
        }
    }
    return base;
}

function parseLedger(jsonText) {
    if (typeof jsonText !== "string" || jsonText.trim().length === 0)
        return emptyLedger();
    try {
        return sanitizeLedger(JSON.parse(jsonText));
    } catch (e) {
        return emptyLedger();
    }
}

function cloneLedger(ledger) {
    return sanitizeLedger(ledger);
}

function pruneRetention(ledger, retentionDays, nowMs) {
    var keepDays = clampRetention(retentionDays !== undefined ? retentionDays : ledger.retentionDays);
    var now = typeof nowMs === "number" ? new Date(nowMs) : new Date();
    var cutoff = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (keepDays - 1), 0, 0, 0, 0).getTime();
    var out = cloneLedger(ledger);
    out.retentionDays = keepDays;
    var keys = Object.keys(out.days);
    for (var i = 0; i < keys.length; i++) {
        var d = parseDateKey(keys[i]);
        if (!d || d.getTime() < cutoff)
            delete out.days[keys[i]];
    }
    return out;
}

function isExcluded(appId, excludedApps) {
    var norm = normalizeAppId(appId);
    if (!norm || !Array.isArray(excludedApps))
        return false;
    for (var i = 0; i < excludedApps.length; i++) {
        if (normalizeAppId(excludedApps[i]) === norm)
            return true;
    }
    return false;
}

function recordSample(ledger, opts) {
    var cfg = opts || {};
    var out = cloneLedger(ledger);
    if (!cfg.enabled || cfg.paused || cfg.privateSession)
        return { ledger: out, recorded: false };

    var delta = Math.max(0, Math.round(Number(cfg.deltaSeconds) || 0));
    if (delta <= 0)
        return { ledger: out, recorded: false };

    var nowMs = typeof cfg.nowMs === "number" ? cfg.nowMs : Date.now();
    var nowDate = new Date(nowMs);
    var key = dateKey(nowDate);
    var hour = nowDate.getHours();
    var dayObj = ensureDay(out, key);
    var recorded = false;

    if (!cfg.idle && !cfg.locked) {
        var normApp = normalizeAppId(cfg.appId || "");
        var excluded = cfg.excludedApps || out.excludedApps;
        if (normApp && !isExcluded(normApp, excluded)) {
            var cat = categorizeApp(normApp);
            dayObj.totalSeconds += delta;
            dayObj.apps[normApp] = (dayObj.apps[normApp] || 0) + delta;
            dayObj.hours[hour] = (dayObj.hours[hour] || 0) + delta;
            dayObj.categories[cat] = (dayObj.categories[cat] || 0) + delta;
            recorded = true;
        }
    }

    if (cfg.agentActive === true) {
        dayObj.agentActivitySeconds += delta;
        recorded = true;
    }

    if (recorded)
        out = pruneRetention(out, out.retentionDays, nowMs);

    return { ledger: out, recorded: recorded };
}

function dayEntry(ledger, key) {
    return (ledger && ledger.days && ledger.days[key]) ? ledger.days[key] : null;
}

function todayTotalSeconds(ledger, nowMs) {
    var d = dayEntry(ledger, dateKey(nowMs || Date.now()));
    return d ? d.totalSeconds : 0;
}

function todayAgentActivitySeconds(ledger, nowMs) {
    var d = dayEntry(ledger, dateKey(nowMs || Date.now()));
    return d ? d.agentActivitySeconds : 0;
}

function todayAppSeconds(ledger, appId, nowMs) {
    var norm = normalizeAppId(appId);
    if (!norm)
        return 0;
    var d = dayEntry(ledger, dateKey(nowMs || Date.now()));
    return (d && d.apps && Number(d.apps[norm])) ? Number(d.apps[norm]) : 0;
}

function setAppLimit(ledger, appId, minutes) {
    var out = cloneLedger(ledger);
    var norm = normalizeAppId(appId);
    if (!norm)
        return out;
    out.appLimits[norm] = clampAppLimit(minutes);
    return out;
}

function removeAppLimit(ledger, appId) {
    var out = cloneLedger(ledger);
    var norm = normalizeAppId(appId);
    if (norm && Object.prototype.hasOwnProperty.call(out.appLimits, norm))
        delete out.appLimits[norm];
    return out;
}

function deleteAppHistory(ledger, appId) {
    var out = cloneLedger(ledger);
    var norm = normalizeAppId(appId);
    if (!norm || !out.days)
        return out;
    var cat = categorizeApp(norm);
    var keys = Object.keys(out.days);
    for (var i = 0; i < keys.length; i++) {
        var dk = keys[i];
        var dayObj = out.days[dk];
        if (!dayObj || typeof dayObj !== "object")
            continue;
        var appSec = (dayObj.apps && Number(dayObj.apps[norm])) || 0;
        if (dayObj.apps && Object.prototype.hasOwnProperty.call(dayObj.apps, norm))
            delete dayObj.apps[norm];
        if (appSec > 0) {
            dayObj.totalSeconds = Math.max(0, (Number(dayObj.totalSeconds) || 0) - appSec);
            if (dayObj.categories && typeof dayObj.categories === "object") {
                if (dayObj.totalSeconds === 0) {
                    dayObj.categories = emptyCategories();
                } else if ((Number(dayObj.categories[cat]) || 0) >= appSec) {
                    dayObj.categories[cat] = Math.max(0, (Number(dayObj.categories[cat]) || 0) - appSec);
                } else {
                    var sumCats = 0;
                    for (var c = 0; c < CATEGORIES.length; c++)
                        sumCats += Math.max(0, Number(dayObj.categories[CATEGORIES[c]]) || 0);
                    if (sumCats > dayObj.totalSeconds && sumCats > 0) {
                        var scale = dayObj.totalSeconds / sumCats;
                        for (var c2 = 0; c2 < CATEGORIES.length; c2++) {
                            var ck = CATEGORIES[c2];
                            dayObj.categories[ck] = Math.max(0, Math.round((Number(dayObj.categories[ck]) || 0) * scale));
                        }
                    }
                }
            }
        }
        var remainingApps = dayObj.apps ? Object.keys(dayObj.apps).length : 0;
        if ((Number(dayObj.totalSeconds) || 0) <= 0 && (Number(dayObj.agentActivitySeconds) || 0) <= 0 && remainingApps === 0)
            delete out.days[dk];
    }
    return out;
}

function deleteDay(ledger, dateKeyStr) {
    var out = cloneLedger(ledger);
    var key = String(dateKeyStr || "").trim();
    if (!parseDateKey(key))
        return out;
    if (out.days && Object.prototype.hasOwnProperty.call(out.days, key))
        delete out.days[key];
    return out;
}

function offsetDate(nowMs, dayOffset) {
    var base = new Date(nowMs || Date.now());
    return new Date(base.getFullYear(), base.getMonth(), base.getDate() + dayOffset, 0, 0, 0, 0);
}

function deltaVsPreviousDay(ledger, nowMs) {
    var now = nowMs || Date.now();
    var today = todayTotalSeconds(ledger, now);
    var yestEntry = dayEntry(ledger, dateKey(offsetDate(now, -1)));
    var yesterday = yestEntry ? yestEntry.totalSeconds : 0;
    return today - yesterday;
}

function averageDailySeconds(ledger, daysWindow, nowMs) {
    var now = nowMs || Date.now();
    var win = typeof daysWindow === "number" && daysWindow > 0 ? Math.floor(daysWindow) : 7;
    var activeDays = 0;
    var sum = 0;
    for (var i = 0; i < win; i++) {
        var entry = dayEntry(ledger, dateKey(offsetDate(now, -i)));
        if (entry && entry.totalSeconds > 0) {
            sum += entry.totalSeconds;
            activeDays++;
        }
    }
    return activeDays > 0 ? Math.round(sum / activeDays) : 0;
}

function weeklyTotals(ledger, nowMs) {
    var now = nowMs || Date.now();
    var out = [];
    for (var i = 6; i >= 0; i--) {
        var d = offsetDate(now, -i);
        var key = dateKey(d);
        var entry = dayEntry(ledger, key);
        out.push({
            date: key,
            weekday: d.getDay(),
            totalSeconds: entry ? entry.totalSeconds : 0,
            agentActivitySeconds: entry ? entry.agentActivitySeconds : 0,
            categories: entry ? Object.assign({}, entry.categories) : emptyCategories()
        });
    }
    return out;
}

function monthlyHeatmap(ledger, nowMs) {
    var now = nowMs || Date.now();
    var raw = [];
    var maxSec = 0;
    for (var i = 29; i >= 0; i--) {
        var d = offsetDate(now, -i);
        var key = dateKey(d);
        var entry = dayEntry(ledger, key);
        var sec = entry ? entry.totalSeconds : 0;
        if (sec > maxSec)
            maxSec = sec;
        raw.push({
            date: key,
            totalSeconds: sec,
            agentActivitySeconds: entry ? entry.agentActivitySeconds : 0
        });
    }
    for (var j = 0; j < raw.length; j++) {
        var s = raw[j].totalSeconds;
        var level = 0;
        if (s > 0 && maxSec > 0) {
            var ratio = s / maxSec;
            level = ratio >= 0.75 ? 4 : ratio >= 0.5 ? 3 : ratio >= 0.25 ? 2 : 1;
        }
        raw[j].level = level;
    }
    return raw;
}

function dayHourHeatmap(ledger, nowMs) {
    var matrix = [];
    for (var wd = 0; wd < 7; wd++)
        matrix.push(emptyHours());
    if (!ledger || !ledger.days)
        return matrix;
    var keys = Object.keys(ledger.days);
    for (var i = 0; i < keys.length; i++) {
        var d = parseDateKey(keys[i]);
        if (!d)
            continue;
        var entry = ledger.days[keys[i]];
        if (!entry || !Array.isArray(entry.hours))
            continue;
        var row = matrix[d.getDay()];
        for (var h = 0; h < 24; h++)
            row[h] += Number(entry.hours[h]) || 0;
    }
    return matrix;
}

function peakHours(ledger, nowMs, topN) {
    var totals = emptyHours();
    if (ledger && ledger.days) {
        var keys = Object.keys(ledger.days);
        for (var i = 0; i < keys.length; i++) {
            var entry = ledger.days[keys[i]];
            if (!entry || !Array.isArray(entry.hours))
                continue;
            for (var h = 0; h < 24; h++)
                totals[h] += Number(entry.hours[h]) || 0;
        }
    }
    var list = [];
    for (var hr = 0; hr < 24; hr++) {
        if (totals[hr] > 0)
            list.push({ hour: hr, totalSeconds: totals[hr] });
    }
    list.sort(function(a, b) { return b.totalSeconds - a.totalSeconds || a.hour - b.hour; });
    var lim = typeof topN === "number" && topN > 0 ? Math.floor(topN) : 3;
    return list.slice(0, lim);
}

function topApps(ledger, daysWindow, limit, nowMs) {
    var now = nowMs || Date.now();
    var win = typeof daysWindow === "number" && daysWindow > 0 ? Math.floor(daysWindow) : 7;
    var lim = typeof limit === "number" && limit > 0 ? Math.floor(limit) : 10;
    var acc = {};
    var grandTotal = 0;
    for (var i = 0; i < win; i++) {
        var entry = dayEntry(ledger, dateKey(offsetDate(now, -i)));
        if (!entry || !entry.apps)
            continue;
        var keys = Object.keys(entry.apps);
        for (var j = 0; j < keys.length; j++) {
            var appId = keys[j];
            var sec = Number(entry.apps[appId]) || 0;
            if (sec <= 0)
                continue;
            acc[appId] = (acc[appId] || 0) + sec;
            grandTotal += sec;
        }
    }
    var rows = [];
    var appKeys = Object.keys(acc);
    for (var k = 0; k < appKeys.length; k++) {
        var id = appKeys[k];
        rows.push({
            appId: id,
            category: categorizeApp(id),
            totalSeconds: acc[id],
            share: grandTotal > 0 ? acc[id] / grandTotal : 0
        });
    }
    rows.sort(function(a, b) { return b.totalSeconds - a.totalSeconds || a.appId.localeCompare(b.appId); });
    return rows.slice(0, lim);
}

function appHistory(ledger, appId, daysWindow, nowMs) {
    var norm = normalizeAppId(appId);
    var now = nowMs || Date.now();
    var win = typeof daysWindow === "number" && daysWindow > 0 ? Math.floor(daysWindow) : 7;
    var daily = [];
    var total = 0;
    for (var i = win - 1; i >= 0; i--) {
        var key = dateKey(offsetDate(now, -i));
        var entry = dayEntry(ledger, key);
        var sec = (norm && entry && entry.apps && entry.apps[norm]) ? entry.apps[norm] : 0;
        total += sec;
        daily.push({ date: key, seconds: sec });
    }
    return {
        appId: norm,
        category: categorizeApp(norm),
        totalSeconds: total,
        daily: daily
    };
}

function hourlyBreakdown(ledger, dateInput) {
    var key = typeof dateInput === "string" && parseDateKey(dateInput) ? dateInput : dateKey(dateInput || Date.now());
    var entry = dayEntry(ledger, key);
    var out = [];
    for (var h = 0; h < 24; h++) {
        out.push({
            hour: h,
            totalSeconds: (entry && Array.isArray(entry.hours)) ? (Number(entry.hours[h]) || 0) : 0
        });
    }
    return out;
}

function exportJson(ledger) {
    var clean = cloneLedger(ledger);
    return JSON.stringify({
        schema: "hornero.workstation_insights.v1",
        exportedAt: new Date().toISOString(),
        collectionDisclosure: COLLECTION_DISCLOSURE,
        retentionDays: clean.retentionDays,
        excludedApps: clean.excludedApps,
        appLimits: clean.appLimits,
        days: clean.days
    }, null, 2);
}

function purgeAllData(ledger) {
    var clean = cloneLedger(ledger);
    var out = emptyLedger();
    out.enabled = clean.enabled;
    out.retentionDays = clean.retentionDays;
    out.excludedApps = clean.excludedApps;
    out.appLimits = clean.appLimits;
    return out;
}
