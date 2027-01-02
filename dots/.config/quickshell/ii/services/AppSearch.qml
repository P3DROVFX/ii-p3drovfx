pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * - Eases fuzzy searching for applications by display name or executable
 * - Guesses icon name for window class name
 * - Supports frecency ranking and alias resolution
 */
Singleton {
    id: root
    property bool sloppySearch: Config.options?.search.sloppy ?? false
    property bool frecencySearch: Config.options?.search.frecency ?? false
    property real scoreThreshold: 0.2

    /**
     * Search diagnostics. One-shot warnings (list ready, list still empty on a
     * query, first paint never arriving) are always on; the per-query trace is
     * enabled with II_SEARCH_DEBUG=1 or `qs -c ii ipc call appSearch debug true`.
     * console.warn because the qs log drops debug-level lines.
     */
    property bool debugSearch: Quickshell.env("II_SEARCH_DEBUG") === "1"

    function _panelState(): string {
        return `afterFirstPaint=${PanelSchedule.afterFirstPaint} firstBarPainted=${PanelSchedule.firstBarPainted}`
            + ` bootSettled=${PanelSchedule.bootSettled} idle=${PanelSchedule.idle} hold=${PanelSchedule.hold}`
            + ` waiting=${PanelSchedule.waiting.length} incubating=${PanelSchedule.incubatingCount}`
            + ` frameOwner=${PanelSchedule.frameOwner?.startupSurface ?? "none"} configReady=${Config.ready}`;
    }

    function _trace(message) {
        if (root.debugSearch)
            console.warn("[AppSearch]", message);
    }

    /**
     * Set the first time anything searches before the first paint. The list is
     * held back until then only to keep boot cheap; a search that arrives
     * earlier — or a session where the first paint never registers — must not
     * find an empty application list.
     */
    property bool _loadRequested: false
    property bool _warnedEmptyList: false
    property var substitutions: ({
            "code-url-handler": "visual-studio-code",
            "Code": "visual-studio-code",
            "gnome-tweaks": "org.gnome.tweaks",
            "pavucontrol-qt": "pavucontrol",
            "wps": "wps-office2019-kprometheus",
            "wpsoffice": "wps-office2019-kprometheus",
            "footclient": "foot",
            "jetbrains-studio": "android-studio",
            "zen": "zen-browser"
        })
    property var regexSubstitutions: [
        {
            "regex": /^steam_app_(\d+)$/,
            "replace": "steam_icon_$1"
        },
        {
            "regex": /Minecraft.*/,
            "replace": "minecraft"
        },
        {
            "regex": /.*polkit.*/,
            "replace": "system-lock-screen"
        },
        {
            "regex": /gcr.prompter/,
            "replace": "system-lock-screen"
        }
    ]

    // Deduped list to fix double icons, pre-sorted alphabetically to avoid sorting on every query.
    // Deduped through a Set rather than findIndex per entry: this rebuilds on every
    // desktop entry rescan, and the quadratic version made each rescan a visible hitch.
    // Rebuilt synchronously on DesktopEntries.applicationsChanged (emitted once per completed
    // scan after ObjectModel.diffUpdate() finishes per-item valuesChanged emissions) instead
    // of binding directly to DesktopEntries.applications.values.
    property bool _initialized: false
    property list<DesktopEntry> _list: []
    readonly property list<DesktopEntry> list: _list

    QtObject {
        id: listSync
        readonly property bool canLoad: PanelSchedule.afterFirstPaint || root._loadRequested
        onCanLoadChanged: {
            if (!root._initialized)
                return;
            if (canLoad)
                root._rebuildList(false);
            else
                root._list = [];
        }
    }

    QtObject {
        id: filterState
        // Keep the .desktop file available for xdg-mime and non-shell launchers,
        // but hide it from the shell's Search when the Shell App entry is active
        // so File Manager never appears twice.
        readonly property bool hideMusicDesktop: (Config.options?.search?.modules?.shellActions ?? true)
            || !(Config.options?.musicApp?.enable ?? true)
        readonly property bool hideFileManagerDesktop: (Config.options?.search?.modules?.shellActions ?? true)
            && (Config.options?.fileManagerApp?.enable ?? true)
        readonly property bool hideTextEditorDesktop: (Config.options?.search?.modules?.shellActions ?? true)
            && (Config.options?.textEditorApp?.enable ?? true)
        readonly property bool hideIiToolsDesktop: (Config.options?.search?.modules?.shellActions ?? true)
            && (Config.options?.iiToolsApp?.enable ?? true)
        onHideMusicDesktopChanged: if (root._initialized && listSync.canLoad) root._rebuildList(false)
        onHideFileManagerDesktopChanged: if (root._initialized && listSync.canLoad) root._rebuildList(false)
        onHideTextEditorDesktopChanged: if (root._initialized && listSync.canLoad) root._rebuildList(false)
        onHideIiToolsDesktopChanged: if (root._initialized && listSync.canLoad) root._rebuildList(false)
    }

    function _rebuildList(clearIconCaches: bool): void {
        if (!listSync.canLoad) {
            root._list = [];
            return;
        }
        if (clearIconCaches) {
            root._iconExistsCache = ({});
            root._iconCache = ({});
        }
        root._preppedIconsCache = null;

        const seen = new Set();
        const arr = [];
        const hideMusicDesktop = filterState.hideMusicDesktop;
        const hideFileManagerDesktop = filterState.hideFileManagerDesktop;
        const hideTextEditorDesktop = filterState.hideTextEditorDesktop;
        const hideIiToolsDesktop = filterState.hideIiToolsDesktop;
        const entries = DesktopEntries.applications?.values ?? [];
        for (const app of entries) {
            if (!app)
                continue;
            if (hideMusicDesktop && (app.id === "ii-music" || app.id === "ii-music.desktop"))
                continue;
            if (hideFileManagerDesktop && (app.id === "ii-filemanager" || app.id === "ii-filemanager.desktop"))
                continue;
            if (hideTextEditorDesktop && (app.id === "ii-texteditor" || app.id === "ii-texteditor.desktop"))
                continue;
            if (hideIiToolsDesktop && (app.id === "ii-iitools" || app.id === "ii-iitools.desktop"))
                continue;
            if (seen.has(app.id))
                continue;
            seen.add(app.id);
            arr.push(app);
        }
        arr.sort((a, b) => (a.name || "").localeCompare(b.name || ""));
        root._list = arr;
    }

    Component.onCompleted: {
        root._initialized = true;
        if (listSync.canLoad)
            root._rebuildList(false);
    }

    onListChanged: {
        root._preppedIconsCache = null;
        if (list.length === root._loggedListLength)
            return;
        // Every size change, not only the first: rescans are rare, and a list
        // that never grows past a handful of entries is itself the symptom.
        const early = root._loadRequested && !PanelSchedule.afterFirstPaint ? " loaded early by a search;" : "";
        console.warn(`[AppSearch] application list: ${root._loggedListLength < 0 ? 0 : root._loggedListLength} -> ${list.length} entries;${early}`,
            root._entriesState(), root._panelState());
        root._loggedListLength = list.length;
        if (list.length > 0)
            root._warnedEmptyList = false;
    }
    property int _loggedListLength: -1

    /// What Quickshell's desktop entry scan saw, and where it looked.
    function _entriesState(): string {
        const all = DesktopEntries.applications?.values ?? [];
        let state = `desktopEntries=${all.length} XDG_DATA_HOME=${JSON.stringify(Quickshell.env("XDG_DATA_HOME") ?? "")}`
            + ` XDG_DATA_DIRS=${JSON.stringify(Quickshell.env("XDG_DATA_DIRS") ?? "")} HOME=${JSON.stringify(Quickshell.env("HOME") ?? "")}`;
        if (all.length <= 10)
            state += ` ids=${JSON.stringify(Array.from(all).map(e => e?.id))}`;
        return state;
    }

    /// Makes sure the application list exists before a query reads it.
    function _ensureList() {
        if (root.list.length > 0 || root._loadRequested)
            return;
        if (!PanelSchedule.afterFirstPaint) {
            console.warn("[AppSearch] search used before first paint; loading the application list now.", root._panelState());
            root._loadRequested = true;
        }
    }

    Timer {
        // Watchdog: the list waits for the first paint, so report a boot that never gets there.
        interval: 15000
        running: Config.ready && !PanelSchedule.afterFirstPaint
        onTriggered: console.warn("[AppSearch] first paint still not registered 15 s after config load;",
            "application list loads on first search.", root._panelState())
    }

    IpcHandler {
        target: "appSearch"
        function debug(enable: bool): void {
            root.debugSearch = enable;
            console.warn("[AppSearch] per-query trace", enable ? "enabled" : "disabled");
        }
        function status(): string {
            return `list=${root.list.length} ${root._entriesState()}`
                + ` loadRequested=${root._loadRequested} frecency=${root.frecencySearch} sloppy=${root.sloppySearch}`
                + ` fuzzyThreshold=${root.fuzzyThreshold} relativeCutoff=${root.fuzzyRelativeCutoff} ${root._panelState()}`;
        }
        function query(q: string): string {
            return JSON.stringify(root.fuzzyQuery(q).slice(0, 10).map(e => `${e.name} (${e.id})`));
        }
    }

    // DesktopEntry.command is the parsed Exec line. Ignore paths, arguments
    // and field codes so common flags don't turn into application matches.
    function executableName(command) {
        if (!command?.length)
            return "";
        let index = 0;
        if (command[0].split("/").pop() === "env") {
            index++;
            while (index < command.length && (/^[A-Za-z_][A-Za-z0-9_]*=/.test(command[index]) || command[index] === "--"))
                index++;
        }
        return (command[index] ?? "").split("/").pop();
    }

    function prepareEntry(entry) {
        const executable = executableName(entry.command);
        return {
            name: Fuzzy.prepare(`${entry.name} `),
            command: executable && executable.toLowerCase() !== entry.name.toLowerCase() ? Fuzzy.prepare(executable) : null,
            entry: entry
        };
    }

    readonly property var preppedApps: list.map(entry => prepareEntry(entry))

    function fuzzyMatches(search, limit) {
        return Fuzzy.go(search, preppedApps, {
            limit: limit,
            threshold: root.fuzzyThreshold,
            keys: ["name", "command"]
        });
    }

    property var _preppedIconsCache: null
    function getPreppedIcons() {
        if (!root._preppedIconsCache) {
            root._preppedIconsCache = list.map(a => ({
                name: Fuzzy.prepare(`${a.icon} `),
                entry: a
            }));
        }
        return root._preppedIconsCache;
    }

    function purgeCaches() {
        root._iconExistsCache = ({});
        root._iconCache = ({});
        root._preppedIconsCache = null;
    }

    /**
     * Frecency search: combines fuzzy matching with app launch frequency
     */
    function frecencyQuery(search: string): var {
        if (search === "") {
            // When empty, show all apps sorted by frecency then alphabetical
            const scored = list.map(obj => ({
                        entry: obj,
                        score: AppUsage.getScore(obj.id)
                    }));
            // Split: apps with score > 0 sorted by score desc, then rest alphabetically (since list is already sorted, filter preserves order)
            const used = scored.filter(item => item.score > 0).sort((a, b) => b.score - a.score);
            const unused = scored.filter(item => item.score === 0);
            return used.concat(unused).map(item => item.entry);
        }

        // Use Fuzzy.go to get matches with scores
        const rawFuzzy = root.fuzzyMatches(search);
        const fuzzyResults = root.trimFuzzyResults(rawFuzzy);
        if (root.debugSearch)
            root._trace(`frecency query=${JSON.stringify(search)} raw=${rawFuzzy.length} kept=${fuzzyResults.length}`
                + ` best=${rawFuzzy.length > 0 ? rawFuzzy[0].score.toFixed(3) : "-"}`);

        if (fuzzyResults.length === 0)
            return [];

        // Find max score for normalization
        let maxFuzzy = 0;
        for (let i = 0; i < fuzzyResults.length; i++) {
            if (fuzzyResults[i].score > maxFuzzy)
                maxFuzzy = fuzzyResults[i].score;
        }

        const results = fuzzyResults.map(r => {
            const entry = r.obj.entry;
            const fuzzyScore = r.score;
            const normalizedFuzzy = maxFuzzy > 0 ? fuzzyScore / maxFuzzy : 1;
            const usageScore = AppUsage.getScore(entry.id);

            const command = r.obj.command?.target;
            const nameScore = SearchRanking.frecencyScore(entry.name, search, normalizedFuzzy, usageScore);
            return {
                entry: entry,
                combinedScore: command ? Math.max(nameScore, SearchRanking.frecencyScore(command, search, normalizedFuzzy, usageScore)) : nameScore,
                isAlias: false
            };
        });

        return results.sort((a, b) => b.combinedScore - a.combinedScore).map(item => item.entry);
    }

    readonly property real fuzzyThreshold: Config.options?.search.fuzzyThreshold ?? 0.35
    readonly property real fuzzyRelativeCutoff: Config.options?.search.fuzzyRelativeCutoff ?? 0.35

    /**
     * Drop the tail of a fuzzysort run.
     *
     * fuzzysort matches any subsequence, so without a floor a three-letter
     * query reaches half the menu. Two cuts, because one is not enough: an
     * absolute floor for queries where everything is weak, and a cut relative
     * to the best hit for queries where one result is obviously right and the
     * rest only share letters with it.
     */
    function trimFuzzyResults(results: var): var {
        if (results.length === 0)
            return results;
        const best = results[0].score;
        const floor = Math.max(root.fuzzyThreshold, best * root.fuzzyRelativeCutoff);
        const kept = [];
        for (let i = 0; i < results.length; i++) {
            if (results[i].score < floor)
                break;
            kept.push(results[i]);
        }
        return kept;
    }

    /**
     * Typo-tolerant matching over the whole app list (Myers bit-parallel edit
     * distance). Not a replacement for fuzzysort — a last resort for when the
     * exact passes found nothing, where returning a near miss beats returning
     * an empty list.
     */
    function typoQuery(search: string): var {
        if (!search)
            return [];
        const settings = Config.options?.search.typoTolerance;
        const prepared = BitwiseFuzzy.prepare(search);
        return BitwiseFuzzy.search(prepared, list, {
            key: "name",
            threshold: settings?.threshold ?? 0.30,
            // A typo is a few wrong keys, not most of the word: one in three at most.
            maxEdits: Math.max(1, Math.ceil(search.length / 3)),
            limit: Math.max(1, settings?.maxResults ?? 8)
        });
    }

    function fuzzyQuery(search) { // Idk why list<DesktopEntry> doesn't work
        root._ensureList();
        if (search !== "" && root.list.length === 0 && !root._warnedEmptyList) {
            root._warnedEmptyList = true;
            console.warn("[AppSearch] query", JSON.stringify(search), "ran against an EMPTY application list;",
                root._entriesState(), root._panelState());
        }
        const results = root._fuzzyQueryImpl(search);
        if (root.debugSearch && search !== "")
            root._trace(`query=${JSON.stringify(search)} mode=${root.frecencySearch ? "frecency" : root.sloppySearch ? "sloppy" : "fuzzy"}`
                + ` list=${root.list.length} hits=${results.length} top=${JSON.stringify(results.slice(0, 5).map(e => e.name))}`);
        return results;
    }

    function _fuzzyQueryImpl(search) {
        if (search === "") {
            if (root.frecencySearch) {
                return frecencyQuery(search);
            }
            return list;
        }

        // Frecency mode: combine fuzzy with usage frequency
        if (root.frecencySearch) {
            return frecencyQuery(search);
        }

        // Sloppy mode: levenshtein distance
        if (root.sloppySearch) {
            const query = search.toLowerCase();
            const results = preppedApps.map(({ entry, command }) => {
                const score = Levendist.computeScore(entry.name.toLowerCase(), query);
                return {
                    entry: entry,
                    score: command ? Math.max(score, Levendist.computeScore(command.target.toLowerCase(), query)) : score
                };
            }).filter(item => item.score > root.scoreThreshold).sort((a, b) => b.score - a.score);
            return results.map(item => item.entry);
        }

        // Default: fuzzy sort
        return root.trimFuzzyResults(root.fuzzyMatches(search, 100)).map(r => r.obj.entry);
    }

    // Quickshell.iconPath() walks the icon theme on disk and caches nothing, and
    // guessIcon calls it up to eight times for a single name it fails to resolve.
    property var _iconExistsCache: ({})

    function iconExists(iconName) {
        if (!iconName || iconName.length == 0)
            return false;
        const cached = _iconExistsCache[iconName];
        if (cached !== undefined)
            return cached;

        const result = (Quickshell.iconPath(iconName, true).length > 0) && !iconName.includes("image-missing");
        _iconExistsCache[iconName] = result;
        return result;
    }

    // DesktopEntries emits applicationsChanged once per completed scan after
    // ObjectModel.diffUpdate() finishes its per-item valuesChanged emissions.
    // Rebuilding synchronously here avoids both per-item rebuild churn and any
    // stale window holding deleted DesktopEntry pointers.
    Connections {
        target: listSync.canLoad ? DesktopEntries : null
        function onApplicationsChanged() {
            root._rebuildList(true);
        }
    }

    // A regenerated or switched icon theme adds and removes names just the same.
    Connections {
        target: TaskbarApps
        function onIconThemeRevisionChanged() {
            root._iconExistsCache = ({});
            root._iconCache = ({});
        }
    }

    function getReverseDomainNameAppName(str) {
        return str.split('.').slice(-1)[0];
    }

    function getKebabNormalizedAppName(str) {
        return str.toLowerCase().replace(/\s+/g, "-");
    }

    function getUndescoreToKebabAppName(str) {
        return str.toLowerCase().replace(/_/g, "-");
    }

    property var _iconCache: ({})

    /**
     * The icon to draw for a desktop entry. Themed icons can't recolor an absolute-path
     * icon in place, so recolor_icons.py injects a copy named after the .desktop file; use
     * it only while themed icons are on, so a custom icon stays custom otherwise.
     */
    function entryIcon(entry) {
        const icon = String(entry?.icon ?? "");
        if (!icon.startsWith("/") || !Config.options.appearance.icons.enableThemed)
            return icon;
        const id = String(entry.id ?? "").replace(/\.desktop$/, "");
        return iconExists(id) ? id : icon;
    }

    function guessIcon(str) {
        if (!str || str.length == 0)
            return "image-missing";
        const useDesktopEntries = PanelSchedule.afterFirstPaint;
        if (useDesktopEntries && _iconCache[str] !== undefined)
            return _iconCache[str];

        const result = _guessIconImpl(str, useDesktopEntries);
        if (useDesktopEntries)
            _iconCache[str] = result;
        return result;
    }

    function _guessIconImpl(str, useDesktopEntries) {
        // Try common substitutions first
        if (substitutions[str])
            return substitutions[str];
        if (substitutions[str.toLowerCase()])
            return substitutions[str.toLowerCase()];

        // Handle common variations for user's requested apps
        if (str.includes("android-studio") && iconExists("android-studio"))
            return "android-studio";
        if (str.includes("zen")) {
            if (iconExists("zen-browser")) return "zen-browser";
            if (iconExists("zen")) return "zen";
        }
        if (str.includes("prism")) {
            if (iconExists("prismlauncher")) return "prismlauncher";
            if (iconExists("prism_launcher")) return "prism_launcher";
            if (iconExists("org.prismlauncher.PrismLauncher")) return "org.prismlauncher.PrismLauncher";
        }
        if (str.includes("helium") && iconExists("helium"))
            return "helium";
        if (str.includes("zed")) {
            if (iconExists("dev.zed.Zed")) return "dev.zed.Zed";
            if (iconExists("zed")) return "zed";
        }

        // Try to see if there's a themed icon matching the name (for absolute path icons)
        // This is important for apps like Zen Browser where the .desktop has an absolute path
        // but the theme script generates a themed icon with the desktop entry's ID
        let nameWithoutExt = str;
        if (str.endsWith(".desktop"))
            nameWithoutExt = str.slice(0, -8);
        if (iconExists(nameWithoutExt))
            return nameWithoutExt;

        const noUnderscores = nameWithoutExt.replace(/_/g, "");
        if (iconExists(noUnderscores))
            return noUnderscores;

        // Quickshell's desktop entry lookup
        const entry = useDesktopEntries ? DesktopEntries.byId(str) : null;
        if (entry) {
            // Even if we have an entry, check if its ID (basename) has a themed version
            // because the entry.icon might be an absolute path
            const entryId = entry.id.endsWith(".desktop") ? entry.id.slice(0, -8) : entry.id;
            if (iconExists(entryId))
                return entryId;
            return entry.icon;
        }

        // Regex substitutions
        for (let i = 0; i < regexSubstitutions.length; i++) {
            const substitution = regexSubstitutions[i];
            const replacedName = str.replace(substitution.regex, substitution.replace);
            if (replacedName != str)
                return replacedName;
        }

        // Icon exists -> return as is
        if (iconExists(str))
            return str;

        // Simple guesses
        const lowercased = str.toLowerCase();
        if (iconExists(lowercased))
            return lowercased;

        const reverseDomainNameAppName = getReverseDomainNameAppName(str);
        if (iconExists(reverseDomainNameAppName))
            return reverseDomainNameAppName;

        const lowercasedDomainNameAppName = reverseDomainNameAppName.toLowerCase();
        if (iconExists(lowercasedDomainNameAppName))
            return lowercasedDomainNameAppName;

        const kebabNormalizedGuess = getKebabNormalizedAppName(str);
        if (iconExists(kebabNormalizedGuess))
            return kebabNormalizedGuess;

        const undescoreToKebabGuess = getUndescoreToKebabAppName(str);
        if (iconExists(undescoreToKebabGuess))
            return undescoreToKebabGuess;

        if (!useDesktopEntries)
            return "application-x-executable";

        // Search in desktop entries
        const iconSearchResults = Fuzzy.go(str, root.getPreppedIcons(), {
            limit: 10,
            key: "name"
        }).map(r => {
            return r.obj.entry;
        });
        if (iconSearchResults.length > 0) {
            const guess = iconSearchResults[0].icon;
            if (iconExists(guess))
                return guess;
        }

        const nameSearchResults = root.fuzzyQuery(str);
        if (nameSearchResults.length > 0) {
            const guess = nameSearchResults[0].icon;
            if (iconExists(guess))
                return guess;
        }

        // Quickshell's desktop entry lookup
        const heuristicEntry = DesktopEntries.heuristicLookup(str);
        if (heuristicEntry)
            return heuristicEntry.icon;

        // Give up
        return "application-x-executable";
    }
}
