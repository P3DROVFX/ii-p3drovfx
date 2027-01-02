import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.background.widgets
import qs.modules.ii.background.shortcuts
import "../../common/functions/lock_faces.js" as LockFaces

/**
 * Edit Mode's panel: the surface that slides in from the right of the card.
 *
 * Six catalogues - the desktop's widgets, the bar, the dock, the lock
 * screen's own switches, the wallpaper (each screen's picture, the colour
 * source, the framing) and the style (presets, theme, palette) - and each
 * of them is a ROOT with sub-pages rather
 * than a list of accordions. That is the change: sections that expanded in
 * place put eighty rows in one scroll and left no room for anything a section
 * might want to say about itself, which is why the bar's style variants and
 * the dock's own appearance had nowhere to live and stayed in Settings. A page
 * per destination gives each one the whole panel.
 *
 * The address is `GlobalStates.editDrawerSection` plus `editDrawerPage`, held
 * shell-wide because a right-click on the desktop or the bar asks for a
 * catalogue before the panel that shows it exists, and the toolbar's Bar
 * button asks for one page in particular.
 *
 * The panel reports gestures and writes only preferences: every LAYOUT write
 * is made by the surface that owns the geometry, so a drop can be turned into
 * a canvas point and a history entry recorded in one place.
 */
Item {
    id: root

    property string screenName: ""
    // Where the drag ghost lives: an ancestor that is not clipped by the
    // panel's reveal, so the ghost can follow the pointer out over the card.
    property Item ghostParent: null

    signal addRequested(string widgetId, real dropX, real dropY)
    // A catalogue row's click: one more of this widget. Not a toggle - a
    // widget can be placed more than once, so a row has no on/off state to
    // flip; removal belongs to the copy, through its own menu or by dragging
    // it back into the panel.
    signal addInstanceRequested(string widgetId)
    signal barRemoveRequested(string componentId)
    // A component sent to a named list from its own page: unlike the add
    // above, it moves one that is already placed.
    signal barPlaceRequested(string componentId, string bucket)
    // A bar component carried out of the catalogue: where the pointer is, in
    // the chrome's coordinates, for the surface to hand to that screen's bar.
    signal barDragMoved(string componentId, real x, real y)
    signal barDropRequested(string componentId, real x, real y)
    signal barDragCancelled()
    signal dockToggleRequested(string appId)
    signal addAppRequested(string appId, real dropX, real dropY)
    signal toggleAppOnHomeScreenRequested(string appId)
    signal addAppPairRequested(string firstAppId, string secondAppId, string name)
    signal addFolderRequested(string folderName, var appsList)
    signal clearHomeScreenAppsRequested()
    signal lockLayoutResetRequested()
    // A whole surface back to the shell's defaults: "widgets" (every desktop
    // widget removed), "bar", "dock" or "lockIslands". The surface answers
    // with one history entry, so the reset is one Ctrl+Z.
    signal resetRequested(string what)

    readonly property string section: GlobalStates.editDrawerSection
    // The address, validated against the catalogue showing it: a page belongs
    // to the section that minted it, and one left over from another section is
    // simply that section's root. Checked here rather than cleared on every
    // section change, so "open the bar's appearance page" is one intent
    // instead of two assignments whose order decides the answer.
    readonly property string page: root.pageValidFor(root.section, GlobalStates.editDrawerPage)
        ? GlobalStates.editDrawerPage : ""
    property var dragMetadata: null

    function pageValidFor(section, page) {
        if (page === "")
            return true;
        if (section === "apps")
            return true;
        if (section === "widgets")
            // The apps page is a desktop page: on the lock tab it is not a
            // valid address even when left over from the desktop side.
            return page.startsWith("category:") || ((page === "desktopApps" || page === "desktopIcons") && !root.lockTab);
        if (section === "bar")
            return page === "appearance" || page.startsWith("component:");
        if (section === "dock")
            return page === "appearance" || page === "widgets" || page.startsWith("apps:");
        if (section === "style")
            return page === "colours";
        if (section === "wallpaper")
            return page.startsWith("wallpapers");
        return false;
    }

    // ── Navigation ───────────────────────────────────────────────────────────
    // Which way the next page arrives from: 1 going deeper, -1 coming back.
    // The same two-value scalar ChatControlBar's canvas uses, for the same
    // reason - one Loader swapping its content has no other way to say which
    // direction the step was.
    property int navDirection: 1
    readonly property bool atRoot: root.page === "" || root.searching

    // Milliseconds between one row of a page entering and the next. The panel
    // is 380px wide and a page is a short run of rows, so this is smaller than
    // the transcript's: enough to read as filling, not as a queue.
    readonly property int staggerStep: 22

    // 0 while a page is arriving, 1 once it has. The Behavior would animate
    // the way BACK to 0 as well, which would fade the outgoing page out before
    // fading the incoming one in - two half-second beats for one step - so the
    // reset is made with the Behavior held off and only the rise is animated.
    property real pageReveal: 1
    property bool pageRevealSnapping: false
    Behavior on pageReveal {
        enabled: !Appearance.reducedMotion && !root.pageRevealSnapping
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    onContentKeyChanged: {
        root.pageRevealSnapping = true;
        root.pageReveal = 0;
        root.pageRevealSnapping = false;
        root.pageReveal = 1;
    }

    function openPage(page) {
        root.navDirection = 1;
        GlobalStates.editDrawerPage = page;
    }

    function goBack() {
        root.navDirection = -1;
        GlobalStates.editDrawerPage = "";
    }

    // ── The query ────────────────────────────────────────────────────────────
    // The dock's catalogue alone runs to two hundred rows. A query FLATTENS the
    // catalogue it filters, pages and all: someone typing is after one row, not
    // after where it lives. The lock screen's switches are not worth a box.
    readonly property bool searchable: root.section !== "lock" && root.section !== "aod" && root.section !== "style" && root.section !== "wallpaper"
    property string query: ""
    readonly property string needle: root.query.trim().toLowerCase()
    readonly property bool searching: root.searchable && root.needle !== ""
    // Whether the chrome's surface has to hold the keyboard. It is None the
    // rest of the time, deliberately: the desktop's canvas answers Escape and
    // the arrows from another surface, and a chrome that takes focus swallows
    // them (see EditModeChromeSurface).
    //
    // Intent, NOT `searchField.activeFocus`: active focus needs an ACTIVE
    // window, a window is only active while the compositor gives its surface
    // the keyboard, and the surface only asks for the keyboard because of this
    // flag - reading activeFocus here is a deadlock that no click can break.
    // The field says when it wants the keyboard and says when it has lost it.
    property bool searchWanted: false
    property bool searchHeld: false
    // A second field that wants the keyboard the same way - the Style
    // catalogue's preset name. One at a time: asking for it lets the search
    // go, and the other way round.
    property bool fieldWanted: false
    property Item fieldItem: null
    readonly property bool searchFocused: root.searchWanted || root.fieldWanted

    function requestFieldFocus(item) {
        if (!item)
            return;
        root.searchWanted = false;
        root.searchHeld = false;
        searchField.focus = false;
        root.fieldItem = item;
        root.fieldWanted = true;
        item.forceActiveFocus();
    }

    function releaseFieldFocus() {
        root.fieldWanted = false;
        if (root.fieldItem)
            root.fieldItem.focus = false;
        root.fieldItem = null;
    }

    // Fuzzysort, the matcher the launcher already searches these same apps
    // with: "fx" finds Firefox, which a substring test never will, and the
    // results come back best-first. Targets are prepared where each catalogue
    // is built - preparing two hundred of them per keystroke is the shape that
    // made the launcher slow ([[launcher-perf-optimization]]).
    function prepared(title, id) {
        return Fuzzy.prepare(`${title ?? ""} ${id ?? ""} `);
    }
    function fuzzyPick(rows) {
        return Fuzzy.go(root.needle, rows, {
            "all": false,
            "key": "hay",
            "limit": 80,
            "threshold": 0.3
        }).map(result => result.obj);
    }

    function releaseSearchFocus() {
        root.searchWanted = false;
        root.searchHeld = false;
        searchField.focus = false;
        root.releaseFieldFocus();
    }

    function clearSearch() {
        searchField.text = "";
        root.releaseSearchFocus();
    }

    // Whether a point in the chrome's coordinates is on the field itself -
    // asked by the click-anywhere-else catcher, which must not fight the
    // field's own press or the clear button beside it.
    function pointInSearchField(x, y) {
        const from = root.ghostParent ?? root;
        const p = from.mapToItem(searchRow, x, y);
        if (p.x >= 0 && p.y >= 0 && p.x <= searchRow.width && p.y <= searchRow.height)
            return true;
        if (!root.fieldWanted || !root.fieldItem)
            return false;
        const q = from.mapToItem(root.fieldItem, x, y);
        return q.x >= 0 && q.y >= 0 && q.x <= root.fieldItem.width && q.y <= root.fieldItem.height;
    }

    onSectionChanged: root.clearSearch()

    // Ctrl+F, from the canvas. Only the screen being edited answers: every
    // screen draws a panel, and the keyboard is on one of them.
    function focusSearch() {
        if (!root.searchable || root.screenName !== GlobalStates.editModeMonitor)
            return;
        root.searchWanted = true;
        searchField.forceActiveFocus();
        searchField.selectAll();
    }

    Connections {
        target: GlobalStates
        // Leaving takes the query with it: a panel reopened on last week's
        // half-typed word is a panel that looks broken.
        function onEditDrawerOpenChanged() {
            if (!GlobalStates.editDrawerOpen)
                root.clearSearch();
        }
        function onEditModeChanged() {
            if (!GlobalStates.editMode)
                root.clearSearch();
        }
        function onEditSearchFocusRequested() {
            root.focusSearch();
        }
        function onEditSearchReleaseRequested() {
            root.releaseSearchFocus();
        }
    }

    // A desktop widget carried back over this panel: the release removes it.
    readonly property bool dropWouldRemove: root.screenName !== ""
        && GlobalStates.editDrawerDropScreen === root.screenName

    // ── Catalogues ───────────────────────────────────────────────────────────
    property bool _destroying: false
    Component.onDestruction: root._destroying = true
    readonly property var activeWidgets: Config.options.background.activeWidgets ?? []
    // Precomputed once per activeWidgets/lockTab change so catalogue cards and
    // category rows do O(1) map reads instead of invoking VME methods during
    // teardown or scanning all widgets per card.
    readonly property var widgetCountsById: {
        const counts = {};
        if (root._destroying)
            return counts;
        for (const entry of root.activeWidgets) {
            if (!entry || !entry.widgetId)
                continue;
            if (root.lockTab && (entry.lockBehavior || "hide") === "hide")
                continue;
            counts[entry.widgetId] = (counts[entry.widgetId] ?? 0) + 1;
        }
        return counts;
    }
    readonly property var usedBarIds: {
        if (root.section !== "bar")
            return [];
        const layouts = Config.options.bar.layouts;
        const ids = [];
        for (const bucket of ["left", "center", "right"])
            for (const entry of (layouts[bucket] ?? []))
                if (entry && entry.id) ids.push(entry.id);
        return ids;
    }
    readonly property bool barCentreBlocked: ShellModePolicy.barCenterActive
    // Every bar component, not only the ones going spare: one already on the
    // bar is named as such and its row still opens its page.
    //
    // Whether a component is PLACED is deliberately not in here. Folding it in
    // made the model a function of `bar.layouts`, so adding or removing one
    // component built a fresh array, reset the view, and replayed the whole
    // list's entrance - a cascade every time you placed a widget. The rows ask
    // `usedBarIds` for themselves instead, which re-evaluates one binding.
    readonly property var barCatalogue: {
        if (root.section !== "bar")
            return [];
        return (BarComponentRegistry.allComponents ?? []).map(component => ({
            "component": component,
            "hay": root.searching ? root.prepared(component.title, component.id) : ""
        }));
    }
    readonly property var barRows: root.searching ? root.fuzzyPick(root.barCatalogue) : root.barCatalogue

    // How many copies of a widget the desktop holds - and, on the Lockscreen
    // tab, how many of them the lock actually shows (any behaviour but hide).
    // A count rather than a boolean because a widget can be placed more than
    // once, which is also why the rows carry a number instead of a checkmark.
    function widgetCount(widgetId) {
        if (root._destroying || !widgetId)
            return 0;
        return root.widgetCountsById[widgetId] ?? 0;
    }

    // The catalogue's categories, named and ordered as Settings names and
    // orders them. A category the registry hands out that is not listed here -
    // an extension's own - gets one of its own at the end, so a widget can
    // never be added to the registry and then be missing from this list.
    readonly property var widgetCategoryOrder: [
        { "key": "Clock", "title": Translation.tr("Clocks"), "icon": "schedule" },
        { "key": "Media", "title": Translation.tr("Media players"), "icon": "play_circle" },
        { "key": "Weather", "title": Translation.tr("Weather"), "icon": "cloud" },
        { "key": "Date", "title": Translation.tr("Date & calendar"), "icon": "calendar_today" },
        { "key": "Photo", "title": Translation.tr("Photo"), "icon": "image" },
        { "key": "Devices", "title": Translation.tr("Devices & Bluetooth"), "icon": "earbuds", "merge": ["Bluetooth"] },
        { "key": "Utility", "title": Translation.tr("Utility"), "icon": "build" },
        { "key": "System", "title": Translation.tr("System"), "icon": "tune" },
        { "key": "Resources", "title": Translation.tr("Resources"), "icon": "monitor_heart" },
        { "key": "Wellbeing", "title": Translation.tr("Wellbeing"), "icon": "self_improvement" },
        { "key": "People", "title": Translation.tr("People & dates"), "icon": "cake" }
    ]

    readonly property var widgetGroups: {
        const groups = [];
        const byKey = {};
        for (const category of root.widgetCategoryOrder) {
            const group = { "key": category.key, "title": category.title, "icon": category.icon, "items": [] };
            groups.push(group);
            byKey[category.key] = group;
            for (const alias of (category.merge ?? []))
                byKey[alias] = group;
        }
        for (const widget of (WidgetsRegistry.allWidgets ?? [])) {
            const key = widget?.category ?? "";
            let group = byKey[key];
            if (!group) {
                group = {
                    "key": key === "" ? "other" : key,
                    "title": key === "" ? Translation.tr("Other") : key,
                    "icon": "widgets",
                    "items": []
                };
                byKey[key] = group;
                groups.push(group);
            }
            group.items.push(widget);
        }
        return groups.filter(group => group.items.length > 0);
    }

    function widgetGroupByKey(key) {
        return root.widgetGroups.find(group => group.key === key) ?? null;
    }

    function widgetCategoryTitle(widget) {
        return root.widgetGroups.find(group => group.items.indexOf(widget) !== -1)?.title ?? "";
    }

    // How many KINDS in this category are placed, not how many copies: the
    // header reads "3/20", which is about the catalogue, and a copy count
    // there could exceed the number of rows below it.
    readonly property var widgetGroupAddedByKey: {
        const out = {};
        if (root._destroying)
            return out;
        const counts = root.widgetCountsById;
        for (const group of root.widgetGroups) {
            let added = 0;
            for (const widget of group.items)
                if ((counts[widget.widgetId] ?? 0) > 0)
                    added++;
            out[group.key] = added;
        }
        return out;
    }

    function widgetGroupAdded(group) {
        if (root._destroying || !group)
            return 0;
        return root.widgetGroupAddedByKey[group.key] ?? 0;
    }

    // The flattened list a query searches, prepared once per catalogue rather
    // than per keystroke.
    readonly property var widgetSearchRows: {
        if (root.section !== "widgets" || !root.searching)
            return [];
        const rows = [];
        for (const group of root.widgetGroups)
            for (const widget of group.items)
                rows.push({ "widget": widget, "hay": root.prepared(widget.name, widget.widgetId) });
        return rows;
    }

    // What the widget list is showing: a query's answer, or the open category.
    readonly property var widgetItems: {
        if (root.searching)
            return root.fuzzyPick(root.widgetSearchRows).map(row => row.widget);
        if (!root.page.startsWith("category:"))
            return [];
        const group = root.widgetGroupByKey(root.page.substring(9));
        return group ? group.items : [];
    }

    // The dock's catalogue, in three groups for the three answers to "why is
    // this app in the list": it is on the dock, it is open right now, or it is
    // merely installed. Without the last one an app that is neither pinned nor
    // running could not be pinned at all - it had to be launched first.
    readonly property var dockGroups: {
        if (root.section !== "dock")
            return [];
        const pinnedIds = Config.options.dock.pinnedApps ?? [];
        // Pinned or not: a pinned app that is open is still open, and leaving it out made
        // this group say "Nothing here" with its window on screen.
        const running = (TaskbarApps.apps ?? []).filter(app => app?.appId && (app.toplevels?.length ?? 0) > 0);
        const taken = {};
        for (const id of pinnedIds)
            taken[TaskbarApps.normalizeAppId(id)] = true;
        for (const app of running)
            taken[TaskbarApps.normalizeAppId(app.appId)] = true;
        const rest = Array.from(AppSearch.list ?? [])
            .filter(entry => entry && entry.id && !entry.noDisplay
                && !taken[TaskbarApps.normalizeAppId(entry.id)]);
        // The name is resolved HERE, once per catalogue, and carried on the
        // item: a heuristic lookup per row per keystroke over two hundred apps
        // is the exact cost the launcher had to have taken out of it.
        const item = (appId, pinned, name) => ({
            "appId": appId,
            "pinned": pinned,
            "name": name || root.appName(appId)
        });
        return [
            {
                "key": "pinned",
                "title": Translation.tr("On the dock"),
                "icon": "keep",
                "items": pinnedIds.filter(id => !!id).map(id => item(id, true, ""))
            },
            {
                "key": "running",
                "title": Translation.tr("Open now"),
                "icon": "select_window",
                "items": running.map(app => item(app.appId, app.pinned === true, ""))
            },
            {
                "key": "installed",
                "title": Translation.tr("All apps"),
                "icon": "apps",
                "items": rest.map(entry => item(entry.id, false, entry.name))
            }
        ];
    }

    function appName(appId) {
        if (TaskbarApps.shellActionForAppId(appId))
            return TaskbarApps.getCachedDesktopEntry(appId)?.name ?? appId;
        return DesktopEntries.heuristicLookup(appId)?.name ?? appId;
    }

    function dockGroupByKey(key) {
        return root.dockGroups.find(group => group.key === key) ?? null;
    }

    readonly property var dockSearchRows: {
        if (root.section !== "dock" || !root.searching)
            return [];
        const rows = [];
        const seen = new Set();
        for (const group of root.dockGroups) {
            for (const app of group.items) {
                // An open pinned app is in two groups, but is one answer.
                const id = TaskbarApps.canonicalAppId(app.appId);
                if (seen.has(id))
                    continue;
                seen.add(id);
                rows.push({ "app": app, "hay": root.prepared(app.name, app.appId) });
            }
        }
        return rows;
    }

    readonly property var dockItems: {
        if (root.searching)
            return root.fuzzyPick(root.dockSearchRows).map(row => row.app);
        if (!root.page.startsWith("apps:"))
            return [];
        const group = root.dockGroupByKey(root.page.substring(5));
        return group ? group.items : [];
    }

    readonly property var homeAppsItems: {
        if (root.section !== "apps")
            return [];
        void GlobalStates.homeScreenAppsRevision;
        const q = root.needle;
        const all = Array.from(AppSearch.list ?? []).filter(e => e && e.id && !e.noDisplay);
        const isAppOnHome = GlobalStates.isAppOnHomeScreenHandler ?? (() => false);
        const mapped = all.map(entry => ({
            "id": entry.id,
            "name": entry.name ?? entry.id,
            "genericName": entry.genericName ?? "",
            "comment": entry.comment ?? "",
            "onScreen": isAppOnHome(entry.id)
        }));
        if (!q)
            return mapped;
        return mapped.filter(item => item.name.toLowerCase().includes(q)
            || item.id.toLowerCase().includes(q)
            || item.genericName.toLowerCase().includes(q));
    }
    // The desktop twin of the tablet's home-screen list: same AppSearch rows,
    // but `onScreen` reads the DesktopShortcuts store, so the check marks the
    // icon standing on THIS screen's desktop.
    readonly property var desktopAppsItems: {
        const q = root.needle;
        const all = Array.from(AppSearch.list ?? []).filter(e => e && e.id && !e.noDisplay);
        const desktopItems = DesktopShortcuts.itemsFor(root.screenName).filter(item => item.type === "app");
        const onDesktop = new Set();
        for (const item of desktopItems) {
            onDesktop.add(item.id);
            if (item.shellAction) {
                onDesktop.add("shell:" + item.shellAction);
                onDesktop.add("shell:" + String(item.shellAction).toLowerCase());
            }
            if (item.fileName) {
                onDesktop.add(item.fileName);
                onDesktop.add(item.fileName.replace(/\.desktop$/, ""));
            }
            if (item.path) {
                const fn = item.path.substring(item.path.lastIndexOf("/") + 1);
                onDesktop.add(fn);
                onDesktop.add(fn.replace(/\.desktop$/, ""));
            }
        }
        const shellMapped = ShellActionRegistry.actions
            .filter(a => a && a.app && a.searchable && a.enabled())
            .map(a => ({
                "id": "shell:" + a.id,
                "name": Translation.tr(a.name),
                "genericName": Translation.tr("Shell app"),
                "comment": "",
                "onScreen": onDesktop.has("shell:" + a.id) || onDesktop.has("shell:" + String(a.id).toLowerCase()) || onDesktop.has("ii-" + a.id)
            }));
        const mapped = shellMapped.concat(all.map(entry => ({
            "id": entry.id,
            "name": entry.name ?? entry.id,
            "genericName": entry.genericName ?? "",
            "comment": entry.comment ?? "",
            "onScreen": onDesktop.has(entry.id) || onDesktop.has(entry.id + ".desktop")
        })));
        if (!q)
            return mapped;
        return mapped.filter(item => item.name.toLowerCase().includes(q)
            || item.id.toLowerCase().includes(q)
            || item.genericName.toLowerCase().includes(q));
    }
    readonly property int desktopAppCount: DesktopShortcuts.itemsFor(root.screenName)
        .filter(item => item.type === "app").length

    // Click-toggle: an icon on the desktop goes back to the store, a missing
    // one is placed by the store's own free-space finder, which walks the
    // grid from the top-left — repeated adds never stack on one cell.
    function toggleAppOnDesktop(appId) {
        if (!appId)
            return;
        const items = DesktopShortcuts.itemsFor(root.screenName);
        const shellId = appId.startsWith("shell:") ? appId.slice(6).toLowerCase() : "";
        const match = items.find(item => item.type === "app" && (
            item.id === appId || item.id === "desktop:" + appId
            || (shellId.length > 0 && (String(item.shellAction ?? "").toLowerCase() === shellId || item.fileName === "ii-" + shellId + ".desktop"))
            || (item.fileName && (item.fileName === appId || item.fileName === appId + ".desktop"))
            || (item.path && (item.path.endsWith("/" + appId) || item.path.endsWith("/" + appId + ".desktop")))
        ));
        if (match) {
            DesktopShortcuts.remove(root.screenName, match.id);
            return;
        }
        DesktopShortcuts.addDockApps(root.screenName, [appId], 20, 80);
    }

    // The lock's widget layout: the Lockscreen tab and the AOD tab both edit it.
    readonly property bool lockTab: GlobalStates.editLockLayout
    readonly property bool aodTab: GlobalStates.editAodPreview
    readonly property bool fixedLock: GlobalStates.editLockPreview && Config.hostedLockLayout
    readonly property bool widgetAod: root.aodTab && Config.hostedLockLayout && !GlobalStates.aodUsesClockFace
    function sectionFitsTab(section) {
        // Only what the toolbar offers on each tab. A widget's own page
        // (a right-click on one in the AOD preview) is still a widgets page.
        if (root.aodTab)
            return section === "aod" || (section === "widgets" && (root.widgetAod || root.page !== ""));
        if (root.fixedLock)
            return section === "lock";
        if (root.lockTab)
            return section === "widgets" || section === "lock";
        return section !== "lock" && section !== "aod";
    }
    function dropMisplacedSection() {
        if (!root.sectionFitsTab(root.section))
            GlobalStates.editDrawerSection = root.aodTab ? "aod" : root.lockTab ? "lock" : "widgets";
    }
    onLockTabChanged: root.dropMisplacedSection()
    onAodTabChanged: root.dropMisplacedSection()
    onFixedLockChanged: root.dropMisplacedSection()
    onWidgetAodChanged: root.dropMisplacedSection()

    readonly property bool anyLockFork: root.activeWidgets.some(entry =>
        WidgetPlacement.fork(entry, root.screenName, true) !== null)

    // The lock's own switches, written straight to config: preferences, not
    // layout edits, so no history entry - same as their Settings toggles.
    readonly property var lockSwitches: [
        { "key": "nowPlaying", "group": "lock", "symbol": "music_note", "title": Translation.tr("Now playing") },
        { "key": "sports", "group": "lock", "symbol": "sports_soccer", "title": Translation.tr("Sports") },
        { "key": "showAlarm", "group": "lock", "symbol": "alarm", "title": Translation.tr("Next alarm") },
        { "key": "showWeather", "group": "lock", "symbol": "partly_cloudy_day", "title": Translation.tr("Weather") },
        { "key": "showLockedText", "group": "lock", "symbol": "lock", "title": Translation.tr("\"Locked\" text") },
        { "key": "showIndicator", "group": "fingerprint", "symbol": "fingerprint", "title": Translation.tr("Fingerprint indicator") }
    ]
    // The numeral layouts have no place for a score, and their padlock already says "locked".
    readonly property var shownLockSwitches: Config.numeralLockLayout
        ? root.lockSwitches.filter(entry => entry.key !== "sports" && entry.key !== "showLockedText") : root.lockSwitches
    function lockSwitchTarget(entry) {
        return entry.group === "fingerprint" ? Config.options.lock.security.fingerprint : Config.options.lock;
    }

    // Everything the lock screen's toolbars can hide, so a remove badge there
    // has a way back. LockIslands' vocabulary; the password field is not on it
    // because a lock screen with no way to type into it is not a lock screen.
    readonly property var lockIslandNames: ({
        "battery": Translation.tr("Battery"),
        "capsLock": Translation.tr("Caps Lock"),
        "alarm": Translation.tr("Next alarm"),
        "weather": Translation.tr("Weather"),
        "keyboardLayout": Translation.tr("Keyboard layout"),
        "keepAwake": Translation.tr("Keep awake"),
        "mode": Translation.tr("Active mode"),
        "sleep": Translation.tr("Sleep"),
        "power": Translation.tr("Shut down"),
        "reboot": Translation.tr("Restart")
    })
    readonly property var lockIslandSymbols: ({
        "battery": "battery_full", "capsLock": "keyboard_capslock", "alarm": "alarm",
        "weather": "partly_cloudy_day", "keyboardLayout": "keyboard", "keepAwake": "coffee",
        "mode": "target", "sleep": "dark_mode", "power": "power_settings_new",
        "reboot": "restart_alt"
    })
    readonly property var hiddenLockIslands: Array.from(Config.options.lock.islands.hidden ?? [])

    function showLockIsland(id) {
        Config.setLockIslandHidden(id, false);
    }

    // ── The page the panel is showing ────────────────────────────────────────
    readonly property string contentKey: root.searching
        ? ("search:" + root.section)
        : (root.section + "/" + root.page)

    readonly property string headerTitle: {
        if (root.searching)
            return Translation.tr("Results");
        if (root.page === "") {
            if (root.section === "apps")
                return Translation.tr("Home screen apps");
            if (root.section === "bar")
                return Translation.tr("Bar");
            if (root.section === "dock")
                return PanelFamily.touchFirst ? Translation.tr("Taskbar") : Translation.tr("Dock");
            if (root.section === "lock")
                return Translation.tr("Lock options");
            if (root.section === "aod")
                return Translation.tr("Always On Display");
            if (root.section === "style")
                return Translation.tr("Style");
            if (root.section === "wallpaper")
                return Translation.tr("Wallpaper");
            return Translation.tr("Widgets");
        }
        if (root.page.startsWith("wallpapers")) {
            const target = root.wallpaperPageTarget;
            if (target === "lockscreen")
                return Translation.tr("Lock screen wallpaper");
            if (target === "lightmode")
                return Translation.tr("Light mode wallpaper");
            if (target === "screen")
                return Translation.tr("Wallpaper for %1").arg(root.screenName);
            return Translation.tr("Wallpaper");
        }
        if (root.section === "apps") {
            if (root.page === "createPair")
                return Translation.tr("New App Pair");
            if (root.page === "createFolder")
                return Translation.tr("New App Folder");
        }
        if (root.page === "colours")
            return Translation.tr("Colour scheme");
        if (root.page === "desktopApps")
            return Translation.tr("Add apps to desktop");
        if (root.page === "desktopIcons")
            return Translation.tr("Icons & widgets");
        if (root.page.startsWith("category:"))
            return root.widgetGroupByKey(root.page.substring(9))?.title ?? Translation.tr("Widgets");
        if (root.page.startsWith("apps:"))
            return root.dockGroupByKey(root.page.substring(5))?.title ?? Translation.tr("Apps");
        if (root.page.startsWith("component:"))
            return BarComponentRegistry.getComponent(root.page.substring(10))?.title ?? Translation.tr("Widget");
        if (root.page === "appearance")
            return root.section === "dock"
                ? (PanelFamily.touchFirst ? Translation.tr("Taskbar appearance & items") : Translation.tr("Dock appearance"))
                : Translation.tr("Bar appearance");
        if (root.page === "widgets")
            return Translation.tr("Dock widgets");
        return Translation.tr("Edit");
    }

    readonly property string headerSymbol: {
        if (root.section === "apps") {
            if (root.page === "createPair")
                return "splitscreen";
            if (root.page === "createFolder")
                return "create_new_folder";
            return "apps";
        }
        if (root.section === "bar")
            return "dock_to_bottom";
        if (root.section === "dock")
            return PanelFamily.touchFirst ? "dock_to_bottom" : "dock";
        if (root.section === "lock")
            return "lock";
        if (root.section === "aod")
            return "dark_mode";
        if (root.section === "style")
            return "palette";
        if (root.section === "wallpaper")
            return "wallpaper";
        if (root.page === "desktopApps")
            return "apps";
        if (root.page === "desktopIcons")
            return "grid_view";
        return "widgets";
    }

    function toGhost(sceneX, sceneY) {
        const host = root.ghostParent ?? root;
        return host.mapFromItem(null, sceneX, sceneY);
    }

    function beginGhost(metadata, sceneX, sceneY) {
        root.dragMetadata = metadata;
        root.moveGhost(sceneX, sceneY);
    }

    function moveGhost(sceneX, sceneY) {
        const p = root.toGhost(sceneX, sceneY);
        ghost.x = p.x - ghost.width / 2;
        ghost.y = p.y - ghost.height / 2;
    }

    Rectangle {
        id: panel
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Appearance.sizes.editModeDrawerWidth
        color: Appearance.m3colors.m3surfaceContainer
        radius: Appearance.rounding.verylarge

        // The remove tint: lit while a desktop widget is carried over the panel.
        Rectangle {
            anchors.fill: parent
            radius: panel.radius
            color: root.dropWouldRemove ? Appearance.colors.colLayer1Active : "transparent"
            Behavior on color {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        ColumnLayout {
            id: column
            LayoutMirroring.enabled: Config.interfaceRtl
            LayoutMirroring.childrenInherit: true
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8
            // The contents arrive after the panel: faded on the panel's own scalar.
            opacity: Math.max(0, Math.min(1, (GlobalStates.editDrawerProgress - 0.4) / 0.6))

            // ── Header ───────────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 2
                Layout.rightMargin: 4
                spacing: 10

                // One control does both jobs: an icon at a root, the way back
                // on a page. Same circle either way, so the header does not
                // change shape as the panel navigates.
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 38
                    implicitHeight: 38
                    radius: width / 2
                    color: root.atRoot ? "transparent"
                        : backMouse.containsPress ? Appearance.colors.colSurfaceContainerHighestActive
                        : backMouse.containsMouse ? Appearance.colors.colSurfaceContainerHighest
                        : Appearance.colors.colSurfaceContainerHigh

                    Behavior on color {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.atRoot ? root.headerSymbol : Config.interfaceRtl ? "arrow_forward" : "arrow_back"
                        iconSize: 22
                        color: Appearance.colors.colOnSurface
                    }

                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        enabled: !root.atRoot
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.goBack()
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.headerTitle
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                visible: root.atRoot && !root.searching
                text: root.section === "apps"
                    ? Translation.tr("Add apps, pairs or folders to the home screen, or drag to place them.")
                    : root.section === "widgets"
                    ? (root.widgetAod
                        ? Translation.tr("Add widgets here and drag them into place on the Always On Display.")
                        : root.lockTab
                        ? Translation.tr("Drag a widget onto the lock screen to place it, or click to add one. Drag one back here to remove it.")
                        : Translation.tr("Drag a widget onto the desktop to place it, or click to add one. Drag one back here to remove it."))
                    : root.section === "lock"
                        ? (root.fixedLock ? (Config.numeralLockLayout ? Translation.tr("Choose the clock and what appears beside it. Your classic layout stays saved.")
                                : Translation.tr("Choose what appears in the centered card. Your classic layout stays saved."))
                            : Translation.tr("What the lock screen shows besides your widgets."))
                    : root.section === "aod"
                        ? (Config.numeralLockLayout ? Translation.tr("Choose what the screen shows when it goes dark.")
                            : Config.hostedLockLayout ? Translation.tr("Choose a clock face or arrange widgets on the Always On Display.")
                            : Translation.tr("What the screen shows when it goes dark. With Widgets, drag them on the card: the AOD keeps the lock screen's layout."))
                    : root.section === "style"
                        ? Translation.tr("Presets, light or dark, and the colours everything is drawn in. Changes apply at once; undo takes them back.")
                    : root.section === "wallpaper"
                        ? (root.lockTab
                            ? Translation.tr("The picture behind the lock screen. Position and zoom are set on the Desktop tab.")
                            : Translation.tr("Each screen's picture and how it sits. While this is open, drag the desktop to move the wallpaper and use the wheel or a pinch to zoom."))
                    : root.section === "bar"
                        ? Translation.tr("Drag a widget onto the bar to drop it where you want it, or open one to change how it looks.")
                        : (PanelFamily.touchFirst
                            ? Translation.tr("Configure taskbar appearance and items.")
                            : Translation.tr("Pin apps, and choose how the dock itself is drawn."))
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnSurfaceVariant
                wrapMode: Text.Wrap
            }

            // ── Search ───────────────────────────────────────────────────────
            // One field for all three catalogues: it filters whichever is
            // showing, and the surface only takes the keyboard while it holds
            // focus.
            Item {
                id: searchRow
                // A root-level affordance: a query flattens the catalogue, so
                // it belongs to the catalogue rather than to a page inside it.
                // Typing on a page still works - the results take the panel
                // over and clearing the field puts the page back.
                visible: root.searchable && root.atRoot
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                implicitHeight: 38

                ToolbarTextField {
                    id: searchField
                    anchors.fill: parent
                    Layout.fillHeight: false
                    leftPadding: 34
                    rightPadding: 34
                    colBackground: Appearance.colors.colLayer1
                    placeholderText: root.section === "apps" || (root.section === "widgets" && root.page === "desktopApps")
                        ? Translation.tr("Search applications")
                        : root.section === "dock" ? Translation.tr("Search apps")
                        : root.section === "bar" ? Translation.tr("Search bar widgets")
                        : Translation.tr("Search widgets")
                    onTextChanged: root.query = searchField.text
                    onPressed: root.searchWanted = true
                    // Focus moved on inside the panel - a row, a section
                    // button - so the keyboard goes back to the desktop.
                    onActiveFocusChanged: {
                        if (searchField.activeFocus) {
                            root.searchHeld = true;
                            return;
                        }
                        if (!root.searchHeld)
                            return;
                        root.searchHeld = false;
                        root.searchWanted = false;
                    }
                    // The first Escape empties the field, the second gives the
                    // keyboard back - and with it the mode's own Escape ladder.
                    Keys.onEscapePressed: event => {
                        if (searchField.text !== "") {
                            searchField.text = "";
                            return;
                        }
                        root.releaseSearchFocus();
                        event.accepted = true;
                    }
                }

                MaterialSymbol {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: "search"
                    iconSize: 18
                    color: Appearance.colors.colSubtext
                }

                FadeLoader {
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    shown: searchField.text !== ""
                    sourceComponent: RippleButton {
                        implicitWidth: 26
                        implicitHeight: 26
                        buttonRadius: Appearance.rounding.full
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colRipple: Appearance.colors.colLayer2Active
                        onClicked: {
                            searchField.text = "";
                            searchField.forceActiveFocus();
                        }
                        contentItem: MaterialSymbol {
                            horizontalAlignment: Text.AlignHCenter
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }

            // ── The page ─────────────────────────────────────────────────────
            // Clipped to a rounded rectangle, not a square one. The panel's
            // corner is `verylarge` and this sits `column`'s margin inside it,
            // so a straight clip cuts across the curve — which is exactly what
            // the last row of a scrolled list landed on. The inner radius is
            // the outer one less that inset, which is what keeps two rounded
            // rectangles concentric.
            //
            // `ClippingRectangle` clips through the scene graph rather than
            // through a layer, so a list being scrolled inside it does not pay
            // for a full-surface redraw per frame.
            ClippingRectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "transparent"
                radius: Math.max(0, panel.radius - column.anchors.margins)

                Loader {
                    id: pageLoader
                    anchors.fill: parent
                    // The page changes under one Loader, so the arrival is
                    // animated here rather than by each page: they would all
                    // have to carry the same block and could not agree on the
                    // direction, which only the navigation knows.
                    //
                    // One scalar, one Behavior, no one-shot animation: the
                    // mode's motion audit allows a duration and a curve only
                    // through an Appearance tier, and a hand-built
                    // `ParallelAnimation` cannot get one. `root.pageReveal`
                    // carries both the fade and the slide.
                    opacity: root.pageReveal
                    transform: Translate {
                        x: (1 - root.pageReveal) * 28 * root.navDirection
                    }

                    sourceComponent: {
                        if (root.searching)
                            return root.section === "bar" ? barListPage
                                : root.section === "dock" ? dockAppListPage
                                : root.section === "apps" ? appsListPage
                                : root.section === "widgets" && root.page === "desktopApps" ? desktopAppsPage
                                : widgetListPage;
                        if (root.section === "apps") {
                            if (root.page === "createPair")
                                return createPairPage;
                            if (root.page === "createFolder")
                                return createFolderPage;
                            return appsListPage;
                        }
                        if (root.section === "widgets")
                            return root.page === "desktopApps" ? desktopAppsPage
                                : root.page === "desktopIcons" ? desktopIconsPage
                                : root.page.startsWith("category:") ? widgetListPage : widgetCategoriesPage;
                        if (root.section === "lock")
                            return lockPage;
                        if (root.section === "aod")
                            return aodPage;
                        if (root.section === "style")
                            return root.page === "colours" ? colourPage : stylePage;
                        if (root.section === "wallpaper")
                            return root.page.startsWith("wallpapers") ? wallpaperPage : wallpaperRootPage;
                        if (root.section === "bar") {
                            if (root.page === "appearance")
                                return barAppearancePage;
                            if (root.page.startsWith("component:"))
                                return barComponentPage;
                            return barRootPage;
                        }
                        if (root.page === "appearance")
                            return PanelFamily.touchFirst ? tabletDockAppearancePage : dockAppearancePage;
                        if (root.page === "widgets")
                            return dockWidgetsPage;
                        if (root.page.startsWith("apps:"))
                            return dockAppListPage;
                        return dockRootPage;
                    }
                }
            }
        }
    }

    // ── Pages ────────────────────────────────────────────────────────────────

    // The widget catalogue's root: one row per category, opening a page of its
    // own. The count says how many of it are already placed.
    Component {
        id: widgetCategoriesPage

        StyledListView {
            id: categoryList
            // The page fills top-down. Only the views whose MODEL is stable
            // get this: a view whose array is rebuilt on every placement
            // change would replay the whole cascade each time.
            staggerStep: root.staggerStep
            clip: true
            spacing: 3
            model: root.widgetGroups

            delegate: EditPanelRow {
                required property var modelData
                required property int index
                readonly property int added: root.widgetGroupAddedByKey[modelData.key] ?? 0
                width: categoryList.width
                first: index === 0
                last: index === root.widgetGroups.length - 1
                symbol: modelData.icon
                title: modelData.title
                valueText: added > 0 ? `${added}/${modelData.items.length}` : `${modelData.items.length}`
                trailingKind: "chevron"
                onActivated: root.openPage("category:" + modelData.key)
            }

            // The tablet's app catalogue, ported: a row at the end of the
            // widget list opens the same check/add app page, writing desktop
            // shortcut icons instead of home-screen ones. Hidden on the lock
            // tab, where this section catalogues lock widgets, not desktops.
            // The clear row below keeps its own rule: shown only while there
            // is something to clear, so the root is not a place that offers
            // to delete nothing.
            //
            // A ListView gives its footer NO item spacing: the footer lands
            // flush on the last delegate, which glued "Add apps manually"
            // onto the last category row. The wrapper's 10+3 gutter is the
            // same one the tablet page's footer below keeps.
            footer: Item {
                width: categoryList.width
                height: footerColumn.implicitHeight + 13
                visible: !root.lockTab || root.activeWidgets.length > 0

                ColumnLayout {
                    id: footerColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: 10
                    spacing: 10

                    EditPanelRow {
                        id: desktopAppsRow
                        Layout.fillWidth: true
                        visible: !root.lockTab
                        first: true
                        last: true
                        symbol: "add_to_home_screen"
                        title: Translation.tr("Add apps manually")
                        subtitle: Translation.tr("Toggle applications onto the desktop")
                        valueText: root.desktopAppCount > 0 ? `${root.desktopAppCount}` : ""
                        trailingKind: "chevron"
                        onActivated: root.openPage("desktopApps")
                    }
                    // The desktop icons' look - size, spacing, origin, labels,
                    // backgrounds, badges - on a page of its own. It lives
                    // beside the shortcuts row because it speaks of the
                    // shortcuts, not of the widget canvas above it.
                    EditPanelRow {
                        Layout.fillWidth: true
                        visible: !root.lockTab
                        first: true
                        last: true
                        symbol: "grid_view"
                        title: Translation.tr("Icons & widgets")
                        subtitle: Translation.tr("Locks, size, spacing, labels and badges")
                        valueText: `${Config.options.background.desktopIconScale ?? 1}×`
                        trailingKind: "chevron"
                        onActivated: root.openPage("desktopIcons")
                    }

                    // A clean slate, one Ctrl+Z away.
                    EditPanelRow {
                        id: clearRow
                        Layout.fillWidth: true
                        visible: root.activeWidgets.length > 0
                        first: true
                        last: true
                        destructive: true
                        symbol: "delete_sweep"
                        title: Translation.tr("Remove every widget")
                        valueText: `${root.activeWidgets.length}`
                        trailingKind: "none"
                        onActivated: root.resetRequested("widgets")
                    }
                }
            }
        }
    }

    // Port of the tablet's appsListPage: same rows, same check/add trailing
    // state, but the store is DesktopShortcuts — a click toggles the app icon
    // on this screen's desktop. No pairs or folders: the desktop groups by
    // dragging icons onto each other, which the layer already speaks.
    Component {
        id: desktopIconsPage
        EditDesktopIconsPage {}
    }

    Component {
        id: desktopAppsPage

        Item {
            StyledListView {
                id: desktopAppList
                anchors.fill: parent
                popin: false
                animateAppearance: false
                clip: true
                spacing: 3
                model: root.desktopAppsItems

                delegate: EditAppRow {
                    required property var modelData
                    required property int index
                    width: desktopAppList.width
                    first: index === 0
                    last: index === root.desktopAppsItems.length - 1
                    appId: modelData.id ?? ""
                    iconSource: Quickshell.iconPath(AppSearch.guessIcon(modelData.id ?? ""), "image-missing")
                    title: modelData.name ?? modelData.id
                    subtitle: modelData.genericName || modelData.comment || ""
                    trailingKind: modelData.onScreen ? "check" : "add"
                    valueText: modelData.onScreen ? Translation.tr("On desktop") : ""
                    onActivated: root.toggleAppOnDesktop(modelData.id ?? "")
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: desktopAppList.count === 0
                text: Translation.tr("No applications found")
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // A category's widgets, or a query's answer: a click adds one, a drag
    // places it where the pointer is let go, the minus takes the last back.
    Component {
        id: widgetListPage

        EditWidgetCatalogPage {
            items: root.widgetItems
            group: root.searching ? null : root.widgetGroupByKey(root.page.substring(9))
            searching: root.searching
            lockTab: root.lockTab
            staggerStep: root.staggerStep
            countsById: root.widgetCountsById
            countOf: widgetId => (root && !root._destroying) ? (root.widgetCountsById[widgetId] ?? 0) : 0
            captionOf: widget => (root && !root._destroying) ? root.widgetCategoryTitle(widget) : ""

            onAddOne: widgetId => root.addInstanceRequested(widgetId)
            onRemoveOne: widgetId => Config.removeLastWidgetInstance(widgetId)
            onDragBegan: widget => root.dragMetadata = widget
            onDragMoved: (x, y) => root.moveGhost(x, y)
            onDragDropped: (widgetId, x, y) => {
                root.dragMetadata = null;
                const p = root.toGhost(x, y);
                root.addRequested(widgetId, p.x, p.y);
            }
            onDragCancelled: root.dragMetadata = null
        }
    }

    // The bar's root: what the bar looks like, then every component it can
    // hold. One list, dropped where you want it - the three buckets this
    // replaced asked for the destination before the widget was even picked.
    Component {
        id: barRootPage

        ColumnLayout {
            spacing: 3

            EditPanelRow {
                Layout.fillWidth: true
                first: true
                last: true
                symbol: "palette"
                title: Translation.tr("Bar appearance")
                subtitle: Translation.tr("Position, size, corners and background")
                onActivated: root.openPage("appearance")
            }

            EditPanelRow {
                Layout.fillWidth: true
                Layout.topMargin: 3
                first: true
                last: true
                destructive: true
                symbol: "reset_wrench"
                title: Translation.tr("Reset the bar's layout")
                subtitle: Translation.tr("The widgets and groups the shell ships with")
                trailingKind: "none"
                onActivated: root.resetRequested("bar")
            }

            EditPanelNotice {
                Layout.fillWidth: true
                Layout.topMargin: 6
                visible: root.barCentreBlocked
                text: Translation.tr("The bar's centre group is unavailable: the Dynamic Island is drawn over it. Widgets that were there have been moved to the right group.")
            }

            EditPanelSectionLabel {
                text: Translation.tr("Widgets")
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                StyledListView {
                    id: barList
                    anchors.fill: parent
                    staggerStep: root.staggerStep
                    clip: true
                    spacing: 3
                    model: root.barRows

                    delegate: EditPanelRow {
                        id: barRow
                        required property var modelData
                        required property int index
                        readonly property var entry: modelData.component
                        readonly property bool used: root.usedBarIds.indexOf(barRow.entry.id) !== -1

                        width: barList.width
                        first: index === 0
                        last: index === root.barRows.length - 1
                        symbol: entry.icon ?? "widgets"
                        title: entry.title ?? entry.id
                        subtitle: barRow.used ? Translation.tr("On the bar") : ""
                        trailingKind: "chevron"
                        draggable: !barRow.used
                        dragOwner: barList

                        // The row opens the widget's page, which is where its
                        // looks and its group live. Adding is the drag - or
                        // the page's own placement chips, which is the answer
                        // for a pointer that would rather not carry anything
                        // across the screen.
                        onActivated: root.openPage("component:" + barRow.entry.id)
                        onDragBegan: root.dragMetadata = {
                            "icon": barRow.entry.icon ?? "widgets",
                            "name": barRow.entry.title ?? barRow.entry.id
                        }
                        onDragMovedTo: (x, y) => {
                            root.moveGhost(x, y);
                            const p = root.toGhost(x, y);
                            root.barDragMoved(barRow.entry.id, p.x, p.y);
                        }
                        onDragFinished: (x, y) => {
                            root.dragMetadata = null;
                            const p = root.toGhost(x, y);
                            root.barDropRequested(barRow.entry.id, p.x, p.y);
                        }
                        onDragCancelled: {
                            root.dragMetadata = null;
                            root.barDragCancelled();
                        }
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: barList.count === 0
                    text: Translation.tr("No matches")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }

    // The same list on its own, for a query: the appearance row above belongs
    // to the root, not to a set of results.
    Component {
        id: barListPage

        Item {
            StyledListView {
                id: barSearchList
                anchors.fill: parent
                staggerStep: root.staggerStep
                clip: true
                spacing: 3
                model: root.barRows

                delegate: EditPanelRow {
                    id: barSearchRow
                    required property var modelData
                    required property int index
                    readonly property var entry: modelData.component

                    width: barSearchList.width
                    first: index === 0
                    last: index === root.barRows.length - 1
                    symbol: entry.icon ?? "widgets"
                    title: entry.title ?? entry.id
                    subtitle: root.usedBarIds.indexOf(barSearchRow.entry.id) !== -1
                        ? Translation.tr("On the bar") : ""
                    trailingKind: "chevron"
                    onActivated: root.openPage("component:" + barSearchRow.entry.id)
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: barSearchList.count === 0
                text: Translation.tr("No matches")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    Component {
        id: barAppearancePage
        EditBarAppearancePage {}
    }

    Component {
        id: barComponentPage

        EditBarComponentPage {
            id: componentPage
            componentId: root.page.startsWith("component:") ? root.page.substring(10) : ""
            onPlaceRequested: bucket => root.barPlaceRequested(componentPage.componentId, bucket)
            onRemoveRequested: root.barRemoveRequested(componentPage.componentId)
        }
    }

    // The dock's root: how it is drawn, what it carries, and the three answers
    // to "why is this app in the list".
    Component {
        id: dockRootPage

        StyledFlickable {
            id: dockRoot
            contentHeight: dockColumn.implicitHeight
            clip: true

            ColumnLayout {
                id: dockColumn
                width: dockRoot.width
                spacing: 3

                // The dock is edited where it is drawn; this page keeps the
                // lists. One line says so instead of a switch per widget.
                EditPanelNotice {
                    visible: !PanelFamily.touchFirst
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    symbol: "touch_app"
                    text: Translation.tr("On the dock: click a widget to resize, stack or set it up, drag to move it, and use + to add more.")
                }

                EditPanelRow {
                    visible: !PanelFamily.touchFirst
                    Layout.fillWidth: true
                    first: true
                    last: false
                    symbol: "palette"
                    title: Translation.tr("Dock appearance")
                    subtitle: Translation.tr("Position, size, style and icons")
                    onActivated: root.openPage("appearance")
                }

                EditPanelRow {
                    visible: !PanelFamily.touchFirst
                    Layout.fillWidth: true
                    first: false
                    last: true
                    symbol: "widgets"
                    title: Translation.tr("Dock widgets")
                    subtitle: Translation.tr("Media, weather, sports and the buttons")
                    onActivated: root.openPage("widgets")
                }

                EditPanelRow {
                    visible: PanelFamily.touchFirst
                    Layout.fillWidth: true
                    first: true
                    last: true
                    symbol: "dock_to_bottom"
                    title: Translation.tr("Taskbar appearance & items")
                    subtitle: Translation.tr("Height, search pill, navigation and buttons")
                    onActivated: root.openPage("appearance")
                }

                EditPanelRow {
                    Layout.fillWidth: true
                    Layout.topMargin: 3
                    first: true
                    last: true
                    destructive: true
                    symbol: "reset_wrench"
                    title: PanelFamily.touchFirst ? Translation.tr("Reset the taskbar") : Translation.tr("Reset the dock")
                    subtitle: PanelFamily.touchFirst
                        ? Translation.tr("Restore tablet dock defaults")
                        : Translation.tr("The pins and the order the shell ships with")
                    trailingKind: "none"
                    onActivated: root.resetRequested("dock")
                }

                EditPanelSectionLabel {
                    text: Translation.tr("Apps")
                }

                Repeater {
                    model: root.dockGroups

                    delegate: EditPanelRow {
                        required property var modelData
                        required property int index
                        staggerIndex: index
                        Layout.fillWidth: true
                        first: index === 0
                        last: index === root.dockGroups.length - 1
                        symbol: modelData.icon
                        title: modelData.title
                        valueText: `${modelData.items.length}`
                        onActivated: root.openPage("apps:" + modelData.key)
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 8
                }
            }
        }
    }

    Component {
        id: dockAppListPage

        Item {
            StyledListView {
                id: appList
                anchors.fill: parent
                // No cascade here, and no row transitions either: pinning an
                // app genuinely moves it between groups, so this model IS a
                // function of `dock.pinnedApps` and is rebuilt on every click.
                // Animated, the whole list would replay its entrance each time.
                popin: false
                animateAppearance: false
                clip: true
                spacing: 3
                model: root.dockItems

                delegate: EditAppRow {
                    required property var modelData
                    required property int index
                    width: appList.width
                    first: index === 0
                    last: index === root.dockItems.length - 1
                    appId: modelData.appId ?? ""
                    iconSource: Quickshell.iconPath(AppSearch.guessIcon(modelData.appId ?? ""), "image-missing")
                    title: modelData.name ?? modelData.appId
                    trailingKind: modelData.pinned === true ? "check" : "add"
                    onActivated: root.dockToggleRequested(modelData.appId ?? "")
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: appList.count === 0
                text: Translation.tr("Nothing here")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    Component {
        id: dockAppearancePage
        EditDockAppearancePage {}
    }

    Component {
        id: tabletDockAppearancePage
        EditTabletDockAppearancePage {}
    }

    Component {
        id: dockWidgetsPage
        EditDockWidgetsPage {}
    }

    Component {
        id: appsListPage

        Item {
            StyledListView {
                id: appsList
                anchors.fill: parent
                popin: false
                animateAppearance: false
                clip: true
                spacing: 3
                model: root.homeAppsItems

                header: ColumnLayout {
                    width: appsList.width
                    spacing: 3
                    visible: !root.searching

                    EditPanelRow {
                        Layout.fillWidth: true
                        symbol: "splitscreen"
                        title: Translation.tr("New App Pair")
                        subtitle: Translation.tr("Split two apps side-by-side on home screen")
                        trailingKind: "chevron"
                        first: true
                        onActivated: root.openPage("createPair")
                    }

                    EditPanelRow {
                        Layout.fillWidth: true
                        symbol: "create_new_folder"
                        title: Translation.tr("New App Folder")
                        subtitle: Translation.tr("Group multiple apps into a folder")
                        trailingKind: "chevron"
                        last: true
                        onActivated: root.openPage("createFolder")
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 6
                    }
                }

                delegate: EditAppRow {
                    required property var modelData
                    required property int index
                    width: appsList.width
                    first: index === 0
                    last: index === root.homeAppsItems.length - 1
                    appId: modelData.id ?? ""
                    iconSource: Quickshell.iconPath(AppSearch.guessIcon(modelData.id ?? ""), "image-missing")
                    title: modelData.name ?? modelData.id
                    subtitle: modelData.genericName || modelData.comment || ""
                    trailingKind: modelData.onScreen ? "check" : "add"
                    valueText: modelData.onScreen ? Translation.tr("On home") : ""
                    draggable: true
                    dragOwner: appsList
                    onActivated: root.toggleAppOnHomeScreenRequested(modelData.id ?? "")
                    onDragBegan: root.dragMetadata = { icon: "apps", name: modelData.name, appId: modelData.id }
                    onDragMovedTo: (x, y) => root.moveGhost(x, y)
                    onDragFinished: (x, y) => {
                        root.dragMetadata = null;
                        const p = root.toGhost(x, y);
                        root.addAppRequested(modelData.id ?? "", p.x, p.y);
                    }
                    onDragCancelled: root.dragMetadata = null
                }

                footer: Item {
                    width: appsList.width
                    height: clearHomeRow.height + 13
                    visible: (GlobalStates.isAppOnHomeScreenHandler !== null)

                    EditPanelRow {
                        id: clearHomeRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.topMargin: 10
                        first: true
                        last: true
                        destructive: true
                        symbol: "delete_sweep"
                        title: Translation.tr("Clear home screen icons")
                        subtitle: Translation.tr("Remove all app icons from this workspace")
                        trailingKind: "none"
                        onActivated: root.clearHomeScreenAppsRequested()
                    }
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: appsList.count === 0
                text: Translation.tr("No applications found")
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    Component {
        id: createPairPage

        Item {
            id: pairRoot
            property string firstAppId: ""
            property string secondAppId: ""

            ColumnLayout {
                anchors.fill: parent
                spacing: 8

                EditPanelRow {
                    Layout.fillWidth: true
                    first: true
                    last: true
                    symbol: "splitscreen"
                    title: {
                        const e1 = TaskbarApps.getCachedDesktopEntry(pairRoot.firstAppId);
                        const e2 = TaskbarApps.getCachedDesktopEntry(pairRoot.secondAppId);
                        if (e1 && e2) return e1.name + " & " + e2.name;
                        if (e1) return e1.name + " & …";
                        return Translation.tr("Select 2 apps below");
                    }
                    subtitle: !pairRoot.firstAppId
                        ? Translation.tr("1. Choose first app")
                        : (!pairRoot.secondAppId ? Translation.tr("2. Choose second app") : Translation.tr("Ready to add to home screen"))
                    trailingKind: (pairRoot.firstAppId.length > 0 || pairRoot.secondAppId.length > 0) ? "value" : "none"
                    valueText: (pairRoot.firstAppId.length > 0 || pairRoot.secondAppId.length > 0) ? Translation.tr("Reset") : ""
                    onActivated: {
                        pairRoot.firstAppId = "";
                        pairRoot.secondAppId = "";
                    }
                }

                StyledListView {
                    id: pairAppList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 3
                    model: Array.from(AppSearch.list ?? []).filter(e => e && e.id && !e.noDisplay)

                    delegate: EditAppRow {
                        required property var modelData
                        required property int index
                        width: pairAppList.width
                        appId: modelData.id ?? ""
                        iconSource: Quickshell.iconPath(AppSearch.guessIcon(modelData.id ?? ""), "image-missing")
                        title: modelData.name ?? modelData.id
                        trailingKind: modelData.id === pairRoot.firstAppId || modelData.id === pairRoot.secondAppId ? "check" : "add"
                        onActivated: {
                            if (!pairRoot.firstAppId) {
                                pairRoot.firstAppId = modelData.id;
                            } else if (!pairRoot.secondAppId && modelData.id !== pairRoot.firstAppId) {
                                pairRoot.secondAppId = modelData.id;
                            } else if (modelData.id === pairRoot.firstAppId) {
                                pairRoot.firstAppId = "";
                            } else if (modelData.id === pairRoot.secondAppId) {
                                pairRoot.secondAppId = "";
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 48
                    visible: pairRoot.firstAppId.length > 0 && pairRoot.secondAppId.length > 0

                    EditPanelRow {
                        anchors.fill: parent
                        first: true
                        last: true
                        symbol: "splitscreen"
                        title: Translation.tr("Add Pair to Home Screen")
                        trailingKind: "none"
                        onActivated: {
                            root.addAppPairRequested(pairRoot.firstAppId, pairRoot.secondAppId, "");
                            root.goBack();
                        }
                    }
                }
            }
        }
    }

    Component {
        id: createFolderPage

        Item {
            id: folderRoot
            property var selectedApps: []
            property string folderName: Translation.tr("Folder")

            ColumnLayout {
                anchors.fill: parent
                spacing: 8

                Item {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    implicitHeight: 46

                    ToolbarTextField {
                        id: folderNameInput
                        anchors.fill: parent
                        leftPadding: 42
                        colBackground: Appearance.colors.colLayer1
                        text: folderRoot.folderName
                        placeholderText: Translation.tr("Folder name")
                        onTextChanged: folderRoot.folderName = text

                        MaterialSymbol {
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "folder"
                            iconSize: 22
                            color: Appearance.colors.colPrimary
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Select apps to include (%1 selected):").arg(folderRoot.selectedApps.length)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }

                StyledListView {
                    id: folderAppList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 3
                    model: Array.from(AppSearch.list ?? []).filter(e => e && e.id && !e.noDisplay)

                    delegate: EditAppRow {
                        required property var modelData
                        required property int index
                        width: folderAppList.width
                        appId: modelData.id ?? ""
                        iconSource: Quickshell.iconPath(AppSearch.guessIcon(modelData.id ?? ""), "image-missing")
                        title: modelData.name ?? modelData.id
                        readonly property bool isSelected: folderRoot.selectedApps.indexOf(modelData.id) !== -1
                        trailingKind: isSelected ? "check" : "none"
                        onActivated: {
                            const list = folderRoot.selectedApps.slice();
                            const idx = list.indexOf(modelData.id);
                            if (idx === -1) {
                                list.push(modelData.id);
                            } else {
                                list.splice(idx, 1);
                            }
                            folderRoot.selectedApps = list;
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 48
                    visible: folderRoot.selectedApps.length >= 2

                    EditPanelRow {
                        anchors.fill: parent
                        first: true
                        last: true
                        symbol: "create_new_folder"
                        title: Translation.tr("Create Folder on Home Screen")
                        trailingKind: "none"
                        onActivated: {
                            root.addFolderRequested(folderRoot.folderName.trim() || Translation.tr("Folder"), folderRoot.selectedApps);
                            root.goBack();
                        }
                    }
                }
            }
        }
    }

    // The Style catalogue: presets, the theme and the palette, with the swatch
    // grid a page down.
    Component {
        id: stylePage
        EditStylePage {
            onOpenPageRequested: page => root.openPage(page)
            onFieldFocusRequested: field => root.requestFieldFocus(field)
            onFieldFocusReleased: root.releaseFieldFocus()
        }
    }

    // The Wallpaper catalogue: this screen's picture, the colour source and
    // the framing, with the folder a page down.
    Component {
        id: wallpaperRootPage
        EditWallpaperRootPage {
            screenName: root.screenName
            onOpenPageRequested: page => root.openPage(page)
        }
    }

    // Which wallpaper the folder page sets. "wallpapers:lockscreen",
    // "wallpapers:lightmode" and "wallpapers:screen" are rows asking for their
    // own; a bare "wallpapers" follows the tab, the screen and the theme, the
    // way the card does.
    readonly property string wallpaperPageTarget: {
        if (root.page === "wallpapers:lockscreen")
            return "lockscreen";
        if (root.page === "wallpapers:lightmode")
            return "lightmode";
        if (root.page === "wallpapers:screen")
            return "screen";
        const background = Config.options.background;
        if (GlobalStates.editLockPreview && (background.useSeparateLockscreenWallpaper ?? false))
            return "lockscreen";
        if (!GlobalStates.editLockPreview && WallpaperLayout.hasOwn(root.screenName))
            return "screen";
        if ((background.useSeparateLightModeWallpaper ?? false) && !Appearance.m3colors.darkmode)
            return "lightmode";
        return "desktop";
    }

    Component {
        id: wallpaperPage
        EditWallpaperPage {
            target: root.wallpaperPageTarget
            screenName: root.screenName
        }
    }

    Component {
        id: colourPage
        EditColourPage {}
    }

    // The lock screen's own face: the switches, whatever its toolbars have
    // been asked to hide, and the way back to the desktop's layout.
    Component {
        id: lockPage

        StyledFlickable {
            id: lockRoot
            contentHeight: lockColumn.implicitHeight
            clip: true

            ColumnLayout {
                id: lockColumn
                width: lockRoot.width
                spacing: 3

                EditOptionChips {
                    label: Translation.tr("Lock screen layout")
                    compact: false
                    currentValue: Config.options.lock.layout
                    onSelected: value => Config.options.lock.layout = value
                    options: [
                        { displayName: Translation.tr("Classic"), icon: "view_agenda", value: "classic" },
                        { displayName: Translation.tr("Neural Expressive"), icon: "grid_view", value: "neural" },
                        { displayName: Translation.tr("Clock"), icon: "schedule", value: "clock" },
                        { displayName: Translation.tr("Cutout"), icon: "interests", value: "cutout" }
                    ]
                }

                // The clock of the numeral layouts: its font, and the subject in front of it.
                RowLayout {
                    visible: Config.numeralLockLayout
                    Layout.leftMargin: 10
                    Layout.rightMargin: 10
                    Layout.topMargin: 8
                    spacing: 12

                    StyledText {
                        text: Translation.tr("Clock font")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: facePicker.item?.shownName ?? ""
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Bold
                        color: Appearance.colors.colPrimary
                        elide: Text.ElideRight
                    }
                }
                Loader {
                    id: facePicker
                    Layout.fillWidth: true
                    Layout.topMargin: 5
                    Layout.bottomMargin: 8
                    active: Config.numeralLockLayout
                    visible: active
                    sourceComponent: LockFacePicker {
                        sampleSize: 62
                        textSize: Appearance.font.pixelSize.smaller
                        colDisc: Appearance.colors.colSurfaceContainerHigh
                        colDiscHover: Appearance.colors.colSurfaceContainerHighest
                    }
                }
                EditPanelRow {
                    readonly property bool inFront: LockFaces.isLine(Config.options.lock.clockFace)
                    Layout.fillWidth: true
                    Layout.bottomMargin: 8
                    visible: Config.options.lock.layout === "clock"
                    rowEnabled: !inFront && DepthEffect.active
                    symbol: "layers"
                    title: Translation.tr("Depth")
                    subtitle: inFront ? Translation.tr("Stretched always stays in front")
                        : !DepthEffect.active ? Translation.tr("Turn on the depth effect in Background first")
                        : switchChecked ? Translation.tr("The subject passes in front of the numbers")
                        : Translation.tr("The numbers stay in front of the picture")
                    subtitleWrap: true
                    trailingKind: "switch"
                    switchChecked: Config.options.lock.clockDepth && !inFront
                    onActivated: Config.options.lock.clockDepth = !Config.options.lock.clockDepth
                }

                Repeater {
                    model: root.shownLockSwitches

                    delegate: EditPanelRow {
                        required property var modelData
                        required property int index
                        readonly property var target: root.lockSwitchTarget(modelData)
                        staggerIndex: index
                        Layout.fillWidth: true
                        first: index === 0
                        last: index === root.shownLockSwitches.length - 1
                        symbol: modelData.symbol
                        title: modelData.title
                        trailingKind: "switch"
                        switchChecked: target[modelData.key] ?? true
                        onActivated: target[modelData.key] = !(target[modelData.key] ?? true)
                    }
                }

                EditPanelSectionLabel {
                    visible: !Config.hostedLockLayout && root.hiddenLockIslands.length > 0
                    text: Translation.tr("Hidden from the toolbars")
                }

                Repeater {
                    model: Config.hostedLockLayout ? [] : root.hiddenLockIslands

                    delegate: EditPanelRow {
                        required property string modelData
                        required property int index
                        staggerIndex: index
                        Layout.fillWidth: true
                        first: index === 0
                        last: index === root.hiddenLockIslands.length - 1
                        symbol: root.lockIslandSymbols[modelData] ?? "widgets"
                        title: root.lockIslandNames[modelData] ?? modelData
                        trailingKind: "add"
                        onActivated: root.showLockIsland(modelData)
                    }
                }

                EditPanelRow {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    first: true
                    last: false
                    visible: !Config.hostedLockLayout
                    rowEnabled: root.anyLockFork
                    symbol: "reset_wrench"
                    title: Translation.tr("Use desktop layout")
                    subtitle: Translation.tr("Drop the positions this screen's lock keeps of its own")
                    trailingKind: "none"
                    onActivated: root.lockLayoutResetRequested()
                }

                EditPanelRow {
                    Layout.fillWidth: true
                    first: false
                    last: true
                    destructive: true
                    symbol: "view_agenda"
                    visible: !Config.hostedLockLayout
                    title: Translation.tr("Reset the islands")
                    subtitle: Translation.tr("Their order, and everything hidden from them")
                    trailingKind: "none"
                    onActivated: root.resetRequested("lockIslands")
                }

                // Clock formats, the notification list, the blur behind it,
                // fingerprint: pages of forms, and this catalogue is about
                // what sits on the lock screen, not how each part is set up.
                EditPanelRow {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    symbol: "settings"
                    title: Translation.tr("All lock screen settings")
                    subtitle: Translation.tr("Leaves Edit Mode")
                    trailingKind: "chevron"
                    onActivated: GlobalStates.openSettingsFromEditMode("lockScreen")
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 8
                }
            }
        }
    }

    // The Always On Display: which clock it draws, and how it behaves. Written
    // straight to config like the lock's switches: preferences, not layout edits.
    Component {
        id: aodPage

        EditAodPage {}
    }

    // The drag ghost: the row's name carried under the pointer, parented
    // outside the reveal so it is not clipped at the panel's edge.
    Rectangle {
        id: ghost
        parent: root.ghostParent ?? root
        visible: root.dragMetadata !== null
        z: 100
        width: ghostRow.implicitWidth + 24
        height: 40
        radius: Appearance.rounding.full
        color: Appearance.m3colors.m3surfaceContainer

        RowLayout {
            id: ghostRow
            anchors.centerIn: parent
            spacing: 8
            MaterialSymbol {
                text: root.dragMetadata?.icon ?? "widgets"
                iconSize: 20
                color: Appearance.colors.colOnSurface
            }
            StyledText {
                text: root.dragMetadata?.name ?? ""
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurface
            }
        }
    }
}
