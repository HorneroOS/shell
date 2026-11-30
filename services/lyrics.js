.pragma library

// Pure LRC parser, active-line lookup, sidecar path resolver, and
// LRCLIB payload helpers for services/Lyrics.qml.

function parseTimestamp(tag) {
    var m = String(tag || "").match(/^(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?$/);
    if (!m)
        return null;
    var mins = parseInt(m[1], 10);
    var secs = parseInt(m[2], 10);
    var fracStr = m[3] || "0";
    var frac = 0;
    if (fracStr.length === 1)
        frac = parseInt(fracStr, 10) / 10;
    else if (fracStr.length === 2)
        frac = parseInt(fracStr, 10) / 100;
    else
        frac = parseInt(fracStr.slice(0, 3), 10) / 1000;
    if (isNaN(mins) || isNaN(secs) || isNaN(frac) || secs >= 60)
        return null;
    return mins * 60 + secs + frac;
}

function parseLrc(lrcText) {
    if (typeof lrcText !== "string" || lrcText.trim().length === 0)
        return { lines: [], plainLines: [], metadata: { title: "", artist: "", album: "", offsetMs: 0 }, synced: false };

    var rawLines = lrcText.replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n");
    var metadata = { title: "", artist: "", album: "", offsetMs: 0 };
    var entries = [];
    var plain = [];
    var tagRegex = /\[([^\]]+)\]/g;

    for (var i = 0; i < rawLines.length; i++) {
        var line = rawLines[i];
        var timestamps = [];
        var lastIndex = 0;
        var match;
        tagRegex.lastIndex = 0;
        while ((match = tagRegex.exec(line)) !== null) {
            var inner = match[1].trim();
            var ts = parseTimestamp(inner);
            if (ts !== null) {
                timestamps.push(ts);
                lastIndex = tagRegex.lastIndex;
            } else {
                var colon = inner.indexOf(":");
                if (colon > 0) {
                    var k = inner.slice(0, colon).trim().toLowerCase();
                    var v = inner.slice(colon + 1).trim();
                    if (k === "ti")
                        metadata.title = v;
                    else if (k === "ar")
                        metadata.artist = v;
                    else if (k === "al")
                        metadata.album = v;
                    else if (k === "offset") {
                        var off = parseInt(v, 10);
                        if (!isNaN(off))
                            metadata.offsetMs = off;
                    }
                    lastIndex = tagRegex.lastIndex;
                }
            }
        }

        if (timestamps.length > 0) {
            var lyricText = line.slice(lastIndex).trim();
            for (var t = 0; t < timestamps.length; t++) {
                entries.push({
                    timeSeconds: timestamps[t],
                    text: lyricText
                });
            }
            if (lyricText)
                plain.push(lyricText);
        } else if (lastIndex === 0 && line.trim().length > 0) {
            plain.push(line.trim());
        }
    }

    if (metadata.offsetMs !== 0 && entries.length > 0) {
        var offsetSec = metadata.offsetMs / 1000;
        for (var j = 0; j < entries.length; j++)
            entries[j].timeSeconds = Math.max(0, entries[j].timeSeconds + offsetSec);
    }

    entries.sort(function(a, b) { return a.timeSeconds - b.timeSeconds; });

    return {
        lines: entries,
        plainLines: plain,
        metadata: metadata,
        synced: entries.length > 0
    };
}

function activeLineIndex(lines, positionSeconds) {
    if (!Array.isArray(lines) || lines.length === 0)
        return -1;
    var pos = typeof positionSeconds === "number" ? positionSeconds : Number(positionSeconds);
    if (isNaN(pos) || pos < 0)
        return -1;

    var lo = 0;
    var hi = lines.length - 1;
    var best = -1;
    while (lo <= hi) {
        var mid = (lo + hi) >> 1;
        if (lines[mid].timeSeconds <= pos + 0.05) {
            best = mid;
            lo = mid + 1;
        } else {
            hi = mid - 1;
        }
    }
    return best;
}

function sidecarPathForMedia(mediaUrlOrPath) {
    if (typeof mediaUrlOrPath !== "string")
        return "";
    var raw = mediaUrlOrPath.trim();
    if (!raw)
        return "";
    var path = "";
    if (raw.indexOf("file://") === 0) {
        path = raw.slice(7);
        try {
            path = decodeURIComponent(path);
        } catch (e) {
            // keep raw path if percent encoding is malformed
        }
    } else if (raw.charAt(0) === "/") {
        path = raw;
    } else {
        return "";
    }
    var qIdx = path.indexOf("?");
    if (qIdx >= 0)
        path = path.slice(0, qIdx);
    var slash = path.lastIndexOf("/");
    var dot = path.lastIndexOf(".");
    if (dot > slash)
        return path.slice(0, dot) + ".lrc";
    return path + ".lrc";
}

function fnv1aHex(str) {
    var h = 0x811c9dc5;
    for (var i = 0; i < str.length; i++) {
        h ^= str.charCodeAt(i);
        h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) >>> 0;
    }
    return ("00000000" + h.toString(16)).slice(-8);
}

function cacheKey(artist, title, album, durationSeconds) {
    var a = String(artist || "").trim().toLowerCase();
    var t = String(title || "").trim().toLowerCase();
    var al = String(album || "").trim().toLowerCase();
    var dur = typeof durationSeconds === "number" && durationSeconds > 0 ? Math.round(durationSeconds) : 0;
    var raw = a + "|" + t + "|" + al + "|" + dur;
    var slug = (a + "-" + t).replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 48);
    return (slug || "track") + "-" + fnv1aHex(raw);
}

function buildLrclibUrl(artist, title, album, durationSeconds) {
    var a = String(artist || "").trim();
    var t = String(title || "").trim();
    if (!a || !t)
        return "";
    var params = [
        "artist_name=" + encodeURIComponent(a),
        "track_name=" + encodeURIComponent(t)
    ];
    var al = String(album || "").trim();
    if (al)
        params.push("album_name=" + encodeURIComponent(al));
    var dur = typeof durationSeconds === "number" && durationSeconds > 0 ? Math.round(durationSeconds) : 0;
    if (dur > 0)
        params.push("duration=" + dur);
    return "https://lrclib.net/api/get?" + params.join("&");
}

function parseLrclibResponse(jsonText) {
    if (typeof jsonText !== "string" || jsonText.trim().length === 0)
        return { ok: false, synced: false, lines: [], plainText: "", lrcText: "" };
    try {
        var obj = JSON.parse(jsonText);
        if (!obj || typeof obj !== "object" || obj.code)
            return { ok: false, synced: false, lines: [], plainText: "", lrcText: "" };
        if (typeof obj.syncedLyrics === "string" && obj.syncedLyrics.trim().length > 0) {
            var parsed = parseLrc(obj.syncedLyrics);
            if (parsed.synced) {
                return {
                    ok: true,
                    synced: true,
                    lines: parsed.lines,
                    plainText: parsed.plainLines.join("\n"),
                    lrcText: obj.syncedLyrics
                };
            }
        }
        if (typeof obj.plainLyrics === "string" && obj.plainLyrics.trim().length > 0) {
            return {
                ok: true,
                synced: false,
                lines: [],
                plainText: obj.plainLyrics.trim(),
                lrcText: ""
            };
        }
        return { ok: false, synced: false, lines: [], plainText: "", lrcText: "" };
    } catch (e) {
        return { ok: false, synced: false, lines: [], plainText: "", lrcText: "" };
    }
}
