.pragma library

function isSafeSourceUrl(rawUrl) {
    if (typeof rawUrl !== "string" || rawUrl.length === 0)
        return false;
    if (/[\s\x00-\x1f\x7f\\]/.test(rawUrl))
        return false;
    if (!rawUrl.startsWith("https://"))
        return false;

    const rest = rawUrl.slice(8);
    const sepIdx = rest.search(/[/?#]/);
    const authority = sepIdx >= 0 ? rest.slice(0, sepIdx) : rest;
    if (!authority || authority.includes("@"))
        return false;

    const colonIdx = authority.indexOf(":");
    let host = authority;
    if (colonIdx >= 0) {
        host = authority.slice(0, colonIdx);
        const port = authority.slice(colonIdx + 1);
        if (!/^\d{1,5}$/.test(port))
            return false;
        const portNum = Number(port);
        if (portNum < 1 || portNum > 65535)
            return false;
    }

    if (!host || host.length > 253)
        return false;

    const hostRe = /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$/;
    return hostRe.test(host);
}

var thumbAllowedHosts = [
    "upload.wikimedia.org",
    "w.wallhaven.cc",
    "th.wallhaven.cc",
    "www.artic.edu",
    "images-assets.nasa.gov",
    "images.metmuseum.org"
];

function urlHost(rawUrl) {
    if (!isSafeSourceUrl(rawUrl))
        return "";
    var rest = rawUrl.slice(8);
    var sepIdx = rest.search(/[/?#]/);
    var authority = sepIdx >= 0 ? rest.slice(0, sepIdx) : rest;
    var colonIdx = authority.indexOf(":");
    return (colonIdx >= 0 ? authority.slice(0, colonIdx) : authority).toLowerCase();
}

function isAllowlistedThumbUrl(rawUrl) {
    var host = urlHost(rawUrl);
    return host !== "" && thumbAllowedHosts.indexOf(host) >= 0;
}

function accumulateWheelStep(accum, resetPhase, angleX, angleY, pixelX, pixelY) {
    let nextAccum = resetPhase ? 0 : Number(accum || 0);
    const raw = angleY !== 0
        ? angleY
        : (angleX !== 0 ? angleX
            : (pixelY !== 0 ? pixelY * 2 : pixelX * 2));
    if (raw === 0)
        return { accum: nextAccum, steps: 0 };
    if ((raw > 0 && nextAccum < 0) || (raw < 0 && nextAccum > 0))
        nextAccum = 0;
    nextAccum += raw;
    let steps = 0;
    while (Math.abs(nextAccum) >= 120) {
        steps += (nextAccum < 0 ? 1 : -1);
        nextAccum += nextAccum < 0 ? 120 : -120;
    }
    return { accum: nextAccum, steps: steps };
}
