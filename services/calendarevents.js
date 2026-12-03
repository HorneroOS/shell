.pragma library

// Pure RFC 5545 (.ics VEVENT) parser, timezone converter, RRULE expander,
// reminder evaluator, and lockscreen redaction helpers for CalendarEvents.
// Never fabricates events: empty/invalid inputs yield empty lists.

var DEFAULT_COLORS = [
    "#E07A5F",
    "#3D405B",
    "#81B29A",
    "#F2CC8F",
    "#5E81AC",
    "#B48EAD"
];

function unfoldLines(icsText) {
    if (typeof icsText !== "string" || icsText.length === 0)
        return [];
    var normalized = icsText.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    var raw = normalized.split("\n");
    var out = [];
    for (var i = 0; i < raw.length; i++) {
        var line = raw[i];
        if ((line.charAt(0) === " " || line.charAt(0) === "\t") && out.length > 0) {
            out[out.length - 1] += line.slice(1);
        } else {
            out.push(line);
        }
    }
    return out;
}

function unescapeText(str) {
    if (typeof str !== "string")
        return "";
    return str
        .replace(/\\\\/g, "\u0000")
        .replace(/\\n/gi, "\n")
        .replace(/\\,/g, ",")
        .replace(/\\;/g, ";")
        .replace(/\u0000/g, "\\");
}

function escapeIcsText(str) {
    if (typeof str !== "string")
        return "";
    return str
        .replace(/\\/g, "\\\\")
        .replace(/;/g, "\\;")
        .replace(/,/g, "\\,")
        .replace(/\r\n|\r|\n/g, "\\n");
}

function parsePropLine(line) {
    var colonIdx = -1;
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
        var ch = line.charAt(i);
        if (ch === "\"") {
            inQuotes = !inQuotes;
        } else if (ch === ":" && !inQuotes) {
            colonIdx = i;
            break;
        }
    }
    if (colonIdx <= 0)
        return null;

    var left = line.slice(0, colonIdx);
    var value = line.slice(colonIdx + 1);
    var parts = [];
    var cur = "";
    inQuotes = false;
    for (var j = 0; j < left.length; j++) {
        var c = left.charAt(j);
        if (c === "\"") {
            inQuotes = !inQuotes;
        } else if (c === ";" && !inQuotes) {
            parts.push(cur);
            cur = "";
        } else {
            cur += c;
        }
    }
    parts.push(cur);

    var name = (parts[0] || "").trim().toUpperCase();
    var params = {};
    for (var k = 1; k < parts.length; k++) {
        var eq = parts[k].indexOf("=");
        if (eq > 0) {
            var pk = parts[k].slice(0, eq).trim().toUpperCase();
            var pv = parts[k].slice(eq + 1).trim();
            if (pv.length >= 2 && pv.charAt(0) === "\"" && pv.charAt(pv.length - 1) === "\"")
                pv = pv.slice(1, -1);
            params[pk] = pv;
        }
    }
    return { name: name, params: params, value: value };
}

function tzOffsetMinutes(utcMs, timeZone) {
    if (!timeZone || typeof Intl === "undefined" || !Intl.DateTimeFormat)
        return null;
    try {
        var dtf = new Intl.DateTimeFormat("en-US", {
            timeZone: timeZone,
            year: "numeric",
            month: "2-digit",
            day: "2-digit",
            hour: "2-digit",
            minute: "2-digit",
            second: "2-digit",
            hour12: false
        });
        var parts = dtf.formatToParts(new Date(utcMs));
        var map = {};
        for (var i = 0; i < parts.length; i++)
            map[parts[i].type] = parseInt(parts[i].value, 10);
        var h = map.hour === 24 ? 0 : map.hour;
        var tzWallAsUtc = Date.UTC(map.year, map.month - 1, map.day, h, map.minute, map.second);
        return Math.round((tzWallAsUtc - utcMs) / 60000);
    } catch (e) {
        return null;
    }
}

function parseIcsDate(rawValue, params) {
    if (typeof rawValue !== "string")
        return null;
    var v = rawValue.trim();
    var p = params || {};
    var tzid = p.TZID || "";
    var isDateOnly = (p.VALUE && p.VALUE.toUpperCase() === "DATE") || /^\d{8}$/.test(v);

    if (isDateOnly) {
        var mDate = v.match(/^(\d{4})(\d{2})(\d{2})$/);
        if (!mDate)
            return null;
        var y = parseInt(mDate[1], 10);
        var mo = parseInt(mDate[2], 10) - 1;
        var d = parseInt(mDate[3], 10);
        var localMidnight = new Date(y, mo, d, 0, 0, 0, 0);
        return {
            ms: localMidnight.getTime(),
            allDay: true,
            tzid: tzid
        };
    }

    var mDt = v.match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)$/i);
    if (!mDt)
        return null;
    var year = parseInt(mDt[1], 10);
    var month = parseInt(mDt[2], 10) - 1;
    var day = parseInt(mDt[3], 10);
    var hour = parseInt(mDt[4], 10);
    var minute = parseInt(mDt[5], 10);
    var second = parseInt(mDt[6], 10);
    var isUtc = mDt[7].toUpperCase() === "Z";

    if (isUtc) {
        return {
            ms: Date.UTC(year, month, day, hour, minute, second, 0),
            allDay: false,
            tzid: "UTC"
        };
    }

    if (tzid) {
        var guessUtc = Date.UTC(year, month, day, hour, minute, second, 0);
        var off1 = tzOffsetMinutes(guessUtc, tzid);
        if (off1 !== null) {
            var corrected = guessUtc - off1 * 60000;
            var off2 = tzOffsetMinutes(corrected, tzid);
            if (off2 !== null && off2 !== off1)
                corrected = guessUtc - off2 * 60000;
            return {
                ms: corrected,
                allDay: false,
                tzid: tzid
            };
        }
    }

    return {
        ms: new Date(year, month, day, hour, minute, second, 0).getTime(),
        allDay: false,
        tzid: tzid
    };
}

function parseDurationMs(raw) {
    if (typeof raw !== "string")
        return 0;
    var m = raw.trim().match(/^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$/i);
    if (!m)
        return 0;
    var sign = m[1] === "-" ? -1 : 1;
    var weeks = parseInt(m[2] || "0", 10);
    var days = parseInt(m[3] || "0", 10);
    var hours = parseInt(m[4] || "0", 10);
    var mins = parseInt(m[5] || "0", 10);
    var secs = parseInt(m[6] || "0", 10);
    var totalMs = (((weeks * 7 + days) * 24 + hours) * 60 + mins) * 60 * 1000 + secs * 1000;
    return sign * totalMs;
}

function parseRRule(raw) {
    if (typeof raw !== "string" || raw.trim().length === 0)
        return null;
    var parts = raw.trim().split(";");
    var rule = {
        freq: "",
        interval: 1,
        count: 0,
        untilMs: null,
        byDay: [],
        byMonthDay: [],
        byMonth: []
    };
    for (var i = 0; i < parts.length; i++) {
        var eq = parts[i].indexOf("=");
        if (eq <= 0)
            continue;
        var k = parts[i].slice(0, eq).trim().toUpperCase();
        var v = parts[i].slice(eq + 1).trim();
        if (k === "FREQ") {
            rule.freq = v.toUpperCase();
        } else if (k === "INTERVAL") {
            var iv = parseInt(v, 10);
            if (iv > 0)
                rule.interval = iv;
        } else if (k === "COUNT") {
            var cnt = parseInt(v, 10);
            if (cnt > 0)
                rule.count = cnt;
        } else if (k === "UNTIL") {
            var u = parseIcsDate(v, {});
            if (u)
                rule.untilMs = u.allDay ? (u.ms + 86400000 - 1) : u.ms;
        } else if (k === "BYDAY") {
            rule.byDay = v.split(",").map(function(s) { return s.trim().toUpperCase(); }).filter(Boolean);
        } else if (k === "BYMONTHDAY") {
            rule.byMonthDay = v.split(",").map(function(s) { return parseInt(s, 10); }).filter(function(n) { return !isNaN(n); });
        } else if (k === "BYMONTH") {
            rule.byMonth = v.split(",").map(function(s) { return parseInt(s, 10); }).filter(function(n) { return !isNaN(n); });
        }
    }
    if (!rule.freq)
        return null;
    return rule;
}

var DAY_CODES = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"];

function dayCodeToIndex(code) {
    var clean = String(code || "").replace(/^[+-]?\d+/, "").toUpperCase();
    return DAY_CODES.indexOf(clean);
}

function expandEvent(ev, windowStartMs, windowEndMs) {
    var durationMs = Math.max(0, ev.endMs - ev.startMs);
    var exSet = {};
    for (var e = 0; e < ev.exdates.length; e++)
        exSet[ev.exdates[e]] = true;

    if (!ev.rrule) {
        if (ev.endMs < windowStartMs || ev.startMs > windowEndMs)
            return [];
        if (exSet[ev.startMs])
            return [];
        return [makeOccurrence(ev, ev.startMs, ev.endMs, 0)];
    }

    var rule = ev.rrule;
    var supported = rule.freq === "DAILY" || rule.freq === "WEEKLY" || rule.freq === "MONTHLY" || rule.freq === "YEARLY";
    if (!supported) {
        if (ev.endMs >= windowStartMs && ev.startMs <= windowEndMs && !exSet[ev.startMs])
            return [makeOccurrence(ev, ev.startMs, ev.endMs, 0)];
        return [];
    }

    var out = [];
    var maxCap = 500;
    var limitCount = rule.count > 0 ? Math.min(rule.count, maxCap) : maxCap;
    var untilMs = rule.untilMs !== null ? Math.min(rule.untilMs, windowEndMs) : windowEndMs;
    var emittedCount = 0;

    var baseDate = new Date(ev.startMs);
    var baseH = baseDate.getHours();
    var baseM = baseDate.getMinutes();
    var baseS = baseDate.getSeconds();
    var baseDay = baseDate.getDate();
    var baseMonth = baseDate.getMonth();
    var baseYear = baseDate.getFullYear();

    function pushIfValid(occStartMs) {
        if (occStartMs < ev.startMs)
            return true;
        if (occStartMs > untilMs)
            return false;
        emittedCount++;
        if (emittedCount > limitCount)
            return false;
        var occEndMs = occStartMs + durationMs;
        if (!exSet[occStartMs] && occEndMs >= windowStartMs && occStartMs <= windowEndMs) {
            out.push(makeOccurrence(ev, occStartMs, occEndMs, emittedCount - 1));
        }
        return emittedCount < limitCount;
    }

    if (rule.freq === "DAILY") {
        var step = 0;
        while (step < 2000) {
            var d = new Date(baseYear, baseMonth, baseDay + step * rule.interval, baseH, baseM, baseS, 0);
            if (!pushIfValid(d.getTime()))
                break;
            step++;
        }
    } else if (rule.freq === "WEEKLY") {
        var targetDays = rule.byDay.length > 0
            ? rule.byDay.map(dayCodeToIndex).filter(function(idx) { return idx >= 0; })
            : [baseDate.getDay()];
        if (targetDays.length === 0)
            targetDays = [baseDate.getDay()];
        targetDays.sort(function(a, b) { return a - b; });

        var weekStartDayOffset = -baseDate.getDay();
        var weekIdx = 0;
        var keepGoing = true;
        while (keepGoing && weekIdx < 500) {
            for (var di = 0; di < targetDays.length; di++) {
                var dayDelta = weekIdx * rule.interval * 7 + weekStartDayOffset + targetDays[di];
                var wd = new Date(baseYear, baseMonth, baseDay + dayDelta, baseH, baseM, baseS, 0);
                if (!pushIfValid(wd.getTime())) {
                    keepGoing = false;
                    break;
                }
            }
            weekIdx++;
        }
    } else if (rule.freq === "MONTHLY") {
        var monthIdx = 0;
        var targetDom = rule.byMonthDay.length > 0 ? rule.byMonthDay[0] : baseDay;
        while (monthIdx < 500) {
            var targetY = baseYear + Math.floor((baseMonth + monthIdx * rule.interval) / 12);
            var targetMo = (baseMonth + monthIdx * rule.interval) % 12;
            var daysInMo = new Date(targetY, targetMo + 1, 0).getDate();
            if (targetDom <= daysInMo && targetDom >= 1) {
                var md = new Date(targetY, targetMo, targetDom, baseH, baseM, baseS, 0);
                if (!pushIfValid(md.getTime()))
                    break;
            }
            monthIdx++;
        }
    } else if (rule.freq === "YEARLY") {
        var yearIdx = 0;
        while (yearIdx < 200) {
            var yr = baseYear + yearIdx * rule.interval;
            var daysInTargetMo = new Date(yr, baseMonth + 1, 0).getDate();
            if (baseDay <= daysInTargetMo) {
                var yd = new Date(yr, baseMonth, baseDay, baseH, baseM, baseS, 0);
                if (!pushIfValid(yd.getTime()))
                    break;
            }
            yearIdx++;
        }
    }

    return out;
}

function makeOccurrence(ev, startMs, endMs, occIndex) {
    var occId = ev.uid ? (ev.uid + "#" + startMs) : (ev.calendarId + "#" + occIndex + "#" + startMs);
    var reminderMs = ev.reminderOffsetMs !== null ? (startMs + ev.reminderOffsetMs) : null;
    return {
        id: occId,
        uid: ev.uid,
        title: ev.title,
        redactedTitle: "Private event",
        location: ev.location,
        description: ev.description,
        startMs: startMs,
        endMs: endMs,
        startIso: new Date(startMs).toISOString(),
        endIso: new Date(endMs).toISOString(),
        allDay: ev.allDay,
        tzid: ev.tzid,
        calendarId: ev.calendarId,
        calendarName: ev.calendarName,
        calendarColor: ev.calendarColor,
        recurring: !!ev.rrule,
        reminderOffsetMs: ev.reminderOffsetMs,
        reminderAtMs: reminderMs,
        status: ev.status,
        editable: ev.calendarId === "local"
    };
}

function parseIcs(icsText, calendarMeta, windowStartMs, windowEndMs) {
    var meta = calendarMeta || {};
    var calId = String(meta.id || "local");
    var calName = String(meta.name || "Calendar");
    var calColor = String(meta.color || DEFAULT_COLORS[0]);

    var lines = unfoldLines(icsText);
    if (lines.length === 0)
        return { calendar: { id: calId, name: calName, color: calColor }, events: [], valid: false };

    var hasCalendarHeader = false;
    var inEvent = false;
    var inAlarm = false;
    var current = null;
    var rawEvents = [];

    for (var i = 0; i < lines.length; i++) {
        var rawLine = lines[i].trim();
        if (!rawLine)
            continue;
        var upper = rawLine.toUpperCase();

        if (upper === "BEGIN:VCALENDAR") {
            hasCalendarHeader = true;
            continue;
        }
        if (upper === "END:VCALENDAR")
            continue;

        if (upper === "BEGIN:VEVENT") {
            inEvent = true;
            inAlarm = false;
            current = {
                uid: "",
                title: "",
                location: "",
                description: "",
                start: null,
                end: null,
                durationMs: 0,
                rrule: null,
                exdates: [],
                status: "CONFIRMED",
                reminderOffsetMs: null,
                calendarId: calId,
                calendarName: calName,
                calendarColor: calColor
            };
            continue;
        }
        if (upper === "END:VEVENT") {
            if (inEvent && current && current.start) {
                if (String(current.status).toUpperCase() !== "CANCELLED") {
                    var startMs = current.start.ms;
                    var endMs;
                    if (current.end) {
                        endMs = current.end.ms;
                    } else if (current.durationMs > 0) {
                        endMs = startMs + current.durationMs;
                    } else if (current.start.allDay) {
                        endMs = startMs + 86400000;
                    } else {
                        endMs = startMs + 3600000;
                    }
                    if (endMs < startMs)
                        endMs = startMs;
                    current.startMs = startMs;
                    current.endMs = endMs;
                    current.allDay = current.start.allDay;
                    current.tzid = current.start.tzid || "";
                    if (!current.title)
                        current.title = "Untitled event";
                    rawEvents.push(current);
                }
            }
            inEvent = false;
            inAlarm = false;
            current = null;
            continue;
        }
        if (upper === "BEGIN:VALARM") {
            inAlarm = true;
            continue;
        }
        if (upper === "END:VALARM") {
            inAlarm = false;
            continue;
        }

        var prop = parsePropLine(lines[i]);
        if (!prop)
            continue;

        if (!inEvent) {
            if (prop.name === "X-WR-CALNAME" && prop.value.trim() && !meta.customName) {
                calName = unescapeText(prop.value.trim());
            } else if ((prop.name === "X-APPLE-CALENDAR-COLOR" || prop.name === "X-WR-CALCOLOR") && prop.value.trim() && !meta.customColor) {
                calColor = prop.value.trim();
            }
            continue;
        }

        if (inAlarm) {
            if (prop.name === "TRIGGER" && current.reminderOffsetMs === null) {
                var off = parseDurationMs(prop.value);
                if (off !== 0 || /^[-+]?PT?0+[HMS]?$/i.test(prop.value.trim()))
                    current.reminderOffsetMs = off;
            }
            continue;
        }

        if (prop.name === "UID") {
            current.uid = prop.value.trim();
        } else if (prop.name === "SUMMARY") {
            current.title = unescapeText(prop.value.trim());
        } else if (prop.name === "LOCATION") {
            current.location = unescapeText(prop.value.trim());
        } else if (prop.name === "DESCRIPTION") {
            current.description = unescapeText(prop.value.trim());
        } else if (prop.name === "DTSTART") {
            current.start = parseIcsDate(prop.value, prop.params);
        } else if (prop.name === "DTEND") {
            current.end = parseIcsDate(prop.value, prop.params);
        } else if (prop.name === "DURATION") {
            current.durationMs = Math.max(0, parseDurationMs(prop.value));
        } else if (prop.name === "RRULE") {
            current.rrule = parseRRule(prop.value);
        } else if (prop.name === "STATUS") {
            current.status = prop.value.trim().toUpperCase();
        } else if (prop.name === "EXDATE") {
            var exParts = prop.value.split(",");
            for (var xi = 0; xi < exParts.length; xi++) {
                var exd = parseIcsDate(exParts[xi], prop.params);
                if (exd)
                    current.exdates.push(exd.ms);
            }
        }
    }

    var now = Date.now();
    var wStart = typeof windowStartMs === "number" ? windowStartMs : (now - 30 * 86400000);
    var wEnd = typeof windowEndMs === "number" ? windowEndMs : (now + 90 * 86400000);

    var occurrences = [];
    for (var r = 0; r < rawEvents.length; r++) {
        rawEvents[r].calendarName = calName;
        rawEvents[r].calendarColor = calColor;
        var expanded = expandEvent(rawEvents[r], wStart, wEnd);
        for (var j = 0; j < expanded.length; j++)
            occurrences.push(expanded[j]);
    }

    occurrences.sort(compareEvents);

    return {
        calendar: {
            id: calId,
            name: calName,
            color: calColor,
            eventCount: occurrences.length
        },
        events: occurrences,
        valid: hasCalendarHeader || rawEvents.length > 0
    };
}

function compareEvents(a, b) {
    if (a.startMs !== b.startMs)
        return a.startMs - b.startMs;
    if (a.allDay !== b.allDay)
        return a.allDay ? -1 : 1;
    return String(a.title || "").localeCompare(String(b.title || ""));
}

function dayBoundsMs(dateInput) {
    var d = dateInput instanceof Date ? dateInput : new Date(dateInput || Date.now());
    if (isNaN(d.getTime()))
        d = new Date();
    var start = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 0, 0, 0, 0).getTime();
    var end = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1, 0, 0, 0, 0).getTime();
    return { start: start, end: end };
}

function eventsForDate(events, dateInput) {
    if (!Array.isArray(events) || events.length === 0)
        return [];
    var bounds = dayBoundsMs(dateInput);
    var out = [];
    for (var i = 0; i < events.length; i++) {
        var ev = events[i];
        if (!ev)
            continue;
        // Inclusive of start, exclusive of end (except zero-duration events starting on day)
        var overlaps = ev.startMs < bounds.end && (ev.endMs > bounds.start || (ev.endMs === ev.startMs && ev.startMs >= bounds.start));
        if (overlaps)
            out.push(ev);
    }
    out.sort(compareEvents);
    return out;
}

function upcomingEvents(events, nowMs, limit) {
    if (!Array.isArray(events) || events.length === 0)
        return [];
    var now = typeof nowMs === "number" ? nowMs : Date.now();
    var maxItems = typeof limit === "number" && limit > 0 ? Math.floor(limit) : 10;
    var out = [];
    for (var i = 0; i < events.length; i++) {
        var ev = events[i];
        if (ev && ev.endMs >= now)
            out.push(ev);
    }
    out.sort(compareEvents);
    return out.slice(0, maxItems);
}

function dueReminders(events, nowMs, windowMs) {
    if (!Array.isArray(events) || events.length === 0)
        return [];
    var now = typeof nowMs === "number" ? nowMs : Date.now();
    var win = typeof windowMs === "number" && windowMs > 0 ? windowMs : 60000;
    var out = [];
    for (var i = 0; i < events.length; i++) {
        var ev = events[i];
        if (!ev || ev.reminderAtMs === null || ev.reminderAtMs === undefined)
            continue;
        if (ev.reminderAtMs <= now && ev.reminderAtMs >= (now - win) && ev.endMs >= now)
            out.push(ev);
    }
    return out;
}

function redactedTitle(event, locked) {
    if (locked)
        return "Private event";
    return (event && event.title) ? String(event.title) : "Untitled event";
}

function pad2(n) {
    return n < 10 ? "0" + n : String(n);
}

function formatUtcIcsStamp(ms) {
    var d = new Date(ms);
    return String(d.getUTCFullYear())
        + pad2(d.getUTCMonth() + 1)
        + pad2(d.getUTCDate())
        + "T"
        + pad2(d.getUTCHours())
        + pad2(d.getUTCMinutes())
        + pad2(d.getUTCSeconds())
        + "Z";
}

function formatDateOnlyIcs(ms) {
    var d = new Date(ms);
    return String(d.getFullYear()) + pad2(d.getMonth() + 1) + pad2(d.getDate());
}

function isLocalEvent(event) {
    return !!(event && event.calendarId === "local" && String(event.uid || "").trim().length > 0);
}

function _buildLocalVeventBlock(spec, uidOverride) {
    var title = String((spec && spec.title) || "").trim();
    if (!title)
        return null;
    var startMs = typeof spec.startMs === "number" ? spec.startMs : Date.parse(spec.startIso || "");
    if (isNaN(startMs))
        return null;
    var allDay = !!(spec && spec.allDay);
    var endMs = typeof spec.endMs === "number" ? spec.endMs : Date.parse(spec.endIso || "");
    if (isNaN(endMs) || endMs <= startMs)
        endMs = allDay ? (startMs + 86400000) : (startMs + 3600000);

    var uid = String(uidOverride || (spec && spec.uid) || ("hornero-evt-" + startMs + "-" + Math.floor(Math.random() * 100000))).trim();
    if (!uid)
        return null;
    var lines = [
        "BEGIN:VEVENT",
        "UID:" + uid,
        "DTSTAMP:" + formatUtcIcsStamp(Date.now()),
        allDay ? ("DTSTART;VALUE=DATE:" + formatDateOnlyIcs(startMs)) : ("DTSTART:" + formatUtcIcsStamp(startMs)),
        allDay ? ("DTEND;VALUE=DATE:" + formatDateOnlyIcs(endMs)) : ("DTEND:" + formatUtcIcsStamp(endMs)),
        "SUMMARY:" + escapeIcsText(title)
    ];
    if (spec && spec.location)
        lines.push("LOCATION:" + escapeIcsText(String(spec.location)));
    if (spec && spec.description)
        lines.push("DESCRIPTION:" + escapeIcsText(String(spec.description)));
    if (spec && typeof spec.reminderMinutes === "number" && spec.reminderMinutes >= 0) {
        lines.push("BEGIN:VALARM");
        lines.push("ACTION:DISPLAY");
        lines.push("DESCRIPTION:" + escapeIcsText(title));
        lines.push("TRIGGER:-PT" + Math.round(spec.reminderMinutes) + "M");
        lines.push("END:VALARM");
    }
    lines.push("END:VEVENT");
    return lines;
}

function appendLocalEvent(existingIcs, spec) {
    var lines = _buildLocalVeventBlock(spec, "");
    if (!lines)
        return null;
    var block = lines.join("\r\n");

    var base = typeof existingIcs === "string" ? existingIcs.trim() : "";
    if (!base || base.indexOf("END:VCALENDAR") === -1) {
        return [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//HorneroOS//Shell Calendar//EN",
            "X-WR-CALNAME:Local",
            block,
            "END:VCALENDAR",
            ""
        ].join("\r\n");
    }
    var idx = base.lastIndexOf("END:VCALENDAR");
    return base.slice(0, idx).replace(/\s+$/, "") + "\r\n" + block + "\r\nEND:VCALENDAR\r\n";
}

function _rewriteLocalEvent(existingIcs, uid, replacementLines) {
    var cleanUid = String(uid || "").trim();
    if (!cleanUid || typeof existingIcs !== "string" || !existingIcs.trim())
        return null;
    var lines = unfoldLines(existingIcs);
    var out = [];
    var inEvent = false;
    var inAlarm = false;
    var block = [];
    var blockUid = "";
    var matched = false;

    for (var i = 0; i < lines.length; i++) {
        var raw = lines[i];
        var trimmed = raw.trim();
        var upper = trimmed.toUpperCase();

        if (upper === "BEGIN:VEVENT") {
            inEvent = true;
            inAlarm = false;
            block = [raw];
            blockUid = "";
            continue;
        }
        if (inEvent) {
            block.push(raw);
            if (upper === "BEGIN:VALARM") {
                inAlarm = true;
            } else if (upper === "END:VALARM") {
                inAlarm = false;
            } else if (upper === "END:VEVENT") {
                if (!matched && blockUid === cleanUid) {
                    matched = true;
                    if (replacementLines && replacementLines.length > 0) {
                        for (var j = 0; j < replacementLines.length; j++)
                            out.push(replacementLines[j]);
                    }
                } else {
                    for (var k = 0; k < block.length; k++)
                        out.push(block[k]);
                }
                inEvent = false;
                inAlarm = false;
                block = [];
                blockUid = "";
            } else if (!inAlarm && !blockUid) {
                var prop = parsePropLine(trimmed);
                if (prop && prop.name === "UID")
                    blockUid = unescapeText(prop.value).trim();
            }
            continue;
        }
        if (trimmed.length > 0)
            out.push(raw);
    }

    if (!matched)
        return null;
    return out.join("\r\n") + "\r\n";
}

function updateLocalEvent(existingIcs, uid, spec) {
    var cleanUid = String(uid || "").trim();
    if (!cleanUid)
        return null;
    var lines = _buildLocalVeventBlock(spec, cleanUid);
    if (!lines)
        return null;
    return _rewriteLocalEvent(existingIcs, cleanUid, lines);
}

function deleteLocalEvent(existingIcs, uid) {
    return _rewriteLocalEvent(existingIcs, uid, null);
}
