.pragma library

// Clean-room stream normalisers (Signal architecture, no third-party code).
// Pure functions so tests can exercise them with fake socket/output fixtures
// without a live compositor session. Unknown or malformed input yields empty
// results, never fabricated workspaces, windows or outputs.

function parseJson(text) {
    try {
        var value = JSON.parse(String(text || ""));
        return value && typeof value === "object" ? value : null;
    } catch (e) {
        return null;
    }
}

function asArray(value) {
    return value instanceof Array ? value : [];
}

// i3-ipc GET_WORKSPACES reply items:
// {id, name, num, output, visible, focused, urgent}
function normalizeI3Workspaces(reply) {
    return asArray(reply).filter(function (ws) {
        return ws && typeof ws === "object" && ws.name !== undefined;
    }).map(function (ws) {
        return {
            id: ws.id !== undefined ? ws.id : ws.num,
            name: String(ws.name),
            num: typeof ws.num === "number" ? ws.num : -1,
            output: String(ws.output || ""),
            focused: ws.focused === true,
            visible: ws.visible === true,
            urgent: ws.urgent === true
        };
    });
}

// i3-ipc GET_OUTPUTS reply items; the internal "__i3" output is dropped.
function normalizeI3Outputs(reply) {
    return asArray(reply).filter(function (out) {
        return out && typeof out === "object" && out.name && out.name !== "__i3";
    }).map(function (out) {
        var rect = out.rect && typeof out.rect === "object" ? out.rect : {};
        return {
            name: String(out.name),
            active: out.active === true,
            focused: out.focused === true,
            currentWorkspace: out.current_workspace ? String(out.current_workspace) : "",
            rect: {
                x: Number(rect.x || 0),
                y: Number(rect.y || 0),
                width: Number(rect.width || 0),
                height: Number(rect.height || 0)
            },
            scale: typeof out.scale === "number" ? out.scale : 1
        };
    });
}

// Walk an i3-ipc GET_TREE payload for the focused leaf window rect.
function focusedRectFromTree(node) {
    if (!node || typeof node !== "object")
        return null;
    if (node.focused === true && node.rect && typeof node.rect === "object"
            && (node.type === "con" || node.type === "floating_con")) {
        var props = node.window_properties && typeof node.window_properties === "object"
            ? node.window_properties : {};
        return {
            x: Number(node.rect.x || 0),
            y: Number(node.rect.y || 0),
            width: Number(node.rect.width || 0),
            height: Number(node.rect.height || 0),
            appId: String(node.app_id || props.class || ""),
            title: String(node.name || "")
        };
    }
    var children = asArray(node.nodes).concat(asArray(node.floating_nodes));
    for (var i = 0; i < children.length; i++) {
        var found = focusedRectFromTree(children[i]);
        if (found)
            return found;
    }
    return null;
}

// MangoWC `mmsg watch` JSON lines. Only recognised snapshot/delta shapes are
// normalised; any other line returns null so callers keep honest empty state.
function parseMangoLine(line) {
    var value = parseJson(line);
    if (!value)
        return null;
    if (value.monitors instanceof Array || value.outputs instanceof Array)
        return { kind: "monitors", monitors: normalizeMangoMonitors(value.monitors || value.outputs) };
    if (value.clients instanceof Array || value.windows instanceof Array)
        return { kind: "clients", clients: normalizeMangoClients(value.clients || value.windows) };
    if (value.tags instanceof Array)
        return { kind: "tags", tags: normalizeMangoTags(value.tags) };
    return null;
}

// Mango tags are 1-based; a tag is occupied when it holds any client and
// active when it is in the monitor's selected tag mask/set.
function normalizeMangoTags(tags) {
    return asArray(tags).filter(function (tag) {
        return tag && typeof tag === "object";
    }).map(function (tag, index) {
        return {
            id: tag.id !== undefined ? tag.id : index + 1,
            index: index + 1,
            active: tag.active === true || tag.focused === true || tag.selected === true,
            occupied: tag.occupied === true || Number(tag.clients || tag.numClients || 0) > 0,
            urgent: tag.urgent === true
        };
    });
}

function normalizeMangoMonitors(monitors) {
    return asArray(monitors).filter(function (mon) {
        return mon && typeof mon === "object";
    }).map(function (mon) {
        return {
            name: String(mon.name || mon.output || ""),
            focused: mon.focused === true || mon.active === true,
            tags: normalizeMangoTags(mon.tags || []),
            layout: String(mon.layout || "")
        };
    });
}

function normalizeMangoClients(clients) {
    return asArray(clients).filter(function (client) {
        return client && typeof client === "object";
    }).map(function (client) {
        var rect = client.rect && typeof client.rect === "object" ? client.rect : client.geometry || {};
        return {
            id: client.id !== undefined ? client.id : client.address,
            appId: String(client.app_id || client.appId || client.class || ""),
            title: String(client.title || client.name || ""),
            tagId: client.tag !== undefined ? client.tag : client.tagId,
            output: String(client.output || client.monitor || ""),
            focused: client.focused === true || client.activated === true,
            floating: client.floating === true,
            rect: {
                x: Number(rect.x || 0),
                y: Number(rect.y || 0),
                width: Number(rect.width || 0),
                height: Number(rect.height || 0)
            }
        };
    });
}

// labwc has no native workspace IPC in Quickshell 0.3.2 and no ext-workspace
// module, so there is deliberately no labwc stream normaliser here: the
// backend stays honestly unavailable instead of inventing workspace state.
