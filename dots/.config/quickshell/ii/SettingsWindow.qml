pragma ComponentBehavior: Bound

//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Qt5Compat.GraphicalEffects
import "modules/settings"
// Opened by address by the pages: stock Quickshell finds what these folders use only if they are imported.
import "modules/settings/configs/sections" as SectionFiles

Item {
    id: root
    LayoutMirroring.enabled: Config.interfaceRtl
    LayoutMirroring.childrenInherit: true
    required property FloatingWindow hostWindow
    property bool _destroying: false
    property real contentPadding: 8

    property int currentPage: 0
    property real scrollPos: 0
    property int previousPage: 0
    property string lastSearch: ""
    property int lastSearchIndex: -1
    property int resultsCount: 0
    property string activeSearchQuery: ""
    property string pendingSearchText: ""
    // Enter was pressed for pendingSearchText: a miss shakes the bar.
    property bool pendingSearchAccepted: false
    property string typedSearch: ""

    // Results follow typing, like the launcher; a burst of keystrokes scores
    // and builds once.
    Timer {
        id: liveSearchTimer
        interval: 120
        onTriggered: {
            if (root.typedSearch.trim() === "")
                return;
            if (!SearchRegistry.indexed) {
                root.pendingSearchText = root.typedSearch;
                root.pendingSearchAccepted = false;
                SearchRegistry.ensureIndexing();
                return;
            }
            root.acceptSearch(root.typedSearch, false);
        }
    }

    property string pendingSectionHighlight: ""
    property string pendingSubPage: ""

    // Settings navigation is intentionally session-local. The stack contains
    // the states behind the current page, including an open sub-page, and is
    // capped so a long exploratory session cannot grow without bound.
    property var navigationHistory: []
    property var navigationForwardHistory: []
    property bool navigationHistoryActive: false
    property bool restoringNavigation: false
    property int observedHistoryPage: -1
    property string observedHistorySubPage: ""
    property var pendingNavigationRestore: null

    // Top-level ConfigSubPageHosts register here when they are created. This
    // used to be a walk over the whole page tree inside a binding, which ran
    // again for every item the page added while it was being built.
    property var subPageHosts: []

    function registerSubPageHost(host) {
        if (root.subPageHosts.indexOf(host) === -1)
            root.subPageHosts = root.subPageHosts.concat([host]);
    }

    function unregisterSubPageHost(host) {
        if (root.subPageHosts.indexOf(host) !== -1)
            root.subPageHosts = root.subPageHosts.filter(entry => entry !== host);
    }

    function isWithin(node, ancestor) {
        for (let p = node; p; p = p.parent) {
            if (p === ancestor)
                return true;
        }
        return false;
    }

    function findSubPageHost(page) {
        if (!page)
            return null;
        if (page.navigationPath !== undefined)
            return page;
        for (const host of root.subPageHosts) {
            if (host && root.isWithin(host, page))
                return host;
        }
        return null;
    }

    function currentSubPagePath() {
        const host = root.activeNavigationHost;
        if (host && host.navigationPath !== undefined)
            return host.navigationPath.map(value => value.toString());

        if (!pageLoader.current || !pageLoader.item || pageLoader.item.activeSubPage === undefined)
            return [];
        const url = pageLoader.item.activeSubPage.toString();
        return url === "" ? [] : [url];
    }

    function currentSubPageUrl() {
        const path = root.currentSubPagePath();
        return path.length > 0 ? JSON.stringify(path) : "";
    }

    readonly property var activeNavigationHost: pageLoader.current ? root.findSubPageHost(pageLoader.item) : null

    function subPagePathFromState(state) {
        if (!state || !state.subPage)
            return [];
        try {
            const parsed = JSON.parse(state.subPage);
            return Array.isArray(parsed) ? parsed : [state.subPage];
        } catch (error) {
            // Keep compatibility with the single-URL representation used
            // before nested subpages were included in the history.
            return [state.subPage];
        }
    }

    // Deep links (search results, IPC) carry registry-relative paths such as
    // "ai/CustomModelsConfig.qml". Loader resolves a relative source against
    // ConfigSubPageHost.qml's own directory, which silently misses the file —
    // so anchor every relative entry to the settings configs folder here.
    function resolveSubPageEntry(value) {
        const raw = String(value ?? "");
        // Qt.resolvedUrl() inside shell components returns Quickshell's
        // `qs:/...` scheme. It is already absolute even though it has no
        // `://`; prefixing the configs directory produces
        // `modules/settings/configs/qs:/...` and the Loader silently fails.
        if (raw === "" || /^[A-Za-z][A-Za-z0-9+.-]*:/.test(raw))
            return raw;
        return Qt.resolvedUrl("modules/settings/configs/" + raw).toString();
    }

    function restoreSubPagePath(encodedPath) {
        if (!pageLoader.current || pageLoader.status !== Loader.Ready)
            return false;
        const path = encodedPath ? root.subPagePathFromState({ subPage: encodedPath }) : [];
        // A page with no nested pages may still take a deep link - a tab name,
        // say. It reads the raw id: resolved, "store" would be a file that
        // does not exist.
        if (path.length === 1 && pageLoader.item && typeof pageLoader.item.restoreSubPage === "function"
                && pageLoader.item.restoreSubPage(String(path[0])))
            return true;
        const resolved = path.map(entry => root.resolveSubPageEntry(entry));
        const host = root.activeNavigationHost;
        if (host && host.restoreNavigationPath) {
            host.restoreNavigationPath(resolved);
            return true;
        }

        if (pageLoader.item && pageLoader.item.activeSubPage !== undefined)
            pageLoader.item.activeSubPage = resolved.length > 0 ? resolved[0] : "";
        return false;
    }

    function sameNavigationState(a, b) {
        return a && b && a.page === b.page && a.subPage === b.subPage;
    }

    function currentNavigationState() {
        // `pageLoader.item` can still be the outgoing page while its switch
        // animation is running. The observed state is updated synchronously,
        // so it remains the authoritative browser-like location here.
        if (root.navigationHistoryActive && root.observedHistoryPage >= 0) {
            return {
                page: root.observedHistoryPage,
                subPage: root.observedHistorySubPage
            };
        }
        return {
            page: root.currentPage,
            subPage: root.currentSubPageUrl()
        };
    }

    function appendNavigationState(stack, state) {
        if (!state)
            return stack;
        const last = stack.length > 0 ? stack[stack.length - 1] : null;
        if (root.sameNavigationState(last, state))
            return stack;
        let next = stack.concat([state]);
        if (next.length > 10)
            next = next.slice(next.length - 10);
        return next;
    }

    function rememberObservedState() {
        if (!root.navigationHistoryActive || root.restoringNavigation || root.observedHistoryPage < 0)
            return;

        const state = {
            page: root.observedHistoryPage,
            subPage: root.observedHistorySubPage
        };
        const last = root.navigationHistory.length > 0
            ? root.navigationHistory[root.navigationHistory.length - 1]
            : null;
        if (root.sameNavigationState(last, state))
            return;

        root.navigationHistory = root.appendNavigationState(root.navigationHistory, state);
        // A page/sub-page chosen after going back starts a new branch, just as
        // in a browser. The forward button must not resurrect the abandoned
        // branch.
        root.navigationForwardHistory = [];
    }

    function beginNavigationSession() {
        root.navigationHistory = [];
        root.navigationForwardHistory = [];
        root.restoringNavigation = false;
        root.pendingNavigationRestore = null;
        root.observedHistoryPage = root.currentPage;
        root.observedHistorySubPage = root.currentSubPageUrl();
        root.navigationHistoryActive = true;
    }

    function endNavigationSession() {
        // A sub-page is part of the session too. Clear it when the window
        // closes so reopening Settings always starts at the page itself and
        // never inherits a stale overlay from the previous session.
        if (pageLoader.item && pageLoader.item.activeSubPage !== undefined)
            pageLoader.item.activeSubPage = "";
        root.navigationHistoryActive = false;
        root.navigationHistory = [];
        root.navigationForwardHistory = [];
        root.restoringNavigation = false;
        root.pendingNavigationRestore = null;
        root.observedHistoryPage = -1;
        root.observedHistorySubPage = "";
    }

    function handleObservedPageChanged() {
        if (root.navigationHistoryActive && root.observedHistoryPage !== root.currentPage)
            root.rememberObservedState();
        root.observedHistoryPage = root.currentPage;
        root.observedHistorySubPage = "";
    }

    function handleObservedSubPageChanged() {
        // A page switch can detach the old host before the page-change
        // handler has saved its path.
        if (root.observedHistoryPage !== root.currentPage)
            return;
        const nextSubPage = root.currentSubPageUrl();
        if (!root.navigationHistoryActive) {
            root.observedHistorySubPage = nextSubPage;
            return;
        }
        if (root.restoringNavigation) {
            root.observedHistorySubPage = nextSubPage;
            if (root.pendingNavigationRestore
                    && nextSubPage === root.pendingNavigationRestore.subPage)
                root.finishNavigationRestore();
            return;
        }
        if (nextSubPage === root.observedHistorySubPage)
            return;

        // The built-in sub-page back buttons clear activeSubPage. If the
        // previous stack entry is the page underneath, consume that entry
        // instead of adding a duplicate forward transition.
        const last = root.navigationHistory.length > 0
            ? root.navigationHistory[root.navigationHistory.length - 1]
            : null;
        if (nextSubPage === "" && root.observedHistorySubPage !== ""
                && root.sameNavigationState(last, { page: root.currentPage, subPage: "" })) {
            root.navigationHistory = root.navigationHistory.slice(0, -1);
            root.navigationForwardHistory = root.appendNavigationState(
                root.navigationForwardHistory,
                { page: root.currentPage, subPage: root.observedHistorySubPage });
        } else {
            root.rememberObservedState();
        }
        root.observedHistorySubPage = nextSubPage;
    }

    function finishNavigationRestore() {
        if (!root.restoringNavigation)
            return;
        root.pendingNavigationRestore = null;
        root.observedHistoryPage = root.currentPage;
        root.observedHistorySubPage = root.currentSubPageUrl();
        Qt.callLater(() => {
            if (!root || root._destroying)
                return;
            root.restoringNavigation = false;
        });
    }

    function restoreNavigationState(target) {
        root.restoringNavigation = true;
        root.pendingNavigationRestore = target;

        if (root.currentPage !== target.page) {
            root.currentPage = target.page;
        } else if (root.restoreSubPagePath(target.subPage)) {
            // The corresponding navigation-path signal finishes the restore
            // after all nested loaders have received their target pages.
            if (target.subPage === root.currentSubPageUrl())
                root.finishNavigationRestore();
        } else {
            root.finishNavigationRestore();
        }
        return true;
    }

    // A page with unsaved edits registers itself here while it is shown (power/FanControlConfig).
    // Navigation asks it first: interceptLeave(proceed) returns true when it takes over, shows
    // its own confirmation and calls proceed() once the user saves or discards.
    property var leaveGuard: null
    function guardLeave(proceed): bool {
        const guard = root.leaveGuard;
        return !!guard && typeof guard.interceptLeave === "function" && guard.interceptLeave(proceed);
    }

    function navigateBack() {
        if (root.guardLeave(() => root.navigateBack()))
            return true;
        if (!root.navigationHistoryActive || root.restoringNavigation
                || root.navigationHistory.length === 0)
            return false;

        const current = root.currentNavigationState();
        const target = root.navigationHistory[root.navigationHistory.length - 1];
        root.navigationHistory = root.navigationHistory.slice(0, -1);
        root.navigationForwardHistory = root.appendNavigationState(
            root.navigationForwardHistory, current);
        return root.restoreNavigationState(target);
    }

    function navigateForward() {
        if (root.guardLeave(() => root.navigateForward()))
            return true;
        if (!root.navigationHistoryActive || root.restoringNavigation
                || root.navigationForwardHistory.length === 0)
            return false;

        const current = root.currentNavigationState();
        const target = root.navigationForwardHistory[root.navigationForwardHistory.length - 1];
        root.navigationForwardHistory = root.navigationForwardHistory.slice(0, -1);
        root.navigationHistory = root.appendNavigationState(root.navigationHistory, current);
        return root.restoreNavigationState(target);
    }

    // ── Flat page list, derived from SettingsPageRegistry ────────────────
    // Pages are addressed by stable `id`, not index — use pageIndexById().
    // A page a restricted family has no surface for is treated exactly like a hidden
    // page: absent from the sidebar and skipped by cycling. Its index in this array is
    // still its index, so deep links and pageIndexById() do not move between families.
    property var pages: SettingsPageRegistry.pages.map(p => ({
                id: p.id,
                name: p.name,
                icon: p.icon,
                component: p.component,
                hidden: p.hidden === true
                    || !SettingsPageRegistry.availableForFamily(p, PanelFamily.current)
            }))

    // Hidden pages sit at the end of the list; nav pages come first. A family-restricted
    // page can sit anywhere, so cycling walks the visible indices rather than counting them.

    readonly property var navPageIndices: {
        const visible = [];
        for (let i = 0; i < root.pages.length; i++) {
            if (!root.pages[i].hidden)
                visible.push(i);
        }
        return visible;
    }

    function pageIndexById(id) {
        // A page folded into another (registry `movedTo`) opens its new home
        const moved = SettingsPageRegistry.pageById(id)?.movedTo;
        return SettingsPageRegistry.pageIndexById(moved ?? id);
    }

    /*
     * A search landmark - a heading on a hero card, pane or chip - has no
     * ContentSection to claim the highlight request. Sections and controls
     * claim theirs within a tick; whatever is left after that is looked up as
     * text in the page (retrying while lazy parts and sub-pages build) and
     * flashed in place.
     */
    Connections {
        target: SearchRegistry
        function onCurrentSearchChanged() {
            if (SearchRegistry.currentSearch !== "")
                landmarkLocator.locate(SearchRegistry.currentSearch);
        }
    }

    Timer {
        id: landmarkLocator
        property string wanted: ""
        property int attempts: 0
        interval: 120
        repeat: true

        function locate(text) {
            wanted = text;
            attempts = 0;
            restart();
        }

        onTriggered: {
            // The search page keeps its query in currentSearch: not a request.
            if (root.currentPage === root.pageIndexById("search")
                    || SearchRegistry.currentSearch !== wanted) {
                stop();
                return;
            }
            attempts++;
            const target = root.findTextItem(pageLoader.item, wanted);
            if (target === "claimed") {
                stop();
                return;
            }
            if (target) {
                stop();
                root.flashItem(target);
                SearchRegistry.currentSearch = "";
            } else if (attempts >= 12) {
                // Left set, as before: a section that builds later still claims it.
                stop();
            }
        }
    }

    // The item showing `text`, or "claimed" when a section or slider bearing it
    // highlights itself.
    function findTextItem(rootItem, text) {
        if (!rootItem || !text)
            return null;
        const wanted = text.toLowerCase();
        let stack = [rootItem];
        while (stack.length > 0) {
            const item = stack.pop();
            if (!item || !item.visible || item.opacity <= 0.01)
                continue;
            // Sections and sliders watch currentSearch and flash themselves
            // (a lazy section can arrive after the first look).
            if (item.currentSearch !== undefined
                    && (String(item.title ?? "").toLowerCase() === wanted
                        || String(item.text ?? "").toLowerCase() === wanted))
                return "claimed";
            if (typeof item.text === "string" && item.width > 0 && item.height > 0
                    && item.text.toLowerCase() === wanted)
                return item;
            const kids = item.children;
            for (let i = kids.length - 1; i >= 0; i--)
                stack.push(kids[i]);
        }
        return null;
    }

    function flashItem(target) {
        // The page's own flickable: the first ancestor that scrolls, or the
        // outermost one while the page is still too short to scroll at all.
        let flick = null;
        let p = target.parent;
        while (p) {
            if (p.contentY !== undefined && p.contentItem !== undefined) {
                flick = p;
                if (p.contentHeight > p.height + 1)
                    break;
            }
            p = p.parent;
        }
        if (flick)
            landmarkKeeper.keep(flick, target);
        // A label stretched across its row is flashed where its words are.
        let x = 0;
        let width = target.width;
        if (target.paintedWidth !== undefined && target.paintedWidth < target.width) {
            width = target.paintedWidth;
            if (target.horizontalAlignment === Text.AlignHCenter)
                x = (target.width - width) / 2;
            else if (target.horizontalAlignment === Text.AlignRight)
                x = target.width - width;
        }
        landmarkFlashComponent.createObject(target, {
            x: x - 6,
            y: -6,
            width: width + 12,
            height: target.height + 12
        });
    }

    function scrollToItem(flick, target) {
        const y = flick.contentItem.mapFromItem(target, 0, 0).y - 100;
        flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
        return flick.contentY;
    }

    // Pages keep filling in after a deep link lands (a Wi-Fi scan adds rows
    // seconds later), which pushes the item out of view again. Hold it in place
    // until the page settles, or until the user scrolls away themselves.
    Timer {
        id: landmarkKeeper
        property Item flick: null
        property Item target: null
        property real placedY: 0
        property int ticks: 0
        interval: 100
        repeat: true

        function keep(flickable, item) {
            flick = flickable;
            target = item;
            ticks = 0;
            placedY = root.scrollToItem(flickable, item);
            restart();
        }

        onTriggered: {
            if (!flick || !target || !target.visible || ++ticks > 100
                    || Math.abs(flick.contentY - placedY) > 0.5) {
                stop();
                return;
            }
            placedY = root.scrollToItem(flick, target);
        }
    }

    Component {
        id: landmarkFlashComponent

        Rectangle {
            id: flash
            radius: Appearance.rounding.small
            color: Appearance.colors.colPrimary
            opacity: 0
            z: 1000

            SequentialAnimation {
                running: true
                SequentialAnimation {
                    loops: 3
                    NumberAnimation { target: flash; property: "opacity"; to: 0.3; duration: 150 }
                    NumberAnimation { target: flash; property: "opacity"; to: 0; duration: 150 }
                }
                ScriptAction { script: flash.destroy() }
            }
        }
    }

    function openDestination(index, subPage, section) {
        if (index < 0 || index >= root.pages.length)
            return;
        root.currentPage = index;
        root.pendingSubPage = subPage || "";
        root.pendingSectionHighlight = section || "";
        if (pageLoader.current && pageLoader.status === Loader.Ready) {
            pageLoader.applyDestination();
        } else if (pageLoader.failed) {
            pageLoader.component = null;
            root.ensurePageReady();
        }
    }

    function consumePendingSettingsPage() {
        const pending = GlobalStates.consumePendingSettingsPage();
        const subPage = GlobalStates.settingsPendingSubPage;
        const section = GlobalStates.settingsPendingSection;
        GlobalStates.settingsPendingSubPage = "";
        GlobalStates.settingsPendingSection = "";
        if (!pending && !subPage && !section)
            return;

        if (pending === "clipboard")
            return root.openDestination(root.pageIndexById("launcher"), "ClipboardConfig.qml", section);
        if (pending === "iiTools")
            return root.openDestination(root.pageIndexById("devicesPhone"), "devices/IiToolsConfig.qml", section);

        let index = pending ? root.pageIndexById(pending) : root.currentPage;
        if (index < 0)
            index = root.pages.findIndex(page => page.component.includes(pending));
        root.openDestination(index, subPage, section);
    }

    /// Ctrl+PageUp/PageDown: same visible order as cycling, but stops at the ends.
    function stepNavPage(delta) {
        if (root.guardLeave(() => root.stepNavPage(delta)))
            return;
        const visible = root.navPageIndices;
        if (visible.length === 0)
            return;
        const at = visible.indexOf(root.currentPage);
        if (at === -1) {
            root.currentPage = delta > 0 ? visible[0] : visible[visible.length - 1];
            return;
        }
        root.currentPage = visible[Math.max(0, Math.min(visible.length - 1, at + delta))];
    }

    function cycleNavPage(delta) {
        if (root.guardLeave(() => root.cycleNavPage(delta)))
            return;
        const visible = root.navPageIndices;
        if (visible.length === 0)
            return;
        const at = visible.indexOf(root.currentPage);
        if (at === -1) {
            root.currentPage = delta > 0 ? visible[0] : visible[visible.length - 1];
            return;
        }
        root.currentPage = visible[(at + delta + visible.length) % visible.length];
    }

    // ── Grouped page list for Sidebar ────────────────────────────────────
    // A group whose every page is unavailable to this family would render as a header
    // over nothing, so it drops out too.
    property var pageGroups: SettingsPageRegistry.groups.map(g => ({
                id: g.id,
                name: g.name,
                pages: g.pageIds
                    .map(id => SettingsPageRegistry.pageIndexById(id))
                    .filter(i => i !== -1 && !root.pages[i].hidden)
                    .map(i => ({
                        name: root.pages[i].name,
                        icon: root.pages[i].icon,
                        pageIndex: i
                    }))
            })).filter(g => g.pages.length > 0)

    // Whether pages should be built: hidden-while-open (a screenshot) must
    // not stop the page that is coming in.
    readonly property bool pageWanted: GlobalStates.settingsOpen && !GlobalStates.settingsSuspendedForScreenshot

    Connections {
        target: GlobalStates
        function onSettingsOpenChanged() {
            root.hostWindow.visible = GlobalStates.settingsOpen;
            if (GlobalStates.settingsOpen) {
                if (GlobalStates.settingsSuspendedForScreenshot) {
                    GlobalStates.settingsSuspendedForScreenshot = false;
                    return;
                }
                root.navigationHistoryActive = false;
                SearchRegistry.setSettingsActive(true);
                settingsSearchBar.forceFocus();
                root.consumePendingSettingsPage();
                // Compile while Config and the first layout are still settling.
                // Only ensurePageReady may instantiate a page.
                if (!pageLoader.component)
                    pageLoader.prepare(root.currentPage);
                Qt.callLater(() => {
                    if (!root || root._destroying || !GlobalStates.settingsOpen)
                        return;
                    root.beginNavigationSession();
                });
                Qt.callLater(() => {
                    if (!root || root._destroying || !root.pageWanted)
                        return;
                    root.ensurePageReady();
                });
            } else {
                root.pendingSearchText = "";
                SearchRegistry.setSettingsActive(false);
                if (!GlobalStates.settingsSuspendedForScreenshot)
                    root.endNavigationSession();
            }
        }
    }

    Connections {
        target: GlobalStates
        function onSettingsNavigationRequestChanged() {
            if (!GlobalStates.settingsOpen || !root.hostWindow.visible)
                return;
            root.consumePendingSettingsPage();
            settingsSearchBar.forceFocus();
        }
    }

    Connections {
        target: SearchRegistry
        function onIndexReady() {
            if (!root.hostWindow.visible)
                return;
            if (root.pendingSearchText === "") {
                root.ensurePageReady();
                return;
            }
            const query = root.pendingSearchText;
            const accepted = root.pendingSearchAccepted;
            root.pendingSearchText = "";
            root.pendingSearchAccepted = false;
            root.acceptSearch(query, accepted);
        }
    }

    Connections {
        target: root.hostWindow
        function onVisibleChanged() {
            if (!root.hostWindow.visible) {
                root.pendingSearchText = "";
                SearchRegistry.setSettingsActive(false);
                if (!GlobalStates.settingsSuspendedForScreenshot)
                    root.endNavigationSession();
                if (GlobalStates.settingsOpen && !GlobalStates.settingsSuspendedForScreenshot)
                    GlobalStates.settingsOpen = false;
            } else if (GlobalStates.settingsOpen) {
                SearchRegistry.setSettingsActive(true);
                if (!GlobalStates.settingsSuspendedForScreenshot)
                    Qt.callLater(() => {
                        if (!root || root._destroying || !root.pageWanted)
                            return;
                        root.ensurePageReady();
                    });
            }
        }
    }

    Component.onCompleted: {
        if (GlobalStates.settingsOpen) {
            // The session can receive its initial destination before this
            // component connects to GlobalStates.
            root.consumePendingSettingsPage();
            Qt.callLater(() => {
                if (!root || root._destroying || !GlobalStates.settingsOpen)
                    return;
                SearchRegistry.setSettingsActive(true);
                root.beginNavigationSession();
            });
        }
        MaterialThemeLoader.loadInitialTheme();
        // Re-apply ignore alpha rule: Settings is lazy-loaded, so the rule fired
        // in Appearance.onIgnoreAlphaChanged before this window existed. Re-send
        // now that the xdg-toplevel is mapped and Hyprland can match it.
        var a = Appearance.ignoreAlpha;
        Quickshell.execDetached(["hyprctl", "eval",
            "hl.window_rule({ match = { title = '^(illogical-impulse Settings)$' }, no_blur = false, ignorealpha = " + a + " })"]);
    }

    Component.onDestruction: {
        root._destroying = true;
        if (!GlobalStates.settingsOpen)
            SearchRegistry.setSettingsActive(false);
    }

    // `accepted`: Enter, not typing. Only Enter shakes the bar on a miss and
    // flashes the result that names the query.
    function acceptSearch(text, accepted = true) {
        const result = SearchRegistry.getDynamicSearchResults(text);

        if (result == null || result.length === 0) {
            if (accepted)
                settingsSearchBar.shakeNoResults();
            root.resultsCount = 0;
            root.lastSearchIndex = -1;
            if (text.trim() === "") {
                root.activeSearchQuery = "";
                if (root.currentPage === root.pageIndexById("search"))
                    root.currentPage = root.previousPage;
                return;
            }
            // Typing on through a miss keeps the results page, saying so,
            // rather than jumping back and forth between pages.
            if (root.currentPage !== root.pageIndexById("search"))
                root.previousPage = root.currentPage;
            root.activeSearchQuery = text;
            SearchRegistry.query = text;
            root.currentPage = root.pageIndexById("search");
            return;
        }

        let totalWidgets = 0;
        for (let s of result) {
            totalWidgets += s.items.length + (s.landmarks?.length ?? 0) + (s.components?.length ?? 0) + (s.page ? 1 : 0);
            for (let sub of s.subsections) {
                totalWidgets += sub.items.length;
            }
        }

        root.resultsCount = totalWidgets;
        root.lastSearchIndex = 0;

        if (root.currentPage !== root.pageIndexById("search")) {
            root.previousPage = root.currentPage;
        }
        root.activeSearchQuery = text;
        SearchRegistry.query = text;
        if (accepted)
            SearchRegistry.currentSearch = text;
        root.currentPage = root.pageIndexById("search");
    }

    // Config reads asynchronously. A late first read must wake the loader
    // even when the user never touches the sidebar.
    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready)
                Qt.callLater(root.ensurePageReady);
        }
    }

    function ensurePageReady() {
        if (root._destroying || !root.pageWanted || !Config.ready || pageLoader.component !== null)
            return;
        if (root.currentPage === root.pageIndexById("search") && !SearchRegistry.indexed) {
            SearchRegistry.ensureIndexing();
            return;
        }
        const page = root.pages[root.currentPage];
        if (page?.component) {
            pageLoader.assignedPage = root.currentPage;
            pageLoader.prepare(root.currentPage);
            pageLoader.component = pageLoader.prepared;
            pageLoader.prepared = null;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colLayer0
        radius: Appearance.windowRounding
    }

    ColumnLayout {
        spacing: contentPadding
        anchors {
            fill: parent
            margins: contentPadding
        }

        Keys.onPressed: event => {
            // Cycling only covers nav pages — hidden pages (profile, search
            // results) are reachable through their own entry points.
            if (event.modifiers === Qt.ControlModifier) {
                if (event.key === Qt.Key_PageDown) {
                    root.stepNavPage(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_PageUp) {
                    root.stepNavPage(-1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab) {
                    root.cycleNavPage(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Backtab) {
                    root.cycleNavPage(-1);
                    event.accepted = true;
                }
            }
        }

        // ── Top Header Row (User Header + Search Bar) ─────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 56
            spacing: contentPadding

            UserHeader {
                id: userHeader
                Layout.preferredWidth: 230
                Layout.fillHeight: true
                isActive: root.currentPage === root.pageIndexById("profile")
                onClicked: root.currentPage = root.pageIndexById("profile")
            }

            SearchBar {
                id: settingsSearchBar
                Layout.fillWidth: true
                Layout.fillHeight: true

                lastSearchIndex: root.lastSearchIndex
                resultsCount: root.resultsCount

                onTextChanged: text => {
                    root.typedSearch = text;
                    // Index while the query is being typed: the index is
                    // dropped whenever Settings closes, and rebuilding it on
                    // Enter added its whole cost to the first search.
                    if (text !== "") {
                        SearchRegistry.ensureIndexing();
                        liveSearchTimer.restart();
                    }
                    if (text === "") {
                        liveSearchTimer.stop();
                        root.pendingSearchText = "";
                        root.pendingSearchAccepted = false;
                        if (root.currentPage === root.pageIndexById("search")) {
                            root.currentPage = root.previousPage;
                        }
                        root.activeSearchQuery = "";
                        root.resultsCount = 0;
                        root.lastSearchIndex = -1;
                        SearchRegistry.clearIndex();
                    }
                }

                onAccepted: text => {
                    liveSearchTimer.stop();
                    if (text.trim() === "") {
                        root.acceptSearch(text);
                        return;
                    }
                    if (!SearchRegistry.indexed) {
                        root.pendingSearchText = text;
                        root.pendingSearchAccepted = true;
                        SearchRegistry.ensureIndexing();
                        return;
                    }
                    root.acceptSearch(text);
                }

                onCloseRequested: GlobalStates.settingsOpen = false
            }
        }

        ConfigHealthBanner {}

        RowLayout { // Window content with sidebar and content pane
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: contentPadding

            // ── Sidebar v2 ────────────────────────────────────────────────
            Sidebar {
                id: sidebarV2
                z: 1
                Layout.fillHeight: true
                implicitWidth: 230

                currentPage: root.currentPage
                groups: root.pageGroups

                onPagePressed: idx => {
                    if (idx !== root.currentPage)
                        pageLoader.prepare(idx);
                }
                onPageSelected: idx => {
                    if (root.guardLeave(() => root.currentPage = idx))
                        return;
                    root.currentPage = idx;
                }
            }
            // The page's viewport, clipped to the window's own corner rather
            // than to a square. `clip: true` on its own ignores the radius, so
            // a page scrolled to its end had its last row cut straight across
            // the curve. Over the opaque window background the corners are
            // painted over instead of masked: a mask renders the whole page
            // into an offscreen texture and redraws it on every change.
            Item { // Content container
                id: contentViewport
                readonly property bool opaqueBackground: Appearance.colors.colLayer0.a >= 1
                // Let a page paint into the side gutters without moving its
                // controls or losing the vertical clip during navigation.
                readonly property real bleed: Math.min(root.contentPadding, pageLoader.item?.horizontalBleed ?? 0)

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: -bleed
                Layout.rightMargin: -bleed
                clip: true
                layer.enabled: !opaqueBackground
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: contentViewport.width
                        height: contentViewport.height
                        radius: Appearance.windowRounding
                    }
                }

                Loader {
                    id: pageLoader
                    x: contentViewport.bleed
                    width: parent.width - 2 * x
                    height: parent.height
                    // Compile during the press, without instantiating services
                    // or controls. Only one pending component is retained.
                    property Component prepared: null
                    property int preparedIndex: -1
                    property Component component: null
                    property int assignedPage: -1
                    readonly property bool current: assignedPage === root.currentPage
                    readonly property bool failed: component?.status === Component.Error || status === Loader.Error
                    readonly property bool compiling: component?.status === Component.Loading

                    function prepare(index) {
                        if (prepared && preparedIndex === index)
                            return;
                        preparedIndex = index;
                        prepared = Qt.createComponent(Qt.resolvedUrl(root.pages[index].component), Component.Asynchronous);
                    }

                    // Qt gives asynchronous object creation only a small
                    // fraction of each animated frame. Build the visible page
                    // together once compiled; LazyBlock handles lower sections.
                    sourceComponent: component?.status === Component.Ready ? component : null
                    asynchronous: false
                    visible: current && status === Loader.Ready

                    // Animate only the incoming page, once its controls exist.
                    // Keep the first paint immediate and release the old page as usual.
                    property bool presented: false
                    property real entrance: 1
                    opacity: entrance
                    transform: Translate { y: 10 * (1 - pageLoader.entrance) }
                    NumberAnimation {
                        id: pageEnter
                        target: pageLoader
                        property: "entrance"
                        from: 0
                        to: 1
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }

                    function releaseStalePage() {
                        if (assignedPage === root.currentPage)
                            return;
                        component = null;
                        Qt.callLater(root.ensurePageReady);
                    }

                    Component.onCompleted: Qt.callLater(root.ensurePageReady)

                    function applyDestination() {
                        if (root.pendingSectionHighlight !== "") {
                            pendingHighlightTimer.restart();
                        }
                        if (root.pendingSubPage !== undefined && root.pendingSubPage !== "") {
                            const targetSub = root.pendingSubPage;
                            root.pendingSubPage = "";
                            root.restoreSubPagePath(targetSub);
                        }
                    }

                    onLoaded: {
                        if (!current)
                            return;
                        pageEnter.stop();
                        entrance = 1;
                        if (presented && !Appearance.reducedMotion)
                            pageEnter.start();
                        presented = true;
                        applyDestination();
                        if (root.restoringNavigation && root.pendingNavigationRestore
                                && root.pendingNavigationRestore.page === root.currentPage) {
                            const targetSubPage = root.pendingNavigationRestore.subPage;
                            if (!root.restoreSubPagePath(targetSubPage) || targetSubPage === root.currentSubPageUrl())
                                root.finishNavigationRestore();
                        }
                    }

                    onFailedChanged: {
                        if (failed && current) {
                            console.error("[Settings] cannot load page", root.pages[assignedPage].component, component?.errorString());
                            root.finishNavigationRestore();
                        }
                    }

                    Timer {
                        id: pendingHighlightTimer
                        interval: 150
                        repeat: false
                        onTriggered: {
                            if (root.pendingSectionHighlight !== "") {
                                SearchRegistry.currentSearch = root.pendingSectionHighlight;
                                root.pendingSectionHighlight = "";
                            }
                        }
                    }

                    Timer {
                        id: skeletonDelayTimer
                        interval: 160
                        running: pageLoader.compiling
                        onTriggered: pageSkeleton.revealed = true
                    }

                    Connections {
                        target: root
                        function onCurrentPageChanged() {
                            root.handleObservedPageChanged();
                            root.pendingSubPage = "";
                            root.pendingSectionHighlight = "";
                            pendingHighlightTimer.stop();
                            scrollTimer.stop();
                            landmarkLocator.stop();
                            pageSkeleton.revealed = false;
                            pageLoader.releaseStalePage();
                            if (root.pendingNavigationRestore && root.pendingNavigationRestore.page !== root.currentPage)
                                root.finishNavigationRestore();
                            if (root.currentPage !== root.pageIndexById("search")) {
                                liveSearchTimer.stop();
                                root.pendingSearchText = "";
                                root.pendingSearchAccepted = false;
                                root.activeSearchQuery = "";
                                root.resultsCount = 0;
                                root.lastSearchIndex = -1;
                                if (SearchRegistry.indexing || SearchRegistry.indexed)
                                    SearchRegistry.clearIndex();
                            }
                        }
                        function onScrollPosChanged() {
                            if (root.scrollPos == -1)
                                return;
                            scrollTimer.start();
                        }
                    }

                    Timer {
                        id: scrollTimer
                        interval: 250
                        onTriggered: {
                            if (pageLoader.item)
                                pageLoader.item.contentY = root.scrollPos;
                            root.scrollPos = -1;
                        }
                    }


                    onCompilingChanged: if (!compiling) pageSkeleton.revealed = false
                } // closes Loader

                RippleButtonWithIcon {
                    anchors.centerIn: parent
                    visible: pageLoader.current && pageLoader.failed
                    materialIcon: "refresh"
                    mainText: Translation.tr("Retry")
                    onClicked: {
                        pageLoader.component = null;
                        root.ensurePageReady();
                    }
                }

                SettingsPageSkeleton {
                    id: pageSkeleton
                    anchors.fill: parent
                    z: 1
                }

                CornerCutouts {
                    anchors.fill: parent
                    z: 2
                    visible: contentViewport.opaqueBackground
                    radius: Appearance.windowRounding
                    color: Appearance.colors.colLayer0
                }
            } // closes Item (Content container)
        } // closes RowLayout (Window content)

    } // closes ColumnLayout

    // PointerHandlers do not own a cursor surface, so every control underneath
    // keeps its PointingHandCursor. React on press instead of waiting for a tap
    // gesture that another control can cancel while taking the grab.
    TapHandler {
        acceptedButtons: Qt.BackButton | Qt.ExtraButton1
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onPressedChanged: if (pressed) root.navigateBack()
    }

    TapHandler {
        acceptedButtons: Qt.ForwardButton | Qt.ExtraButton2
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onPressedChanged: if (pressed) root.navigateForward()
    }

    // Keep observation reactive to the actual page host. This also catches
    // nested hosts whose activeSubPage changes without replacing the page
    // Loader item.
    readonly property string liveSubPagePath: root.currentSubPageUrl()
    onLiveSubPagePathChanged: root.handleObservedSubPageChanged()

    Connections {
        target: root.activeNavigationHost
        ignoreUnknownSignals: true
        function onNavigationPathChanged() {
            root.handleObservedSubPageChanged();
        }
        function onNavigationChanged() {
            root.handleObservedSubPageChanged();
        }
    }

}
