//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Calendar: standalone shell app ported from CheatsheetTimetable.
// Runs in its own process so the shell keeps zero retained RAM after it closes:
//   qs -p ~/.config/quickshell/ii/apps/calendar.qml [ipc call calendar open [mode]]
// Imports resolve against apps/ (slim Appearance/Config/GlobalStates/CalendarService; see apps/README.md).

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Controls.Material
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard.components
// The dashboard loads its pages and sheets by URL; these imports are what make
// Quickshell's scanner register their modules (a URL is never scanned).
import qs.calendar.dashboard.pages
import qs.calendar.dashboard.overview
import qs.calendar.dashboard.tasks
import qs.calendar.dashboard.habits
import qs.calendar.dashboard.dates
import qs.calendar.dashboard.wellbeing
import qs.calendar.dashboard.spaces
import qs.filemanager
import qs.filemanager.views as FileViews
import qs.calendar.dashboard.links
import "./calendar"
import "./calendar/settings"

ApplicationWindow {
    id: root
    visible: true
    // Matches Cheatsheet's default screen-relative footprint (~90% x 80%, capped for ultrawide).
    width: Math.min(1820, Math.round((Screen.width || 1920) * 0.90))
    height: Math.min(960, Math.round((Screen.height || 1080) * 0.80))
    minimumWidth: 960
    minimumHeight: 620
    title: "Calendar"
    color: Appearance.windowColor(Config.options?.appearance?.transparency?.enable ? Appearance.colors.colLayer0 : Appearance.m3colors.m3background)

    property bool quitAfterSave: false

    function requestQuit(): void {
        if (CalendarService.mutationsBusy) {
            root.quitAfterSave = true;
            return;
        }
        Qt.quit();
    }

    onClosing: event => {
        event.accepted = false;
        root.requestQuit();
    }

    readonly property int contentInset: 16
    readonly property var supportedModes: ["threeDay", "week", "month"]

    property string sessionMode: ""
    readonly property string persistedMode: root.supportedModes.includes(root.sessionMode)
        ? root.sessionMode
        : root.compatibleMode(Persistent.calendarView || Persistent.states.cheatsheet.timetableView)
    property string requestedMode: "week"
    property string activeMode: "week"
    property bool viewInitialised: false
    property bool settingsOpen: false
    property bool authBannerDismissed: false
    property bool ctrlPressed: false
    readonly property bool hintsVisible: root.ctrlPressed && root.active

    readonly property var activeViewItem: root.activeMode === "month" ? monthViewLoader.item : weekViewLoader.item
    readonly property bool activeViewReady: root.activeViewItem?.initialLoadComplete ?? false
    readonly property bool sportsRequested: Config.options?.calendar?.timetable?.sportsEvents ?? false
    property bool sportsSubscriberAcquired: false

    // ── Sections: Calendar | Dashboard | Life ──────────────────────────────────
    // `section` is the one asked for; `shownSection` the one on screen while the
    // outgoing one fades out (same depth motion as the view switch).
    property string section: "calendar"
    property string shownSection: "calendar"
    property bool dashboardVisited: false
    property bool lifeVisited: false
    property real sectionProgress: 1
    // A page request that arrived before its section was built.
    property var pendingDashboardRequest: null
    readonly property Item dashboardHost: dashboardLoader.item
    // People & dates and Wellbeing: the same host, as a section of its own.
    readonly property Item lifeHost: lifeLoader.item
    readonly property var lifePages: ["dates", "wellbeing"]
    // The tabs sit on the calendar top bar's centre line in every section.
    readonly property real tabsCenterY: 16 + topBar.height / 2

    // The host of a section, null for the calendar.
    function hostOf(section: string): Item {
        return section === "dashboard" ? root.dashboardHost : section === "life" ? root.lifeHost : null;
    }

    function setSection(next: string, persist = true): void {
        const target = Persistent.calendarSections.includes(next) ? next : "calendar";
        if (target === "dashboard")
            root.dashboardVisited = true;
        else if (target === "life")
            root.lifeVisited = true;
        if (persist && Persistent.calendarSection !== target)
            Persistent.setCalendarSection(target);
        if (target === root.section)
            return;
        root.section = target;
        if (target !== "calendar")
            root.settingsOpen = false;
        sectionEnter.stop();
        if (Appearance.reducedMotion || !root.visible) {
            root.commitSection();
            return;
        }
        sectionExit.restart();
    }

    function commitSection(): void {
        root.shownSection = root.section;
        sectionEnter.restart();
        (root.hostOf(root.shownSection) ?? rootHost).forceActiveFocus();
    }

    // IPC and notifications: open a page of the Dashboard or of Life (with an
    // item) from outside.
    function openDashboardTarget(page: string, params): void {
        const section = root.lifePages.includes(page) ? "life" : "dashboard";
        root.setSection(section);
        if (!root.hostOf(section)) {
            root.pendingDashboardRequest = { page: page, params: params ?? {} };
            return;
        }
        root.applyDashboardRequest({ page: page, params: params ?? {} });
    }

    function applyDashboardRequest(request): void {
        const host = root.hostOf(root.lifePages.includes(request?.page) ? "life" : "dashboard");
        if (!host || !request)
            return;
        host.closeSheet();
        host.nav.reset(request.page, request.params);
        if (request.params?.taskId)
            Qt.callLater(() => host.openSheet("task", { taskId: request.params.taskId }));
        else if (request.params?.newDay)
            Qt.callLater(() => host.openSheet("date", { mode: "new", day: request.params.newDay }));
        else if (request.params?.editDate)
            Qt.callLater(() => host.openSheet("date", { mode: "edit", dateId: request.params.dateId }));
    }

    // A date's chip in the month, the week or the day rail.
    Connections {
        target: LinkOpener
        function onDateRequested(request) {
            root.openDashboardTarget("dates", request.day ? { newDay: request.day } : { dateId: request.id, editDate: true });
        }
    }

    function attachHost(host: Item, section: string): void {
        host.active = Qt.binding(() => root.shownSection === section);
        host.centerWidth = Qt.binding(() => sectionTabs.width);
        host.topInset = Qt.binding(() => Math.max(0, root.tabsCenterY - 32));
        host.showShortcutHints = Qt.binding(() => root.hintsVisible);
        host.closeRequested.connect(root.requestQuit);
        host.calendarRequested.connect(root.handleDashboardRequest);
        if (root.pendingDashboardRequest) {
            const request = root.pendingDashboardRequest;
            root.pendingDashboardRequest = null;
            root.applyDashboardRequest(request);
        }
        if (root.shownSection === section)
            host.forceActiveFocus();
    }

    // The other sections ask the calendar for things it owns.
    function handleDashboardRequest(action: string, payload): void {
        if (action === "createEvent") {
            root.setSection("calendar");
            const date = payload?.date instanceof Date ? payload.date : new Date();
            Qt.callLater(() => {
                const view = root.activeViewItem;
                if (!view)
                    return;
                if (typeof view.startCreate === "function")
                    view.startCreate(date);
                else if (typeof view.requestCreate === "function")
                    view.requestCreate(date);
            });
        } else if (action === "openEvent") {
            root.setSection("calendar");
            const event = payload?.event;
            if (!event)
                return;
            Qt.callLater(() => {
                const view = root.activeViewItem;
                if (view && typeof view.openEvent === "function")
                    view.openEvent(event);
                else if (view && typeof view.requestOpen === "function")
                    view.requestOpen(event);
            });
        } else if (action === "openDate") {
            root.setSection("calendar");
            root.navigateToDate(String(payload?.date ?? ""));
        } else if (action === "openSettings") {
            root.setSection("calendar");
            root.settingsOpen = true;
        }
    }

    NumberAnimation {
        id: sectionExit
        target: root
        property: "sectionProgress"
        to: 0
        duration: Appearance.animation.elementMoveExit.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        onFinished: root.commitSection()
    }

    NumberAnimation {
        id: sectionEnter
        target: root
        property: "sectionProgress"
        to: 1
        duration: Appearance.reducedMotion ? Appearance.animation.elementMoveFast.duration : Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
    }
    property bool sportsReady: false

    onActiveChanged: {
        if (!root.active)
            root.ctrlPressed = false;
    }

    onPersistedModeChanged: root.adoptPersistedMode()
    onSessionModeChanged: root.adoptPersistedMode()

    function compatibleMode(mode: string): string {
        return mode === "day" ? "threeDay" : mode;
    }

    function dismissGoogleBanner(): void {
        root.authBannerDismissed = true;
    }

    function setMode(mode: string): void {
        mode = root.compatibleMode(mode);
        if (!root.supportedModes.includes(mode))
            return;
        if (root.sessionMode === mode && root.requestedMode === mode)
            return;
        root.sessionMode = mode;
        root.requestedMode = mode;
        Persistent.setCalendarView(mode);
        if (!root.viewInitialised) {
            root.activeMode = mode;
        } else if (root.requestedMode !== root.activeMode) {
            revealWatchdog.stop();
            fadeInAnim.stop();
            fadeOutAnim.restart();
        }
    }

    function adoptPersistedMode(): void {
        if (!root.supportedModes.includes(root.persistedMode))
            return;
        if (root.requestedMode === root.persistedMode)
            return;
        root.requestedMode = root.persistedMode;
    }

    function navigateToDate(dateStr: string): void {
        const text = String(dateStr ?? "").trim();
        if (!/^\d{4}-\d{2}-\d{2}$/.test(text))
            return;
        GlobalStates.timetableRequestedDate = text;
        GlobalStates.timetableNavigationRequest++;
        root.setMode("month");
    }

    // One process for every window: the launcher reuses the running instance via IPC.
    IpcHandler {
        target: "calendar"
        function open(mode: string): void {
            const clean = String(mode ?? "").trim();
            const requested = root.compatibleMode(clean);
            if (clean === "dashboard") {
                root.openDashboardTarget("overview", {});
            } else if (clean === "life") {
                root.setSection("life");
            } else if (requested.length > 0 && root.supportedModes.includes(requested)) {
                root.settingsOpen = false;
                root.setSection("calendar");
                root.setMode(requested);
            }
            root.raise();
            root.requestActivate();
        }
        function openDate(date: string): void {
            root.settingsOpen = false;
            root.setSection("calendar");
            root.navigateToDate(date);
            root.raise();
            root.requestActivate();
        }
        function openDashboard(page: string): void {
            const clean = String(page ?? "").trim();
            root.openDashboardTarget(["tasks", "habits", "dates", "wellbeing"].includes(clean) ? clean : "overview", {});
            root.raise();
            root.requestActivate();
        }
        function openDates(id: string): void {
            const clean = String(id ?? "").trim();
            root.openDashboardTarget("dates", clean.length > 0 ? { dateId: clean } : {});
            root.raise();
            root.requestActivate();
        }
        function openSpace(id: string): void {
            root.openDashboardTarget("space", { spaceId: String(id ?? "") });
            root.raise();
            root.requestActivate();
        }
        function openTask(id: string): void {
            root.openDashboardTarget("tasks", { view: "board", taskId: String(id ?? "") });
            root.raise();
            root.requestActivate();
        }
        function openHabit(id: string): void {
            root.openDashboardTarget("habits", { habitId: String(id ?? "") });
            root.raise();
            root.requestActivate();
        }
        function onGoogleAuthComplete(): void {
            CalendarService.onGoogleAuthComplete();
        }
        function reload(): void {
            CalendarService.loadEvents();
        }
        function quit(): void {
            root.requestQuit();
        }
    }

    Component.onCompleted: {
        Persistent.activateCalendarPreferences();
        CalendarService.activate();
        const initialDate = String(Quickshell.env("II_CALENDAR_INITIAL_DATE") ?? "").trim();
        const rawInitialMode = String(Quickshell.env("II_CALENDAR_INITIAL_MODE") ?? "").trim();
        const initialMode = root.compatibleMode(rawInitialMode);
        // II_CALENDAR_DASHBOARD="space:<id>" | "task:<id>" | "habit:<id>" | "<page>"
        const dashboardTarget = String(Quickshell.env("II_CALENDAR_DASHBOARD") ?? "").trim();
        if (/^\d{4}-\d{2}-\d{2}$/.test(initialDate)) {
            GlobalStates.timetableRequestedDate = initialDate;
            GlobalStates.timetableNavigationRequest++;
            root.sessionMode = "month";
            root.requestedMode = "month";
            root.activeMode = "month";
        } else if (root.supportedModes.includes(initialMode)) {
            root.sessionMode = initialMode;
            root.requestedMode = initialMode;
            root.activeMode = initialMode;
        } else {
            root.adoptPersistedMode();
            root.activeMode = root.requestedMode;
        }
        if (dashboardTarget.length > 0) {
            const colon = dashboardTarget.indexOf(":");
            const kind = colon > 0 ? dashboardTarget.slice(0, colon) : dashboardTarget;
            const id = colon > 0 ? dashboardTarget.slice(colon + 1) : "";
            if (kind === "space")
                root.openDashboardTarget("space", { spaceId: id });
            else if (kind === "dates")
                root.openDashboardTarget("dates", id ? { dateId: id } : {});
            else if (kind === "task")
                root.openDashboardTarget("tasks", { view: "board", taskId: id });
            else if (kind === "habit")
                root.openDashboardTarget("habits", { habitId: id });
            else
                root.openDashboardTarget(kind, {});
        } else if (["dashboard", "life"].includes(rawInitialMode)) {
            root.setSection(rawInitialMode, false);
        } else if (!/^\d{4}-\d{2}-\d{2}$/.test(initialDate) && !root.supportedModes.includes(initialMode)) {
            root.setSection(Persistent.calendarSection, false);
        }
        root.shownSection = root.section;
        root.sectionProgress = 1;
    }

    Connections {
        target: CalendarService
        function onMutationsBusyChanged() {
            if (root.quitAfterSave && !CalendarService.mutationsBusy)
                Qt.callLater(root.requestQuit);
        }
        function onGoogleSyncSucceeded() {
            root.authBannerDismissed = false;
        }
    }

    onActiveViewReadyChanged: {
        if (!root.activeViewReady)
            return;
        GoogleCalendarService.refreshColors();
    }

    // Mode switch depth animation (exact match to CheatsheetTimetable).
    property bool awaitingViewReveal: false
    readonly property Loader activeViewLoader: root.activeMode === "month" ? monthViewLoader : weekViewLoader

    onRequestedModeChanged: {
        if (root.requestedMode === root.activeMode)
            return;
        if (!root.viewInitialised) {
            root.activeMode = root.requestedMode;
            return;
        }
        revealWatchdog.stop();
        fadeInAnim.stop();
        fadeOutAnim.restart();
    }

    function handleViewLoaded(): void {
        root.viewInitialised = true;
        root.revealActiveView();
    }

    function commitModeSwap(): void {
        root.activeMode = root.requestedMode;
        if (root.activeViewLoader.status === Loader.Ready) {
            root.awaitingViewReveal = false;
            fadeInAnim.start();
            return;
        }
        root.awaitingViewReveal = true;
        revealWatchdog.restart();
    }

    function revealActiveView(): void {
        if (!root.awaitingViewReveal)
            return;
        root.awaitingViewReveal = false;
        revealWatchdog.stop();
        fadeInAnim.start();
    }

    NumberAnimation {
        id: fadeOutAnim
        target: viewHost
        property: "switchProgress"
        to: 0
        duration: Appearance.animation.elementMoveExit.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        onFinished: root.commitModeSwap()
    }

    NumberAnimation {
        id: fadeInAnim
        target: viewHost
        property: "switchProgress"
        to: 1
        duration: Appearance.animation.elementMoveEnter.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
    }

    Timer {
        id: revealWatchdog
        interval: 900
        repeat: false
        onTriggered: root.revealActiveView()
    }

    function handleKey(event): bool {
        root.ctrlPressed = event.key === Qt.Key_Control || !!(event.modifiers & Qt.ControlModifier);

        if (event.modifiers === Qt.ControlModifier && !event.isAutoRepeat) {
            if (event.key === Qt.Key_1) {
                root.setSection("calendar");
                return true;
            }
            if (event.key === Qt.Key_2) {
                root.setSection("dashboard");
                return true;
            }
            if (event.key === Qt.Key_3) {
                root.setSection("life");
                return true;
            }
        }

        if (root.section !== "calendar") {
            const host = root.hostOf(root.section);
            if (host && host.handleKey(event))
                return true;
            if (event.key === Qt.Key_Escape && host && !host.nav.canGoBack) {
                root.requestQuit();
                return true;
            }
            return false;
        }

        if (event.key === Qt.Key_Escape) {
            if (root.settingsOpen) {
                root.settingsOpen = false;
                return true;
            }
            if (root.activeViewItem && typeof root.activeViewItem.handleEscape === "function") {
                if (root.activeViewItem.handleEscape())
                    return true;
            }
            return false;
        }

        if (root.settingsOpen)
            return false;

        if (event.modifiers === Qt.ControlModifier && event.key === Qt.Key_V && !event.isAutoRepeat) {
            timetableViewSwitch.cycleMode();
            return true;
        }

        if ((event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) && !event.isAutoRepeat) {
            if (event.key === Qt.Key_3 || event.key === Qt.Key_2) {
                root.setMode("threeDay");
                return true;
            } else if (event.key === Qt.Key_W) {
                root.setMode("week");
                return true;
            } else if (event.key === Qt.Key_M || event.key === Qt.Key_4) {
                root.setMode("month");
                return true;
            }
            if (CalendarService.googleAuthRequired && !root.authBannerDismissed) {
                if (event.key === Qt.Key_X) {
                    root.dismissGoogleBanner();
                    return true;
                } else if (event.key === Qt.Key_R) {
                    CalendarService.startGoogleReauth();
                    return true;
                }
            }
        }

        if (!root.activeViewItem)
            return false;

        if (typeof root.activeViewItem.handleKey === "function" && root.activeViewItem.handleKey(event))
            return true;
        if (typeof root.activeViewItem.handleNavigationKey === "function" && root.activeViewItem.handleNavigationKey(event))
            return true;
        return false;
    }

    function releaseKey(event): void {
        if (event.key === Qt.Key_Control || !(event.modifiers & Qt.ControlModifier))
            root.ctrlPressed = false;
        if (root.activeViewItem && typeof root.activeViewItem.releaseKey === "function")
            root.activeViewItem.releaseKey(event);
    }

    Item {
        id: rootHost
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: event => {
            if (root.handleKey(event))
                event.accepted = true;
        }
        Keys.onReleased: event => root.releaseKey(event)

        Item {
            id: calendarSection
            anchors.fill: parent
            readonly property real progress: root.shownSection === "calendar" ? root.sectionProgress : 0
            visible: calendarSection.progress > 0
            enabled: root.section === "calendar"
            opacity: calendarSection.progress
            transform: Translate {
                y: Appearance.reducedMotion ? 0 : (1 - calendarSection.progress) * 18
            }

        ColumnLayout {
            id: mainColumn
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // Top bar: View switch on left, Settings button on right (mirrors Cheatsheet chrome).
            Item {
                id: topBar
                Layout.fillWidth: true
                implicitHeight: Math.max(timetableViewSwitch.implicitHeight, settingsButton.implicitHeight, 40)

                TimetableViewSwitch {
                    id: timetableViewSwitch
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    mode: root.requestedMode
                    showShortcutHints: root.hintsVisible
                    enabled: !root.settingsOpen
                    animateIn: !root.settingsOpen
                    compact: root.width < 1100
                    onModeRequested: mode => root.setMode(mode)
                }

                AppSettingsButton {
                    id: settingsButton
                    anchors.right: closeButton.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    open: root.settingsOpen
                    label: Translation.tr("Calendar settings")
                    onClicked: root.settingsOpen = !root.settingsOpen
                }

                RippleButton {
                    id: closeButton
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: Appearance.rounding.full
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: root.requestQuit()

                    contentItem: TaskShortcutContent {
                        symbol: "close"
                        shortcut: "Esc"
                        showHint: root.hintsVisible
                        color: Appearance.colors.colOnSurface
                        iconSize: Appearance.font.pixelSize.title
                    }

                    StyledToolTip {
                        extraVisibleCondition: closeButton.hovered
                        text: Translation.tr("Close")
                    }
                }
            }

            // The timeline and the month provide their own pane geometry.
            Item {
                id: calendarPlate
                Layout.fillWidth: true
                Layout.fillHeight: true

                Rectangle {
                    anchors.fill: parent
                    visible: root.activeMode === "month"
                    color: Appearance.colors.colSurfaceContainer
                    radius: Appearance.rounding.large
                }

                // Reauthorization warning banner (Google Calendar token expired/revoked)
                Rectangle {
                    id: authBanner
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 12
                    z: 99
                    height: visible ? bannerLayout.implicitHeight + 16 : 0
                    visible: CalendarService.googleAuthRequired && !root.authBannerDismissed
                    color: Appearance.colors.colErrorContainer
                    radius: Appearance.rounding.normal
                    clip: true

                    Behavior on height {
                        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
                    }

                    RowLayout {
                        id: bannerLayout
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: 16
                        spacing: 12

                        MaterialSymbol {
                            text: "sync_problem"
                            iconSize: 24
                            color: Appearance.colors.colOnErrorContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                text: Translation.tr("Google Calendar disconnected")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnErrorContainer
                            }

                            StyledText {
                                text: Translation.tr("Your authorization token expired or was revoked. Reconnect to resume synchronization.")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnErrorContainer
                                opacity: 0.85
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }
                        }

                        RippleButton {
                            id: dismissButton
                            implicitHeight: 36
                            implicitWidth: Math.max(80, dismissShortcutContent.implicitWidth + 24)
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colErrorContainerHover
                            colRipple: Appearance.colors.colOnErrorContainer
                            onClicked: root.dismissGoogleBanner()

                            contentItem: TaskShortcutContent {
                                id: dismissShortcutContent
                                labelText: Translation.tr("Dismiss")
                                shortcut: "Ctrl+⇧X"
                                showHint: root.hintsVisible
                                labelPixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnErrorContainer
                            }

                            StyledToolTip {
                                extraVisibleCondition: dismissButton.hovered
                                text: Translation.tr("Dismiss") + " (Ctrl+Shift+X)"
                            }
                        }

                        RippleButton {
                            id: reauthButton
                            implicitHeight: 36
                            implicitWidth: Math.max(120, reauthShortcutContent.implicitWidth + 28)
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colError
                            colBackgroundHover: Appearance.colors.colErrorHover
                            colRipple: Appearance.colors.colOnError
                            enabled: !CalendarService.reauthenticatingGoogle
                            onClicked: CalendarService.startGoogleReauth()

                            contentItem: TaskShortcutContent {
                                id: reauthShortcutContent
                                symbol: CalendarService.reauthenticatingGoogle ? "progress_activity" : "open_in_new"
                                labelText: CalendarService.reauthenticatingGoogle
                                    ? Translation.tr("Waiting for browser…")
                                    : Translation.tr("Reconnect Google")
                                shortcut: "Ctrl+⇧R"
                                showHint: root.hintsVisible
                                iconSize: 18
                                labelPixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnError
                            }

                            StyledToolTip {
                                extraVisibleCondition: reauthButton.hovered
                                text: Translation.tr("Reconnect Google") + " (Ctrl+Shift+R)"
                            }
                        }
                    }
                }

                Item {
                    id: viewHost
                    anchors.top: authBanner.visible ? authBanner.bottom : parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: root.contentInset
                    anchors.topMargin: authBanner.visible ? root.contentInset / 2 : root.contentInset
                    opacity: viewHost.switchProgress * (1 - settingsHost.progress)
                    enabled: !root.settingsOpen

                    property real switchProgress: 1

                    transform: Translate {
                        y: (1 - viewHost.switchProgress) * (root.activeMode === "month" ? 18 : -18)
                    }

                    Loader {
                        id: weekViewLoader
                        anchors.fill: parent
                        active: root.activeMode !== "month"
                        asynchronous: false
                        onLoaded: root.handleViewLoaded()
                        sourceComponent: WeekView {
                            maxHeight: calendarPlate.height
                            maxContentWidth: calendarPlate.width
                            sportsEnabled: root.sportsReady
                            viewMode: root.activeMode
                            showShortcutHints: root.hintsVisible
                        }
                    }

                    Loader {
                        id: monthViewLoader
                        anchors.fill: parent
                        active: root.activeMode === "month"
                        asynchronous: false
                        onLoaded: root.handleViewLoaded()
                        sourceComponent: MonthView {
                            incubateAsync: false
                            sportsEnabled: root.sportsReady
                            showShortcutHints: root.hintsVisible
                        }
                    }
                }

                AppSettingsHost {
                    id: settingsHost
                    anchors.fill: parent
                    z: 20
                    open: root.settingsOpen
                    source: open ? Qt.resolvedUrl("calendar/settings/TimetableSettings.qml") : ""
                    onCloseRequested: {
                        root.settingsOpen = false;
                        rootHost.forceActiveFocus();
                    }
                }
            }
        }
        }

        // The Dashboard: built on the first visit and kept, like a RetainedLoader.
        Item {
            id: dashboardSection
            anchors.fill: parent
            readonly property real progress: root.shownSection === "dashboard" ? root.sectionProgress : 0
            visible: dashboardSection.progress > 0
            enabled: root.section === "dashboard"
            opacity: dashboardSection.progress
            transform: Translate {
                y: Appearance.reducedMotion ? 0 : (1 - dashboardSection.progress) * 18
            }

            Loader {
                id: dashboardLoader
                anchors.fill: parent
                active: root.dashboardVisited
                asynchronous: false
                source: Qt.resolvedUrl("calendar/dashboard/DashboardHost.qml")
                onLoaded: root.attachHost(dashboardLoader.item, "dashboard")
            }
        }

        // Life: People & dates and Wellbeing.
        Item {
            id: lifeSection
            anchors.fill: parent
            readonly property real progress: root.shownSection === "life" ? root.sectionProgress : 0
            visible: lifeSection.progress > 0
            enabled: root.section === "life"
            opacity: lifeSection.progress
            transform: Translate {
                y: Appearance.reducedMotion ? 0 : (1 - lifeSection.progress) * 18
            }

            Loader {
                id: lifeLoader
                anchors.fill: parent
                active: root.lifeVisited
                asynchronous: false
                Component.onCompleted: lifeLoader.setSource(Qt.resolvedUrl("calendar/dashboard/DashboardHost.qml"), { life: true })
                onLoaded: root.attachHost(lifeLoader.item, "life")
            }
        }

        // Calendar | Dashboard | Life, fixed in the centre of every top bar.
        SectionTabs {
            id: sectionTabs
            z: 30
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.tabsCenterY - height / 2
            section: root.section
            compact: root.width < 760
            showShortcutHints: root.hintsVisible
            onSectionRequested: next => root.setSection(next)
        }
    }
}
