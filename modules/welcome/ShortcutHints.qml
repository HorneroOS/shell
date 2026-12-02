pragma Singleton

import qs.utils
import qs.services
import Quickshell
import Quickshell.Io
import QtQuick

// Shortcut badge resolver for the Welcome Center. Reads the generated
// manifest `$XDG_DATA_HOME/hornero/shortcuts.json` (owned by
// HorneroOS/config scripts/generate-shortcuts.py, installed by
// materialize.sh; schemaVersion 1) and exposes each curated entry as a
// human-readable badge ("SUPER + SHIFT + 1").
//
// Rules:
// - Unknown ids, a missing file, or malformed content resolve to "" and
//   the card renders NO badge — never a wrong shortcut.
// - When one id has several bindings, the first manifest entry wins. The
//   generator emits deterministic sorted output, so this is stable.
// - `curatedIds` is the single source of truth: Welcome pages must only
//   reference ids listed here (enforced by tests/test_welcome_content.py).
Singleton {
    id: root

    readonly property var curatedIds: [
        "exec-launcher",
        "ipc-dashboard-toggle",
        "scrolloverview-overview:toggle",
        "app-terminalemulator",
        "exec-terminal-file",
        "workspace:1",
        "movetoworkspace:1",
        "togglespecialworkspace:magic",
        "exec-screenshooter",
        "exec-clipboard",
        "exec-power-menu",
        "ipc-lock-lock",
        "exec-keyboard-help"
    ]

    property var badges: ({})
    // Full entry list for the Shortcuts reference page: every valid
    // global binding as { id, dispatcher, args, mods, key }. Badges stay
    // the curated first-wins view; entries feed the filterable cheatsheet.
    property var entries: []
    property bool ready: false
    // True when the entries come from the live compositor instead of the
    // packaged manifest (first run before materialize has written it).
    property bool live: false

    readonly property string manifestPath: `${Paths.data}/shortcuts.json`

    function badge(id: string): string {
        const label = root.badges[(id ?? "").toString()];
        return label !== undefined ? label : "";
    }

    function has(id: string): bool {
        return root.badge(id) !== "";
    }

    // Tolerant parse mirroring the generator contract: any structural
    // problem (not JSON, wrong schemaVersion, entries not an array,
    // entries missing id/mods/key) yields an empty map without errors.
    function parse(text: string): void {
        const out = {};
        const all = [];
        try {
            const o = JSON.parse(text);
            if (o !== null && typeof o === "object" && !Array.isArray(o) && o.schemaVersion === 1 && Array.isArray(o.entries)) {
                for (const e of o.entries) {
                    if (e === null || typeof e !== "object" || Array.isArray(e))
                        continue;
                    if (typeof e.id !== "string" || e.id === "" || !Array.isArray(e.mods) || typeof e.key !== "string" || e.key === "")
                        continue;
                    const parts = [];
                    for (const m of e.mods) {
                        if (typeof m === "string" && m !== "")
                            parts.push(m);
                    }
                    parts.push(e.key);
                    if (out[e.id] === undefined)
                        out[e.id] = parts.join(" + ");
                    if (typeof e.submap === "string" && e.submap !== "")
                        continue;
                    all.push({ id: e.id, dispatcher: typeof e.dispatcher === "string" ? e.dispatcher : "", args: typeof e.args === "string" ? e.args : "", mods: parts.slice(0, -1), key: e.key });
                }
            }
        } catch (e) {
            // Malformed manifest: badges stay empty, UI shows no badges.
        }
        root.badges = out;
        root.entries = all;
        root.ready = true;
    }

    // Fallback when the packaged manifest is absent or empty: ask the
    // running Hyprland for its binds (`hyprctl binds -j`) so the Shortcuts
    // page is populated on a clean profile. Same entry shape as the
    // manifest; ids are synthesised and never collide with curated ids.
    readonly property var modBits: [[64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"]]

    function parseBinds(text: string): void {
        const out = {};
        const all = [];
        try {
            const list = JSON.parse(text);
            if (Array.isArray(list)) {
                for (const b of list) {
                    if (b === null || typeof b !== "object" || b.catchall === true || b.mouse === true)
                        continue;
                    if (typeof b.submap === "string" && b.submap !== "")
                        continue;
                    if (typeof b.key !== "string" || b.key === "" || typeof b.dispatcher !== "string" || b.dispatcher === "")
                        continue;
                    const mask = Number(b.modmask) || 0;
                    const mods = [];
                    for (const [bit, name] of root.modBits) {
                        if ((mask & bit) !== 0)
                            mods.push(name);
                    }
                    const args = typeof b.arg === "string" ? b.arg : "";
                    const slug = (b.dispatcher + "-" + args.split(/\s+/)[0]).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
                    const id = "bind-" + slug + "-" + mods.join("").toLowerCase() + "-" + b.key.toLowerCase();
                    if (out[id] === undefined)
                        out[id] = mods.concat([b.key]).join(" + ");
                    all.push({ id, dispatcher: b.dispatcher, args, mods, key: b.key });
                }
            }
        } catch (e) {
            // Unreadable compositor output: the page shows its plain empty state.
        }
        if (all.length > 0) {
            root.badges = out;
            root.entries = all;
            root.live = true;
        }
        root.ready = true;
    }

    readonly property var niriDefaultSpecs: [
        { "id": "exec-launcher", "dispatcher": "exec", "args": "horneroctl apps launch", "mods": ["SUPER"], "key": "D" },
        { "id": "ipc-dashboard-toggle", "dispatcher": "ipc", "args": "drawers toggle dashboard", "mods": ["SUPER", "SHIFT"], "key": "D" },
        { "id": "ipc-layout-picker", "dispatcher": "ipc", "args": "drawers toggle layoutPicker", "mods": ["SUPER", "SHIFT"], "key": "B" },
        { "id": "ipc-settings", "dispatcher": "ipc", "args": "controlCenter open appearance", "mods": ["SUPER"], "key": "comma" },
        { "id": "app-terminalemulator", "dispatcher": "exec", "args": "terminal", "mods": ["SUPER"], "key": "T" },
        { "id": "exec-terminal-file", "dispatcher": "exec", "args": "horneroctl apps terminal-file", "mods": ["SUPER"], "key": "E" },
        { "id": "exec-clipboard", "dispatcher": "exec", "args": "horneroctl capture clipboard", "mods": ["SUPER"], "key": "V" },
        { "id": "exec-power-menu", "dispatcher": "ipc", "args": "drawers toggle session", "mods": ["SUPER"], "key": "X" },
        { "id": "ipc-lock-lock", "dispatcher": "ipc", "args": "lock lock", "mods": ["SUPER"], "key": "L" },
        { "id": "exec-screenshooter", "dispatcher": "exec", "args": "screenshot", "mods": [], "key": "Print" },
        { "id": "exec-keyboard-help", "dispatcher": "exec", "args": "show-hotkey-overlay", "mods": ["SUPER", "SHIFT"], "key": "slash" },
        { "id": "scrolloverview-overview:toggle", "dispatcher": "scrolloverview:overview", "args": "toggle", "mods": ["SUPER"], "key": "O" },
        { "id": "workspace:1", "dispatcher": "workspace", "args": "1", "mods": ["SUPER"], "key": "1" },
        { "id": "workspace-next", "dispatcher": "workspace", "args": "e+1", "mods": ["SUPER"], "key": "Page_Down" },
        { "id": "workspace-prev", "dispatcher": "workspace", "args": "e-1", "mods": ["SUPER"], "key": "Page_Up" },
        { "id": "movetoworkspace:1", "dispatcher": "movetoworkspace", "args": "1", "mods": ["SUPER", "CTRL"], "key": "1" },
        { "id": "niri-killactive", "dispatcher": "killactive", "args": "", "mods": ["SUPER"], "key": "Q" },
        { "id": "niri-togglefloating", "dispatcher": "togglefloating", "args": "", "mods": ["SUPER"], "key": "Space" },
        { "id": "niri-fullscreen", "dispatcher": "fullscreen", "args": "0", "mods": ["SUPER", "SHIFT"], "key": "F" },
        { "id": "niri-maximize", "dispatcher": "fullscreen", "args": "1", "mods": ["SUPER"], "key": "F" },
        { "id": "niri-center", "dispatcher": "centerwindow", "args": "", "mods": ["SUPER"], "key": "C" },
        { "id": "niri-focus-left", "dispatcher": "movefocus", "args": "l", "mods": ["SUPER"], "key": "left" },
        { "id": "niri-focus-right", "dispatcher": "movefocus", "args": "r", "mods": ["SUPER"], "key": "right" },
        { "id": "niri-move-left", "dispatcher": "movewindow", "args": "l", "mods": ["SUPER", "CTRL"], "key": "left" },
        { "id": "niri-move-right", "dispatcher": "movewindow", "args": "r", "mods": ["SUPER", "CTRL"], "key": "right" },
        { "id": "niri-col-narrow", "dispatcher": "layoutmsg", "args": "colresize -conf", "mods": ["SUPER"], "key": "minus" },
        { "id": "niri-col-widen", "dispatcher": "layoutmsg", "args": "colresize +conf", "mods": ["SUPER"], "key": "equal" },
        { "id": "niri-exit", "dispatcher": "exit", "args": "", "mods": ["SUPER", "SHIFT"], "key": "E" }
    ]

    function loadNiriDefaults(): void {
        const out = {};
        const all = [];
        for (const spec of root.niriDefaultSpecs) {
            const label = spec.mods.concat([spec.key]).join(" + ");
            if (out[spec.id] === undefined)
                out[spec.id] = label;
            all.push({
                id: spec.id,
                dispatcher: spec.dispatcher,
                args: spec.args,
                mods: spec.mods,
                key: spec.key
            });
        }
        root.badges = out;
        root.entries = all;
        root.ready = true;
    }

    function fallback(): void {
        root.badges = {};
        root.entries = [];
        if (Compositor.isNiri) {
            root.loadNiriDefaults();
            return;
        }
        if (!Compositor.isHyprland) {
            root.ready = true;
            return;
        }
        if (Compositor.hyprlandBindsLoaded)
            root.parseBinds(Compositor.hyprlandBindsJson);
        else
            Compositor.refreshHyprlandBinds();
    }

    Connections {
        target: Compositor

        function onHyprlandBindsLoadedChanged(): void {
            if (Compositor.hyprlandBindsLoaded && root.entries.length === 0)
                root.parseBinds(Compositor.hyprlandBindsJson);
        }
    }

    FileView {
        // Optional user/packaged shortcuts manifest: missing falls back to compositor binds.
        printErrors: false
        path: root.manifestPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.parse(text());
            if (root.entries.length === 0)
                root.fallback();
        }
        onLoadFailed: root.fallback()
    }
}
