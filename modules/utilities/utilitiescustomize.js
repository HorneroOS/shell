.pragma library

// Pure Utilities drawer card & quick-toggle customization helpers.

var CARD_CATALOG = {
    idleInhibit: { id: "idleInhibit", tab: "controls", label: "Keep awake", icon: "coffee" },
    nightLight: { id: "nightLight", tab: "controls", label: "Night light", icon: "moon" },
    record: { id: "record", tab: "controls", label: "Screen recorder", icon: "video" },
    toggles: { id: "toggles", tab: "controls", label: "Quick toggles", icon: "bolt" },
    quickCalc: { id: "quickCalc", tab: "tools", label: "Quick calc & units", icon: "calculator" },
    timerNotes: { id: "timerNotes", tab: "tools", label: "Timer & notes", icon: "clock" },
    quickWindow: { id: "quickWindow", tab: "window", label: "Focused window", icon: "app-window" }
};

var DEFAULT_CARD_ORDER = [
    "idleInhibit",
    "nightLight",
    "record",
    "toggles",
    "quickCalc",
    "timerNotes",
    "quickWindow"
];

var VALID_DENSITIES = ["normal", "compact", "collapsed"];

var TOGGLE_CATALOG = {
    wifi: { id: "wifi", label: "Wi-Fi", icon: "wifi" },
    bluetooth: { id: "bluetooth", label: "Bluetooth", icon: "bluetooth" },
    microphone: { id: "microphone", label: "Microphone", icon: "microphone" },
    networkSettings: { id: "networkSettings", label: "Network settings", icon: "settings" },
    gaming: { id: "gaming", label: "Gaming mode", icon: "device-gamepad" },
    dnd: { id: "dnd", label: "Do not disturb", icon: "bell-off" },
    vpn: { id: "vpn", label: "VPN", icon: "key" }
};

var DEFAULT_TOGGLE_ORDER = [
    "wifi",
    "bluetooth",
    "microphone",
    "networkSettings",
    "gaming",
    "dnd",
    "vpn"
];

var TAB_CATALOG = {
    controls: { id: "controls", label: "Controls" },
    tools: { id: "tools", label: "Tools" },
    window: { id: "window", label: "Window" }
};

var DEFAULT_TAB_ORDER = ["controls", "tools", "window"];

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

function orderedAllCards(cardOrder) {
    var custom = toArray(cardOrder);
    var out = [];
    for (var i = 0; i < custom.length; i++) {
        var id = custom[i];
        if (CARD_CATALOG[id] && out.indexOf(id) < 0)
            out.push(id);
    }
    for (var j = 0; j < DEFAULT_CARD_ORDER.length; j++) {
        if (out.indexOf(DEFAULT_CARD_ORDER[j]) < 0)
            out.push(DEFAULT_CARD_ORDER[j]);
    }
    return out;
}

function cardsForTab(tabId, cardOrder, hiddenCards) {
    var hidden = toArray(hiddenCards);
    return orderedAllCards(cardOrder).filter(function (id) {
        var info = CARD_CATALOG[id];
        return info && info.tab === tabId && hidden.indexOf(id) < 0;
    });
}

function hiddenCardIds(cardOrder, hiddenCards) {
    var hidden = toArray(hiddenCards);
    return orderedAllCards(cardOrder).filter(function (id) {
        return hidden.indexOf(id) >= 0;
    });
}

function moveCardInTab(cardOrder, hiddenCards, tabId, cardId, delta) {
    var all = orderedAllCards(cardOrder);
    var tabVisible = cardsForTab(tabId, cardOrder, hiddenCards);
    var idx = tabVisible.indexOf(cardId);
    if (idx < 0)
        return all;
    var target = idx + delta;
    if (target < 0 || target >= tabVisible.length)
        return all;
    var otherId = tabVisible[target];
    var a = all.indexOf(cardId);
    var b = all.indexOf(otherId);
    if (a < 0 || b < 0)
        return all;
    var tmp = all[a];
    all[a] = all[b];
    all[b] = tmp;
    return all;
}

function setCardHidden(hiddenCards, cardId, hidden) {
    var list = toArray(hiddenCards).filter(function (x) { return typeof x === "string"; });
    var idx = list.indexOf(cardId);
    if (hidden && idx < 0 && CARD_CATALOG[cardId])
        list.push(cardId);
    else if (!hidden && idx >= 0)
        list.splice(idx, 1);
    return list;
}

function densityFor(cardId, cardDensity) {
    var d = cardDensity && typeof cardDensity === "object" ? cardDensity[cardId] : null;
    return VALID_DENSITIES.indexOf(d) >= 0 ? d : "normal";
}

function nextDensity(current) {
    var idx = VALID_DENSITIES.indexOf(current);
    return VALID_DENSITIES[(idx + 1) % VALID_DENSITIES.length];
}

function setCardDensity(cardDensity, cardId, density) {
    var out = cloneObj(cardDensity);
    if (VALID_DENSITIES.indexOf(density) >= 0)
        out[cardId] = density;
    return out;
}

function toggleSpanFor(toggleId, toggleSpans) {
    var v = toggleSpans && typeof toggleSpans === "object" ? Number(toggleSpans[toggleId]) : 1;
    return v === 2 ? 2 : 1;
}

function setToggleSpan(toggleSpans, toggleId, span) {
    var out = cloneObj(toggleSpans);
    out[toggleId] = Number(span) === 2 ? 2 : 1;
    return out;
}

function orderedToggles(toggleOrder) {
    var custom = toArray(toggleOrder);
    var out = [];
    for (var i = 0; i < custom.length; i++) {
        var id = custom[i];
        if (TOGGLE_CATALOG[id] && out.indexOf(id) < 0)
            out.push(id);
    }
    for (var j = 0; j < DEFAULT_TOGGLE_ORDER.length; j++) {
        if (out.indexOf(DEFAULT_TOGGLE_ORDER[j]) < 0)
            out.push(DEFAULT_TOGGLE_ORDER[j]);
    }
    return out;
}

function visibleToggles(toggleOrder, hiddenToggles) {
    var hidden = toArray(hiddenToggles);
    return orderedToggles(toggleOrder).filter(function (id) {
        return hidden.indexOf(id) < 0;
    });
}

function hiddenToggleIds(toggleOrder, hiddenToggles) {
    var hidden = toArray(hiddenToggles);
    return orderedToggles(toggleOrder).filter(function (id) {
        return hidden.indexOf(id) >= 0;
    });
}

function moveToggle(toggleOrder, toggleId, delta) {
    var list = orderedToggles(toggleOrder);
    var idx = list.indexOf(toggleId);
    var target = idx + delta;
    if (idx < 0 || target < 0 || target >= list.length)
        return list;
    var item = list.splice(idx, 1)[0];
    list.splice(target, 0, item);
    return list;
}

function setToggleHidden(hiddenToggles, toggleId, hidden) {
    var list = toArray(hiddenToggles).filter(function (x) { return typeof x === "string"; });
    var idx = list.indexOf(toggleId);
    if (hidden && idx < 0 && TOGGLE_CATALOG[toggleId])
        list.push(toggleId);
    else if (!hidden && idx >= 0)
        list.splice(idx, 1);
    return list;
}

function orderedTabs(tabOrder) {
    var custom = toArray(tabOrder);
    var out = [];
    for (var i = 0; i < custom.length; i++) {
        var id = custom[i];
        if (TAB_CATALOG[id] && out.indexOf(id) < 0)
            out.push(id);
    }
    for (var j = 0; j < DEFAULT_TAB_ORDER.length; j++) {
        if (out.indexOf(DEFAULT_TAB_ORDER[j]) < 0)
            out.push(DEFAULT_TAB_ORDER[j]);
    }
    return out;
}

function visibleTabs(tabOrder, hiddenTabs) {
    var hidden = toArray(hiddenTabs);
    var all = orderedTabs(tabOrder);
    var kept = all.filter(function (id) {
        return hidden.indexOf(id) < 0;
    });
    return kept.length > 0 ? kept : [all[0] || "controls"];
}

function moveTab(tabOrder, tabId, delta) {
    var list = orderedTabs(tabOrder);
    var idx = list.indexOf(tabId);
    var target = idx + delta;
    if (idx < 0 || target < 0 || target >= list.length)
        return list;
    var item = list.splice(idx, 1)[0];
    list.splice(target, 0, item);
    return list;
}

function setTabHidden(tabOrder, hiddenTabs, tabId, hidden) {
    var list = toArray(hiddenTabs).filter(function (x) { return typeof x === "string" && !!TAB_CATALOG[x]; });
    var idx = list.indexOf(tabId);
    if (hidden) {
        var currentlyVisible = visibleTabs(tabOrder, list);
        if (currentlyVisible.length <= 1 && currentlyVisible.indexOf(tabId) >= 0)
            return list;
        if (idx < 0 && TAB_CATALOG[tabId])
            list.push(tabId);
    } else if (idx >= 0) {
        list.splice(idx, 1);
    }
    return list;
}

function hasCustomization(cardOrder, cardDensity, hiddenCards, toggleSpans, toggleOrder, hiddenToggles, tabOrder, hiddenTabs) {
    if (toArray(cardOrder).length > 0 || toArray(hiddenCards).length > 0)
        return true;
    if (cardDensity && typeof cardDensity === "object" && Object.keys(cardDensity).length > 0)
        return true;
    if (toggleSpans && typeof toggleSpans === "object" && Object.keys(toggleSpans).length > 0)
        return true;
    if (toArray(hiddenToggles).length > 0 || toArray(hiddenTabs).length > 0)
        return true;
    if (toggleOrder && JSON.stringify(orderedToggles(toggleOrder)) !== JSON.stringify(DEFAULT_TOGGLE_ORDER))
        return true;
    if (tabOrder && JSON.stringify(orderedTabs(tabOrder)) !== JSON.stringify(DEFAULT_TAB_ORDER))
        return true;
    return false;
}
