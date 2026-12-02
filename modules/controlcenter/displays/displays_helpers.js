.pragma library

function shellQuote(value) {
    return `'${String(value ?? "").replace(/'/g, "'\\''")}'`;
}

function argvToShellCommand(argv) {
    const list = Array.isArray(argv) ? argv : [];
    return list.map(shellQuote).join(" ");
}

function niriTransformToInt(t) {
    if (typeof t === "number" && isFinite(t))
        return Math.max(0, Math.min(7, Math.round(t)));
    switch (String(t ?? "Normal").trim().toLowerCase()) {
    case "90":
    case "rotate90":
        return 1;
    case "180":
    case "rotate180":
        return 2;
    case "270":
    case "rotate270":
        return 3;
    case "flipped":
        return 4;
    case "flipped90":
    case "flipped-90":
        return 5;
    case "flipped180":
    case "flipped-180":
        return 6;
    case "flipped270":
    case "flipped-270":
        return 7;
    default:
        return 0;
    }
}

function intToNiriTransform(t) {
    const map = ["normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270"];
    const idx = Number(t);
    return (idx >= 0 && idx < map.length) ? map[idx] : "normal";
}

function formatNiriMode(m) {
    if (!m || !m.width || !m.height)
        return "";
    const raw = Number(m.refresh_rate);
    if (!isFinite(raw) || raw <= 0)
        return `${m.width}x${m.height}`;
    const hz = raw > 1000 ? raw / 1000 : raw;
    return `${m.width}x${m.height}@${hz.toFixed(3)}`;
}

function parseModeString(modeStr) {
    const match = String(modeStr ?? "").trim().match(/^(\d+)x(\d+)@([\d.]+)/);
    if (!match)
        return null;
    const width = parseInt(match[1], 10);
    const height = parseInt(match[2], 10);
    const hz = parseFloat(match[3]);
    if (!isFinite(width) || !isFinite(height) || !isFinite(hz) || width <= 0 || height <= 0)
        return null;
    return {
        "width": width,
        "height": height,
        "hz": hz,
        "key": `${width}x${height}`,
        "label": `${width}×${height}`,
        "raw": String(modeStr).trim()
    };
}

function groupAvailableModes(modes, currentW, currentH, currentHz) {
    const list = Array.isArray(modes) ? modes : [];
    const byRes = {};
    for (let i = 0; i < list.length; i++) {
        const parsed = parseModeString(list[i]);
        if (!parsed)
            continue;
        if (!byRes[parsed.key]) {
            byRes[parsed.key] = {
                "key": parsed.key,
                "label": parsed.label,
                "width": parsed.width,
                "height": parsed.height,
                "active": parsed.width === currentW && parsed.height === currentH,
                "rates": [],
                "_seenRates": {}
            };
        }
        const rateKey = parsed.hz.toFixed(3);
        const displayRateKey = parsed.hz.toFixed(2);
        const rateActive = parsed.width === currentW
            && parsed.height === currentH
            && isFinite(currentHz)
            && Math.abs(parsed.hz - currentHz) < 0.08;
        const existingRate = byRes[parsed.key]._seenRates[displayRateKey] ?? byRes[parsed.key]._seenRates[rateKey] ?? null;
        if (!existingRate) {
            const rateObj = {
                "hz": parsed.hz,
                "label": `${parsed.hz.toFixed(2)} Hz`,
                "modeStr": parsed.raw,
                "active": rateActive
            };
            byRes[parsed.key]._seenRates[rateKey] = rateObj;
            byRes[parsed.key]._seenRates[displayRateKey] = rateObj;
            byRes[parsed.key].rates.push(rateObj);
        } else if (rateActive) {
            existingRate.active = true;
            existingRate.modeStr = parsed.raw;
            existingRate.hz = parsed.hz;
        }
    }

    const resolutions = Object.keys(byRes).map(k => {
        const entry = byRes[k];
        entry.rates.sort((a, b) => b.hz - a.hz);
        return {
            "key": entry.key,
            "label": entry.label,
            "width": entry.width,
            "height": entry.height,
            "active": entry.active,
            "rates": entry.rates
        };
    });

    resolutions.sort((a, b) => ((b.width * b.height) - (a.width * a.height)) || (b.width - a.width));
    const activeGroup = resolutions.find(r => r.active) ?? resolutions[0] ?? null;
    return {
        "resolutions": resolutions,
        "activeResolutionKey": activeGroup ? activeGroup.key : ""
    };
}

function buildNiriRestoreArgv(snap) {
    const list = Array.isArray(snap) ? snap : [];
    const cmds = [];
    for (let i = 0; i < list.length; i++) {
        const m = list[i];
        const qName = shellQuote(m.name);
        if (m.disabled) {
            cmds.push(`niri msg output ${qName} off`);
            continue;
        }
        cmds.push(`niri msg output ${qName} on`);
        if (m.exactMode && String(m.exactMode).length > 0) {
            cmds.push(`niri msg output ${qName} mode ${shellQuote(m.exactMode)}`);
        } else if (m.width > 0 && m.height > 0 && isFinite(Number(m.refreshRate)) && Number(m.refreshRate) > 0) {
            cmds.push(`niri msg output ${qName} mode ${shellQuote(`${m.width}x${m.height}@${Number(m.refreshRate).toFixed(3)}`)}`);
        }
        cmds.push(`niri msg output ${qName} position set ${Math.round(Number(m.x ?? 0))} ${Math.round(Number(m.y ?? 0))}`);
        if (Number(m.scale) > 0)
            cmds.push(`niri msg output ${qName} scale ${Number(m.scale)}`);
        cmds.push(`niri msg output ${qName} transform ${intToNiriTransform(m.transform ?? 0)}`);
        if (m.vrrSupported) {
            let vMode = "off";
            if (m.vrrMode === "on-demand" || m.vrr === 2)
                vMode = "on-demand";
            else if (m.vrrMode === "on" || m.vrr === 1 || m.vrrEnabled === true)
                vMode = "on";
            cmds.push(`niri msg output ${qName} vrr ${vMode}`);
        }
    }
    return ["sh", "-c", cmds.join(" ; ")];
}

function buildHyprMonitorKeyword(m, all, vrrModeOverride) {
    if (m.disabled)
        return `keyword monitor ${m.name},disable`;
    const refresh = Number(m.refreshRate ?? 60).toFixed(2);
    const scaleVal = isFinite(Number(m.scale)) && Number(m.scale) > 0 ? Number(m.scale) : 1;
    let mirror = "";
    const list = Array.isArray(all) ? all : [];
    if (m.mirrorOf !== undefined && m.mirrorOf !== null && String(m.mirrorOf) !== "none" && String(m.mirrorOf) !== "") {
        const src = list.find(o => String(o.id) === String(m.mirrorOf) || o.name === String(m.mirrorOf));
        if (src)
            mirror = `,mirror,${src.name}`;
    }
    const transform = Number(m.transform ?? 0) !== 0 ? `,transform,${Number(m.transform)}` : "";
    let extras = "";
    if (m.tenBit === true || Number(m.bitdepth) === 10 || String(m.currentFormat ?? "").indexOf("2101010") !== -1)
        extras += ",bitdepth,10";
    if (m.colorManagementPreset !== undefined && String(m.colorManagementPreset) !== "")
        extras += `,cm,${String(m.colorManagementPreset)}`;
    if (m.sdrBrightness !== undefined && isFinite(Number(m.sdrBrightness)))
        extras += `,sdrbrightness,${Number(m.sdrBrightness).toFixed(2)}`;
    if (m.sdrSaturation !== undefined && isFinite(Number(m.sdrSaturation)))
        extras += `,sdrsaturation,${Number(m.sdrSaturation).toFixed(2)}`;
    if (vrrModeOverride !== undefined && vrrModeOverride !== null) {
        extras += `,vrr,${Number(vrrModeOverride)}`;
    } else if (m.vrrMode !== undefined && m.vrrMode !== null) {
        extras += `,vrr,${Number(m.vrrMode)}`;
    } else if (m.vrr !== undefined) {
        const vrrNum = typeof m.vrr === "number" ? Math.max(0, Math.min(2, Math.round(m.vrr))) : (m.vrr ? 1 : 0);
        extras += `,vrr,${vrrNum}`;
    }
    return `keyword monitor ${m.name},${m.width}x${m.height}@${refresh},${Math.round(Number(m.x ?? 0))}x${Math.round(Number(m.y ?? 0))},${scaleVal}${transform}${mirror}${extras}`;
}

function buildHyprRestoreArgv(snap, vrrModeMap) {
    const list = Array.isArray(snap) ? snap : [];
    const batch = list.map(m => {
        const override = vrrModeMap && m.name in vrrModeMap ? vrrModeMap[m.name] : undefined;
        return buildHyprMonitorKeyword(m, list, override);
    }).join(" ; ");
    return ["hyprctl", "--batch", batch];
}

function isInternalOutputName(name) {
    return /^(eDP|LVDS|DSI)/i.test(String(name ?? ""));
}

function logicalDimensions(width, height, scale, transform, roundUp) {
    const safeScale = Math.max(0.25, isFinite(Number(scale)) && Number(scale) > 0 ? Number(scale) : 1);
    const t = Math.round(Number(transform ?? 0));
    const rotated = (t % 2) === 1;
    const physW = Math.max(1, Number(width ?? 1920));
    const physH = Math.max(1, Number(height ?? 1080));
    const rawW = rotated ? physH : physW;
    const rawH = rotated ? physW : physH;
    const roundFn = roundUp ? Math.ceil : Math.round;
    return {
        "width": roundFn(rawW / safeScale),
        "height": roundFn(rawH / safeScale)
    };
}

function buildNiriArrangeCommands(outputs, mode) {
    const list = Array.isArray(outputs) ? outputs : [];
    if (mode === "mirror")
        return { "ok": false, "reason": "mirror_unsupported", "commands": [] };
    if (list.length === 0)
        return { "ok": false, "reason": "no_outputs", "commands": [] };

    const internal = list.find(o => isInternalOutputName(o.name)) ?? list[0];
    const externals = list.filter(o => o.name !== internal.name);
    const cmds = [];

    if (mode === "internal-only") {
        if (externals.length === 0)
            return { "ok": false, "reason": "single_output", "commands": [] };
        cmds.push(`niri msg output ${shellQuote(internal.name)} on`);
        cmds.push(`niri msg output ${shellQuote(internal.name)} position set 0 0`);
        for (let i = 0; i < externals.length; i++)
            cmds.push(`niri msg output ${shellQuote(externals[i].name)} off`);
        return { "ok": true, "commands": cmds };
    }

    if (mode === "external-only") {
        if (externals.length === 0)
            return { "ok": false, "reason": "no_external", "commands": [] };
        let curX = 0;
        for (let i = 0; i < externals.length; i++) {
            const ext = externals[i];
            const extLog = logicalDimensions(ext.width, ext.height, ext.scale, ext.transform, true);
            cmds.push(`niri msg output ${shellQuote(ext.name)} on`);
            cmds.push(`niri msg output ${shellQuote(ext.name)} position set ${Math.round(curX)} 0`);
            curX += Math.max(1, extLog.width);
        }
        cmds.push(`niri msg output ${shellQuote(internal.name)} off`);
        return { "ok": true, "commands": cmds };
    }

    if (list.length < 2)
        return { "ok": false, "reason": "need_two", "commands": [] };

    const ordered = [internal].concat(externals);
    for (let i = 0; i < ordered.length; i++)
        cmds.push(`niri msg output ${shellQuote(ordered[i].name)} on`);

    let curX = 0;
    let curY = 0;
    for (let i = 0; i < ordered.length; i++) {
        const o = ordered[i];
        const logDims = logicalDimensions(o.width, o.height, o.scale, o.transform, true);
        const w = Math.max(1, logDims.width);
        const h = Math.max(1, logDims.height);
        if (i === 0) {
            cmds.push(`niri msg output ${shellQuote(o.name)} position set 0 0`);
            if (mode === "extend-right")
                curX = w;
            else if (mode === "extend-below")
                curY = h;
            continue;
        }
        if (mode === "extend-right") {
            cmds.push(`niri msg output ${shellQuote(o.name)} position set ${curX} 0`);
            curX += w;
        } else if (mode === "extend-left") {
            curX -= w;
            cmds.push(`niri msg output ${shellQuote(o.name)} position set ${curX} 0`);
        } else if (mode === "extend-above") {
            curY -= h;
            cmds.push(`niri msg output ${shellQuote(o.name)} position set 0 ${curY}`);
        } else if (mode === "extend-below") {
            cmds.push(`niri msg output ${shellQuote(o.name)} position set 0 ${curY}`);
            curY += h;
        } else {
            return { "ok": false, "reason": "unknown_mode", "commands": [] };
        }
    }
    return { "ok": true, "commands": cmds };
}

function buildPrimaryShiftOutputs(outputs, primaryName) {
    const list = Array.isArray(outputs) ? outputs : [];
    const target = list.find(o => o.name === primaryName && !o.disabled);
    if (!target)
        return [];
    const dx = -Math.round(Number(target.x ?? 0));
    const dy = -Math.round(Number(target.y ?? 0));
    return list.filter(o => !o.disabled).map(o => ({
        "output": o,
        "x": Math.round(Number(o.x ?? 0)) + dx,
        "y": Math.round(Number(o.y ?? 0)) + dy
    }));
}

function slugifyProfileId(label, fallbackKey) {
    const base = String(label ?? "")
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, "-")
        .replace(/^-+|-+$/g, "");
    if (base.length > 0)
        return base.slice(0, 48);
    const fb = String(fallbackKey ?? "")
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, "-")
        .replace(/^-+|-+$/g, "");
    return fb.length > 0 ? `profile-${fb.slice(0, 32)}` : `profile-${Date.now()}`;
}
