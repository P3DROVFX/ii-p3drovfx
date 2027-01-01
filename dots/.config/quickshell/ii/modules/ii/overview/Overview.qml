import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false

    signal setSearchingTextRequested(string text)
    signal exitActivePanelRequested

    Loader {
        id: overviewVariantsLoader
        // Keep this Scope alive for shortcuts and IPC, but do not construct the
        // classic per-monitor windows while the shared App Drawer is selected.
        active: !GlobalStates.overviewUsesAppDrawer
            && !GlobalStates.searchConnectActive
            && !GlobalStates.floatingNotchOwnsSearch
        sourceComponent: Component {
            Variants {
                id: overviewVariant

                property var variantModel: Quickshell.screens

                model: overviewVariant.variantModel

                LazyLoader {
                    id: realOverviewLoader
                    required property var modelData
                    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)
                    property int monitorIndex: overviewVariant.variantModel.indexOf(modelData)
                    // `monitorFor()` can briefly be null while the screen list
                    // is settling. Comparing two undefined names made every
                    // per-screen loader look focused during that window. Use
                    // the stable ShellScreen name and require a real focused
                    // monitor so only one surface can be active.
                    readonly property string screenName: modelData ? modelData.name : ""
                    readonly property string focusedMonitorName: GlobalStates.overviewMonitor
                    property bool monitorIsFocused: Quickshell.screens.length <= 1
                        || (screenName !== "" && focusedMonitorName !== "" && screenName === focusedMonitorName)
                    property bool contentKeepAlive: false
                    // Prepare only the focused monitor after startup. Debounce monitor
                    // changes so crossing a screen doesn't construct a window in passing,
                    // and hold a recently focused monitor's hidden window briefly so
                    // moving focus back and forth between monitors does not tear down
                    // and recreate its PanelWindow + GL context every time.
                    property bool warm: false
                    property bool retained: false
                    property Timer warmTimer: Timer {
                        interval: 350
                        running: PanelSchedule.bootSettled && realOverviewLoader.monitorIsFocused
                            && !GlobalStates.screenLocked && !realOverviewLoader.warm
                        onTriggered: realOverviewLoader.warm = true
                    }
                    property Timer coolTimer: Timer {
                        interval: 45000
                        repeat: false
                        onTriggered: {
                            realOverviewLoader.retained = false;
                            realOverviewLoader.warm = false;
                        }
                    }
                    property Connections lockReleaseConn: Connections {
                        target: GlobalStates
                        function onScreenLockedChanged() {
                            if (GlobalStates.screenLocked) {
                                realOverviewLoader.coolTimer.stop();
                                realOverviewLoader.retained = false;
                                realOverviewLoader.warm = false;
                            }
                        }
                    }
                    property bool visualActive: false

                    // The loaded window flips these from inside its own creation and destruction,
                    // which run inside the write of `active` itself; a synchronous write there is
                    // a binding loop, so the flip lands one tick later.
                    function setVisualActiveLater(value) {
                        Qt.callLater(() => {
                            if (realOverviewLoader) realOverviewLoader.visualActive = value;
                        });
                    }
                    function setContentKeepAliveLater(value) {
                        Qt.callLater(() => {
                            if (realOverviewLoader) realOverviewLoader.contentKeepAlive = value;
                        });
                    }

                    onMonitorIsFocusedChanged: {
                        if (monitorIsFocused) {
                            coolTimer.stop();
                            retained = false;
                        } else {
                            visualActive = false;
                            if (warm && !GlobalStates.screenLocked) {
                                retained = true;
                                coolTimer.restart();
                            } else {
                                coolTimer.stop();
                                retained = false;
                                warm = false;
                            }
                        }
                    }

                    active: (monitorIsFocused && (contentKeepAlive || GlobalStates.overviewOpen
                        || visualActive || (warm && !GlobalStates.screenLocked)))
                        || (retained && !GlobalStates.screenLocked)

                    onItemChanged: {
                        // Close-time cleanup runs before the exit animation ends.
                        // Collect wrappers only after the window tree is released.
                        if (!item)
                            Qt.callLater(LauncherSearch.collectReleasedResults);
                    }

                    component: PanelWindow {
                        id: root

                        screen: realOverviewLoader.modelData
                        readonly property bool monitorIsFocused: realOverviewLoader.monitorIsFocused
                        readonly property int monitorIndex: realOverviewLoader.monitorIndex
                        readonly property bool keepAlive: searchWidget.keepAlive
                        readonly property bool isBottomBar: !BarPlacement.vertical && BarPlacement.bottom

                        readonly property var backgroundController: GlobalStates.overviewBackgroundControllerFor(root.screen?.name ?? "")
                        // Real Gnome: compact thumbnails on top, the window picker
                        // in the free area under them.
                        readonly property bool realGnome: !!backgroundController && backgroundController.isRealGnome
                        readonly property var monitorReserved: HyprlandData.monitors.find(m => m.name === root.screen?.name)?.reserved ?? [0, 0, 0, 0]
                        // Screen coordinates -> window coordinates (the window
                        // starts at the usable area and reaches past it by 2 margins).
                        readonly property real screenOffsetX: root.margin * 2 - root.monitorReserved[0]
                        readonly property real screenOffsetY: root.margin * 2 - root.monitorReserved[1]
                        function publishRealGnomeArea() {
                            if (!root.realGnome || !root.screen || searchWidgetWrapper.height < 24 || root.searchSurfaceOwned)
                                return;
                            const reserved = root.monitorReserved;
                            const screenW = root.screen.width;
                            const screenH = root.screen.height;
                            const width = screenW - reserved[0] - reserved[2];
                            if (root.isBottomBar) {
                                const top = searchWidgetWrapper.y - root.screenOffsetY - 12;
                                GlobalStates.setRealGnomeArea(root.screen.name, Qt.rect(reserved[0], reserved[1], width, top - reserved[1]));
                            } else {
                                const bottom = searchWidgetWrapper.y + searchWidgetWrapper.height - root.screenOffsetY + 12;
                                // The workspace indicator keeps the bottom strip.
                                GlobalStates.setRealGnomeArea(root.screen.name, Qt.rect(reserved[0], bottom, width, screenH - reserved[3] - 40 - bottom));
                            }
                        }
                        Timer {
                            id: realGnomeAreaTimer
                            interval: 32
                            onTriggered: root.publishRealGnomeArea()
                        }
                        onRealGnomeChanged: {
                            if (root.monitorIsFocused)
                                realGnomeAreaTimer.restart();
                        }
                        Connections {
                            target: searchWidgetWrapper
                            function onHeightChanged() {
                                if (root.monitorIsFocused)
                                    realGnomeAreaTimer.restart();
                            }
                            function onYChanged() {
                                if (root.monitorIsFocused)
                                    realGnomeAreaTimer.restart();
                            }
                        }
                        function resetUnfocusedVisualState() {
                            overviewRevealAnim.stop();
                            overviewExitAnim.stop();
                            overviewReturnAnim.stop();
                            slideInParallel.stop();
                            slideOutParallel.stop();
                            slideInStartTimer.stop();
                            root.isClosing = false;
                            root.overviewExitProgress = 0.0;
                            root.overviewRevealProgress = 0.0;
                            root.overviewFadeProgress = 0.0;
                            searchWidgetWrapper.slideOpacity = 0.0;
                            searchWidgetWrapper.slideY = searchWidgetWrapper.initialYOffset;
                        }

                        onMonitorIsFocusedChanged: {
                            if (!root.monitorIsFocused) {
                                realGnomeAreaTimer.stop();
                                delayedGrabTimer.stop();
                                grab.active = false;
                                root.resetUnfocusedVisualState();
                            } else if (GlobalStates.overviewOpen) {
                                Qt.callLater(root.syncOverviewReveal);
                            }
                        }

                        readonly property bool backgroundAnimating: backgroundController
                            && backgroundController.progress > 0.001 && backgroundController.progress < 0.999
                        readonly property string animStyle: (Config.options.overview.animationStyle === "none") ? "none" : ((GlobalStates.searchCenterMode || Config.options.search.suggestions.enable) ? "zoom" : (Config.options.overview.animationStyle ?? "bounce"))

                        WlrLayershell.namespace: "quickshell:overview"
                        WlrLayershell.layer: WlrLayer.Overlay
                        WlrLayershell.keyboardFocus: root.monitorIsFocused && GlobalStates.overviewOpen
                            ? WlrKeyboardFocus.OnDemand
                            : WlrKeyboardFocus.None
                        color: "transparent"

                        property int animDurationEnter: root.animStyle === "none" ? 0 : Math.round(420 * Appearance.animMultiplier)
                        property int animDurationExit: root.animStyle === "none" ? 0 : Math.round(260 * Appearance.animMultiplier)
                        property list<real> animCurveEnter: Appearance.animationCurves.expressiveFastSpatial
                        property list<real> animCurveExit: Appearance.animationCurves.emphasizedAccel
                        property bool isClosing: false
                        /**
                         * Whether a panel (AI or hosted) owns the search surface.
                         * `GlobalStates` is read first on purpose: it is a singleton,
                         * so the binding always records a dependency on it, while an
                         * `id` that is not yet constructed when the binding is first
                         * evaluated records none at all.
                         */
                        function evaluateSearchPanelOwned() {
                            return GlobalStates.searchPanelActive
                                || (searchWidget?.isAiMode ?? false)
                                || (searchWidget?.isAnySpecialMode ?? false);
                        }
                        /**
                         * Panel ownership plus an ordinary query. Only the panel half
                         * unloads the grid: destroying it for every keystroke would
                         * rebuild every window thumbnail as soon as the query cleared.
                         */
                        function evaluateSearchSurfaceOwned() {
                            return root.evaluateSearchPanelOwned()
                                || GlobalStates.activeSearchQuery !== ""
                                || LauncherSearch.query !== "";
                        }
                        /**
                         * Read this through the function, never through the property,
                         * from anything that runs inside a change handler.
                         *
                         * The properties below are ordinary bindings, so they are
                         * refreshed by the same change notification that runs the
                         * handlers calling `syncOverviewReveal()` — and nothing orders
                         * a binding ahead of a `Connections` slot on the same signal.
                         * The `||` chain makes the order observable: while a panel owns
                         * the search the chain short-circuits, drops its dependency on
                         * `LauncherSearch.query`, and re-registers it behind the slot
                         * when the panel closes. From then on the handler saw the
                         * previous value of `overviewShouldShow`: leaving a panel left
                         * the grid hidden with an empty query, and the next keystroke
                         * revealed it underneath the results. Recomputing from the
                         * primitives cannot be stale, whoever calls it.
                         */
                        // On the scrolling layouts (native and zscroll) the scrolloverview
                        // plugin's overview stands behind the search in place of the
                        // shell's, from open to close. Without the plugin the shell
                        // draws its usual overview.
                        readonly property bool pluginOverviewWanted: root.monitorIsFocused && GlobalStates.overviewOpen
                            && !GlobalStates.searchConnectActive && GlobalStates.scrollingLayoutActive
                            && !GlobalStates.searchOnlyMode && !GlobalStates.panelOpenedDirectly
                        onPluginOverviewWantedChanged: {
                            if (root.pluginOverviewWanted)
                                ScrollOverviewPlugin.open();
                            else
                                ScrollOverviewPlugin.close();
                        }
                        function evaluateOverviewShouldShow() {
                            return !ScrollOverviewPlugin.hosting
                                && !GlobalStates.scrollingLayoutActive
                                && !root.evaluateSearchSurfaceOwned()
                                && !GlobalStates.searchOnlyMode
                                && !GlobalStates.searchCenterMode
                                && !Config.options.search.suggestions.enable
                                && (Config?.options.overview.enable ?? true);
                        }
                        readonly property bool searchPanelOwned: root.evaluateSearchPanelOwned()
                        readonly property bool searchSurfaceOwned: root.evaluateSearchSurfaceOwned()
                        readonly property bool overviewShouldShow: root.evaluateOverviewShouldShow()
                        // Covers every input that has no explicit Connections of its
                        // own (search-only, centred search, suggestions, the overview
                        // toggle): the handler of a property always runs after that
                        // property holds its new value.
                        onOverviewShouldShowChanged: {
                            if (root.monitorIsFocused)
                                root.syncOverviewReveal();
                        }
                        property real overviewRevealProgress: 1.0
                        property real overviewFadeProgress: 1.0
                        property bool _overviewRevealInitialized: false
                        /**
                         * How far the grid has left because the search took the screen.
                         *
                         * Typing used to zero the reveal on the spot, so the grid did
                         * not leave at all — it vanished under a panel that was only
                         * starting to grow. It is now pushed out the way the search
                         * grows, away from the bar: the classic grid's anchor carries
                         * it along with the growing surface, and `overviewExitShift`
                         * adds a push while it fades. Pulling it up towards the bar
                         * instead read as the grid fleeing into the search. Clearing
                         * the query plays the push backwards.
                         */
                        property real overviewExitProgress: 0.0
                        // The grid is pushed the way the search grows: away from
                        // the bar. Its anchor already carries it along with the
                        // growing surface; this is the extra push it gets while it
                        // fades, so it reads as shoved aside rather than pulled up.
                        readonly property real overviewExitShift: root.overviewExitProgress
                            * (root.isBottomBar ? -1 : 1) * Appearance.sizes.elevationMargin * 6

                        /**
                         * The push runs on the search surface's own height animation
                         * (duration and curve), so grid and surface move as one.
                         *
                         * The fade spans the same duration on OutCubic. The surface's
                         * growth — which carries the grid — does most of its travel in
                         * the first frames: a linear fade left the grid opaque while it
                         * was already far down, and one on the growth's own curve over
                         * half the span made it vanish before it had visibly moved.
                         */
                        readonly property int overviewPushDuration: root.animStyle === "none" ? 0 : Appearance.animation.elementMoveSmall.duration
                        ParallelAnimation {
                            id: overviewExitAnim
                            NumberAnimation {
                                target: root
                                property: "overviewExitProgress"
                                to: 1.0
                                duration: root.overviewPushDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                            }
                            NumberAnimation {
                                target: root
                                property: "overviewFadeProgress"
                                to: 0.0
                                // Between the two extremes already tried: linear over
                                // the push left the grid opaque far down the screen,
                                // emphasizedDecel over half of it was gone almost at once.
                                duration: root.overviewPushDuration
                                easing.type: Easing.OutCubic
                            }
                        }

                        ParallelAnimation {
                            id: overviewReturnAnim
                            NumberAnimation {
                                target: root
                                property: "overviewExitProgress"
                                to: 0.0
                                duration: root.animDurationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: root.animCurveEnter
                            }
                            NumberAnimation {
                                target: root
                                property: "overviewFadeProgress"
                                to: 1.0
                                duration: root.animDurationEnter
                                easing.type: Easing.OutCubic
                            }
                        }

                        ParallelAnimation {
                            id: overviewRevealAnim
                            NumberAnimation {
                                target: root
                                property: "overviewRevealProgress"
                                from: 0.0
                                to: 1.0
                                duration: root.animDurationEnter
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: root.animCurveEnter
                            }
                            NumberAnimation {
                                target: root
                                property: "overviewFadeProgress"
                                from: 0.0
                                to: 1.0
                                duration: root.animDurationEnter
                                easing.type: Easing.OutCubic
                            }
                        }

                        function syncOverviewReveal() {
                            if (!root._overviewRevealInitialized || !root.monitorIsFocused)
                                return;

                            if (!GlobalStates.overviewOpen)
                                return;

                            const shouldShow = root.evaluateOverviewShouldShow();
                            // Only a slide style has somewhere to leave to; "zoom"
                            // never shows the grid and "none" must stay instant.
                            const slides = root.animStyle !== "none" && root.animStyle !== "zoom";

                            if (!shouldShow) {
                                overviewRevealAnim.stop();
                                overviewReturnAnim.stop();
                                if (!slides || root.overviewFadeProgress <= 0.001) {
                                    overviewExitAnim.stop();
                                    root.overviewRevealProgress = 0.0;
                                    root.overviewFadeProgress = 0.0;
                                    root.overviewExitProgress = 0.0;
                                    return;
                                }
                                // A keystroke per frame calls this repeatedly: let the
                                // exit that is already running finish.
                                if (overviewExitAnim.running)
                                    return;
                                overviewExitAnim.start();
                                return;
                            }

                            overviewExitAnim.stop();

                            if (root.animStyle === "none") {
                                overviewRevealAnim.stop();
                                overviewReturnAnim.stop();
                                root.overviewRevealProgress = 1.0;
                                root.overviewFadeProgress = 1.0;
                                root.overviewExitProgress = 0.0;
                                return;
                            }

                            // The grid left because of the search: bring it back along
                            // the path it took, from wherever the exit got to.
                            if (root.overviewExitProgress > 0) {
                                overviewRevealAnim.stop();
                                root.overviewRevealProgress = 1.0;
                                if (!overviewReturnAnim.running)
                                    overviewReturnAnim.start();
                                return;
                            }
                            overviewRevealAnim.stop();

                            // Force a real 0 -> 1 transition. This is intentionally
                            // explicit instead of relying on a Behavior over a binding.
                            root.overviewRevealProgress = 0.0;
                            root.overviewFadeProgress = 0.0;
                            Qt.callLater(() => {
                                if (root.monitorIsFocused && GlobalStates.overviewOpen && root.evaluateOverviewShouldShow())
                                    overviewRevealAnim.start();
                            });
                        }

                        function consumePendingSearchQuery() {
                            if (!root.monitorIsFocused || !GlobalStates.activeSearchQuery)
                                return;
                            root.setSearchingText(GlobalStates.activeSearchQuery);
                            GlobalStates.activeSearchQuery = "";
                        }

                        Connections {
                            target: LauncherSearch
                            function onQueryChanged() {
                                if (!root.monitorIsFocused)
                                    return;
                                root.syncOverviewReveal();
                            }
                        }

                        Connections {
                            target: searchWidget
                            function onIsAnySpecialModeChanged() {
                                if (!root.monitorIsFocused)
                                    return;
                                root.syncOverviewReveal();
                            }
                            function onIsAiModeChanged() {
                                if (!root.monitorIsFocused)
                                    return;
                                root.syncOverviewReveal();
                            }
                        }

                        Connections {
                            target: GlobalStates
                            function onSearchPanelActiveChanged() {
                                if (!root.monitorIsFocused)
                                    return;
                                root.syncOverviewReveal();
                            }
                            function onActiveSearchQueryChanged() {
                                if (!root.monitorIsFocused)
                                    return;
                                root.syncOverviewReveal();
                            }
                            function onOverviewOpenChanged() {
                                if (!root.monitorIsFocused) {
                                    root.resetUnfocusedVisualState();
                                    return;
                                }
                                // A grid that left for the search last session must
                                // enter with the window, not slide back from the bar
                                // on top of the window's own entrance.
                                if (GlobalStates.overviewOpen) {
                                    overviewExitAnim.stop();
                                    overviewReturnAnim.stop();
                                    root.overviewExitProgress = 0.0;
                                }
                                // The reveal is decided while the surface is open;
                                // every change that led up to the open was rejected
                                // by the guard at the top of syncOverviewReveal.
                                Qt.callLater(root.syncOverviewReveal);
                            }
                        }

                        Component.onCompleted: {
                            if (root.monitorIsFocused && GlobalStates.overviewOpen) {
                                realOverviewLoader.setVisualActiveLater(true);
                                root.consumePendingSearchQuery();
                                delayedGrabTimer.start();
                            }
                            root.overviewRevealProgress = root.evaluateOverviewShouldShow() ? 1.0 : 0.0;
                            root.overviewFadeProgress = root.overviewRevealProgress;
                            root._overviewRevealInitialized = true;
                        }

                        onKeepAliveChanged: realOverviewLoader.setContentKeepAliveLater(keepAlive)
                        Component.onDestruction: realOverviewLoader.setContentKeepAliveLater(false)

                        visible: root.monitorIsFocused
                            && (GlobalStates.overviewOpen || searchWidgetWrapper.slideOpacity > 0)
                        onVisibleChanged: {
                            if (root.visible)
                                realOverviewLoader.setVisualActiveLater(true);
                            else if (!GlobalStates.overviewOpen)
                                realOverviewLoader.setVisualActiveLater(false);
                        }

                        // Closing, the window must take no input at all: an empty item,
                        // not a null one, is the empty region. With the plugin's overview behind, only the search takes the
                        // pointer: the rest of the screen is the plugin's to click.
                        mask: Region {
                            item: !(root.monitorIsFocused && GlobalStates.overviewOpen) ? noInputRegion
                                : (ScrollOverviewPlugin.hosting ? searchWidgetWrapper : contentItem)
                        }
                        Item {
                            id: noInputRegion
                            width: 0
                            height: 0
                        }

                        anchors {
                            top: true
                            bottom: true
                            left: true
                            right: true
                        }
                        property int barSize: BarPlacement.vertical ? Appearance.sizes.verticalBarWindowWidth : Appearance.sizes.barHeight
                        property int margin: barSize * 2
                        margins {
                            top: -margin * 2
                            bottom: -margin * 2
                            left: -margin * 2
                            right: -margin * 2
                        }

                        Connections {
                            target: GlobalStates
                            function onOverviewOpenChanged() {
                                if (!root.monitorIsFocused) {
                                    delayedGrabTimer.stop();
                                    grab.active = false;
                                    return;
                                }
                                if (!GlobalStates.overviewOpen) {
                                    delayedGrabTimer.stop();
                                    grab.active = false;
                                    searchWidget.disableExpandAnimation();
                                    overviewScope.dontAutoCancelSearch = false;
                                } else {
                                    const hasIncomingQuery = GlobalStates.activeSearchQuery.length > 0;
                                    if (!hasIncomingQuery) {
                                        overviewScope.dontAutoCancelSearch = false;
                                    }
                                    root.consumePendingSearchQuery();
                                    delayedGrabTimer.start();
                                }
                            }
                        }

                        HyprlandFocusGrab {
                            id: grab
                            windows: [root]
                            property bool canBeActive: root.monitorIsFocused || GlobalStates.overviewOpen
                            active: false
                        }

                        // PanelWindow is a Wayland interface, not a QtQuick
                        // Item, so a Keys attached property here is ignored.
                        // Resolve Escape with a real window shortcut instead;
                        // it remains active even when the composer lost focus.
                        Shortcut {
                            enabled: root.monitorIsFocused && GlobalStates.overviewOpen && searchWidget.isAiMode
                            sequence: "Escape"
                            onActivated: searchWidget.handleEscape()
                        }

                        Timer {
                            id: delayedGrabTimer
                            interval: Config.options.hacks.arbitraryRaceConditionDelay
                            repeat: false
                            onTriggered: {
                                if (!root.monitorIsFocused || !grab.canBeActive)
                                    return;
                                grab.active = GlobalStates.overviewOpen;
                                if (grab.active) {
                                    searchWidget.focusSearchInput();
                                }
                            }
                        }

                        Connections {
                            target: overviewScope
                            function onSetSearchingTextRequested(text) {
                                if (!root.monitorIsFocused)
                                    return;
                                root.setSearchingText(text);
                            }
                            function onExitActivePanelRequested() {
                                if (!root.monitorIsFocused)
                                    return;
                                searchWidget.handleEscape();
                            }
                        }

                        function setSearchingText(text) {
                            if (!root.monitorIsFocused)
                                return;
                            searchWidget.setSearchingText(text);
                            searchWidget.focusFirstItem();
                        }

                        Item {
                            id: contentItem
                            LayoutMirroring.enabled: Config.interfaceRtl
                            LayoutMirroring.childrenInherit: true
                            anchors.fill: parent

                            MouseArea { // We could have used PanelWindow.mask to detect this, but this is more stable
                                anchors.fill: parent
                                enabled: root.monitorIsFocused && GlobalStates.overviewOpen
                                onClicked: GlobalStates.overviewOpen = false
                            }

                            Loader { // Real Gnome window picker input and affordances
                                id: realGnomePickerLoader
                                anchors.fill: parent
                                // The Dynamic Island hosts the picker when it owns search.
                                active: root.realGnome && root.monitorIsFocused && !GlobalStates.islandOwnsSearch
                                source: active ? Qt.resolvedUrl("RealGnomeWindowPicker.qml") : ""
                                Binding { target: realGnomePickerLoader.item; property: "screenName"; value: root.screen?.name ?? ""; when: realGnomePickerLoader.status === Loader.Ready }
                                Binding { target: realGnomePickerLoader.item; property: "offsetX"; value: root.screenOffsetX; when: realGnomePickerLoader.status === Loader.Ready }
                                Binding { target: realGnomePickerLoader.item; property: "offsetY"; value: root.screenOffsetY; when: realGnomePickerLoader.status === Loader.Ready }
                                Binding { target: realGnomePickerLoader.item; property: "shown"; value: GlobalStates.overviewOpen && root.overviewShouldShow && !!root.backgroundController && root.backgroundController.progress > 0.9; when: realGnomePickerLoader.status === Loader.Ready }
                            }

                            Loader { // Real Gnome workspace indicator
                                id: realGnomeIndicatorLoader
                                active: root.realGnome && root.monitorIsFocused && !GlobalStates.islandOwnsSearch
                                x: root.screenOffsetX + ((root.screen?.width ?? 0) - (item ? item.width : 0)) / 2
                                y: root.screenOffsetY + (root.screen?.height ?? 0) - root.monitorReserved[3] - 20 - (item ? item.height / 2 : 0)
                                source: active ? Qt.resolvedUrl("RealGnomeWorkspaceIndicator.qml") : ""
                                Binding { target: realGnomeIndicatorLoader.item; property: "screenName"; value: root.screen?.name ?? ""; when: realGnomeIndicatorLoader.status === Loader.Ready }
                                Binding { target: realGnomeIndicatorLoader.item; property: "shown"; value: GlobalStates.overviewOpen && root.overviewShouldShow && !!root.backgroundController && root.backgroundController.progress > 0.6; when: realGnomeIndicatorLoader.status === Loader.Ready }
                            }

                            Item { // Wrapper for animation
                                id: searchWidgetWrapper
                                readonly property bool isNotchMode: Config.ready && Config.options.bar.dynamicIsland.notchMode.enable
                                implicitHeight: isNotchMode ? GlobalStates.activeSearchHeight : searchWidget.implicitHeight
                                implicitWidth: isNotchMode ? GlobalStates.activeSearchWidth : searchWidget.implicitWidth
                                z: 999
                                visible: !isNotchMode
                                height: isNotchMode ? implicitHeight : searchWidget.height

                                // Slide from top/bottom — direction matches top bar / bottom bar
                                readonly property real slideOffset: (root.isBottomBar ? 1 : -1) * (implicitHeight + root.margin * 2 + Appearance.sizes.elevationMargin + 40)
                                readonly property real initialYOffset: (root.animStyle === "none" || GlobalStates.searchCenterMode || Config.options.search.suggestions.enable) ? 0 : (root.animStyle === "zoom" ? (root.isBottomBar ? 20 : -20) : searchWidgetWrapper.slideOffset)

                                // Driven directly — no Behavior, to avoid QML skipping anim while invisible
                                property real slideY: initialYOffset
                                property real slideOpacity: 0.0
                                opacity: isNotchMode ? 0.0 : slideOpacity
                                transform: [
                                    Translate {
                                        y: searchWidgetWrapper.slideY
                                    },
                                    Scale {
                                        origin.x: searchWidgetWrapper.width / 2
                                        origin.y: searchWidgetWrapper.height / 2
                                        xScale: root.animStyle === "zoom" ? (0.92 + 0.08 * searchWidgetWrapper.slideOpacity) : 1.0
                                        yScale: root.animStyle === "zoom" ? (0.92 + 0.08 * searchWidgetWrapper.slideOpacity) : 1.0
                                    }
                                ]



                                Timer {
                                    id: slideInStartTimer
                                    interval: 16 // 1 frame at 60fps — ensures QML paints reset before animating
                                    repeat: false
                                    onTriggered: {
                                        slideInYAnim.from = searchWidgetWrapper.initialYOffset;
                                        slideInYAnim.to = 0;
                                        slideInOpacityAnim.from = 0.0;
                                        slideInOpacityAnim.to = 1.0;
                                        slideInParallel.start();
                                    }
                                }

                                function triggerSlideIn() {
                                    slideOutParallel.stop();
                                    slideInParallel.stop();
                                    slideInStartTimer.stop();
                                    if (root.animStyle === "none") {
                                        searchWidgetWrapper.slideY = 0;
                                        searchWidgetWrapper.slideOpacity = 1.0;
                                        return;
                                    }
                                    searchWidgetWrapper.slideY = searchWidgetWrapper.initialYOffset;
                                    searchWidgetWrapper.slideOpacity = 0.0;
                                    slideInYAnim.from = searchWidgetWrapper.initialYOffset;
                                    slideInYAnim.to = 0;
                                    slideInOpacityAnim.from = 0.0;
                                    slideInOpacityAnim.to = 1.0;
                                    slideInParallel.start();
                                }

                                function triggerSlideOut() {
                                    slideInParallel.stop();
                                    slideOutParallel.stop();
                                    slideInStartTimer.stop();
                                    if (root.animStyle === "none") {
                                        searchWidgetWrapper.slideY = 0;
                                        searchWidgetWrapper.slideOpacity = 0.0;
                                        root.isClosing = false;
                                        return;
                                    }
                                    slideOutYAnim.from = searchWidgetWrapper.slideY;
                                    slideOutYAnim.to = searchWidgetWrapper.initialYOffset;
                                    slideOutOpacityAnim.from = searchWidgetWrapper.slideOpacity;
                                    slideOutOpacityAnim.to = 0.0;
                                    slideOutParallel.start();
                                }

                                ParallelAnimation {
                                    id: slideInParallel
                                    NumberAnimation {
                                        id: slideInYAnim
                                        target: searchWidgetWrapper
                                        property: "slideY"
                                        duration: root.animDurationEnter
                                        easing.type: root.animStyle === "bounce" ? Easing.OutBack : Easing.OutCubic
                                        easing.overshoot: root.animStyle === "bounce" ? 1.2 : 0
                                    }
                                    NumberAnimation {
                                        id: slideInOpacityAnim
                                        target: searchWidgetWrapper
                                        property: "slideOpacity"
                                        duration: root.animDurationEnter
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                ParallelAnimation {
                                    id: slideOutParallel
                                    NumberAnimation {
                                        id: slideOutYAnim
                                        target: searchWidgetWrapper
                                        property: "slideY"
                                        duration: root.animDurationExit
                                        easing.type: Easing.InCubic
                                    }
                                    NumberAnimation {
                                        id: slideOutOpacityAnim
                                        target: searchWidgetWrapper
                                        property: "slideOpacity"
                                        duration: root.animDurationExit
                                        easing.type: Easing.InCubic
                                        onFinished: {
                                            root.isClosing = false;
                                        }
                                    }
                                }

                                // A touchpad gesture is holding the reveal where the fingers are
                                // (GlobalStates.gestureDragSurface): the slide is a position, not
                                // an animation, until the gesture has settled.
                                function applyGestureDrag() {
                                    slideInParallel.stop();
                                    slideOutParallel.stop();
                                    slideInStartTimer.stop();
                                    const held = root.animStyle === "none" ? 1 : GlobalStates.gestureDragProgress;
                                    searchWidgetWrapper.slideY = searchWidgetWrapper.initialYOffset * (1 - held);
                                    searchWidgetWrapper.slideOpacity = GlobalStates.gestureDragProgress;
                                }

                                Connections {
                                    target: root
                                    function onVisibleChanged() {
                                        if (root.visible && GlobalStates.overviewDragging) {
                                            searchWidgetWrapper.applyGestureDrag();
                                            return;
                                        }
                                        if (root.visible && GlobalStates.overviewOpen) {
                                            // Window just became visible — trigger slide-in from scratch
                                            searchWidgetWrapper.triggerSlideIn();
                                        }
                                    }
                                }

                                Connections {
                                    target: GlobalStates
                                    function onGestureDragProgressChanged() {
                                        if (root.monitorIsFocused && GlobalStates.overviewDragging)
                                            searchWidgetWrapper.applyGestureDrag();
                                    }
                                    function onOverviewOpenChanged() {
                                        if (!root.monitorIsFocused) {
                                            slideInParallel.stop();
                                            slideOutParallel.stop();
                                            slideInStartTimer.stop();
                                            root.isClosing = false;
                                            searchWidgetWrapper.slideOpacity = 0.0;
                                            searchWidgetWrapper.slideY = searchWidgetWrapper.initialYOffset;
                                            return;
                                        }
                                        if (GlobalStates.overviewDragging) {
                                            searchWidgetWrapper.applyGestureDrag();
                                            return;
                                        }
                                        if (GlobalStates.overviewOpen) {
                                            if (root.visible) {
                                                searchWidgetWrapper.triggerSlideIn();
                                            }
                                            // If not visible yet, onVisibleChanged will handle it
                                        } else {
                                            searchWidgetWrapper.triggerSlideOut();
                                        }
                                    }
                                }

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        if (searchWidget.handleEscape()) {
                                            event.accepted = true;
                                            return;
                                        }
                                        GlobalStates.overviewOpen = false;
                                    }
                                }

                                width: implicitWidth
                                readonly property real centeredPreferredY: parent.height * Config.options.search.centerVerticalRatio - 29
                                readonly property real centeredSafeInset: root.margin * 2 + Appearance.sizes.elevationMargin
                                readonly property real centeredMaximumY: parent.height - searchWidget.implicitHeight - centeredSafeInset
                                y: GlobalStates.searchCenterMode
                                    ? Math.max(centeredSafeInset, Math.min(centeredPreferredY, centeredMaximumY))
                                    : (root.isBottomBar ? (parent.height - searchWidget.implicitHeight - (root.margin * 2 + Appearance.sizes.elevationMargin)) : (root.margin * 2 + Appearance.sizes.elevationMargin))
                                anchors.horizontalCenter: parent.horizontalCenter

                                SearchWidget {
                                    id: searchWidget
                                    surfaceAnimating: (root.animStyle !== "none") && (slideInParallel.running || slideOutParallel.running || root.backgroundAnimating)
                                    shadowOpacity: searchWidgetWrapper.slideOpacity
                                    surfaceMonitorName: root.screen?.name ?? ""
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                            }

                            Loader { // Classic overview
                                id: overviewLoader
                                anchors.bottom: root.isBottomBar ? searchWidgetWrapper.top : undefined
                                anchors.top: root.isBottomBar ? undefined : searchWidgetWrapper.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                // A panel owning the search destroys the grid rather
                                // than merely fading it: AI mode was already handled
                                // this way, and leaving every other hosted panel to
                                // opacity alone is what let the workspaces stay on
                                // screen behind them.
                                // Real Gnome has no grid: the plane and its neighbours are the workspaces.
                                active: root.visible && !root.realGnome && !GlobalStates.searchOnlyMode && !GlobalStates.searchCenterMode && !Config.options.search.suggestions.enable && (Config?.options.overview.enable ?? true) && !root.searchPanelOwned && (root.overviewShouldShow || root.overviewFadeProgress > 0.001)
                                // Driven by the reveal progress alone. Gating this on
                                // `overviewShouldShow` too meant a panel that opened
                                // without ever changing the query could leave the grid
                                // on screen behind it.
                                opacity: searchWidgetWrapper.slideOpacity * root.overviewFadeProgress
                                visible: opacity > 0.001



                                transform: [
                                    Translate {
                                        y: root.animStyle === "none" ? 0 : (root.animStyle === "zoom" ? ((1.0 - Math.min(1.0, Math.max(0.0, overviewLoader.opacity))) * (root.isBottomBar ? 30 : -30)) : searchWidgetWrapper.slideY + ((1.0 - root.overviewRevealProgress) * (root.isBottomBar ? -30 : 30)) + root.overviewExitShift)
                                    },
                                    Scale {
                                        origin.x: overviewLoader.implicitWidth / 2
                                        origin.y: overviewLoader.implicitHeight / 2
                                        xScale: root.animStyle === "zoom" ? (0.92 + 0.08 * Math.min(1.0, Math.max(0.0, overviewLoader.opacity))) : 1.0
                                        yScale: root.animStyle === "zoom" ? (0.92 + 0.08 * Math.min(1.0, Math.max(0.0, overviewLoader.opacity))) : 1.0
                                    }
                                ]

                                sourceComponent: OverviewWidget {
                                    panelWindow: root
                                    visible: root.overviewFadeProgress > 0.001
                                    monitorIndex: root.monitorIndex
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    onSetSearchingTextRequested: text => {
        if (GlobalStates.searchConnectActive || GlobalStates.floatingNotchOwnsSearch) {
            GlobalStates.activeSearchQuery = text;
        }
    }

    function togglePrefixedSearch(prefix) {
        GlobalStates.superReleaseMightTrigger = false;
        if (GlobalStates.overviewUsesAppDrawer) {
            const panel = SearchPanelRegistry.resolve(prefix);
            if (panel)
                GlobalStates.toggleAppDrawerTool("", panel.id);
            else
                GlobalStates.toggleOverview();
            return;
        }
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch && LauncherSearch.query.startsWith(prefix)) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        if (GlobalStates.overviewOpen) {
            overviewScope.setSearchingTextRequested(prefix);
        } else {
            // The default overview is lazy-loaded. Keep the prefix until its
            // PanelWindow exists so the first shortcut press is not lost.
            GlobalStates.activeSearchQuery = prefix;
            GlobalStates.panelOpenedDirectly = true;
            GlobalStates.overviewOpen = true;
        }
    }

    function toggleClipboard() {
        togglePrefixedSearch(Config.options.search.prefix.clipboard);
    }

    function toggleEmojis() {
        togglePrefixedSearch(Config.options.search.prefix.emojis);
    }

    function toggleBluetooth() {
        togglePrefixedSearch(Config.options.search.prefix.bluetooth);
    }

    function toggleMaterialSymbols() {
        togglePrefixedSearch(Config.options.search.prefix.materialSymbols);
    }

    function toggleTranslator() {
        togglePrefixedSearch(Config.options.search.prefix.translator);
    }

    function toggleTypingTest() {
        togglePrefixedSearch(Config.options.search.prefix.typingTest);
    }

    function toggleAi() {
        if (!SearchPanelRegistry.aiPolicyEnabled)
            return;
        togglePrefixedSearch(Config.options.search.prefix.ai);
    }

    IpcHandler {
        target: "search"

        function toggle() {
            GlobalStates.toggleOverview();
        }
        function workspacesToggle() {
            GlobalStates.toggleOverview();
        }
        function close() {
            GlobalStates.closeOverview();
        }
        function open() {
            GlobalStates.openOverview();
        }
        function setQuery(text: string): void {
            if (GlobalStates.overviewUsesAppDrawer)
                GlobalStates.appDrawerQuery = text;
            else
                overviewScope.setSearchingTextRequested(text);
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleClipboard();
        }
        function bluetoothToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleBluetooth();
        }
        function materialSymbolsToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleMaterialSymbols();
        }
        function translatorToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleTranslator();
        }
        function typingTestToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleTypingTest();
        }
        function aiToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleAi();
        }
        function searchOnlyToggle() {
            GlobalStates.superReleaseMightTrigger = false;
            GlobalStates.toggleSearchOnly();
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"

        onPressed: {
            GlobalStates.toggleOverview();
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.closeOverview();
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            GlobalStates.toggleOverview();
        }
    }
    GlobalShortcut {
        name: "searchOnlyToggle"
        description: "Toggles search only mode on press"

        onPressed: {
            GlobalStates.toggleSearchOnly();
        }
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        // Debounce: prevents double-fire from the global shortcuts protocol.
        // When SUPER_L is bound as both modifier (SUPER) and trigger key (SUPER_L),
        // the compositor sends `released` twice: once for the key release and once
        // for the modifier state change. The 50ms window catches both without
        // affecting normal press-release cycles.
        property double _lastToggleTime: 0

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            const now = Date.now();
            if (now - _lastToggleTime < 50)
                return;
            _lastToggleTime = now;

            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            // Inside a panel, Super is a step back to the plain search rather
            // than a step out of the launcher entirely. Leaving the panel clears
            // the flag synchronously, so a flag that survives the request was
            // stale and the press still belongs to the Overview.
            if (GlobalStates.overviewOpen && GlobalStates.searchPanelActive) {
                overviewScope.exitActivePanelRequested();
                if (!GlobalStates.searchPanelActive)
                    return;
            }
            GlobalStates.toggleOverview();
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release. " + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query on overview widget"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleEmojis();
        }
    }

    GlobalShortcut {
        name: "overviewMaterialSymbolsToggle"
        description: "Toggle Material Symbols search on overview widget"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleMaterialSymbols();
        }
    }

    GlobalShortcut {
        name: "overviewTranslatorToggle"
        description: "Toggle Translator search on overview widget"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleTranslator();
        }
    }

    GlobalShortcut {
        name: "overviewCommandsOpen"
        description: "Open Search directly in the Commands panel"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            GlobalStates.openSearchPanel("commands");
        }
    }

    GlobalShortcut {
        name: "overviewAiToggle"
        description: "Toggle AI chat on overview widget"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
            overviewScope.toggleAi();
        }
    }
}
