pragma Singleton

import qs
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.functions
import qs.services
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root

    property string query: ""
    property int mprisTrigger: 0
    property string processConfirmKey: ""
    // Latched: the registry eagerly constructs all 30 quick-toggle models and
    // the services behind them (probe processes included). Until a result
    // consumer exists no compute runs, so nothing can read `entries` yet; the
    // revision watch is armed in _scheduleResultsUpdate at the first compute.
    property bool watchQuickToggleRevision: false
    property bool watchBrowserSites: false
    property bool watchWebSuggest: false
    property bool watchKeybinds: false
    readonly property int quickToggleRevision: root.watchQuickToggleRevision ? QuickToggleRegistry.revision : 0
    readonly property int browserSitesRevision: root.watchBrowserSites ? BrowserSites.revision : 0
    readonly property int webSuggestRevision: root.watchWebSuggest ? WebSuggest.revision : 0
    // Persistent owns user-created aliases. Config remains the boot-time
    // fallback and compatibility mirror, but must not be the canonical source
    // once states.json is ready.
    readonly property var configuredAliases: {
        const userAliases = Array.from((Persistent.ready
            ? Persistent.states.search.aliases
            : Config.options.search.aliases) ?? []);
        const builtins = [
            { type: "builtin", target: "speedTest", alias: "network velocity" }
        ];
        const userAliasKeys = new Set(userAliases.map(a => String(a?.alias ?? "").trim().toLowerCase()));
        const effective = userAliases.slice();
        for (let i = 0; i < builtins.length; i++) {
            if (!userAliasKeys.has(builtins[i].alias.toLowerCase())) {
                effective.push(builtins[i]);
            }
        }
        return effective;
    }
    readonly property bool barOpenForSearch: GlobalStates.barOpen
    readonly property bool alwaysListAppsEnabled: Config.options.search.alwaysListApps
    readonly property bool overviewEnabled: Config.options.overview.enable
    // Published by the visible Overview delegate. It is metadata only and is
    // never sent unless the user explicitly attaches it from an AI composer.
    property var selectedResult: null
    // The generated Settings index is shared with AI but does not depend on a
    // model or network. Watching readiness makes a query recompute once a
    // missing/stale index finishes rebuilding in the background.
    //
    // The watch is latched: reading `Ai.settingsIntegration.ready` eagerly
    // constructs the whole Ai graph (17 integrations, model catalog, tool
    // registry, helper processes) at boot for a signal that, until a result
    // consumer exists, nobody is listening to. The functional path is already
    // lazy — settings results call ensureIndex() during a search — so the only
    // thing lost here is the ready signal, and it is armed the moment a query
    // exists (the only state in which settings rows can appear).
    property bool watchSettingsIndex: false
    readonly property bool settingsIndexReady: root.watchSettingsIndex && AiSettingsIntegration.ready

    onSettingsIndexReadyChanged: root._scheduleResultsUpdate()
    onQuickToggleRevisionChanged: root._scheduleResultsUpdate()
    onBrowserSitesRevisionChanged: root._scheduleResultsUpdate()
    onWebSuggestRevisionChanged: root._scheduleResultsUpdate()
    onConfiguredAliasesChanged: root._scheduleResultsUpdate()
    onBarOpenForSearchChanged: root._scheduleResultsUpdate()
    onAlwaysListAppsEnabledChanged: {
        root.enforceAlwaysListAppsOverviewPolicy();
        root._scheduleResultsUpdate();
    }
    onOverviewEnabledChanged: root.enforceAlwaysListAppsOverviewPolicy()

    function enforceAlwaysListAppsOverviewPolicy() {
        if (root.alwaysListAppsEnabled && Config.options.overview.enable)
            Config.options.overview.enable = false;
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) {
                closeTeardownTimer.stop();
                coldPurgeTimer.stop();
                // `query` is commonly already empty, so opening Search does not
                // emit onQueryChanged. Refresh the idle result set explicitly;
                // otherwise it can retain the empty result computed at boot.
                root._scheduleResultsUpdate();
            } else {
                closeTeardownTimer.restart();
            }
        }
    }

    /**
     * Closing tears the results down once the surface has gone, not as it starts to go.
     *
     * Clearing the query and the results, purging the caches and forcing a garbage
     * collection all ran in the very frame the close began. The rows vanished before
     * the surface had moved, and the collection stalled the first frames of its
     * animation, so the island dropped a chunk of its size at once. Reopening inside
     * the window cancels the teardown; the surfaces reset their own field on open.
     */
    Timer {
        id: closeTeardownTimer
        interval: 750
        repeat: false
        onTriggered: {
            if (GlobalStates.overviewOpen)
                return;
            root.rememberQuery(root.query);
            root.query = "";
            root.selectedResult = null;
            root.clearResults();
            coldPurgeTimer.restart();
        }
    }

    /**
     * The indexes behind the results stay warm between sessions.
     *
     * Unloading the Settings index, the quick-toggle models and the fuzzy
     * caches on every close made the first keystroke of every reopen rebuild
     * them — a ~90ms freeze on the first letter, exactly when someone who
     * types fast is already three letters further. They are released only
     * once Search has been left alone for a while.
     */
    Timer {
        id: coldPurgeTimer
        interval: 15 * 1000
        repeat: false
        onTriggered: {
            if (root.hasResultConsumer)
                return;
            root.purgeWarmCaches();
        }
    }

    function purgeWarmCaches(): void {
        root.appResultCache = ({});
        root._publishedByKey = ({});
        root.watchSettingsIndex = false;
        root.watchQuickToggleRevision = false;
        root.watchBrowserSites = false;
        root.watchWebSuggest = false;
        root.watchKeybinds = false;
        root._phoneAppsWatched = false;
        AiSettingsIntegration.unload();
        QuickToggleRegistry.purge();
        if (typeof Fuzzy.cleanup === "function")
            Fuzzy.cleanup();
        AppSearch.purgeCaches();
        Qt.callLater(root.collectReleasedResults);
    }

    function clearResults() {
        // Invalidate callbacks before stopping processes: termination can emit
        // their final output. Nothing from the old query may repopulate caches.
        root._fileSearchGeneration++;
        root._contentSearchGeneration++;
        nonAppResultsTimer.stop();
        fileSearchDebounce.stop();
        contentSearchDebounce.stop();
        contentPublishTimer.stop();
        mathProc.pendingExpression = "";
        mathProc.running = false;
        fileProc.running = false;
        contentProc.running = false;
        fileProc.pending = [];
        contentProc.pending = [];
        root.results = [];
        root.fileResults = [];
        root.allFileResults = [];
        root.contentResults = [];
        root._fileQuery = "";
        root._contentQuery = "";
        root._fileQueryPrefixed = false;
        root.mathResult = "";
        root.mathExpression = "";
        root.selectedResult = null;
        root.processConfirmKey = "";
        root.confirmKey = "";
        // The warm indexes are released by `coldPurgeTimer`, not here.
        AiSettingsIntegration.purge();
        // Other close handlers still hold the ListModel and rowRefs during
        // this signal. Collect only after those handlers and deferred deletes.
        Qt.callLater(root.collectReleasedResults);
    }

    function collectReleasedResults(): void {
        if (!root.hasResultConsumer && typeof gc === "function")
            gc();
    }

    Component.onCompleted: Qt.callLater(() => {
        root.enforceAlwaysListAppsOverviewPolicy();
        root._scheduleResultsUpdate();
    })

    function enabledUtilityPrefixes(): var {
        const prefixes = Config.options.search.prefix;
        const values = [prefixes.action, prefixes.app];
        const modules = Config.options.search.modules;
        if (modules.fileBrowser) values.push(prefixes.fileBrowser);
        if (modules.fileSearch) values.push(prefixes.fileSearch);
        if (modules.fileContent) values.push(prefixes.fileContent);
        if (modules.math) values.push(prefixes.math);
        if (modules.shellCommand) values.push(prefixes.shellCommand);
        if (modules.webSearch) values.push(prefixes.webSearch);
        if (modules.windowSearch) values.push(prefixes.windowSearch);
        return values.filter(value => String(value ?? "").length > 0);
    }

    function ensurePrefix(prefix) {
        const knownPrefixes = SearchPanelRegistry.activePrefixes.concat(root.enabledUtilityPrefixes());
        if (knownPrefixes.some(existing => root.query.startsWith(existing))) {
            root.query = prefix + root.query.slice(1);
        } else {
            root.query = prefix + root.query;
        }
    }

    function normalizedAlias(value): string {
        return String(value ?? "").trim().toLowerCase();
    }

    function launchApplication(app): bool {
        if (!app)
            return false;
        AppUsage.recordLaunch(app.id);
        return GlobalStates.launchDesktopEntry(app, GlobalStates.activeSearchMonitor);
    }

    function aliasAvailable(entry): bool {
        const type = String(entry?.type ?? "");
        const target = String(entry?.target ?? "").trim();
        if (target.length === 0)
            return false;
        if (type === "app")
            return !!DesktopEntries.byId(target);
        if (type === "folder" || type === "command")
            return true;
        if (type !== "builtin")
            return false;
        const panel = SearchPanelRegistry.byId(target);
        if (panel)
            return panel.enabled();
        return target === "math" && Config.options.search.modules.math;
    }

    function executeAlias(entry): bool {
        if (!root.aliasAvailable(entry))
            return false;
        const type = String(entry?.type ?? "");
        const target = String(entry?.target ?? "").trim();
        if (type === "app")
            return root.launchApplication(DesktopEntries.byId(target));
        if (type === "folder") {
            root.query = root.fileBrowserQueryForPath(target);
            return true;
        }
        if (type === "command") {
            Quickshell.execDetached(["bash", "-c", target]);
            return true;
        }
        const panel = SearchPanelRegistry.byId(target);
        if (panel) {
            if (panel.id === "ai")
                root.query = Config.options.search.prefix.ai;
            else {
                root.query = "";
                GlobalStates.openSearchPanel(panel.id);
            }
            return true;
        }
        if (target === "math") {
            root.query = Config.options.search.prefix.math;
            return true;
        }
        return false;
    }

    function runCommandQuery(queryText: string) {
        let command = StringUtils.cleanPrefix(String(queryText ?? ""), Config.options.search.prefix.shellCommand).replace("file://", "");
        if (command.length === 0)
            return;
        Quickshell.execDetached(["bash", "-c", command.startsWith("sudo")
            ? `${Config.options.apps.terminal} fish -C '${StringUtils.shellSingleQuoteEscape(command)}'`
            : command]);
    }

    function openWebSearch(queryText: string) {
        const query = StringUtils.cleanPrefix(String(queryText ?? ""), Config.options.search.prefix.webSearch).trim();
        if (query.length === 0)
            return;
        let searchTerms = query;
        for (const site of Config.options.search.excludedSites)
            searchTerms += ` -site:${site}`;
        Qt.openUrlExternally(Config.options.search.engineBaseUrl + encodeURIComponent(searchTerms));
    }

    function askAiQuery(queryText: string) {
        const query = StringUtils.cleanPrefix(String(queryText ?? ""), Config.options.search.prefix.ai).trim();
        if (query.length === 0)
            return;
        // Query replacement rebuilds the list and may destroy the caller.
        Qt.callLater(() => root.query = Config.options.search.prefix.ai + query);
    }

    function fileBrowserQueryForPath(path): string {
        const home = FileUtils.trimFileProtocol(Directories.home).replace(/\/$/, "");
        const rawTarget = FileUtils.trimFileProtocol(String(path ?? ""));
        let target = rawTarget === "/" ? "/" : rawTarget.replace(/\/$/, "");
        if (target === "~")
            target = home;
        else if (target.startsWith("~/"))
            target = home + target.slice(1);
        else if (target.length === 0)
            target = home;
        else if (!target.startsWith("/"))
            target = home + "/" + target;
        let encoded = "";
        if (target === home)
            encoded = "/";
        else if (target.startsWith(home + "/"))
            encoded = target.slice(home.length) + "/";
        else
            encoded = "/" + target + "/";
        return Config.options.search.prefix.fileBrowser + encoded;
    }

    function queryUsesPrefix(value) {
        const prefixes = SearchPanelRegistry.activePrefixes.concat(root.enabledUtilityPrefixes());
        return prefixes.some(prefix => String(value ?? "").startsWith(prefix));
    }

    // Called from SearchItem to open settings - must be a QML function (not a JS closure)
    // so that GlobalStates is accessible in the correct QML context
    signal requestOpenSettings

    // Shared between the typed `:` query match below and the idle Suggestions
    // strip, so the two never drift into two different command lists.
    readonly property var systemControlDefinitions: [
        {
            cmd: "lock",
            label: Translation.tr("Lock Screen"),
            execute: () => Session.lock(),
            requiresConfirmation: false,
            icon: "lock",
            desc: Translation.tr("Lock the current session")
        },
        {
            cmd: "poweroff",
            label: Translation.tr("Shutdown PC"),
            execute: () => Session.poweroff(),
            requiresConfirmation: true,
            icon: "power_settings_new",
            desc: Translation.tr("Power off the computer")
        },
        {
            cmd: "reboot",
            label: Translation.tr("Reboot PC"),
            execute: () => Session.reboot(),
            requiresConfirmation: true,
            icon: "restart_alt",
            desc: Translation.tr("Restart the computer")
        },
        {
            cmd: "suspend",
            label: Translation.tr("Suspend PC"),
            execute: () => Session.suspend(),
            requiresConfirmation: false,
            icon: "bedtime",
            desc: Translation.tr("Put the computer to sleep")
        },
        {
            cmd: "restart",
            label: Translation.tr("Restart Quickshell"),
            execute: () => Quickshell.reload(),
            requiresConfirmation: false,
            icon: "refresh",
            desc: Translation.tr("Restart Quickshell shell seamlessly")
        }
    ]

    // One builder for the typed and idle rows, so neither can skip the
    // confirmation gate: the first press only arms it, the second runs it.
    function createSystemControlResult(definition: var): var {
        const isPendingConfirm = definition.requiresConfirmation && root.confirmKey === definition.cmd;
        return resultComp.createObject(null, {
            key: "sys:" + definition.cmd,
            name: isPendingConfirm ? definition.label + " (" + Translation.tr("Are you sure?") + ")" : definition.label,
            type: Translation.tr("System Control"),
            comment: isPendingConfirm ? Translation.tr("Press Enter again to confirm") : definition.desc,
            verb: isPendingConfirm ? Translation.tr("Confirm") : Translation.tr("Execute"),
            iconName: definition.icon,
            iconType: LauncherSearchResult.IconType.Material,
            requiresConfirmation: definition.requiresConfirmation,
            execute: () => {
                // The confirming press closes Search, and closing clears the
                // query, which clears `confirmKey` before this runs. A row built
                // after arming stays confirmed while the launcher goes away.
                const confirmed = isPendingConfirm
                    && (root.confirmKey === definition.cmd || !GlobalStates.overviewOpen);
                if (!definition.requiresConfirmation || confirmed) {
                    root.confirmKey = "";
                    definition.execute();
                    return;
                }
                root.confirmKey = definition.cmd;
                root._scheduleResultsUpdate();
            }
        });
    }

    /**
     * Application matching, as a cascade of increasingly forgiving passes.
     *
     * Each tier answers a different way of getting the query wrong, and the
     * order is the order of confidence — a later tier only ever adds names the
     * earlier ones did not already find:
     *
     *  1. the query as typed;
     *  2. the query mapped back through each keyboard layout, for when someone
     *     typed the right keys with the wrong layout active ("ашкуащч" is
     *     "firefox" on a Ukrainian map);
     *  3. Cyrillic transliterated to Latin, for a query that is spelled rather
     *     than mistyped;
     *  4. typo tolerance (Myers edit distance) — the one pass that will happily
     *     match something the user did not mean.
     *
     * Tiers 2–4 all run only on an empty first tier, which is what keeps them
     * free. Upstream runs the layout tiers unconditionally; that is five extra
     * fuzzy passes over the whole application list on every keystroke of every
     * query that already worked, and a wrong-layout query matches nothing
     * directly by definition — so there is nothing to gain by running them when
     * it did. Each tier is also behind its own switch.
     */
    function matchApplications(query: string): var {
        const matched = root._matchApplicationsImpl(query);
        if (AppSearch.debugSearch && query.length > 0)
            console.warn("[LauncherSearch] apps for", JSON.stringify(query), "->", matched.length,
                JSON.stringify(matched.slice(0, 5).map(e => e.name)),
                "shellApps=" + root.matchingShellApps(query).map(a => a.id).join(","));
        return matched;
    }

    function _matchApplicationsImpl(query: string): var {
        const primary = AppSearch.fuzzyQuery(query);
        const settings = Config.options.search.typoTolerance;
        const layoutsEnabled = settings?.keyboardLayouts !== false;
        const typosEnabled = settings?.enable === true;
        if (!layoutsEnabled && !typosEnabled)
            return primary;
        if (query.length === 0)
            return primary;

        const seenIds = new Set();
        for (let i = 0; i < primary.length; i++)
            seenIds.add(primary[i].id);

        const unseen = entries => {
            const kept = [];
            for (let i = 0; i < entries.length; i++) {
                const id = entries[i].id;
                if (seenIds.has(id))
                    continue;
                seenIds.add(id);
                kept.push(entries[i]);
            }
            return kept;
        };

        // Nothing below this point can help a query that already found its app.
        if (primary.length > 0)
            return primary;

        let extra = [];
        if (layoutsEnabled) {
            const variants = KeymapTranslation.translateAll(query);
            for (let i = 0; i < variants.length; i++)
                extra = extra.concat(unseen(AppSearch.fuzzyQuery(variants[i])));

            const transliterated = KeymapTranslation.transliterate(query);
            if (transliterated.length > 0 && transliterated !== query)
                extra = extra.concat(unseen(AppSearch.fuzzyQuery(transliterated)));
        }

        // The shell's own apps list as apps too: one that matches means the list is not
        // empty, and a typo guess would only crowd out the app the user named.
        if (typosEnabled && extra.length === 0 && root.matchingShellApps(query).length === 0)
            extra = extra.concat(unseen(AppSearch.typoQuery(query)));

        return primary.concat(extra);
    }

    function shellActionMatchTier(action: var, queryText: string): int {
        return SearchRanking.shellActionMatchTier(
            action?.name ?? "",
            Translation.tr(action?.name ?? ""),
            action?.keywords ?? [],
            queryText,
            action?.app === true
        );
    }

    function shellActionMatches(action: var, queryLower: string): bool {
        return root.shellActionMatchTier(action, queryLower) >= 0;
    }

    function matchingShellApps(query: string): var {
        const queryLower = query.trim().toLowerCase();
        if (!Config.options.search.modules.shellActions || queryLower.length === 0)
            return [];
        return ShellActionRegistry.actions.filter(action => action.app && action.searchable && action.enabled()
            && root.shellActionMatches(action, queryLower));
    }

    function isMathQuery(expr) {
        if (!Config.options.search.modules.math)
            return false;
        expr = expr.trim();
        if (expr.length === 0)
            return false;
        const prefixMath = Config.options.search.prefix.math;
        const hasPrefix = prefixMath && expr.startsWith(prefixMath);
        const hasDigitsAndOp = /^\d/.test(expr) && /[+\-\*\/^()%]/.test(expr);
        const hasFunc = /^(sqrt|sin|cos|tan|log|ln)\b/i.test(expr);
        // "10 usd to brl", "5 km em mi", "72 °F -> °C": a quantity, a unit, a target.
        const hasConversion = /^[-+]?\d[\d.,]*\s*[^\d\s]\S*(\s+\S+)?\s+(to|in|para|em|->)\s+-?[^\d\s]\S*$/i.test(expr);
        // Date arithmetic needs an operator, so "now playing" stays a search.
        const hasDate = /^(today|now|tomorrow|yesterday|hoje|agora|amanhã|ontem)\s*[+\-]\s*\d/i.test(expr) || /^days\s*\(/i.test(expr);
        return hasPrefix || hasDigitsAndOp || hasFunc || hasConversion || hasDate;
    }

    function isSettingsSearchQuery(queryText: string): bool {
        const query = String(queryText ?? "").trim();
        if (query.length < 2)
            return false;
        const reserved = SearchPanelRegistry.activePrefixes.concat(root.enabledUtilityPrefixes());
        return !reserved.some(prefix => query.startsWith(prefix));
    }

    function createSettingsResultObject(setting: var): var {
        const label = String(setting?.labelLocalized ?? setting?.label ?? setting?.key ?? "");
        const path = [
            setting?.pageNameLocalized ?? setting?.pageName ?? "",
            setting?.sectionTitleLocalized ?? setting?.sectionTitle ?? ""
        ].filter(part => String(part).length > 0).join(" › ");
        return resultComp.createObject(null, {
            key: "setting:" + String(setting?.key ?? label),
            name: label,
            type: Translation.tr("Setting"),
            verb: Translation.tr("Open"),
            iconName: String(setting?.icon ?? "tune"),
            iconType: LauncherSearchResult.IconType.Material,
            comment: path,
            category: "setting",
            settingRef: setting,
            keepOverviewOpen: true,
            execute: () => {
                const pageId = String(setting?.pageId ?? "");
                const subPage = String(setting?.subPage ?? "");
                const section = String(setting?.sectionTitleLocalized ?? setting?.sectionTitle ?? "");
                GlobalStates.overviewOpen = false;
                Qt.callLater(() => GlobalStates.openSettingsPage(pageId, subPage, section));
            }
        });
    }

    function createSettingsPanelResultObject(matchCount: int): var {
        const queryText = root.query.trim();
        const comment = matchCount > 0
            ? Translation.tr("%1 results for \"%2\"").arg(String(matchCount)).arg(queryText)
            : Translation.tr("Search settings for \"%1\"").arg(queryText);
        return resultComp.createObject(null, {
            key: "panel:settings",
            name: Translation.tr("Settings"),
            type: Translation.tr("Settings"),
            verb: Translation.tr("Open"),
            iconName: "settings",
            iconType: LauncherSearchResult.IconType.Material,
            comment,
            panelId: "settings",
            keepOverviewOpen: true,
            execute: () => GlobalStates.openSearchPanel("settings", "", queryText)
        });
    }

    function keybindMatches(queryText: string, limit: int): var {
        const terms = String(queryText ?? "").trim().toLocaleLowerCase().split(/\s+/).filter(term => term.length > 0);
        if (terms.length === 0)
            return [];
        const output = [];

        function collect(nodes, source, parentSection) {
            for (const node of Array.from(nodes ?? [])) {
                const section = String(node?.name ?? parentSection ?? "").trim() || Translation.tr("Keybinds");
                for (const binding of Array.from(node?.keybinds ?? [])) {
                    const keys = Array.from(binding?.mods ?? []).map(part => String(part))
                        .concat([String(binding?.key ?? "")]).filter(part => part.length > 0);
                    const name = String(binding?.comment ?? "").trim()
                        || `${String(binding?.dispatcher ?? "").trim()} ${String(binding?.params ?? "").trim()}`.trim();
                    const haystack = [section, name, keys.join(" "), binding?.dispatcher ?? "", binding?.params ?? ""]
                        .join(" ").toLocaleLowerCase();
                    if (keys.length > 0 && name.length > 0 && terms.every(term => haystack.includes(term))) {
                        output.push({
                            section,
                            source,
                            keys,
                            name,
                            dispatcher: String(binding?.dispatcher ?? "").trim(),
                            params: String(binding?.params ?? "").trim()
                        });
                    }
                }
                collect(node?.children, source, section);
            }
        }

        root.watchKeybinds = true;
        if (Config.options.search.modules.keybinds.includeDefaultBinds)
            collect(HyprlandKeybinds.defaultKeybinds?.children, "default", "");
        if (Config.options.search.modules.keybinds.includeUserBinds)
            collect(HyprlandKeybinds.userKeybinds?.children, "user", "");
        return output.slice(0, limit);
    }

    function createKeybindResultObject(binding: var): var {
        return resultComp.createObject(null, {
            key: "keybind:" + binding.keys.join("+") + ":" + binding.name,
            name: binding.name,
            type: Translation.tr("Keybind"),
            verb: binding.dispatcher.length > 0 ? Translation.tr("Run") : Translation.tr("Copy"),
            iconName: "keyboard",
            iconType: LauncherSearchResult.IconType.Material,
            comment: binding.section,
            keyHints: binding.keys,
            keepOverviewOpen: binding.dispatcher.length === 0,
            execute: () => HyprlandKeybinds.dispatchBinding(binding)
                || (Quickshell.clipboardText = binding.keys.join("+")),
            actions: [
                resultComp.createObject(null, {
                    name: Translation.tr("Copy shortcut"),
                    iconName: "content_copy",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => Quickshell.clipboardText = binding.keys.join("+")
                }),
                resultComp.createObject(null, {
                    name: Translation.tr("Open in Cheat Sheet"),
                    iconName: "help",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => GlobalStates.openCheatsheet("keybinds")
                })
            ]
        });
    }

    function searchPanelMatches(queryText: string): var {
        const terms = String(queryText ?? "").trim().toLocaleLowerCase().split(/\s+/).filter(Boolean);
        if (terms.length === 0)
            return [];
        return SearchPanelRegistry.enabledPanels.filter(panel => {
            if (panel.id === "ai")
                return false;
            const searchable = [panel.id, panel.label, ...(panel.keywords ?? [])]
                .join(" ").toLocaleLowerCase();
            return terms.every(term => searchable.includes(term));
        });
    }

    function createSearchPanelResult(panel, fallbackFlag) {
        const isFallback = fallbackFlag === true;
        return resultComp.createObject(null, {
            key: (isFallback ? "fallback:panel:" : "panel:") + panel.id,
            name: panel.label,
            iconName: panel.icon,
            iconType: LauncherSearchResult.IconType.Material,
            type: Translation.tr("Search panel"),
            verb: Translation.tr("Open"),
            comment: Translation.tr("Search tools"),
            panelId: panel.id,
            isFallback: isFallback,
            keepOverviewOpen: true,
            execute: () => {
                root.query = "";
                root.recordPanelUse(panel.id);
                GlobalStates.openSearchPanel(panel.id);
            }
        });
    }

    function liveSportsResults(queryText: string): var {
        if (!Config.options.search.modules.sports.enable || !(Config.options?.bar?.sports?.apiEnabled ?? true) || !SportsService.apiEnabled)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        const cutoff = Date.now() + 3 * 60 * 60 * 1000;
        return Array.from(SportsService.allGames ?? []).filter(game => {
            const date = new Date(game?.date);
            const upcoming = game?.state === "in" || (!isNaN(date.getTime()) && date.getTime() <= cutoff && date.getTime() >= Date.now() - 3 * 60 * 60 * 1000);
            if (!upcoming)
                return false;
            const haystack = [game?.name, game?.league, game?.home?.name, game?.away?.name].join(" ").toLocaleLowerCase();
            return query.length === 0 || haystack.includes(query);
        }).slice(0, 2);
    }

    function createLiveSportsResult(game: var): var {
        return resultComp.createObject(null, {
            key: "sports:" + String(game?.id ?? game?.name ?? ""),
            name: String(game?.home?.name ?? "") + " " + String(game?.home?.score ?? "") + " × " + String(game?.away?.score ?? "") + " " + String(game?.away?.name ?? ""),
            type: game?.state === "in" ? Translation.tr("Live") : Translation.tr("Upcoming game"),
            verb: Translation.tr("Open"),
            iconName: "sports_soccer",
            iconType: LauncherSearchResult.IconType.Material,
            comment: String(game?.league ?? "") + " · " + String(game?.status ?? ""),
            panelId: "sports",
            keepOverviewOpen: true,
            execute: () => GlobalStates.openSearchPanel("sports")
        });
    }

    function quicklinkMatches(queryText: string): var {
        if (!Config.options.search.modules.quicklinks.enable)
            return [];
        const query = String(queryText ?? "").trim();
        if (query.length === 0)
            return [];
        const [first, ...rest] = query.split(/\s+/);
        const alias = first.toLocaleLowerCase();
        return Array.from(Config.options.search.modules.quicklinks.links ?? [])
            .map(link => {
                const linkAlias = String(link?.alias ?? "").trim().toLocaleLowerCase();
                const name = String(link?.name ?? "").toLocaleLowerCase();
                const matches = linkAlias === alias || linkAlias.includes(alias) || name.includes(query.toLocaleLowerCase());
                return matches ? { link, remainder: rest.join(" "), exact: linkAlias === alias } : null;
            })
            .filter(Boolean)
            .sort((left, right) => Number(right.exact) - Number(left.exact));
    }

    function quicklinkUrl(match) {
        const url = String(match?.link?.url ?? "").trim();
        return url.split("{query}").join(encodeURIComponent(String(match?.remainder ?? "")));
    }

    function openQuicklink(match, forceCopy = false) {
        const url = root.quicklinkUrl(match);
        if (url.length === 0)
            return false;
        const openWith = String(match?.link?.openWith ?? "default");
        if (forceCopy || Config.options.search.modules.quicklinks.copyOnEnter || openWith === "copy") {
            Quickshell.clipboardText = url;
            return true;
        }
        if (openWith.startsWith("app:"))
            Quickshell.execDetached(["gtk-launch", openWith.slice(4), url]);
        else
            Quickshell.execDetached(["xdg-open", url]);
        return true;
    }

    function quicklinkFavicon(url) {
        const host = String(url ?? "").match(/^https?:\/\/([^\/?#:]+)/i)?.[1] ?? "";
        return host.length > 0
            ? "https://www.google.com/s2/favicons?domain=" + encodeURIComponent(host) + "&sz=64"
            : "";
    }

    function createQuicklinkResult(match: var): var {
        const link = match.link;
        const url = root.quicklinkUrl(match);
        let customImage = String(link?.iconPath ?? "").trim();
        if (customImage.startsWith("~/"))
            customImage = "file://" + Directories.home + customImage.slice(1);
        else if (customImage.startsWith("/"))
            customImage = "file://" + customImage;
        const fallbackImage = Config.options.search.modules.quicklinks.fetchFavicons
            ? root.quicklinkFavicon(url)
            : "";
        const imageSource = customImage || fallbackImage;
        const icon = imageSource || String(link?.icon ?? "").trim() || "link";
        return resultComp.createObject(null, {
            key: "quicklink:" + String(link.alias ?? url),
            name: String(link.name ?? link.alias ?? url),
            iconName: icon,
            iconType: imageSource.length > 0
                ? LauncherSearchResult.IconType.Image
                : LauncherSearchResult.IconType.Material,
            type: Translation.tr("Quicklink"),
            verb: Config.options.search.modules.quicklinks.copyOnEnter ? Translation.tr("Copy") : Translation.tr("Open"),
            comment: url,
            keepOverviewOpen: Config.options.search.modules.quicklinks.copyOnEnter,
            feedbackText: Config.options.search.modules.quicklinks.copyOnEnter ? Translation.tr("Link copied to clipboard") : "",
            execute: () => root.openQuicklink(match),
            actions: [
                resultComp.createObject(null, {
                    name: Translation.tr("Copy link"),
                    iconName: "content_copy",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => root.openQuicklink(match, true)
                }),
                resultComp.createObject(null, {
                    name: Translation.tr("Open link"),
                    iconName: "open_in_new",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.execDetached(["xdg-open", url]);
                    }
                })
            ]
        });
    }

    function rememberQuery(value) {
        if (!Config.options.search.history.enable || !Persistent.ready)
            return;
        const query = String(value ?? "").trim();
        if (query.length === 0)
            return;
        const prior = Array.from(Persistent.states.search.recentQueries ?? []).filter(item => item !== query);
        Persistent.states.search.recentQueries = [query].concat(prior).slice(0, Math.max(1, Config.options.search.history.maxItems));
    }

    function recentQuery(offset) {
        const entries = Array.from(Persistent.states.search.recentQueries ?? []);
        return offset >= 0 && offset < entries.length ? String(entries[offset]) : "";
    }

    function recordPanelUse(panelId) {
        if (!Config.options.search.frecencyData.trackPanels || !Persistent.ready)
            return;
        const rows = Array.from(Persistent.states.search.panelUsage ?? []);
        const id = String(panelId ?? "");
        const previous = rows.find(row => String(row?.id ?? "") === id) ?? ({ id: id, count: 0 });
        const next = rows.filter(row => String(row?.id ?? "") !== id);
        next.unshift({ id: id, count: Number(previous.count ?? 0) + 1, usedAt: Date.now() });
        Persistent.states.search.panelUsage = next.slice(0, 64);
    }

    function toggleFavorite(result) {
        if (!Config.options.search.favorites.enable || !result?.pinnable || !result?.key || !Persistent.ready)
            return false;
        const key = String(result.key);
        if (!/^(app:|panel:|quicklink:)/.test(key))
            return false;
        const prior = Array.from(Persistent.states.search.pinnedEntries ?? []);
        Persistent.states.search.pinnedEntries = prior.includes(key)
            ? prior.filter(entry => entry !== key)
            : [key].concat(prior).slice(0, 24);
        return true;
    }

    function favoriteResults() {
        if (!Config.options.search.favorites.enable)
            return [];
        const results = [];
        for (const key of Array.from(Persistent.states.search.pinnedEntries ?? [])) {
            if (key.startsWith("app:")) {
                const app = DesktopEntries.byId(key.slice(4));
                if (app)
                    results.push(root.createAppResultObject(app));
                continue;
            }
            if (key.startsWith("panel:")) {
                const panel = SearchPanelRegistry.byId(key.slice(6));
                if (panel?.enabled())
                    results.push(root.createSearchPanelResult(panel));
                continue;
            }
            if (key.startsWith("quicklink:")) {
                const link = Array.from(Config.options.search.modules.quicklinks.links ?? [])
                    .find(item => "quicklink:" + String(item?.alias ?? item?.url ?? "") === key);
                if (link)
                    results.push(root.createQuicklinkResult({ link: link, remainder: "" }));
            }
        }
        return results.map(result => Object.assign({}, result, { pinned: true, type: Translation.tr("Favorite") }));
    }

    // ========== Result keybinds ==========
    //
    // Ctrl+letter shortcuts the user binds to any result from its More actions.
    // A binding keeps the result's key plus what rebuilding it needs: apps,
    // panels, quick links and files resolve directly; anything else is rebuilt
    // from the query it was found with, which covers every provider that
    // answers synchronously (sites, settings, toggles, controls, aliases).
    readonly property var resultKeybinds: Persistent.ready ? Array.from(Persistent.states.search.resultKeybinds ?? []) : []
    readonly property bool resultKeybindsEnabled: Config.options.search.resultKeybinds?.enable ?? true

    function keybindableKey(result): string {
        let key = String(result?.key ?? "");
        if (key.startsWith("suggested:"))
            key = key.slice("suggested:".length);
        // Rows whose value changes with every query cannot be summoned later.
        if (key.length === 0 || result?.isFallback === true || /^(math:|fallback:|clip:|cmd:shell|web:search|websuggest:|engine:|url:open|ai:ask)/.test(key))
            return "";
        return key;
    }

    // Ctrl+K and Ctrl+P act on Search itself; A, C, V, X and Z edit the query.
    function reservedKeybindLetters(): var {
        const reserved = ["a", "c", "k", "p", "v", "x", "z"];
        for (const binding of Array.from(Config.options.search.keybindings ?? [])) {
            const actionId = String(binding?.actionId ?? "");
            const match = String(binding?.shortcut ?? "").replace(/\s+/g, "").toLowerCase().match(/^(?:ctrl|control)\+([a-z])$/);
            if (match && (actionId === "actions" || actionId === "favorite") && reserved.indexOf(match[1]) === -1)
                reserved.push(match[1]);
        }
        return reserved;
    }

    function keybindForKey(key: string): var {
        return root.resultKeybinds.find(binding => String(binding?.key ?? "") === key) ?? null;
    }

    function keybindForLetter(letter: string): var {
        const wanted = String(letter ?? "").toLowerCase();
        return root.resultKeybinds.find(binding => String(binding?.letter ?? "") === wanted) ?? null;
    }

    function setResultKeybind(result, letter: string): bool {
        const key = root.keybindableKey(result);
        const wanted = String(letter ?? "").toLowerCase();
        if (!Persistent.ready || key.length === 0 || !/^[a-z]$/.test(wanted) || root.reservedKeybindLetters().indexOf(wanted) !== -1)
            return false;
        // One letter per result and one result per letter: rebinding replaces both.
        const kept = root.resultKeybinds.filter(binding => binding?.key !== key && binding?.letter !== wanted);
        kept.push({
            letter: wanted,
            key: key,
            name: String(result?.name ?? ""),
            type: String(result?.type ?? ""),
            iconName: String(result?.iconName ?? ""),
            iconType: Number(result?.iconType ?? 0),
            filePath: String(result?.filePath ?? ""),
            query: String(root.query ?? "")
        });
        Persistent.states.search.resultKeybinds = kept.sort((a, b) => String(a.letter).localeCompare(String(b.letter)));
        return true;
    }

    function removeResultKeybind(letter: string): void {
        if (!Persistent.ready)
            return;
        const wanted = String(letter ?? "").toLowerCase();
        Persistent.states.search.resultKeybinds = root.resultKeybinds.filter(binding => binding?.letter !== wanted);
    }

    function resolveResultKeybind(binding): var {
        const key = String(binding?.key ?? "");
        if (key.startsWith("app:")) {
            const app = DesktopEntries.byId(key.slice(4));
            return app ? root.createAppResultObject(app) : null;
        }
        if (key.startsWith("panel:")) {
            const panel = SearchPanelRegistry.byId(key.slice(6));
            return panel?.enabled() ? root.createSearchPanelResult(panel) : null;
        }
        if (key.startsWith("quicklink:")) {
            const link = Array.from(Config.options.search.modules.quicklinks.links ?? [])
                .find(item => "quicklink:" + String(item?.alias ?? item?.url ?? "") === key);
            return link ? root.createQuicklinkResult({ link: link, remainder: "" }) : null;
        }
        const filePath = String(binding?.filePath ?? "");
        if (filePath.length > 0 && /^(fsearch:|fcontent:|file:)/.test(key)) {
            return resultComp.createObject(null, {
                key: key,
                name: String(binding?.name ?? filePath),
                filePath: filePath,
                execute: () => {
                    Quickshell.execDetached(["xdg-open", filePath]);
                }
            });
        }
        root.query = String(binding?.query ?? "");
        return root._computeResults().find(result => root.keybindableKey(result) === key) ?? null;
    }

    function runResultKeybind(letter: string): bool {
        if (!root.resultKeybindsEnabled)
            return false;
        const binding = root.keybindForLetter(letter);
        if (!binding)
            return false;
        const previousQuery = root.query;
        const result = root.resolveResultKeybind(binding);
        if (!result) {
            root.query = previousQuery;
            Quickshell.execDetached(["notify-send", "-a", "Shell", Translation.tr("Search keybind"),
                Translation.tr("Ctrl+%1 points to “%2”, which is no longer available").arg(String(binding.letter).toUpperCase()).arg(String(binding.name ?? ""))]);
            return true;
        }
        SearchResultActions.build(result, {})[0].execute();
        // Rows that keep Search open (toggles, controls) must not leave the
        // lookup query behind in the field. Panels clear it themselves.
        if (GlobalStates.overviewOpen && root.query !== previousQuery && !String(binding.key).startsWith("panel:"))
            root.query = previousQuery;
        return true;
    }

    // ========== Aliases from results ==========
    //
    // More actions → Add alias writes the same { alias, type, target } entries
    // the Settings form writes, for the result kinds an alias can open: apps,
    // Search panels and folders.
    function aliasTargetFor(result): var {
        const key = root.keybindableKey(result);
        if (key.startsWith("app:"))
            return { type: "app", target: key.slice(4) };
        if (key.startsWith("panel:"))
            return { type: "builtin", target: key.slice(6) };
        const filePath = String(result?.filePath ?? "");
        const isDirectory = String(result?.type ?? "") === Translation.tr("Directory") || key.endsWith("/");
        if (isDirectory && filePath.length > 0)
            return { type: "folder", target: filePath };
        return null;
    }

    function aliasMatchesTarget(entry, target): bool {
        return String(entry?.type ?? "") === target.type && String(entry?.target ?? "") === target.target;
    }

    function aliasForResult(result): var {
        const target = root.aliasTargetFor(result);
        if (!target)
            return null;
        return root.configuredAliases.find(entry => root.aliasMatchesTarget(entry, target)) ?? null;
    }

    function writeAliases(aliases): void {
        if (Persistent.ready)
            Persistent.states.search.aliases = aliases;
        if (Config.ready)
            Config.options.search.aliases = aliases;
    }

    /** Returns "" once saved; otherwise the reason it was not. */
    function saveAliasForResult(result, aliasText: string): string {
        const target = root.aliasTargetFor(result);
        const alias = String(aliasText ?? "").trim();
        if (!target)
            return Translation.tr("This result cannot have an alias");
        if (alias.length === 0)
            return Translation.tr("Type an alias first");
        if (/\s/.test(alias))
            return Translation.tr("An alias is a single word");
        if (root.queryUsesPrefix(alias))
            return Translation.tr("“%1” starts with a Search prefix").arg(alias);
        const normalized = root.normalizedAlias(alias);
        const clash = root.configuredAliases.find(entry => root.normalizedAlias(entry?.alias) === normalized && !root.aliasMatchesTarget(entry, target));
        if (clash)
            return Translation.tr("“%1” already opens %2").arg(alias).arg(String(clash.target ?? ""));
        // One alias per target: saving again renames it.
        const kept = root.configuredAliases.filter(entry => !root.aliasMatchesTarget(entry, target));
        kept.push({ alias: alias, type: target.type, target: target.target });
        root.writeAliases(kept);
        return "";
    }

    function removeAliasForResult(result): void {
        const target = root.aliasTargetFor(result);
        if (target)
            root.writeAliases(root.configuredAliases.filter(entry => !root.aliasMatchesTarget(entry, target)));
    }

    function snippetMatches(queryText: string): var {
        if (!Config.options.search.modules.snippets.enable)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length === 0)
            return [];
        return Array.from(Config.options.search.modules.snippets.items ?? []).filter(item => {
            const alias = String(item?.alias ?? "").toLocaleLowerCase();
            const name = String(item?.name ?? "").toLocaleLowerCase();
            return alias === query || alias.startsWith(query) || name.includes(query);
        });
    }

    function expandSnippet(item) {
        const date = Qt.formatDate(new Date(), "yyyy-MM-dd");
        return String(item?.text ?? item?.content ?? "")
            .split("{clipboard}").join(Quickshell.clipboardText ?? "")
            .split("{date}").join(date)
            .split("{cursor}").join("");
    }

    function createSnippetResult(item: var): var {
        const text = root.expandSnippet(item);
        return resultComp.createObject(null, {
            key: "text-snippet:" + String(item?.alias ?? item?.name ?? ""),
            name: String(item?.name ?? item?.alias ?? Translation.tr("Text snippet")),
            type: Translation.tr("Text snippet"),
            verb: Translation.tr("Copy"),
            iconName: "content_copy",
            iconType: LauncherSearchResult.IconType.Material,
            comment: text,
            execute: () => Quickshell.clipboardText = text
        });
    }

    readonly property var forceQuitPattern: /^(force\s*quit|force\s*kill|kill|quit|for[çc]ar\s*(?:fechar|sair)|matar|fechar|encerrar)(?:\s+(.*))?$/i

    function appDisplayName(className: string): string {
        return String(DesktopEntries.byId(className)?.name ?? DesktopEntries.byId(String(className).toLowerCase())?.name ?? className);
    }

    /**
     * Running apps for "force quit …", one row per process rather than per
     * window: a signal goes to a PID, and a browser with six windows is still
     * one app. Enter asks once, then sends SIGKILL; the actions offer the
     * gentle way, closing the app's windows, as well.
     */
    function forceQuitResults(queryText: string): var {
        if (!Config.options.search.modules.processes.enable)
            return [];
        const match = String(queryText ?? "").trim().match(root.forceQuitPattern);
        if (!match)
            return [];
        const filter = String(match[2] ?? "").trim().toLocaleLowerCase();
        const allRequested = /^(all|all apps|everything|todos|tudo|todos os apps)$/.test(filter);
        const terms = allRequested ? [] : filter.split(/\s+/).filter(Boolean);

        const byPid = new Map();
        for (const w of Array.from(HyprlandData.windowList ?? [])) {
            const pid = Number(w?.pid ?? 0);
            if (pid <= 0)
                continue;
            const haystack = `${w.class ?? ""} ${w.initialClass ?? ""} ${w.title ?? ""}`.toLocaleLowerCase();
            if (terms.length > 0 && !terms.every(term => haystack.includes(term)))
                continue;
            const app = byPid.get(pid) ?? { pid: pid, className: String(w.class || w.initialClass || ""), windows: [] };
            app.windows.push(w);
            byPid.set(pid, app);
        }
        const apps = Array.from(byPid.values());
        const rows = apps.map(app => root.createForceQuitResult(app));
        if (terms.length === 0 && apps.length > 1) {
            const quitAll = root.createQuitAllResult(apps);
            return allRequested ? [quitAll].concat(rows) : rows.concat([quitAll]);
        }
        return rows;
    }

    function closeWindowsOf(app: var): void {
        for (const w of app.windows)
            Hyprland.dispatch(`hl.dsp.window.close({window = "address:${w.address}"})`);
    }

    function createForceQuitResult(app: var): var {
        const key = "process:app:" + app.pid;
        const confirming = root.processConfirmKey === key;
        const name = root.appDisplayName(app.className);
        return resultComp.createObject(null, {
            key: key,
            name: confirming ? Translation.tr("%1 — press Enter again to force quit").arg(name) : name,
            type: Translation.tr("Running app"),
            verb: confirming ? Translation.tr("Confirm") : Translation.tr("Force quit"),
            iconName: AppSearch.guessIcon(app.className),
            iconType: LauncherSearchResult.IconType.System,
            comment: Translation.tr("PID %1 · %2 window(s) · %3").arg(String(app.pid)).arg(String(app.windows.length)).arg(String(app.windows[0]?.title ?? "")),
            keepOverviewOpen: !confirming,
            execute: () => {
                if (root.processConfirmKey !== key) {
                    root.processConfirmKey = key;
                    root._scheduleResultsUpdate();
                    return;
                }
                root.processConfirmKey = "";
                Quickshell.execDetached(["kill", "-KILL", String(app.pid)]);
            },
            actions: [resultComp.createObject(null, {
                    name: Translation.tr("Quit (close its windows)"),
                    iconName: "close",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => root.closeWindowsOf(app)
                }), resultComp.createObject(null, {
                    name: Translation.tr("Force quit now"),
                    iconName: "dangerous",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.execDetached(["kill", "-KILL", String(app.pid)]);
                    }
                })]
        });
    }

    function createQuitAllResult(apps: var): var {
        const key = "process:app:all";
        const confirming = root.processConfirmKey === key;
        const windowCount = apps.reduce((total, app) => total + app.windows.length, 0);
        return resultComp.createObject(null, {
            key: key,
            name: confirming ? Translation.tr("Quit all apps — press Enter again to confirm") : Translation.tr("Quit all apps"),
            type: Translation.tr("Running apps"),
            verb: confirming ? Translation.tr("Confirm") : Translation.tr("Quit all"),
            iconName: "cancel_presentation",
            iconType: LauncherSearchResult.IconType.Material,
            comment: Translation.tr("Closes %1 window(s) from %2 apps").arg(String(windowCount)).arg(String(apps.length)),
            keepOverviewOpen: !confirming,
            execute: () => {
                if (root.processConfirmKey !== key) {
                    root.processConfirmKey = key;
                    root._scheduleResultsUpdate();
                    return;
                }
                root.processConfirmKey = "";
                for (const app of apps)
                    root.closeWindowsOf(app);
            },
            actions: [resultComp.createObject(null, {
                    name: Translation.tr("Force quit all apps"),
                    iconName: "dangerous",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.execDetached(["kill", "-KILL"].concat(apps.map(app => String(app.pid))));
                    }
                })]
        });
    }

    function processMatches(queryText: string): var {
        if (!Config.options.search.modules.processes.enable)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2)
            return [];
        const terms = query.replace(/\b(kill|quit|process|processo|fechar)\b/g, "").trim().split(/\s+/).filter(Boolean);
        return Array.from(ResourceUsage.topProcesses ?? []).filter(process => {
            const name = String(process?.name ?? "").toLocaleLowerCase();
            return terms.length > 0 ? terms.every(term => name.includes(term)) : /\b(kill|quit|process|processo|fechar)\b/.test(query);
        });
    }

    function createProcessResult(process: var): var {
        const key = "process:" + String(process?.pid ?? "");
        const awaitingConfirmation = root.processConfirmKey === key;
        return resultComp.createObject(null, {
            key,
            name: awaitingConfirmation
                ? Translation.tr("%1 — press Enter again to quit").arg(String(process?.name ?? Translation.tr("Process")))
                : String(process?.name ?? Translation.tr("Process")),
            type: Translation.tr("Process"),
            verb: awaitingConfirmation ? Translation.tr("Confirm") : Translation.tr("Quit"),
            iconName: "cancel",
            iconType: LauncherSearchResult.IconType.Material,
            comment: Translation.tr("PID %1 · CPU %2% · RAM %3%").arg(String(process?.pid ?? "")).arg(String(process?.cpuPercent ?? 0)).arg(String(process?.memoryPercent ?? 0)),
            execute: () => {
                if (root.processConfirmKey === key) {
                    root.processConfirmKey = "";
                    Quickshell.execDetached(["kill", "-TERM", String(process?.pid ?? "")]);
                    return;
                }
                root.processConfirmKey = key;
                root._scheduleResultsUpdate();
            }
        });
    }

    function toolEntries(queryText: string): var {
        if (!Config.options.search.modules.tools.enable)
            return [];
        return DevToolsRegistry.inlineMatches(queryText);
    }

    function createToolResult(match: var): var {
        const tool = match.tool;
        const arg = match.arg || "";
        const typeLabel = tool.type === "generator" ? Translation.tr("Generator") : Translation.tr("Tool");

        return resultComp.createObject(null, {
            key: "tool:" + tool.id + (arg.length > 0 ? ":" + arg : ""),
            name: tool.name + (arg.length > 0 ? ` (${arg})` : ""),
            type: typeLabel,
            verb: Translation.tr("Execute & Copy"),
            iconName: tool.icon,
            iconType: LauncherSearchResult.IconType.Material,
            comment: arg.length > 0
                ? Translation.tr("Execute with argument and copy result")
                : (tool.type === "generator"
                    ? Translation.tr("Press Enter to generate and copy locally")
                    : Translation.tr("Press Enter to open in Tools panel")),
            keepOverviewOpen: true,
            feedbackText: Translation.tr("Result copied to clipboard"),
            execute: () => {
                if (tool.type === "generator" || arg.length > 0) {
                    const res = DevToolsRegistry.run(tool.id, arg, DevToolsRegistry.defaultOptionsFor(tool));
                    if (res.output) {
                        Quickshell.clipboardText = res.output;
                    }
                } else {
                    // Open the Tools panel filtered to this tool so it comes up
                    // pre-selected, instead of the unfiltered strip.
                    GlobalStates.openSearchPanel("tools", "", tool.id);
                }
            }
        });
    }

    function generatorEntries(queryText: string): var {
        return root.toolEntries(queryText);
    }

    function generatorValue(id: string): string {
        const tool = DevToolsRegistry.byId(id);
        const res = DevToolsRegistry.run(id, "", DevToolsRegistry.defaultOptionsFor(tool));
        return String(res.output ?? "");
    }

    function createGeneratorResult(entry: var): var {
        return root.createToolResult(entry);
    }

    // A row's switch follows the mode/routine it stands for: toggling one from
    // Search (the overview stays open) or a trigger firing redraws the rows.
    Connections {
        target: root.query.length > 0 && Config.options.modes.enable ? Modes : null
        function onModeStarted() { root._scheduleResultsUpdate(); }
        function onModeEnded() { root._scheduleResultsUpdate(); }
        function onRoutineStarted() { root._scheduleResultsUpdate(); }
        function onRoutineEnded() { root._scheduleResultsUpdate(); }
    }

    // "mode"/"modo"/"routine"/"rotina" (and plurals) list every entry of that
    // kind; anything else matches names. Active ones come first.
    function _modeKeywordHit(query: string, words: var): bool {
        return words.some(word => word.startsWith(query) || query.startsWith(word));
    }

    function modeMatches(queryText: string): var {
        if (!Config.options.modes.enable)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2)
            return [];
        const listAll = query.length >= 3 && root._modeKeywordHit(query, ["modes", "modos", "mode", "modo"]);
        return Array.from(Modes.modes ?? [])
            .filter(mode => listAll || [mode?.name, mode?.id, mode?.description].join(" ").toLocaleLowerCase().includes(query))
            .sort((a, b) => (Modes.activeModeId === b?.id) - (Modes.activeModeId === a?.id));
    }

    function createModeResult(mode: var): var {
        const id = String(mode?.id ?? "");
        const active = Modes.activeModeId === id;
        const description = String(mode?.description ?? "");
        return resultComp.createObject(null, {
            key: "mode:" + id, name: String(mode?.name ?? ""),
            type: active ? Translation.tr("Mode · active") : Translation.tr("Mode"),
            verb: active ? Translation.tr("Turn off") : Translation.tr("Activate"),
            iconName: String(mode?.icon ?? "routine"), iconType: LauncherSearchResult.IconType.Material,
            comment: active
                ? (description.length > 0 ? Translation.tr("Active · %1").arg(description) : Translation.tr("Active now"))
                : description,
            keepOverviewOpen: true, controlKind: "switch", controlValue: active,
            execute: () => Modes.toggle(id)
        });
    }

    function routineMatches(queryText: string): var {
        if (!Config.options.modes.enable)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2)
            return [];
        const listAll = query.length >= 3 && root._modeKeywordHit(query, ["routines", "rotinas", "routine", "rotina"]);
        return Array.from(Modes.routines ?? [])
            .filter(routine => listAll || [routine?.name, routine?.id].join(" ").toLocaleLowerCase().includes(query))
            .sort((a, b) => Modes.isRoutineRunning(b?.id) - Modes.isRoutineRunning(a?.id));
    }

    function createRoutineResult(routine: var): var {
        const id = String(routine?.id ?? "");
        // A `while` routine holds a state until stopped: it gets a switch. A
        // `once` routine just runs its actions, so it is a plain "Run" row.
        const holds = routine?.kind !== "once";
        const running = holds && Modes.isRoutineRunning(id);
        return resultComp.createObject(null, {
            key: "routine:" + id, name: String(routine?.name ?? id),
            type: running ? Translation.tr("Routine · running") : Translation.tr("Routine"),
            verb: running ? Translation.tr("Stop") : Translation.tr("Run"),
            iconName: String(routine?.icon ?? "bolt"), iconType: LauncherSearchResult.IconType.Material,
            comment: running ? Translation.tr("Running now")
                : (holds ? Translation.tr("Runs until stopped") : Translation.tr("Runs once")),
            keepOverviewOpen: holds, controlKind: holds ? "switch" : "", controlValue: running,
            execute: () => holds ? Modes.toggleRoutine(id) : Modes.runRoutine(id, "manual")
        });
    }

    /// System Health: "health" finds the app; any 2+ characters find open problems by
    /// title, unit, program or kind ("zeron", "crash", "battery").
    function healthMatches(queryText: string): var {
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2 || !(Config.options?.health?.enable ?? true))
            return [];
        const out = [];
        if ("system health".includes(query) || query.includes("health"))
            out.push({ app: true });
        for (const f of Array.from(HealthService.findings ?? [])) {
            if (HealthService.isSnoozed(f))
                continue;
            const d = f.data ?? {};
            const hay = [HealthText.title(f), d.unit, d.name, d.exe, d.model, f.kind,
                ...Array.from(d.packages ?? []).map(p => p.name)].join(" ").toLocaleLowerCase();
            if (hay.includes(query))
                out.push({ finding: f });
        }
        return out.slice(0, 6);
    }

    function createHealthResult(match: var): var {
        if (match.app) {
            const n = HealthService.attentionCount;
            return resultComp.createObject(null, {
                key: "health:app", name: Translation.tr("System Health"), type: Translation.tr("App"), verb: Translation.tr("Open"),
                iconName: "monitor_heart", iconType: LauncherSearchResult.IconType.Material,
                comment: n > 0 ? HealthText.plural(n, Translation.tr("%1 thing needs attention"), Translation.tr("%1 things need attention")) : Translation.tr("All clear"),
                execute: () => GlobalStates.openHealthApp("overview", "")
            });
        }
        const f = match.finding;
        return resultComp.createObject(null, {
            key: "health:" + String(f.id), name: HealthText.title(f), type: Translation.tr("System Health"), verb: Translation.tr("Open"),
            iconName: f.sev === "critical" ? "error" : f.sev === "warning" ? "warning" : "info",
            iconType: LauncherSearchResult.IconType.Material, comment: HealthText.detail(f, Date.now()),
            execute: () => HealthService.openFinding(String(f.id))
        });
    }

    function bluetoothMatches(queryText: string): var {
        if (!Config.options.search.modules.bluetooth)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2)
            return [];
        return Array.from(BluetoothStatus.friendlyDeviceList ?? []).filter(device => [device?.name, device?.address].join(" ").toLocaleLowerCase().includes(query));
    }

    function createBluetoothResult(device: var): var {
        return resultComp.createObject(null, {
            key: "bluetooth-device:" + String(device?.address ?? ""), name: String(device?.name ?? device?.address ?? ""),
            type: Translation.tr("Bluetooth device"), verb: device?.connected ? Translation.tr("Disconnect") : Translation.tr("Connect"),
            iconName: "bluetooth", iconType: LauncherSearchResult.IconType.Material,
            comment: String(device?.address ?? ""), keepOverviewOpen: true,
            execute: () => { if (device?.connected) device.disconnect(); else device.connect(); }
        });
    }

    // Phone services are lazy singletons: nothing here touches them until a
    // query has passed the config gates, so a shell without a phone never
    // creates them from Search.
    property bool _phoneAppsWatched: false
    Connections {
        target: root._phoneAppsWatched ? PhoneScrcpyService : null
        function onAppsChanged() {
            if (root.query.length > 0)
                root._scheduleResultsUpdate();
        }
    }
    Connections {
        target: root._phoneAppsWatched ? KdeConnectService : null
        function onAdbReachableChanged() {
            if (root.query.length > 0)
                root._scheduleResultsUpdate();
        }
    }

    function phoneAppMatches(queryText: string): var {
        if (!(Config.options.search.phoneApps?.enable ?? true) || Config.options.policies.phone === 0)
            return [];
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2)
            return [];
        root._phoneAppsWatched = true;
        if (!KdeConnectService.serviceEnabled || !KdeConnectService.adbReachable || !PhoneScrcpyService.appModeSupported)
            return [];
        const apps = PhoneScrcpyService.apps ?? [];
        if (apps.length === 0) {
            // The list normally arrives when ADB comes up; ask once if it has not.
            if (!PhoneScrcpyService.appsLoading && PhoneScrcpyService.appsError === "")
                PhoneScrcpyService.refreshApps();
            return [];
        }
        const ranked = [];
        for (const app of apps) {
            const name = String(app?.name ?? "").toLocaleLowerCase();
            const pkg = String(app?.package ?? "").toLocaleLowerCase();
            if (!pkg)
                continue;
            let rank = -1;
            if (name.startsWith(query))
                rank = 0;
            else if (name.split(/[\s._-]+/).some(word => word.startsWith(query)))
                rank = 1;
            else if (name.includes(query))
                rank = 2;
            else if (pkg.split(".").pop().startsWith(query))
                rank = 3;
            if (rank >= 0)
                ranked.push({ app, rank });
        }
        ranked.sort((a, b) => a.rank - b.rank || String(a.app.name).localeCompare(String(b.app.name)));
        const limit = Math.max(0, Config.options.search.phoneApps?.maxResults ?? 5);
        return ranked.slice(0, limit).map(entry => entry.app);
    }

    function createPhoneAppResult(app: var): var {
        const pkg = String(app.package);
        const iconPath = PhoneAppIconService.iconFor(pkg);
        const device = KdeConnectService.activeDeviceDisplayName;
        return resultComp.createObject(null, {
            key: "phoneapp:" + pkg,
            name: String(app.name || pkg),
            type: Translation.tr("Phone app"),
            comment: device ? Translation.tr("Android app on %1").arg(device) : Translation.tr("Android app"),
            verb: Translation.tr("Open"),
            iconName: iconPath ? "file://" + iconPath : "android",
            iconType: iconPath ? LauncherSearchResult.IconType.Image : LauncherSearchResult.IconType.Material,
            fallbackIconName: "android",
            execute: () => PhoneScrcpyService.openAppInMirror(pkg)
        });
    }

    function fallbackResults() {
        if (!Config.options.search.fallbacks.enable)
            return [];
        const actions = Array.from(Config.options.search.fallbacks.actions ?? []);
        const output = [];
        if (actions.includes("ai") && SearchPanelRegistry.aiPolicyEnabled)
            output.push(root.createResult({ key: "fallback:ai", name: Translation.tr("Ask AI"), type: Translation.tr("Fallback"), verb: Translation.tr("Open"), iconName: "auto_awesome", iconType: LauncherSearchResult.IconType.Material, keepOverviewOpen: true, execute: () => root.query = Config.options.search.prefix.ai + root.query }));
        if (actions.includes("web") && Config.options.search.modules.webSearch)
            output.push(root.createResult({ key: "fallback:web", name: Translation.tr("Search the web"), type: Translation.tr("Fallback"), verb: Translation.tr("Search"), iconName: "travel_explore", iconType: LauncherSearchResult.IconType.Material, execute: () => Qt.openUrlExternally(Config.options.search.engineBaseUrl + encodeURIComponent(root.query)) }));
        if (actions.includes("tasks") && SearchPanelRegistry.byId("tasks")?.enabled())
            output.push(root.createSearchPanelResult(SearchPanelRegistry.byId("tasks"), true));
        if (actions.includes("calendar") && SearchPanelRegistry.byId("calendar")?.enabled())
            output.push(root.createSearchPanelResult(SearchPanelRegistry.byId("calendar"), true));
        return output;
    }

    function cheatsheetTabMatches(queryText: string): var {
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2 || !Config.options.search.modules.cheatsheet.enable)
            return [];
        const tabs = [
            { id: "keybinds", label: Translation.tr("Keybinds"), icon: "keyboard", keywords: ["keybinds", "atalhos", "shortcuts", "binds"], enabled: true },
            { id: "commands", label: Translation.tr("Commands"), icon: "terminal", keywords: ["commands", "comandos", "cmd"], enabled: Config.options.cheatsheet.enableCommands },
            { id: "elements", label: Translation.tr("Elements"), icon: "experiment", keywords: ["periodic", "elements", "tabela periódica"], enabled: Config.options.cheatsheet.enablePeriodicTable },
            { id: "aminoAcids", label: Translation.tr("Amino acids"), icon: "biotech", keywords: ["amino", "aminoácidos", "protein"], enabled: Config.options.cheatsheet.enableAminoAcids },
            { id: "workspaces", label: Translation.tr("Workspaces"), icon: "dashboard", keywords: ["workspaces", "layouts", "perfis"], enabled: Config.options.cheatsheet.enableWorkspaceProfiles }
        ];
        return tabs.filter(tab => tab.enabled && tab.keywords.some(keyword => keyword.includes(query)));
    }

    function noteMatches(queryText, limit) {
        const max = limit !== undefined ? limit : 5;
        const query = String(queryText ?? "").trim().toLocaleLowerCase();
        if (query.length < 2 || !(Config.options.notes?.enable ?? true) || !NotesService.ready)
            return [];
        const allNotes = Array.from(NotesService.notes ?? []);
        const matches = [];
        for (let i = 0; i < allNotes.length; i++) {
            const note = allNotes[i];
            const title = String(note.title ?? "").toLocaleLowerCase();
            const preview = String(note.preview ?? "").toLocaleLowerCase();
            const tags = Array.isArray(note.tags) ? note.tags.join(" ").toLocaleLowerCase() : "";
            if (title.includes(query) || tags.includes(query) || preview.includes(query)) {
                matches.push(note);
                if (matches.length >= max)
                    break;
            }
        }
        return matches;
    }

    // Instantly evaluate simple arithmetic using JS — no qalc needed
    // Only allows digits, basic operators, parens, dots, spaces — safe subset
    /**
     * What people type, rewritten into what qalc parses.
     *
     * qalc reads "20% of 150" as a remainder, knows no Portuguese connectives,
     * and answers "5 km to mi" in mixed units ("3 mi + 188 yd") unless the
     * target unit carries a leading "-".
     */
    function normalizeMathExpression(expr: string): string {
        let text = String(expr ?? "").trim();
        const prefixMath = Config.options.search.prefix.math;
        if (prefixMath && text.startsWith(prefixMath))
            text = text.slice(prefixMath.length).trim();
        text = text.replace(/^hoje\b/i, "today").replace(/^agora\b/i, "now")
            .replace(/^amanhã\b/i, "tomorrow").replace(/^ontem\b/i, "yesterday");
        text = text.replace(/(\d)\s*%\s+(?:of|de|do|da)\s+/gi, "$1% * ");
        const conversion = text.match(/^(.*\S)\s+(?:to|in|para|em|->)\s+(-?)(\S+)$/i);
        if (conversion) {
            let source = conversion[1];
            let target = conversion[3];
            const namedFormat = /^(hex|bin|oct|base|bases|roman|fraction|time|utc|calendars?|factors|partial|optimal|prefix)$/i.test(target);
            // qalc reads lowercase "cup" as a volume; currency codes go uppercase.
            if (!namedFormat && root.isCurrencyExpression(source) && /^[a-z]{3}$/i.test(target))
                target = target.toUpperCase();
            else if (root.isCurrencyExpression(target))
                source = source.replace(/(\d\s*)([a-z]{3})$/i, (match, amount, code) => amount + code.toUpperCase());
            text = `${source} to ${namedFormat ? conversion[2] : "-"}${target}`;
        }
        return text;
    }

    function isCurrencyExpression(expr: string): bool {
        const text = String(expr ?? "");
        return /\b[A-Z]{3}\b/.test(text)
            || /[$€£¥₿]|\b(usd|brl|eur|gbp|jpy|btc|cad|aud|chf|ars|dollars?|euros?|reais|real|pounds?|yen)\b/i.test(text);
    }

    function recordCalculation(expression: string, result: string): void {
        const expressionText = String(expression ?? "").trim();
        const value = String(result ?? "").trim();
        if (value.length === 0 || !Persistent.ready)
            return;
        const kept = Array.from(Persistent.states.search.calculatorHistory ?? [])
            .filter(entry => String(entry?.expression ?? "") !== expressionText);
        kept.unshift({ expression: expressionText, result: value, time: Date.now() });
        Persistent.states.search.calculatorHistory = kept.slice(0, Math.max(1, Config.options.search.calculator.historyMaxItems));
    }

    function removeCalculation(index: int): void {
        const history = Array.from(Persistent.states.search.calculatorHistory ?? []);
        history.splice(index, 1);
        Persistent.states.search.calculatorHistory = history;
        root._scheduleResultsUpdate();
    }

    // The math prefix alone ("=") lists what was copied from the calculator.
    function calculatorHistoryResults(): var {
        const history = Array.from(Persistent.states.search.calculatorHistory ?? []);
        const rows = history.map((entry, index) => resultComp.createObject(null, {
            key: "math:history:" + String(entry?.time ?? index),
            name: String(entry?.result ?? ""),
            comment: String(entry?.expression ?? "") + " · " + Qt.formatDateTime(new Date(Number(entry?.time ?? 0)), Qt.locale().dateTimeFormat(Locale.ShortFormat)),
            type: Translation.tr("Calculator history"),
            verb: Translation.tr("Copy"),
            iconName: "history",
            iconType: LauncherSearchResult.IconType.Material,
            fontType: LauncherSearchResult.FontType.Monospace,
            execute: () => {
                Quickshell.clipboardText = String(entry?.result ?? "");
            },
            actions: [resultComp.createObject(null, {
                    name: Translation.tr("Edit expression"),
                    iconName: "edit",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        root.query = String(Config.options.search.prefix.math) + String(entry?.expression ?? "");
                    }
                }), resultComp.createObject(null, {
                    name: Translation.tr("Remove from history"),
                    iconName: "delete",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => root.removeCalculation(index)
                })]
        }));
        if (rows.length > 0) {
            rows.push(resultComp.createObject(null, {
                key: "math:history:clear",
                name: Translation.tr("Clear calculator history"),
                type: Translation.tr("Calculator history"),
                verb: Translation.tr("Clear"),
                iconName: "delete_sweep",
                iconType: LauncherSearchResult.IconType.Material,
                keepOverviewOpen: true,
                execute: () => {
                    Persistent.states.search.calculatorHistory = [];
                    root._scheduleResultsUpdate();
                }
            }));
        }
        return rows;
    }

    function jsEvalMath(expr) {
        expr = expr.trim();
        const prefixMath = Config.options.search.prefix.math;
        // Strip leading math prefix if present
        if (prefixMath && expr.startsWith(prefixMath))
            expr = expr.slice(prefixMath.length).trim();
        // Only allow safe chars: digits, operators, parens, dot, space
        const isSafe = /^[\d\s\+\-\*\/\.\(\)%]+$/.test(expr);
        const hasOp = /[\+\-\*\/\%]/.test(expr);
        if (!isSafe || !hasOp)
            return null;
        try {
            // eslint-disable-next-line no-eval
            const result = eval(expr);
            if (typeof result === 'number' && isFinite(result)) {
                // Format nicely: trim trailing zeros for floats
                return String(result);
            }
        } catch (e) {
            // Silently ignore eval errors
        }
        return null;
    }

    // Load user action scripts from ~/.config/illogical-impulse/actions/
    // Uses FolderListModel to auto-reload when scripts are added/removed
    property var userActionScripts: {
        const actions = [];
        for (let i = 0; i < userActionsFolder.count; i++) {
            const fileName = userActionsFolder.get(i, "fileName");
            const filePath = userActionsFolder.get(i, "filePath");
            if (fileName && filePath) {
                const actionName = fileName.replace(/\.[^/.]+$/, ""); // strip extension
                actions.push({
                    action: actionName,
                    execute: (path => args => {
                                Quickshell.execDetached([path, ...(args ? args.split(" ") : [])]);
                            })(FileUtils.trimFileProtocol(filePath.toString()))
                });
            }
        }
        return actions;
    }

    FolderListModel {
        id: userActionsFolder
        folder: Qt.resolvedUrl(Directories.userActions)
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Name
    }

    property var searchActions: [
        {
            action: "accentcolor",
            execute: args => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color", ...(args != '' ? [`${args}`] : [])]);
            }
        },
        {
            action: "dark",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "dark", "--noswitch"]);
            }
        },
        {
            action: "konachanwallpaper",
            execute: () => {
                Quickshell.execDetached([Quickshell.shellPath("scripts/colors/random/random_konachan_wall.sh")]);
            }
        },
        {
            action: "light",
            execute: () => {
                Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--mode", "light", "--noswitch"]);
            }
        },
        {
            action: "superpaste",
            execute: args => {
                if (!/^(\d+)/.test(args.trim())) {
                    // Invalid if doesn't start with numbers
                    Quickshell.execDetached(["notify-send", Translation.tr("Superpaste"), Translation.tr("Usage: <tt>%1superpaste NUM_OF_ENTRIES[i]</tt>\nSupply <tt>i</tt> when you want images\nExamples:\n<tt>%1superpaste 4i</tt> for the last 4 images\n<tt>%1superpaste 7</tt> for the last 7 entries").arg(Config.options.search.prefix.action), "-a", "Shell"]);
                    return;
                }
                const syntaxMatch = /^(?:(\d+)(i)?)/.exec(args.trim());
                const count = syntaxMatch[1] ? parseInt(syntaxMatch[1]) : 1;
                const isImage = !!syntaxMatch[2];
                Cliphist.superpaste(count, isImage);
            }
        },
        {
            action: "todo",
            execute: args => {
                Todo.addTask(args);
            }
        },
        {
            action: "wallpaper",
            execute: () => {
                Hyprland.dispatch(`hl.dsp.global("quickshell:wallpaperSelectorToggle")`);
            }
        },
        {
            action: "settings",
            execute: () => {
                GlobalStates.policiesPanelOpen = !GlobalStates.policiesPanelOpen;
            }
        },
        {
            action: "wipeclipboard",
            execute: () => {
                Cliphist.wipe();
            }
        },
        {
            action: "genius",
            execute: args => {
                if (!args || args.trim().length === 0) {
                    Quickshell.execDetached(["notify-send", "Genius API", Translation.tr("Usage: /genius YOUR_API_KEY"), "-a", "Shell"]);
                    return;
                }
                KeyringStorage.setNestedField(["apiKeys", "genius"], args.trim());
                Quickshell.execDetached(["notify-send", "Genius API", Translation.tr("API key saved!"), "-a", "Shell"]);
            }
        },
        {
            action: "songrec",
            execute: () => {
                SongRec.toggleRunning(true);
            }
        },
    ]

    // Combined built-in and user actions
    property var allActions: searchActions.concat(userActionScripts)

    property string mathResult: ""
    property string confirmKey: ""
    property bool clipboardWorkSafetyActive: {
        const enabled = Config.options.workSafety.enable.clipboard;
        const sensitiveNetwork = (StringUtils.stringListContainsSubstring(Network.networkName.toLowerCase(), Config.options.workSafety.triggerCondition.networkNameKeywords));
        return enabled && sensitiveNetwork;
    }

    function containsUnsafeLink(entry) {
        if (entry == undefined)
            return false;
        const unsafeKeywords = Config.options.workSafety.triggerCondition.linkKeywords;
        return StringUtils.stringListContainsSubstring(entry.toLowerCase(), unsafeKeywords);
    }

    Timer {
        id: nonAppResultsTimer
        interval: Math.max(150, Config.options.search.nonAppResultDelay)
        onTriggered: {
            let expr = root.query;
            if (expr.startsWith(Config.options.search.prefix.math))
                expr = expr.slice(Config.options.search.prefix.math.length);
            mathProc.calculateExpression(expr);
        }
    }

    onQueryChanged: {
        root.selectedResult = null;
        const suggestText = root._webSuggestText();
        if (suggestText.length > 0) {
            root.watchWebSuggest = true;
            WebSuggest.request(suggestText);
        } else if (root.watchWebSuggest) {
            WebSuggest.request("");
        }
        root.processConfirmKey = "";
        root._fileSearchGeneration++;
        nonAppResultsTimer.stop();
        contentPublishTimer.stop();
        mathProc.pendingExpression = "";
        fileProc.pending = [];
        contentProc.pending = [];
        // Settings rows can only appear while a query exists, so this is the
        // moment the index-ready watch becomes meaningful (and the Ai graph
        // becomes worth constructing).
        if (root.query.length > 0 && !root.watchSettingsIndex && (Config.options?.search?.modules?.settingsToggles?.enable ?? false) && root.isSettingsSearchQuery(root.query))
            root.watchSettingsIndex = true;
        fileProc.running = false;
        mathProc.running = false; // Stop active math calculation instantly to resolve race conditions and QML coalescing

        // Files are the slow lane: a process launch and a filesystem walk. The
        // walk is queued, never run from the keystroke itself, and the in-flight
        // one was already cancelled above.
        const fileExpression = root.fileSearchExpression(root.query);
        root._fileQueryPrefixed = root.queryIsFileSearchPrefixed(root.query);
        const fileMinimum = root._fileQueryPrefixed
            ? 2
            : Math.max(2, Config.options.search.fileSearch?.minimumQueryLength ?? 3);
        if (fileExpression.length >= fileMinimum) {
            // Assigning `[]` over `[]` is still a new reference, so it emits a
            // change and buys a second full recomputation of the result set
            // for a list that did not change.
            if (root._fileQuery !== fileExpression) {
                if (root.fileResults.length > 0)
                    root.fileResults = [];
                if (root.allFileResults.length > 0)
                    root.allFileResults = [];
            }
            root._fileQuery = fileExpression;
            fileSearchDebounce.restart();
        } else {
            fileSearchDebounce.stop();
            root._fileQuery = "";
            if (root.fileResults.length > 0)
                root.fileResults = [];
            if (root.allFileResults.length > 0)
                root.allFileResults = [];
        }

        // Content search follows the same queue-and-cancel shape as files.
        root._contentSearchGeneration++;
        contentProc.running = false;
        const contentExpression = root.contentSearchExpression(root.query);
        if (contentExpression.length >= Math.max(2, Config.options.search.fileContent.minimumQueryLength)) {
            if (root._contentQuery !== contentExpression && root.contentResults.length > 0)
                root.contentResults = [];
            root._contentQuery = contentExpression;
            contentSearchDebounce.restart();
        } else {
            contentSearchDebounce.stop();
            root._contentQuery = "";
            if (root.contentResults.length > 0)
                root.contentResults = [];
        }

        if (!root.isMathQuery(root.query)) {
            root.mathResult = "";
        } else {
            // Try instant JS eval first for simple arithmetic
            const instant = root.jsEvalMath(root.query);
            if (instant !== null) {
                root.mathExpression = root.normalizeMathExpression(root.query);
                root.mathResult = instant;
            } else {
                root.mathResult = "";
                nonAppResultsTimer.restart();
            }
        }
        root.confirmKey = "";

        // Schedule results recomputation (debounced to avoid per-keystroke stutter)
        root._scheduleResultsUpdate();
    }

    // The expression the visible math result answers, for its row and history.
    property string mathExpression: ""

    Process {
        id: mathProc
        property string pendingExpression: ""
        function calculateExpression(expression) {
            const normalized = root.normalizeMathExpression(expression);
            mathProc.running = false;
            mathProc.pendingExpression = normalized;
            const command = ["qalc", "-t"];
            // qalc answers from its last cached rates, however old. `-e`
            // fetches fresh ones first (about two seconds), so it is only paid
            // once a day, by the first currency conversion.
            const ratesAge = Date.now() - Number(Persistent.states.search.exchangeRatesUpdatedAt ?? 0);
            if (Config.options.search.calculator.updateExchangeRates && Persistent.ready
                    && root.isCurrencyExpression(normalized) && ratesAge > 24 * 60 * 60 * 1000) {
                command.push("-e");
                Persistent.states.search.exchangeRatesUpdatedAt = Date.now();
            }
            command.push(normalized);
            mathProc.command = command;
            mathProc.running = true;
        }
        stdout: StdioCollector {
            id: mathCollector
            onStreamFinished: {
                if (!root.hasResultConsumer || mathProc.pendingExpression.length === 0
                        || mathProc.pendingExpression !== root.normalizeMathExpression(root.query))
                    return;
                const r = mathCollector.text.trim();
                // qalc echoes back text it could not evaluate; that is no answer.
                if (r.length === 0 || r === mathProc.pendingExpression)
                    return;
                // qalc will turn "10 things to do" into a derived unit. A real
                // conversion answers in the unit that was asked for: the result
                // names it ("BRL 51", "0 °C") or ends in its abbreviation
                // ("1.5 h" for "hours").
                const conversion = mathProc.pendingExpression.match(/\sto\s+-?(\S+)$/);
                if (conversion) {
                    const target = conversion[1].toLowerCase();
                    const resultUnit = String(r.match(/([^\d\s.,+\-−×]+)\s*$/)?.[1] ?? "").toLowerCase();
                    const cleanUnit = resultUnit.replace(/[°º]/g, "");
                    // A currency answer is its symbol and a plain number: "₸44316.68", "Kč 2144.2".
                    const currencyAnswer = /^[−-]?[^\d\s()+\-−×\/·]{1,3} ?\d[\d.,]*(?:E[−-]?\d+)?$/;
                    const isCurrency = (root.isCurrencyExpression(target) || /^[a-z]{3}$/i.test(target)) && currencyAnswer.test(r);
                    const namesTarget = r.toLowerCase().includes(target)
                        || (resultUnit.length > 0 && target.startsWith(resultUnit))
                        || (cleanUnit.length > 0 && target.startsWith(cleanUnit))
                        || isCurrency;
                    if (!namesTarget)
                        return;
                }
                {
                    root.mathExpression = mathProc.pendingExpression;
                    root.mathResult = r;
                }
            }
        }
    }

    // ========== File search ==========
    //
    // Every other source in this service answers from memory. This one shells
    // out and walks a directory tree, so it is the only one that has to stay
    // off the keystroke path entirely: the query queues a walk, the rest of the
    // results render immediately, and the list simply grows when files arrive.
    // Keep the complete ranked snapshot as well: the Search surface uses its
    // configured preview length, while File Browser can present every match.
    property var fileResults: []
    property var allFileResults: []
    property string _fileQuery: ""
    property bool _fileQueryPrefixed: false
    property int _fileSearchGeneration: 0
    readonly property string fileSearchQuery: root._fileQuery

    /// Set by a launcher that shows file matches for any plain query — the tablet app
    /// drawer, while it is up — regardless of Search's own inline setting. Released by
    /// that launcher when it closes, so Search keeps its configured behaviour.
    property bool forceInlineFileSearch: false
    /// Where that launcher wants the walk to start instead of `fileSearchDirectory`.
    /// "/" walks the whole system, minus the virtual and volatile trees below.
    property string fileSearchDirectoryOverride: ""

    readonly property bool fileSearchInlineEnabled: root.forceInlineFileSearch
        || (Config.options.search.modules.fileSearch
            && (Config.options.search.fileSearch?.inlineResults ?? false)
            && SearchResultSectionRegistry.activeOrder.indexOf("files") !== -1)

    /// Never worth walking from "/": kernel and device views that are not files anyone
    /// saved, caches, and trees that are huge and belong to package managers. Anchored
    /// with a leading slash so a project folder that happens to be called "run" or "cache"
    /// is still found.
    readonly property var systemExcludedDirectories: ["/proc", "/sys", "/dev", "/run", "/tmp", "/var/tmp",
        "/var/cache", "/var/log", "/var/lib/flatpak", "/var/lib/containers", "/var/lib/docker",
        "/snap", "/nix", "/lost+found", "/boot"]

    function queryIsFileSearchPrefixed(query: string): bool {
        const prefix = String(Config.options.search.prefix.fileSearch ?? "");
        return Config.options.search.modules.fileSearch && prefix.length > 0 && query.startsWith(prefix);
    }

    /**
     * The expression the walk should run for, or "" for "do not walk".
     *
     * The prefixed form is an explicit request and always runs. The inline form
     * is a side effect of an ordinary query, so it stays out of the way of text
     * that already belongs to something else — another prefix, or a sum.
     */
    function fileSearchExpression(query: string): string {
        if (root.queryIsFileSearchPrefixed(query))
            return query.slice(String(Config.options.search.prefix.fileSearch).length).trim();
        if (!root.fileSearchInlineEnabled)
            return "";
        if (root.queryUsesPrefix(query) || root.isMathQuery(query))
            return "";
        return query.trim();
    }

    /**
     * fd's traversal order is not relevance order, so ordering is rebuilt here.
     *
     * A hit on the entry's own name is what the user meant; one that exists only
     * somewhere up the path is a weak fallback. Shallow beats deep — "downloads"
     * almost always means the folder, not a file six levels inside it.
     */
    function rankFilePaths(paths, query, limit): var {
        const tokens = String(query).toLowerCase().split(/\s+/).filter(token => token.length > 0);
        if (tokens.length === 0)
            return limit > 0 ? paths.slice(0, limit) : paths.slice();

        const scored = [];
        for (let i = 0; i < paths.length; i++) {
            const path = paths[i];
            const trimmed = path.endsWith("/") ? path.slice(0, -1) : path;
            const base = trimmed.slice(trimmed.lastIndexOf("/") + 1).toLowerCase();

            let matchedInName = 0;
            for (let t = 0; t < tokens.length; t++) {
                if (base.indexOf(tokens[t]) !== -1)
                    matchedInName++;
            }

            let score = matchedInName * 200;
            if (matchedInName === tokens.length)
                score += 300;
            if (base.startsWith(tokens[0]))
                score += 200;
            if (base === tokens.join(" "))
                score += 400;
            score -= trimmed.split("/").length * 8;
            score -= base.length;

            scored.push({
                path: path,
                score: score
            });
        }
        scored.sort((a, b) => b.score - a.score);

        const ranked = [];
        const count = limit > 0 ? Math.min(scored.length, limit) : scored.length;
        for (let i = 0; i < count; i++)
            ranked.push(scored[i].path);
        return ranked;
    }

    /**
     * "Send to phone" actions for a file row. Folders are left out: neither
     * KDE Connect's share plugin nor the LocalSend CLI sends a directory.
     */
    function phoneShareActions(path: string, isDirectory: bool): var {
        if (isDirectory || !(Config.options.search.modules.phoneShare?.enable ?? true))
            return [];
        const actions = [];
        const fileName = path.slice(path.lastIndexOf("/") + 1);
        const device = KdeConnectService.activeDevice;
        if (KdeConnectService.available && device?.reachable && device?.paired) {
            actions.push(resultComp.createObject(null, {
                name: Translation.tr("Send to %1").arg(String(device.name || Translation.tr("phone"))),
                iconName: "mobile_share",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => {
                    const url = "file://" + path.split("/").map(part => encodeURIComponent(part)).join("/");
                    KdeConnectService.shareUrl(device.id, url);
                    Quickshell.execDetached(["notify-send", "-a", "Shell", "KDE Connect",
                        Translation.tr("Sending %1 to %2").arg(fileName).arg(String(device.name ?? ""))]);
                }
            }));
        }
        if (LocalSend.available) {
            actions.push(resultComp.createObject(null, {
                name: Translation.tr("Send with LocalSend"),
                iconName: "share",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => {
                    // The dashboard's LocalSend dialog picks the device and
                    // sends whatever is queued here.
                    LocalSend.clearDroppedFiles();
                    LocalSend.addDroppedFile("file://" + path);
                    GlobalStates.localSendDialogPending = true;
                    GlobalStates.overviewOpen = false;
                    GlobalStates.sidebarRightOpen = true;
                }
            }));
        }
        return actions;
    }

    function shortenHomePath(path: string): string {
        const home = FileUtils.trimFileProtocol(Directories.home);
        if (home.length > 0 && path.startsWith(home))
            return "~" + path.slice(home.length);
        return path;
    }

    /**
     * Symbol per file kind.
     *
     * Built once into a lookup rather than walked as a switch: it is consulted
     * for every file row of every result update, and a row without an icon reads
     * as a broken row.
     */
    readonly property var fileIconsByExtension: {
        const groups = [
            ["image", ["png", "jpg", "jpeg", "webp", "gif", "bmp", "tif", "tiff", "svg", "svgz", "ico", "avif", "heic", "heif", "psd", "xcf", "raw", "cr2", "nef", "dng"]],
            ["movie", ["mp4", "mkv", "webm", "mov", "avi", "flv", "wmv", "m4v", "mpg", "mpeg", "3gp", "ogv", "ts", "m2ts"]],
            ["music_note", ["mp3", "flac", "wav", "ogg", "opus", "m4a", "aac", "wma", "aiff", "mid", "midi"]],
            ["picture_as_pdf", ["pdf"]],
            ["folder_zip", ["zip", "tar", "gz", "bz2", "xz", "zst", "7z", "rar", "tgz", "txz", "tbz", "lz4", "iso", "img", "dmg"]],
            ["article", ["doc", "docx", "odt", "rtf", "pages"]],
            ["table", ["xls", "xlsx", "ods", "csv", "tsv", "numbers"]],
            ["slideshow", ["ppt", "pptx", "odp", "key"]],
            ["description", ["txt", "md", "rst", "org", "log", "adoc", "tex", "nfo"]],
            ["code", ["qml", "js", "mjs", "cjs", "jsx", "ts", "tsx", "py", "rs", "go", "c", "h", "cpp", "hpp", "cc", "cxx", "java", "kt", "kts", "swift", "rb", "php", "lua", "pl", "sh", "bash", "zsh", "fish", "vim", "el", "scm", "hs", "ml", "ex", "exs", "dart", "scala", "r", "css", "scss", "html", "htm", "vue", "svelte"]],
            ["data_object", ["json", "jsonc", "yaml", "yml", "toml", "ini", "conf", "cfg", "xml", "plist", "env", "properties"]],
            ["database", ["db", "sqlite", "sqlite3", "sql", "parquet"]],
            ["font_download", ["ttf", "otf", "woff", "woff2", "ttc", "pfb"]],
            ["menu_book", ["epub", "mobi", "azw3", "djvu", "fb2", "cbz", "cbr"]],
            ["deployed_code", ["appimage", "exe", "msi", "deb", "rpm", "pkg", "apk", "flatpakref", "snap", "blend", "obj", "stl", "fbx", "gltf", "glb"]],
            ["subtitles", ["srt", "vtt", "ass", "ssa", "sub"]],
            ["key", ["pem", "crt", "cer", "gpg", "asc", "kdbx", "p12", "pub"]],
            ["hard_drive", ["qcow2", "vdi", "vmdk", "vhd", "vhdx"]],
            ["difference", ["patch", "diff"]],
            ["launch", ["desktop"]],
            ["science", ["ipynb"]],
            ["downloading", ["torrent"]]
        ];
        const map = ({});
        for (let g = 0; g < groups.length; g++) {
            const icon = groups[g][0];
            const extensions = groups[g][1];
            for (let e = 0; e < extensions.length; e++)
                map[extensions[e]] = icon;
        }
        return map;
    }

    // Formats Qt can decode for the row thumbnail. Deliberately narrower than
    // the icon map: an extension we cannot draw must fall back to its symbol
    // rather than leave the row's icon slot empty.
    readonly property var previewableExtensions: ["png", "jpg", "jpeg", "webp", "gif", "bmp", "tif", "tiff", "svg", "ico"]

    function fileExtensionOf(name: string): string {
        const dot = String(name).lastIndexOf(".");
        return dot > 0 ? String(name).slice(dot + 1).toLowerCase() : "";
    }

    function fileResultIcon(name: string, isDirectory: bool): string {
        if (isDirectory)
            return "folder";
        return root.fileIconsByExtension[root.fileExtensionOf(name)] ?? "draft";
    }

    /**
     * Path to draw in the row's icon slot, or "" to use the symbol.
     *
     * Images and vectors are the one case where the file *is* its own icon, and
     * they are also the case with no meaningful symbol to show. Everything else
     * keeps its symbol, and so does every image when previews are turned off.
     */
    function fileResultPreview(path: string, isDirectory: bool): string {
        if (isDirectory || Config.options.search.blurFileSearchResultPreviews)
            return "";
        return root.previewableExtensions.indexOf(root.fileExtensionOf(path)) !== -1 ? path : "";
    }

    Timer {
        id: fileSearchDebounce
        // The rest of the results are already on screen by the time this fires,
        // so the wait costs nothing the user can see — and a burst of keystrokes
        // starts one walk instead of one per letter.
        interval: 200
        repeat: false
        onTriggered: fileProc.searchFiles(root._fileQuery, root._fileSearchGeneration)
    }

    Process {
        id: fileProc
        property int activeSearchGeneration: 0
        property var pending: []
        // Safety cap for inline (non-prefixed) walks so a broad 3-letter query
        // on a large /home cannot flood SplitParser and rankFilePaths with tens
        // of thousands of paths on the main thread.
        readonly property int inlineMaxMatches: 4000
        property bool capped: false

        /**
         * Whitespace-separated tokens become an ordered "contains" pattern, so
         * "project logo" finds "Project - Logo.png". Every token is regex
         * escaped: the query is user text, not a pattern, and a stray bracket
         * would otherwise make fd exit with an error instead of results.
         */
        function searchPattern(expression) {
            return String(expression).trim().split(/\s+/)
                .filter(token => token.length > 0)
                .map(token => token.replace(/[.*+?^${}()|[\]\\\/-]/g, "\\$&"))
                .join(".*");
        }

        function searchFiles(expression, generation) {
            const pattern = fileProc.searchPattern(expression);
            if (pattern.length === 0)
                return;
            const settings = Config.options.search.fileSearch;
            // Completeness matters before ranking: capping fd makes exact
            // matches disappear simply because unrelated paths were emitted
            // first. Threads still bound the desktop impact and the debounce
            // keeps this full traversal out of the keystroke path.
            const command = ["fd", "--color", "never", "--absolute-path"];
            const threads = Math.max(0, settings?.threads ?? 4);
            if (threads > 0)
                command.push("--threads", String(threads));
            // An explicit `,` query is allowed to reach as deep as it likes.
            const maxDepth = root._fileQueryPrefixed ? 0 : Math.max(0, settings?.maxDepth ?? 0);
            if (maxDepth > 0)
                command.push("--max-depth", String(maxDepth));
            if (settings?.includeHidden === true)
                command.push("--hidden");
            const excluded = settings?.excludedDirectories ?? [];
            for (let i = 0; i < excluded.length; i++) {
                const directory = String(excluded[i] ?? "");
                if (directory.length > 0)
                    command.push("--exclude", directory);
            }
            const directory = root.fileSearchDirectoryOverride.length > 0
                ? root.fileSearchDirectoryOverride
                : Config.options.search.fileSearchDirectory;
            if (directory === "/") {
                for (const systemDirectory of root.systemExcludedDirectories)
                    command.push("--exclude", systemDirectory);
            }
            command.push(pattern, directory);

            fileProc.running = false;
            fileProc.pending = [];
            fileProc.capped = false;
            fileProc.activeSearchGeneration = generation;
            fileProc.command = command;
            fileProc.running = true;
        }

        stdout: SplitParser {
            onRead: line => {
                if (fileProc.activeSearchGeneration !== root._fileSearchGeneration || line.length === 0)
                    return;
                if (!root._fileQueryPrefixed && fileProc.pending.length >= fileProc.inlineMaxMatches) {
                    if (!fileProc.capped) {
                        fileProc.capped = true;
                        fileProc.running = false;
                    }
                    return;
                }
                fileProc.pending.push(line);
            }
        }

        onExited: {
            if (fileProc.activeSearchGeneration !== root._fileSearchGeneration)
                return;
            const lines = fileProc.pending;
            fileProc.pending = [];
            const settings = Config.options.search.fileSearch;
            root.allFileResults = root.rankFilePaths(lines, root._fileQuery, 0);
            const limit = root._fileQueryPrefixed
                ? root.allFileResults.length
                : Math.max(1, settings?.maxResults ?? 8);
            const next = root.allFileResults.slice(0, limit);
            if (next.length !== root.fileResults.length
                    || next.some((path, index) => path !== root.fileResults[index]))
                root.fileResults = next;
        }
    }

    // ========== File content search ==========
    //
    // `'` searches inside files with ripgrep. It is prefix-only: reading file
    // contents costs far more than fd's name walk, so an ordinary query never
    // starts it. Matches stream in, are published in small batches, and the
    // walk is stopped as soon as the cap is reached.
    property var contentResults: []
    property string _contentQuery: ""
    property int _contentSearchGeneration: 0

    function queryIsContentSearchPrefixed(query: string): bool {
        const prefix = String(Config.options.search.prefix.fileContent ?? "");
        return Config.options.search.modules.fileContent && prefix.length > 0 && String(query ?? "").startsWith(prefix);
    }

    function contentSearchExpression(query: string): string {
        if (!root.queryIsContentSearchPrefixed(query))
            return "";
        return query.slice(String(Config.options.search.prefix.fileContent).length).trim();
    }

    function createContentResult(match): var {
        const path = String(match.path);
        const separator = path.lastIndexOf("/");
        const displayName = path.slice(separator + 1);
        const parent = separator > 0 ? path.slice(0, separator) : "/";
        const lineText = String(match.text ?? "");
        return resultComp.createObject(null, {
            key: "fcontent:" + path + ":" + match.line,
            type: Translation.tr("File"),
            name: displayName,
            comment: Translation.tr("%1 · line %2: %3").arg(root.shortenHomePath(parent)).arg(String(match.line)).arg(lineText),
            category: "filepath",
            filePath: path,
            verb: Translation.tr("Open"),
            iconName: root.fileResultIcon(displayName, false),
            iconType: LauncherSearchResult.IconType.Material,
            fallbackIconName: root.fileResultIcon(displayName, false),
            execute: () => {
                Quickshell.execDetached(["xdg-open", path]);
            },
            actions: [resultComp.createObject(null, {
                    name: Translation.tr("Copy matching line"),
                    iconName: "format_quote",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.clipboardText = lineText;
                    }
                }), resultComp.createObject(null, {
                    name: Translation.tr("Copy path"),
                    iconName: "content_copy",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.clipboardText = path;
                    }
                }), resultComp.createObject(null, {
                    name: Translation.tr("Open folder"),
                    iconName: "folder_open",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        Quickshell.execDetached(["xdg-open", parent]);
                    }
                })].concat(root.phoneShareActions(path, false))
        });
    }

    Timer {
        id: contentSearchDebounce
        interval: 300
        repeat: false
        onTriggered: contentProc.searchContent(root._contentQuery, root._contentSearchGeneration)
    }

    // Publishing per line would rebuild the whole result list per match.
    Timer {
        id: contentPublishTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (contentProc.activeSearchGeneration === root._contentSearchGeneration)
                root.contentResults = contentProc.pending.slice();
        }
    }

    Process {
        id: contentProc
        property int activeSearchGeneration: 0
        property var pending: []
        // A unit separator never appears in a path, unlike the default ":".
        readonly property string fieldSeparator: ""

        function searchContent(expression, generation) {
            const text = String(expression ?? "").trim();
            if (text.length === 0)
                return;
            const settings = Config.options.search.fileContent;
            const command = ["rg", "--color", "never", "--no-heading", "--with-filename", "--line-number",
                "--field-match-separator", contentProc.fieldSeparator,
                "--max-count", "1", "--max-columns", "240", "--max-columns-preview",
                "--smart-case", "--fixed-strings",
                "--max-filesize", Math.max(1, settings.maxFileSizeMb) + "M"];
            const threads = Math.max(0, Config.options.search.fileSearch?.threads ?? 4);
            if (threads > 0)
                command.push("--threads", String(threads));
            const excluded = Config.options.search.fileSearch?.excludedDirectories ?? [];
            for (let i = 0; i < excluded.length; i++) {
                const directory = String(excluded[i] ?? "");
                if (directory.length > 0)
                    command.push("--glob", "!" + directory);
            }
            // `--` keeps a query that starts with "-" from being read as a flag.
            command.push("--", text, Config.options.search.fileSearchDirectory);

            contentProc.running = false;
            contentProc.pending = [];
            contentProc.activeSearchGeneration = generation;
            contentProc.command = command;
            contentProc.running = true;
        }

        stdout: SplitParser {
            onRead: line => {
                if (contentProc.activeSearchGeneration !== root._contentSearchGeneration)
                    return;
                const limit = Math.max(1, Config.options.search.fileContent.maxResults);
                if (contentProc.pending.length >= limit)
                    return;
                const first = line.indexOf(contentProc.fieldSeparator);
                const second = first >= 0 ? line.indexOf(contentProc.fieldSeparator, first + 1) : -1;
                if (second < 0)
                    return;
                contentProc.pending.push({
                    path: line.slice(0, first),
                    line: Number(line.slice(first + 1, second)),
                    text: line.slice(second + 1).trim()
                });
                if (contentProc.pending.length >= limit)
                    contentProc.running = false;
                if (!contentPublishTimer.running)
                    contentPublishTimer.start();
            }
        }

        onExited: {
            if (contentProc.activeSearchGeneration === root._contentSearchGeneration)
                contentPublishTimer.restart();
        }
    }

    // ========== Window Search ==========
    function getWindowResults(searchString) {
        const windows = HyprlandData.windowList || [];
        if (searchString === "")
            return windows;
        const lower = searchString.toLowerCase();
        return windows.filter(w => {
            const title = (w.title || "").toLowerCase();
            const cls = (w.class || "").toLowerCase();
            return title.includes(lower) || cls.includes(lower);
        });
    }

    // ========== Shell Snippets ==========
    function getShellSnippetActions() {
        const snippets = Config.options?.search?.shellSnippets ?? [];
        return snippets.map(snippet => ({
                    action: snippet.alias || snippet.name || "snippet",
                    name: snippet.name || snippet.alias || "Shell Snippet",
                    command: snippet.command || "",
                    execute: args => {
                        let cmd = snippet.command || "";
                        if (args)
                            cmd += " " + args;
                        Quickshell.execDetached(["bash", "-c", cmd]);
                    }
                }));
    }

    function appResultKey(app) {
        return "app:" + (app && app.id ? app.id : "");
    }

    /**
     * Application rows depend only on their desktop entry, and that list changes
     * on a rescan — not on a keystroke. Rebuilding sixty QObjects plus their
     * nested action objects for every letter typed was the largest allocation
     * left on the input path.
     *
     * Sharing the objects also means the result list's diff sees the same
     * reference for an unchanged row, so it rewrites no roles and rebinds no
     * delegate.
     */
    property var appResultCache: ({})

    Connections {
        target: AppSearch
        function onListChanged() {
            root.appResultCache = ({});
            // Desktop entries are populated asynchronously. An empty query has
            // no keystroke to trigger another pass, so publish the newly ready
            // catalogue immediately for always-list-apps mode.
            root._scheduleResultsUpdate();
        }
    }

    function createBrowserSiteResult(site: var): var {
        const url = String(site?.url ?? "");
        const title = String(site?.title || site?.host || url);
        const siteSource = String(site?.source ?? (site?.bookmarked === true ? "favorite" : "suggested"));
        // The completed index already carries every cache hit. Prefer that
        // immutable value so a result is never published between the `sites`
        // and `faviconSources` property updates. Only misses use the lazy queue.
        const indexedFavicon = String(site?.favicon ?? "");
        const favicon = indexedFavicon.startsWith("file://")
            ? indexedFavicon
            : BrowserSites.faviconFor(site);
        const tabCount = Math.max(1, Number(site?.tabCount ?? 1));
        const detail = siteSource === "open" && tabCount > 1
            ? String(tabCount) + " " + Translation.tr("open tabs") + " • " + url
            : url;
        const actions = [
            resultComp.createObject(null, {
                name: Translation.tr("Copy URL"),
                iconName: "link",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => Quickshell.clipboardText = url
            }),
            resultComp.createObject(null, {
                name: Translation.tr("Copy title"),
                iconName: "content_copy",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => Quickshell.clipboardText = title
            })
        ];
        if (siteSource === "open") {
            actions.unshift(resultComp.createObject(null, {
                name: Translation.tr("Open in a new tab"),
                iconName: "open_in_new",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => Qt.openUrlExternally(url)
            }));
        }
        if (BrowserSites.privateBrowsingSupported) {
            actions.push(resultComp.createObject(null, {
                name: Translation.tr("Open in private window"),
                iconName: "visibility_off",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => BrowserSites.openPrivateWindow(url)
            }));
        }
        return resultComp.createObject(null, {
            key: "site:" + url,
            name: title,
            comment: detail,
            type: siteSource === "open"
                ? Translation.tr("Open tab")
                : (siteSource === "favorite"
                    ? Translation.tr("Favorite")
                    : Translation.tr("Suggested")),
            verb: siteSource === "open" && root.windowForOpenTab(title) !== null
                ? Translation.tr("Switch")
                : Translation.tr("Open"),
            iconName: favicon.length > 0 ? favicon : "public",
            iconType: favicon.length > 0
                ? LauncherSearchResult.IconType.Image
                : LauncherSearchResult.IconType.Material,
            fallbackIconName: siteSource === "open"
                ? "tab"
                : (siteSource === "favorite" ? "bookmark" : "history"),
            siteSource: siteSource,
            pinnable: false,
            execute: () => siteSource === "open" ? root.focusOpenTab(title, url) : Qt.openUrlExternally(url),
            actions: actions
        });
    }

    // Firefox-family window classes: "zen", "firefox", "app.zen_browser.zen"…
    // Word-bounded so "zenity" is not a browser.
    readonly property var _mozillaClassPattern: /(^|[._-])(zen|firefox|librewolf|floorp|waterfox|mullvadbrowser)([._-]|$)/i

    /**
     * The live browser window showing this tab, or null. A window title is the
     * page title of its *selected* tab plus the browser's name, so this finds
     * only tabs that are on top; a background tab has no window to name.
     */
    function windowForOpenTab(title: string): var {
        const wanted = String(title ?? "").trim().toLowerCase();
        if (wanted.length < 3)
            return null;
        const hits = (HyprlandData.windowList ?? []).filter(w =>
            root._mozillaClassPattern.test(String(w?.class ?? ""))
            && String(w?.title ?? "").toLowerCase().startsWith(wanted));
        if (hits.length === 0)
            return null;
        hits.sort((a, b) => Number(a.focusHistoryID ?? 99) - Number(b.focusHistoryID ?? 99));
        return hits[0];
    }

    /** Focus the window already showing the tab; otherwise open the URL as before. */
    function focusOpenTab(title: string, url: string) {
        const win = Config.options.search.browserSites.focusOpenTabs !== false
            ? root.windowForOpenTab(title) : null;
        if (win && String(win.address ?? "").length > 0)
            Hyprland.dispatch(`hl.dsp.focus({window = "address:${win.address}"})`);
        else
            Qt.openUrlExternally(url);
    }

    // Continuation rows. Built at the point of use: all three used to be
    // allocated on every keystroke and then thrown away on the common path,
    // where the query carries no prefix and continuations are turned off.
    function createCommandResultObject(): var {
        const query = root.query;
        return resultComp.createObject(null, {
            key: "cmd:shell",
            name: StringUtils.cleanPrefix(root.query, Config.options.search.prefix.shellCommand).replace("file://", ""),
            verb: Translation.tr("Run"),
            type: Translation.tr("Command"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'terminal',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => root.runCommandQuery(query)
        });
    }

    function createWebSearchResultObject(): var {
        const query = root.query;
        return resultComp.createObject(null, {
            key: "web:search",
            name: StringUtils.cleanPrefix(root.query, Config.options.search.prefix.webSearch),
            verb: Translation.tr("Search"),
            type: Translation.tr("Web search"),
            iconName: 'travel_explore',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => root.openWebSearch(query)
        });
    }

    /**
     * The text worth sending to the engine's autocomplete, or "" for none.
     * Typed text leaves the machine, so only an explicit web query or a
     * free-form sentence qualifies: never another mode's prefix, a sum, or
     * (by default) something an installed application already answers.
     */
    function _webSuggestText(): string {
        if (!Config.options.search.modules.webSearch || !(Config.options.search.webSuggestions?.enable ?? false))
            return "";
        const webPrefix = Config.options.search.prefix.webSearch;
        const explicit = webPrefix.length > 0 && root.query.startsWith(webPrefix);
        if (!explicit) {
            if (!Config.options.search.prefix.showDefaultActionsWithoutPrefix
                    || root.queryUsesPrefix(root.query) || root.isMathQuery(root.query))
                return "";
        }
        const text = StringUtils.cleanPrefix(root.query, explicit ? webPrefix : "").trim();
        if (text.length === 0)
            return "";
        if (!explicit && (root.engineShortcutMatch(root.query) !== null || root.addressFromQuery(text).length > 0))
            return "";
        if (!explicit && (Config.options.search.webSuggestions?.onlyWithoutLocalMatch ?? true) && root.matchApplications(text).length > 0)
            return "";
        return text;
    }

    function createWebSuggestionResults(): var {
        const text = root._webSuggestText();
        if (text.length === 0)
            return [];
        root.watchWebSuggest = true;
        return WebSuggest.suggestionsFor(text).map(suggestion => resultComp.createObject(null, {
            key: "websuggest:" + suggestion,
            name: suggestion,
            verb: Translation.tr("Search"),
            type: Translation.tr("Web suggestion"),
            iconName: 'search',
            iconType: LauncherSearchResult.IconType.Material,
            execute: () => root.openWebSearch(suggestion)
        }));
    }

    /** "yt lofi" → { entry, terms } when `yt` is a configured trigger followed by text. */
    function engineShortcutMatch(queryText: string): var {
        const cfg = Config.options.search.engineShortcuts;
        if (!cfg.enable)
            return null;
        const parts = /^\s*(\S+)\s+(\S[\s\S]*)$/.exec(String(queryText ?? ""));
        if (!parts)
            return null;
        const trigger = parts[1].toLowerCase();
        const entry = Array.from(cfg.entries ?? []).find(e => String(e?.trigger ?? "").trim().toLowerCase() === trigger);
        if (!entry)
            return null;
        const url = root.engineShortcutUrl({ entry: entry, terms: parts[2].trim() });
        return url.length > 0 ? { entry: entry, terms: parts[2].trim() } : null;
    }

    /** `%s` marks where the terms go; a template without it gets them appended. */
    function engineShortcutUrl(match: var): string {
        const template = String(match?.entry?.url ?? "").trim();
        if (!/^https?:\/\//i.test(template))
            return "";
        const encoded = encodeURIComponent(String(match?.terms ?? ""));
        return template.indexOf("%s") !== -1 ? template.split("%s").join(encoded) : template + encoded;
    }

    function createEngineShortcutResult(match: var): var {
        const url = root.engineShortcutUrl(match);
        const favicon = BrowserSites.faviconFor(url);
        const fallbackIcon = String(match.entry.icon ?? "").trim() || "travel_explore";
        const engineName = String(match.entry.name ?? match.entry.trigger);
        return resultComp.createObject(null, {
            key: "engine:" + String(match.entry.trigger).toLowerCase(),
            name: match.terms,
            type: Translation.tr("Search %1").arg(engineName),
            verb: Translation.tr("Search"),
            comment: url,
            iconName: favicon.length > 0 ? favicon : fallbackIcon,
            iconType: favicon.length > 0
                ? LauncherSearchResult.IconType.Image
                : LauncherSearchResult.IconType.Material,
            fallbackIconName: fallbackIcon,
            execute: () => Qt.openUrlExternally(url),
            actions: [resultComp.createObject(null, {
                    name: Translation.tr("Copy URL"),
                    iconName: "link",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => Quickshell.clipboardText = url
                })]
        });
    }

    // Bare hosts are only addresses under a well-known TLD: `notes.md`,
    // `main.py` and `run.sh` are files, and `.md`/`.py`/`.sh` are country TLDs.
    // A scheme, port or path says "address" on its own, so any TLD passes then.
    readonly property var _commonTlds: new Set(["com", "net", "org", "io", "dev", "app", "ai", "co", "me", "tv", "br", "edu", "gov", "info", "xyz", "gg", "ly", "to", "cc", "us", "uk", "de", "fr", "es", "it", "nl", "pt", "ru", "jp", "cn", "in", "ca", "au", "eu", "fm", "wiki", "blog", "cloud", "tech", "online", "site", "store", "page", "link", "news", "social"])

    /** The URL to open when the text is an address, else "". */
    function addressFromQuery(queryText: string): string {
        if (!Config.options.search.openAddress)
            return "";
        const text = String(queryText ?? "").trim();
        if (text.length < 3 || /\s/.test(text))
            return "";
        if (/^https?:\/\/[^\s\/?#]+\S*$/i.test(text))
            return text;
        const parts = /^((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+([a-z]{2,})|localhost|\d{1,3}(?:\.\d{1,3}){3})(:\d{1,5})?([\/?#]\S*)?$/i.exec(text);
        if (!parts)
            return "";
        const host = parts[1];
        const isName = parts[2] !== undefined;
        const strong = parts[3] !== undefined || parts[4] !== undefined;
        if (isName && !strong && !root._commonTlds.has(parts[2].toLowerCase()))
            return "";
        const local = !isName || host.toLowerCase() === "localhost";
        return (local ? "http://" : "https://") + text;
    }

    function createAddressResult(url: string, typed: string): var {
        const favicon = BrowserSites.faviconFor(url);
        const actions = [
            resultComp.createObject(null, {
                name: Translation.tr("Copy URL"),
                iconName: "link",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => Quickshell.clipboardText = url
            }),
            resultComp.createObject(null, {
                name: Translation.tr("Search the web instead"),
                iconName: "travel_explore",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => root.openWebSearch(typed)
            })
        ];
        if (BrowserSites.privateBrowsingSupported) {
            actions.push(resultComp.createObject(null, {
                name: Translation.tr("Open in private window"),
                iconName: "visibility_off",
                iconType: LauncherSearchResult.IconType.Material,
                execute: () => BrowserSites.openPrivateWindow(url)
            }));
        }
        return resultComp.createObject(null, {
            key: "url:open",
            name: typed,
            comment: url === typed ? "" : url,
            type: Translation.tr("Open address"),
            verb: Translation.tr("Open"),
            iconName: favicon.length > 0 ? favicon : "language",
            iconType: favicon.length > 0
                ? LauncherSearchResult.IconType.Image
                : LauncherSearchResult.IconType.Material,
            fallbackIconName: "language",
            execute: () => Qt.openUrlExternally(url),
            actions: actions
        });
    }

    function createAiAskResultObject(): var {
        const query = root.query;
        return resultComp.createObject(null, {
            key: "ai:ask",
            name: StringUtils.cleanPrefix(root.query, Config.options.search.prefix.ai),
            verb: Translation.tr("Ask"),
            type: Translation.tr("AI chat"),
            iconName: 'auto_awesome',
            iconType: LauncherSearchResult.IconType.Material,
            keepOverviewOpen: true,
            execute: () => root.askAiQuery(query)
        });
    }

    // Natural-language access to the AI chat panel: a bare term ("ai",
    // "chat", "ask ai"…) opens the panel with an empty composer and
    // "ask ai <message>" seeds the message. Skipped once the AI prefix
    // already owns the query.
    function aiPanelMatches(queryText: string): var {
        if (!SearchPanelRegistry.aiPolicyEnabled)
            return [];
        const trimmed = String(queryText ?? "").trim();
        const query = trimmed.toLocaleLowerCase();
        if (query.length < 2 || query.startsWith(Config.options.search.prefix.ai))
            return [];
        const terms = ["ai", "chat", "ask ai", "ai chat", "assistant"];
        for (const term of terms) {
            if (query === term)
                return [{ message: "" }];
            if (query.startsWith(term + " ")) {
                const message = trimmed.slice(term.length).trim();
                return [{ message }];
            }
        }
        return [];
    }

    function createAiPanelResult(match: var): var {
        const message = String(match?.message ?? "");
        return resultComp.createObject(null, {
            key: message.length > 0 ? "ai:panel:" + message : "ai:panel",
            name: message.length > 0
                ? Translation.tr("Ask AI: %1").arg(message)
                : Translation.tr("Ask AI"),
            verb: message.length > 0 ? Translation.tr("Ask") : Translation.tr("Open"),
            type: Translation.tr("AI chat"),
            iconName: 'auto_awesome',
            iconType: LauncherSearchResult.IconType.Material,
            comment: message.length > 0
                ? Translation.tr("Send the message to the AI chat")
                : Translation.tr("Open the AI chat panel"),
            keepOverviewOpen: true,
            execute: () => {
                const prefix = Config.options.search.prefix.ai;
                // Query replacement rebuilds the list and may destroy the caller.
                Qt.callLater(() => root.query = prefix + message);
            }
        });
    }

    function createAppResultObject(entry) {
        const cached = root.appResultCache[entry.id];
        if (cached)
            return cached;
        const result = root.buildAppResultObject(entry);
        root.appResultCache[entry.id] = result;
        return result;
    }

    function buildAppResultObject(entry) {
        return resultComp.createObject(null, {
            key: root.appResultKey(entry),
            type: Translation.tr("App"),
            id: entry.id,
            name: entry.name,
            iconName: AppSearch.entryIcon(entry),
            iconType: LauncherSearchResult.IconType.System,
            verb: Translation.tr("Open"),
            execute: () => root.launchApplication(entry),
            comment: entry.comment,
            runInTerminal: entry.runInTerminal,
            genericName: entry.genericName,
            keywords: entry.keywords,
            actions: entry.actions.map(action => {
                return resultComp.createObject(null, {
                    name: action.name,
                    iconName: action.icon,
                    iconType: LauncherSearchResult.IconType.System,
                    execute: () => {
                        if (!action.runInTerminal)
                            action.execute();
                        else {
                            const args = action.command.map(arg => "'" + StringUtils.shellSingleQuoteEscape(arg) + "'").join(" ");
                            Quickshell.execDetached(["bash", '-c', `${Config.options.apps.terminal} -e ${args}`]);
                        }
                    }
                });
            })
        });
    }

    /**
     * Prefix-mode shortcuts, matched by name when the query has no prefix.
     *
     * A plain literal in the middle of the result builder meant eleven objects
     * and eleven closures allocated per keystroke to answer a `startsWith`.
     */
    readonly property var moduleShortcutDefinitions: [
        {
            names: ["clipboard", "clip", "paste", "copiar"],
            prefix: Config.options.search.prefix.clipboard,
            label: Translation.tr("Clipboard"),
            icon: "content_paste",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.clipboard
        },
        {
            names: ["emoji", "emojis", "emoticon"],
            prefix: Config.options.search.prefix.emojis,
            label: Translation.tr("Emojis"),
            icon: "mood",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.emojis.enable
        },
        {
            names: ["window", "windows", "janela"],
            prefix: Config.options.search.prefix.windowSearch,
            label: Translation.tr("Window Search"),
            icon: "select_window",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.windowSearch
        },
        {
            names: ["file", "files", "arquivo", "browse"],
            prefix: Config.options.search.prefix.fileBrowser,
            label: Translation.tr("File Browser"),
            icon: "folder_open",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.fileBrowser
        },
        {
            names: ["math", "calc", "calculator", "calcular"],
            prefix: Config.options.search.prefix.math,
            label: Translation.tr("Calculator"),
            icon: "calculate",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.math
        },
        {
            names: ["command", "commands", "terminal", "shell"],
            prefix: Config.options.search.prefix.shellCommand,
            label: Translation.tr("Shell Command"),
            icon: "terminal",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.shellCommand
        },
        {
            names: ["bluetooth"],
            prefix: Config.options.search.prefix.bluetooth,
            label: Translation.tr("Bluetooth Manager"),
            icon: "bluetooth",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.bluetooth
        },
        {
            names: ["translator", "translate", "tradutor", "traduzir"],
            prefix: Config.options.search.prefix.translator,
            label: Translation.tr("Translator"),
            icon: "translate",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.translator
        },
        {
            names: ["material symbols", "icons", "material", "symbols"],
            prefix: Config.options.search.prefix.materialSymbols,
            label: Translation.tr("Material Symbols"),
            icon: "font_download",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.materialSymbols
        },
        {
            names: ["download", "media downloader", "video download"],
            prefix: Config.options.search.prefix.mediaDownloader,
            label: Translation.tr("Media Downloader"),
            icon: "download",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.mediaDownloader && Config.options.mediaDownloader.enabled
        },
        {
            names: ["web", "web search", "internet search"],
            prefix: Config.options.search.prefix.webSearch,
            label: Translation.tr("Web Search"),
            icon: "travel_explore",
            isBuiltin: true,
            enabled: () => Config.options.search.modules.webSearch
        }
    ]

    // Panels registered with their own prefix already offer these rows; the
    // built-in shortcut would be a duplicate of the registry's entry.
    // Deliberately a function, not a creation-time binding: enumerating
    // enabledPanels evaluates every panel's enabled() — which would construct
    // the Ai singleton at boot just to build a prefix set. The only reader is
    // results computation, by which point the user is already searching.
    function registryOwnedPrefixes(): var {
        const owned = new Set();
        const panels = SearchPanelRegistry.enabledPanels;
        for (let i = 0; i < panels.length; i++) {
            const prefix = SearchPanelRegistry.prefixOf(panels[i]);
            if (String(prefix).length > 0)
                owned.add(prefix);
        }
        return owned;
    }

    // Results are rebuilt once per event-loop turn. The previous scheduler
    // computed immediately and then armed a second 16ms recomputation, which
    // made every normal keystroke do the expensive fuzzy search twice.
    // A plain `var`, deliberately, not `list<var>`: a QML list property hands
    // back a fresh wrapper on every element read, so `results[i] !== results[i]`
    // and no consumer downstream can tell an unchanged row from a new one. That
    // silently defeated both the application row cache here and the list diff's
    // "unchanged rows cost nothing" check in SearchWidget.
    property var results: []
    property bool _resultsUpdateQueued: false
    /**
     * Whether anything is actually going to read the next result set.
     *
     * Background sources — a Bluetooth state change, the ten-minute browser
     * index refresh, a keybind reload, the bar opening — all schedule a full
     * recomputation, and they keep doing it when no launcher is on screen.
     *
     * The II Search is the `overviewOpen` case. The Waffle start menu has no
     * flag of its own but drives `query` directly, and shows its start page
     * rather than results while that query is empty — so a typed query is the
     * signal that it, too, is watching.
     */
    readonly property bool hasResultConsumer: !root.fileResultsOnly
        && (GlobalStates.overviewOpen || root.query.length > 0)
    /**
     * Set by the tablet App Drawer while it drives `query`: it reads `fileResults` and
     * nothing else, so the full result set — every provider's fuzzy pass, once per
     * keystroke — was computed for no reader. File and content walks are unaffected.
     */
    property bool fileResultsOnly: false

    function _scheduleResultsUpdate() {
        if (root._resultsUpdateQueued)
            return;

        root._resultsUpdateQueued = true;
        Qt.callLater(root.flushPendingResults);
    }

    // Enter can arrive in the same input batch as the last character. Consume
    // the queued pass once, leaving its deferred callback harmless.
    function flushPendingResults(): void {
        if (!root._resultsUpdateQueued)
            return;
        root._resultsUpdateQueued = false;
        if (root.hasResultConsumer)
            root.results = root._reuseUnchangedResults(root._computeResults());
    }

    // The last published set, by key, so the next one can be compared to it.
    property var _publishedByKey: ({})

    /**
     * Fields a row is drawn from, or acts on.
     *
     * Deliberately not `keywords`/`matchTerms`/`keyHints`: nothing renders them
     * and nothing reads them off a published row, so a change there is not a
     * reason to redraw. `settingRef` is compared by its key rather than by
     * identity, since it is rebuilt with the row.
     */
    readonly property var comparedResultFields: ["type", "name", "comment", "verb", "iconName",
        "iconType", "fallbackIconName", "fontType", "category", "rawValue", "filePath", "panelId",
        "siteSource", "feedbackText", "controlKind", "controlValue", "id", "isMath", "isBuiltin",
        "isAlias", "isFallback", "keepOverviewOpen", "pinned", "pinnable", "blurImage", "shown",
        "runInTerminal", "genericName", "isPlaying", "canGoPrevious", "canGoNext",
        "canTogglePlaying", "trackTitle", "trackArtist", "trackAlbum", "trackArtUrl",
        "playerIdentity", "matchTier"]

    function _resultsEquivalent(left, right): bool {
        const fields = root.comparedResultFields;
        for (let i = 0; i < fields.length; i++) {
            if (left[fields[i]] !== right[fields[i]])
                return false;
        }
        if (String(left.settingRef?.key ?? "") !== String(right.settingRef?.key ?? ""))
            return false;
        const leftActions = left.actions ?? [];
        const rightActions = right.actions ?? [];
        if (leftActions.length !== rightActions.length)
            return false;
        for (let i = 0; i < leftActions.length; i++) {
            if (leftActions[i]?.name !== rightActions[i]?.name
                    || leftActions[i]?.iconName !== rightActions[i]?.iconName)
                return false;
        }
        return true;
    }

    /**
     * Keep the previous object for every row that did not actually change.
     *
     * Only application rows were shared between passes; every other producer
     * built a new object per keystroke. The list diff compares identities, so
     * a query that changed nothing about a row still rewrote its `modelRef`,
     * rebound the delegate and re-laid out the list — around thirty rewrites
     * and 10-40ms on a list that was already correct.
     */
    function _reuseUnchangedResults(next): var {
        const previous = root._publishedByKey;
        const byKey = ({});
        for (let i = 0; i < next.length; i++) {
            const candidate = next[i];
            if (!candidate)
                continue;
            const key = String(candidate.key ?? "");
            if (key.length === 0)
                continue;
            const existing = previous[key];
            // Application rows are already shared out of `appResultCache`, so
            // the previous pass can hand back the very object being offered.
            if (existing && existing !== candidate && root._resultsEquivalent(existing, candidate))
                next[i] = existing;
            byKey[key] = next[i];
        }
        root._publishedByKey = byKey;
        return next;
    }

    // Re-schedule when reactive sources (other than query) change
    onMathResultChanged: _scheduleResultsUpdate()
    onFileResultsChanged: _scheduleResultsUpdate()
    onContentResultsChanged: _scheduleResultsUpdate()
    onMprisTriggerChanged: _scheduleResultsUpdate()

    /**
     * The idle Search home screen: a Raycast-style root view, built out of
     * exactly the same result shapes and section ids a typed query uses.
     *
     * Every row here reuses the section id its typed-query counterpart would
     * get from `resultSectionId()` in SearchWidget — "app:" lands in
     * Applications, "qtoggle:" in Controls, "panel:" in Tools or Settings, and
     * so on. That is deliberate: it means the whole rendering, keyboard
     * navigation, pagination and animation pipeline is the *same* ListView a
     * real query uses, not a second bespoke implementation of it. It also
     * means a section a user removed from `Config.options.search.sectionOrder`
     * disappears from this screen too, instead of silently reappearing here.
     *
     * The one exception is "suggested:" — a short frecency-ranked strip mixing
     * favorites, most-used apps and most-used panels. It has no typed-query
     * equivalent, so it is exempt from `sectionOrder` (see
     * `SearchWidget.sectionOrder`) and is the only list here still capped by
     * `maxSuggestionsPerSection`. Every other category below lists everything
     * it has; the shared ListView already pages and virtualizes long lists.
     */
    function _computeIdleSuggestions(): var {
        const cfg = Config.options.search.suggestions;
        let result = [];

        if (cfg.showAliases) {
            for (const entry of root.configuredAliases) {
                if (!root.aliasAvailable(entry))
                    continue;
                const panel = entry.type === "builtin" ? SearchPanelRegistry.byId(entry.target) : null;
                // App icons are system icon-theme names, not Material Symbol
                // glyphs — the two IconType values are not interchangeable.
                const isAppAlias = entry.type === "app";
                const icon = panel?.icon
                    ?? (isAppAlias ? (DesktopEntries.byId(entry.target)?.icon ?? "apps")
                        : entry.type === "folder" ? "folder"
                        : entry.type === "command" ? "terminal" : "label");
                result.push(resultComp.createObject(null, {
                    key: "alias:" + String(entry.alias ?? ""),
                    name: entry.alias ?? "",
                    comment: panel?.label ?? entry.target ?? "",
                    type: Translation.tr("Alias"),
                    iconName: icon,
                    iconType: isAppAlias ? LauncherSearchResult.IconType.System : LauncherSearchResult.IconType.Material,
                    isAlias: true,
                    keepOverviewOpen: entry.type === "folder" || entry.type === "builtin",
                    execute: () => root.executeAlias(entry)
                }));
            }
        }

        if (cfg.showApps) {
            for (const app of AppSearch.list)
                result.push(root.createAppResultObject(app));
        }

        if (cfg.showToggles && Config.options.search.modules.quickToggles.enable) {
            QuickToggleRegistry.ensureLoaded();
            root.watchQuickToggleRevision = true;
            for (const entry of QuickToggleRegistry.entries) {
                const model = entry.model;
                result.push(resultComp.createObject(null, {
                    key: "qtoggle:" + entry.id,
                    name: model.name,
                    type: Translation.tr("Quick Toggle"),
                    comment: model.statusText,
                    iconName: model.icon,
                    iconType: LauncherSearchResult.IconType.Material,
                    verb: model.toggled ? Translation.tr("Disable") : Translation.tr("Enable"),
                    keepOverviewOpen: true,
                    controlKind: "switch",
                    controlValue: model.toggled,
                    execute: () => model.mainAction()
                }));
            }
        }

        if (cfg.showCommands && Config.options.search.modules.systemControls) {
            for (const cmd of root.systemControlDefinitions)
                result.push(root.createSystemControlResult(cmd));
        }

        if (cfg.showPanels) {
            for (const panel of SearchPanelRegistry.enabledPanels) {
                if (panel.id === "ai")
                    continue;
                result.push(root.createSearchPanelResult(panel));
            }
        }

        if (cfg.showQuicklinks && Config.options.search.modules.quicklinks.enable) {
            for (const link of Array.from(Config.options.search.modules.quicklinks.links ?? []))
                result.push(root.createQuicklinkResult({ link, remainder: "" }));
        }

        if (Config.options.search.ai?.trigger === "suggest" && SearchPanelRegistry.aiPolicyEnabled) {
            result.push(resultComp.createObject(null, {
                key: "tool:ai-ask",
                name: Translation.tr("Ask AI"),
                comment: Translation.tr("Open a chat with the selected model"),
                type: Translation.tr("AI chat"),
                iconName: "auto_awesome",
                iconType: LauncherSearchResult.IconType.Material,
                keepOverviewOpen: true,
                execute: () => { root.query = Config.options.search.prefix.ai; }
            }));
        }

        if (cfg.showFrecency) {
            const cap = Math.max(2, cfg.maxSuggestionsPerSection ?? 5);
            const candidates = [];
            if (Config.options.search.favorites.enable) {
                for (const fav of root.favoriteResults())
                    candidates.push({ score: Number.POSITIVE_INFINITY, ref: fav });
            }
            for (const app of AppSearch.list) {
                const score = AppUsage.getScore(app.id);
                if (score > 0)
                    candidates.push({ score, ref: root.createAppResultObject(app) });
            }
            if (Config.options.search.frecencyData.trackPanels) {
                for (const row of Array.from(Persistent.states.search.panelUsage ?? [])) {
                    const panel = SearchPanelRegistry.byId(String(row?.id ?? ""));
                    if (panel?.enabled())
                        candidates.push({ score: Number(row?.count ?? 0), ref: root.createSearchPanelResult(panel) });
                }
            }
            candidates.sort((a, b) => b.score - a.score);

            const seenKeys = new Set();
            const suggested = [];
            for (const candidate of candidates) {
                const key = String(candidate.ref?.key ?? "");
                if (key.length === 0 || seenKeys.has(key))
                    continue;
                seenKeys.add(key);
                suggested.push(Object.assign({}, candidate.ref, { key: "suggested:" + key }));
                if (suggested.length >= cap)
                    break;
            }
            result = suggested.concat(result);
        }

        return result;
    }

    function _computeResults() {
        let _apps = AppSearch.list; // Keep reference for reactive tracking (unused directly)

        ////////////////// MPRIS (empty query) //////////////////
        if (root.query === "") {
            let mprisResults = [];
            const showNowPlaying = Config.options.search.nowPlaying?.enable ?? Config.options.search.showNowPlayingBubble;
            if (showNowPlaying && MprisController.activePlayer) {
                const player = MprisController.activePlayer;
                const title = player.trackTitle || Translation.tr("Unknown");
                const artist = player.trackArtist || "";
                const displayName = artist ? `${title} — ${artist}` : title;

                mprisResults.push(resultComp.createObject(null, {
                    key: "mpris:now-playing",
                    name: displayName,
                    type: Translation.tr("Now Playing"),
                    verb: MprisController.isPlaying ? Translation.tr("Pause") : Translation.tr("Play"),
                    iconName: MprisController.isPlaying ? "pause" : "play_arrow",
                    iconType: LauncherSearchResult.IconType.Material,
                    trackTitle: title,
                    trackArtist: artist,
                    trackAlbum: player.trackAlbum || "",
                    trackArtUrl: MprisController.artUrl || "",
                    isPlaying: MprisController.isPlaying,
                    playerIdentity: player.identity ?? "",
                    canGoPrevious: MprisController.canGoPrevious,
                    canGoNext: MprisController.canGoNext,
                    canTogglePlaying: MprisController.canTogglePlaying,
                    execute: () => {
                        MprisController.togglePlaying();
                    },
                    actions: [resultComp.createObject(null, {
                            name: Translation.tr("Previous"),
                            iconName: "skip_previous",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                MprisController.previous();
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Next"),
                            iconName: "skip_next",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                MprisController.next();
                            }
                        })]
                }));
            }

            if (Config.options.search.alwaysListApps) {
                const appResultObjects = AppSearch.fuzzyQuery("").slice(0, 60).map(entry => root.createAppResultObject(entry));
                return mprisResults.concat(appResultObjects);
            }

            if (Config.options.search.suggestions.enable)
                return mprisResults.concat(root._computeIdleSuggestions());

            return mprisResults;
        }

        ///////////// Special cases ///////////////
        if (Config.options.search.modules.clipboard && root.query.startsWith(Config.options.search.prefix.clipboard)) {
            // Clipboard
            // The ii Search answers this prefix with its clipboard panel, which reads
            // the history itself; these rows were built behind it and never shown -
            // sixty result objects, each with its actions, on the frame the launcher
            // opens. The tablet drawer and the Waffle menu have no such panel and
            // still list the rows.
            if (GlobalStates.classicOverviewOpen && PanelFamily.isIi)
                return [];
            const searchString = StringUtils.cleanPrefix(root.query, Config.options.search.prefix.clipboard);

            const pinnedMatches = Cliphist.pinnedEntries.filter(e => {
                if (searchString === "")
                    return true;
                return e.toLowerCase().includes(searchString.toLowerCase());
            });

            const fuzzyResults = Cliphist.fuzzyQuery(searchString).filter(e => !Cliphist.isPinned(e));
            const allResults = pinnedMatches.concat(fuzzyResults);

            return allResults.slice(0, 60).map((entry, index, array) => {
                const isPinned = index < pinnedMatches.length;
                const mightBlurImage = Cliphist.entryIsImage(entry) && root.clipboardWorkSafetyActive;
                let shouldBlurImage = mightBlurImage;
                if (mightBlurImage) {
                    shouldBlurImage = shouldBlurImage && (root.containsUnsafeLink(array[index - 1]) || root.containsUnsafeLink(array[index + 1]));
                }
                const type = `#${entry.match(/^\s*(\S+)/)?.[1] || ""}`;
                const contentType = Cliphist.classifyEntry(entry);
                return resultComp.createObject(null, {
                    key: "clip:" + entry.split("\t")[0],
                    rawValue: entry,
                    name: StringUtils.cleanCliphistEntry(entry),
                    verb: "",
                    type: type,
                    pinned: isPinned,
                    category: contentType || "clipboard",
                    execute: () => {
                        Cliphist.copy(entry);
                    },
                    actions: [resultComp.createObject(null, {
                            name: Translation.tr("Copy"),
                            iconName: "content_copy",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Cliphist.copy(entry);
                            }
                        }), resultComp.createObject(null, {
                            name: isPinned ? Translation.tr("Unpin") : Translation.tr("Pin"),
                            iconName: isPinned ? "keep_off" : "keep",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                if (isPinned)
                                    Cliphist.unpin(entry);
                                else
                                    Cliphist.pin(entry);
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Delete"),
                            iconName: "delete",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Cliphist.deleteEntry(entry);
                            }
                        })],
                    blurImage: shouldBlurImage
                });
            }).filter(Boolean);
        } else if (Config.options.search.modules.emojis.enable && root.query.startsWith(Config.options.search.prefix.emojis)) {
            // `:` resolves to the registered grid panel. Keeping this branch
            // empty prevents a second, hidden list of emoji rows from being
            // built on every query.
            return [];
        } else if (Config.options.search.modules.windowSearch && root.query.startsWith(Config.options.search.prefix.windowSearch)) {
            const searchString = root.query.slice(Config.options.search.prefix.windowSearch.length);
            const windows = getWindowResults(searchString);
            return windows.map(w => {
                return resultComp.createObject(null, {
                    key: "win:" + (w.address || w.title || w.class),
                    name: w.title || w.class || "Unknown",
                    type: Translation.tr("Window"),
                    verb: Translation.tr("Focus"),
                    iconName: AppSearch.guessIcon(w.class || ""),
                    iconType: LauncherSearchResult.IconType.System,
                    comment: `${w.class} — Workspace ${w.workspace?.id ?? "?"}`,
                    execute: () => {
                        Hyprland.dispatch(`hl.dsp.focus({window = "address:${w.address}"})`);
                    },
                    actions: [resultComp.createObject(null, {
                            name: Translation.tr("Close"),
                            iconName: "close",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Hyprland.dispatch(`hl.dsp.window.close({window = "address:${w.address}"})`);
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Move here"),
                            iconName: "move_item",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                const activeWsId = Hyprland.focusedMonitor?.activeWorkspace?.id;
                                if (activeWsId) {
                                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${activeWsId}, follow = false, window = "address:${w.address}" })`);
                                } else {
                                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = "e+0", follow = false, window = "address:${w.address}" })`);
                                }
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Copy title"),
                            iconName: "content_copy",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                Quickshell.clipboardText = w.title || w.class || "";
                            }
                        }), resultComp.createObject(null, {
                            name: Translation.tr("Force quit app"),
                            iconName: "dangerous",
                            iconType: LauncherSearchResult.IconType.Material,
                            execute: () => {
                                if (Number(w.pid ?? 0) > 0)
                                    Quickshell.execDetached(["kill", "-KILL", String(w.pid)]);
                            }
                        })]
                });
            }).filter(Boolean);
        }

        ////////////////// Init ///////////////////
        // The same few derivations of the query were recomputed five times
        // over, and the two prefix tests walk the whole registry each call.
        const queryLower = root.query.toLowerCase();
        const queryTrimmed = root.query.trim();
        const queryTrimmedLower = queryTrimmed.toLowerCase();
        const queryHasPrefix = root.queryUsesPrefix(root.query);
        const settingsQueryEligible = root.isSettingsSearchQuery(root.query);

        // NOTE: nonAppResultsTimer is restarted in onQueryChanged, not here
        const mathResultObject = root.mathResult ? resultComp.createObject(null, {
            key: "math:" + root.mathResult,
            name: root.mathResult,
            verb: Translation.tr("Copy"),
            type: Translation.tr("Math result"),
            fontType: LauncherSearchResult.FontType.Monospace,
            iconName: 'calculate',
            iconType: LauncherSearchResult.IconType.Material,
            isMath: Config.options.search.enableMathPreview,
            comment: root.mathExpression,
            actions: (Config.options.calculatorApp?.enable ?? true)
                && /^(?:sin|cos|tan|ln|log|[0-9.,+*/×÷−^!%()πe√x\s-])+$/.test(root.mathExpression)
                ? [resultComp.createObject(null, {
                    name: Translation.tr("Open in Calculator"),
                    iconName: "calculate",
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: (expression => () => GlobalStates.openCalculatorApp("calc", expression))(root.mathExpression)
                })] : [],
            // Captured now: running the row closes Search first, and the
            // query reset that follows clears `mathResult` before this runs.
            execute: ((result, expression) => () => {
                Quickshell.clipboardText = result;
                root.recordCalculation(expression, result);
            })(root.mathResult, root.mathExpression)
        }) : null;
        // Gated here rather than at the point of use: this built a result plus
        // three action objects per path for a list the caller then discarded.
        const fileResultsObject = !Config.options.search.modules.fileSearch ? [] : root.fileResults.map(entry => {
            // fd already marks directories with a trailing separator, so the
            // type comes back for free — no stat, no second process.
            const isDirectory = entry.endsWith("/");
            const path = isDirectory ? entry.slice(0, -1) : entry;
            const separator = path.lastIndexOf("/");
            const displayName = separator >= 0 ? path.slice(separator + 1) : path;
            const parent = separator > 0 ? path.slice(0, separator) : "/";
            const preview = root.fileResultPreview(path, isDirectory);
            return resultComp.createObject(null, {
                key: "fsearch:" + entry,
                // "Directory" is the type SearchItem keys its folder actions off.
                type: isDirectory ? Translation.tr("Directory") : Translation.tr("File"),
                // The row has two lines; a bare path wastes both. The name is
                // what the user typed towards, the location is the context.
                name: displayName,
                comment: root.shortenHomePath(parent),
                category: "filepath",
                filePath: path,
                verb: Translation.tr("Open"),
                // An image is its own icon; everything else gets the symbol for
                // its kind. Either way the row's icon slot is filled — a file
                // row with an empty slot reads as a broken row.
                iconName: preview.length > 0 ? preview : root.fileResultIcon(displayName, isDirectory),
                iconType: preview.length > 0 ? LauncherSearchResult.IconType.Image : LauncherSearchResult.IconType.Material,
                fallbackIconName: root.fileResultIcon(displayName, isDirectory),
                execute: () => {
                    Quickshell.execDetached(["xdg-open", path]);
                },
                actions: [resultComp.createObject(null, {
                        name: Translation.tr("Copy path"),
                        iconName: "content_copy",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.clipboardText = path;
                        }
                    }), resultComp.createObject(null, {
                        name: isDirectory ? Translation.tr("Open in file manager") : Translation.tr("Open folder"),
                        iconName: "folder_open",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            Quickshell.execDetached(["xdg-open", isDirectory ? path : parent]);
                        }
                    }), resultComp.createObject(null, {
                        name: Translation.tr("Browse here"),
                        iconName: "folder_data",
                        iconType: LauncherSearchResult.IconType.Material,
                        execute: () => {
                            const target = isDirectory ? path : parent;
                            root.query = root.fileBrowserQueryForPath(target);
                        }
                    })].concat(root.phoneShareActions(path, isDirectory))
            });
        });

        // MPRIS handled above (empty query case)

        // `,` is an explicit request for files. Without this the prefix is fed
        // to the app fuzzy matcher too, and unrelated apps bury the file rows.
        if (root.queryIsFileSearchPrefixed(root.query))
            return fileResultsObject;
        if (root.queryIsContentSearchPrefixed(root.query))
            return root.contentResults.map(match => root.createContentResult(match));
        if (Config.options.search.modules.math && queryTrimmed === String(Config.options.search.prefix.math))
            return root.calculatorHistoryResults();
        // "force quit kitty" is a command, not a fuzzy app search: the
        // unambiguous verbs answer with running apps only. Plain "quit"/"fechar"
        // stay mixed, since they also start ordinary queries.
        if (/^(force\s*quit|force\s*kill|kill|for[çc]ar\s*(fechar|sair)|matar)\b/i.test(queryTrimmed)) {
            const runningApps = root.forceQuitResults(root.query);
            if (runningApps.length > 0)
                return runningApps.concat(root.processMatches(root.query).map(process => root.createProcessResult(process)));
        }

        const appQuery = StringUtils.cleanPrefix(root.query, Config.options.search.prefix.app);
        const appResultObjects = root.matchApplications(appQuery).slice(0, 60).map(entry => root.createAppResultObject(entry));
        const phoneAppResultObjects = queryHasPrefix
            ? []
            : root.phoneAppMatches(root.query).map(app => root.createPhoneAppResult(app));
        const browserSiteSearchActive = !queryHasPrefix && (Config.options.search.browserSites?.enable ?? true);
        if (browserSiteSearchActive)
            root.watchBrowserSites = true;
        const browserSiteResultObjects = browserSiteSearchActive
            ? BrowserSites.matchSites(root.query).map(site => root.createBrowserSiteResult(site))
            : [];
        const settingsSearchActive = settingsQueryEligible
            && Config.options.search.modules.settingsToggles.enable;
        const maxInlineSettings = Math.max(0, Config.options.search.modules.settingsToggles.maxInlineResults);
        if (settingsSearchActive && maxInlineSettings > 0) {
            root.watchSettingsIndex = true;
            if (!root.settingsIndexReady)
                AiSettingsIntegration.ensureIndex();
        }
        const settingsMatches = settingsSearchActive && root.settingsIndexReady
            ? AiSettingsIntegration.search(root.query, 100)
            : [];
        const settingsResultObjects = settingsSearchActive && maxInlineSettings > 0
            ? settingsMatches.slice(0, maxInlineSettings).map(setting => root.createSettingsResultObject(setting))
            : [];
        const settingsPanelResultObjects = settingsSearchActive && maxInlineSettings === 0
            && (root.settingsIndexReady ? settingsMatches.length > 0 : appResultObjects.length === 0)
            ? [root.createSettingsPanelResultObject(settingsMatches.length)]
            : [];
        const launcherActionObjects = root.allActions.map(action => {
            const actionString = `${Config.options.search.prefix.action}${action.action}`;
            if (actionString.startsWith(root.query) || root.query.startsWith(actionString)) {
                return resultComp.createObject(null, {
                    key: "action:" + action.action,
                    name: root.query.startsWith(actionString) ? root.query : actionString,
                    verb: Translation.tr("Run"),
                    type: Translation.tr("Action"),
                    iconName: 'settings_suggest',
                    iconType: LauncherSearchResult.IconType.Material,
                    execute: () => {
                        action.execute(root.query.split(" ").slice(1).join(" "));
                    }
                });
            }
            return null;
        }).filter(Boolean);

        // Shell snippet results
        const snippetActions = getShellSnippetActions();
        const shellSnippetObjects = snippetActions.map(snippet => {
            const snippetString = `${Config.options.search.prefix.action}${snippet.action}`;
            if (snippetString.startsWith(root.query) || root.query.startsWith(snippetString)) {
                return resultComp.createObject(null, {
                    key: "snippet:" + snippet.action,
                    name: snippet.name,
                    verb: Translation.tr("Run"),
                    type: Translation.tr("Script"),
                    iconName: 'code',
                    iconType: LauncherSearchResult.IconType.Material,
                    comment: snippet.command,
                    execute: () => {
                        snippet.execute(root.query.split(" ").slice(1).join(" "));
                    }
                });
            }
            return null;
        }).filter(Boolean);

        //////// Prioritized by prefix /////////
        let result = [];

        if (queryTrimmed.length === 0)
            result = result.concat(root.favoriteResults());

        // App/Folder/Command Aliases
        const aliases = root.configuredAliases;
        const normalizedAliasQuery = root.normalizedAlias(root.query);
        const aliasObjects = aliases.map(entry => {
            if (normalizedAliasQuery.length > 0
                    && root.normalizedAlias(entry?.alias) === normalizedAliasQuery
                    && root.aliasAvailable(entry)) {
                if (entry.type === "app") {
                    const app = DesktopEntries.byId(entry.target);
                    if (app) {
                        return resultComp.createObject(null, {
                            key: root.appResultKey(app),
                            id: app.id,
                            name: app.name,
                            iconName: app.icon,
                            iconType: LauncherSearchResult.IconType.System,
                            verb: Translation.tr("Open"),
                            type: Translation.tr("App Alias"),
                            isAlias: true,
                            execute: () => root.executeAlias(entry)
                        });
                    }
                } else if (entry.type === "folder") {
                    return resultComp.createObject(null, {
                        key: "alias:" + entry.alias,
                        name: entry.target,
                        iconName: "folder",
                        iconType: LauncherSearchResult.IconType.Material,
                        verb: Translation.tr("Browse"),
                        type: Translation.tr("Folder Alias"),
                        isAlias: true,
                        comment: entry.target,
                        execute: () => root.executeAlias(entry)
                    });
                } else if (entry.type === "command") {
                    return resultComp.createObject(null, {
                        key: "alias:" + entry.alias,
                        name: entry.target,
                        iconName: "terminal",
                        iconType: LauncherSearchResult.IconType.Material,
                        verb: Translation.tr("Run"),
                        type: Translation.tr("Command Alias"),
                        isAlias: true,
                        execute: () => root.executeAlias(entry)
                    });
                } else if (entry.type === "builtin") {
                    let verb = Translation.tr("Open");
                    let icon = "explore";
                    let typeName = Translation.tr("Mode");
                    let name = entry.target;
                    const registeredPanel = SearchPanelRegistry.byId(entry.target);

                    if (registeredPanel) {
                        icon = registeredPanel.icon;
                        name = registeredPanel.label;
                        typeName = Translation.tr("Search panel");
                    } else if (entry.target === "math") {
                        icon = "calculate";
                        name = Translation.tr("Calculator");
                    }

                    return resultComp.createObject(null, {
                        key: "mock:" + entry.target,
                        name: name,
                        iconName: icon,
                        iconType: LauncherSearchResult.IconType.Material,
                        verb: verb,
                        type: typeName,
                        comment: Translation.tr("Alias: ") + entry.alias,
                        isBuiltin: true,
                        isAlias: true,
                        execute: () => root.executeAlias(entry)
                    });
                }
            }
            return null;
        }).filter(Boolean);
        result = result.concat(aliasObjects);

        // An engine trigger or an address leads the list: Enter should do the
        // one thing the text unmistakably asks for.
        if (!queryHasPrefix) {
            const engineMatch = root.engineShortcutMatch(root.query);
            if (engineMatch) {
                result.push(root.createEngineShortcutResult(engineMatch));
            } else {
                const address = root.addressFromQuery(root.query);
                if (address.length > 0)
                    result.push(root.createAddressResult(address, root.query.trim()));
            }
        }

        const isMath = root.isMathQuery(root.query);
        const startsWithShellCommandPrefix = Config.options.search.modules.shellCommand
            && root.query.startsWith(Config.options.search.prefix.shellCommand);
        const startsWithWebSearchPrefix = Config.options.search.modules.webSearch
            && root.query.startsWith(Config.options.search.prefix.webSearch);

        // System Controls matches
        const systemControlResults = [];
        let queryClean = queryTrimmedLower;
        const hasColonPrefix = queryClean.startsWith(":");
        if (hasColonPrefix) {
            queryClean = queryClean.slice(1);
        }

        if (Config.options.search.modules.systemControls && (hasColonPrefix || queryClean.length >= 2)) {
            const sysCommands = root.systemControlDefinitions;
            const matches = sysCommands.filter(c => c.cmd.startsWith(queryClean));
            for (const match of matches)
                systemControlResults.push(root.createSystemControlResult(match));
        }

        if (systemControlResults.length > 0) {
            result = result.concat(systemControlResults);
        }

        if (isMath && mathResultObject) {
            result.push(mathResultObject);
        } else if (startsWithShellCommandPrefix) {
            result.push(root.createCommandResultObject());
        } else if (startsWithWebSearchPrefix) {
            result = result.concat(root.createWebSuggestionResults());
            result.push(root.createWebSearchResultObject());
        }

        //////////////// Files /////////////////
        result = result.concat(fileResultsObject);

        //////////////// Apps //////////////////
        result = result.concat(appResultObjects);

        //////////////// Phone apps //////////////////
        result = result.concat(phoneAppResultObjects);

        //////////////// Sites //////////////////
        result = result.concat(browserSiteResultObjects);

        ////////////// Settings //////////////////
        // App rows remain the primary launcher results. Settings matches are
        // useful controls in the same list, but belong after the programs
        // rather than displacing them at the top of every broad query.
        result = result.concat(settingsResultObjects);
        result = result.concat(settingsPanelResultObjects);

        ////////// Cheat Sheet tabs //////////
        for (const tab of root.cheatsheetTabMatches(root.query)) {
            result.push(resultComp.createObject(null, {
                key: "cheatsheet:" + tab.id,
                name: tab.label,
                type: Translation.tr("Cheat Sheet"),
                verb: Translation.tr("Open"),
                iconName: tab.icon,
                iconType: LauncherSearchResult.IconType.Material,
                comment: Translation.tr("Cheat Sheet"),
                execute: () => GlobalStates.openCheatsheet(tab.id)
            }));
        }

        ////////// Notes //////////
        for (const note of root.noteMatches(root.query)) {
            result.push(resultComp.createObject(null, {
                key: "note:" + note.id,
                name: note.title && note.title.length > 0 ? note.title : Translation.tr("Untitled note"),
                type: Translation.tr("Note"),
                verb: Translation.tr("Open"),
                iconName: note.icon && note.icon.length > 0 ? note.icon : "description",
                iconType: LauncherSearchResult.IconType.Material,
                comment: note.preview && note.preview.length > 0 ? note.preview : Translation.tr("Note"),
                execute: () => GlobalStates.openNotes(note.id)
            }));
        }

        ////////// Hyprland keybinds //////////
        if (Config.options.search.modules.keybinds.enable && settingsQueryEligible
                && (root.watchKeybinds || appResultObjects.length === 0
                    || /\b(super|ctrl|alt|shift|keybind|bind|shortcut|atalho|workspace|window|screenshot|volume|brightness|lock|focus|move|close|kill|toggle)\b/i.test(queryTrimmed))) {
            for (const binding of root.keybindMatches(root.query, 3))
                result.push(root.createKeybindResultObject(binding));
        }

        if (queryTrimmed.length >= 2) {
            for (const panel of root.searchPanelMatches(root.query))
                result.push(root.createSearchPanelResult(panel));
        }

        if (appResultObjects.length === 0
                || /\b(sport|sports|esporte|game|jogo|match|live|score|placar|nba|nfl|nhl|mlb|f1|ufc|soccer|futebol|football|premier|champions|brasileir|libertadores|espn)\b/i.test(queryTrimmed)) {
            for (const game of root.liveSportsResults(root.query))
                result.push(root.createLiveSportsResult(game));
        }

        for (const quicklink of root.quicklinkMatches(root.query))
            result.push(root.createQuicklinkResult(quicklink));

        // Panels with no prefix stay discoverable through explicit, compact
        // rows; their query is preserved as the panel's own filter.
        const naturalQuery = queryTrimmed.toLocaleLowerCase();
        if (Config.options.search.modules.settingsToggles.enable
                && settingsPanelResultObjects.length === 0
                && ["settings", "config", "configurar", "dotfiles"].some(keyword => keyword.includes(naturalQuery))) {
            result.push(root.createSettingsPanelResultObject(0));
        }
        if (Config.options.search.modules.keybinds.enable
                && ["keybind", "keybinds", "atalho", "shortcuts", "bind"].some(keyword => keyword.includes(naturalQuery))) {
            result.push(resultComp.createObject(null, {
                key: "panel:keybinds",
                name: Translation.tr("Keybinds"),
                type: Translation.tr("Keybinds"),
                verb: Translation.tr("Open"),
                iconName: "keyboard",
                iconType: LauncherSearchResult.IconType.Material,
                comment: Translation.tr("Search all Hyprland shortcuts"),
                panelId: "keybinds",
                keepOverviewOpen: true,
                execute: () => GlobalStates.openSearchPanel("keybinds")
            }));
        }

        ////////// Quick toggles //////////
        if (Config.options.search.modules.quickToggles.enable && queryTrimmed.length >= 2) {
            const quickToggleQuery = queryTrimmedLower;
            const matchedToggles = QuickToggleRegistry.matchEntries(quickToggleQuery);
            if (matchedToggles.length > 0 && !root.watchQuickToggleRevision)
                root.watchQuickToggleRevision = true;
            for (const entry of matchedToggles) {
                const model = entry.model;
                result.push(resultComp.createObject(null, {
                    key: "qtoggle:" + entry.id,
                    name: model.name,
                    type: Translation.tr("Quick Toggle"),
                    comment: model.statusText,
                    iconName: model.icon,
                    iconType: LauncherSearchResult.IconType.Material,
                    verb: model.toggled ? Translation.tr("Disable") : Translation.tr("Enable"),
                    keepOverviewOpen: true,
                    controlKind: "switch",
                    controlValue: model.toggled,
                    execute: () => model.mainAction()
                }));
            }
        }

        ////////// Shell actions //////////
        if (Config.options.search.modules.shellActions && queryTrimmed.length >= 1) {
            const shellActionQuery = queryTrimmedLower;
            const matchedShellActions = [];
            for (const action of ShellActionRegistry.actions) {
                if (!action.searchable || !action.enabled())
                    continue;
                const tier = root.shellActionMatchTier(action, shellActionQuery);
                if (tier < 0)
                    continue;
                const localizedName = Translation.tr(action.name);
                const usageScore = action.app ? AppUsage.getScore("shell:" + action.id) : 0;
                const score = SearchRanking.shellActionScore(
                    action.name,
                    localizedName,
                    tier,
                    usageScore,
                    AppSearch.frecencySearch
                );
                matchedShellActions.push({ action, localizedName, tier, score });
            }
            matchedShellActions.sort((left, right) => right.score - left.score);
            for (const entry of matchedShellActions) {
                const action = entry.action;
                const useIiMono = String(Config.options?.appearance?.iconTheme ?? "") === "ii-icon-pack" && Boolean(action.customMonoLogo);
                const resolvedShellLogo = useIiMono ? action.customMonoLogo : (action.customLogo || "");
                result.push(resultComp.createObject(null, {
                    key: "shell:" + action.id,
                    id: "shell:" + action.id,
                    name: entry.localizedName,
                    type: action.app ? Translation.tr("App") : Translation.tr("Shell"),
                    comment: action.app ? Translation.tr("Shell app") : Translation.tr(action.category),
                    iconName: resolvedShellLogo ? resolvedShellLogo : action.icon,
                    fallbackIconName: action.icon,
                    iconType: resolvedShellLogo ? LauncherSearchResult.IconType.Image : LauncherSearchResult.IconType.Material,
                    verb: Translation.tr("Open"),
                    controlKind: action.id === "barToggle" ? "switch" : "",
                    controlValue: action.id === "barToggle" ? GlobalStates.barOpen : null,
                    keepOverviewOpen: action.id === "barToggle",
                    matchTier: entry.tier,
                    execute: () => {
                        if (action.app)
                            AppUsage.recordLaunch("shell:" + action.id);
                        ShellActionRegistry.trigger(action.id);
                    }
                }));
            }
        }

        ////////// Launcher actions ////////////
        result = result.concat(launcherActionObjects);

        ////////// Shell snippets //////////////
        result = result.concat(shellSnippetObjects);

        ////////// Text snippets ///////////////
        for (const snippet of root.snippetMatches(root.query))
            result.push(root.createSnippetResult(snippet));

        ////////// Force quit apps /////////////
        result = result.concat(root.forceQuitResults(root.query));

        ////////// Processes ///////////////////
        for (const process of root.processMatches(root.query))
            result.push(root.createProcessResult(process));

        ////////// System Health ////////////
        for (const match of root.healthMatches(root.query))
            result.push(root.createHealthResult(match));

        ////////// Modes & routines ////////////
        for (const mode of root.modeMatches(root.query))
            result.push(root.createModeResult(mode));
        for (const routine of root.routineMatches(root.query))
            result.push(root.createRoutineResult(routine));

        ////////// Bluetooth devices ///////////
        for (const device of root.bluetoothMatches(root.query))
            result.push(root.createBluetoothResult(device));

        ////////// Local tools & generators ////////////
        for (const match of root.toolEntries(root.query))
            result.push(root.createToolResult(match));

        ////////// AI chat panel ////////////
        // Natural-language terms ("ai", "chat", "ask ai…"…) open the AI
        // panel; "ask ai <message>" seeds the message.
        for (const match of root.aiPanelMatches(root.query))
            result.push(root.createAiPanelResult(match));

        ////////// Module shortcuts ////////////
        // Typing module names shows a shortcut to switch to that mode
        if (queryLower.length >= 2) {
            for (const mod of root.moduleShortcutDefinitions) {
                if (!mod.enabled() || root.registryOwnedPrefixes().has(mod.prefix))
                    continue;
                if (!mod.names.some(n => n.startsWith(queryLower)))
                    continue;
                const execFn = () => {
                    root.query = mod.prefix;
                };
                result.push(resultComp.createObject(null, {
                    key: "shortcut:" + mod.label,
                    name: mod.label,
                    type: Translation.tr("Built-in"),
                    verb: Translation.tr("Switch"),
                    iconName: mod.icon,
                    iconType: LauncherSearchResult.IconType.Material,
                    isBuiltin: true,
                    execute: execFn
                }));
            }
        }

        // Fallbacks are opt-in and only appear when the regular producers
        // found nothing. They replace the old unavoidable trio with a user
        // ordered list, while prefix modes keep their exact behavior.
        if (queryTrimmed.length > 0 && result.length === 0 && !queryHasPrefix)
            result = result.concat(root.fallbackResults());

        /// Command, AI and web continuations ///
        // The normal Search keeps these as its final section even when other
        // classes matched: a sentence may be both an app/file match and an AI
        // question, and a command name may resemble an installed application.
        // Explicit prefixes own their result set and must not receive this trio.
        const showNormalContinuations = Config.options.search.prefix.showDefaultActionsWithoutPrefix
            && queryTrimmed.length > 0
            && !queryHasPrefix;
        if (showNormalContinuations) {
            if (Config.options.search.modules.shellCommand && !startsWithShellCommandPrefix)
                result.push(root.createCommandResultObject());
            // The AI panel terms already answer with a properly seeded
            // message; the raw continuation would repeat it with the term
            // itself inside the message.
            if (SearchPanelRegistry.aiPolicyEnabled && root.aiPanelMatches(root.query).length === 0)
                result.push(root.createAiAskResultObject());
            if (Config.options.search.modules.webSearch && !startsWithWebSearchPrefix) {
                result = result.concat(root.createWebSuggestionResults());
                result.push(root.createWebSearchResultObject());
            }
        }

        // Filter out duplicate original apps/folders/commands if an alias is shown.
        const normalizedActiveAliasQuery = root.normalizedAlias(root.query);
        const activeAliases = root.configuredAliases.filter(entry => normalizedActiveAliasQuery.length > 0
            && root.normalizedAlias(entry?.alias) === normalizedActiveAliasQuery);
        const activeAppAliasIds = new Set(activeAliases
            .filter(alias => alias.type === "app")
            .map(alias => {
                const app = DesktopEntries.byId(alias.target);
                return app ? app.id : alias.target;
            }));

        if (activeAliases.length > 0) {
            result = result.filter(item => {
                if (!item || !item.key)
                    return false;
                for (const alias of activeAliases) {
                    if (alias.type === "app" && item.isAlias !== true && item.key.startsWith("app:") && activeAppAliasIds.has(item.key.slice(4)))
                        return false;
                    if (alias.type === "folder" && item.key.startsWith("file:")) {
                        const filePath = item.key.slice(5);
                        const homePath = FileUtils.trimFileProtocol(Directories.home);
                        const targetNormalized = alias.target.startsWith("/") ? alias.target : alias.target.startsWith("~") ? alias.target.replace("~", homePath) : homePath + "/" + alias.target;
                        const cleanFilePath = filePath.replace(/\/+$/, "");
                        const cleanTarget = targetNormalized.replace(/\/+$/, "");
                        if (cleanFilePath === cleanTarget)
                            return false;
                    }
                    if (alias.type === "command" && item.key === "command:" + alias.target)
                        return false;
                }
                return true;
            });
        }

        return result;
    }

    Connections {
        target: MprisController
        function onActivePlayerChanged() {
            root.mprisTrigger++;
        }
        function onIsPlayingChanged() {
            root.mprisTrigger++;
        }
        function onTrackChanged() {
            root.mprisTrigger++;
        }
        function onArtUrlChanged() {
            root.mprisTrigger++;
        }
    }

    Connections {
        target: AppUsage
        function onLaunchDataChanged() {
            if (root.hasResultConsumer)
                root._scheduleResultsUpdate();
        }
    }

    Connections {
        target: root.watchKeybinds ? HyprlandKeybinds : null
        function onDefaultKeybindsChanged() {
            root._scheduleResultsUpdate();
        }
        function onUserKeybindsChanged() {
            root._scheduleResultsUpdate();
        }
    }

    function createResult(properties) {
        return {
            key: properties.key || "",
            type: properties.type || "",
            fontType: properties.fontType !== undefined ? properties.fontType : LauncherSearchResult.FontType.Normal,
            name: properties.name || "",
            rawValue: properties.rawValue || "",
            iconName: properties.iconName || "",
            iconType: properties.iconType !== undefined ? properties.iconType : LauncherSearchResult.IconType.None,
            verb: properties.verb || "",
            blurImage: !!properties.blurImage,
            pinned: !!properties.pinned,
            execute: properties.execute || (() => {
                    print("Not implemented");
                }),
            actions: properties.actions || [],
            id: properties.id || "",
            shown: properties.shown !== undefined ? properties.shown : true,
            comment: properties.comment || "",
            runInTerminal: !!properties.runInTerminal,
            genericName: properties.genericName || "",
            keywords: properties.keywords || [],
            isMath: !!properties.isMath,
            isBuiltin: !!properties.isBuiltin,
            isAlias: !!properties.isAlias,
            isFallback: !!properties.isFallback,
            keepOverviewOpen: !!properties.keepOverviewOpen,
            requiresConfirmation: !!properties.requiresConfirmation,
            controlKind: properties.controlKind || "",
            controlValue: properties.controlValue ?? null,
            panelId: properties.panelId || "",
            pinnable: properties.pinnable !== undefined ? properties.pinnable : true,
            matchTerms: properties.matchTerms || [],
            category: properties.category || properties.type || "",
            settingRef: properties.settingRef ?? null,
            keyHints: properties.keyHints ?? [],
            feedbackText: properties.feedbackText || "",
            filePath: properties.filePath || "",
            fallbackIconName: properties.fallbackIconName || "",
            siteSource: properties.siteSource || "",
            trackTitle: properties.trackTitle || "",
            trackArtist: properties.trackArtist || "",
            trackAlbum: properties.trackAlbum || "",
            trackArtUrl: properties.trackArtUrl || "",
            isPlaying: !!properties.isPlaying,
            playerIdentity: properties.playerIdentity || "",
            canGoPrevious: properties.canGoPrevious !== undefined ? !!properties.canGoPrevious : false,
            canGoNext: properties.canGoNext !== undefined ? !!properties.canGoNext : false,
            canTogglePlaying: properties.canTogglePlaying !== undefined ? !!properties.canTogglePlaying : false,
            matchTier: properties.matchTier !== undefined ? properties.matchTier : -1
        };
    }

    function settingsIntegrationSearch(query: string): var {
        const maxInline = Math.max(0, Config.options.search.modules.settingsToggles.maxInlineResults);
        return maxInline > 0 ? AiSettingsIntegration.search(query, maxInline) : [];
    }

    readonly property var resultComp: {
        "createObject": function (parent, properties) {
            return root.createResult(properties);
        }
    }

    IpcHandler {
        target: "launcherSearch"
        function setQuery(q: string): void {
            root.query = q;
        }
    }
}
