.pragma library

// Hyprland 0.57+ Lua config IPC expects `hl.dsp.*` expressions for `dispatch`.
// Translate legacy dispatcher strings at the Hypr.dispatch boundary when the
// running session uses Lua config, while keeping legacy syntax untouched on
// hyprlang sessions.

function luaQuote(value) {
    return '"' + String(value == null ? "" : value)
        .replace(/\\/g, "\\\\")
        .replace(/"/g, '\\"')
        .replace(/\n/g, "\\n")
        .replace(/\r/g, "\\r") + '"';
}

function toLuaDispatch(request) {
    var trimmed = String(request == null ? "" : request).trim();
    if (trimmed === "" || trimmed.indexOf("hl.") === 0)
        return trimmed;

    var spaceIdx = trimmed.search(/\s/);
    var cmd = spaceIdx === -1 ? trimmed : trimmed.slice(0, spaceIdx);
    var arg = spaceIdx === -1 ? "" : trimmed.slice(spaceIdx + 1).trim();

    if (cmd === "focuswindow")
        return arg ? "hl.dsp.focus({ window = " + luaQuote(arg) + " })" : trimmed;

    if (cmd === "closewindow")
        return arg ? "hl.dsp.window.close({ window = " + luaQuote(arg) + " })" : "hl.dsp.window.close()";

    if (cmd === "togglefloating")
        return arg
            ? 'hl.dsp.window.float({ action = "toggle", window = ' + luaQuote(arg) + " })"
            : 'hl.dsp.window.float({ action = "toggle" })';

    if (cmd === "pin")
        return arg ? "hl.dsp.window.pin({ window = " + luaQuote(arg) + " })" : "hl.dsp.window.pin()";

    if (cmd === "fullscreen") {
        if (!arg || arg === "0")
            return "hl.dsp.window.fullscreen()";
        var fsParts = arg.split(/\s+/);
        var mode = fsParts[0] === "1" ? "maximized" : "fullscreen";
        var fsFields = ["mode = " + luaQuote(mode)];
        if (fsParts.length > 1 && fsParts[1])
            fsFields.push("action = " + luaQuote(fsParts[1]));
        return "hl.dsp.window.fullscreen({ " + fsFields.join(", ") + " })";
    }

    if (cmd === "workspace")
        return arg ? "hl.dsp.focus({ workspace = " + luaQuote(arg) + " })" : trimmed;

    if (cmd === "togglespecialworkspace")
        return arg ? "hl.dsp.workspace.toggle_special(" + luaQuote(arg) + ")" : "hl.dsp.workspace.toggle_special()";

    if (cmd === "movetoworkspace") {
        var commaIdx = arg.indexOf(",");
        if (commaIdx === -1)
            return arg ? "hl.dsp.window.move({ workspace = " + luaQuote(arg) + " })" : trimmed;
        var ws = arg.slice(0, commaIdx).trim();
        var win = arg.slice(commaIdx + 1).trim();
        if (win)
            return "hl.dsp.window.move({ workspace = " + luaQuote(ws) + ", window = " + luaQuote(win) + " })";
        return "hl.dsp.window.move({ workspace = " + luaQuote(ws) + " })";
    }

    if (cmd === "dpms") {
        if (!arg)
            return trimmed;
        var dpmsParts = arg.split(/\s+/);
        var dpmsFields = ["action = " + luaQuote(dpmsParts[0])];
        if (dpmsParts.length > 1 && dpmsParts[1])
            dpmsFields.push("monitor = " + luaQuote(dpmsParts.slice(1).join(" ")));
        return "hl.dsp.dpms({ " + dpmsFields.join(", ") + " })";
    }

    if (cmd === "submap")
        return arg ? "hl.dsp.submap(" + luaQuote(arg) + ")" : trimmed;

    if (cmd === "exit")
        return "hl.dsp.exit()";

    return trimmed;
}
