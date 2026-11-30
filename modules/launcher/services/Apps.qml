pragma Singleton

import qs.config
import qs.modules.apps
import qs.utils
import Hornero
import Quickshell

Searcher {
    id: root

    property var recentIds: []
    property string categoryFilter: ""
    property string lastLaunchedName: ""

    signal appLaunched(string appId, string appName)

    function setCategoryFilter(category: string): void {
        root.categoryFilter = String(category || "");
    }

    function isRecent(entry: var): bool {
        if (!entry)
            return false;
        const id = String(entry.id || "");
        if (id !== "" && root.recentIds.includes(id))
            return true;
        return Number(entry.frequency ?? 0) > 0;
    }

    function matchesCategory(entry: var, category: string): bool {
        const cat = String(category || "").toLowerCase();
        if (cat === "" || cat === "all")
            return true;
        const raw = String(entry?.categories ?? entry?.category ?? "").toLowerCase();
        if (raw === "")
            return false;
        if (cat === "development")
            return /\b(development|ide|programming|debugger|revisioncontrol)\b/.test(raw);
        if (cat === "internet")
            return /\b(network|internet|webbrowser|email|instantmessaging)\b/.test(raw);
        if (cat === "multimedia")
            return /\b(audiovideo|audio|video|multimedia|music|graphics|photography)\b/.test(raw);
        if (cat === "system")
            return /\b(system|settings|utility|terminalemulator|consoleonly|monitor)\b/.test(raw);
        return raw.includes(cat);
    }

    function shellQuote(arg: var): string {
        return `'${String(arg).replace(/'/g, `'"'"'`)}'`;
    }

    function runDetachedWithFallback(commandArgs: list<string>, workingDirectory: string): void {
        const quoted = commandArgs.map(a => shellQuote(a)).join(" ");
        const script = `if command -v app2unit >/dev/null 2>&1; then exec app2unit -- ${quoted}; else exec ${quoted}; fi`;
        Quickshell.execDetached({
            command: ["sh", "-lc", script],
            workingDirectory: workingDirectory
        });
    }

    function launch(entry: var): void {
        if (!entry)
            return;
        if (entry.isCatalogEntry === true) {
            AppsStore.open(entry.id);
            return;
        }
        appDb.incrementFrequency(entry.id);
        const appId = String(entry.id || "");
        const appName = String(entry.name || entry.entry?.name || appId);
        if (appId !== "") {
            root.recentIds = [appId, ...root.recentIds.filter(x => x !== appId)].slice(0, 12);
            root.lastLaunchedName = appName;
            root.appLaunched(appId, appName);
        }

        if (entry.runInTerminal) {
            runDetachedWithFallback([
                ...Config.general.apps.terminal,
                `${Quickshell.shellDir}/assets/wrap_term_launch.sh`,
                ...entry.command
            ], entry.workingDirectory);
        } else {
            runDetachedWithFallback([...entry.command], entry.workingDirectory);
        }

        if (appName !== "")
            Toaster.toast(qsTr("Launching %1").arg(appName), "", "rocket", Toast.Info, 2000);
    }

    function search(search: string): list<var> {
        const prefix = Config.launcher.specialPrefix;
        const activeCat = root.categoryFilter;

        if (search.startsWith(`${prefix}i `)) {
            keys = ["id", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}c `)) {
            keys = ["categories", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}d `)) {
            keys = ["comment", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}e `)) {
            keys = ["execString", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}w `)) {
            keys = ["startupClass", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}g `)) {
            keys = ["genericName", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}k `)) {
            keys = ["keywords", "name"];
            weights = [0.9, 0.1];
        } else {
            keys = ["name", "genericName", "keywords", "comment"];
            weights = [0.65, 0.15, 0.12, 0.08];

            if (!search.startsWith(`${prefix}t `)) {
                let installed = query(search).map(e => e.entry);
                if (activeCat !== "")
                    installed = installed.filter(a => root.matchesCategory(a, activeCat));
                const catalog = CatalogApps.search(search, appDb.entries);
                const filteredCatalog = activeCat !== "" ? catalog.filter(c => root.matchesCategory(c, activeCat)) : catalog;
                return filteredCatalog.length > 0 ? [...installed, ...filteredCatalog] : installed;
            }
        }

        let results = query(search.slice(prefix.length + 2)).map(e => e.entry);
        if (activeCat !== "" && !search.startsWith(`${prefix}c `))
            results = results.filter(a => root.matchesCategory(a, activeCat));
        if (search.startsWith(`${prefix}t `))
            return results.filter(a => a.runInTerminal);
        return results;
    }

    function selector(item: var): string {
        return keys.map(k => item[k]).join(" ");
    }

    list: appDb.apps
    useFuzzy: Config.launcher.useFuzzy.apps

    AppDb {
        id: appDb

        path: `${Paths.state}/apps.sqlite`
        favouriteApps: Config.launcher.favouriteApps
        entries: DesktopEntries.applications.values.filter(a => !Strings.testRegexList(Config.launcher.hiddenApps, a.id))
    }
}
