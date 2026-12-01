.pragma library

// Clean-room detection helpers (Signal architecture, no third-party code).
// Pure functions so tests can exercise them with fake socket fixtures.

function commToBackend(comm) {
    var name = String(comm || "").trim().toLowerCase();
    if (name === "hyprland")
        return "hyprland";
    if (name === "niri")
        return "niri";
    if (name === "mango" || name === "mangowc")
        return "mango";
    if (name === "sway")
        return "sway";
    if (name === "scroll")
        return "scroll";
    if (name === "miracle-wm" || name === "miracle")
        return "miracle";
    if (name === "labwc")
        return "labwc";
    return "unknown";
}

function backendFromSocketPath(socketPath) {
    var path = String(socketPath || "");
    if (path.indexOf("/hypr/") !== -1 || path.indexOf(".socket.sock") !== -1 && path.indexOf("hypr") !== -1)
        return "hyprland";
    if (path.indexOf("niri") !== -1 && path.indexOf(".sock") !== -1)
        return "niri";
    if (path.indexOf("mango") !== -1)
        return "mango";
    if (path.indexOf("scroll") !== -1 && path.indexOf("ipc") !== -1)
        return "scroll";
    if (path.indexOf("miracle") !== -1)
        return "miracle";
    if (path.indexOf("sway-ipc") !== -1 || path.indexOf("i3-ipc") !== -1)
        return "sway";
    return "unknown";
}

// Parse /proc/net/unix text. Lines: Num RefCount Protocol Flags Type St Inode Path
function parseProcNetUnix(text, socketOwnerByInode) {
    var owners = socketOwnerByInode || {};
    var results = [];
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; i++) {
        var parts = lines[i].trim().split(/\s+/);
        if (parts.length < 8)
            continue;
        var inode = parts[6];
        var path = parts.slice(7).join(" ");
        if (!path || path.charAt(0) !== "/")
            continue;
        var backend = "unknown";
        if (owners[inode])
            backend = commToBackend(owners[inode]);
        if (backend === "unknown")
            backend = backendFromSocketPath(path);
        if (backend !== "unknown")
            results.push({ backendId: backend, socket: path, inode: inode });
    }
    return results;
}

function socketOwnerBackend(procNetUnixText, waylandSocketPath, socketOwnerByInode) {
    var entries = parseProcNetUnix(procNetUnixText, socketOwnerByInode);
    for (var i = 0; i < entries.length; i++) {
        if (entries[i].socket === waylandSocketPath)
            return entries[i].backendId;
    }
    return entries.length ? entries[0].backendId : "unknown";
}

// Liveness-verified env fallback, blueprint priority. `live` maps var->bool
// (already proven with test -S / ps comm check by the caller, never assumed).
function envFallback(env, live, desktop) {
    env = env || {};
    live = live || {};
    desktop = String(desktop || "").toLowerCase();
    if (env.MANGO_INSTANCE_SIGNATURE && live.MANGO_INSTANCE_SIGNATURE)
        return "mango";
    if (env.NIRI_SOCKET && live.NIRI_SOCKET)
        return "niri";
    if (env.SCROLLSOCK && live.SCROLLSOCK)
        return "scroll";
    if (env.MIRACLESOCK && live.MIRACLESOCK)
        return "miracle";
    if (env.SWAYSOCK && live.SWAYSOCK) {
        if (desktop.indexOf("scroll") !== -1)
            return "scroll";
        if (desktop.indexOf("miracle") !== -1)
            return "miracle";
        return "sway";
    }
    if (env.LABWC_PID && live.LABWC_PID)
        return "labwc";
    if (env.HYPRLAND_INSTANCE_SIGNATURE && live.HYPRLAND_INSTANCE_SIGNATURE)
        return "hyprland";
    return "unknown";
}

function detectBackend(input) {
    input = input || {};
    var bySocket = socketOwnerBackend(input.procNetUnix || "", input.waylandSocketPath || "", input.socketOwnerByInode || {});
    if (bySocket !== "unknown")
        return { backendId: bySocket, source: "socket-owner" };
    var byEnv = envFallback(input.env || {}, input.live || {}, input.desktop || "");
    if (byEnv !== "unknown")
        return { backendId: byEnv, source: "env-live" };
    return { backendId: "unknown", source: "none" };
}
