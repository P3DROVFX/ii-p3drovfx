pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "DashboardLogic.js" as Logic

/**
 * Root of the Dashboard section: its top bar, the page stack (the home page
 * kept, one sub-page alive at a time) and one side sheet that pushes the page.
 * With `life` it is the Life section instead: People & dates and Wellbeing as
 * two views of the same level, switched from the top bar.
 *
 * Pages and sheets load by URL, so this module never imports its children and
 * they can import it (DashboardStyle) without an import cycle.
 */
FocusScope {
    id: host

    // Set by apps/calendar.qml.
    property bool life: false
    property bool active: false
    property real centerWidth: 0
    property real topInset: DashboardStyle.pagePaddingTop
    property bool showShortcutHints: false

    // calendar.qml acts on these: section switch, event open/create, quit.
    signal closeRequested()
    signal calendarRequested(string action, var payload)

    readonly property alias nav: nav
    readonly property alias dash: dataModel
    readonly property alias menu: menu
    readonly property alias filePicker: filePicker
    readonly property alias topBar: topBar

    // ── Clock: minute ticks only while the section is on screen ─────────
    property date now: new Date()
    readonly property bool ticking: host.active && host.visible && (Window.window?.active ?? true)
    onTickingChanged: {
        if (host.ticking)
            host.now = new Date();
    }

    Timer {
        id: minuteTimer
        running: host.ticking
        repeat: false
        interval: Math.max(1000, 60000 - (Date.now() % 60000) + 50)
        onTriggered: {
            host.now = new Date();
            minuteTimer.interval = Math.max(1000, 60000 - (Date.now() % 60000) + 50);
            minuteTimer.restart();
        }
    }

    DashboardNav {
        id: nav
        flat: host.life
        pages: host.life ? ["dates", "wellbeing"] : ["overview", "tasks", "habits", "space"]
        onPageChanged: host.pageSwitch()
        onParamsChanged: if (host.shownPage === nav.page) host.pageSwitch()
    }

    DashboardData {
        id: dataModel
        syncsLinks: !host.life
        now: host.now
    }

    Component.onCompleted: {
        StudyService.activate();
    }

    // ── Layout widths ───────────────────────────────────────────────────
    readonly property real sheetWidth: host.width - DashboardStyle.pagePadding * 2 < DashboardStyle.narrowMin + DashboardStyle.sheetMin
        ? host.width - DashboardStyle.pagePadding * 2
        : Math.max(DashboardStyle.sheetMin, Math.min(DashboardStyle.sheetMax, Math.round(host.width * 0.28)))
    readonly property bool sheetFullWidth: host.sheetWidth >= host.width - DashboardStyle.pagePadding * 2
    // The width the page has once the sheet has settled: layouts change on
    // this, never on the width that is animating.
    readonly property real settledWidth: Math.max(0, host.width - DashboardStyle.pagePadding * 2
        - (host.sheetOpen && !host.sheetFullWidth ? host.sheetWidth + DashboardStyle.gap : 0))
    readonly property bool compactSearch: host.width < DashboardStyle.searchFieldMin

    // ── Pages ───────────────────────────────────────────────────────────
    readonly property var pageUrls: ({
        overview: Qt.resolvedUrl("pages/OverviewPage.qml"),
        tasks: Qt.resolvedUrl("pages/TasksPage.qml"),
        habits: Qt.resolvedUrl("pages/HabitsPage.qml"),
        dates: Qt.resolvedUrl("pages/DatesPage.qml"),
        wellbeing: Qt.resolvedUrl("pages/WellbeingPage.qml"),
        schedule: Qt.resolvedUrl("spaces/ScheduleSheet.qml"),
        space: Qt.resolvedUrl("pages/SpacePage.qml")
    })
    property string shownPage: nav.home
    property var shownParams: ({})
    readonly property Item currentPage: host.shownPage === nav.home ? homeLoader.item : pageLoader.item
    // Pages opened once this session: the staggered entrance plays only the first time.
    property var visitedPages: ({})

    function openPage(page, params): void {
        host.closeSheet();
        nav.open(page, params ?? {});
    }

    function back(): bool {
        if (!nav.canGoBack)
            return false;
        host.closeSheet();
        return nav.back();
    }

    function pageSwitch(): void {
        if (nav.page === host.shownPage && JSON.stringify(nav.params) === JSON.stringify(host.shownParams)) {
            return;
        }
        if (nav.page === host.shownPage) {
            // Same page, new params (another space): reload in place.
            host.shownParams = nav.params;
            if (host.shownPage === nav.home)
                homeLoader.item.params = host.shownParams;
            else
                pageLoader.setSource(host.pageUrls[host.shownPage], { host: host, params: host.shownParams });
            return;
        }
        pageEnter.stop();
        if (DashboardStyle.reducedMotion || !host.visible) {
            host.commitPage();
            return;
        }
        pageExit.restart();
    }

    function commitPage(): void {
        host.shownPage = nav.page;
        host.shownParams = nav.params;
        if (host.shownPage === nav.home) {
            pageLoader.source = "";
            homeLoader.item.params = host.shownParams;
        } else {
            pageLoader.setSource(host.pageUrls[host.shownPage], { host: host, params: host.shownParams });
        }
        pageStack.offset = DashboardStyle.reducedMotion ? 0 : DashboardStyle.pageOffset * nav.direction;
        pageEnter.restart();
    }

    SequentialAnimation {
        id: pageExit
        NumberAnimation {
            target: pageStack
            property: "opacity"
            to: 0
            duration: DashboardStyle.motionExit.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        }
        ScriptAction {
            script: host.commitPage()
        }
    }

    ParallelAnimation {
        id: pageEnter
        NumberAnimation {
            target: pageStack
            property: "opacity"
            to: 1
            duration: DashboardStyle.reducedMotion ? DashboardStyle.motionFast.duration : DashboardStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
        NumberAnimation {
            target: pageStack
            property: "offset"
            to: 0
            duration: DashboardStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
    }

    // ── Sheet ───────────────────────────────────────────────────────────
    // One sheet at a time; another one crossfades in. The link picker stacks on
    // top of the sheet that called it and hands control back on close.
    readonly property var sheetUrls: ({
        session: Qt.resolvedUrl("spaces/SessionSheet.qml"),
        task: Qt.resolvedUrl("tasks/TaskSheet.qml"),
        board: Qt.resolvedUrl("tasks/BoardSheet.qml"),
        habit: Qt.resolvedUrl("habits/HabitSheet.qml"),
        date: Qt.resolvedUrl("dates/DateSheet.qml"),
        schedule: Qt.resolvedUrl("spaces/ScheduleSheet.qml"),
        space: Qt.resolvedUrl("spaces/SpaceSheet.qml"),
        linkPicker: Qt.resolvedUrl("links/LinkPickerSheet.qml")
    })
    property string sheetKind: ""
    property var sheetProps: ({})
    property bool pickerOpen: false
    readonly property bool sheetOpen: host.sheetKind.length > 0 || host.pickerOpen
    readonly property Item sheetItem: sheetLoader.item
    readonly property Item pickerItem: pickerLoader.item
    property string _pendingKind: ""
    property var _pendingProps: ({})

    function scheduleEvent(fields, origin): void {
        const existing = origin.existing;
        const modeIds = origin.draftModes;
        const finish = reply => {
            if (reply?.ok) {
                if (modeIds.length || existing)
                    StudyService.updateEvent("uid:" + fields.uid, { modeIds });
                if (!existing) {
                    StudyService.mergeEventLinks("uid:" + fields.uid, fields.links);
                } else if (!fields.links.some(ref => ref.type === "focus")) {
                    const event = { type: "event", id: "uid:" + fields.uid };
                    for (const ref of StudyService.linksOfType(event, "focus"))
                        StudyService.unlink(event, ref);
                }
                CalendarService.notifyShellReload();
                if (origin && host.sheetItem === origin)
                    host.closeSheet();
                host.toast(existing ? Translation.tr("Event updated") : Translation.tr("Event created"), null, "event");
            } else {
                const error = reply?.error || Translation.tr("Could not create the event");
                if (origin && host.sheetItem === origin) {
                    origin.saving = false;
                    origin.error = error;
                } else {
                    host.toast(error, null, "error");
                }
            }
        };
        if (existing) {
            CalendarService.saveEventFields(existing, { summary: fields.summary, start: fields.start, end: fields.end }, "all", finish);
        } else {
            CalendarService.createEventFields(CalendarService.defaultCalendar, fields, finish);
        }
    }

    function openSheet(kind: string, props): void {
        if (!host.sheetUrls[kind])
            return;
        if (kind === "linkPicker") {
            host.openLinkPicker(props ?? {});
            return;
        }
        host.pickerOpen = false;
        const next = Object.assign({ host: host }, props ?? {});
        if (host.sheetKind.length === 0 || DashboardStyle.reducedMotion) {
            host.sheetKind = kind;
            host.sheetProps = next;
            sheetLoader.setSource(host.sheetUrls[kind], next);
            sheetLoader.opacity = 1;
            return;
        }
        host._pendingKind = kind;
        host._pendingProps = next;
        sheetSwap.restart();
    }

    // A remote provider answered with the real id of a task created here:
    // the open sheet (and the row it selects) follow it.
    Connections {
        target: Todo
        function onIdRemapped(oldId, newId) {
            if (["task", "schedule"].includes(host.sheetKind) && String(host.sheetProps.taskId ?? "") === oldId) {
                host.sheetProps = Object.assign({}, host.sheetProps, { taskId: newId });
                if (host.sheetItem)
                    host.sheetItem.taskId = newId;
            }
        }
    }

    function openLinkPicker(props): void {
        pickerLoader.setSource(host.sheetUrls.linkPicker, Object.assign({ host: host }, props ?? {}));
        host.pickerOpen = true;
    }

    function closeLinkPicker(): void {
        host.pickerOpen = false;
        pickerClear.restart();
        if (host.sheetKind.length === 0)
            host.topBar.searchText = "";
    }

    function closeSheet(): void {
        host.pickerOpen = false;
        host.sheetKind = "";
        host.topBar.searchText = "";
        sheetClear.restart();
        pickerClear.restart();
    }

    SequentialAnimation {
        id: sheetSwap
        NumberAnimation {
            target: sheetLoader
            property: "opacity"
            to: 0
            duration: DashboardStyle.motionFast.duration / 2
        }
        ScriptAction {
            script: {
                host.sheetKind = host._pendingKind;
                host.sheetProps = host._pendingProps;
                sheetLoader.setSource(host.sheetUrls[host._pendingKind], host._pendingProps);
            }
        }
        NumberAnimation {
            target: sheetLoader
            property: "opacity"
            to: 1
            duration: DashboardStyle.motionFast.duration
        }
    }

    // Drop the sheet's tree once it has slid away.
    Timer {
        id: sheetClear
        interval: DashboardStyle.motionMove.duration + 60
        onTriggered: {
            if (host.sheetKind.length === 0)
                sheetLoader.source = "";
        }
    }

    Timer {
        id: pickerClear
        interval: DashboardStyle.motionMove.duration + 60
        onTriggered: {
            if (!host.pickerOpen)
                pickerLoader.source = "";
        }
    }

    // ── Creation ────────────────────────────────────────────────────────
    function addMenuGroups(): var {
        return [[
            { icon: "add_task", label: Translation.tr("New task"), onClick: () => host.openSheet("task", { mode: "new" }) },
            { icon: "event", label: Translation.tr("New event"), onClick: () => host.calendarRequested("createEvent", { date: host.now }) },
            { icon: "local_fire_department", label: Translation.tr("New habit"), onClick: () => host.openSheet("habit", { mode: "new" }) },
            { icon: "auto_stories", label: Translation.tr("New space"), onClick: () => host.openSheet("space", { mode: "new" }) },
            { icon: "view_kanban", label: Translation.tr("New board"), onClick: () => host.openSheet("board", { mode: "new" }) }
        ]];
    }

    // Ctrl+N and the + button: the page's own default, or the menu.
    function createDefault(fromButton: bool): void {
        const page = host.currentPage;
        if (page && typeof page.createDefault === "function" && page.createDefault(fromButton))
            return;
        if (nav.page === "wellbeing")
            return;
        if (host.life)
            host.openSheet("date", { mode: "new" });
        else if (fromButton)
            menu.openAtItem(topBar.addButton, host.addMenuGroups(), { align: "right", width: 240 });
        else
            host.openSheet("task", { mode: "new" });
    }

    // ── Links into this app ─────────────────────────────────────────────
    function openTask(taskId: string): void {
        if (nav.page !== "tasks")
            host.openPage("tasks", {});
        host.openSheet("task", { taskId: taskId });
    }

    Connections {
        target: LinkOpener
        enabled: host.active && !host.life
        function onInternalRequested(ref) {
            if (ref.type === "event") {
                const event = LinkResolver.eventFor(ref.id);
                if (event)
                    host.calendarRequested("openEvent", { event: event });
            } else if (ref.type === "task") {
                host.openTask(ref.id);
            } else if (ref.type === "habit") {
                host.openPage("habits", { habitId: ref.id });
            } else if (ref.type === "space") {
                host.openPage("space", { spaceId: ref.id });
            }
        }
    }

    // ── Pickers (the only modal pieces) ─────────────────────────────────
    property var _dateCallback: null
    property var _timeCallback: null

    function pickDate(date, title: string, callback): void {
        host._dateCallback = callback;
        datePicker.open(date instanceof Date ? date : new Date(), title);
    }

    function pickTime(hour: int, minute: int, title: string, callback): void {
        host._timeCallback = callback;
        timePicker.open(hour, minute, title);
    }

    // ⋯ of a task row: open, move, delete.
    function taskMenu(task, item): void {
        const statuses = dataModel.statuses.filter(status => status !== task.status).map(status => ({
            icon: "arrow_forward", label: Translation.tr("Move to %1").arg(dataModel.columnName(dataModel.board, status)),
            onClick: () => dataModel.moveTask(task.id, status, -1)
        }));
        menu.openAtItem(item, [
            [{ icon: "open_in_new", label: Translation.tr("Open"), onClick: () => host.openSheet("task", { taskId: task.id }) },
             { icon: "add_link", label: Translation.tr("Link item…"), onClick: () => host.openLinkPicker({ source: { type: "task", id: task.id }, sourceTitle: task.content }) }],
            statuses,
            [{ icon: "delete", label: Translation.tr("Delete"), danger: true, onClick: () => host.deleteTask(task.id) }]
        ], { align: "right", width: 240 });
    }

    function deleteTask(taskId: string): void {
        const task = dataModel.task(taskId);
        if (!task)
            return;
        if (host.sheetKind === "task" && String(host.sheetProps.taskId ?? "") === taskId)
            host.closeSheet();
        dataModel.deleteTask(taskId);
        host.toast(Translation.tr("Task deleted"), null, "delete");
    }

    // ── Focus ───────────────────────────────────────────────────────────
    // A focus session sized to `minutes` with the user's pomodoro lengths,
    // then the Clock on its pomodoro tab.
    // A pomodoro already running: the first press arms "Replace current
    // focus?" on the button for 4 s, the second replaces it.
    property string pendingFocus: ""

    Timer {
        id: pendingFocusTimer
        interval: 4000
        onTriggered: host.pendingFocus = ""
    }

    function startFocus(label: string, minutes: int, link): void {
        if (TimerService.pomodoroRunning && host.pendingFocus !== label) {
            host.pendingFocus = label;
            pendingFocusTimer.restart();
            host.toast(Translation.tr("A focus is running · press again to replace it"), null, "timer");
            return;
        }
        host.pendingFocus = "";
        const plan = Logic.focusPlan(minutes, TimerService.focusTime, TimerService.breakTime);
        TimerService.startFocusSession(label, plan.focusMin * 60, plan.breakMin * 60, plan.cycles, link ?? null);
        LinkOpener.ipc("clock", "openTab", ["pomodoro"]);
        host.toast(Translation.tr("Focus started · %1").arg(label), null, "timer");
    }

    // ── Toast ───────────────────────────────────────────────────────────
    function toast(text: string, undoFn, icon): void {
        snackbar.toast = { id: Date.now(), text: text, icon: icon ?? "check_circle", undoLabel: undoFn ? Translation.tr("Undo") : "", undoFn: undoFn ?? null };
        toastTimer.restart();
    }

    Timer {
        id: toastTimer
        interval: 6000
        onTriggered: snackbar.toast = null
    }

    // ── Keys ────────────────────────────────────────────────────────────
    function textFieldFocused(): bool {
        const item = host.Window.window?.activeFocusItem ?? null;
        return !!item && (item instanceof TextInput || item instanceof TextEdit);
    }

    function handleEscape(): bool {
        if (datePicker.opened) {
            datePicker.dismiss();
            return true;
        }
        if (timePicker.opened) {
            timePicker.dismiss();
            return true;
        }
        if (menu.opened) {
            menu.close();
            return true;
        }
        if (host.pickerOpen) {
            if (host.pickerItem && typeof host.pickerItem.handleEscape === "function" && host.pickerItem.handleEscape())
                return true;
            host.closeLinkPicker();
            return true;
        }
        if (host.sheetKind.length > 0) {
            if (host.sheetItem && typeof host.sheetItem.handleEscape === "function" && host.sheetItem.handleEscape())
                return true;
            host.closeSheet();
            return true;
        }
        if (host.currentPage && typeof host.currentPage.handleEscape === "function" && host.currentPage.handleEscape())
            return true;
        return host.back();
    }

    function handleKey(event): bool {
        const ctrl = event.modifiers === Qt.ControlModifier;
        if (event.key === Qt.Key_Escape)
            return host.handleEscape();
        if (ctrl && event.key === Qt.Key_K && !host.life) {
            topBar.focusSearch();
            return true;
        }
        // The next view, as in the calendar.
        if (ctrl && event.key === Qt.Key_V && host.life && !host.textFieldFocused()) {
            host.openPage(nav.page === "dates" ? "wellbeing" : "dates", {});
            return true;
        }
        if (ctrl && event.key === Qt.Key_N) {
            host.createDefault(false);
            return true;
        }
        if (event.modifiers === Qt.AltModifier && event.key === Qt.Key_Left)
            return host.back();
        if (event.key === Qt.Key_Backspace && event.modifiers === Qt.NoModifier && !host.textFieldFocused())
            return host.back();
        if (host.currentPage && typeof host.currentPage.handleKey === "function")
            return host.currentPage.handleKey(event);
        return false;
    }

    // ── Search (top bar) ────────────────────────────────────────────────
    function search(text: string): void {
        if (host.pickerOpen && host.pickerItem?.mode === "search") {
            host.pickerItem.query = text;
            return;
        }
        host.openLinkPicker({ mode: "search", query: text });
    }

    // ── Tree ────────────────────────────────────────────────────────────
    DashboardTopBar {
        id: topBar
        anchors.top: parent.top
        anchors.topMargin: host.topInset
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: DashboardStyle.pagePadding
        anchors.rightMargin: DashboardStyle.pagePadding
        centerWidth: host.centerWidth
        compactSearch: host.compactSearch
        showShortcutHints: host.showShortcutHints
        title: host.currentPage?.pageTitle ?? Translation.tr("Dashboard")
        subtitle: host.currentPage?.pageSubtitle ?? ""
        showBack: !host.life && host.shownPage !== nav.home
        showSearch: !host.life
        showAdd: nav.page !== "wellbeing"
        views: host.life ? [
            { id: "dates", icon: "cake", name: Translation.tr("People & dates") },
            { id: "wellbeing", icon: "spa", name: Translation.tr("Wellbeing") }
        ] : []
        currentView: nav.page
        onViewRequested: view => host.openPage(view, {})
        onBackRequested: host.back()
        onSearchActivated: text => host.search(text)
        onSearchCleared: {
            if (host.pickerOpen && host.pickerItem?.mode === "search")
                host.closeLinkPicker();
        }
        onAddRequested: host.createDefault(true)
        onCloseRequested: host.closeRequested()
    }

    RowLayout {
        id: body
        anchors.top: topBar.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: DashboardStyle.pagePadding
        anchors.rightMargin: DashboardStyle.pagePadding
        anchors.bottomMargin: DashboardStyle.pagePadding
        // The gap before the sheet travels inside the slot, so a closed sheet
        // takes no room at all.
        spacing: 0

        Item {
            id: pageStack
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !(host.sheetOpen && host.sheetFullWidth)
            property real offset: 0
            transform: Translate {
                x: pageStack.offset
            }

            Loader {
                id: homeLoader
                anchors.fill: parent
                active: host.active || homeLoader.status === Loader.Ready
                visible: host.shownPage === nav.home
                Component.onCompleted: homeLoader.setSource(host.pageUrls[nav.home], { host: host, params: {} })
            }

            Loader {
                id: pageLoader
                anchors.fill: parent
                visible: host.shownPage !== nav.home
            }
        }

        M3ESideSheetSlot {
            id: sheetSlot
            open: host.sheetOpen
            sheetWidth: host.sheetWidth + (host.sheetFullWidth ? 0 : DashboardStyle.gap)
            layoutGap: 0

            Rectangle {
                x: host.sheetFullWidth ? 0 : DashboardStyle.gap
                width: host.sheetWidth
                height: parent.height
                radius: DashboardStyle.radiusCard
                color: DashboardStyle.hi

                Loader {
                    id: sheetLoader
                    anchors.fill: parent
                    visible: !host.pickerOpen
                    focus: !host.pickerOpen
                }

                Loader {
                    id: pickerLoader
                    anchors.fill: parent
                    visible: host.pickerOpen
                    focus: host.pickerOpen
                }
            }
        }
    }

    PortalPicker {
        id: filePicker
    }

    M3EGroupedMenu {
        id: menu
        // Menus open over the side sheet (surfaceContainerHigh) and cards: one step up.
        surfaceColor: Appearance.m3colors.m3surfaceContainerHighest
    }

    DeferredDatePicker {
        id: datePicker
        anchors.fill: parent
        z: 120
        showShortcutHints: host.showShortcutHints
        onAccepted: pickedDate => {
            const callback = host._dateCallback;
            host._dateCallback = null;
            if (callback)
                callback(pickedDate);
        }
    }

    DeferredTimePicker {
        id: timePicker
        anchors.fill: parent
        z: 120
        showShortcutHints: host.showShortcutHints
        onAccepted: (pickedHour, pickedMinute) => {
            const callback = host._timeCallback;
            host._timeCallback = null;
            if (callback)
                callback(pickedHour, pickedMinute);
        }
    }

    M3ESnackbar {
        id: snackbar
        onDismissed: {
            snackbar.toast = null;
            toastTimer.stop();
        }
    }
}
