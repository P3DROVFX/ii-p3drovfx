pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

import qs
import qs.services
import qs.modules.common
import qs.modules.tablet.appDrawer
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.tablet.navigation
import "TabletDockVisibility.js" as DockVisibility

/**
 * Tablet taskbar: an Android-style launcher row with three-button navigation.
 *
 * Unlike its first overlay-only version, this is a real layer-shell reservation. Apps tile
 * above it instead of disappearing beneath it, while the user can still release that space
 * through the tablet-only auto-hide and reservation preferences.
 */
PanelWindow {
    id: root

    readonly property string screenName: root.screen?.name ?? ""
    readonly property var tabletDock: Config.options?.tablet?.dock
    readonly property bool pinned: Config.options?.dock?.pinnedOnStartup ?? false
    readonly property bool anySidebarOpen: GlobalStates.effectiveLeftOpen || GlobalStates.effectiveRightOpen

    readonly property bool workspaceEmpty: {
        const workspaceId = HyprlandData.activeWorkspace?.id ?? -1;
        if (workspaceId === -1)
            return true;
        return HyprlandData.hyprlandClientsForWorkspace(workspaceId).length === 0;
    }

    // One record, one place the rules are written down: see TabletDockVisibility.js
    // for why five interlocking bindings became a library.
    readonly property var visibilityState: ({
        showAppRow: root.tabletDock?.showAppRow ?? true,
        autoHideOnOccupiedWorkspace: root.tabletDock?.autoHideOnOccupiedWorkspace ?? false,
        keepNavigationVisible: root.tabletDock?.keepNavigationVisible ?? true,
        showNavigation: root.tabletDock?.showNavigation ?? true,
        showSearchBar: root.tabletDock?.showSearchBar ?? true,
        showWorkspaceArrows: root.tabletDock?.showWorkspaceArrows ?? true,
        pinned: root.pinned,
        anySidebarOpen: root.anySidebarOpen,
        workspaceEmpty: root.workspaceEmpty,
        configReady: Config.ready,
        screenLocked: GlobalStates.screenLocked
    })

    readonly property bool appRowEnabled: root.tabletDock?.showAppRow ?? true
    readonly property bool appsRevealed: DockVisibility.appsRevealed(root.visibilityState)
    readonly property bool navigationEnabled: root.tabletDock?.showNavigation ?? true
    readonly property bool navigationRevealed: DockVisibility.navigationRevealed(root.visibilityState)
    readonly property bool dockRevealed: DockVisibility.dockRevealed(root.visibilityState)
    // Keep the dock mapped long enough to leave the screen instead of unmapping it on the
    // first state change. The same structural clock drives opacity and translation below.
    // The same number the drawer uses, so the dock travels with the sheet instead of
    // animating its own copy of appDrawerOpen and finishing first.
    readonly property real drawerProgress: TabletAppDrawerGestureController.progress
    readonly property bool surfaceVisible: DockVisibility.surfaceVisible(root.visibilityState)
    readonly property bool reservesSpace: (root.tabletDock?.reserveSpace ?? true) && root.surfaceVisible
        && root.drawerProgress < 0.999

    /// The size the user asked for; `appIconSize` is what fits the band they asked for.
    readonly property real requestedIconSize: root.tabletDock?.iconSize ?? Appearance.sizes.minimumTouchTarget
    readonly property real requestedButtonSize: root.requestedIconSize + Appearance.sizes.elevationMargin * 2
    /// The button never outgrows the band: a short dock shrinks its targets instead of the
    /// band being floored at the icon's size, which is what kept the height from going down.
    readonly property real appButtonSize: Math.min(root.requestedButtonSize, root.appRowBandHeight)
    readonly property real appIconSize: Math.min(root.requestedIconSize,
        Math.round(root.appButtonSize * root.requestedIconSize / root.requestedButtonSize))
    // The pill itself matches an app item's full circular surface. Its three targets use the
    // remaining inner space, leaving only a compact shared inset around the cluster.
    readonly property real navigationButtonSize: root.appButtonSize
        - Math.min(Appearance.sizes.elevationMargin, Math.round(root.appButtonSize * 0.15))
    readonly property real pageIndicatorSize: Appearance.sizes.elevationMargin * 0.75

    // Favourite apps and adaptive icon treatment are deliberately shared with the ii dock:
    // they are personal launcher choices, not a desktop-family preference.
    readonly property var pinnedApps: Config.options?.dock?.pinnedApps ?? []
    readonly property bool showRunningApps: root.tabletDock?.showRunningApps ?? true
    readonly property bool showAppDrawerButton: root.tabletDock?.showAppDrawerButton ?? true
    readonly property bool searchBarEnabled: root.tabletDock?.showSearchBar ?? true
    readonly property real searchBarWidth: root.tabletDock?.searchBarWidth ?? 320
    readonly property string searchBarStyle: root.tabletDock?.searchBarStyle ?? "extended"

    /// The dock decides what a search-bar button does; the bar only knows how to draw one.
    function runSearchAction(actionId) {
        const id = String(actionId ?? "");
        if (id === "none")
            return;
        if (id.startsWith("tool:")) {
            GlobalStates.openAppDrawerTool(root.screenName, id.substring(5));
            return;
        }
        // "apps" and "search" both land on the drawer; the difference is only which of its
        // two halves the user is reaching for, and the drawer focuses the field either way.
        GlobalStates.openAppDrawer(root.screenName);
    }
    // The search pill follows the app row: both belong to the home screen and both get out
    // of the way once something is running.
    readonly property bool searchRevealed: DockVisibility.searchRevealed(root.visibilityState)
    readonly property bool showAppDividers: root.tabletDock?.showAppDividers ?? true
    // Tied to the dock as a whole rather than to the app row: moving between home screens
    // is useful exactly when something is open and the apps have got out of the way.
    readonly property bool workspaceArrowsRevealed: DockVisibility.workspaceArrowsRevealed(root.visibilityState)

    /// The same dispatch the wallpaper swipe uses, so the button and the gesture cannot
    /// disagree about which way is "next".
    function moveWorkspace(delta) {
        Hyprland.dispatch(delta > 0
            ? "hl.dsp.focus({ workspace = 'r+1' })"
            : "hl.dsp.focus({ workspace = 'r-1' })");
    }

    /// Everything running that is not already pinned, oldest first.
    readonly property var runningApps: {
        if (!root.showRunningApps)
            return [];
        const pinnedNormalized = root.pinnedApps.map(id => TaskbarApps.canonicalAppId(id));
        const seen = [];
        for (const toplevel of (ToplevelManager.toplevels?.values ?? [])) {
            const normalized = TaskbarApps.canonicalAppId(TaskbarApps.appIdForToplevel(toplevel));
            if (!normalized)
                continue;
            if (pinnedNormalized.indexOf(normalized) !== -1 || seen.indexOf(normalized) !== -1)
                continue;
            seen.push(normalized);
        }
        return seen;
    }

    // ── How many running apps fit ───────────────────────────────────────────
    // The row is centred, so what bounds it is the wider of the two flanks, doubled. A
    // fixed count of three left most of a 1920px dock empty and hid apps that had room.
    readonly property real appSlotWidth: root.appButtonSize + Appearance.sizes.elevationMargin
    readonly property real dividerSlotWidth: root.showAppDividers
        ? Appearance.sizes.elevationMargin * 1.25 : 0

    readonly property real appRowSideReserve: {
        const margin = Appearance.sizes.elevationMargin;
        const arrow = root.workspaceArrowsRevealed ? root.appButtonSize + margin : 0;
        const left = arrow + (root.searchRevealed ? searchBar.width + margin : 0) + margin;
        const right = arrow + (root.navigationRevealed ? navigationPill.implicitWidth + margin : 0) + margin;
        return Math.max(left, right);
    }

    readonly property int automaticRecentsLimit: {
        let used = root.pinnedApps.length * root.appSlotWidth;
        if (root.pinnedApps.length > 0)
            used += root.dividerSlotWidth;
        if (root.showAppDrawerButton)
            used += root.appSlotWidth + root.dividerSlotWidth;
        const free = root.width - root.appRowSideReserve * 2 - used;
        return Math.max(0, Math.floor(free / root.appSlotWidth));
    }

    readonly property int configuredMaximumRecents: root.tabletDock?.maximumRecents ?? 0
    readonly property int recentSlots: root.configuredMaximumRecents > 0
        ? Math.min(root.configuredMaximumRecents, root.automaticRecentsLimit)
        : root.automaticRecentsLimit

    // The group takes the last slot rather than being appended past it, so it holds the app
    // that would have been shown there plus everything opened since. Dropping them instead
    // is what this replaces: the app was open and the dock gave no sign of it.
    readonly property bool recentsOverflowing: root.runningApps.length > root.recentSlots
    readonly property var recentApps: root.recentsOverflowing
        ? root.runningApps.slice(0, Math.max(0, root.recentSlots - 1))
        : root.runningApps
    readonly property var overflowApps: root.recentsOverflowing
        ? root.runningApps.slice(Math.max(0, root.recentSlots - 1))
        : []

    readonly property var runningNormalized: {
        const running = [];
        for (const toplevel of (ToplevelManager.toplevels?.values ?? [])) {
            const appId = TaskbarApps.appIdForToplevel(toplevel);
            if (appId)
                running.push(TaskbarApps.canonicalAppId(appId));
        }
        return running;
    }

    function isRunning(appId) {
        return root.runningNormalized.indexOf(TaskbarApps.canonicalAppId(appId)) !== -1;
    }

    function launch(appId) {
        TaskbarApps.getCachedDesktopEntry(appId)?.execute();
    }

    /// A tap on a running app goes to its window unless the user asked otherwise.
    readonly property bool dockPrefersFocus: (root.tabletDock?.appTapAction ?? "focus") !== "launch"
    readonly property int dockDoubleTapMs: root.tabletDock?.doubleTapLaunchMs ?? 320

    readonly property var navigationOrder: {
        const configured = root.tabletDock?.navigationOrder ?? ["back", "home", "recents"];
        const accepted = ["back", "home", "recents"];
        const ordered = [];
        for (const action of configured) {
            if (accepted.indexOf(action) !== -1 && ordered.indexOf(action) === -1)
                ordered.push(action);
        }
        for (const action of accepted) {
            if (ordered.indexOf(action) === -1)
                ordered.push(action);
        }
        return ordered;
    }

    function navigationSymbol(action) {
        if (action === "back")
            return "arrow_back_ios_new";
        // Android's three buttons are chevron, circle, square, in that order. Home was
        // drawing the square and recents the circle, which is the pair swapped.
        if (action === "home")
            return "radio_button_unchecked";
        return "check_box_outline_blank";
    }

    function activateNavigation(action) {
        if (action === "back")
            TabletNavigation.back();
        else if (action === "home")
            TabletNavigation.home(root.screenName);
        else
            TabletNavigation.recents(root.screenName);
    }

    readonly property var monitorWorkspaces: {
        const list = [];
        for (const workspace of (Hyprland.workspaces?.values ?? [])) {
            if (workspace && workspace.id > 0 && workspace.monitor?.name === root.screenName)
                list.push(workspace.id);
        }
        return list.sort((a, b) => a - b);
    }
    readonly property int activeWorkspaceId: {
        const monitor = Hyprland.monitors.values.find(m => m.name === root.screenName);
        return monitor?.activeWorkspace?.id ?? -1;
    }
    // ── Background ──────────────────────────────────────────────────────────
    /**
     * The dock's own surface: "none", "translucent" or "solid".
     *
     * "none" is the Android home-screen look this family shipped with — glyphs straight on
     * the wallpaper, outlined so they survive whatever is behind them. It is still the
     * default, because it is the look the rest of the home screen was drawn against.
     *
     * The other two give the dock a real surface, the way a Chrome OS shelf or a Windows
     * taskbar has one. That is worth an option rather than a rewrite: with something behind
     * the icons the outlines become the thing that looks wrong, so the two treatments are
     * chosen together and never mixed.
     */
    readonly property string dockBackgroundStyle: root.tabletDock?.backgroundStyle ?? "none"
    readonly property bool dockHasBackground: root.dockBackgroundStyle !== "none"
    /// Inset rounded slab instead of a full-width bar. Only meaningful with a background.
    readonly property bool dockBackgroundFloating: root.tabletDock?.backgroundFloating ?? false
    readonly property real dockBackgroundOpacity: root.dockBackgroundStyle === "translucent"
        ? Math.max(0.2, Math.min(1, (root.tabletDock?.backgroundOpacity ?? 75) / 100))
        : 1

    /// Opaque even when the theme's own layer 0 is not: "solid" is the whole point of the
    /// option, and colLayer0 carries the user's background transparency.
    readonly property color dockBackgroundColor: ColorUtils.applyAlpha(
        Appearance.colors.colLayer0Base, root.dockBackgroundOpacity)

    /**
     * What the dock paints its own marks with: the page dots, the dividers, the drawer glyph.
     *
     * With no background these sit on an arbitrary wallpaper and are outlined for contrast.
     * With one they sit on a colour we chose, so the outline goes and the fill has to be
     * legible against that colour — which the palette's own pairing usually gives, but not
     * at every transparency the user can dial in. So it is measured rather than assumed:
     * `mostReadable` keeps the theme's on-colour whenever it clears WCAG AA and only leaves
     * the palette when nothing in it does.
     */
    readonly property color dockOnSurfaceColor: {
        if (!root.dockHasBackground)
            return Appearance.colors.colOnLayer0;
        // What the translucent surface actually composites to, so the ratio is measured
        // against the pixels the user sees rather than against a colour behind an alpha.
        const painted = ColorUtils.mix(Appearance.colors.colLayer0Base,
                                       Appearance.m3colors.m3background,
                                       root.dockBackgroundOpacity);
        return ColorUtils.mostReadable(painted, [
            Appearance.colors.colOnLayer0,
            Appearance.m3colors.m3onSurface,
            Appearance.m3colors.m3onSurfaceVariant
        ]);
    }
    /// Transparent once there is a surface behind the glyph — see dockOnSurfaceColor.
    readonly property color dockGlyphOutlineColor: root.dockHasBackground
        ? "transparent" : Appearance.colors.colLayer0

    /// Whether the page counter is configured at all, as opposed to hidden right now.
    ///
    /// Kept apart from `pageCounterVisible` so the row can be *loaded* while it is not
    /// showing. Unloading it is what made the dock jump: the row leaving the layout in one
    /// frame took the column's height with it, and everything that measures the dock — the
    /// surface, the exclusive zone, the app row's own slot — stepped to the new number at
    /// once. See `pageCounterSlot`.
    readonly property bool pageCounterConfigured: (root.tabletDock?.showPageCounter ?? true)
        && root.monitorWorkspaces.length > 1
    readonly property bool pageCounterVisible: root.pageCounterConfigured
        && (!(root.tabletDock?.hidePageCounterOnOccupiedWorkspace ?? true) || root.workspaceEmpty)
    readonly property bool compactWhenPageCounterHidden: root.tabletDock?.compactWhenPageCounterHidden ?? true

    /// A floating slab is lifted off the screen edge, and the controls have to be lifted
    /// with it or they sit low in their own surface.
    readonly property real dockBottomInset: (root.dockHasBackground && root.dockBackgroundFloating)
        ? Appearance.sizes.elevationMargin : 0

    /**
     * The band the controls live in — the dock's own height, in the sense the setting means.
     *
     * `tablet.dock.height` used to be a *floor* under the whole surface, which is why the
     * spin box appeared to do nothing: the content already came to about a hundred pixels,
     * so every value up to that changed no number anywhere, and the page counter's slot
     * moved the threshold around underneath it. It is the height of the control band now —
     * what the shelf actually is — and the page counter sits above that rather than inside
     * it, so raising this raises the dock and nothing else.
     */
    readonly property real requestedDockHeight: root.tabletDock?.height ?? 96
    /// Air above and below the controls. It is the elevation margin on a normal dock and
    /// tightens with a short one, so the height setting reaches the controls themselves.
    readonly property real dockVerticalPadding: Math.min(Appearance.sizes.elevationMargin,
        Math.round(root.requestedDockHeight * 0.12))
    readonly property real appRowBandHeight: Math.max(root.minimumBandHeight,
        root.requestedDockHeight - root.dockVerticalPadding * 2 - root.dockBottomInset)
    /// The smallest band that still holds a tappable glyph.
    readonly property real minimumBandHeight: 28

    readonly property real dockContentHeight: root.appRowBandHeight
        + root.dockVerticalPadding * 2 + root.dockBottomInset
    /// What the dock actually occupies at rest, and therefore what it reserves.
    ///
    /// The surface and reservation match the control band's own height and margins so the
    /// page counter coming and going above never shifts the dock surface, exclusive zone,
    /// or layer window geometry.
    readonly property real dockSurfaceHeight: root.dockContentHeight
    /// Empty, transparent space kept above the dock purely so it has somewhere to travel to.
    ///
    /// A layer surface has no overflow: anything translated past its top edge is cut off by
    /// the compositor, so the dock rising with the app drawer was being sliced off a few
    /// pixels in rather than lifting out of the screen. The headroom is masked out and
    /// outside the exclusive zone, so it costs nothing but the room to move.
    readonly property real liftHeadroom: root.dockContentHeight

    visible: root.surfaceVisible

    anchors {
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    implicitHeight: root.dockSurfaceHeight + root.liftHeadroom

    // An explicit zone is used instead of ExclusionMode.Auto so the reserve follows the
    // tablet auto-hide state exactly. A hidden dock releases the work area in the same frame.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: root.reservesSpace ? root.dockSurfaceHeight : 0
    WlrLayershell.namespace: "quickshell:tabletDock"
    WlrLayershell.layer: WlrLayer.Top

    // The transparent reserved strip must never swallow taps intended for an application.
    mask: Region {
        regions: [dockSurfaceRegion, navigationRegion, appsRegion, searchRegion,
                  workspacePrevRegion, workspaceNextRegion]
    }

    // An opaque bar that let taps through to the window behind it would be a surface that
    // is visibly there and not there at the same time. With no background the strip stays
    // transparent and keeps handing every miss straight back to the application.
    //
    // Every region is additive. A hidden control contributes an empty rectangle, never a
    // Subtract: the hidden workspace arrows sit at the two ends of the row, under the home
    // button and the start of the search bar, and subtracting them punched holes in the
    // dock there — clicks on those spots went straight through to the window behind.
    //
    // Every region points at a hit proxy below, never at the control itself. The controls
    // carry `transform: Translate` (their own reveal slide, and the column's lift with the
    // drawer), and a transformed item handed to a Region publishes the wrong hitbox. They
    // also live inside `dockColumn`, anchored to the bottom of a window taller than the
    // dock: when the column moves, a control's own x/y does not change, so a Region bound
    // to it is never told to rebuild and the mask stays where the column used to be. The
    // proxies are untransformed children of the window whose geometry is the column's
    // offset plus the control's, so any move on either level rebuilds the mask.
    Region {
        id: dockSurfaceRegion
        item: dockSurfaceHit
    }

    Region {
        id: workspacePrevRegion
        item: workspacePrevHit
    }

    Region {
        id: workspaceNextRegion
        item: workspaceNextHit
    }

    Region {
        id: searchRegion
        item: searchHit
    }

    Region {
        id: navigationRegion
        item: navigationHit
    }

    Region {
        id: appsRegion
        item: appsHit
    }

    // ── Hit proxies: geometry only, nothing drawn, no transform ─────────────
    Item {
        id: dockSurfaceHit
        x: dockBackground.x
        y: dockBackground.y
        width: root.dockHasBackground ? dockBackground.width : 0
        height: root.dockHasBackground ? dockBackground.height : 0
    }

    Item {
        id: workspacePrevHit
        x: dockColumn.x + appRowArea.x + workspacePrevButton.x
        y: dockColumn.y + appRowArea.y + workspacePrevButton.y
        width: root.workspaceArrowsRevealed ? workspacePrevButton.width : 0
        height: root.workspaceArrowsRevealed ? workspacePrevButton.height : 0
    }

    Item {
        id: workspaceNextHit
        x: dockColumn.x + appRowArea.x + workspaceNextButton.x
        y: dockColumn.y + appRowArea.y + workspaceNextButton.y
        width: root.workspaceArrowsRevealed ? workspaceNextButton.width : 0
        height: root.workspaceArrowsRevealed ? workspaceNextButton.height : 0
    }

    Item {
        id: searchHit
        x: dockColumn.x + appRowArea.x + searchBar.x
        y: dockColumn.y + appRowArea.y + searchBar.y
        width: root.searchRevealed ? searchBar.width : 0
        height: root.searchRevealed ? searchBar.height : 0
    }

    Item {
        id: navigationHit
        x: dockColumn.x + appRowArea.x + navigationPill.x
        y: dockColumn.y + appRowArea.y + navigationPill.y
        width: root.navigationRevealed ? navigationPill.width : 0
        height: root.navigationRevealed ? navigationPill.height : 0
    }

    Item {
        id: appsHit
        x: dockColumn.x + appRowArea.x + appRow.x
        y: dockColumn.y + appRowArea.y + appRow.y
        width: root.appsRevealed ? appRow.width : 0
        height: root.appsRevealed ? appRow.height : 0
    }

    /**
     * The dock's surface, when it has one.
     *
     * Declared before the column so it stays behind it — declaration order is depth here —
     * and carrying the same travel and fade, so with the drawer coming up the surface is
     * part of what rises rather than a rectangle the dock leaves behind.
     */
    Rectangle {
        id: dockBackground
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: root.dockBackgroundFloating ? Appearance.sizes.elevationMargin : 0
        anchors.rightMargin: root.dockBackgroundFloating ? Appearance.sizes.elevationMargin : 0
        anchors.bottomMargin: root.dockBackgroundFloating ? Appearance.sizes.elevationMargin : 0

        /**
         * The dock's shelf surface matches the control band with its elevation padding.
         * The page counter sits safely above it on the wallpaper and does not affect
         * the shelf's vertical dimensions or placement.
         */
        height: root.appRowBandHeight + root.dockVerticalPadding * 2
        visible: root.dockHasBackground
        color: root.dockBackgroundColor

        // A bar spans the screen and ends where the screen does, so it is square — the same
        // shape a taskbar or a shelf has. Only the floating slab is rounded, because none of
        // its edges are the screen's.
        radius: root.dockBackgroundFloating ? Appearance.rounding.large : 0

        opacity: dockColumn.opacity
        transform: Translate {
            y: -root.drawerProgress * root.dockContentHeight
        }

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(dockBackground)
        }
    }

    /**
     * The workspace indicator (page dots) floating above the dock.
     *
     * Anchored directly above the control band so its appearance and fade out (e.g. when
     * entering an occupied workspace) never modifies the dock's height or vertical position.
     */
    Item {
        id: pageCounterSlot
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: dockColumn.top
        anchors.bottomMargin: root.dockHasBackground
            ? Appearance.sizes.elevationMargin * 1.5 : Appearance.sizes.elevationMargin / 2
        width: pageCounterLoader.implicitWidth
        height: pageCounterLoader.implicitHeight
        visible: opacity > 0.001
        opacity: root.pageCounterVisible ? (1 - Math.max(0, (root.drawerProgress - 0.55) / 0.45)) : 0

        transform: Translate {
            y: -root.drawerProgress * root.dockContentHeight
        }

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(pageCounterSlot)
        }

        Loader {
            id: pageCounterLoader
            anchors.centerIn: parent
            width: implicitWidth
            height: implicitHeight
            active: root.pageCounterConfigured

            sourceComponent: RowLayout {
                spacing: Appearance.sizes.elevationMargin * 0.875

                Repeater {
                    model: root.monitorWorkspaces

                    delegate: Rectangle {
                        required property int modelData
                        readonly property bool current: modelData === root.activeWorkspaceId

                        implicitWidth: current ? root.pageIndicatorSize * 3 : root.pageIndicatorSize
                        implicitHeight: root.pageIndicatorSize
                        radius: Appearance.rounding.full
                        color: root.dockOnSurfaceColor
                        opacity: current ? 0.95 : 0.45

                        Behavior on implicitWidth {
                            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                        }
                    }
                }
            }
        }
    }

    Item {
        id: dockColumn
        // Bottom-anchored rather than filling: the surface is taller than the dock now, and
        // the extra height is headroom above it, not around it.
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        // The slab's inset applies to the controls too, on every side it applies to the
        // slab. Without it the workspace arrows sat exactly on the slab's rounded corners
        // and read as half-circles bleeding onto the wallpaper.
        anchors.leftMargin: Appearance.sizes.elevationMargin + root.dockBottomInset
        anchors.rightMargin: Appearance.sizes.elevationMargin + root.dockBottomInset
        anchors.topMargin: root.dockVerticalPadding
        anchors.bottomMargin: root.dockVerticalPadding + root.dockBottomInset
        height: root.appRowBandHeight
        implicitHeight: root.appRowBandHeight

        // Rises with the sheet rather than dropping away from it: the drawer is pulled up
        // out of the dock, so the dock is part of what is being pulled.
        //
        // The fade is held back to the last stretch. Fading linearly made the dock vanish
        // while it was still on screen and still moving, which read as it being deleted
        // mid-gesture rather than travelling with the sheet.
        opacity: 1 - Math.max(0, (root.drawerProgress - 0.55) / 0.45)
        transform: Translate {
            y: -root.drawerProgress * root.dockContentHeight
        }

        Item {
            id: appRowArea
            anchors.fill: parent

            // Both arrows sit at the extreme ends, outside everything else: they are about
            // the screen you are on, not about what is on it.
            TabletNavButton {
                id: workspacePrevButton
                anchors.left: parent.left
                anchors.leftMargin: Appearance.sizes.elevationMargin
                anchors.verticalCenter: parent.verticalCenter
                visible: root.workspaceArrowsRevealed
                opacity: visible ? 1 : 0
                symbol: "chevron_left"
                buttonSize: root.appButtonSize
                symbolSize: Math.round(root.appButtonSize * 0.45)
                onActivated: root.moveWorkspace(-1)

                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(workspacePrevButton)
                }
            }

            TabletNavButton {
                id: workspaceNextButton
                anchors.right: parent.right
                anchors.rightMargin: Appearance.sizes.elevationMargin
                anchors.verticalCenter: parent.verticalCenter
                visible: root.workspaceArrowsRevealed
                opacity: visible ? 1 : 0
                symbol: "chevron_right"
                buttonSize: root.appButtonSize
                symbolSize: Math.round(root.appButtonSize * 0.45)
                onActivated: root.moveWorkspace(1)

                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(workspaceNextButton)
                }
            }

            TabletDockSearchBar {
                id: searchBar
                anchors.left: root.workspaceArrowsRevealed ? workspacePrevButton.right : parent.left
                anchors.leftMargin: Appearance.sizes.elevationMargin
                anchors.verticalCenter: parent.verticalCenter
                width: searchBar.compact
                    ? root.appButtonSize
                    : Math.min(root.searchBarWidth, parent.width * 0.3)
                barHeight: root.appButtonSize
                barStyle: root.searchBarStyle
                leadingAction: root.tabletDock?.searchLeadingAction ?? "search"
                trailingAction: root.tabletDock?.searchTrailingAction ?? "apps"
                placeholderText: root.tabletDock?.searchPlaceholder ?? ""
                visible: root.searchRevealed
                opacity: visible ? 1 : 0
                transform: Translate {
                    y: (1 - searchBar.opacity) * root.appButtonSize
                }

                Behavior on opacity {
                    animation: Appearance.animation.elementMove.numberAnimation.createObject(searchBar)
                }
                Behavior on width {
                    animation: Appearance.animation.elementMove.numberAnimation.createObject(searchBar)
                }

                onActivated: GlobalStates.openAppDrawer(root.screenName)
                onActionTriggered: actionId => root.runSearchAction(actionId)
            }

            Rectangle {
                id: navigationPill
                anchors.right: root.workspaceArrowsRevealed ? workspaceNextButton.left : parent.right
                anchors.rightMargin: Appearance.sizes.elevationMargin
                anchors.verticalCenter: parent.verticalCenter
                visible: root.navigationRevealed
                opacity: visible ? 1 : 0
                implicitWidth: navigationRow.implicitWidth + Appearance.sizes.elevationMargin
                implicitHeight: root.appButtonSize
                radius: Appearance.rounding.full
                color: Appearance.colors.colLayer1

                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                RowLayout {
                    id: navigationRow
                    anchors.centerIn: parent
                    spacing: Appearance.sizes.elevationMargin * 1.25

                    Repeater {
                        model: root.navigationOrder

                        delegate: TabletNavButton {
                            required property string modelData
                            symbol: root.navigationSymbol(modelData)
                            buttonSize: root.navigationButtonSize
                            symbolSize: Math.round(root.navigationButtonSize * 0.625)
                            onActivated: root.activateNavigation(modelData)
                        }
                    }
                }
            }

            RowLayout {
                id: appRow
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                spacing: Appearance.sizes.elevationMargin
                visible: root.appsRevealed
                opacity: visible ? 1 : 0
                transform: Translate {
                    y: (1 - appRow.opacity) * root.appButtonSize
                }

                Behavior on opacity {
                    animation: Appearance.animation.elementMove.numberAnimation.createObject(appRow)
                }

                Repeater {
                    model: root.pinnedApps

                    delegate: TabletDockButton {
                        required property string modelData
                        appId: modelData
                        iconSize: root.appIconSize
                        buttonSize: root.appButtonSize
                        running: root.isRunning(modelData)
                        preferFocus: root.dockPrefersFocus
                        doubleTapWindowMs: root.dockDoubleTapMs
                        onActivated: root.launch(modelData)
                        onNewInstanceRequested: root.launch(modelData)
                    }
                }

                Rectangle {
                    visible: root.showAppDividers && root.pinnedApps.length > 0 && root.recentApps.length > 0
                    Layout.preferredWidth: Appearance.sizes.elevationMargin / 8
                    Layout.preferredHeight: root.appButtonSize * 0.45
                    Layout.leftMargin: Appearance.sizes.elevationMargin / 2
                    Layout.rightMargin: Appearance.sizes.elevationMargin / 2
                    radius: Appearance.rounding.full
                    color: root.dockOnSurfaceColor
                    opacity: 0.3
                }

                Repeater {
                    model: root.recentApps

                    delegate: TabletDockButton {
                        required property string modelData
                        appId: modelData
                        iconSize: root.appIconSize
                        buttonSize: root.appButtonSize
                        running: true
                        preferFocus: root.dockPrefersFocus
                        doubleTapWindowMs: root.dockDoubleTapMs
                        onActivated: root.launch(modelData)
                        onNewInstanceRequested: root.launch(modelData)
                    }
                }

                TabletDockOverflowButton {
                    id: overflowButton
                    visible: root.recentsOverflowing && root.overflowApps.length > 0
                    appIds: root.overflowApps
                    iconSize: root.appIconSize
                    buttonSize: root.appButtonSize
                    onActivated: overflowMenu.open()

                    TabletDockOverflowMenu {
                        id: overflowMenu
                        anchorItem: overflowButton
                        appIds: root.overflowApps
                    }
                }

                Rectangle {
                    visible: root.showAppDividers && root.showAppDrawerButton
                        && (root.pinnedApps.length > 0 || root.recentApps.length > 0
                            || root.recentsOverflowing)
                    Layout.preferredWidth: Appearance.sizes.elevationMargin / 8
                    Layout.preferredHeight: root.appButtonSize * 0.45
                    Layout.leftMargin: Appearance.sizes.elevationMargin / 2
                    Layout.rightMargin: Appearance.sizes.elevationMargin / 2
                    radius: Appearance.rounding.full
                    color: root.dockOnSurfaceColor
                    opacity: 0.3
                }

                TabletDockButton {
                    visible: root.showAppDrawerButton
                    iconSize: root.appIconSize
                    buttonSize: root.appButtonSize
                    onActivated: TabletNavigation.appDrawer(root.screenName)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "apps"
                        iconSize: root.appIconSize * 0.625
                        fill: 1
                        color: root.dockOnSurfaceColor
                        // The outline is what makes a glyph readable on an unknown
                        // wallpaper. On a surface of our own it is just a halo.
                        style: root.dockHasBackground ? Text.Normal : Text.Outline
                        styleColor: root.dockGlyphOutlineColor
                    }
                }
            }
        }
    }
}
