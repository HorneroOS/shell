.pragma library

// Pure clipboard history helpers (HorneroOS/shell#737): MIME filtering,
// startup-burst suppression, rich content classification (image/color/url/code/text),
// bounded entry normalization, pin-aware deduplication/eviction, disk history
// serialization, and multi-filter search. Executed both by services/Clipboard.qml
// and under Node.js in tests/test_clipboard_emoji_dock.py & tests/test_native_clipboard.py.

var MAX_ENTRIES = 150;
var MAX_TEXT_BYTES = 16384;
var MAX_IMAGE_BYTES = 8 * 1024 * 1024;
var INITIAL_BURST_MS = 600;

var SENSITIVE_MIME_PATTERNS = [
    "x-kde-passwordmanagerhint",
    "password",
    "keepass",
    "bitwarden",
    "1password"
];

var TEXT_MIME_EXACT = {
    "text": true,
    "string": true,
    "utf8_string": true,
    "application/json": true,
    "application/xml": true,
    "application/x-shellscript": true
};

var PLAIN_TEXT_MIME_EXACT = {
    "text": true,
    "string": true,
    "utf8_string": true,
    "text/plain": true
};

var IMAGE_MIME_PRIORITY = [
    "image/png",
    "image/jpeg",
    "image/webp"
];

var VALID_FILTER_KINDS = {
    "all": true,
    "pinned": true,
    "text": true,
    "image": true,
    "url": true,
    "color": true,
    "code": true
};

var VALID_ENTRY_KINDS = {
    "text": true,
    "image": true,
    "url": true,
    "color": true,
    "code": true
};

function stripMimeParams(mime) {
    var lower = String(mime || "").trim().toLowerCase();
    var semi = lower.indexOf(";");
    if (semi !== -1)
        lower = lower.slice(0, semi).trim();
    return lower;
}

function normalizeMimeList(mimeTypes) {
    if (typeof mimeTypes === "string")
        mimeTypes = mimeTypes.split(/\r?\n/);
    if (!Array.isArray(mimeTypes))
        return [];
    var out = [];
    for (var i = 0; i < mimeTypes.length; i++) {
        var m = String(mimeTypes[i] || "").trim().toLowerCase();
        if (m.length > 0)
            out.push(m);
    }
    return out;
}

function isSensitiveMime(mime) {
    var lower = String(mime || "").trim().toLowerCase();
    for (var i = 0; i < SENSITIVE_MIME_PATTERNS.length; i++) {
        if (lower.indexOf(SENSITIVE_MIME_PATTERNS[i]) !== -1)
            return true;
    }
    return false;
}

function hasSensitiveMime(mimeTypes) {
    var list = normalizeMimeList(mimeTypes);
    for (var i = 0; i < list.length; i++) {
        if (isSensitiveMime(list[i]))
            return true;
    }
    return false;
}

function isTextMime(mime) {
    var lower = stripMimeParams(mime);
    if (lower.indexOf("text/") === 0)
        return true;
    return TEXT_MIME_EXACT[lower] === true;
}

function isPlainTextMime(mime) {
    return PLAIN_TEXT_MIME_EXACT[stripMimeParams(mime)] === true;
}

function isImageMime(mime) {
    var lower = stripMimeParams(mime);
    for (var i = 0; i < IMAGE_MIME_PRIORITY.length; i++) {
        if (lower === IMAGE_MIME_PRIORITY[i])
            return true;
    }
    return false;
}

function shouldSkipMimeTypes(mimeTypes) {
    var list = normalizeMimeList(mimeTypes);
    if (list.length === 0)
        return true;
    var hasText = false;
    for (var i = 0; i < list.length; i++) {
        if (isSensitiveMime(list[i]))
            return true;
        if (isTextMime(list[i]))
            hasText = true;
    }
    return !hasText;
}

function primaryImageMime(mimeTypes) {
    var list = normalizeMimeList(mimeTypes);
    if (hasSensitiveMime(list))
        return "";
    for (var p = 0; p < IMAGE_MIME_PRIORITY.length; p++) {
        var target = IMAGE_MIME_PRIORITY[p];
        for (var i = 0; i < list.length; i++) {
            if (stripMimeParams(list[i]) === target)
                return target;
        }
    }
    return "";
}

function shouldCaptureImage(mimeTypes) {
    var list = normalizeMimeList(mimeTypes);
    if (list.length === 0 || hasSensitiveMime(list))
        return false;
    var imgMime = primaryImageMime(list);
    if (imgMime === "")
        return false;
    for (var i = 0; i < list.length; i++) {
        if (isPlainTextMime(list[i]))
            return false;
    }
    return true;
}

function imageExtensionForMime(mime) {
    var lower = stripMimeParams(mime);
    if (lower === "image/jpeg")
        return "jpg";
    if (lower === "image/webp")
        return "webp";
    return "png";
}

function imagePreviewLabel(mime) {
    var lower = stripMimeParams(mime);
    if (lower === "image/jpeg")
        return "Image (JPEG)";
    if (lower === "image/webp")
        return "Image (WEBP)";
    return "Image (PNG)";
}

function isInitialBurst(nowMs, startedAtMs, burstMs) {
    var windowMs = typeof burstMs === "number" && burstMs >= 0 ? burstMs : INITIAL_BURST_MS;
    if (!(startedAtMs > 0))
        return false;
    return (nowMs - startedAtMs) < windowMs;
}

function primaryTextMime(mimeTypes) {
    var list = normalizeMimeList(mimeTypes);
    for (var i = 0; i < list.length; i++) {
        if (isTextMime(list[i]))
            return list[i];
    }
    return "";
}

function _toHexByte(n) {
    var clamped = Math.max(0, Math.min(255, Math.round(n)));
    var h = clamped.toString(16);
    return h.length === 1 ? "0" + h : h;
}

function _parseRgbChannel(tok) {
    var s = String(tok || "").trim();
    if (s.endsWith("%")) {
        var pct = Number(s.slice(0, -1));
        if (!isFinite(pct) || pct < 0 || pct > 100)
            return NaN;
        return Math.round((pct / 100) * 255);
    }
    if (!/^[+-]?\d+(?:\.\d+)?$/.test(s))
        return NaN;
    var num = Number(s);
    if (!isFinite(num) || num < 0 || num > 255)
        return NaN;
    return Math.round(num);
}

function _parseAlphaChannel(tok) {
    var s = String(tok || "").trim();
    if (s.endsWith("%")) {
        var pct = Number(s.slice(0, -1));
        if (!isFinite(pct) || pct < 0 || pct > 100)
            return NaN;
        return pct / 100;
    }
    if (!/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(s))
        return NaN;
    var num = Number(s);
    if (!isFinite(num) || num < 0 || num > 1)
        return NaN;
    return num;
}

function _hslToRgb(hDeg, sPct, lPct) {
    var h = ((hDeg % 360) + 360) % 360;
    var s = sPct / 100;
    var l = lPct / 100;
    var c = (1 - Math.abs(2 * l - 1)) * s;
    var x = c * (1 - Math.abs(((h / 60) % 2) - 1));
    var m = l - c / 2;
    var r1 = 0;
    var g1 = 0;
    var b1 = 0;
    if (h < 60) {
        r1 = c; g1 = x; b1 = 0;
    } else if (h < 120) {
        r1 = x; g1 = c; b1 = 0;
    } else if (h < 180) {
        r1 = 0; g1 = c; b1 = x;
    } else if (h < 240) {
        r1 = 0; g1 = x; b1 = c;
    } else if (h < 300) {
        r1 = x; g1 = 0; b1 = c;
    } else {
        r1 = c; g1 = 0; b1 = x;
    }
    return [
        Math.round((r1 + m) * 255),
        Math.round((g1 + m) * 255),
        Math.round((b1 + m) * 255)
    ];
}

function parseColorHex(text) {
    if (typeof text !== "string")
        return "";
    var s = text.trim();
    if (s.length === 0 || s.indexOf("\n") !== -1 || s.indexOf("\r") !== -1)
        return "";

    var hex3 = /^#([0-9a-fA-F]{3})$/.exec(s);
    if (hex3) {
        var d = hex3[1].toLowerCase();
        return "#" + d[0] + d[0] + d[1] + d[1] + d[2] + d[2];
    }
    var hex6 = /^#([0-9a-fA-F]{6})$/.exec(s);
    if (hex6)
        return "#" + hex6[1].toLowerCase();

    var hex8 = /^#([0-9a-fA-F]{8})$/.exec(s);
    if (hex8)
        return "#" + hex8[1].toLowerCase();

    var rgbMatch = /^(rgba?)\(\s*([^)]+)\s*\)$/i.exec(s);
    if (rgbMatch) {
        var isRgba = rgbMatch[1].toLowerCase() === "rgba";
        var raw = rgbMatch[2].trim();
        var parts;
        var alpha = 1;
        if (raw.indexOf(",") !== -1) {
            parts = raw.split(/\s*,\s*/);
            if ((isRgba && parts.length !== 4) || (!isRgba && parts.length !== 3 && parts.length !== 4))
                return "";
        } else {
            var slashSplit = raw.split(/\s*\/\s*/);
            if (slashSplit.length > 2)
                return "";
            parts = slashSplit[0].trim().split(/\s+/);
            if (parts.length !== 3)
                return "";
            if (slashSplit.length === 2)
                parts.push(slashSplit[1].trim());
        }
        var r = _parseRgbChannel(parts[0]);
        var g = _parseRgbChannel(parts[1]);
        var b = _parseRgbChannel(parts[2]);
        if (isNaN(r) || isNaN(g) || isNaN(b))
            return "";
        if (parts.length === 4) {
            alpha = _parseAlphaChannel(parts[3]);
            if (isNaN(alpha))
                return "";
        }
        var base = "#" + _toHexByte(r) + _toHexByte(g) + _toHexByte(b);
        return alpha < 1 ? base + _toHexByte(alpha * 255) : base;
    }

    var hslMatch = /^(hsla?)\(\s*([^)]+)\s*\)$/i.exec(s);
    if (hslMatch) {
        var isHsla = hslMatch[1].toLowerCase() === "hsla";
        var hRaw = hslMatch[2].trim();
        var hParts;
        var hAlpha = 1;
        if (hRaw.indexOf(",") !== -1) {
            hParts = hRaw.split(/\s*,\s*/);
            if ((isHsla && hParts.length !== 4) || (!isHsla && hParts.length !== 3 && hParts.length !== 4))
                return "";
        } else {
            var hSlash = hRaw.split(/\s*\/\s*/);
            if (hSlash.length > 2)
                return "";
            hParts = hSlash[0].trim().split(/\s+/);
            if (hParts.length !== 3)
                return "";
            if (hSlash.length === 2)
                hParts.push(hSlash[1].trim());
        }
        var hueTok = hParts[0].trim().toLowerCase().replace(/deg$/, "");
        if (!/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(hueTok))
            return "";
        var hue = Number(hueTok);
        var satTok = hParts[1].trim();
        var lightTok = hParts[2].trim();
        if (!satTok.endsWith("%") || !lightTok.endsWith("%"))
            return "";
        var sat = Number(satTok.slice(0, -1));
        var light = Number(lightTok.slice(0, -1));
        if (!isFinite(hue) || !isFinite(sat) || !isFinite(light) || sat < 0 || sat > 100 || light < 0 || light > 100)
            return "";
        if (hParts.length === 4) {
            hAlpha = _parseAlphaChannel(hParts[3]);
            if (isNaN(hAlpha))
                return "";
        }
        var rgb = _hslToRgb(hue, sat, light);
        var hslBase = "#" + _toHexByte(rgb[0]) + _toHexByte(rgb[1]) + _toHexByte(rgb[2]);
        return hAlpha < 1 ? hslBase + _toHexByte(hAlpha * 255) : hslBase;
    }

    return "";
}

// Convert CSS #rrggbb or #rrggbbaa into Qt color hex (#rrggbb or #aarrggbb).
function colorHexToQt(colorHex) {
    var s = String(colorHex || "").trim();
    if (/^#[0-9a-fA-F]{6}$/.test(s))
        return s;
    if (/^#[0-9a-fA-F]{8}$/.test(s))
        return "#" + s.slice(7, 9) + s.slice(1, 7);
    return "#000000";
}

function isSafeHttpUrl(text) {
    if (typeof text !== "string")
        return false;
    var s = text.trim();
    if (s.length === 0 || /\s/.test(s))
        return false;
    return /^https?:\/\/[^\s/?#]+(?:[/?#].*)?$/i.test(s);
}

function extractUrlDomain(text) {
    if (!isSafeHttpUrl(text))
        return "";
    var s = text.trim();
    var m = /^https?:\/\/([^/?#\s]+)/i.exec(s);
    if (!m)
        return "";
    var authority = m[1];
    var at = authority.lastIndexOf("@");
    if (at !== -1)
        authority = authority.slice(at + 1);
    var host = authority;
    if (host.startsWith("[")) {
        var endBracket = host.indexOf("]");
        if (endBracket !== -1)
            host = host.slice(0, endBracket + 1);
    } else {
        var colon = host.indexOf(":");
        if (colon !== -1)
            host = host.slice(0, colon);
    }
    host = host.toLowerCase();
    if (host.indexOf("www.") === 0 && host.length > 4)
        host = host.slice(4);
    return host;
}

function _looksLikeCode(text, mime) {
    var lowerMime = stripMimeParams(mime);
    if (lowerMime === "application/json" || lowerMime === "application/xml" || lowerMime === "application/x-shellscript" ||
        lowerMime === "text/javascript" || lowerMime === "text/css" || lowerMime === "text/html" ||
        lowerMime.indexOf("text/x-") === 0)
        return true;

    var trimmed = text.trim();
    if ((trimmed.startsWith("{") && trimmed.endsWith("}")) || (trimmed.startsWith("[") && trimmed.endsWith("]"))) {
        if (trimmed.indexOf(":") !== -1 || trimmed.indexOf(",") !== -1 || trimmed.indexOf("\n") !== -1)
            return true;
    }

    if (/^(#!\/|sudo\s+|git\s+|systemctl\s+|docker\s+|podman\s+|pacman\s+|paru\s+|yay\s+|curl\s+|wget\s+|npm\s+|pnpm\s+|yarn\s+|cargo\s+|pytest\s+|qs\s+|horneroctl\s+)/.test(trimmed))
        return true;

    if (/\b(function|const|let|var|import|export|class|def|async|await|return|pragma)\b/.test(trimmed) &&
        (/[{}();=>:]/.test(trimmed) || trimmed.indexOf("\n") !== -1))
        return true;

    if (trimmed.indexOf("\n") !== -1) {
        if (/(^|\n)[ \t]{2,}\S/.test(text))
            return true;
        if (/(=>|===|!==|;\s*$|{\s*$|^\s*}|<\/[a-zA-Z]|\/\*\*|\/\/\s)/m.test(trimmed))
            return true;
    }

    return false;
}

function classifyEntry(text, mime) {
    if (isImageMime(mime)) {
        return {
            kind: "image",
            colorHex: "",
            domain: ""
        };
    }
    var str = typeof text === "string" ? text : "";
    var colorHex = parseColorHex(str);
    if (colorHex !== "") {
        return {
            kind: "color",
            colorHex: colorHex,
            domain: ""
        };
    }
    var domain = extractUrlDomain(str);
    if (domain !== "") {
        return {
            kind: "url",
            colorHex: "",
            domain: domain
        };
    }
    if (_looksLikeCode(str, mime)) {
        return {
            kind: "code",
            colorHex: "",
            domain: ""
        };
    }
    return {
        kind: "text",
        colorHex: "",
        domain: ""
    };
}

function normalizeEntry(text, mime, nowMs, id) {
    if (typeof text !== "string")
        return null;
    if (text.trim().length === 0)
        return null;
    var bounded = text.length > MAX_TEXT_BYTES ? text.slice(0, MAX_TEXT_BYTES) : text;
    var oneLine = bounded.replace(/\s+/g, " ").trim();
    var preview = oneLine.length > 120 ? oneLine.slice(0, 119) + "…" : oneLine;
    var lines = bounded.split(/\r?\n/).length;
    var mimeStr = String(mime || "text/plain");
    var cls = classifyEntry(bounded, mimeStr);
    return {
        id: id,
        kind: cls.kind,
        text: bounded,
        preview: preview,
        mime: mimeStr,
        chars: bounded.length,
        lines: lines,
        bytes: 0,
        colorHex: cls.colorHex,
        domain: cls.domain,
        imagePath: "",
        pinned: false,
        timestamp: Number(nowMs) || 0
    };
}

function isSafeImagePath(imagePath, imagesDir) {
    var path = String(imagePath || "").trim();
    if (path.length === 0 || path.indexOf("..") !== -1 || path.indexOf("\0") !== -1)
        return false;
    if (imagesDir !== undefined) {
        var dir = String(imagesDir || "").trim();
        if (dir.length === 0)
            return false;
        var prefix = dir.endsWith("/") ? dir : dir + "/";
        if (!path.startsWith(prefix))
            return false;
    }
    return true;
}

function normalizeImageEntry(imagePath, mime, nowMs, id, byteSize, imagesDir) {
    var path = String(imagePath || "").trim();
    if (!isSafeImagePath(path, imagesDir))
        return null;
    var cleanMime = isImageMime(mime) ? stripMimeParams(mime) : "image/png";
    return {
        id: id,
        kind: "image",
        text: "",
        preview: imagePreviewLabel(cleanMime),
        mime: cleanMime,
        chars: 0,
        lines: 1,
        bytes: Math.max(0, Number(byteSize) || 0),
        colorHex: "",
        domain: "",
        imagePath: path,
        pinned: false,
        timestamp: Number(nowMs) || 0
    };
}

function _isSameEntry(a, b) {
    if (!a || !b)
        return false;
    if (a.kind === "image" || b.kind === "image")
        return a.kind === "image" && b.kind === "image" && a.imagePath === b.imagePath;
    return a.text === b.text;
}

function _isValidEntryObj(entry) {
    if (!entry)
        return false;
    if (entry.kind === "image")
        return typeof entry.imagePath === "string" && entry.imagePath.length > 0;
    return typeof entry.text === "string";
}

function _cloneWithPin(entry, pinned) {
    var copy = {};
    for (var k in entry) {
        if (Object.prototype.hasOwnProperty.call(entry, k))
            copy[k] = entry[k];
    }
    copy.pinned = pinned;
    return copy;
}

function upsertEntry(entries, entry, maxEntries) {
    if (!_isValidEntryObj(entry))
        return Array.isArray(entries) ? entries.slice() : [];
    var cap = typeof maxEntries === "number" && maxEntries > 0 ? maxEntries : MAX_ENTRIES;
    var list = Array.isArray(entries) ? entries : [];

    var wasPinned = Boolean(entry.pinned);
    var pinned = [];
    var unpinned = [];

    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item)
            continue;
        if (_isSameEntry(item, entry)) {
            if (item.pinned === true)
                wasPinned = true;
            continue;
        }
        if (item.pinned === true)
            pinned.push(item);
        else
            unpinned.push(item);
    }

    var inserted = wasPinned !== Boolean(entry.pinned) ? _cloneWithPin(entry, wasPinned) : entry;
    if (wasPinned)
        pinned.unshift(inserted);
    else
        unpinned.unshift(inserted);

    // Pinned entries are never evicted by cap; unpinned entries fill remaining capacity.
    var remaining = Math.max(0, cap - pinned.length);
    if (unpinned.length > remaining)
        unpinned = unpinned.slice(0, remaining);

    return pinned.concat(unpinned);
}

function togglePin(entries, id) {
    var list = Array.isArray(entries) ? entries : [];
    var pinned = [];
    var unpinned = [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item)
            continue;
        var nextItem = item.id === id ? _cloneWithPin(item, !Boolean(item.pinned)) : item;
        if (nextItem.pinned === true)
            pinned.push(nextItem);
        else
            unpinned.push(nextItem);
    }
    pinned.sort(function (a, b) {
        return (Number(b.timestamp) || 0) - (Number(a.timestamp) || 0);
    });
    unpinned.sort(function (a, b) {
        return (Number(b.timestamp) || 0) - (Number(a.timestamp) || 0);
    });
    return pinned.concat(unpinned);
}

function clearUnpinned(entries) {
    var list = Array.isArray(entries) ? entries : [];
    var out = [];
    for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].pinned === true)
            out.push(list[i]);
    }
    return out;
}

function removedImagePaths(oldEntries, newEntries) {
    var oldList = Array.isArray(oldEntries) ? oldEntries : [];
    var newList = Array.isArray(newEntries) ? newEntries : [];
    var kept = {};
    for (var i = 0; i < newList.length; i++) {
        var n = newList[i];
        if (n && n.kind === "image" && typeof n.imagePath === "string" && n.imagePath.length > 0)
            kept[n.imagePath] = true;
    }
    var removed = [];
    var seen = {};
    for (var j = 0; j < oldList.length; j++) {
        var o = oldList[j];
        if (o && o.kind === "image" && typeof o.imagePath === "string" && o.imagePath.length > 0) {
            if (!kept[o.imagePath] && !seen[o.imagePath]) {
                seen[o.imagePath] = true;
                removed.push(o.imagePath);
            }
        }
    }
    return removed;
}

function filterEntries(entries, query, filterKind) {
    var list = Array.isArray(entries) ? entries : [];
    var q = String(query || "").trim().toLowerCase();
    var kind = String(filterKind || "all").trim().toLowerCase();
    if (!VALID_FILTER_KINDS[kind])
        kind = "all";

    var out = [];
    for (var i = 0; i < list.length; i++) {
        var e = list[i];
        if (!e)
            continue;
        if (kind === "pinned") {
            if (e.pinned !== true)
                continue;
        } else if (kind !== "all") {
            var entryKind = e.kind || "text";
            if (entryKind !== kind)
                continue;
        }
        if (q.length > 0) {
            var hay = (
                String(e.preview || "") + "\n" +
                String(e.text || "") + "\n" +
                String(e.domain || "") + "\n" +
                String(e.colorHex || "") + "\n" +
                String(e.mime || "") + "\n" +
                String(e.kind || "")
            ).toLowerCase();
            if (hay.indexOf(q) === -1)
                continue;
        }
        out.push(e);
    }
    return out;
}

function formatBytes(bytes) {
    var b = Number(bytes) || 0;
    if (b <= 0)
        return "";
    if (b < 1024)
        return b + " B";
    if (b < 1024 * 1024)
        return Math.round(b / 1024) + " KB";
    return (b / (1024 * 1024)).toFixed(1) + " MB";
}

function formatMeta(entry) {
    if (!entry)
        return "";
    var kind = entry.kind || "text";
    if (kind === "image") {
        var sizeStr = formatBytes(entry.bytes);
        var label = entry.preview || imagePreviewLabel(entry.mime);
        return sizeStr.length > 0 ? label + " · " + sizeStr : label;
    }
    if (kind === "color")
        return entry.colorHex || entry.preview || "";
    if (kind === "url")
        return entry.domain || entry.preview || "";
    var chars = Number(entry.chars) || 0;
    var lines = Number(entry.lines) || 1;
    if (lines > 1)
        return lines + " lines · " + chars + " chars";
    return chars + " chars";
}

function formatRelativeTime(timestampMs, nowMs) {
    var ts = Number(timestampMs) || 0;
    if (ts <= 0)
        return "";
    var now = typeof nowMs === "number" && nowMs > 0 ? nowMs : Date.now();
    var diffSec = Math.max(0, Math.floor((now - ts) / 1000));
    if (diffSec < 60)
        return "now";
    var diffMin = Math.floor(diffSec / 60);
    if (diffMin < 60)
        return diffMin + "m";
    var diffHr = Math.floor(diffMin / 60);
    if (diffHr < 24)
        return diffHr + "h";
    var diffDay = Math.floor(diffHr / 24);
    return diffDay + "d";
}

function serializeHistory(entries) {
    var list = Array.isArray(entries) ? entries : [];
    var clean = [];
    for (var i = 0; i < list.length; i++) {
        var e = list[i];
        if (!e || isSensitiveMime(e.mime))
            continue;
        if (e.kind === "image") {
            if (typeof e.imagePath !== "string" || e.imagePath.length === 0)
                continue;
            clean.push({
                id: Number(e.id) || (i + 1),
                kind: "image",
                text: "",
                preview: String(e.preview || imagePreviewLabel(e.mime)),
                mime: stripMimeParams(e.mime) || "image/png",
                chars: 0,
                lines: 1,
                bytes: Math.max(0, Number(e.bytes) || 0),
                colorHex: "",
                domain: "",
                imagePath: e.imagePath,
                pinned: Boolean(e.pinned),
                timestamp: Number(e.timestamp) || 0
            });
        } else if (typeof e.text === "string" && e.text.trim().length > 0) {
            var norm = normalizeEntry(e.text, e.mime, e.timestamp, Number(e.id) || (i + 1));
            if (!norm)
                continue;
            norm.pinned = Boolean(e.pinned);
            clean.push(norm);
        }
    }
    return JSON.stringify({
        version: 1,
        entries: clean
    });
}

function deserializeHistory(rawJson, maxEntries, imagesDir) {
    if (typeof rawJson !== "string" || rawJson.trim().length === 0)
        return [];
    var parsed;
    try {
        parsed = JSON.parse(rawJson);
    } catch (err) {
        return [];
    }
    var arr = Array.isArray(parsed) ? parsed : (parsed && Array.isArray(parsed.entries) ? parsed.entries : null);
    if (!arr)
        return [];
    var cap = typeof maxEntries === "number" && maxEntries > 0 ? maxEntries : MAX_ENTRIES;
    var pinned = [];
    var unpinned = [];
    var seenText = {};
    var seenImg = {};
    var nextFallbackId = 1;

    for (var i = 0; i < arr.length; i++) {
        var raw = arr[i];
        if (!raw || typeof raw !== "object")
            continue;
        if (isSensitiveMime(raw.mime))
            continue;

        var idNum = Number(raw.id);
        var entryId = isFinite(idNum) && idNum > 0 ? Math.floor(idNum) : nextFallbackId;
        if (entryId >= nextFallbackId)
            nextFallbackId = entryId + 1;

        var entry = null;
        if (raw.kind === "image") {
            if (typeof raw.imagePath !== "string" || !isSafeImagePath(raw.imagePath, imagesDir))
                continue;
            var normImgPath = raw.imagePath.trim();
            if (seenImg[normImgPath])
                continue;
            seenImg[normImgPath] = true;
            entry = normalizeImageEntry(normImgPath, raw.mime || "image/png", raw.timestamp, entryId, raw.bytes, imagesDir);
        } else if (typeof raw.text === "string" && raw.text.trim().length > 0) {
            entry = normalizeEntry(raw.text, raw.mime || "text/plain", raw.timestamp, entryId);
            if (!entry || seenText[entry.text])
                continue;
            seenText[entry.text] = true;
        }
        if (!entry)
            continue;
        if (raw.kind && VALID_ENTRY_KINDS[raw.kind] && entry.kind === "text" && raw.kind === "code")
            entry.kind = "code";
        entry.pinned = Boolean(raw.pinned);
        if (entry.pinned)
            pinned.push(entry);
        else
            unpinned.push(entry);
    }

    var remaining = Math.max(0, cap - pinned.length);
    if (unpinned.length > remaining)
        unpinned = unpinned.slice(0, remaining);
    return pinned.concat(unpinned);
}

function nextIdForEntries(entries) {
    var list = Array.isArray(entries) ? entries : [];
    var maxId = 0;
    for (var i = 0; i < list.length; i++) {
        var e = list[i];
        if (e && Number(e.id) > maxId)
            maxId = Number(e.id);
    }
    return maxId + 1;
}
