pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.shared
import qs.modules.ii.bar.registry
import qs.modules.ii.dynamicIsland.core
import qs.modules.ii.dynamicIsland.dashboard
import qs.modules.ii.dynamicIsland.bubble
import qs.modules.ii.dynamicIsland.bubble.stacked
import "../../bubble/stacked/StackOrder.js" as StackOrder

/**
 * The notch: one surface hanging from the top edge, driven by the engine.
 *
 * Visually this is the island users already have. What changed is underneath: presence
 * comes from sources, priority and geometry from IslandRegistry, and the choice of what
 * to show from IslandController with a single slot. The old panel did all of that inline,
 * which is why a new activity meant editing four ladders and why the same question ("is
 * this widget on?") had several different answers.
 *
 * A single slot means everything the controller cannot place goes to overflow, which
 * waits its turn there. The island shows one activity at a time and arbitration alone
 * decides which: there is no manual way to page between them, by wheel or otherwise.
 */
Scope {
    id: root

    readonly property alias panelWindow: win
    readonly property HyprlandMonitor hyprMonitor: Hyprland.monitorFor(win.screen)

    // ── What to show ─────────────────────────────────────────────────────────
    IslandController {
        id: controller
        maxIslands: 1
        expandedId: root.expanded ? root.pagedId : ""
    }

    /**
     * The activity on screen.
     *
     * Normally whatever the controller put in the centre, but a manual page turn wins
     * until the user stops paging - otherwise the wheel would fight the arbitration.
     */
    readonly property string pagedId: {
        // An auto-hiding island only appears because something happened, so while that
        // reveal lasts it shows the thing that happened - pressing play shows the track
        // even when arbitration would otherwise keep an agent in the centre. It keeps that
        // face while it retracts, so the content does not swap under a closing surface;
        // a later hover shows whatever arbitration puts in the centre.
        // Search is never replaced by an event arriving while the user types.
        // An event from a bubbled-out activity is shown by its bubble, not the island.
        // An event from a side widget is shown by the resting face it sits in.
        const event = root.eventActivity();
        if ((root.autoHide || root.oledSaverHere) && event !== null
                && !root.bubbleTakes(event) && !root.sideTakes(event)
                && controller.centerId !== "search"
                && controller.centerId !== "wallpaper"
                && controller.centerId !== "session"
                && controller.centerId !== "windowSwitcher"
                && controller.centerId !== "askpass"
                && (root.eventRevealed || !hoverIntent.hovered))
            return root.eventId;
        return root.islandCenterId;
    }

    /**
     * The activity the last event came from, when it is still present.
     */
    function eventActivity() {
        const list = controller.activities;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === root.eventId)
                return list[i];
        }
        return null;
    }

    /** Whether a bubble has taken this activity, or is about to: the predicate itself. */
    function bubbleTakes(activity) {
        return root.bubbleEnabled && IslandPolicy.bubbleActivities.indexOf(activity.id) !== -1
            && !controller.holdsCenter(activity);
    }

    /** Whether the resting face's side row has taken it: the predicate itself. */
    function sideTakes(activity) {
        return root.sideActivities.indexOf(activity.id) !== -1 && !controller.holdsCenter(activity)
            && (!root.bubbleEnabled || IslandPolicy.bubbleActivities.indexOf(activity.id) === -1);
    }

    /**
     * The centre, less whatever the bubbles have taken: the next in line, else the clock.
     *
     * "Taken" is asked of the activities themselves, never of `bubbleBound`/`sideBound`:
     * those are separate bindings on `controller.activities`, and the controller's own
     * change handler recomputes the assignment - and so this face - before they are
     * re-evaluated. Read from them, the island was a frame behind on every arrival: a
     * workspace change took the centre for that frame, starting the island's morph (the
     * content dimming and crossfading), and only then handed it to the bubble, which
     * started the morph again. Two transitions for one bubble that should have left the
     * content alone.
     */
    readonly property string islandCenterId: {
        const taken = id => {
            const list = controller.activities;
            for (let i = 0; i < list.length; i++) {
                if (list[i].id === id && (root.bubbleTakes(list[i]) || root.sideTakes(list[i])))
                    return true;
            }
            return false;
        };
        const center = controller.centerId;
        if (!taken(center))
            return center;
        const overflow = controller.overflowIds;
        for (let i = 0; i < overflow.length; i++) {
            if (!taken(overflow[i]))
                return overflow[i];
        }
        return "clock";
    }

    /**
     * Side widgets: activities that sit beside the clock inside the resting face
     * instead of taking the whole island - media and a recording on the left, an
     * agent and a timer on the right, the earbuds and weather glances at either end.
     *
     * A side widget never takes the centre: something passing through (a
     * notification, a workspace change) still takes the whole island for its
     * moment, and the resting face with its side widgets comes back after. An
     * agent asking for approval is not a side glance and takes the island.
     */
    readonly property var sideActivities: ["media", "ai", "recording", "timer", "mode", "update", "earbuds", "weather", "batteryGlance", "date",
        "reminderSoon", "privacy", "discordVoice", "phoneMirror", "phoneLink", "phoneCall", "sports", "phoneLive", "systemTray", "easyEffects"]

    /** The resting face's height: what the clock face is sized to, never the live height. */
    readonly property real restingHeight: (root.pillShape && root.centerInBar)
        ? root.pillRestHeight : IslandMotion.pillHeight

    // Side-only glances (weather, battery) stay beside the clock whatever the bubble
    // setting: no bubble ever takes them, so with bubbles on they would otherwise
    // fall through and claim the centre. The bubble-eligible ones trade the resting
    // face for a bubble when bubbles are on, exactly as before.
    readonly property var sideBound: controller.activities.filter(activity => root.sideTakes(activity)).map(activity => activity.id)

    /**
     * Everything the bubbles take, derived straight from the activities.
     *
     * Bubble activities go straight out, so this is simply every one that is present
     * and not asking for an answer. Same predicate the face is read with, so the two
     * cannot disagree; `islandCenterId` does not go through this list, because it is
     * re-evaluated a frame before this binding is.
     */
    readonly property var bubbleBound: controller.activities.filter(activity => root.bubbleTakes(activity)).map(activity => activity.id)
    // ── Dashboard ────────────────────────────────────────────────────────────
    /**
     * The expanded face of an island at rest.
     *
     * The clock and the empty island have no expanded view of their own, so expanding
     * them opens the dashboard instead. Search always wins over it.
     */
    readonly property bool restingFace: root.pagedId === "" || root.pagedId === "clock"
    /**
     * The dashboard, asked for from outside the island - `qs ipc call dynamicIsland
     * openDashboard`, or anything else that wants it on screen with no pointer on it.
     *
     * A hover exists only while a pointer is there, and the hover engine owns `engaged`:
     * a request that set it would be undone the moment the pointer moved. So the request
     * is its own hold, and it ends where a hovered dashboard ends - a click away, or an
     * explicit surface (search, the session menu) taking the island.
     */
    property bool dashboardRequested: false
    /**
     * A click on an expanded card: the dashboard it would otherwise have been. Held for
     * as long as the island stays expanded, so it folds the way a hovered one does.
     */
    property bool dashboardClicked: false
    readonly property bool dashboardActive: !root.searchActive && !root.wallpaperActive && !root.sessionActive
        && !root.askpassActive && !root.windowSwitcherActive
        && (root.dashboardRequested || root.pagedId === "dashboard" || root.dashboardPinned
            || (root.expanded && (!root.hasExpanded || root.dashboardClicked)))

    Binding {
        target: GlobalStates
        property: "islandDashboardOpen"
        value: root.dashboardActive
        restoreMode: Binding.RestoreBindingOrValue
    }

    /**
     * Editing the dashboard holds it open: the pointer leaving to reach the tray or a
     * resize handle must not collapse the island in the middle of an edit.
     */
    readonly property bool dashboardPinned: notchContent.dashboardEditing

    /**
     * A page asked for from elsewhere in the shell - the media card's audio output
     * pill, say. Opening the page pins the dashboard, which brings the island out with
     * it; only the island on the focused monitor answers, so a second screen does not
     * open the same page behind the user's back.
     */
    function consumeDashboardPage() {
        const pageId = GlobalStates.islandDashboardPage;
        if (pageId === "" || !IslandPolicy.enabled)
            return;
        if (Hyprland.focusedMonitor && root.hyprMonitor && Hyprland.focusedMonitor !== root.hyprMonitor)
            return;
        GlobalStates.islandDashboardPage = "";
        notchContent.showDashboardPage(pageId);
    }

    Connections {
        target: GlobalStates
        function onIslandDashboardPageChanged() {
            root.consumeDashboardPage();
        }
    }

    /**
     * Bring the dashboard out without a pointer on the island; see `dashboardRequested`.
     *
     * What it does is what the hold-to-reveal gesture would have done: the island takes
     * the dashboard's size and shows the grid. `closeDashboard` is the other half, and
     * is the same move a click away makes.
     */
    function openDashboard() {
        root.dashboardRequested = true;
    }

    IpcHandler {
        target: "dynamicIsland"

        function openDashboard(): void {
            root.openDashboard();
        }
        function closeDashboard(): void {
            root.dismissDashboard();
        }
        function toggleDashboard(): void {
            if (root.dashboardActive)
                root.dismissDashboard();
            else
                root.openDashboard();
        }
    }

    /** What the surface is drawing: the paged activity, or the dashboard in its place. */
    readonly property string faceId: root.dashboardActive ? "dashboard" : root.pagedId

    // Declared, like search: the dashboard computes its size from its grid (columns x
    // rows, plus the tray while editing) and the shape morphs to it. The first frame,
    // before the grid exists, uses a sensible default so the morph can start at once.
    /** Everything below the island's top, less a margin: the dashboard never leaves the screen. */
    readonly property real dashboardHeightCap: win.screen
        ? win.screen.height - root.surfaceTop - 2 * Appearance.sizes.hyprlandGapsOut
        : 800
    // Before the grid exists (the outgoing face is still fading) the size comes from
    // DashboardMetrics, which computes the same numbers from the layout - so the first
    // target is the final one and the morph never overshoots and corrects.
    readonly property real dashboardWidth: Math.min(root.widthCap,
        notchContent.dashboardTargetWidth > 0 ? notchContent.dashboardTargetWidth : DashboardMetrics.restWidth)
    readonly property real dashboardHeight: Math.min(root.dashboardHeightCap,
        notchContent.dashboardTargetHeight > 0 ? notchContent.dashboardTargetHeight : DashboardMetrics.restHeight)

    // ── Hover and expansion ──────────────────────────────────────────────────
    readonly property bool clickToExpand: IslandPolicy.clickToExpand

    /**
     * Hold to reveal: the dashboard only opens once the pointer has rested this long,
     * and the island swells for as long as it waits.
     *
     * The wait alone would be a dead pause - the pointer sits on a surface that does
     * nothing until it suddenly becomes a dashboard. The swell answers the pointer at
     * once, with the island's own bounce, and holds that size until the dashboard opens
     * or the pointer leaves; it costs nothing but a scale (the geometry, the mask and
     * the morph are untouched). It is a hover affordance, so click-to-expand switches
     * it off.
     */
    readonly property bool holdToReveal: IslandPolicy.holdToReveal && !root.clickToExpand
        && !root.clickOpensDashboard
        // A popup with buttons opens on the plain hover delay; see IslandRegistry.skipsHoldReveal.
        && !IslandRegistry.skipsHoldReveal(root.pagedId)
    /**
     * The dashboard only opens on a left click; see IslandPolicy.clickToOpenDashboard.
     * Click to expand already makes every expansion a click, so it takes precedence.
     */
    readonly property bool clickOpensDashboard: IslandPolicy.clickToOpenDashboard && !root.clickToExpand
    readonly property int holdRevealMs: IslandPolicy.holdToRevealMs
    /**
     * How much bigger the island gets by the end of the hold. A face that expands in
     * place swells less: its expanded size is past the swell, so the hold leads into
     * the growth instead of overshooting it.
     */
    readonly property real holdRevealScale: IslandRegistry.expandsInPlace(root.pagedId) ? 1.1 : 1.2
    /**
     * The hold is running: the pointer is on the island and the dashboard is not open yet.
     *
     * `!dashboardActive` is the guard against swelling an island that is already open:
     * a quick-toggle page (Wi-Fi, Bluetooth) holds the dashboard through `holdOpen`,
     * and the pointer leaving to reach the tray and coming back re-arms `arriving`
     * with `expanded` false - the hold would then swell a dashboard that is already
     * up, which reads as the island shrinking and bouncing on its own face.
     */
    readonly property bool holdRevealing: root.holdToReveal && hoverIntent.arriving
        && !root.expanded && !root.hidden && !root.dashboardActive
    property bool clickedExpanded: false
    readonly property bool expanded: !root.expandSuppressed
        && (root.clickToExpand ? root.clickedExpanded : hoverIntent.engaged)
        // One thing expands at a time: never alongside an open bubble.
        && root.expandedBubbleId === ""
        // Nor over a face made of buttons, whichever way expanding is asked for.
        && !IslandRegistry.isInteractive(root.pagedId)

    // ── Search takes over an expanded island ────────────────────────────────
    /**
     * Opening search ends whatever was expanded, at once.
     *
     * An expanded activity is pinned to the centre so it is not swapped out from under
     * the pointer, and that pin also held search back: the expanded widget stayed until
     * its own timer ran out and only then did the island shrink and show search. Search
     * is an explicit request, so it wins immediately - a transient on screen is
     * dismissed (its timer ends now), the hover expansion is dropped, and the expansion
     * stays off until the pointer leaves, so closing search does not bring the expanded
     * widget back.
     */
    property bool expandSuppressed: false
    /**
     * A card closed itself from one of its buttons. The island folds and holds still
     * until the pointer leaves: expanded over nothing it would open the dashboard, and
     * merely disengaged it would swell for a hold that was never asked for. Separate
     * from `expandSuppressed`, which the notification going clears at once.
     */
    property bool faceClosedUnderPointer: false

    /**
     * The surfaces a hover must never take over: the ones the user is typing into or
     * navigating with - search, the wallpaper browser, the session menu - and the
     * full-screen states that own the display.
     */
    readonly property bool explicitSurfaceActive: (controller.sources.search && controller.sources.search.active)
        || root.searchActive
        || (controller.sources.wallpaper && controller.sources.wallpaper.active)
        || root.wallpaperActive
        || (controller.sources.session && controller.sources.session.active)
        || root.sessionActive
        || (controller.sources.askpass && controller.sources.askpass.active)
        || root.askpassActive
        || (controller.sources.windowSwitcher && controller.sources.windowSwitcher.active)
        || root.windowSwitcherActive
        || GlobalStates.overviewOpen
        || GlobalStates.appDrawerOpen
        || GlobalStates.screenLocked
    /**
     * An interrupt is on screen: an explicit surface, or an activity that demands an
     * answer (a notification, the OSD). It collapses an expanded face when it lands,
     * but it does not veto the hover - every widget face the island shows opens the
     * dashboard on the pointer resting on it, the notification face included.
     */
    readonly property bool interruptsActive: root.explicitSurfaceActive || root.hasUrgentActivity

    function forceCollapse(shownId) {
        const shown = shownId ?? root.pagedId;
        // Alt+Tab passing over an expanded card collapses it but does not dismiss it: the
        // island is meant to come back to what it was showing.
        const switching = controller.sources.windowSwitcher && controller.sources.windowSwitcher.active;
        if (root.expanded && !switching && shown !== "" && shown !== "search" && shown !== "wallpaper"
                && shown !== "session" && shown !== "askpass" && shown !== "clock") {
            const source = controller.sources.sourceFor(shown);
            if (source && typeof source.dismiss === "function")
                source.dismiss();
        }
        root.expandSuppressed = root.explicitSurfaceActive;
        hoverIntent.disengage();
        root.clickedExpanded = false;
        root.eventRevealed = false;
        root.eventId = "";
        // An explicit surface or an interrupt that collapses the island also ends a
        // dashboard that was asked for from outside; see `dashboardRequested`.
        root.dashboardRequested = false;
    }

    function yieldToSearch() {
        root.forceCollapse();
    }

    /**
     * A click landed outside an open dashboard, so it closes.
     *
     * Deliberately not `forceCollapse`: that also suppresses the next expand until the
     * pointer has entered and left again, and here the pointer is already elsewhere -
     * the suppression would have nothing to clear it and the island would stop opening.
     */
    function dismissDashboard() {
        hoverIntent.disengage();
        root.clickedExpanded = false;
        // A dashboard that was asked for from outside has no hover to drop, so the
        // request is the thing to end; see `dashboardRequested`.
        root.dashboardRequested = false;
    }

    // A turn later: `interruptsActive` follows `pagedId` (through the explicit
    // surfaces), and collapsing resets `eventId`/`eventRevealed`, which `pagedId`
    // reads - running it inside this notification was a binding loop on `pagedId`.
    // The face and the dashboard are read now, as the change found them.
    onInterruptsActiveChanged: {
        const shown = root.pagedId;
        const dashboard = root.dashboardActive;
        Qt.callLater(() => {
            if (!dashboard) {
                root.forceCollapse(shown);
                if (!root.explicitSurfaceActive)
                    root.expandSuppressed = false;
            }
            if (!root.explicitSurfaceActive && !hoverIntent.hovered)
                root.expandSuppressed = false;
        });
    }

    Connections {
        target: controller.sources.core
        function onActivityChanged(activityId, active) {
            if (["search", "wallpaper", "session", "askpass"].indexOf(activityId) === -1)
                return;
            root.forceCollapse();
            if (!active && !root.explicitSurfaceActive && !hoverIntent.hovered)
                root.expandSuppressed = false;
        }
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            root.forceCollapse();
            if (!GlobalStates.overviewOpen && !root.explicitSurfaceActive && !hoverIntent.hovered)
                root.expandSuppressed = false;
        }
        function onAppDrawerOpenChanged() {
            root.forceCollapse();
            if (!GlobalStates.appDrawerOpen && !root.explicitSurfaceActive && !hoverIntent.hovered)
                root.expandSuppressed = false;
        }
        function onScreenLockedChanged() {
            root.forceCollapse();
            if (!GlobalStates.screenLocked && !root.explicitSurfaceActive && !hoverIntent.hovered)
                root.expandSuppressed = false;
        }
    }
    /**
     * Whether the island has an expanded face of its own for what it shows.
     *
     * Expanding the island usually opens the dashboard, and the activities that keep a
     * card of their own are the ones the registry gives one to: a face file for the
     * expanded presentation (`content.expanded`), drawn in the island's body while the
     * pointer holds it expanded. LocalSend is the other exception because its
     * "expanded" face is not a hover view but the drop-to-send flow (the files and the
     * device picker), with nowhere else to go - and it draws it from the legacy
     * widget's own `isExpanded`, so it is not in the registry's `content` map.
     */
    readonly property bool hasExpanded: root.pagedId === "localSend"
        || IslandRegistry.hasPresentation(root.pagedId, "expanded")
        || IslandRegistry.expandsInPlace(root.pagedId)

    /**
     * The expanded presentation, on screen: the pointer rested on an activity that has
     * one and holds the island open with it.
     *
     * Not part of `hasExpanded`, which answers what the activity *could* show - the
     * dashboard is only kept away while the expanded face is actually up, so a hover
     * that expands the island and then leaves the activity without one still opens it.
     */
    readonly property bool inBodyExpanded: root.expanded
        && (IslandRegistry.hasPresentation(root.pagedId, "expanded")
            || IslandRegistry.expandsInPlace(root.pagedId))

    // ── LocalSend ────────────────────────────────────────────────────────────
    readonly property bool kdeDropReady: IslandPolicy.kdeConnectColumnEnabled
        && typeof KdeConnectService !== "undefined"
        && KdeConnectService.available
        && KdeConnectService.activeReachable
        && !!KdeConnectService.activeDevice

    /** A file drag is over the island: it grows into the two-column drop target. */
    readonly property bool localSendDragging: root.pagedId === "localSend"
        && controller.sources.localSend.dragHovering

    /**
     * LocalSend opens by itself when there is something to do: files were just dropped
     * (the device picker, or KDE Connect's send button), a transfer is coming in (accept
     * or decline), or one is being sent. It does not wait for a hover - a hover opens
     * the dashboard now - and a fresh drop stays open for a few seconds, or for as long
     * as the pointer rests on it.
     */
    property bool localSendHold: false
    readonly property bool localSendOpen: root.pagedId === "localSend" && !root.localSendDragging
        && (root.localSendHold || LocalSend.currentTransfer !== null || LocalSend.sending
            || (root.expanded && root.hasExpanded))
    Connections {
        target: controller.sources.localSend
        function onServiceChoiceChanged() {
            root.localSendHold = controller.sources.localSend.serviceChoice !== 0;
            if (root.localSendHold)
                localSendHoldTimer.restart();
        }
    }
    property Timer localSendHoldTimer: Timer {
        id: localSendHoldTimer
        interval: 3000
        onTriggered: {
            if (hoverIntent.hovered)
                localSendHoldTimer.restart();
            else
                root.localSendHold = false;
        }
    }

    IslandHoverIntent {
        id: hoverIntent
        // The island's own pointer only: a bubble expands itself, never the island.
        hovered: containerHover.hovered && root.pointerOnBody
        blocked: root.explicitSurfaceActive || root.expandSuppressed || root.faceClosedUnderPointer
            // Click to open the dashboard: a hover only expands a face that has an
            // expanded card; over anything else it would have been the dashboard.
            || (root.clickOpensDashboard && !root.hasExpanded)
            // A face made of buttons: the pointer is there to press one.
            || IslandRegistry.isInteractive(root.pagedId)
        // `velocity.length` is a *method* on the vector, not a number: assigning it
        // silently handed a function to a real property. Magnitude, in px/ms.
        pointerSpeed: {
            const v = containerHover.point.velocity;
            if (!v)
                return 0;
            return Math.sqrt(v.x * v.x + v.y * v.y) / 1000;
        }
        // Hovering an auto-hiding island shows its contracted face immediately (see
        // `hidden`); the expanded face waits until the pointer has rested this long.
        // Hold to reveal replaces that wait with its own, whatever auto-hide is doing.
        dwellMs: root.holdToReveal ? root.holdRevealMs
            : (root.autoHide ? IslandPolicy.hoverExpandDelayMs : 0)
        // ...and keeps the same short grace the bubbles do, so reaching inside is safe
        // without the island hanging around after the pointer has gone.
        graceMs: IslandPolicy.collapseGraceMs
    }

    // Sources hold their TTL open while the pointer is on them, so reading a notch
    // never races its own timer. The source the pointer was on is let go when the page
    // turns under it: left "hovered", it would hold its TTL (or its paused
    // notification) for good.
    property string hoveredSourceId: ""
    function syncSourceHover() {
        if (root.hoveredSourceId !== "" && root.hoveredSourceId !== root.pagedId)
            controller.sources.setHovered(root.hoveredSourceId, false);
        controller.sources.setHovered(root.pagedId, hoverIntent.hovered);
        root.hoveredSourceId = root.pagedId;
    }
    // A turn later: a source's `hovered` feeds its activity, and so `pagedId` itself;
    // syncing inside this change notification re-evaluated `pagedId` (a binding loop).
    onPagedIdChanged: Qt.callLater(root.syncSourceHover)
    Connections {
        target: hoverIntent
        // Deferred like the one above, for the same reason: `pagedId` reads
        // `hoverIntent.hovered`, and a source's `hovered` feeds its activity, so
        // syncing inside this notification changed what `pagedId` was being
        // evaluated from (a binding loop on every arrival or hover at boot).
        function onHoveredChanged() {
            Qt.callLater(root.syncSourceHover);
        }
    }

    // ── Search ───────────────────────────────────────────────────────────────
    readonly property bool searchActive: root.pagedId === "search"

    /**
     * The wallpaper picker, drawn as one of the island's faces.
     *
     * Like search it takes the whole surface and sizes it, and like search it is only
     * ever the centre - a picker being browsed does not belong in a bubble hanging off
     * the side. See IslandPolicy.ownsWallpaper for who draws it.
     */
    readonly property bool wallpaperActive: root.pagedId === "wallpaper"

    /** The session menu, drawn as one of the island's faces; see IslandSessionMenu. */
    readonly property bool sessionActive: root.pagedId === "session"

    /**
     * Alt+Tab, drawn as one of the island's faces; see IslandWindowSwitcher. Its keys are
     * compositor binds (WindowSwitcher), so unlike the session menu it never takes the
     * keyboard; it only has to stop a hover over its icons from opening the dashboard.
     */
    readonly property bool windowSwitcherActive: root.pagedId === "windowSwitcher"
    onWindowSwitcherActiveChanged: if (root.windowSwitcherActive) root.expandedBubbleId = ""

    // ── Password prompts ─────────────────────────────────────────────────────
    /** A password prompt, drawn as one of the island's faces; see IslandAskpassCard. */
    readonly property bool askpassActive: root.pagedId === "askpass"

    /**
     * The prompt holds the keyboard.
     *
     * It takes it by itself only when the window that asked is the focused one (see
     * AskpassService.focusNow); otherwise it waits for a click or the pointer resting on
     * it. Clicking away hands the keyboard back without closing the prompt - only an
     * answer, a cancel, a finger or the asker going away does that. A wrong password
     * keeps the keyboard where it was, so a retry never needs another click.
     */
    property bool askpassFocused: false
    property int _askpassLastId: 0
    property int _askpassLastRequester: -1
    property bool _askpassFocusDecided: false
    /** Whether the last prompt had the keyboard when it went, and when it went. */
    property bool _askpassWasFocused: false
    property double _askpassEndedAt: 0

    function syncAskpassFocus() {
        const request = AskpassService.current;
        if (!request) {
            if (root._askpassLastId !== 0) {
                root._askpassWasFocused = root.askpassFocused;
                root._askpassEndedAt = Date.now();
            }
            root._askpassLastId = 0;
            root._askpassFocusDecided = false;
            root.askpassFocused = false;
            return;
        }
        if (request.id !== root._askpassLastId) {
            // The same asker again right after an answer (a wrong password): the keyboard
            // stays where the user put it.
            const held = root._askpassLastId !== 0 ? root.askpassFocused
                : (root._askpassWasFocused && Date.now() - root._askpassEndedAt < 20000);
            const retry = request.requester !== 0 && request.requester === root._askpassLastRequester && held;
            root._askpassLastId = request.id;
            root._askpassLastRequester = request.requester;
            root._askpassFocusDecided = retry;
            root.askpassFocused = retry;
        }
        if (!root._askpassFocusDecided && request.resolved) {
            root._askpassFocusDecided = true;
            if (request.focusNow)
                root.askpassFocused = true;
        }
    }

    Connections {
        target: AskpassService
        function onRevisionChanged() {
            root.syncAskpassFocus();
        }
    }

    /** This island exists and draws prompts; AskpassService only listens while it does. */
    Binding {
        target: GlobalStates
        property: "islandOwnsAskpass"
        value: true
        restoreMode: Binding.RestoreBindingOrValue
    }

    /** The picked-colour card and an incoming transfer, both the popups' own layouts. */
    readonly property bool colorPickerActive: root.pagedId === "colorPicker"
    readonly property bool displayModesActive: root.pagedId === "displayModes"
    readonly property bool localSendRequestActive: root.pagedId === "localSend"
        && !root.localSendDragging
        && notchContent.localSendRequestTargetHeight > 0

    /**
     * Search takes the whole surface.
     *
     * The old panel kept a strip of still-running activities along the bottom while
     * searching, which stacked a second panel under the search field and made the island
     * look like two surfaces glued together. Search is one of the island's faces, not a
     * layer over it: while it is on, it is the only thing there.
     */

    /**
     * Whether a panel (AI or hosted) owns the search surface.
     */
    readonly property bool searchPanelOwned: GlobalStates.searchPanelActive
        || GlobalStates.searchPendingPanel !== ""
        || GlobalStates.panelOpenedDirectly
        || (notchContent.searchItem ? (notchContent.searchItem.isAnySpecialMode || notchContent.searchItem.isAiMode) : false)

    /**
     * The overview sits below the notch while search is open, and its entry/exit is
     * animated, so the window has to stay tall enough to contain it for the whole
     * transition - not only while search is technically active.
     */
    readonly property bool overviewVisible: root.searchActive
        && !root.realGnome
        && LauncherSearch.query === ""
        && !root.searchPanelOwned
        && !GlobalStates.searchOnlyMode
        && !Config.options.search.alwaysListApps
        && (Config.options.overview.enable ?? true)
        // On the scrolling layouts the scrolloverview plugin stands behind the search.
        && !ScrollOverviewPlugin.hosting
        && !GlobalStates.scrollingLayoutActive
    // The island can still show the search face while the launcher is closing.
    readonly property bool pluginOverviewWanted: GlobalStates.overviewOpen
        && root.searchActive && GlobalStates.islandOwnsSearch
        && GlobalStates.scrollingLayoutActive
        && !GlobalStates.searchOnlyMode && !GlobalStates.panelOpenedDirectly
    onPluginOverviewWantedChanged: {
        if (root.pluginOverviewWanted)
            ScrollOverviewPlugin.open();
        else
            ScrollOverviewPlugin.close();
    }
    /**
     * The island lays the overview out itself: a small fixed grid, opening and closing
     * with the island rather than playing the desktop overview's own entrance.
     *
     * Two rows of three at a pinned scale. The scale is small on purpose - the overview
     * hangs under the island and the window has to contain it, so a grid sized for the
     * desktop pushed the bar's own widgets far out of the way to make room.
     */
    readonly property bool integratedOverview: IslandPolicy.ownsOverview
    readonly property int overviewRows: 2
    readonly property int overviewColumns: 3
    /** Relative to the screen, like Config.options.overview.scale. */
    readonly property real overviewScale: 0.15

    /**
     * Real Gnome overview style: no workspace grid - the plane and its neighbours are
     * the workspaces - so the island holds only search, and the window picker takes the
     * free area under it. The island publishes that area for the background zoom and
     * hosts the picker's input (the capture layer below takes none).
     */
    readonly property var realGnomeController: GlobalStates.overviewBackgroundControllerFor(root.targetScreen?.name ?? "")
    readonly property bool realGnome: !!root.realGnomeController && root.realGnomeController.isRealGnome
        && root.integratedOverview
    /** Room the workspace indicator keeps under the plane. */
    readonly property real realGnomeIndicatorRoom: 40
    readonly property bool realGnomeSearchOpen: root.realGnome && root.searchActive
        && LauncherSearch.query === "" && !root.searchPanelOwned
    onRealGnomeSearchOpenChanged: {
        if (root.realGnomeSearchOpen)
            realGnomeAreaTimer.restart();
    }
    onRealGnomeChanged: realGnomeAreaTimer.restart()
    Timer {
        id: realGnomeAreaTimer
        // After the morph has settled: the island's size is final then.
        interval: 450
        onTriggered: {
            if (!root.realGnomeSearchOpen || !root.targetScreen)
                return;
            const bottom = container.mapToItem(null, 0, container.height).y;
            if (bottom <= 0)
                return;
            const screen = root.targetScreen;
            const reserved = HyprlandData.monitors.find(m => m.name === screen.name)?.reserved ?? [0, 0, 0, 0];
            // Clear of the island's body and its shadow.
            const top = bottom + 12;
            // The workspace indicator keeps the bottom strip.
            GlobalStates.setRealGnomeArea(screen.name, Qt.rect(reserved[0], top,
                screen.width - reserved[0] - reserved[2], screen.height - reserved[3] - root.realGnomeIndicatorRoom - top));
        }
    }

    /**
     * How the overview arrives. Integrated, it is a plain fade on the island's own
     * timing, exactly as the search face arrives - no bounce, no zoom, no travel, and
     * nothing that answers to the desktop overview's animation setting.
     */
    readonly property string overviewAnimStyle: root.integratedOverview
        ? "island" : (Config.options.overview.animationStyle ?? "bounce")
    readonly property bool overviewPlainFade: root.overviewAnimStyle === "island"
    property real overviewReveal: root.overviewVisible ? 1.0 : 0.0
    property real overviewFade: root.overviewVisible ? 1.0 : 0.0
    readonly property bool overviewAnimating: root.searchActive || root.overviewReveal > 0.001 || root.overviewFade > 0.001

    /**
     * The workspace grid is built once and then kept.
     *
     * Building it is the most expensive thing search does - a tile and a screen copy per
     * window - and doing that on every open dropped up to a hundred milliseconds of
     * frames right in the middle of the island's morph. The tiles already stop capturing
     * while hidden and refresh their frozen frame when shown again, so a kept grid costs
     * memory, not work. It is also warmed once the session is quiet, so even the first
     * open does not pay for it.
     */
    property bool overviewBuilt: false
    onOverviewAnimatingChanged: {
        if (root.overviewAnimating)
            root.overviewBuilt = true;
    }
    property Timer overviewWarmTimer: Timer {
        interval: 4000
        running: !root.overviewBuilt && !IslandPolicy.quietWindowActive && !GlobalStates.screenLocked
        onTriggered: root.overviewBuilt = true
    }

    Behavior on overviewReveal {
        NumberAnimation {
            duration: root.overviewAnimStyle === "none" ? 0
                : root.overviewPlainFade ? Appearance.animation.elementMoveFast.duration
                : Math.round((root.overviewVisible ? 420 : 260) * Appearance.animMultiplier)
            easing.type: root.overviewPlainFade ? Appearance.animation.elementMoveFast.type : Easing.BezierSpline
            easing.bezierCurve: root.overviewPlainFade ? Appearance.animation.elementMoveFast.bezierCurve
                : (root.overviewVisible ? Appearance.animationCurves.expressiveFastSpatial
                    : Appearance.animationCurves.emphasizedAccel)
        }
    }

    Behavior on overviewFade {
        NumberAnimation {
            duration: root.overviewAnimStyle === "none" ? 0
                : root.overviewPlainFade ? Appearance.animation.elementMoveFast.duration
                : Math.round((root.overviewVisible ? 420 : 260) * Appearance.animMultiplier)
            easing.type: root.overviewPlainFade ? Appearance.animation.elementMoveFast.type
                : (root.overviewVisible ? Easing.OutCubic : Easing.InCubic)
            // Only read when the type is a BezierSpline, which is the plain-fade case.
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    // ── Geometry ─────────────────────────────────────────────────────────────
    /**
     * Which presentation of the activity on screen the body draws.
     *
     * "expanded" is LocalSend's drop flow, or the card of an activity whose face has
     * one - and this is what sizes the island: `targetWidth`/`targetHeight` read the
     * registry's box for the presentation, so growing into the card and drawing it are
     * the same decision.
     */
    readonly property string presentation: (root.localSendOpen || root.inBodyExpanded) ? "expanded" : "compact"

    /** Room the surface may never exceed, so a wide result row cannot push it off screen. */
    readonly property real widthCap: win.screen ? win.screen.width - 2 * Appearance.sizes.hyprlandGapsOut : 1600
    readonly property real heightCap: win.screen ? win.screen.height * 0.7 : 600

    readonly property real targetWidth: {
        if (root.windowSwitcherActive)
            return Math.min(root.widthCap, notchContent.windowSwitcherTargetWidth);
        if (root.dashboardActive)
            return root.dashboardWidth;
        if (root.searchActive) {
            const wanted = notchContent.searchTargetWidth;
            const search = wanted > 0 ? wanted : (Config.options.search.baseWidth ?? 440);
            // The grid sits inside the body, so the island is as wide as the wider of
            // the two rather than letting the grid hang over its edges.
            const overview = (root.integratedOverview && root.overviewVisible)
                ? notchContent.overviewTargetWidth : 0;
            return Math.min(root.widthCap, Math.max(search, overview));
        }
        if (root.wallpaperActive) {
            const wanted = notchContent.wallpaperTargetWidth;
            return Math.min(root.widthCap, wanted > 0 ? wanted : 1156);
        }
        if (root.sessionActive) {
            const wanted = notchContent.sessionTargetWidth;
            return Math.min(root.widthCap, wanted > 0 ? wanted : 394);
        }
        if (root.askpassActive) {
            const wanted = notchContent.askpassTargetWidth;
            return Math.min(root.widthCap, wanted > 0 ? wanted
                : (AskpassService.currentStyle === "pill" ? 460 : 400));
        }
        if (root.colorPickerActive && notchContent.colorPickerTargetWidth > 0)
            return Math.min(root.widthCap, notchContent.colorPickerTargetWidth);
        if (root.displayModesActive && notchContent.displayModesTargetWidth > 0)
            return Math.min(root.widthCap, notchContent.displayModesTargetWidth);
        if (root.localSendRequestActive)
            return Math.min(root.widthCap, notchContent.localSendRequestTargetWidth);
        // The indicator declares its own size; see NotchContent.osdTargetWidth.
        if (root.pagedId === "osd" && notchContent.osdTargetWidth > 0)
            return Math.min(root.widthCap, notchContent.osdTargetWidth);
        // The drop target is columns wide enough to aim at without shrinking.
        if (root.localSendDragging)
            return IslandPolicy.kdeConnectColumnEnabled ? 540 : 360;
        return root.widgetBoxWidth(root.presentation);
    }

    /**
     * The box the island gives a widget face, in a presentation.
     *
     * The tail of the size ladder: the resting face that measures itself, the workspaces
     * strip that is as wide as the user's workspaces, whatever a source asks for, and the
     * registry's own numbers. The branches above are surfaces, not faces - the dashboard,
     * the big pages, the popup cards - so they are none of a widget face's business.
     *
     * It is a function because it is asked twice: by the ladder, for the presentation on
     * screen, and by `contractedWidth`, which is the box the contracted face keeps while
     * the island grows into an expanded card. One ladder, two callers, so the two cannot
     * drift apart.
     */
    function widgetBoxWidth(presentation) {
        // The resting face measures itself: the clock, and the side widgets beside it.
        if (root.restingFace && notchContent.restingWidth > 0)
            return notchContent.restingWidth;
        if (root.pagedId === "")
            return 180;
        // The workspaces strip is as wide as the workspaces the user actually has, so it
        // measures itself rather than taking a number from the registry.
        if (root.pagedId === "workspaces" && presentation === "compact"
                && notchContent.workspaceWidgetRef)
            // As much air at the sides as above and below: the strip's own width plus
            // the vertical gap the resting height leaves around it, on each side.
            return Math.max(60, notchContent.workspaceWidgetRef.contentWidth
                + Math.max(8, root.restingHeight - notchContent.workspaceWidgetRef.contentHeight));
        const override = root.pagedSizeOverride;
        if (override && override.width > 0) {
            // The card an island grows into may ask to be wider than the strip
            // it came from (the teleprompter's card always is).
            const wide = presentation === "expanded" && override.expandedWidth > 0
                ? override.expandedWidth : override.width;
            return Math.min(root.widthCap, wide);
        }
        return IslandRegistry.widthFor(root.pagedId, presentation);
    }

    function widgetBoxHeight(presentation) {
        if (root.pagedId === "")
            return 36;   // the retracted sliver, below the resting pill
        let registered = IslandRegistry.heightFor(root.pagedId, presentation);
        // A card that measures itself takes what it needs, the registry's box its
        // cap — and a source's size override stays out of that decision: the
        // override sizes the *contracted* phases of the face (the teleprompter's
        // lines × font size), never the card the island grows into.
        if (presentation === "expanded" && notchContent.expandedFaceHeight > 0)
            return Math.min(registered, notchContent.expandedFaceHeight);
        const override = root.pagedSizeOverride;
        if (override && override.height !== undefined)
            registered = override.height > 0 ? override.height : IslandMotion.pillHeight;
        // A pill in the bar centre rests inside the bar rather than below it.
        if (root.pillShape && root.centerInBar && registered === IslandMotion.pillHeight)
            registered = root.pillRestHeight;
        // A contracted face that needs more than a pill (a Bluetooth connection, a
        // notification) declares that height in its registry descriptor, so the
        // island grows for as long as it is on screen instead of clipping it.
        return registered;
    }

    /**
     * The box the contracted presentation would be drawn in, whatever is on screen.
     *
     * Read by the face that is leaving while the island grows into a card of its own: a
     * face laid out in the growing surface changes with it, and one that sizes its
     * contents from the surface it is given - the notification's icon is as tall as its
     * face - grew with the morph under the card instead of fading out at the size it was
     * drawn at, and came back shrinking on the way home.
     */
    readonly property real contractedWidth: root.widgetBoxWidth("compact")
    readonly property real contractedHeight: root.widgetBoxHeight("compact")

    /**
     * A source may ask for a different box than its descriptor for one of its phases:
     * a missed call is one line, where the ringing card it shares an id with is two
     * rows and three buttons. `{ width, height }`, `-1` for the island's own metric.
     */
    readonly property var pagedSizeOverride: {
        const source = controller.sources.sourceFor(root.pagedId);
        return (source && source.sizeOverride) ? source.sizeOverride : null;
    }

    readonly property real targetHeight: {
        if (root.windowSwitcherActive)
            return Math.min(root.heightCap, notchContent.windowSwitcherTargetHeight);
        if (root.dashboardActive)
            return root.dashboardHeight;
        if (root.searchActive) {
            const integratedOverviewVisible = root.integratedOverview && root.overviewVisible;
            const ovHeight = (root.integratedOverview && notchContent.overviewTargetHeight > 0
                ? notchContent.overviewTargetHeight + notchContent.overviewGap
                : 0) + notchContent.searchFieldHeight;
            // When query is empty and no panel is active, we are in (or returning to) overview: target is immediately the overview height.
            // Only while the overview is actually shown inside the island: with it disabled or external
            // the loader still reports a height, and the island opened as a tall empty box.
            if (LauncherSearch.query === "" && !root.searchPanelOwned && integratedOverviewVisible)
                return Math.min(root.heightCap, ovHeight);
            // The same without a grid: straight back to the bare field. Asked of the search
            // face, its height holds until the rows have faded, and the island stood there
            // empty before it began a fold that closing starts at once.
            if (LauncherSearch.query === "" && !root.searchPanelOwned)
                return Math.min(root.heightCap, notchContent.searchFieldHeight);

            const wanted = notchContent.searchTargetHeight;
            const search = wanted > 0 ? wanted : notchContent.searchFieldHeight;
            // While searching, hold at least ovHeight while overview is fading out so it doesn't dip
            const holdingOverview = root.integratedOverview && (root.overviewVisible || root.overviewFade > 0.001);
            return Math.min(root.heightCap, holdingOverview ? Math.max(search, ovHeight) : search);
        }
        if (root.wallpaperActive) {
            const wanted = notchContent.wallpaperTargetHeight;
            return wanted > 0 ? Math.min(root.heightCap, wanted) : 300;
        }
        if (root.sessionActive) {
            const wanted = notchContent.sessionTargetHeight;
            return wanted > 0 ? Math.min(root.heightCap, wanted) : 236;
        }
        if (root.askpassActive) {
            const wanted = notchContent.askpassTargetHeight;
            return wanted > 0 ? Math.min(root.heightCap, wanted)
                : (AskpassService.currentStyle === "pill" ? 52 : 214);
        }
        if (root.colorPickerActive && notchContent.colorPickerTargetHeight > 0)
            return Math.min(root.heightCap, notchContent.colorPickerTargetHeight);
        if (root.displayModesActive && notchContent.displayModesTargetHeight > 0)
            return Math.min(root.heightCap, notchContent.displayModesTargetHeight);
        if (root.localSendRequestActive)
            return Math.min(root.heightCap, notchContent.localSendRequestTargetHeight);
        if (root.pagedId === "osd" && notchContent.osdTargetHeight > 0)
            return Math.min(root.heightCap, notchContent.osdTargetHeight);
        if (root.localSendDragging)
            return 140;
        return root.widgetBoxHeight(root.presentation);
    }

    // ── Shape ────────────────────────────────────────────────────────────────
    /**
     * How far the concave corner reaches out from the body.
     *
     * Deliberately small: it is a transition into the bezel, not a feature of its own.
     * The old shape derived this from the corner radius, which made every rounding
     * change also change the island's width.
     *
     * The sculpted shell is the exception on purpose: its flare *is* the feature, a
     * long S reaching well past the body on each side, so it reserves that reach the
     * same way and every width measured elsewhere still means the straight body.
     */
    readonly property real filletSize: root.sculptedOpen ? root.sculptWing + root.sculptPad : Appearance.rounding.verysmall

    /**
     * The sculpted shell's S, sized from the resting face so the curve keeps its
     * proportions whatever height the island is set to: the flare reaches out
     * `sculptWing` past the body, the bottom corner eases back in over `sculptFoot`.
     */
    readonly property bool sculptedShape: IslandPolicy.shape === "sculpted"
    /** The S only exists where the shell meets an edge; below a top bar it is a plain notch. */
    readonly property bool sculptedFlare: root.sculptedShape && root.attachedToEdge
    /**
     * The dashboard is a grid of tiles reaching into every corner: it wears the
     * default shell, wings folded and the foot back to the body's radius, rather
     * than an S cutting into its corner tiles.
     */
    readonly property bool sculptedOpen: root.sculptedFlare && !root.dashboardActive
    readonly property real sculptWing: Math.round(root.restingHeight * 1.25)
    readonly property real sculptFoot: Math.round(root.restingHeight * 1.1)
    /**
     * Side room for the activities' own faces taller than the resting one
     * (notifications, Bluetooth, battery, live activities): the S's foot eases in
     * much further than a corner radius, and content laid out edge to edge ran into
     * it. Part of the reserve only - the S itself stays where it is, so the body
     * simply grows by the margin. Never for the surfaces the island hosts (dashboard,
     * search, wallpapers, session, askpass, switcher, overview): they size themselves
     * to the screen and are used, not glanced at.
     */
    readonly property real sculptPad: root.sculptedOpen && !root.explicitSurfaceActive
        && root.targetHeight > root.restingHeight + 2
        ? Math.round(root.sculptFoot * 0.6) : 0
    /**
     * How far the sculpted shell is unfolded, animated: the layout reserve
     * (`filletSize`) moves at once and the container's width already animates it,
     * but the drawn wings and foot have no Behavior of their own to ride.
     */
    property real sculptAmount: root.sculptedOpen ? 1 : 0
    Behavior on sculptAmount {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    /**
     * The sculpted shell's bubbles sit low beside the body - under the wing, where
     * there is room - but never past the island's bottom: the bubble's lower edge
     * lines up with the resting body's.
     */
    readonly property real sculptBubbleDrop: root.sculptedFlare
        ? Math.max(0, Math.floor((root.restingHeight - root.bubbleDiameter) / 2)) : 0
    /**
     * Extra air beside the body so the bubble clears the wing above it: the S is
     * measured, not guessed - every height the circle spans is checked against the
     * resting silhouette (`sculptReference`), so it follows the island's height,
     * the bubble's size and the curve's tuning alike.
     */
    readonly property real sculptBubbleNudge: {
        if (!root.sculptedFlare || !sculptReference.sculptedGeometry)
            return 0;
        const r = root.bubbleDiameter / 2;
        const cy = root.restingHeight / 2 + root.sculptBubbleDrop;
        const bodyHalf = sculptReference.width / 2 - sculptReference.clampedShoulder;
        const clearance = 5;
        const base = Math.max(8, Appearance.sizes.hyprlandGapsOut) + r;
        let need = 0;
        for (let i = 0; i <= 16; i++) {
            const y = Math.max(0, cy - r) + (Math.min(cy + r, root.restingHeight) - Math.max(0, cy - r)) * i / 16;
            const out = sculptReference.halfWidthAt(y) - bodyHalf;
            const dy = y - cy;
            need = Math.max(need, out + clearance + Math.sqrt(Math.max(0, r * r - dy * dy)));
        }
        return Math.max(0, Math.ceil(need - base));
    }

    /** The resting silhouette, never drawn: what the bubbles' placement measures. */
    NotchShape {
        id: sculptReference
        visible: false
        width: 2 * root.sculptWing + 200
        height: root.restingHeight
        shoulder: root.sculptWing
        attached: true
        sculpted: root.sculptedFlare
        flareDepth: root.restingHeight / 2
        foot: root.sculptFoot
        bottomRadius: Math.min(root.restingHeight / 2, Appearance.rounding.large)
        slant: 1
    }

    /**
     * The body's rounding: a capsule while short, a card once tall - one
     * continuous function of the *animated* height, with one cap for every
     * face. Derived directly, it is always right for the size on screen;
     * behind its own Behavior it restarted on every frame of the height
     * morph and the bottom corners only caught up once the surface stopped
     * growing.
     */
    readonly property real bodyRadius: Math.min(container.height / 2, Appearance.rounding.large)

    /**
     * Whether the notch meets the screen edge - a matter of where it sits, not of
     * whether it is showing. It used to follow `!hidden`, so the moment an auto-hiding
     * island began to collapse its top corners rounded and the fillets vanished, and it
     * shrank away as a detached pill instead of retracting into the edge. Only a notch
     * floating below a top bar is detached.
     */
    readonly property bool attachedToEdge: !root.pillShape && (root.centerInBar || !root.hasTopBar)

    // ── Shell ────────────────────────────────────────────────────────────────
    /**
     * The "island" shell: a pill that floats free of every edge, iOS style.
     *
     * Same faces, same sizes and the same morph as the notch; what differs is the
     * outside. Every corner is round, there are no shoulders, and hiding is a vertical
     * slide out of view instead of a retract into the edge - the pill keeps its shape
     * the whole way.
     */
    readonly property bool pillShape: IslandPolicy.shape === "island"

    /**
     * Where the top edge of the shown surface sits. Independent of the surface's size,
     * so anything sized from it (the dashboard's height cap) cannot loop back into it.
     */
    readonly property real surfaceTop: {
        let top = 0;
        if (root.hasTopBar && !root.centerInBar)
            top = Appearance.sizes.barHeight;
        else if (root.centerInBar)
            top = root.barBodyInset;
        else if (root.usingWrappedFrame)
            top = Config.options.appearance.wrappedFrameThickness;
        return root.pillShape ? top + root.pillInset : top;
    }

    /**
     * The visible bar's box, which is not the bar window's.
     *
     * Float holds the bar a gap away from all four screen edges and
     * `Appearance.sizes.barHeight` counts those two vertical gaps, so a pill placed and
     * sized from the window alone sat a gap too high and stood a gap too tall for the
     * body it was meant to rest in. Every other style welds the bar to the edge, where
     * the two boxes are the same and these fall back to what they always were.
     */
    readonly property real barBodyInset: (root.centerInBar && !BarPlacement.vertical
        && BarInteraction.cornerStyle === 1) ? Appearance.sizes.hyprlandGapsOut : 0
    readonly property real barBodyHeight: Appearance.sizes.barHeight - 2 * root.barBodyInset

    /** Gap between a pill and whatever it floats under (the screen edge or the bar). */
    readonly property real pillInset: root.centerInBar ? 2 : Appearance.sizes.hyprlandGapsOut
    /** A resting pill in the bar centre fits inside the bar, like the bar's own pills. */
    readonly property real pillRestHeight: Math.max(24, root.barBodyHeight - 2 * root.pillInset)

    // ── Placement ────────────────────────────────────────────────────────────
    readonly property bool centerInBar: IslandPolicy.centerInBar
    readonly property bool hasBarHere: GlobalStates.isScreenAllowedForBar(win.screen)
    readonly property bool hasTopBar: GlobalStates.barOpen && !BarPlacement.vertical && !BarPlacement.bottom && root.hasBarHere
    readonly property bool usingWrappedFrame: Config.options.appearance.fakeScreenRounding === 3
        && (!Config.options.bar.onlyShowOnSingleMonitor || root.hasBarHere)

    readonly property bool fullscreenHere: {
        if (!win.screen)
            return false;
        // The same check the bar and the screen corners use, for the same reasons:
        // it counts a fullscreen window on the special workspace - a scratchpad
        // pulled over the monitor - and it reads the client list rather than a
        // workspace's own toplevels, which the arranger's renumbering leaves
        // stale. The old local scan of `Hyprland.workspaces` saw neither, so a
        // fullscreen video in the scratchpad left the island sitting on top of it.
        return HyprlandData.monitorHasFullscreenWindow(win.screen.name);
    }

    /** Over a fullscreen window the island drops in for the OSD alone: no bubbles. */
    readonly property bool fullscreenOsdOnly: root.fullscreenHere && !root.hidden && root.pagedId === "osd"

    readonly property bool autoHide: Config.options.bar.floatingNotch.autoHide ?? false

    // ── OLED saver ───────────────────────────────────────────────────────────
    /**
     * The Always On Display (the OLED saver) shows only the lock's widgets: the island
     * fades out with the black coming up, then its window unmaps (see `win.visible`),
     * the same way it is gone on the lock. Waking the AOD maps it and fades it back.
     */
    // Read from the target, not from `win.screen`: the window's screen is re-evaluated
    // when it unmaps, and the unmap below depends on this.
    readonly property bool oledSaverHere: !!root.targetScreen
        && (GlobalStates.oledSaverMonitors ?? []).includes(root.targetScreen.name)
    property real oledFade: root.oledSaverHere ? 0 : 1
    // The screen the island lives on: the focused one, or the pinned one.
    readonly property var targetScreen: {
        if (!Config.options.bar.floatingNotch.onlyShowOnSingleMonitor) {
            const focused = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
            return Quickshell.screens.find(s => s.name === focused)
                ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null);
        }
        const pinned = Config.options.bar.floatingNotch.singleMonitorName;
        return Quickshell.screens.find(s => s.name === pinned)
            ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null);
    }
    Behavior on oledFade {
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        }
    }
    property bool edgeRevealed: false

    /**
     * Slid out of view.
     *
     * In bar-centre mode the notch never slides: it grows and shrinks in place, because
     * anything that leaves the bar's centre empty for a frame shows a hole in the bar.
     */
    readonly property bool hidden: {
        if (notchMotion.holdOpen)
            return false;
        // Alt+Tab included: over a fullscreen window and under auto-hide alike, the
        // switcher is the reason the user is looking at the island.
        if (root.searchActive || root.wallpaperActive || root.sessionActive || root.dashboardPinned
                || root.windowSwitcherActive)
            return false;
        // A password prompt is never hidden: not by auto-hide, not by a fullscreen window.
        if (root.askpassActive || (controller.sources.askpass && controller.sources.askpass.active))
            return false;
        // A drop target has to be visible to be a target, and no hover signal arrives
        // during a drag to reveal it.
        if (controller.sources.localSend.dragHovering)
            return false;
        // A prompter being read is the point of the screen: the session holds the
        // island out — over a fullscreen window included, because presenting from
        // the island is exactly what a fullscreen recording looks like. Its own
        // `holdVisible` switch decides, and a text drag hovering the drop area.
        if (controller.sources.teleprompter?.holdsSurface ?? false)
            return false;
        // A text drag heading for the island must find the island: no hover
        // signal fires mid-drag, so the panel's own drag flag reveals it.
        if (GlobalStates.islandTextDragActive)
            return false;
        // Over a fullscreen window the island only drops in for the OSD, which lives
        // in it; "hide OSD when fullscreen" already stops the OSD from opening at all.
        if (root.fullscreenHere)
            return root.pagedId !== "osd";
        if (root.autoHide)
            return !root.edgeRevealed && !hoverIntent.hovered && !root.hoverLinger
                && !root.eventRevealed && !root.hasUrgentActivity
                // Bubbles hang from the island: it stays while one is being read.
                && !root.anyBubbleHovered && root.expandedBubbleId === "";
        if (root.centerInBar)
            return false;
        // Without auto-hide only the resting face hides, so the island is not a
        // permanent bar the user never asked for.
        // Nor while the bubbles hold something: the island is what they hang from.
        return (root.pagedId === "" || root.pagedId === "clock") && root.bubbleHeld.length === 0
            && root.sideBound.length === 0
            ? !root.edgeRevealed && !hoverIntent.hovered : false;
    }

    /** Something is genuinely happening, as opposed to the clock being on screen. */
    readonly property bool hasLiveActivity: controller.activities.some(activity => activity.id !== "clock")

    // ── Event-driven reveal (auto-hide) ──────────────────────────────────────
    /**
     * An auto-hiding island shows *events*, not state.
     *
     * It used to stay out while any activity was present, so a paused track or an idle
     * agent kept it on screen indefinitely. Now it appears when something happens - an
     * activity arriving, a transient firing again, playback starting, a new track - for
     * `eventRevealMs`, and then retracts. Interrupts (a notification, the volume OSD)
     * hold it for as long as they last; they are short-lived by definition.
     */
    readonly property int eventRevealMs: 4000
    readonly property bool hasUrgentActivity: controller.activities.some(activity => activity.tier === "interrupt")
    property bool eventRevealed: false
    property string eventId: ""
    property var _seenRevisions: ({})

    function wantsReveal(activityId) {
        // Media is present while paused; only playing media is worth showing.
        if (activityId === "media")
            return MprisController.activePlayer ? MprisController.activePlayer.isPlaying : false;
        return true;
    }

    function noteActivityEvents() {
        const seen = {};
        let latest = "";
        let latestAt = -1;
        const list = controller.activities;
        for (let i = 0; i < list.length; i++) {
            const activity = list[i];
            if (activity.id === "clock")
                continue;
            seen[activity.id] = activity.revision;
            const previous = root._seenRevisions[activity.id];
            if (previous !== undefined && previous === activity.revision)
                continue;
            if (!root.wantsReveal(activity.id))
                continue;
            if (activity.arrivedAt >= latestAt) {
                latestAt = activity.arrivedAt;
                latest = activity.id;
            }
        }
        root._seenRevisions = seen;
        // Bulk restores after a boot, a reload or an unlock are not events.
        if (latest === "" || IslandPolicy.quietWindowActive)
            return;
        root.eventId = latest;
        root.eventRevealed = true;
        eventRevealTimer.restart();
    }

    Connections {
        target: controller
        function onActivitiesChanged() {
            root.noteActivityEvents();
            root.updateBubbles();
        }
    }

    property Timer eventRevealTimer: Timer {
        id: eventRevealTimer
        interval: root.eventRevealMs
        repeat: false
        onTriggered: {
            // Reading it keeps it: the reveal ends when the pointer leaves, not under it.
            if (hoverIntent.hovered) {
                eventRevealTimer.restart();
                return;
            }
            root.eventRevealed = false;
        }
    }

    /**
     * A short linger after the pointer leaves. Hiding the instant it left made the
     * island vanish under a pointer that had only drifted off its edge.
     */
    property bool hoverLinger: false
    Connections {
        target: hoverIntent
        function onHoveredChanged() {
            // The suppression from an interrupt or search takeover ends once the pointer
            // leaves; only the explicit surfaces keep it past that, so a notification or
            // an OSD still on screen does not silence the island's own hover.
            if (!hoverIntent.hovered && !root.explicitSurfaceActive)
                root.expandSuppressed = false;
            if (!hoverIntent.hovered)
                root.faceClosedUnderPointer = false;
            if (hoverIntent.hovered) {
                hoverLingerTimer.stop();
                root.hoverLinger = true;
            } else {
                hoverLingerTimer.restart();
            }
        }
    }
    property Timer hoverLingerTimer: Timer {
        id: hoverLingerTimer
        interval: IslandPolicy.collapseGraceMs
        repeat: false
        onTriggered: root.hoverLinger = false
    }

    property Timer edgeHideTimer: Timer {
        interval: IslandPolicy.collapseGraceMs
        repeat: false
        onTriggered: root.edgeRevealed = false
    }

    // ── Auxiliary bubbles ────────────────────────────────────────────────────
    /**
     * Round surfaces beside the island that activities move out into.
     *
     * Media or a workspace change arrives, takes the island for its settle window (the
     * registry's `settleMs`), and then - since the island already had something to show,
     * even if only the clock - moves out into a bubble and leaves the island to it. A
     * bubble is a glance, not a second island: hovering it opens its activity in the
     * island, and the island expanding calls the bubbles back in. That keeps one place
     * where things expand, and none of the side-slot arbitration the cluster style
     * needs.
     *
     * There is one slot per activity the bubble may take, so media and the workspace
     * change can sit out at once: the first to settle takes the island's right, the
     * second its left. Past the two sides an arrival chains out of the bubbles already
     * there, on whichever side stands out less far (see `bubbleSideSpan`): bubbles are
     * not all one width, and dealt by count a side of pills reached twice as far as a
     * side of circles. Slots stick: an activity keeps its slot and its side while it is
     * present, unless the row has grown lopsided enough to be worth a move (see
     * `rebalanceBubbles`) - and never under the user's pointer.
     */
    readonly property bool bubbleEnabled: IslandPolicy.auxiliaryBubble
    /** One entry per slot, "" for a hole. The index fixes the side and the chain. */
    readonly property int bubbleSlotCount: IslandPolicy.bubbleActivities.length
    property var bubbleSlots: []
    // Keep the logical slot number even when the opposite side has no bubble.
    // ListModel updates preserve existing delegates and their animation clocks.
    property ListModel bubbleDelegateModel: ListModel {}

    function bubbleAtSlot(slotNumber) {
        for (let i = 0; i < bubbleDelegateModel.count; ++i) {
            if (bubbleDelegateModel.get(i).slotNumber === slotNumber)
                return bubbleRepeater.itemAt(i);
        }
        return null;
    }

    function syncBubbleDelegates() {
        for (let i = bubbleDelegateModel.count - 1; i >= 0; --i) {
            const slotNumber = bubbleDelegateModel.get(i).slotNumber;
            const bubble = bubbleRepeater.itemAt(i);
            // An outer bubble still returning needs its inner anchor even after
            // that anchor itself has reached zero.
            let hasOuterBubble = false;
            for (let j = i + 1; j < bubbleDelegateModel.count; ++j) {
                const other = bubbleDelegateModel.get(j).slotNumber;
                if (other > slotNumber && other % 2 === slotNumber % 2) {
                    hasOuterBubble = true;
                    break;
                }
            }
            if (!(root.bubbleSlots[slotNumber] ?? "") && !hasOuterBubble
                    && (!bubble || bubble.progress <= 0.001))
                bubbleDelegateModel.remove(i);
        }
        for (let slotNumber = 0; slotNumber < root.bubbleSlots.length; ++slotNumber) {
            if (!root.bubbleSlots[slotNumber])
                continue;
            let at = 0;
            while (at < bubbleDelegateModel.count && bubbleDelegateModel.get(at).slotNumber < slotNumber)
                ++at;
            if (at === bubbleDelegateModel.count || bubbleDelegateModel.get(at).slotNumber !== slotNumber)
                bubbleDelegateModel.insert(at, { slotNumber: slotNumber });
        }
    }
    onBubbleSlotsChanged: Qt.callLater(root.syncBubbleDelegates)

    // ── Stacked bubbles: a pile a side instead of a chain ────────────────────
    readonly property bool bubbleStacked: IslandPolicy.bubbleStacked
    /** Each side's pile, front first. Which side is the activity's own (see StackOrder.sideOf). */
    property var bubbleStacks: StackOrder.emptyOrder()
    /** The bubble the user put in front of each pile: news waits behind it until it leaves. */
    property var bubbleChosen: ({ right: "", left: "" })
    /** Everything seated beside the island, whichever way it is laid out. */
    readonly property var seatedBubbles: root.bubbleStacked
        ? root.bubbleStacks.right.concat(root.bubbleStacks.left) : root.bubbleSlots

    /**
     * A side's pile as it is drawn, front first. A bubble with something to say, or with
     * its card open, stands in front for the while without losing its place.
     */
    function shownStack(side) {
        const list = root.bubbleStacks[side].filter(id => root.bubbleAway.indexOf(id) === -1);
        const lead = list.indexOf(root.expandedBubbleId) !== -1 ? root.expandedBubbleId : (bubbleNews.current?.id ?? "");
        return StackOrder.focus(list, lead);
    }

    BubbleNews {
        id: bubbleNews
        active: root.bubbleStacked && root.bubbleEnabled && IslandPolicy.bubbleNews
        ready: !root.anyBubbleHovered && root.expandedBubbleId === "" && root.bubblesOut && !GlobalStates.screenLocked
        held: root.anyBubbleHovered
        onEnded: id => root.requestBubbleCollapse(id)
        onIdsChanged: root.updateBubbles()
    }
    /** The island is at rest, with its bubbles beside it. */
    readonly property bool bubblesOut: root.bubbleEnabled && !root.expanded && !root.largePageActive && !root.dashboardActive
        && !root.hidden && !root.fullscreenOsdOnly

    function setBubbleStack(side, ids) {
        const next = { right: root.bubbleStacks.right, left: root.bubbleStacks.left };
        next[side] = ids;
        if (!StackOrder.sameOrder(next, root.bubbleStacks))
            root.bubbleStacks = next;
    }

    function updateStacks() {
        const now = Date.now();
        const eligible = IslandPolicy.bubbleActivities;
        const present = [];
        let wait = -1;
        for (const id of eligible) {
            const activity = controller.activities.find(entry => entry.id === id);
            const speaks = bubbleNews.ids.indexOf(id) !== -1;
            if (!activity && !speaks)
                continue;
            if (activity && !speaks && root.seatedBubbles.indexOf(id) === -1) {
                // The rules an arrival waits by are the chain's: see `updateBubbles`.
                if (controller.holdsCenter(activity) || (root.expanded && root.pagedId === id))
                    continue;
                const settle = IslandPolicy.bubbleDirectActivities.indexOf(id) === -1 ? (activity.settleMs || 0) : 0;
                const left = settle - (now - (activity.arrivedAt || 0));
                if (left > 0) {
                    wait = wait < 0 ? left : Math.min(wait, left);
                    continue;
                }
            }
            present.push(id);
        }
        // An open card, or the pile under the pointer, keeps its front as a chosen one does.
        const held = {};
        for (const side of ["right", "left"]) {
            const front = root.bubbleStacks[side][0] ?? "";
            const busy = front !== "" && (front === root.expandedBubbleId || root.bubblePointers[side === "right" ? 0 : 1] === true);
            held[side] = busy ? front : root.bubbleChosen[side];
        }
        const next = StackOrder.arrange(root.bubbleStacks, present, eligible, held);
        if (!StackOrder.sameOrder(next, root.bubbleStacks))
            root.bubbleStacks = next;
        if (wait > 0) {
            bubbleSettleTimer.interval = Math.ceil(wait) + 20;
            bubbleSettleTimer.restart();
        }
    }

    /** Brings a bubble to the front, and an open card on to it. */
    function focusBubble(side, activityId) {
        // The hand decides from here on, not what a bubble had to say.
        bubbleNews.dismiss();
        const chosen = Object.assign({}, root.bubbleChosen);
        chosen[side] = activityId;
        root.bubbleChosen = chosen;
        const wasOpen = root.expandedBubbleId !== "";
        root.setBubbleStack(side, StackOrder.focus(root.bubbleStacks[side], activityId));
        if (wasOpen)
            root.expandedBubbleId = IslandRegistry.hasExpanded(activityId) ? activityId : "";
    }
    /** `index` counts the bubbles on show; one away holding the centre keeps its own place. */
    function moveBubble(side, activityId, index) {
        const at = root.shownStack(side).filter(id => id !== activityId)[index];
        bubbleNews.dismiss();
        const rest = root.bubbleStacks[side].filter(id => id !== activityId);
        root.setBubbleStack(side, StackOrder.moveTo(root.bubbleStacks[side], activityId, at ? rest.indexOf(at) : rest.length));
        root.chooseFront(side);
    }
    function cycleBubbles(side, step) {
        bubbleNews.dismiss();
        root.setBubbleStack(side, StackOrder.cycle(root.bubbleStacks[side], step));
        root.chooseFront(side);
    }
    function chooseFront(side) {
        const chosen = Object.assign({}, root.bubbleChosen);
        chosen[side] = root.bubbleStacks[side][0] ?? "";
        root.bubbleChosen = chosen;
    }

    // One way of laying them out never leaves its claims behind for the other.
    onBubbleStackedChanged: {
        root.expandedBubbleId = "";
        root.bubblePointers = [];
        root.bubbleReaches = [];
        root.bubbleStacks = StackOrder.emptyOrder();
        root.bubbleChosen = { right: "", left: "" };
        root.updateBubbles();
    }
    /**
     * Seated activities holding the island's centre for the moment (a turn announced, an
     * agent asking): their bubble goes in, but they keep their place in the chain.
     *
     * Freeing the slot sent every bubble chained beyond it home and out again one place
     * closer in, and the activity came back at the chain's tip - two bubbles traded
     * places and a third blinked, for an announcement.
     */
    readonly property var bubbleAway: root.seatedBubbles.filter(id => id !== ""
        && controller.activities.some(activity => activity.id === id && controller.holdsCenter(activity)))
    readonly property var bubbleHeld: root.seatedBubbles.filter(id => id !== "" && root.bubbleAway.indexOf(id) === -1)

    function updateBubbles() {
        if (!root.bubbleEnabled || root.bubbleStacked)
            root.bubbleSlots = [];
        if (!root.bubbleEnabled) {
            root.bubbleStacks = StackOrder.emptyOrder();
            return;
        }
        if (root.bubbleStacked) {
            root.updateStacks();
            return;
        }
        const list = controller.activities;
        const now = Date.now();
        // The table always carries every slot, so a delegate never reads past its end.
        // A held activity keeps its slot while it is present; a slot whose chain parent
        // has been freed gives its activity back, and the pass below may seat it again
        // closer in.
        const slots = [];
        // Something demanding an answer (an agent asking for approval) is never a
        // glance: it comes back to the island for as long as it asks.
        const seatable = id => list.some(activity => activity.id === id && !controller.holdsCenter(activity));
        // One already seated keeps its slot while it holds the centre (see `bubbleAway`).
        const present = id => list.some(activity => activity.id === id);
        const eligible = IslandPolicy.bubbleActivities;
        for (let i = 0; i < root.bubbleSlotCount; i++) {
            const held = root.bubbleSlots[i] ?? "";
            // A held activity keeps its slot while it is present *and* still eligible:
            // turning an activity's bubble off in Settings must call its bubble home,
            // not wait for the activity to end on its own.
            const alive = held !== "" && eligible.indexOf(held) !== -1 && present(held);
            const anchored = i < 2 || slots[i - 2] !== "";
            slots.push(alive && anchored ? held : "");
        }
        let wait = -1;
        for (let e = 0; e < eligible.length; e++) {
            const id = eligible[e];
            if (slots.some(held => held === id))
                continue;
            const activity = list.find(entry => entry.id === id);
            if (!activity || !seatable(id))
                continue;
            // Never pulled out from under the pointer while it is open in the island.
            if (root.expanded && root.pagedId === id)
                continue;
            // A direct activity leaves the moment it arrives: its bubble is the whole
            // announcement, so it never holds the centre for the settle window.
            const settle = IslandPolicy.bubbleDirectActivities.indexOf(id) === -1
                ? (activity.settleMs || 0) : 0;
            const left = settle - (now - (activity.arrivedAt || 0));
            if (left > 0) {
                wait = wait < 0 ? left : Math.min(wait, left);
                continue;
            }
            const slot = root.bubbleSlotFor(slots);
            if (slot < 0)
                continue;
            slots[slot] = id;
        }
        root.rebalanceBubbles(slots);
        root.bubbleSlots = slots;
        if (wait > 0) {
            bubbleSettleTimer.interval = Math.ceil(wait) + 20;
            bubbleSettleTimer.restart();
        }
    }

    /**
     * What each activity's bubble weighs, in pixels: the width its glance last asked to
     * be weighed by (see `balanceWidth`), kept while the bubble is in - the glance is
     * unloaded then, and the row must not be re-dealt as circles behind an open island.
     * One never seen counts as a circle until its glance says.
     *
     * Written in place and read only when the table is dealt: nothing binds to it.
     */
    property var bubbleWeights: ({})
    function bubbleWeightOf(id) {
        return root.bubbleWeights[id] ?? root.bubbleDiameter;
    }
    /**
     * A glance's word on its weight. One that has not left the island yet is dealt
     * again at once, where no one sees it: the seat it was given was a guess. One that
     * is out waits for the change to last (`bubbleBalanceTimer`).
     */
    function noteBubbleWeight(id, width, unseen) {
        // A clock's digits change its pill by a pixel or two: not a change of shape.
        if (Math.abs(root.bubbleWeightOf(id) - width) < root.bubbleDiameter / 4)
            return;
        root.bubbleWeights[id] = width;
        if (unseen)
            Qt.callLater(root.updateBubbles);
        else
            bubbleBalanceTimer.restart();
    }
    /**
     * A bubble that changed shape while out (a timer started or paused) moves the row
     * only if it stays that way: started and stopped again within the moment, it sent
     * a bubble across the island and back.
     */
    property Timer bubbleBalanceTimer: Timer {
        id: bubbleBalanceTimer
        interval: 1500
        repeat: false
        onTriggered: root.updateBubbles()
    }

    /** How far a side's chain (0 right, 1 left) stands out from the body, in pixels. */
    function bubbleSideSpan(slots, side) {
        let span = 0;
        for (let i = side; i < slots.length; i += 2) {
            if (slots[i] !== "")
                span += root.bubbleGap + root.bubbleWeightOf(slots[i]);
        }
        return span;
    }

    /**
     * The first hole in a side's chain, or -1 when it is full. A chain has no gaps (a
     * bubble whose parent left is unseated first), so the hole's parent is seated: a
     * chained bubble with no parent would hang from nothing.
     */
    function freeBubbleSlot(slots, side) {
        for (let i = side; i < slots.length; i += 2) {
            if (slots[i] === "")
                return i;
        }
        return -1;
    }

    /**
     * The slot an arrival takes: the end of the chain that stands out less far, so the
     * island stays in the middle of its row. Level, the right first, as the first
     * bubble always has.
     */
    function bubbleSlotFor(slots) {
        const right = root.freeBubbleSlot(slots, 0);
        const left = root.freeBubbleSlot(slots, 1);
        if (right < 0 || left < 0)
            return Math.max(right, left);
        const lean = root.bubbleSideSpan(slots, 0) - root.bubbleSideSpan(slots, 1);
        if (Math.abs(lean) < 1)
            return Math.min(right, left);
        return lean < 0 ? right : left;
    }

    /**
     * Deals the row again once it has grown lopsided.
     *
     * Slots stick, so a bubble leaving, or one widening into a pill, left the island
     * with a long reach on one side and little on the other. Every way of splitting the
     * seated bubbles between the sides is weighed, and the most level one wins - moving
     * only a chain's tip could not get there: a pill beyond a circle, with a circle
     * opposite, only mirrored across, when the level row is the pill alone and the two
     * circles together. Bubbles staying on a side keep their order, those crossing join
     * the far end of the other, so nothing hangs from nothing.
     *
     * A deal is taken only when the row ends up clearly more level than it was: a move
     * is a bubble going home and coming out again, not worth a few pixels, and with no
     * margin two bubbles of a width would trade sides for ever. Of the deals that clear
     * it, every bubble moved counts against one. Never the one under the pointer, the
     * one open, or one away holding the centre, nor anything between it and the island:
     * those move once they are let go of (see the handlers below).
     */
    function rebalanceBubbles(slots) {
        const worthwhile = root.bubbleDiameter * 0.75;
        const seated = [];
        for (let i = 0; i < slots.length; i++) {
            if (slots[i] !== "")
                seated.push({ id: slots[i], slot: i, side: i % 2,
                    weight: root.bubbleGap + root.bubbleWeightOf(slots[i]) });
        }
        // A held bubble keeps its slot, so everything inside it on its side stays too.
        for (const held of seated) {
            if (root.bubbleAway.indexOf(held.id) === -1 && root.bubblePointers[held.slot] !== true
                    && root.expandedBubbleId !== held.id)
                continue;
            for (const entry of seated) {
                if (entry.side === held.side && entry.slot <= held.slot)
                    entry.locked = true;
            }
        }

        const sideOf = (mask, k) => (mask >> k) & 1;
        let current = 0;
        seated.forEach((entry, k) => current |= entry.side << k);
        const offOf = mask => Math.abs(seated.reduce((lean, entry, k) =>
            lean + (sideOf(mask, k) === 0 ? entry.weight : -entry.weight), 0));
        // Stayers first in their order, then the arrivals from across: `seated` is in
        // slot order, which is inside-out on either side.
        const layoutOf = mask => {
            const layout = [];
            for (let side = 0; side < 2; side++) {
                const order = seated.filter((entry, k) => sideOf(mask, k) === side && entry.side === side)
                    .concat(seated.filter((entry, k) => sideOf(mask, k) === side && entry.side !== side));
                order.forEach((entry, place) => layout.push({ entry: entry, slot: side + 2 * place }));
            }
            return layout;
        };

        const deals = [];
        for (let mask = 0; mask < (1 << seated.length); mask++) {
            if (!seated.some((entry, k) => entry.locked && sideOf(mask, k) !== entry.side))
                deals.push({ mask: mask, off: offOf(mask) });
        }
        // Only near the most level deal: one a move cheaper but well off level would be
        // dealt again on the next pass, the row moving twice for one change.
        const level = Math.min(...deals.map(deal => deal.off));
        const limit = Math.min(offOf(current) - worthwhile, level + root.bubbleDiameter / 4);
        let best = null;
        for (const deal of deals) {
            const off = deal.off;
            if (off > limit)
                continue;
            const layout = layoutOf(deal.mask);
            const moved = layout.filter(place => place.slot !== place.entry.slot).length;
            const cost = off + moved * root.bubbleDiameter / 4;
            if (best === null || cost < best.cost)
                best = { cost: cost, layout: layout };
        }
        if (best === null)
            return;
        for (let i = 0; i < slots.length; i++)
            slots[i] = "";
        for (const place of best.layout)
            slots[place.slot] = place.entry.id;
    }
    // A bubble held in place by the pointer or by being open moves once it is let go of.
    onAnyBubbleHoveredChanged: if (!root.anyBubbleHovered) Qt.callLater(root.updateBubbles)
    onExpandedBubbleIdChanged: if (root.expandedBubbleId === "") Qt.callLater(root.updateBubbles)

    onBubbleEnabledChanged: root.updateBubbles()
    // Turning an activity's bubble off (Settings) re-seats the table at once, so the
    // bubble that just lost its eligibility is called home without waiting for the
    // next activity change.
    Connections {
        target: IslandPolicy
        function onBubbleActivitiesChanged() {
            root.updateBubbles();
        }
    }

    // A reload starts with the activities already present, which is no change at all.
    Component.onCompleted: {
        Qt.callLater(root.updateBubbles);
        GlobalStates.islandWindow = win;
    }
    Component.onDestruction: {
        if (GlobalStates.islandWindow === win)
            GlobalStates.islandWindow = null;
    }
    // An activity skipped because it was open gets its turn once the island closes.
    onExpandedChanged: {
        if (root.expanded)
            return;
        root.dashboardClicked = false;
        Qt.callLater(root.updateBubbles);
    }

    property Timer bubbleSettleTimer: Timer {
        id: bubbleSettleTimer
        repeat: false
        onTriggered: root.updateBubbles()
    }

    /**
     * How far the island has grown over its bubbles, 0 to 1.
     *
     * The island opening - expanded, search, the dashboard - calls the bubbles in, and
     * closing lets them out again. Either way they move on this and not on a clock of
     * their own: it is read off the body's *animated* size, so the bubbles and the body
     * are one movement by construction - whatever the island is growing into, at any
     * animation speed, with whatever curve the size animation picked, stalls included.
     *
     * A clock running beside the size animation was the first attempt. It shared the
     * duration and the curve on paper, but the two pick their curve from state that
     * flips on the same turn, and they did not always pick the same one: closing the
     * dashboard the bubbles were fully out with the body a fifth of the way from home.
     * It stays as the fallback for an island that opens without changing size, where
     * there is nothing to read.
     *
     * A bubble whose own activity takes the centre (an announced turn) rides it the same
     * way, alone: the island grows as that bubble goes into it, and shrinks as it comes
     * back out. On its own clock the island grew first with the bubble still out beside
     * it, so the whole row overshot by the bubble's width and pulled back; folding back,
     * the row dipped in and pushed out again. It starts when the activity takes the
     * centre, not when the island's face shows it: the body starts growing a few frames
     * before the face swaps, and read from then the bubble had missed most of it.
     */
    readonly property bool swallowing: root.expanded || root.largePageActive || root.dashboardActive
        || root.bubbleAway.length > 0
    /** A page the island grows into as far as the launcher does: the bubbles go in for all of them. */
    readonly property bool largePageActive: root.searchActive || root.wallpaperActive || root.sessionActive
        || root.windowSwitcherActive
    property real swallowClock: root.swallowing ? 1 : 0
    Behavior on swallowClock {
        NumberAnimation {
            duration: container.morphMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.standard
        }
    }
    /**
     * The width is what is read: the bubbles sit on the body's sides, and it is that
     * edge they are seen against. The height stands in when the width is not changing.
     */
    property real swallowFromWidth: 0
    property real swallowFromHeight: 0
    onSwallowingChanged: {
        root.swallowFromWidth = container.animatedWidth;
        root.swallowFromHeight = container.animatedHeight;
    }
    /** How far `now` is from `from` to `to`, or -1 when that is not this movement. */
    function swallowedAlong(from, now, to) {
        const span = to - from;
        // Opening grows and closing shrinks; anything else is not the bubbles' business.
        if (root.swallowing ? span < 8 : span > -8)
            return -1;
        const done = Math.max(0, Math.min(1, (now - from) / span));
        return done > 0.995 ? 1 : done;
    }
    /** How far each side of the body moves over this growth or shrink, in pixels. */
    readonly property real swallowSpan: Math.abs(root.targetWidth + 2 * root.filletSize - root.swallowFromWidth) / 2
    readonly property real swallow: {
        let done = root.swallowedAlong(root.swallowFromWidth, container.animatedWidth,
            root.targetWidth + 2 * root.filletSize);
        if (done < 0)
            done = root.swallowedAlong(root.swallowFromHeight, container.animatedHeight, root.targetHeight);
        if (done < 0)
            return root.swallowClock;
        return root.swallowing ? done : 1 - done;
    }

    // ── Expanded bubbles ─────────────────────────────────────────────────────
    /**
     * The activity whose bubble is open into a card of its own, or "".
     *
     * Only one thing is ever expanded - one bubble, or the island - so two surfaces
     * never grow into each other: a bubble may open only while the island is compact
     * and on its resting business (no search, no dashboard) and no other bubble is
     * open, and the island will not expand while a bubble is (see `expanded`).
     */
    property string expandedBubbleId: ""
    readonly property bool bubbleMayExpand: root.expandedBubbleId === "" && !root.expanded
        && !root.searchActive && !root.wallpaperActive && !root.sessionActive && !root.dashboardActive && !root.hidden
        && !root.windowSwitcherActive

    function requestBubbleExpand(activityId) {
        if (root.bubbleMayExpand && root.bubbleHeld.indexOf(activityId) !== -1)
            root.expandedBubbleId = activityId;
    }

    function requestBubbleCollapse(activityId) {
        if (GlobalStates.fileDragActive)
            return;
        if (root.expandedBubbleId === activityId)
            root.expandedBubbleId = "";
    }

    // An open bubble folds when its activity leaves it, and when anything bigger
    // takes over (search, the dashboard being pinned, the island hiding).
    onBubbleHeldChanged: {
        if (root.expandedBubbleId !== "" && root.bubbleHeld.indexOf(root.expandedBubbleId) === -1)
            root.expandedBubbleId = "";
    }
    onWallpaperActiveChanged: if (root.wallpaperActive) root.expandedBubbleId = ""
    onSessionActiveChanged: if (root.sessionActive) root.expandedBubbleId = ""
    onDashboardActiveChanged: if (root.dashboardActive) root.expandedBubbleId = ""
    // The comment above always promised this one and the handler never existed: the
    // bubble's own fold path cannot serve it, because an open card collapsing when
    // the island hides runs through `shown`, which the hidden island has already
    // taken away. Without this, `expandedBubbleId` outlives the card it belongs to
    // and vetoes every later retraction (`hidden` demands it be "").
    onHiddenChanged: if (root.hidden) root.expandedBubbleId = ""

    // ── What the bubbles report back ─────────────────────────────────────────
    // Each slot answers through a signal and the island keeps the aggregate: one
    // pointer count, one reach per side, one mask list. No pollers.

    property var bubblePointers: []
    function noteBubblePointer(index, over) {
        if ((root.bubblePointers[index] === true) === over)
            return;
        const list = root.bubblePointers.slice();
        list[index] = over;
        root.bubblePointers = list;
    }
    readonly property bool anyBubbleHovered: root.bubblePointers.some(over => over === true)
    /** What was copied leaves on a timer, but not from under the hand reaching for it. */
    readonly property bool clipboardHeld: root.anyBubbleHovered || root.expandedBubbleId === "clipboard"
    onClipboardHeldChanged: controller.sources.setHovered("clipboard", root.clipboardHeld)

    /** A bubble under the pointer always wins over the island around it. */
    readonly property bool pointerOnBody: !root.anyBubbleHovered

    property var bubbleReaches: []
    function noteBubbleReach(index, right, left) {
        const current = root.bubbleReaches[index];
        if (current && current[0] === right && current[1] === left)
            return;
        const list = root.bubbleReaches.slice();
        list[index] = [right, left];
        root.bubbleReaches = list;
    }
    function widestBubbleReach(edge) {
        let widest = 0;
        const list = root.bubbleReaches;
        for (let i = 0; i < list.length; i++) {
            const reach = list[i];
            if (reach && reach[edge] > widest)
                widest = reach[edge];
        }
        return widest;
    }
    readonly property real bubbleRightExtra: root.widestBubbleReach(0)
    readonly property real bubbleLeftExtra: root.widestBubbleReach(1)

    /** The mask entries of every bubble's hit target, whatever its side. */
    readonly property var bubbleMaskRegions: {
        const regions = [];
        for (let i = 0; i < bubbleRepeater.count; i++) {
            const slot = bubbleRepeater.itemAt(i);
            if (slot)
                regions.push(slot.maskRegion);
        }
        for (let i = 0; i < bubbleStackRepeater.count; i++) {
            const pile = bubbleStackRepeater.itemAt(i);
            if (pile)
                regions.push(...pile.maskRegions);
        }
        return regions;
    }

    /** A bar widget's size: the resting pill's height, in the bar or floating. */
    readonly property real bubbleDiameter: root.centerInBar ? root.pillRestHeight : IslandMotion.pillHeight - 6
    // Clear air between the two, even with tight window gaps.
    readonly property real bubbleGap: Math.max(8, Appearance.sizes.hyprlandGapsOut) + root.sculptBubbleNudge
    /** The height the bubble lines up with: the island's resting face, not whatever it grew to. */
    readonly property real bubbleRestHeight: (root.centerInBar && root.pillShape) ? root.pillRestHeight : IslandMotion.pillHeight

    readonly property int centerBarOpenMs: Math.round(450 * Appearance.animMultiplier)
    readonly property int centerBarCloseMs: Math.round(280 * Appearance.animMultiplier)
    property real centerBarProgress: (root.centerInBar && !root.hidden) ? 1.0 : 0.0
    Behavior on centerBarProgress {
        enabled: root.centerInBar
        NumberAnimation {
            duration: root.centerInBar && !root.hidden ? root.centerBarOpenMs : root.centerBarCloseMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
    }

    /**
     * A second chance at the keyboard for the launcher.
     *
     * This window is always mapped, and Hyprland (0.57) never grants the keyboard to a
     * mapped layer surface for switching to OnDemand - only mapping or switching to
     * Exclusive does. The keyboard arrives through the focus grab alone (see
     * `grabWidened` on the window). If it still has not arrived shortly after opening,
     * the grab is taken again with the island as its only window, which hands the
     * keyboard to the island whatever the pointer is over. Toggling the interactivity
     * instead, as this used to, is not a change Hyprland grants on.
     */
    property int keyboardNudgeTries: 0

    onSearchActiveChanged: {
        if (root.searchActive)
            root.expandedBubbleId = "";
        root.keyboardNudgeTries = 0;
        if (root.searchActive)
            keyboardGrantCheck.restart();
        else
            keyboardGrantCheck.stop();
    }

    Timer {
        id: keyboardGrantCheck
        interval: 180
        repeat: false
        onTriggered: {
            if (!root.searchActive || fullWindow.Window.active)
                return;
            if (root.keyboardNudgeTries >= 2)
                return;
            root.keyboardNudgeTries++;
            win.rearmGrab();
            notchContent.focusSearch();
            keyboardGrantCheck.restart();
        }
    }

    // The floating notch is always on the top edge, independently of
    // BarPlacement. Never carry a launcher grid or a password prompt along.
    LockEdgeMotion {
        id: notchMotion
        session: GlobalStates
        screenName: root.targetScreen?.name ?? ""
        bottom: false
        available: !!root.targetScreen && !root.oledSaverHere
        shown: available && !root.hidden && !root.largePageActive && !root.askpassActive
            && !root.windowSwitcherActive && !root.overviewVisible
        span: container.width
        thickness: container.height
        inset: container.y
    }

    PanelWindow {
        id: win

        screen: root.targetScreen

        // Mapped behind the lock too (notchMotion.alpha hides the content): mapping again on
        // unlock builds a new GL context and freezes the unlock animation.
        visible: !(root.oledSaverHere && root.oledFade <= 0)
        color: "transparent"
        /**
         * Always the screen's height; the mask keeps everything but the shape
         * click-through.
         *
         * It used to be 240px and grew to full height only while search was open. A
         * layer surface that changes size commits a new buffer, and the compositor
         * showed the island at its old place in the old buffer for one frame while the
         * new one was configured - the one-frame vertical hop at the start of every
         * search open. A constant size has nothing to reconfigure.
         */
        implicitHeight: win.screen ? win.screen.height : 1080

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:floatingNotch"
        // Search and the wallpaper browser are the states that type, so they are the
        // ones that take the keyboard - a notch that holds focus while merely showing a
        // track would swallow every shortcut in the session.
        //
        // OnDemand for all of them, never Exclusive. Exclusive was tried for the
        // wallpaper face to force the grant when the surface already had OnDemand for
        // another face, and it fights the focus grab below: asking for it moves the
        // keyboard off the grabbed window, the grab reports that as the pointer leaving,
        // and `onCleared` closed the picker in the same frame it opened - the picker
        // never appeared at all. Every face that types asks OnDemand instead, and a
        // change of face is the change Hyprland grants on.
        WlrLayershell.keyboardFocus: (root.wallpaperActive || root.searchActive || root.sessionActive
                || root.askpassActive || notchContent.dashboardWantsKeyboard)
            ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        anchors {
            top: true
            left: true
            right: true
        }

        // Only the shape itself takes input: the rest of this window sits over the
        // user's desktop and must stay click-through. While hidden, all that is left is
        // the sliver at the screen edge that reveals it again.
        mask: Region {
            item: {
                if (notchMotion.progress > 0)
                    return null;
                if (root.hidden)
                    return edgeSensor;
                // A grid that hangs outside the body needs the whole surface to accept
                // input; the integrated one is inside the island's own shape, which
                // maskTarget already covers.
                const outsideGrid = root.overviewVisible && !root.integratedOverview;
                // Real Gnome's window picker sits under the island and takes the pointer.
                return outsideGrid || root.realGnomeSearchOpen ? fullWindow : maskTarget;
            }
            // The bubbles take the pointer too, so hovering one can open the island.
            regions: notchMotion.progress > 0 ? [] : root.bubbleMaskRegions
        }

        Item {
            id: fullWindow
            anchors.fill: parent

            // With a grid hanging outside the body the whole window takes input, so a
            // click beside the launcher lands here instead of clearing the grab below.
            // Anything over the island or the grid is theirs and never reaches this.
            MouseArea {
                anchors.fill: parent
                enabled: root.searchActive
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressed: mouse => {
                    const inside = mouse.x >= container.x && mouse.x <= container.x + container.width
                        && mouse.y >= container.y && mouse.y <= container.y + container.height;
                    if (inside) {
                        mouse.accepted = false;
                        return;
                    }
                    GlobalStates.closeOverview();
                }
            }

            // Window coordinates are screen coordinates: the window spans the screen.
            Loader {
                anchors.fill: parent
                active: root.realGnome
                Component.onCompleted: setSource(Quickshell.shellPath("modules/ii/overview/RealGnomeWindowPicker.qml"), {
                    screenName: Qt.binding(() => root.targetScreen?.name ?? ""),
                    shown: Qt.binding(() => GlobalStates.overviewOpen && root.realGnomeSearchOpen
                        && GlobalStates.activeSearchQuery === "" && !GlobalStates.searchPanelActive
                        && !!root.realGnomeController && root.realGnomeController.progress > 0.9)
                })
            }

            Loader {
                active: root.realGnome
                readonly property var reserved: HyprlandData.monitors.find(m => m.name === (root.targetScreen?.name ?? ""))?.reserved ?? [0, 0, 0, 0]
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - reserved[3] - root.realGnomeIndicatorRoom / 2 - (item ? item.height / 2 : 0)
                Component.onCompleted: setSource(Quickshell.shellPath("modules/ii/overview/RealGnomeWorkspaceIndicator.qml"), {
                    screenName: Qt.binding(() => root.targetScreen?.name ?? ""),
                    shown: Qt.binding(() => GlobalStates.overviewOpen && root.realGnomeSearchOpen
                        && GlobalStates.activeSearchQuery === "" && !GlobalStates.searchPanelActive
                        && !!root.realGnomeController && root.realGnomeController.progress > 0.6)
                })
            }
        }

        // Moving the pointer to another monitor takes the focus - and so the grab -
        // away from this window, which used to read as a click away and closed the
        // search with the overview. With several monitors the clear is judged a
        // beat later: if the focused monitor changed meanwhile it was only a hop,
        // so the overview stays and the grab is taken again on the new monitor.
        property double monitorHopAt: 0
        property double grabClearedAt: 0
        property string grabClearedMonitor: ""
        property bool grabSuspended: false
        Connections {
            target: Hyprland
            function onFocusedMonitorChanged() {
                win.monitorHopAt = Date.now();
            }
        }
        Timer {
            id: grabClearJudge
            interval: 140
            onTriggered: {
                const now = Hyprland.focusedMonitor?.name ?? "";
                const hopped = now !== win.grabClearedMonitor || win.monitorHopAt >= win.grabClearedAt - 250;
                if (hopped && root.searchActive) {
                    win.grabSuspended = true;
                    grabRearm.restart();
                } else if (root.searchActive) {
                    GlobalStates.closeOverview();
                }
            }
        }
        Timer {
            id: grabRearm
            interval: 120
            onTriggered: {
                // Taken again on the new monitor with the island alone, like any grab.
                win.settleGrab();
                win.grabSuspended = false;
            }
        }

        // The dashboard joins the two that already grabbed: it is as much an open
        // surface as they are, and having the session menu inside it close on a
        // click away while the dashboard holding it would not was the tell.
        // Editing the grid is left out on purpose - a grab there would eat every
        // click outside without anything to close. An open detail page is not
        // editing: it pins the island against the pointer leaving, not against a click.
        // The wallpaper browser needs it too: the surface is only OnDemand, so
        // without the grab it had no keyboard until it was clicked.
        readonly property bool grabWanted: root.searchActive || root.sessionActive || root.wallpaperActive
            || (root.dashboardActive && !notchContent.dashboardGridEditing)
            || (root.askpassActive && root.askpassFocused)

        /**
         * Whether the grab may take in the shared windows (the bar, its popups, the OSK).
         *
         * The grab is what hands this window the keyboard: Hyprland gives it to the first
         * grab window whose surface holds the cursor, in no fixed order. With the bar in
         * the grab from the start, a cursor resting over the bar - right where the island
         * sits - put the keyboard on the bar: the launcher took clicks but no typing.
         * So the grab starts with the island alone and widens once the keyboard is here;
         * a later widening does not move the keyboard again.
         */
        property bool grabWidened: false
        readonly property bool keyboardHeld: fullWindow.Window.active
        onKeyboardHeldChanged: {
            if (win.keyboardHeld && win.grabWanted && !win.grabSuspended && !grabWidenTimer.running)
                win.grabWidened = true;
        }
        function settleGrab() {
            win.grabWidened = false;
            grabWidenTimer.restart();
        }
        onGrabWantedChanged: {
            if (win.grabWanted) {
                win.settleGrab();
            } else {
                grabWidenTimer.stop();
                win.grabWidened = false;
            }
        }
        // Long enough for the island-only grab to have reached the compositor before the
        // window's existing focus (from a face shown earlier) is taken as its result.
        Timer {
            id: grabWidenTimer
            interval: 60
            onTriggered: {
                if (win.keyboardHeld)
                    win.grabWidened = true;
            }
        }
        /// Takes the grab again with the island alone, which hands it the keyboard.
        function rearmGrab() {
            if (!win.grabWanted)
                return;
            win.grabWidened = false;
            win.grabSuspended = true;
            Qt.callLater(() => {
                win.settleGrab();
                win.grabSuspended = false;
            });
        }

        HyprlandFocusGrab {
            // Popups opened from inside the island (e.g. a tray item's menu in Active
            // apps) are separate Wayland windows registered in GlobalFocusGrab; without
            // them here, every click on such a menu counted as a click outside.
            windows: win.grabWidened ? [win, ...GlobalFocusGrab.persistent] : [win]
            active: !win.grabSuspended && win.grabWanted
            // A menu is a question put to the pointer, so clicking away is an answer -
            // and so is clicking away from the launcher, as it is everywhere else the
            // launcher is drawn.
            onCleared: {
                // A click away from a password prompt hands the keyboard back and
                // nothing more: the prompt stays until it is answered.
                if (root.askpassActive)
                    root.askpassFocused = false;
                if (root.sessionActive)
                    GlobalStates.sessionOpen = false;
                if (root.searchActive) {
                    if (Quickshell.screens.length > 1) {
                        win.grabClearedAt = Date.now();
                        win.grabClearedMonitor = Hyprland.focusedMonitor?.name ?? "";
                        grabClearJudge.restart();
                    } else {
                        GlobalStates.closeOverview();
                    }
                }
                if (root.wallpaperActive)
                    GlobalStates.wallpaperSelectorOpen = false;
                if (root.dashboardActive && !notchContent.dashboardGridEditing) {
                    // The page pins the dashboard; drop it first or the dismiss is ignored.
                    notchContent.closeDashboardPage();
                    root.dismissDashboard();
                }
            }
        }

        Item {
            id: maskTarget
            anchors.horizontalCenter: container.horizontalCenter
            anchors.top: container.top
            width: container.width
            height: container.height
        }

        // ── Auxiliary bubbles: the shapes, beneath the body ──────────────────
        // The fields draw only the necks and the bubbles; the body drawn over them
        // is the island's own, so the surfaces read as one body pulling apart.
        Repeater {
            id: bubbleRepeater
            model: root.bubbleDelegateModel
            AuxiliaryBubble {
                required property int slotNumber
                side: slotNumber % 2 === 0 ? "right" : "left"
                // Faded, not hidden: a bubble keeps its place and its hover.
                opacity: root.oledFade * (1 - notchMotion.fold) * notchMotion.alpha
                // Index 2 and beyond chain out of the bubble two places back.
                parentBubble: slotNumber < 2 ? null : root.bubbleAtSlot(slotNumber - 2)
                activityId: root.bubbleSlots[slotNumber] ?? ""
                away: root.bubbleAway.indexOf(root.bubbleSlots[slotNumber] ?? "") !== -1
                enabledState: root.bubbleEnabled
                islandHidden: root.hidden || root.fullscreenOsdOnly
                expanded: root.expanded
                searchActive: root.largePageActive
                dashboardActive: root.dashboardActive
                swallow: root.swallow
                swallowSpan: root.swallowSpan
                pagedId: root.pagedId
                expandedBubbleId: root.expandedBubbleId
                mayExpand: root.bubbleMayExpand
                diameter: root.bubbleDiameter
                gap: root.bubbleGap
                // Measured on the island as it is *drawn*, swell included: the hold
                // grows the body with a scale, and a bubble reading the unscaled
                // numbers would sit inside it. Everything below is an offset from the
                // container's top centre, which is the transform's origin, so the
                // swell multiplies it exactly as it does the body.
                //
                // In the bar centre the body collapses *in place* as the island hides
                // (the reveal shrinks it to nothing in less time than a bubble takes
                // to come home), so the anchor line would settle on the edge itself
                // and a bubble still travelling would end as a half-visible circle
                // stuck at the top. Riding the reveal clock off past the edge makes
                // the recall complete out of sight; floating and pill shapes need no
                // offset because their containers already slide above the edge.
                centerY: container.y + container.scale * (Math.min(container.height, root.bubbleRestHeight) / 2 + root.sculptBubbleDrop)
                    - (root.centerInBar ? (1 - root.centerBarProgress) * root.bubbleDiameter : 0)
                bodyCenterX: container.x + container.width / 2
                bodyTop: container.y
                bodyWidth: notchBody.bodyWidth * container.scale
                bodyHeight: notchBody.height * container.scale
                bodyRadius: notchBody.bodyRadius * container.scale
                reservedRight: container.x + container.width / 2 + IslandGeometry.centerWidth / 2
                reservedLeft: container.x + container.width / 2 - IslandGeometry.centerWidth / 2
                surfaceColor: notchBody.color
                shadowEnabled: notchBody.layer.enabled
                cutAtEdge: root.sculptedFlare
                onExpandRequested: activityId => root.requestBubbleExpand(activityId)
                onCollapseRequested: activityId => root.requestBubbleCollapse(activityId)
                onPointerChanged: over => root.noteBubblePointer(slotNumber, over)
                onReachChanged: (right, left) => root.noteBubbleReach(slotNumber, right, left)
                onWeightChanged: (activityId, width) =>
                    root.noteBubbleWeight(activityId, width, progress < 0.1)
                onProgressChanged: {
                    if (progress <= 0.001 && activityId === "")
                        Qt.callLater(root.syncBubbleDelegates);
                }
            }
        }

        // The stacked ones: the same place and the same measures, a pile a side.
        Repeater {
            id: bubbleStackRepeater
            model: root.bubbleStacked ? ["right", "left"] : []
            BubbleStack {
                id: pile
                required property string modelData
                required property int index
                anchors.fill: parent
                opacity: root.oledFade * (1 - notchMotion.fold) * notchMotion.alpha
                side: pile.modelData
                ids: root.shownStack(pile.modelData)
                news: bubbleNews.current
                onBodyKicked: amount => liquidBody.kick(amount)
                out: root.bubblesOut
                expandedBubbleId: root.expandedBubbleId
                mayExpand: root.bubbleMayExpand
                maxVisible: IslandPolicy.bubbleStackSize
                fans: IslandPolicy.bubbleStackFan
                liquidity: IslandPolicy.bubbleLiquidity
                diameter: root.bubbleDiameter
                gap: root.bubbleGap
                centerY: container.y + container.scale * (Math.min(container.height / liquidBody.scaleY, root.bubbleRestHeight) / 2 + root.sculptBubbleDrop)
                    - (root.centerInBar ? (1 - root.centerBarProgress) * root.bubbleDiameter : 0)
                bodyCenterX: container.x + container.width / 2
                bodyTop: container.y
                bodyWidth: notchBody.bodyWidth * container.scale
                bodyHeight: notchBody.height * container.scale
                bodyRadius: notchBody.bodyRadius * container.scale
                reservedEdge: container.x + container.width / 2
                    + (pile.modelData === "right" ? 1 : -1) * IslandGeometry.centerWidth / 2
                surfaceColor: notchBody.color
                shadowEnabled: notchBody.layer.enabled
                cutAtEdge: root.sculptedFlare
                onExpandRequested: activityId => {
                    // A click on the other pile moves the open card over to it.
                    if (root.expandedBubbleId !== "" && root.expandedBubbleId !== activityId)
                        root.expandedBubbleId = "";
                    root.requestBubbleExpand(activityId);
                }
                onCollapseRequested: activityId => root.requestBubbleCollapse(activityId)
                onFocusRequested: activityId => root.focusBubble(pile.modelData, activityId)
                onMoveRequested: (activityId, index) => root.moveBubble(pile.modelData, activityId, index)
                onCycleRequested: step => root.cycleBubbles(pile.modelData, step)
                onPointerChanged: over => root.noteBubblePointer(pile.index, over)
                onReachChanged: reach => root.noteBubbleReach(pile.index,
                    pile.modelData === "right" ? reach : 0, pile.modelData === "right" ? 0 : reach)
            }
        }

        Item {
            id: container

            ShellRegionTarget {
                target: container
                label: Translation.tr("Dynamic Island")
                namespace: "quickshell:floatingNotch"
            }

            anchors.horizontalCenter: parent.horizontalCenter
            // Opacity keeps input, so the faded island still answers hover.
            opacity: root.oledFade * notchMotion.alpha
            layer.enabled: notchMotion.filtering && GraphicsInfo.api !== GraphicsInfo.Software
            layer.smooth: true
            layer.mipmap: true
            layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
            layer.effect: LockEdgeBlur { motion: notchMotion }
            transform: Translate { y: notchMotion.shiftY }

            /**
             * The sculpted island is its S, not its bounding box.
             *
             * The wings leave whole triangles of the box empty beside the body, and
             * that is exactly where the bubbles rest. Hover goes to the topmost item
             * under the pointer that wants it, so the container's HoverHandler took
             * the pointer over a bubble and the bubble's own handler, underneath,
             * never fired. Outside the curve the container is not under the pointer
             * at all: hover and clicks fall through to the bubble (or the desktop).
             */
            containmentMask: root.sculptedFlare ? sculptedHitMask : null
            QtObject {
                id: sculptedHitMask
                function contains(point: point): bool {
                    return point.y >= 0 && point.y <= container.height
                        && Math.abs(point.x - container.width / 2) <= notchBody.halfWidthAt(point.y);
                }
            }

            /**
             * The swell, as a transform rather than geometry. The bubbles and the bar
             * are handed the scaled numbers below, so they move aside for it exactly
             * as they do for an activity arriving; the window's *input mask*
             * (`maskTarget`) deliberately stays on the unscaled size, so growing can
             * never move the hover region out from under the pointer holding it and
             * set the island flickering between the two sizes.
             *
             * Driven by these two animations and never by a Behavior on `scale`: when
             * the hold *completes* there must be no way back at all - the dashboard's
             * morph has to begin on an island at its normal size, so its opening is
             * exactly the animation it has always been.
             */
            transformOrigin: Item.Top

            NumberAnimation {
                id: holdSwell
                target: container
                property: "scale"
                to: root.holdRevealScale
                // The shell's fast preset with a bounce on top: 200 ms, the same
                // length as every other quick reaction here, so the pointer is
                // answered at once. The body's own morph (420-500 ms) is the wrong
                // clock for this - it is the length of a surface changing shape, and
                // at that length a 20 % scale reads as the island creeping. It is not
                // a countdown either: the hold is the dwell timer, not this.
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.OutBack
                easing.overshoot: 0.3
            }

            NumberAnimation {
                id: holdSwellBack
                target: container
                property: "scale"
                to: 1
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Appearance.animation.elementMoveFast.type
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }

            // The swell handed back to a face growing in place: same length and curve as
            // the body's morph, so scale x size only ever rises (see onHoldRevealingChanged).
            NumberAnimation {
                id: holdSwellSettle
                target: container
                property: "scale"
                to: 1
                duration: container.morphMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: container.morphCurve
            }

            Connections {
                target: root
                function onHoldRevealingChanged() {
                    holdSwell.stop();
                    holdSwellBack.stop();
                    holdSwellSettle.stop();
                    if (root.holdRevealing) {
                        holdSwell.start();
                        return;
                    }
                    // A face expanding in place takes the swell back on the growth's
                    // own clock: the island is still bigger each frame, never smaller.
                    if (root.expanded && IslandRegistry.expandsInPlace(root.pagedId)
                            && !root.dashboardActive && container.scale !== 1) {
                        holdSwellSettle.start();
                        return;
                    }
                    // The hold finished: hand the dashboard an island at its own size
                    // this frame. Only an abandoned hold eases back.
                    if (root.expanded || container.scale === 1) {
                        container.scale = 1;
                        return;
                    }
                    holdSwellBack.start();
                }
            }
            /**
             * In the bar centre the island retracts into its own centre as it hides, and
             * the bar closes the gap it leaves (the published width follows this). As
             * with the height, the size animates once and the reveal scales the result.
             */
            property real animatedWidth: root.bubbleStacked ? liquidBody.drawnWidth : root.targetWidth + 2 * root.filletSize
            /** The width the bar makes room for: without the liquid's jelly, or its groups would tremble. */
            readonly property real layoutWidth: container.width / (root.bubbleStacked ? liquidBody.scaleX : 1)
            // The pill keeps its size and slides instead (see `y`).
            width: (root.centerInBar && !root.pillShape) ? root.centerBarProgress * container.animatedWidth : container.animatedWidth
            /**
             * The size animates once, and the bar-centre reveal scales that result.
             *
             * The reveal used to multiply the *target* height and the height Behavior
             * then animated the product - a second animation chasing a value the reveal
             * was already moving every frame, so hiding lagged and settled late.
             */
            property real animatedHeight: root.bubbleStacked ? liquidBody.drawnHeight : root.targetHeight
            height: (root.centerInBar && !root.pillShape) ? root.centerBarProgress * container.animatedHeight : container.animatedHeight

            y: {
                if (root.pillShape) {
                    let shown = root.pillInset;
                    if (!root.centerInBar && root.hasTopBar)
                        shown += Appearance.sizes.barHeight;
                    else if (root.centerInBar)
                        shown += root.barBodyInset;
                    else if (root.usingWrappedFrame)
                        shown += Config.options.appearance.wrappedFrameThickness;
                    const away = -container.height - 10;
                    // In the bar centre the slide rides the reveal clock the bar already
                    // follows; floating, the y Behavior below animates it.
                    if (root.centerInBar)
                        return away + (shown - away) * root.centerBarProgress;
                    return root.hidden ? away : shown;
                }
                if (root.hidden && !root.centerInBar)
                    return -root.targetHeight - 10;
                if (root.hasTopBar && !root.centerInBar)
                    return Appearance.sizes.barHeight;
                if (root.usingWrappedFrame)
                    return Config.options.appearance.wrappedFrameThickness;
                return 0;
            }

            /**
             * The island's size settles with a small bounce.
             *
             * One interceptor per property: `centerInBar` and the reveal pick their
             * timing *inside* each behaviour rather than adding a second one, because
             * two Behaviours on the same property log "Attempting to set another
             * interceptor" and the second is silently ignored.
             *
             * The overshoot is softer than the old island's (0.9/0.5), which read as a
             * wobble, but a plain decel curve made the island feel mechanical - the
             * bounce is what makes a surface that changes size look like an object
             * rather than a resizing rectangle. Closing is the exception: it keeps a
             * decel curve, since an overshoot on the way out would briefly expose a gap
             * where the island sits inside the bar.
             *
             * Every case is a spline, the bounce included. The bounce used to be `OutBack`
             * beside a `bezierCurve` binding for the other cases, and assigning a curve
             * replaces the whole easing with a spline - so the bounce never ran, and small
             * faces moved on the emphasized decel instead: a third of the way in the
             * first frame, which read as a snap. The expressive spatial curve starts
             * gently and settles with a slight bounce.
             */
            readonly property bool closing: root.hidden
            readonly property var morphCurve: container.closing ? Appearance.animationCurves.emphasizedDecel
                : container.dampedMorph ? Appearance.animationCurves.standard
                : Appearance.animationCurves.expressiveDefaultSpatial

            /**
             * Large faces settle, small ones bounce.
             *
             * A pill showing a track name is a small object and reads as one when it
             * overshoots slightly. Search is a panel most of the screen tall: the same
             * overshoot on it is a wobble the eye follows all the way down, and it
             * arrives *after* the content has been laid out, so the rows visibly slide
             * past their final place. Big surfaces get tight damping instead.
             *
             * There is exactly one animator per axis, always this one. The search widget
             * no longer eases its own size while the island is its host, so nothing here
             * is chasing a target that is itself in motion.
             */
            readonly property bool largeFace: root.searchActive || root.wallpaperActive || root.sessionActive
                || root.askpassActive || root.colorPickerActive || root.displayModesActive || root.localSendRequestActive
                || root.dashboardActive

            /**
             * The morph away from a large face keeps the large-face curve.
             *
             * `largeFace` answers what the island shows *now*, and a Behaviour picks its
             * easing the frame the size changes - by then the face is already gone. So
             * closing the wallpaper browser ran on the small-face OutBack, and an
             * overshoot coming down from a browser-sized body undershoots the resting
             * pill by tens of pixels: the hard snap-back this used to bounce with on the
             * way out, while opening had been damped. Latched until that morph has run
             * its length, so the next small-face change gets its bounce back.
             */
            property bool settlingLarge: false
            readonly property bool dampedMorph: largeFace || settlingLarge || container.switcherMorph
            onLargeFaceChanged: container.settlingLarge = !largeFace
            Timer {
                id: settlingTimer
                interval: container.morphMs
                onTriggered: container.settlingLarge = false
            }
            onSettlingLargeChanged: if (settlingLarge) settlingTimer.restart()

            /**
             * Alt+Tab is a large face: the cover flow is most of a screen wide, and it grows
             * and shrinks on the same damped curve and clock as the dashboard - long enough
             * to read as the island changing shape, without the overshoot a surface that
             * size would wobble with. (It once ran on a 200 ms clock so a quick release
             * never met a half-grown island; that read as instant, not dynamic.)
             *
             * Read off the service rather than `windowSwitcherActive`: a Behaviour takes its
             * duration the frame the size changes, and the face id changing is that frame,
             * so a flag derived from the face id may or may not have caught up. The service
             * is armed 150 ms before the face arrives and keeps `settling` for the way back.
             */
            readonly property bool switcherMorph: WindowSwitcher.presenter === "island"
                && (WindowSwitcher.active || WindowSwitcher.settling)

            readonly property int morphMs: Math.round((container.dampedMorph ? 420 : 500) * Appearance.animMultiplier)

            Behavior on animatedWidth {
                enabled: !root.bubbleStacked
                NumberAnimation {
                    duration: container.morphMs
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: container.morphCurve
                }
            }

            /** The stacked engine's size: springs, and the jelly the bubbles have. */
            LiquidBody {
                id: liquidBody
                active: root.bubbleStacked
                targetWidth: root.targetWidth + 2 * root.filletSize
                targetHeight: root.targetHeight
                heavy: container.dampedMorph
                hurried: container.closing || container.returningToOverview
                pressed: bodyPress.active && !root.expanded
                liquidity: IslandPolicy.bubbleLiquidity
            }
            // Passive: whatever the click is for still gets it.
            PointHandler {
                id: bodyPress
                enabled: root.bubbleStacked
            }

            readonly property bool returningToOverview: root.searchActive
                && LauncherSearch.query === ""
                && !root.searchPanelOwned
                && root.integratedOverview
                && root.overviewVisible
                && container.animatedHeight > ((notchContent.overviewTargetHeight > 0 ? notchContent.overviewTargetHeight + notchContent.overviewGap : 0) + notchContent.searchFieldHeight + 10)

            Behavior on animatedHeight {
                enabled: !root.bubbleStacked
                NumberAnimation {
                    duration: container.closing ? root.centerBarCloseMs
                        : container.returningToOverview ? Appearance.animation.elementMoveFast.duration
                        : container.morphMs
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: container.returningToOverview && !container.closing
                        ? Appearance.animationCurves.emphasizedDecel : container.morphCurve
                }
            }

            Behavior on y {
                enabled: !root.centerInBar
                NumberAnimation {
                    duration: 330
                    easing.type: Easing.OutBack
                    easing.overshoot: root.hidden ? 0.9 : 0.3
                }
            }

            // The bar lays its widget groups out around this; see IslandGeometry.
            Binding {
                target: IslandGeometry
                property: "centerWidth"
                /**
                 * Whole, even pixels.
                 *
                 * The bar lays its groups out with a RowLayout, and layouts snap sizes
                 * to integers while positions stay fractional. Fed this width raw, the
                 * pill's width moved in rounded 2px steps while its centring offset
                 * moved continuously, so the right-hand group wobbled a pixel back and
                 * forth every few frames and slid left at the very end of each morph.
                 * Even means each half-gap is also whole, so every quantity the bar
                 * derives from this is an integer and moves monotonically with it.
                 */
                // A sliding pill keeps its width, so the gap it leaves closes with the
                // reveal instead of with the width.
                // The hold's swell counts as width: the bar's groups move aside for it
                // the same way they do for an activity arriving.
                value: root.centerInBar
                    ? 2 * Math.round((root.pillShape
                        // No shoulders on a pill: only the body takes room in the bar.
                        ? (container.layoutWidth - 2 * root.filletSize) * root.centerBarProgress
                        : container.layoutWidth) * container.scale / 2)
                    : 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            // How far past the island each side's bubbles reach, so the bar keeps clear.
            Binding {
                target: IslandGeometry
                property: "rightExtra"
                value: root.centerInBar ? root.bubbleRightExtra : 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            Binding {
                target: IslandGeometry
                property: "leftExtra"
                value: root.centerInBar ? root.bubbleLeftExtra : 0
                restoreMode: Binding.RestoreBindingOrValue
            }
            // What is out in bubbles, so the bar does not show it a second time. Only
            // while the island is on screen: a hidden island leaves the bar to show it.
            Binding {
                target: IslandGeometry
                property: "bubbledIds"
                value: root.bubbleEnabled && !root.hidden && !root.fullscreenOsdOnly ? root.bubbleHeld : []
                restoreMode: Binding.RestoreBindingOrValue
            }
            Binding {
                target: IslandGeometry
                property: "reveal"
                value: root.centerInBar ? root.centerBarProgress : 1
                restoreMode: Binding.RestoreBindingOrValue
            }
            Binding {
                target: IslandGeometry
                property: "centerHeight"
                value: root.centerInBar ? container.height : 0
                restoreMode: Binding.RestoreBindingOrValue
            }

            /**
             * The body: one silhouette, concave shoulders included.
             *
             * The shoulders are part of the path rather than items butted against
             * the body's sides: separate fillets are antialiased separately, and
             * the column they share with the body never reaches full coverage -
             * a thin conflict line down the junction, over whatever the bar puts
             * behind it. One path has no junction. The straight part between the
             * shoulders is the content clip's width in both shells, so every
             * width measured elsewhere keeps its meaning.
             */
            NotchShape {
                id: notchBody
                anchors.fill: parent
                // The shoulder inset is reserved while floating too: the body that
                // the clip, the mask and the bubbles measure is the straight part,
                // and it must not change with the shell.
                // The S's wing only: the reserve also carries the sculpted margin.
                shoulder: root.sculptedFlare
                    ? Appearance.rounding.verysmall + (root.sculptWing - Appearance.rounding.verysmall) * root.sculptAmount
                    : root.filletSize
                attached: root.attachedToEdge
                topRadius: root.attachedToEdge ? 0 : root.bodyRadius
                bottomRadius: root.bodyRadius
                sculpted: root.sculptedFlare
                flareDepth: Appearance.rounding.verysmall + (root.restingHeight / 2 - Appearance.rounding.verysmall) * root.sculptAmount
                foot: root.bodyRadius + (root.sculptFoot - root.bodyRadius) * root.sculptAmount
                // The full S while resting; a growing face stands its sides up.
                slant: Math.max(0, Math.min(1, 2 - container.height / root.restingHeight)) * root.sculptAmount

                color: Config.options.bar.amoledBackground ? "#000000"
                    : Config.options.bar.expressiveColors
                    ? BarWidgetRegistry.getTheme(Config.options.bar.expressiveColorTheme).barBackground
                    : Appearance.colors.colLayer0

                layer.enabled: (Config.options.bar.floatingNotch.dropShadow ?? false) && !root.hidden
                    && root.oledFade > 0
                layer.smooth: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(0, 0, 0, root.expanded ? 0.65 : 0.45)
                    shadowHorizontalOffset: 0
                    shadowVerticalOffset: 0
                    shadowBlur: root.expanded ? 2.4 : 1.8
                }
            }

            /**
             * Dropping files on the island hands them to LocalSend or KDE Connect.
             *
             * The source is told a drag is hovering so the activity stays up for the
             * whole gesture: a drop target that disappears as the pointer arrives is
             * worse than none. `HoverHandler` does not fire during a drag, which is why
             * this is a DropArea and not hover state.
             */
            DropArea {
                id: fileDrop
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(parent.width, root.targetWidth + 60)
                keys: ["text/uri-list", "text/plain"]
                enabled: (IslandPolicy.widgetEnabled("localSend") && LocalSend.available)
                    || Teleprompter.available
                    || IslandPolicy.widgetEnabled("shelf")

                onEntered: drag => drag.accept(Qt.CopyAction)
                // Which column the drag is over, so the widget can light that column.
                onPositionChanged: drag => {
                    const bodyX = (fileDrop.width - parent.width) / 2;
                    const relX = drag.x - bodyX;
                    const kdeEnabled = IslandPolicy.kdeConnectColumnEnabled;
                    let col = 0;
                    if (kdeEnabled) {
                        if (relX >= (2 * parent.width) / 3) col = 2;
                        else if (relX >= parent.width / 3) col = 1;
                        else col = 0;
                    } else {
                        col = relX >= parent.width / 2 ? 1 : 0;
                    }
                    controller.sources.localSend.dragColumn = col;
                    controller.sources.localSend.dragOnRight = (col === 2);
                }

                onDropped: drop => {
                    // Plain text dropped on the island starts a prompter session —
                    // the clipboard panel's entry rows drag their decoded content
                    // here, and so can any other window.
                    if (!drop.hasUrls && drop.hasText) {
                        const script = (drop.text ?? "").trim();
                        if (script.length > 0 && Teleprompter.available && Teleprompter.start(script))
                            drop.accept(Qt.CopyAction);
                        return;
                    }
                    if (!drop.hasUrls)
                        return;

                    const bodyX = (fileDrop.width - parent.width) / 2;
                    const relX = drop.x - bodyX;
                    const kdeEnabled = IslandPolicy.kdeConnectColumnEnabled;
                    let targetCol = 0;
                    if (kdeEnabled) {
                        if (relX >= (2 * parent.width) / 3) targetCol = 2;
                        else if (relX >= parent.width / 3) targetCol = 1;
                        else targetCol = 0;
                    } else {
                        targetCol = relX >= parent.width / 2 ? 1 : 0;
                    }

                    const source = controller.sources.localSend;
                    source.dragColumn = 0;
                    source.dragOnRight = false;

                    if (targetCol === 1) {
                        FileShelf.add(drop.urls.map(url => url.toString()));
                        source.dragHovering = false;
                        source.serviceChoice = 0;
                        drop.accept(Qt.CopyAction);
                        return;
                    }

                    // Which half of the island the files landed on picks the service.
                    const useKde = targetCol === 2 && root.kdeDropReady;
                    source.queueFiles = drop.urls.map(url => url.toString().replace(/^file:\/\//, ""));
                    source.serviceChoice = useKde ? 2 : 1;
                    if (!useKde) {
                        for (let i = 0; i < drop.urls.length; i++)
                            LocalSend.addDroppedFile(drop.urls[i]);
                        LocalSend.startScanning();
                    }
                    drop.accept(Qt.CopyAction);
                }
            }

            Binding {
                target: controller.sources.localSend
                property: "dragHovering"
                value: fileDrop.containsDrag
            }

            // Any drag over the island keeps a prompter-accepting surface out:
            // the drop must have somewhere to land, and no hover fires mid-drag.
            Binding {
                target: Teleprompter
                property: "dragHovering"
                value: fileDrop.containsDrag
            }

            HoverHandler {
                id: containerHover
            }

            TapHandler {
                acceptedButtons: Qt.LeftButton
                enabled: root.clickToExpand && !root.explicitSurfaceActive && !root.expandSuppressed
                    && !root.faceClosedUnderPointer && root.pointerOnBody
                onTapped: {
                    if (!notchContent.faceControlHovered)
                        root.clickedExpanded = !root.clickedExpanded;
                }
            }

            // Click to open the dashboard: a left click anywhere on the body that is not
            // already an expanded card (that one has its own handler below) opens it. It
            // stays until a click lands outside, like a dashboard asked for over IPC.
            TapHandler {
                acceptedButtons: Qt.LeftButton
                enabled: root.clickOpensDashboard && !root.dashboardActive && !root.inBodyExpanded
                    && !root.explicitSurfaceActive && !root.expandSuppressed && !root.faceClosedUnderPointer
                    && !IslandRegistry.isInteractive(root.pagedId) && root.pointerOnBody
                onTapped: {
                    if (!notchContent.faceControlHovered)
                        root.openDashboard();
                }
            }

            // A hovered card opens the dashboard on a click; its buttons take their own.
            // The handler sees their clicks as well (it only watches the press), so a
            // click on one is skipped here.
            TapHandler {
                acceptedButtons: Qt.LeftButton
                enabled: !root.clickToExpand && root.inBodyExpanded && !root.dashboardActive
                    && IslandRegistry.bodyClickOpensDashboard(root.pagedId) && root.pointerOnBody
                onTapped: {
                    if (notchContent.faceControlHovered)
                        return;
                    root.dashboardClicked = true;
                    // Click to open the dashboard: hold it past the pointer leaving.
                    if (root.clickOpensDashboard)
                        root.openDashboard();
                }
            }

            // Large faces (dashboard, search, wallpaper, session, window switcher) have
            // internal padding and rounded content, so rectangular `clip: true` suffices
            // without allocating two giant offscreen FBOs (contentShape + contentClip).
            readonly property bool needsShapeMask: !root.hidden && !root.dashboardActive
                && !root.searchActive && !root.wallpaperActive && !root.sessionActive
                && !root.windowSwitcherActive && notchContent.dashboardReveal <= 0.001
                && !(root.restingFace && !root.expanded && notchContent.morphBlur <= 0.001)

            // The body's silhouette, rendered only as the content's mask.
            Item {
                id: contentShape
                anchors.fill: contentClip
                visible: false
                layer.enabled: container.needsShapeMask

                // The silhouette itself, in every shell: one item that only changes its
                // properties. Two children swapped by `visible` under this hidden layer
                // left the mask empty after a shape change (the re-shown one never
                // reached the layer), and with it everything the island shows.
                NotchShape {
                    x: -contentClip.x
                    width: notchBody.width
                    height: parent.height
                    shoulder: notchBody.shoulder
                    attached: notchBody.attached
                    topRadius: notchBody.topRadius
                    bottomRadius: notchBody.bottomRadius
                    sculpted: notchBody.sculpted
                    flareDepth: notchBody.flareDepth
                    foot: notchBody.foot
                    slant: notchBody.slant
                    color: "black"
                }
            }

            // Content is clipped to the straight part of the shape: the concave
            // shoulders belong to the silhouette, and anything drawn into them is cut
            // off at an angle.
            Item {
                id: contentClip
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(0, parent.width - 2 * root.filletSize)
                clip: true

                /**
                 * Clipped to the body's *shape*, not its bounding box, while compact/card
                 * faces are active. Large padded faces (dashboard, search, etc.) drop the
                 * offscreen MultiEffect mask so Qt does not retain giant FBOs in memory.
                 */
                layer.enabled: container.needsShapeMask
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: contentShape
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                NotchContent {
                    id: notchContent
                    anchors.fill: parent
                    activityId: root.faceId
                    // The expanded presentation of the activity on screen, when it has
                    // one: see NotchIsland.presentation.
                    expanded: root.presentation === "expanded"
                    // The box a face of this activity keeps while a card of its own has
                    // the island; see NotchContent.contractedWidth.
                    contractedWidth: root.contractedWidth
                    contractedHeight: root.contractedHeight
                    sideIds: root.sideBound
                    restingHeight: root.restingHeight
                    screenWidth: win.screen ? win.screen.width : 1920
                    dashboardAvailableWidth: root.widthCap
                    dashboardAvailableHeight: root.dashboardHeightCap
                    // The workspace overview, drawn inside the body under the search
                    // field; see NotchContent.overviewVisible.
                    overviewVisible: root.integratedOverview && root.overviewVisible
                    overviewBuilt: root.overviewBuilt && root.integratedOverview
                    overviewFade: root.integratedOverview ? root.overviewFade : 0
                    overviewRows: root.overviewRows
                    overviewColumns: root.overviewColumns
                    overviewScale: root.overviewScale
                    overviewPanelWindow: win
                    overviewMonitorIndex: Quickshell.screens.indexOf(win.screen)
                    controller: controller
                    askpassFocused: root.askpassFocused
                    onAskpassFocusRequested: root.askpassFocused = true
                    // The card closed itself under the pointer: fold, and stay folded until
                    // the pointer leaves, rather than expand into the dashboard.
                    onFaceCollapseRequested: {
                        root.faceClosedUnderPointer = hoverIntent.hovered;
                        root.clickedExpanded = false;
                    }
                }
            }
        }

        Loader { // Classic overview
            id: overviewLoader
            // Built off the UI thread: the workspace grid (previews of every window) is the
            // heaviest thing search opens, and building it synchronously stalled the
            // island's morph for its first frames. It fades in after the surface anyway.
            asynchronous: true
            anchors.top: container.bottom
            anchors.topMargin: 10
            anchors.horizontalCenter: parent.horizontalCenter
            // Integrated, the grid is drawn inside the body by NotchContent; this
            // panel is what the overview looks like when the island does not hold it.
            active: root.overviewBuilt && !root.integratedOverview
            visible: opacity > 0.01
            opacity: GlobalStates.screenLocked ? 0 : root.overviewFade

            // Integrated, the fade above is the whole animation - the same arrival the
            // search face has. The desktop overview's travel and zoom stay for when the
            // island does not own it.
            transform: [
                Translate {
                    y: (root.overviewAnimStyle === "none" || root.overviewPlainFade || root.searchActive) ? 0
                        : (root.overviewAnimStyle === "zoom"
                            ? ((1.0 - root.overviewFade) * -30)
                            : ((1.0 - root.overviewReveal) * 30))
                },
                Scale {
                    origin.x: overviewLoader.implicitWidth / 2
                    origin.y: overviewLoader.implicitHeight / 2
                    xScale: root.overviewAnimStyle === "zoom" ? (0.92 + 0.08 * root.overviewFade) : 1.0
                    yScale: root.overviewAnimStyle === "zoom" ? (0.92 + 0.08 * root.overviewFade) : 1.0
                }
            ]

            Component.onCompleted: setSource(Quickshell.shellPath("modules/ii/overview/OverviewWidget.qml"), {
                panelWindow: win,
                monitorIndex: Qt.binding(() => Quickshell.screens.indexOf(win.screen)),
                gridRows: Qt.binding(() => root.integratedOverview ? root.overviewRows : Config.options.overview.rows),
                gridColumns: Qt.binding(() => root.integratedOverview ? root.overviewColumns : Config.options.overview.columns),
                fixedScale: Qt.binding(() => root.integratedOverview ? root.overviewScale : 0),
                suppressEntrance: Qt.binding(() => root.integratedOverview)
            })
        }

        // Reveals the notch again after it slid away, and the only thing the window
        // takes input for while hidden.
        Rectangle {
            id: edgeSensor
            // A sliver along the top edge. In the bar centre the gap closes while the
            // island is hidden, so anything taller would sit over the bar's own widgets.
            width: 160
            height: 4
            color: "transparent"
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.hidden

            HoverHandler {
                id: edgeHover
                onHoveredChanged: {
                    if (edgeHover.hovered) {
                        root.edgeHideTimer.stop();
                        root.edgeRevealed = true;
                    } else {
                        root.edgeHideTimer.restart();
                    }
                }
            }
        }
    }

}
