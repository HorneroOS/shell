.pragma library

// Pure model helpers for the native Visual Window Overview (HorneroOS/shell#737).
// Executed under Node in tests/test_overview.py and imported by OverviewWindow.qml.

function normalizeWindow(raw, idx) {
    const w = raw || {};
    const wsId = w.workspaceId !== undefined ? w.workspaceId : null;
    return {
        id: w.id !== undefined ? w.id : (w.address !== undefined ? w.address : String(idx)),
        address: String(w.address !== undefined ? w.address : (w.id !== undefined ? w.id : idx)),
        title: String(w.title || ""),
        appClass: String(w.appClass || w.app_id || ""),
        workspaceId: wsId,
        workspaceName: String(w.workspaceName !== undefined && w.workspaceName !== "" ? w.workspaceName : (wsId !== null ? String(wsId) : "?")),
        activated: w.activated === true,
        floating: w.floating === true,
        isNiri: w.isNiri === true,
        wayland: w.wayland !== undefined ? w.wayland : null
    };
}

function _workspaceSortKey(wsId, wsName) {
    if (typeof wsId === "number" && isFinite(wsId))
        return [0, wsId, String(wsName)];
    const parsed = parseInt(String(wsId || wsName), 10);
    if (!isNaN(parsed))
        return [0, parsed, String(wsName)];
    return [1, 0, String(wsName || wsId || "")];
}

function filterAndOrderWindows(windows, activeWsId, query) {
    const q = String(query || "").trim().toLowerCase();
    const normalized = [];
    const src = Array.isArray(windows) ? windows : [];
    for (let i = 0; i < src.length; i++) {
        const item = normalizeWindow(src[i], i);
        if (q.length > 0) {
            const hay = (item.title + "\n" + item.appClass + "\n" + item.workspaceName).toLowerCase();
            if (hay.indexOf(q) < 0)
                continue;
        }
        item._order = i;
        normalized.push(item);
    }

    normalized.sort((a, b) => {
        const aCurrent = activeWsId !== null && activeWsId !== undefined && a.workspaceId === activeWsId ? 0 : 1;
        const bCurrent = activeWsId !== null && activeWsId !== undefined && b.workspaceId === activeWsId ? 0 : 1;
        if (aCurrent !== bCurrent)
            return aCurrent - bCurrent;

        const ka = _workspaceSortKey(a.workspaceId, a.workspaceName);
        const kb = _workspaceSortKey(b.workspaceId, b.workspaceName);
        if (ka[0] !== kb[0])
            return ka[0] - kb[0];
        if (ka[1] !== kb[1])
            return ka[1] - kb[1];
        if (ka[2] !== kb[2])
            return ka[2] < kb[2] ? -1 : 1;

        if (a.activated !== b.activated)
            return a.activated ? -1 : 1;
        return a._order - b._order;
    });

    for (let i = 0; i < normalized.length; i++)
        delete normalized[i]._order;
    return normalized;
}

function gridColumns(count) {
    if (count <= 1)
        return 1;
    if (count <= 4)
        return 2;
    if (count <= 9)
        return 3;
    return 4;
}

function moveSelection(current, direction, count, columns) {
    if (count <= 0)
        return 0;
    const idx = Math.max(0, Math.min(current, count - 1));
    const cols = Math.max(1, columns || 1);
    if (direction === "left")
        return (idx - 1 + count) % count;
    if (direction === "right")
        return (idx + 1) % count;
    if (direction === "up") {
        const next = idx - cols;
        return next >= 0 ? next : Math.max(0, idx);
    }
    if (direction === "down") {
        const next = idx + cols;
        return next < count ? next : count - 1;
    }
    if (direction === "home")
        return 0;
    if (direction === "end")
        return count - 1;
    return idx;
}
