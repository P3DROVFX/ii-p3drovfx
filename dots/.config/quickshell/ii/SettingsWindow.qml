pragma ComponentBehavior: Bound

//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions as CF
import qs.modules.common.widgets
import Qt5Compat.GraphicalEffects
import "modules/settings"

Item {
    id: root
    // The window from apps/settingsApp/settings.qml, mapped before this was built.
    required property FloatingWindow hostWindow
    property bool _destroying: false
    property string firstRunFilePath: CF.FileUtils.trimFileProtocol(`${Directories.state}/user/first_run.txt`)
    property string firstRunFileContent: "This file is just here to confirm you've been greeted :>"
    property real contentPadding: 8
    property bool showNextTime: false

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

    readonly property bool settingsPerformanceMode: Config.options?.appearance?.settingsPerformanceMode ?? false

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

        if (!pageLoader.item || pageLoader.item.activeSubPage === undefined)
            return [];
        const url = pageLoader.item.activeSubPage.toString();
        return url === "" ? [] : [url];
    }

    function currentSubPageUrl() {
        const path = root.currentSubPagePath();
        return path.length > 0 ? JSON.stringify(path) : "";
    }

    readonly property var activeNavigationHost: root.findSubPageHost(pageLoader.item)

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
                name: Translation.tr(p.name),
                icon: p.icon,
                component: p.component,
                hidden: p.hidden === true
                    || !SettingsPageRegistry.availableForFamily(p, PanelFamily.current)
            }))

    // Hidden pages sit at the end of the list; nav pages come first. A family-restricted
    // page can sit anywhere, so cycling walks the visible indices rather than counting them.
    readonly property int navPageCount: pages.filter(p => !p.hidden).length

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

    /**
     * Shows the section a deep link asked for, once its page is up.
     *
     * The highlight used to be started only from the page loader's `onLoaded`,
     * which is fine for a link followed from inside the window — that always
     * changes page. A link from outside often does not: the window may already
     * be showing that page, and then nothing loads and nothing ever fires. So
     * a page that is already up is handled here, and one that is still loading
     * is left to `onLoaded`.
     */
    function applyPendingSectionHighlight() {
        if (root.pendingSectionHighlight === "")
            return;
        if (pageLoader.status === Loader.Ready)
            pendingHighlightTimer.restart();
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
        let p = target.parent;
        while (p) {
            if (p.contentY !== undefined && p.contentItem !== undefined
                    && p.contentHeight > p.height + 1) {
                const y = p.contentItem.mapFromItem(target, 0, 0).y - 100;
                p.contentY = Math.max(0, Math.min(y, p.contentHeight - p.height));
                break;
            }
            p = p.parent;
        }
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

    function consumePendingSettingsPage() {
        const pending = GlobalStates.consumePendingSettingsPage();
        root.pendingSubPage = GlobalStates.settingsPendingSubPage || "";
        GlobalStates.settingsPendingSubPage = "";
        if ((GlobalStates.settingsPendingSection || "") !== "") {
            root.pendingSectionHighlight = GlobalStates.settingsPendingSection;
            GlobalStates.settingsPendingSection = "";
            // After the page switch below has been processed: if it changed
            // page, the loader takes it; if it did not, this does.
            Qt.callLater(() => {
                if (!root || root._destroying)
                    return;
                root.applyPendingSectionHighlight();
            });
        }
        if (!pending || pending === "")
            return;

        if (pending === "clipboard") {
            const launcherIndex = root.pageIndexById("launcher");
            if (launcherIndex >= 0) {
                root.currentPage = launcherIndex;
                const targetSubPage = "ClipboardConfig.qml";
                if (pageLoader.status === Loader.Ready) {
                    Qt.callLater(() => {
                        if (!root || root._destroying)
                            return;
                        root.restoreSubPagePath(targetSubPage);
                    });
                } else {
                    root.pendingSubPage = targetSubPage;
                }
                return;
            }
        }
        if (pending === "iiTools") {
            const devicesIndex = root.pageIndexById("devicesPhone");
            if (devicesIndex >= 0) {
                root.currentPage = devicesIndex;
                const targetSubPage = "devices/IiToolsConfig.qml";
                if (pageLoader.status === Loader.Ready) {
                    Qt.callLater(() => {
                        if (!root || root._destroying)
                            return;
                        root.restoreSubPagePath(targetSubPage);
                    });
                } else {
                    root.pendingSubPage = targetSubPage;
                }
                return;
            }
        }

        const directIndex = root.pageIndexById(pending);
        if (directIndex >= 0) {
            const samePage = root.currentPage === directIndex;
            root.currentPage = directIndex;
            if (samePage && root.pendingSubPage !== ""
                    && pageLoader.status === Loader.Ready) {
                const targetSubPage = root.pendingSubPage;
                root.pendingSubPage = "";
                Qt.callLater(() => {
                    if (!root || root._destroying)
                        return;
                    root.restoreSubPagePath(targetSubPage);
                });
            }
            return;
        }

        // Keep compatibility with older callers that passed a component name.
        for (let i = 0; i < root.pages.length; i++) {
            if (root.pages[i].component.indexOf(pending) !== -1) {
                root.currentPage = i;
                break;
            }
        }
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
                name: Translation.tr(g.name),
                pages: g.pageIds
                    .map(id => SettingsPageRegistry.pageIndexById(id))
                    .filter(i => i !== -1 && !root.pages[i].hidden)
                    .map(i => ({
                        name: Translation.tr(SettingsPageRegistry.pages[i].name),
                        icon: SettingsPageRegistry.pages[i].icon,
                        pageIndex: i
                    }))
            })).filter(g => g.pages.length > 0)

    // Whether pages should be built: hidden-while-open (a screenshot) must
    // not stop the page that is coming in.
    readonly property bool pageWanted: GlobalStates.settingsOpen && !GlobalStates.settingsSuspendedForScreenshot

    // The window is already on screen, empty, when this is built
    // (apps/settingsApp/settings.qml). Sidebar and first page appear together
    // and at once: a rebuilt group list lands group by group, and fading the
    // page in after Hyprland's own open animation only made it arrive later.
    // A page that waits on something else (the search index) does not hold
    // the sidebar back for long.
    property bool contentRevealed: false
    readonly property bool firstContentBuilt: sidebarV2.built
        && (pageLoader.status === Loader.Ready || pageLoader.status === Loader.Error)
    onFirstContentBuiltChanged: if (root.firstContentBuilt) root.revealContent()
    opacity: root.contentRevealed ? 1 : 0

    Timer {
        running: sidebarV2.built && !root.contentRevealed
        interval: 300
        onTriggered: root.revealContent()
    }

    function revealContent() {
        if (root.contentRevealed)
            return;
        root.contentRevealed = true;
        root.hostWindow.contentShown = true;
        root.writeWindowStyle(root.hostWindow.placeholder.snapshot);
        if (root.currentPage === 0 && !root.hostWindow.deepLinked)
            snapshotTimer.start();
    }

    function writeWindowStyle(snapshot) {
        const style = JSON.stringify({
            color: String(Appearance.colors.colLayer0),
            border: String(Appearance.colors.colLayer0Border),
            radius: Appearance.windowRounding,
            snapshot: snapshot
        });
        if (style !== root.hostWindow.placeholderStyle)
            placeholderStyleFile.setText(style);
    }

    // What settings.qml shows of the first page while the next window builds.
    // Taken once per open, after the page's images are in, and only of what a
    // plain open shows: the first page at the top, no sub-page.
    Timer {
        id: snapshotTimer
        interval: 1500
        onTriggered: {
            const page = pageLoader.item;
            if (root.currentPage !== 0 || !root.hostWindow.visible || !page || !sidebarV2.atTop
                    || (page.contentY ?? 0) !== 0 || String(page.activeSubPage ?? "") !== "")
                return;
            const snapshot = {
                width: root.hostWindow.width,
                height: root.hostWindow.height,
                colors: root.hostWindow.colorsDigest
            };
            root.grabToImage(result => {
                if (result.saveToFile(root.hostWindow.snapshotPath))
                    root.writeWindowStyle(snapshot);
            });
        }
    }

    // What settings.qml paints in the empty window next time, so the window
    // is the right colour before the theme is loaded.
    FileView {
        id: placeholderStyleFile
        path: root.hostWindow.placeholderStylePath
        blockLoading: false
        printErrors: false
    }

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
            // The deep link that opened this window fired before the window
            // existed: the loader below shell.qml only starts building it when
            // `settingsOpen` turns true, so both Connections above missed the
            // signal that carried the destination. A warm window has them and
            // navigates; a cold one used to land on whatever page was last
            // shown and drop the request on the floor.
            root.consumePendingSettingsPage();
            Qt.callLater(() => {
                if (!root || root._destroying || !GlobalStates.settingsOpen)
                    return;
                SearchRegistry.setSettingsActive(true);
                root.beginNavigationSession();
            });
        }
        MaterialThemeLoader.reapplyTheme();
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

    function ensurePageReady() {
        if (!root.pageWanted || !Config.ready)
            return;
        if (root.currentPage === root.pageIndexById("search") && !SearchRegistry.indexed) {
            SearchRegistry.ensureIndexing();
            return;
        }
        if (pageLoader.status === Loader.Loading || pageLoader.status === Loader.Ready)
            return;
        pageLoader.beginGatedLoad(root.pages[root.currentPage].component);
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colLayer0
        radius: Appearance.windowRounding
        border.width: 1
        border.color: Appearance.colors.colLayer0Border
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

                Layout.fillWidth: true
                Layout.fillHeight: true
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
                    width: parent.width
                    height: parent.height
                    opacity: 1.0
                    transformOrigin: Item.Left

                    active: Config.ready && pageLoadArmed
                    // Built whole inside one frame when the window is on screen:
                    // incubating asynchronously there gets a few ms per frame while
                    // anything animates, which made a page take 3-4x longer to show.
                    // Hidden (a screenshot in progress) stays async.
                    asynchronous: !root.hostWindow.visible
                    // An incubating page is parented as soon as it exists and
                    // would be drawn piece by piece. Show it once it is whole.
                    visible: status === Loader.Ready

                    property bool pageLoadArmed: false
                    property bool _skeletonGateActive: false

                    Component.onCompleted: {
                        Qt.callLater(() => {
                            if (!root || root._destroying || !root.pageWanted)
                                return;
                            root.ensurePageReady();
                        });
                    }

                    property bool _waitingForLoad: false

                    function beginGatedLoad(nextSource) {
                        if (!root.pageWanted || !nextSource || nextSource === "")
                            return;

                        pageActivationTimer.stop();
                        pendingHighlightTimer.stop();
                        scrollTimer.stop();
                        switchAnimIncoming.stop();
                        pageLoadArmed = false;
                        source = "";
                        _skeletonGateActive = true;
                        _waitingForLoad = true;
                        // The skeleton is a fallback for pages slow enough that
                        // an empty pane would look broken. Revealing it on every
                        // switch made the fast pages - which is most of them -
                        // flash three grey cards for a couple of frames.
                        pageSkeleton.revealed = false;
                        skeletonDelayTimer.restart();
                        source = nextSource;
                        // The first page has no outgoing page to wait for.
                        if (root.contentRevealed)
                            pageActivationTimer.restart();
                        else
                            pageLoadArmed = true;
                    }

                    function resetPageSkeleton() {
                        skeletonDelayTimer.stop();
                        pageSkeleton.revealed = false;
                    }

                    function handlePageLoadStarted() {
                        if (_skeletonGateActive)
                            return;
                        pageSkeleton.revealed = false;
                        skeletonDelayTimer.restart();
                    }

                    function handlePageLoadFailed() {
                        _skeletonGateActive = false;
                        pageLoadArmed = false;
                        resetPageSkeleton();
                        _waitingForLoad = false;
                    }

                    onLoaded: {
                        _skeletonGateActive = false;
                        skeletonDelayTimer.stop();
                        pageSkeleton.revealed = false;
                        if (root.pendingSectionHighlight !== "") {
                            pendingHighlightTimer.restart();
                        }
                        if (root.pendingSubPage !== undefined && root.pendingSubPage !== "") {
                            const targetSub = root.pendingSubPage;
                            root.pendingSubPage = "";
                            root.restoreSubPagePath(targetSub);
                        }
                        if (_waitingForLoad) {
                            _waitingForLoad = false;
                            if (root.settingsPerformanceMode || !root.contentRevealed) {
                                pageLoader.opacity = 1;
                                pageLoader.scale = 1;
                            } else {
                                switchAnimIncoming.start();
                            }
                        }
                        if (root.restoringNavigation && root.pendingNavigationRestore
                                && root.pendingNavigationRestore.page === root.currentPage) {
                            const targetSubPage = root.pendingNavigationRestore.subPage;
                            if (!root.restoreSubPagePath(targetSubPage))
                                root.finishNavigationRestore();
                        }
                    }

                    onStatusChanged: {
                        if (status === Loader.Loading) {
                            handlePageLoadStarted();
                        } else if (status === Loader.Error) {
                            handlePageLoadFailed();
                        }
                    }

                    onSourceChanged: {
                        if (source !== "")
                            handlePageLoadStarted();
                    }

                    Timer {
                        id: pageActivationTimer
                        // Only needs to give the outgoing page its own frame to
                        // be torn down in; it used to sit for a third of the
                        // whole page-switch budget doing nothing.
                        interval: 16
                        repeat: false
                        onTriggered: {
                            // No gc() here: a forced full collection stalled
                            // every page switch by ~30 ms on a slow CPU. The
                            // engine collects on its own, and closing Settings
                            // still collects (shell.qml).
                            if (root.pageWanted && Config.ready)
                                pageLoader.pageLoadArmed = true;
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
                        // Covers pageActivationTimer plus the build time of a
                        // typical page, so only the genuinely heavy ones ever
                        // reach the skeleton.
                        interval: 200
                        repeat: false
                        onTriggered: {
                            if (pageLoader.status === Loader.Loading || pageLoader._waitingForLoad)
                                pageSkeleton.revealed = true;
                        }
                    }

                    Connections {
                        target: root
                        function onCurrentPageChanged() {
                            root.handleObservedPageChanged();
                            const leavingSearch = pageLoader.source.toString().endsWith("/SearchPage.qml");
                            pageLoader.pageLoadArmed = false;
                            pageLoader.source = "";
                            pageActivationTimer.stop();
                            pendingHighlightTimer.stop();
                            scrollTimer.stop();
                            switchAnimIncoming.stop();
                            pageLoader._waitingForLoad = false;
                            pageLoader.resetPageSkeleton();
                            if (leavingSearch) {
                                root.activeSearchQuery = "";
                                root.resultsCount = 0;
                                root.lastSearchIndex = -1;
                                SearchRegistry.clearIndex();
                            }
                            root.ensurePageReady();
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


                    // Animating opacity/scale over a whole page makes the
                    // renderer rebuild every merged batch each frame; a layer
                    // turns it into one textured quad for the fade.
                    layer.enabled: switchAnimIncoming.running
                    layer.smooth: true

                    SequentialAnimation {
                        id: switchAnimIncoming

                        ParallelAnimation {
                            NumberAnimation {
                                target: pageLoader
                                property: "opacity"
                                from: 0
                                to: 1
                                duration: 180
                                easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: pageLoader
                                property: "scale"
                                from: 0.97
                                to: 1
                                duration: 180
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                } // closes Loader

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
