.pragma library

// Extension store logic for Control Center › Extensions (competitive gap
// #4): what a catalogue row says before install, the horneroctl argv each
// lifecycle verb runs, how a failure code becomes guidance, and what an
// extension costs. Pure functions, run under node in
// tests/test_extension_store.py; ExtensionStore.qml and the pane supply
// the data. Nothing here runs plugin code or writes state.

// Lists arrive from QML models as list-likes (QVariantList), for which
// Array.isArray is false; accept anything with a numeric length.
function asArray(v) {
    if (Array.isArray(v))
        return v;
    if (v && typeof v === "object" && typeof v.length === "number")
        return Array.prototype.slice.call(v);
    return [];
}

function isList(v) {
    return Array.isArray(v) || (!!v && typeof v === "object" && typeof v.length === "number");
}

var CATALOGUE_SOURCE = "https://github.com/HorneroOS/plugins.git";

// Verbs the pane may run, with the argv shape horneroctl documents in
// hornero docs/PLUGIN_LIFECYCLE_JSON.md. Every mutating verb carries
// --yes: the pane's own two-step guard is the consent, the CLI flag
// records it.
var VERBS = ["install", "update", "rollback", "remove", "enable", "disable", "trust"];

function commandFor(verb, pluginId, revision) {
    if (VERBS.indexOf(verb) < 0 || !/^[a-z0-9][a-z0-9-]{0,47}$/.test(String(pluginId || "")) || /-$/.test(pluginId))
        return [];
    var argv = ["horneroctl", "--json", "plugin"];
    if (verb === "install" || verb === "update" || verb === "rollback") {
        argv.push("catalog", verb, pluginId);
        if (verb !== "rollback" && /^[0-9a-f]{40}([0-9a-f]{24})?$/.test(String(revision || "")))
            argv.push("--revision", revision);
    } else {
        argv.push(verb, pluginId);
    }
    argv.push("--yes");
    return argv;
}

// What the person sees while a verb runs. horneroctl does not stream
// progress, so the steps are the real ones it performs, in order, shown
// as one honest line with elapsed seconds (no invented percentage).
function progressText(verb, name, seconds, es, batchIndex, batchTotal) {
    var s = Math.max(0, Math.floor(seconds || 0));
    var steps = {
        "install": es ? "descargando el catálogo, verificando SHA-256, validando y copiando" : "fetching the catalogue, verifying SHA-256, validating, copying",
        "update": es ? "descargando el catálogo, verificando SHA-256, validando y guardando la versión anterior" : "fetching the catalogue, verifying SHA-256, validating, keeping the previous version",
        "rollback": es ? "validando la versión guardada y restaurándola" : "validating the kept version and restoring it",
        "remove": es ? "borrando los archivos y el recibo" : "deleting its files and receipt",
        "enable": es ? "revalidando el paquete" : "re-validating the package",
        "disable": es ? "actualizando el recibo" : "updating the receipt",
        "trust": es ? "calculando el hash del paquete" : "hashing the package"
    };
    var verbText = es
        ? { "install": "Instalando", "update": "Actualizando", "rollback": "Revirtiendo", "remove": "Quitando", "enable": "Activando", "disable": "Desactivando", "trust": "Confiando en" }
        : { "install": "Installing", "update": "Updating", "rollback": "Rolling back", "remove": "Removing", "enable": "Enabling", "disable": "Disabling", "trust": "Trusting" };
    var prefix = (typeof batchTotal === "number" && batchTotal > 1 && typeof batchIndex === "number" && batchIndex > 0)
        ? "(" + Math.floor(batchIndex) + "/" + Math.floor(batchTotal) + ") "
        : "";
    return prefix + (verbText[verb] || verb) + " " + name + "… " + (steps[verb] || "") + " · " + s + " s";
}

// Guidance per stable horneroctl error code (data.error). The CLI
// message is always shown too; this line says what to do next.
var GUIDANCE = {
    "catalogue-changed": ["The catalogue changed while you were reading it. Refresh it and review the new version.", "El catálogo cambió mientras lo leías. Actualizalo y revisá la versión nueva."],
    "catalogue-unavailable": ["The catalogue could not be fetched. Check the network and try Refresh catalogue.", "No se pudo descargar el catálogo. Revisá la red y probá Actualizar catálogo."],
    "hash-mismatch": ["The downloaded files do not match the catalogue hash, so nothing was changed.", "Los archivos descargados no coinciden con el hash del catálogo, así que no se cambió nada."],
    "validation-failed": ["The package failed the shell's contract check, so nothing changed.", "El paquete no pasó la verificación del shell, así que no cambió nada."],
    "already-installed": ["It is already installed. Remove it first to reinstall.", "Ya está instalada. Quitala primero para reinstalarla."],
    "not-installed": ["It is not installed any more. Reload the list.", "Ya no está instalada. Recargá la lista."],
    "locally-modified": ["Its files were changed on this machine. Trust the current files or remove and reinstall it.", "Sus archivos se cambiaron en esta máquina. Confiá en los actuales o quitala y reinstalala."],
    "not-catalogue-source": ["It was installed from another source, so the catalogue will not replace it.", "Se instaló desde otra fuente, así que el catálogo no la reemplaza."],
    "nothing-to-roll-back": ["There is no kept previous version to go back to.", "No hay una versión anterior guardada para volver."],
    "trust-required": ["Review its source, then use Trust… before enabling it.", "Revisá su código y usá Confiar… antes de activarla."],
    "not-in-catalogue": ["It is not in the official catalogue (any more).", "No está (o ya no está) en el catálogo oficial."],
    "unsafe-path": ["A symbolic link was found where Hornero keeps extensions; nothing was touched.", "Hay un enlace simbólico donde Hornero guarda extensiones; no se tocó nada."],
    "receipt-invalid": ["Its install receipt is damaged; nothing was touched.", "Su recibo de instalación está dañado; no se tocó nada."],
    "payload-missing": ["Its files are missing. Remove it and install it again.", "Faltan sus archivos. Quitala e instalala de nuevo."],
    "io-failed": ["A file could not be written. Check free space and permissions.", "No se pudo escribir un archivo. Revisá el espacio libre y los permisos."]
};

function guidance(code, es) {
    var g = GUIDANCE[String(code || "")];
    return g ? g[es ? 1 : 0] : "";
}

// Parse a horneroctl --json stdout. Never throws: an unparsable or empty
// output becomes a failure the pane can show.
function parseEnvelope(text, exitCode) {
    var env = null;
    try {
        env = JSON.parse(String(text || "").trim());
    } catch (e) {
        env = null;
    }
    if (!env || typeof env !== "object")
        return { ok: false, message: "horneroctl gave no JSON (exit " + exitCode + ").", code: "no-output", data: {} };
    var data = env.data && typeof env.data === "object" ? env.data : {};
    return {
        ok: env.ok === true && exitCode === 0,
        message: String(env.message || ""),
        code: env.ok === true ? "" : String(data.error || env.code || "failed"),
        data: data
    };
}

function _parseJsonArray(raw) {
    if (Array.isArray(raw))
        return raw;
    if (typeof raw !== "string" || raw.trim() === "")
        return [];
    try {
        var parsed = JSON.parse(raw);
        return Array.isArray(parsed) ? parsed : [];
    } catch (e) {
        return [];
    }
}

// Parse a horneroctl --json plugin composition stdout without throwing.
function parseComposition(text, exitCode) {
    var env = parseEnvelope(text, exitCode);
    var d = env.data || {};
    var profiles = _parseJsonArray(d.profiles);
    var plugins = _parseJsonArray(d.plugins);
    var editionProfiles = _parseJsonArray(d.edition_profiles);
    var optionalCapabilities = _parseJsonArray(d.optional_capabilities);
    var graphical = d.graphical === true || d.graphical === "true" || (d.graphical !== false && d.graphical !== "false" && profiles.length > 0);
    return {
        ok: env.ok,
        message: env.message,
        code: env.code,
        edition: String(d.edition || ""),
        editionSource: String(d.edition_source || ""),
        graphical: graphical,
        baseProfile: String(d.base_profile || ""),
        editionProfiles: editionProfiles,
        optionalCapabilities: optionalCapabilities,
        profiles: profiles,
        plugins: plugins,
        source: String(d.source || "")
    };
}

function localMetadata(catalogueEntry) {
    var e = catalogueEntry || {};
    var loc = e.local && typeof e.local === "object" ? e.local : {};
    return {
        installedVersion: String(loc.installed_version || e.installed_version || ""),
        enabled: loc.enabled === true,
        updateAvailable: loc.update_available === true || e.update_available === true,
        source: String(loc.source || ""),
        userDecision: String(loc.user_decision || e.user_decision || ""),
        scope: String(loc.scope || e.scope || ""),
        reauthRequired: loc.reauth_required === true || e.reauth_required === true
    };
}

// Local install state of a catalogue row, from the catalogue's own view
// (installed_version / update_available / local.user_decision)
// cross-checked with the installed list the shell discovered.
// Returns "available" | "update" | "installed" for backwards compatibility.
function rowState(catalogueEntry, installed) {
    var e = catalogueEntry || {};
    var loc = e.local && typeof e.local === "object" ? e.local : null;
    var decision = (installed && (installed.user_decision || installed.userDecision))
        || (loc && loc.user_decision)
        || e.user_decision || "";
    if (decision === "removed")
        return "available";
    if (installed && installed.installed === false)
        return "available";
    if (e.state !== "installed" && !installed)
        return "available";
    if (e.update_available === true || (loc && loc.update_available === true))
        return "update";
    return "installed";
}

// Detailed status for M2/M1.5 store surfaces:
// "removed" | "bad-signature" | "reauth-required" | "available" | "update" | "installed".
function entryStatus(catalogueEntry, installed) {
    var e = catalogueEntry || {};
    var loc = e.local && typeof e.local === "object" ? e.local : null;
    var decision = (installed && (installed.user_decision || installed.userDecision))
        || (loc && loc.user_decision)
        || e.user_decision || "";
    if (decision === "removed")
        return "removed";
    var trust = String((installed && installed.trust) || e.trust || "");
    if (trust === "bad-signature")
        return "bad-signature";
    var reauth = (installed && (installed.reauth_required === true || installed.reauthRequired === true))
        || (loc && loc.reauth_required === true)
        || e.reauth_required === true;
    if (reauth)
        return "reauth-required";
    return rowState(catalogueEntry, installed);
}

function updateText(catalogueEntry, es) {
    var e = catalogueEntry || {};
    if (e.update_available !== true)
        return "";
    var from = e.installed_version || "?";
    if (from === e.version)
        return es ? "Hay una revisión nueva de " + e.version + " en el catálogo" : "A new build of " + e.version + " is in the catalogue";
    return es ? "Actualización disponible: " + from + " → " + e.version : "Update available: " + from + " → " + e.version;
}

// Official installed extensions eligible for batch/auto update. Never selects
// user-removed, reauth-required, bad-signature, or non-official extensions.
function updatableEntries(catalogue, installedEntries) {
    var catList = asArray(catalogue);
    var instList = asArray(installedEntries);
    var instById = {};
    instList.forEach(function (item) {
        if (item && typeof item.id === "string" && item.id.length > 0)
            instById[item.id] = item;
    });
    return catList.filter(function (entry) {
        if (!entry || typeof entry.id !== "string" || entry.id.length === 0)
            return false;
        var inst = instById[entry.id] || null;
        if (entryStatus(entry, inst) !== "update")
            return false;
        var trust = String((inst && inst.trust) || entry.trust || "");
        if (trust !== "official")
            return false;
        return true;
    });
}

// Who vouches for the code, in words, from horneroctl's signer field and
// the trust state.
function signerText(entry, es) {
    var e = entry || {};
    var signer = String(e.signer || "");
    var trust = String(e.trust || "");
    if (signer.indexOf("official catalogue") >= 0 || (trust === "official" && !signer))
        return es ? "Firmado por: HorneroOS/plugins (catálogo oficial revisado, commit fijado y SHA-256)" : "Signed by: HorneroOS/plugins (reviewed official catalogue, pinned commit and SHA-256)";
    if (signer.indexOf("author key") === 0)
        return (es ? "Firmado por: clave del autor " : "Signed by: author key ") + signer.slice("author key".length).trim() + (es ? " (firma verificada)" : " (signature verified)");
    if (signer.indexOf("local trust") >= 0)
        return es ? "Confianza: la registraste vos para estos archivos exactos" : "Trust: recorded by you for these exact files";
    if (trust === "bad-signature")
        return es ? "Firma inválida: los archivos no coinciden con la firma" : "Bad signature: the files do not match their signature";
    return es ? "Nadie firmó este código" : "Nobody vouches for this code";
}

// Plain-language permission lines. Catalogue entries carry curated
// bilingual lines (HorneroOS/plugins catalog-permissions.json); installed
// entries without them get lines derived from the declarations.
function permissionLines(entry, es) {
    var e = entry || {};
    var lang = es ? "es" : "en";
    if (asArray(e.permissions).length > 0) {
        return asArray(e.permissions).filter(function (p) {
            return p && typeof p === "object" && typeof p[lang] === "string";
        }).map(function (p) {
            return { kind: String(p.kind || ""), value: String(p.value || ""), text: p[lang] };
        });
    }
    var caps = e.capabilities && typeof e.capabilities === "object" ? e.capabilities : {};
    var out = [];
    asArray(caps.processCommands).forEach(function (c) {
        out.push({ kind: "program", value: c, text: es ? "Puede ejecutar " + c + " como tu usuario." : "May run " + c + " as your user." });
    });
    asArray(caps.networkHosts).forEach(function (h) {
        out.push({ kind: "network", value: h, text: es ? "Puede conectarse a " + h + "." : "May contact " + h + "." });
    });
    asArray(caps.providers).forEach(function (d) {
        out.push({ kind: "data", value: d, text: es ? "Lee los datos compartidos \"" + d + "\" (solo lectura)." : "Reads the shared \"" + d + "\" data (read-only)." });
    });
    asArray(caps.actions).forEach(function (a) {
        var name = typeof a === "string" ? a : (a && a.id) || String(a);
        out.push({ kind: "action", value: name, text: es ? "Puede pedir la acción de sistema " + name + " (el intermediario la revisa)." : "May request the system action " + name + " (the broker checks it)." });
    });
    var keys = caps.settings && typeof caps.settings === "object" ? Object.keys(caps.settings).sort() : [];
    if (keys.length)
        out.push({ kind: "settings", value: keys.join(", "), text: es ? "Guarda solo su propia configuración (" + keys.join(", ") + ")." : "Stores only its own settings (" + keys.join(", ") + ")." });
    return out;
}

function hasProgramsOrNetwork(entry) {
    return permissionLines(entry, false).some(function (l) {
        return l.kind === "program" || l.kind === "network";
    });
}

// Measured cost of one extension. What the shell can honestly measure:
// the load time of its entrypoint (Plugins service) and the PluginKit
// cost of the shared data domains it declares (Providers.cost: mean JS
// handling time per sample, sampling period, subscriber count). Per
// extension CPU and memory are NOT measurable: every extension runs in
// the one shell process, so those are reported as not measured, never
// estimated. corePercent is the share of one core the domain sampling
// costs, split evenly across the extensions that lease it.
function costSummary(entry, telemetry) {
    var e = entry || {};
    var t = telemetry && typeof telemetry === "object" ? telemetry : {};
    var caps = e.capabilities && typeof e.capabilities === "object" ? e.capabilities : {};
    var domains = asArray(caps.providers);
    var providers = domains.map(function (d) {
        var c = t[d] || {};
        var interval = typeof c.intervalMs === "number" ? c.intervalMs : -1;
        var mean = typeof c.meanMs === "number" ? c.meanMs : 0;
        var leases = typeof c.leases === "number" && c.leases > 0 ? c.leases : 1;
        var samples = typeof c.samples === "number" ? c.samples : 0;
        var measured = interval > 0 && samples > 0;
        return {
            domain: d,
            intervalMs: interval,
            meanMs: mean,
            leases: leases,
            samples: samples,
            measured: measured,
            corePercent: measured ? (mean / interval) * 100 / leases : null
        };
    });
    var total = 0;
    var any = false;
    providers.forEach(function (p) {
        if (p.corePercent !== null) {
            total += p.corePercent;
            any = true;
        }
    });
    return {
        loadMs: typeof e.loadMs === "number" && e.loadMs >= 0 ? e.loadMs : null,
        providers: providers,
        corePercent: any ? total : null,
        memory: null
    };
}

function formatPercent(value) {
    if (value === null || value === undefined)
        return "";
    if (value < 0.01)
        return "<0.01%";
    return (Math.round(value * 100) / 100) + "%";
}

function costText(entry, telemetry, es) {
    var c = costSummary(entry, telemetry);
    var parts = [];
    parts.push(c.loadMs !== null
        ? (es ? "Carga: " + c.loadMs + " ms" : "Load: " + c.loadMs + " ms")
        : (es ? "Carga: sin medir (no está cargada)" : "Load: not measured (not loaded)"));
    if (c.providers.length === 0)
        parts.push(es ? "Datos compartidos: ninguno" : "Shared data: none");
    else
        parts.push(c.providers.map(function (p) {
            if (!p.measured)
                return p.domain + (es ? ": por evento o sin muestras todavía" : ": event-driven or no samples yet");
            return p.domain + ": " + formatPercent(p.corePercent) + (es ? " de un núcleo" : " of a core") + " (" + Math.round(p.intervalMs / 100) / 10 + " s, " + p.meanMs + " ms" + (p.leases > 1 ? (es ? ", compartido entre " : ", shared by ") + p.leases : "") + ")";
        }).join(" · "));
    parts.push(es ? "CPU y memoria propias: no se miden por extensión (todas corren en el proceso del shell)" : "Own CPU and memory: not measured per extension (all run inside the shell process)");
    return parts.join("\n");
}

var DEFAULT_SYSTEM_PLUGIN_ROOTS = ["/usr/share/hornero/plugins", "/usr/local/share/hornero/plugins"];
var SCREENSHOT_IMAGE_EXT = /\.(?:png|jpg|jpeg|webp)$/i;

function _fileUrl(path) {
    return "file://" + String(path).split("/").map(function (seg) { return encodeURIComponent(seg); }).join("/");
}

function _validPluginId(id) {
    return typeof id === "string" && id.length > 0 && id !== "." && id !== ".."
        && id.indexOf("/") < 0 && id.indexOf("\\") < 0 && id.indexOf("..") < 0
        && !/[%#?\s\u0000-\u001f\u007f]/.test(id);
}

function _isCanonicalAbsPath(path) {
    if (typeof path !== "string" || path.length <= 1 || path.charAt(0) !== "/" || path.charAt(path.length - 1) === "/")
        return false;
    if (path.indexOf("\\") >= 0 || path.indexOf("//") >= 0 || /[%#?\t\n\r\f\v\u0000-\u001f\u007f]/.test(path))
        return false;
    var segments = path.split("/");
    for (var i = 1; i < segments.length; i++) {
        if (segments[i] === "." || segments[i] === "..")
            return false;
    }
    return true;
}

function _hasAllowedImageExtension(path) {
    if (typeof path !== "string" || !SCREENSHOT_IMAGE_EXT.test(path))
        return false;
    var lastSlash = path.lastIndexOf("/");
    var base = lastSlash >= 0 ? path.slice(lastSlash + 1) : path;
    return base.replace(SCREENSHOT_IMAGE_EXT, "").length > 0;
}

function _isSafeScreenshotRelPath(path) {
    if (typeof path !== "string" || path === "" || path.length > 240)
        return false;
    if (path.charAt(0) === "/" || path.charAt(path.length - 1) === "/")
        return false;
    if (!/^[A-Za-z0-9._ \/-]+$/.test(path) || path.indexOf("//") >= 0)
        return false;
    var segments = path.split("/");
    for (var i = 0; i < segments.length; i++) {
        if (segments[i] === "" || segments[i] === "." || segments[i] === "..")
            return false;
    }
    return _hasAllowedImageExtension(path);
}

function _isSafeScreenshotFile(filePath) {
    return _isCanonicalAbsPath(filePath) && _hasAllowedImageExtension(filePath);
}

function _normalizedSystemRoots(allowedSystemRoots) {
    var list = isList(allowedSystemRoots) ? asArray(allowedSystemRoots) : DEFAULT_SYSTEM_PLUGIN_ROOTS;
    var out = [];
    for (var i = 0; i < list.length; i++) {
        var r = list[i];
        if (typeof r !== "string" || r === "")
            continue;
        var clean = r.length > 1 ? r.replace(/\/+$/, "") : r;
        if (_isCanonicalAbsPath(clean) && out.indexOf(clean) < 0)
            out.push(clean);
    }
    return out;
}

function _isAllowedSystemPayloadPath(candidate, pluginId, allowedSystemRoots) {
    if (!_validPluginId(pluginId) || !_isCanonicalAbsPath(candidate))
        return false;
    var roots = _normalizedSystemRoots(allowedSystemRoots);
    for (var i = 0; i < roots.length; i++) {
        if (candidate === roots[i] + "/store/" + pluginId)
            return true;
    }
    return false;
}

function _confinedPayloadPath(candidate, pluginId, allowedBaseDir, allowedSystemRoots) {
    if (!_validPluginId(pluginId) || !_isCanonicalAbsPath(candidate))
        return "";
    if (_isCanonicalAbsPath(allowedBaseDir) && candidate === allowedBaseDir + "/" + pluginId)
        return candidate;
    if (_isAllowedSystemPayloadPath(candidate, pluginId, allowedSystemRoots))
        return candidate;
    return "";
}

// Screenshots for a catalogue row: local files horneroctl hash-verified
// and cached (screenshot_files), or packaged previews of an installed
// copy (supporting per-entry payloadDir resolver, path map, direct
// system payload path, or legacy pluginsDir). Never a remote URL.
function screenshotSources(catalogueEntry, pluginsDirOrResolver, installed, allowedSystemRootsOrOptions, allowedBaseDir) {
    var e = catalogueEntry || {};
    var out = [];
    asArray(e.screenshot_files).forEach(function (s) {
        if (s && _isSafeScreenshotFile(s.file))
            out.push({ source: _fileUrl(s.file), alt: String(s.alt || e.name || e.id || "") });
    });
    var allowedSystemRoots = undefined;
    var explicitUserRoot = "";
    if (isList(allowedSystemRootsOrOptions)) {
        allowedSystemRoots = allowedSystemRootsOrOptions;
        if (_isCanonicalAbsPath(allowedBaseDir))
            explicitUserRoot = allowedBaseDir;
    } else if (allowedSystemRootsOrOptions && typeof allowedSystemRootsOrOptions === "object") {
        if (allowedSystemRootsOrOptions.systemRoots !== undefined && allowedSystemRootsOrOptions.systemRoots !== null)
            allowedSystemRoots = allowedSystemRootsOrOptions.systemRoots;
        var rawUserRoot = allowedSystemRootsOrOptions.userRoot !== undefined
            ? allowedSystemRootsOrOptions.userRoot
            : (allowedSystemRootsOrOptions.allowedBaseDir !== undefined ? allowedSystemRootsOrOptions.allowedBaseDir : allowedBaseDir);
        if (_isCanonicalAbsPath(rawUserRoot))
            explicitUserRoot = rawUserRoot;
    } else if (_isCanonicalAbsPath(allowedBaseDir)) {
        explicitUserRoot = allowedBaseDir;
    }
    var decision = (installed && typeof installed === "object" && (installed.user_decision || installed.userDecision))
        || (e.local && e.local.user_decision) || "";
    var isInstalled = !!installed && decision !== "removed" && (typeof installed !== "object" || installed.installed !== false);
    if (out.length === 0 && isInstalled && _validPluginId(e.id) && e.marketplace && isList(e.marketplace.screenshots)) {
        var baseDir = "";
        if (typeof pluginsDirOrResolver === "function") {
            var rawResolved = pluginsDirOrResolver(e.id);
            var resolved = typeof rawResolved === "string" ? rawResolved : "";
            baseDir = _confinedPayloadPath(resolved, e.id, explicitUserRoot, allowedSystemRoots);
        } else if (pluginsDirOrResolver && typeof pluginsDirOrResolver === "object") {
            var rawMapped = Object.prototype.hasOwnProperty.call(pluginsDirOrResolver, e.id) ? pluginsDirOrResolver[e.id] : "";
            var mapped = typeof rawMapped === "string" ? rawMapped : "";
            baseDir = _confinedPayloadPath(mapped, e.id, explicitUserRoot, allowedSystemRoots);
        } else if (typeof pluginsDirOrResolver === "string" && pluginsDirOrResolver !== "") {
            if (_isAllowedSystemPayloadPath(pluginsDirOrResolver, e.id, allowedSystemRoots)) {
                baseDir = pluginsDirOrResolver;
            } else if (_isCanonicalAbsPath(pluginsDirOrResolver)) {
                var fromEntry = _confinedPayloadPath(installed && installed.path, e.id, pluginsDirOrResolver, allowedSystemRoots)
                    || _confinedPayloadPath(e.path, e.id, pluginsDirOrResolver, allowedSystemRoots)
                    || _confinedPayloadPath(e.local && e.local.path, e.id, pluginsDirOrResolver, allowedSystemRoots);
                baseDir = fromEntry || (pluginsDirOrResolver + "/" + e.id);
            }
        }
        if (baseDir !== "") {
            asArray(e.marketplace.screenshots).forEach(function (s) {
                if (s && _isSafeScreenshotRelPath(s.path))
                    out.push({ source: _fileUrl(baseDir + "/" + s.path), alt: String(s.alt || e.name || e.id || "") });
            });
        }
    }
    return out;
}

function changelog(entry, limit) {
    var m = entry && entry.marketplace && typeof entry.marketplace === "object" ? entry.marketplace : null;
    if (!m || !isList(m.changelog))
        return [];
    return asArray(m.changelog).filter(function (c) {
        return c && typeof c.version === "string" && typeof c.notes === "string";
    }).slice(0, limit > 0 ? limit : 20);
}

// The consent text shown by the first step of a guarded verb. Install
// and update copy code; enable runs it. Each states exactly that.
function consentText(verb, entry, es) {
    var name = (entry && (entry.name || entry.id)) || "";
    switch (verb) {
    case "install":
        return es
            ? "Instalar " + name + " copia archivos verificados por hash y no los ejecuta. Va a quedar desactivada hasta que la actives; al activarla corre como tu usuario, sin sandbox."
            : "Installing " + name + " copies hash-verified files and does not run them. It stays off until you enable it; once enabled it runs as your user, with no sandbox.";
    case "update":
        return es
            ? "Actualizar reemplaza los archivos de " + name + " por la versión del catálogo y guarda la actual para poder revertir. Si estaba activada, sigue activada."
            : "Updating replaces " + name + "'s files with the catalogue version and keeps the current one so you can roll back. If it was on, it stays on.";
    case "update-all": {
        var count = entry && typeof entry.count === "number" ? Math.max(0, Math.floor(entry.count)) : 0;
        return es
            ? "Actualizar todas (" + count + ") reemplaza cada extensión oficial por la versión verificada por SHA-256 del catálogo y guarda la anterior para revertir. Las activadas siguen activadas y las apagadas siguen apagadas."
            : "Updating all (" + count + ") replaces each official extension with its SHA-256 verified catalogue version and keeps the previous one so you can roll back. Enabled extensions stay on; disabled ones stay off.";
    }
    case "rollback":
        return es
            ? "Revertir restaura la versión guardada de " + name + " y descarta la actual."
            : "Rolling back restores the kept version of " + name + " and discards the current one.";
    case "remove":
        return es
            ? "Quitar borra los archivos, el recibo y la copia para revertir de " + name + ". Su configuración queda guardada por si la reinstalás."
            : "Removing deletes " + name + "'s files, receipt and rollback copy. Its settings are kept in case you reinstall it.";
    case "enable":
        return es
            ? "Activar ejecuta el código de " + name + " como tu usuario, sin sandbox. Activá solo extensiones cuyo código revisaste."
            : "Enabling runs " + name + "'s code as your user, with no sandbox. Only enable extensions whose source you have read.";
    case "trust":
        return es
            ? "Confiar registra el hash de estos archivos exactos de " + name + ". No la activa; si los archivos cambian, se te vuelve a preguntar."
            : "Trusting records the hash of " + name + "'s exact current files. It does not enable it; if the files change, you are asked again.";
    }
    return "";
}

// Short store lines in both languages (the shell has no translation
// catalogue yet; the store follows plugins.storeLanguage).
var UI = {
    "installed": ["Installed", "Instalada"],
    "available": ["Available", "Disponible"],
    "load": ["Load %1 ms", "Carga %1 ms"],
    "declares": ["What it declares it uses (not enforced):", "Lo que declara usar (no se hace cumplir):"],
    "declaresNothing": ["Declares no programs, network hosts or shared data.", "No declara programas, red ni datos compartidos."],
    "beforeInstall": ["Before you install %1", "Antes de instalar %1"],
    "checkDeclared": ["Check the programs and hosts it declares above: once enabled it can use them.", "Revisá arriba los programas y hosts que declara: cuando la actives podrá usarlos."],
    "installedOff": ["Installed and off — enable it in the list above", "Instalada y apagada: activala en la lista de arriba"]
};

function t(key, es, arg) {
    var pair = UI[key];
    var text = pair ? pair[es ? 1 : 0] : key;
    return arg === undefined ? text : text.replace("%1", String(arg));
}
