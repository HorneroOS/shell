.pragma library

// Pure URL-building and query-parsing helpers for Launcher `?` Web Search.
// Zero network requests on keystroke: URLs are only opened on explicit Enter.

var ENGINES = [
    {
        id: "duckduckgo",
        name: "DuckDuckGo",
        aliases: ["ddg", "d"],
        urlTemplate: "https://duckduckgo.com/?q=%s",
        homeUrl: "https://duckduckgo.com/",
        icon: "world"
    },
    {
        id: "kagi",
        name: "Kagi",
        aliases: ["k", "kg"],
        urlTemplate: "https://kagi.com/search?q=%s",
        homeUrl: "https://kagi.com/",
        icon: "search"
    },
    {
        id: "brave",
        name: "Brave Search",
        aliases: ["br", "brave"],
        urlTemplate: "https://search.brave.com/search?q=%s",
        homeUrl: "https://search.brave.com/",
        icon: "shield"
    },
    {
        id: "google",
        name: "Google",
        aliases: ["g", "goog"],
        urlTemplate: "https://www.google.com/search?q=%s",
        homeUrl: "https://www.google.com/",
        icon: "compass"
    },
    {
        id: "wikipedia",
        name: "Wikipedia",
        aliases: ["w", "wiki", "wp"],
        urlTemplate: "https://en.wikipedia.org/w/index.php?search=%s",
        homeUrl: "https://en.wikipedia.org/",
        icon: "school"
    },
    {
        id: "archwiki",
        name: "ArchWiki",
        aliases: ["aw", "arch"],
        urlTemplate: "https://wiki.archlinux.org/index.php?search=%s",
        homeUrl: "https://wiki.archlinux.org/",
        icon: "terminal-2"
    },
    {
        id: "github",
        name: "GitHub",
        aliases: ["gh", "git"],
        urlTemplate: "https://github.com/search?q=%s",
        homeUrl: "https://github.com/",
        icon: "code"
    }
];

function findEngine(token, engines) {
    var list = Array.isArray(engines) && engines.length > 0 ? engines : ENGINES;
    var clean = String(token || "").trim().toLowerCase().replace(/^!/, "");
    if (!clean)
        return null;
    for (var i = 0; i < list.length; i++) {
        var eng = list[i];
        if (!eng)
            continue;
        if (String(eng.id || "").toLowerCase() === clean)
            return eng;
        if (Array.isArray(eng.aliases)) {
            for (var j = 0; j < eng.aliases.length; j++) {
                if (String(eng.aliases[j]).toLowerCase() === clean)
                    return eng;
            }
        }
    }
    return null;
}

function buildSearchUrl(engine, queryText) {
    if (!engine)
        return "";
    var q = String(queryText || "").trim();
    if (!q)
        return isSafeHttpUrl(engine.homeUrl) ? engine.homeUrl : "";
    var tpl = String(engine.urlTemplate || "");
    if (!tpl || tpl.indexOf("%s") === -1)
        return "";
    var built = tpl.replace("%s", encodeURIComponent(q));
    return isSafeHttpUrl(built) ? built : "";
}

function isSafeHttpUrl(url) {
    return typeof url === "string" && /^https?:\/\/[^\s]+$/i.test(url);
}

function parseQuery(rawText, defaultEngineId, engines) {
    var list = Array.isArray(engines) && engines.length > 0 ? engines : ENGINES;
    var text = String(rawText || "").trim();
    var preferred = findEngine(defaultEngineId, list) || list[0];
    var explicitEngine = null;
    var searchTerm = text;

    if (text.length > 0) {
        var spaceIdx = text.indexOf(" ");
        var firstToken = spaceIdx > 0 ? text.slice(0, spaceIdx) : text;
        var rest = spaceIdx > 0 ? text.slice(spaceIdx + 1).trim() : "";
        // Support `!gh query` or `gh: query` or `gh query` when rest is non-empty
        var bangMatch = firstToken.match(/^!([a-zA-Z0-9_-]+)$/) || firstToken.match(/^([a-zA-Z0-9_-]+):$/);
        if (bangMatch) {
            var matched = findEngine(bangMatch[1], list);
            if (matched) {
                explicitEngine = matched;
                searchTerm = rest;
            }
        } else if (spaceIdx > 0) {
            var tokenMatched = findEngine(firstToken, list);
            if (tokenMatched) {
                explicitEngine = tokenMatched;
                searchTerm = rest;
            }
        }
    }

    var primary = explicitEngine || preferred;
    var ordered = [primary];
    for (var i = 0; i < list.length; i++) {
        if (list[i] && list[i].id !== primary.id)
            ordered.push(list[i]);
    }

    return {
        primaryEngine: primary,
        searchTerm: searchTerm,
        explicitEngine: explicitEngine,
        engines: ordered
    };
}

function buildResults(rawText, defaultEngineId, engines) {
    var parsed = parseQuery(rawText, defaultEngineId, engines);
    var term = parsed.searchTerm;
    var out = [];

    for (var i = 0; i < parsed.engines.length; i++) {
        var eng = parsed.engines[i];
        var url = buildSearchUrl(eng, term);
        if (!url)
            continue;
        out.push({
            engineId: eng.id,
            engineName: eng.name,
            icon: eng.icon || "world",
            title: term.length > 0
                ? ("Search " + eng.name + ": " + term)
                : ("Search with " + eng.name),
            subtitle: term.length > 0 ? url : ("Type a query or press Enter to open " + eng.name),
            url: url,
            query: term
        });
    }
    return out;
}
