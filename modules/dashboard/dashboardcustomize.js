.pragma library

// Pure dashboard tile & tab customization helpers.
// Kept pure JS (no Qt singletons) so node unit tests and QML share one source of truth.

var TILE_CATALOG = {
    clock: { id: "clock", label: "Clock", icon: "clock", channel: "01" },
    station: { id: "station", label: "Station", icon: "user", channel: "02" },
    media: { id: "media", label: "Deck", icon: "music", channel: "03" },
    calendar: { id: "calendar", label: "Calendar", icon: "calendar", channel: "" },
    resources: { id: "resources", label: "Resources", icon: "gauge", channel: "04" },
    weather: { id: "weather", label: "Weather", icon: "cloud", channel: "05" }
};

var DEFAULT_ORDERS = {
    console: ["clock", "station", "media", "calendar", "resources", "weather"],
    classic: ["station", "clock", "weather", "calendar", "resources", "media"],
    compact: ["station", "clock", "weather", "calendar", "resources"]
};

var VALID_SPANS = ["compact", "standard", "wide"];

function toArray(v) {
    if (!v || typeof v !== "object" || typeof v.length !== "number")
        return [];
    return Array.prototype.slice.call(v);
}

function cloneObj(o) {
    var out = {};
    if (!o || typeof o !== "object")
        return out;
    var keys = Object.keys(o);
    for (var i = 0; i < keys.length; i++)
        out[keys[i]] = o[keys[i]];
    return out;
}

function normalizeComposition(comp) {
    return (comp === "console" || comp === "classic" || comp === "compact") ? comp : "console";
}

function defaultTileOrder(composition) {
    return DEFAULT_ORDERS[normalizeComposition(composition)].slice();
}

function allTileIds(composition) {
    var order = defaultTileOrder(composition);
    var all = Object.keys(TILE_CATALOG);
    for (var i = 0; i < all.length; i++) {
        if (order.indexOf(all[i]) < 0)
            order.push(all[i]);
    }
    return order;
}

function hasCustomTiles(tileOrder, hiddenTiles, tileSpans) {
    if (toArray(tileOrder).length > 0)
        return true;
    if (toArray(hiddenTiles).length > 0)
        return true;
    if (tileSpans && typeof tileSpans === "object" && Object.keys(tileSpans).length > 0)
        return true;
    return false;
}

function orderedTileIds(composition, tileOrder) {
    var comp = normalizeComposition(composition);
    var custom = toArray(tileOrder);
    var base = custom.length > 0 ? custom : defaultTileOrder(comp);
    var out = [];
    for (var i = 0; i < base.length; i++) {
        var id = base[i];
        if (TILE_CATALOG[id] && out.indexOf(id) < 0)
            out.push(id);
    }
    var defaults = defaultTileOrder(comp);
    for (var j = 0; j < defaults.length; j++) {
        if (out.indexOf(defaults[j]) < 0)
            out.push(defaults[j]);
    }
    // In compact composition without custom order, media is excluded unless explicitly ordered.
    if (custom.length > 0 && out.indexOf("media") < 0)
        out.push("media");
    return out;
}

function resolvedTileIds(composition, tileOrder, hiddenTiles) {
    var hidden = toArray(hiddenTiles);
    return orderedTileIds(composition, tileOrder).filter(function (id) {
        return hidden.indexOf(id) < 0;
    });
}

function hiddenTileIds(composition, tileOrder, hiddenTiles) {
    var hidden = toArray(hiddenTiles);
    return allTileIds(composition).filter(function (id) {
        return hidden.indexOf(id) >= 0;
    });
}

function defaultSpanFor(tileId, composition) {
    var comp = normalizeComposition(composition);
    if (comp === "console" && tileId === "weather")
        return "wide";
    if (comp === "classic" && (tileId === "resources" || tileId === "media"))
        return "wide";
    if (comp === "compact" && tileId === "resources")
        return "wide";
    return "standard";
}

function spanFor(tileId, tileSpans, composition) {
    var raw = tileSpans && typeof tileSpans === "object" ? tileSpans[tileId] : null;
    if (VALID_SPANS.indexOf(raw) >= 0)
        return raw;
    return defaultSpanFor(tileId, composition);
}

function columnSpanFor(span) {
    if (span === "wide")
        return 2;
    return 1;
}

function moveTile(tileOrder, composition, tileId, delta) {
    var list = orderedTileIds(composition, tileOrder);
    var idx = list.indexOf(tileId);
    if (idx < 0)
        return list;
    var target = idx + delta;
    if (target < 0 || target >= list.length)
        return list;
    var item = list.splice(idx, 1)[0];
    list.splice(target, 0, item);
    return list;
}

function moveTileTo(tileOrder, composition, fromId, toId) {
    var list = orderedTileIds(composition, tileOrder);
    var fromIdx = list.indexOf(fromId);
    var toIdx = list.indexOf(toId);
    if (fromIdx < 0 || toIdx < 0 || fromIdx === toIdx)
        return list;
    var item = list.splice(fromIdx, 1)[0];
    list.splice(toIdx, 0, item);
    return list;
}

function setTileHidden(hiddenTiles, tileId, hidden) {
    var list = toArray(hiddenTiles).filter(function (x) { return typeof x === "string"; });
    var idx = list.indexOf(tileId);
    if (hidden && idx < 0)
        list.push(tileId);
    else if (!hidden && idx >= 0)
        list.splice(idx, 1);
    return list;
}

function setTileSpan(tileSpans, tileId, span) {
    var out = cloneObj(tileSpans);
    if (VALID_SPANS.indexOf(span) >= 0)
        out[tileId] = span;
    return out;
}

// --- Tabs ---

function isProtectedTab(key) {
    return key === "dash" || key === "home";
}

function canonicalTabs(nativeTabs, extensionTabs, tailTabs) {
    var out = [];
    var seen = {};
    var lists = [toArray(nativeTabs), toArray(extensionTabs), toArray(tailTabs)];
    for (var l = 0; l < lists.length; l++) {
        for (var i = 0; i < lists[l].length; i++) {
            var item = lists[l][i];
            if (item && item.key && !seen[item.key]) {
                seen[item.key] = true;
                out.push(item);
            }
        }
    }
    return out;
}

function orderedTabs(nativeTabs, extensionTabs, tailTabs, tabOrder) {
    var canonical = canonicalTabs(nativeTabs, extensionTabs, tailTabs);
    var order = toArray(tabOrder);
    if (order.length === 0)
        return canonical;
    var byKey = {};
    for (var i = 0; i < canonical.length; i++)
        byKey[canonical[i].key] = canonical[i];
    var out = [];
    var used = {};
    for (var j = 0; j < order.length; j++) {
        var k = order[j];
        if (byKey[k] && !used[k]) {
            used[k] = true;
            out.push(byKey[k]);
        }
    }
    for (var m = 0; m < canonical.length; m++) {
        if (!used[canonical[m].key])
            out.push(canonical[m]);
    }
    return out;
}

function resolvedTabs(nativeTabs, extensionTabs, tailTabs, tabOrder, hiddenTabs) {
    var hidden = toArray(hiddenTabs);
    return orderedTabs(nativeTabs, extensionTabs, tailTabs, tabOrder).filter(function (item) {
        if (isProtectedTab(item.key))
            return true;
        return hidden.indexOf(item.key) < 0;
    });
}

function moveTab(allTabKeys, tabOrder, key, delta) {
    var keys = toArray(tabOrder).length > 0 ? orderedKeys(allTabKeys, tabOrder) : toArray(allTabKeys);
    var idx = keys.indexOf(key);
    if (idx < 0)
        return keys;
    var target = idx + delta;
    if (target < 0 || target >= keys.length)
        return keys;
    var item = keys.splice(idx, 1)[0];
    keys.splice(target, 0, item);
    return keys;
}

function orderedKeys(allTabKeys, tabOrder) {
    var all = toArray(allTabKeys);
    var order = toArray(tabOrder);
    var out = [];
    for (var i = 0; i < order.length; i++) {
        if (all.indexOf(order[i]) >= 0 && out.indexOf(order[i]) < 0)
            out.push(order[i]);
    }
    for (var j = 0; j < all.length; j++) {
        if (out.indexOf(all[j]) < 0)
            out.push(all[j]);
    }
    return out;
}

function setTabHidden(hiddenTabs, key, hidden) {
    if (isProtectedTab(key))
        return toArray(hiddenTabs);
    var list = toArray(hiddenTabs).filter(function (x) { return typeof x === "string" && !isProtectedTab(x); });
    var idx = list.indexOf(key);
    if (hidden && idx < 0)
        list.push(key);
    else if (!hidden && idx >= 0)
        list.splice(idx, 1);
    return list;
}
