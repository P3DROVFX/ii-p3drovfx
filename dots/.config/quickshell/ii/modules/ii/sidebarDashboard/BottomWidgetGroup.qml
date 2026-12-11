pragma ComponentBehavior: Bound
import qs
import qs.modules.common
import qs.modules.common.animations
import qs.modules.common.widgets
import qs.services
import qs.modules.common.dashboardWidgets.calendar
import qs.modules.common.dashboardWidgets.todo
import qs.modules.common.dashboardWidgets.timer
import qs.modules.common.dashboardWidgets.notes
import QtQuick
import QtQuick.Layouts
import Quickshell
import "SidebarPerformancePolicy.js" as PerformancePolicy

Rectangle {
    id: root
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    clip: true

    // The expanded group keeps the calendar's natural 38px-cell height. Space
    // pressure is handled by the notification/bottom arbiter, not by shrinking
    // the selected widget when the sidebar banner is enabled.
    readonly property real naturalExpandedHeight: 350
    readonly property real expandedHeight: naturalExpandedHeight
    readonly property real collapsedHeight: collapsedBottomWidgetGroupRow.implicitHeight
    implicitHeight: effectivelyCollapsed ? collapsedHeight : expandedHeight
    property int selectedTab: Persistent.states.sidebar.bottomGroup.tab
    property int previousIndex: -1
    property bool collapsed: Persistent.states.sidebar.bottomGroup.collapsed
    property bool forceCollapsed: false
    readonly property bool effectivelyCollapsed: collapsed || forceCollapsed
    property bool keepWarm: false
    property bool showShortcutHints: false
    property bool chromeHintsVisible: false
    readonly property bool hintVisible: root.showShortcutHints && root.keyboardEnabled && !root.effectivelyCollapsed

    function selectTab(index) {
        root.selectedTab = Math.max(0, Math.min(root.tabs.length - 1, index));
        Persistent.states.sidebar.bottomGroup.tab = root.selectedTab;
    }
    property bool keyboardEnabled: GlobalStates.sidebarRightOpen
    onKeyboardEnabledChanged: { if (!root.keyboardEnabled) root.showShortcutHints = false; }
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (!root.Window.window.active) root.showShortcutHints = false;
        }
    }
    property int entranceTrigger: -1
    property int contentEntranceTrigger: -1
    readonly property bool entranceAnimationsEnabled: Config.options.sidebar.dashboardEntranceAnimations

    readonly property bool showNotesTab: Config.ready && (Config.options.sidebar?.bottomGroup?.notesTab ?? true) && (Config.options.notes?.enable ?? true)
    property var tabs: {
        const list = [
            {
                "type": "calendar",
                "name": Translation.tr("Calendar"),
                "icon": "calendar_month",
                "url": Qt.resolvedUrl("../../common/dashboardWidgets/calendar/CalendarWidget.qml"),
                "hasShortcutHints": true
            },
            {
                "type": "todo",
                "name": Translation.tr("To Do"),
                "icon": "check_circle",
                "url": Qt.resolvedUrl("../../common/dashboardWidgets/todo/TodoWidget.qml"),
                "hasShortcutHints": false
            },
            {
                "type": "timer",
                "name": Translation.tr("Timer"),
                "icon": "schedule",
                "url": Qt.resolvedUrl("../../common/dashboardWidgets/timer/PomodoroWidget.qml"),
                "hasShortcutHints": true
            }
        ];
        if (root.showNotesTab) {
            list.push({
                "type": "notes",
                "name": Translation.tr("Notes"),
                "icon": "note_stack",
                "url": Qt.resolvedUrl("../../common/dashboardWidgets/notes/NotesDashboardWidget.qml"),
                "hasShortcutHints": true
            });
        }
        return list;
    }

    readonly property var currentTabMeta: {
        const idx = Math.max(0, Math.min(root.selectedTab, root.tabs.length - 1));
        return root.tabs[idx];
    }

    // A retained dashboard loads the selected widget while hidden. A cold
    // dashboard starts its asynchronous Loader at the open request, so the
    // outer width motion never becomes a reason for a visible blank group.
    property bool contentActivated: false
    property bool outerSidebarAnimating: GlobalStates.rightSidebarAnimating
    property bool entrancePending: false

    // Armed when the group collapses while the sidebar is settled, and on tab
    // switches while settled: the next activation then creates the widget
    // synchronously (one pass) instead of incubating it over several frames.
    // Cold opens and activations during the sidebar slide stay asynchronous.
    property bool syncCreationArmed: false
    readonly property bool syncWidgetCreation: !root.effectivelyCollapsed
        && PerformancePolicy.shouldCreateSynchronouslyWhenSettled(
            root.syncCreationArmed, GlobalStates.sidebarRightOpen, root.outerSidebarAnimating)

    /// The control center hosts the dashboard without this group: never build its content.
    property bool suppressed: false

    function activateContentWhenSafe() {
        if (root.suppressed) {
            contentActivated = false;
            return;
        }
        contentActivated = PerformancePolicy.nextDeferredContentReady(
            contentActivated,
            GlobalStates.sidebarRightOpen,
            root.keepWarm
        );
    }

    onOuterSidebarAnimatingChanged: {
        if (!outerSidebarAnimating) {
            root.activateContentWhenSafe();
            if (root.entrancePending && !root.effectivelyCollapsed) {
                root.entrancePending = false;
                root.triggerContentEntrance();
            }
        }
    }

    Component.onCompleted: root.activateContentWhenSafe()

    onEffectivelyCollapsedChanged: {
        if (effectivelyCollapsed) {
            root.syncCreationArmed = GlobalStates.sidebarRightOpen && !root.outerSidebarAnimating;
        } else {
            root.activateContentWhenSafe();
        }
    }

    function triggerContentEntrance() {
        if (!root.entranceAnimationsEnabled || root.effectivelyCollapsed)
            return;
        root.contentEntranceTrigger++;
    }

    onEntranceTriggerChanged: {
        root.activateContentWhenSafe();
        root.triggerContentEntrance();
    }

    function setCollapsed(state) {
        Persistent.states.sidebar.bottomGroup.collapsed = state;
    }

    state: effectivelyCollapsed ? "collapsed" : "expanded"

    states: [
        State {
            name: "collapsed"
            PropertyChanges { target: collapsedBottomWidgetGroupRow; opacity: 1 }
            PropertyChanges { target: bottomWidgetGroupRow; opacity: 0 }
        },
        State {
            name: "expanded"
            PropertyChanges { target: collapsedBottomWidgetGroupRow; opacity: 0 }
            PropertyChanges { target: bottomWidgetGroupRow; opacity: 1 }
        }
    ]

    transitions: [
        Transition {
            from: "*"
            to: "*"
            SidebarGroupAnimation {
                properties: "opacity"
                animationSpec: Appearance.animation.elementMove
            }
        }
    ]

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (GlobalStates.sidebarRightOpen)
                root.activateContentWhenSafe();
        }
    }

    onStateChanged: {
        if (state === "collapsed") {
            root.entrancePending = false;
            chevronUpAnim.start();
        } else if (state === "expanded") {
            chevronDownAnim.start();
            if (GlobalStates.sidebarRightOpen) {
                if (root.outerSidebarAnimating) {
                    root.entrancePending = true;
                } else if (root.entranceTrigger >= 0) {
                    root.triggerContentEntrance();
                }
            }
        }
    }

    function handleKey(event) {
        if (!root.keyboardEnabled || root.effectivelyCollapsed)
            return false;
        root.showShortcutHints = event.key === Qt.Key_Control || !!(event.modifiers & Qt.ControlModifier);
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) && event.modifiers === Qt.ControlModifier) {
            root.selectTab(root.selectedTab + (event.key === Qt.Key_PageDown ? 1 : -1));
            return true;
        }
        if (event.modifiers === Qt.ControlModifier && event.key === Qt.Key_Tab && !event.isAutoRepeat) {
            root.selectTab((root.selectedTab + 1) % root.tabs.length);
            return true;
        }
        if (event.modifiers === Qt.ControlModifier && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !event.isAutoRepeat) {
            tabStack.item?.handleKey?.(event);
            return true;
        }
        return tabStack.item?.handleKey?.(event) ?? false;
    }

    function releaseKey(event) {
        if (event.key === Qt.Key_Control || !(event.modifiers & Qt.ControlModifier))
            root.showShortcutHints = false;
        tabStack.item?.releaseKey?.(event);
    }


    Keys.onPressed: event => { event.accepted = root.handleKey(event); }
    Keys.onReleased: event => root.releaseKey(event)

    // The thing when collapsed
    RowLayout {
        id: collapsedBottomWidgetGroupRow
        opacity: 0
        visible: opacity > 0

        spacing: 15

        CalendarHeaderButton {
            id: expandButton
            Layout.margins: 10
            Layout.rightMargin: 0
            forceCircle: true
            onClicked: () => {
                root.setCollapsed(false);
            }
            Accessible.name: Translation.tr("Expand widgets")
            tooltipText: Translation.tr("Expand widgets") + " (Ctrl+Shift+B)"
            contentItem: TaskShortcutContent {
                symbol: "keyboard_arrow_up"
                shortcut: "Ctrl\n⇧B"
                showHint: root.chromeHintsVisible
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1

                transform: Rotation {
                    id: chevronUpRotation
                    origin.x: expandButton.width / 2
                    origin.y: expandButton.height / 2
                    angle: 0
                }

                SidebarGroupAnimation {
                    id: chevronUpAnim
                    target: chevronUpRotation
                    property: "angle"
                    from: 180
                    to: 0
                    animationSpec: Appearance.animation.elementMove
                }
            }
        }

        StyledText {
            property int remainingTasks: Todo.list.filter(task => !task.done).length
            Layout.margins: 10
            Layout.leftMargin: 0
            // text: `${DateTime.collapsedCalendarFormat}   •   ${remainingTasks} task${remainingTasks > 1 ? "s" : ""}`
            text: Translation.tr("%1   •   %2 tasks").arg(DateTime.collapsedCalendarFormat).arg(String(remainingTasks))
            font.pixelSize: Appearance.font.pixelSize.large
            color: Appearance.colors.colOnLayer1
        }
    }

    // The thing when expanded
    RowLayout {
        id: bottomWidgetGroupRow

        opacity: 0
        visible: opacity > 0

        anchors.fill: parent
        // implicitHeight: tabStack.implicitHeight
        spacing: 20

        // Navigation rail
        Item {
            Layout.fillHeight: true
            Layout.fillWidth: false
            Layout.leftMargin: 10
            Layout.topMargin: 10
            implicitWidth: tabBar.implicitWidth
            // Navigation rail buttons
            NavigationRailTabArray {
                id: tabBar
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 5
                currentIndex: root.selectedTab
                Repeater {
                    model: root.tabs
                    NavigationRailButton {
                        id: navButton
                        required property int index
                        required property var modelData
                        // Tabs sit on Layer1: an unselected hover needs the
                        // elevated Layer2 state, while the selected tab is a
                        // secondary container with its own hover/press tokens.
                        showToggledHighlight: true
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colBackgroundActive: Appearance.colors.colLayer2Active
                        colBackgroundToggledActive: Appearance.colors.colSecondaryContainerActive
                        colRipple: Appearance.colors.colLayer2Active
                        colRippleToggled: Appearance.colors.colSecondaryContainerActive
                        toggled: root.selectedTab == index
                        buttonText: modelData.name
                        buttonIcon: modelData.icon
                        showShortcutBadge: root.hintVisible
                        onPressed: {
                            root.selectedTab = index;
                            Persistent.states.sidebar.bottomGroup.tab = index;
                        }

                        property real _navBtnScale: 1
                        property real _navBtnOpacity: 1
                        property bool _navBtnDone: true
                        scale: _navBtnDone ? 1 : _navBtnScale
                        opacity: _navBtnDone ? 1 : _navBtnOpacity

                        function finishEntrance() {
                            navEntranceStarter.stop();
                            _navBtnDone = true;
                            _navBtnScale = 1;
                            _navBtnOpacity = 1;
                        }

                        function startEntrance() {
                            if (!root.entranceAnimationsEnabled || root.contentEntranceTrigger < 0) {
                                finishEntrance();
                                return;
                            }
                            _navBtnDone = false;
                            _navBtnScale = 0.75;
                            _navBtnOpacity = 0;
                            navEntranceStarter.requestStart();
                        }

                        Component.onCompleted: root.contentEntranceTrigger >= 0
                            ? startEntrance() : finishEntrance()

                        Connections {
                            target: root
                            function onContentEntranceTriggerChanged() { navButton.startEntrance(); }
                            function onEntranceAnimationsEnabledChanged() {
                                if (!root.entranceAnimationsEnabled)
                                    navButton.finishEntrance();
                            }
                        }

                        Loader {
                            id: navEntranceController
                            active: root.entranceAnimationsEnabled
                            sourceComponent: Item {
                                function restart() { animation.restart(); }
                                function stop() { animation.stop(); }
                                SequentialAnimation {
                                    id: animation
                                    PauseAnimation {
                                        duration: Math.round(navButton.index
                                            * Appearance.animation.elementMove.duration * 0.15)
                                    }
                                    ParallelAnimation {
                                        SidebarGroupAnimation { target: navButton; property: "_navBtnOpacity"; from: 0; to: 1; animationSpec: Appearance.animation.elementMove }
                                        SidebarGroupAnimation { target: navButton; property: "_navBtnScale"; from: 0.75; to: 1; animationSpec: Appearance.animation.elementMove }
                                    }
                                    ScriptAction { script: navButton._navBtnDone = true }
                                }
                            }
                        }

                        DeferredAnimationStarter {
                            id: navEntranceStarter
                            controller: navEntranceController
                            enabled: root.entranceAnimationsEnabled
                        }

                    }
                }
            }
            // Collapse button
            CalendarHeaderButton {
                id: collapseButton
                anchors.left: parent.left
                anchors.top: parent.top
                forceCircle: true
                onClicked: () => {
                    root.setCollapsed(true);
                }
                Accessible.name: Translation.tr("Collapse widgets")
                tooltipText: Translation.tr("Collapse widgets") + " (Ctrl+Shift+B)"
                contentItem: TaskShortcutContent {
                    symbol: "keyboard_arrow_down"
                    shortcut: "Ctrl\n⇧B"
                    showHint: root.chromeHintsVisible
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1

                    transform: Rotation {
                        id: chevronDownRotation
                        origin.x: collapseButton.width / 2
                        origin.y: collapseButton.height / 2
                        angle: 0
                    }

                    SidebarGroupAnimation {
                        id: chevronDownAnim
                        target: chevronDownRotation
                        property: "angle"
                        from: -180
                        to: 0
                        animationSpec: Appearance.animation.elementMove
                    }
                }
            }
        }

        // Content area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            // implicitHeight: tabStack.implicitHeight
            Layout.topMargin: root.radius / 2
            Layout.bottomMargin: root.radius / 2
            Layout.rightMargin: root.radius / 2

            Loader {
                id: tabStack
                anchors.fill: parent
                // Declared before active so this binding settles first when an
                // expand activates the loader in the same cascade.
                asynchronous: !root.syncWidgetCreation
                // Unload the active bottom widget when collapsed so collapsing
                // the bottom group actually frees its RAM.
                active: root.contentActivated && !root.effectivelyCollapsed

                property url pendingUrl: root.currentTabMeta.url
                source: pendingUrl

                // Push properties imperatively instead of QQmlBind on tabStack.item:
                // Qt 6.11's QQmlBind::setObject() segfaults in QQmlPropertyPrivate::setBinding
                // when QQuickLoader::setActive() tears down its item.
                function syncTabProps() {
                    const it = tabStack.item;
                    if (!it)
                        return;
                    if (it.hasOwnProperty("entranceTrigger"))
                        it.entranceTrigger = root.contentEntranceTrigger;
                    if (it.hasOwnProperty("keyboardEnabled"))
                        it.keyboardEnabled = root.keyboardEnabled && !root.effectivelyCollapsed;
                    if (tabStack.source.toString().indexOf("TodoWidget") === -1
                            && it.hasOwnProperty("showShortcutHints"))
                        it.showShortcutHints = root.hintVisible;
                }

                onLoaded: {
                    root.syncCreationArmed = false;
                    tabStack.syncTabProps();
                }

                Connections {
                    target: root
                    function onContentEntranceTriggerChanged() { tabStack.syncTabProps(); }
                    function onKeyboardEnabledChanged() { tabStack.syncTabProps(); }
                    function onEffectivelyCollapsedChanged() { tabStack.syncTabProps(); }
                    function onHintVisibleChanged() { tabStack.syncTabProps(); }
                }

                Component.onCompleted: {
                    const idx = Math.max(0, Math.min(root.selectedTab, root.tabs.length - 1));
                    tabStack.pendingUrl = root.tabs[idx].url;
                    root.previousIndex = idx;
                }

                Connections {
                    target: root
                    function onSelectedTabChanged() {
                        const idx = Math.max(0, Math.min(root.selectedTab, root.tabs.length - 1));
                        if (!root.contentActivated || root.effectivelyCollapsed || !tabStack.item) {
                            tabStack.pendingUrl = root.tabs[idx].url;
                            root.previousIndex = idx;
                            return;
                        }
                        root.syncCreationArmed = GlobalStates.sidebarRightOpen && !root.outerSidebarAnimating;
                        if (root.selectedTab > root.previousIndex)
                            tabSwitchAnimation.down = true;
                        else if (root.selectedTab < root.previousIndex)
                            tabSwitchAnimation.down = false;
                        root.triggerContentEntrance();
                        tabSwitchAnimation.restart();
                    }
                }
            }

            TabSwitchAnim {
                id: tabSwitchAnimation
            }
        }
    }

    component TabSwitchAnim: SequentialAnimation {
        id: switchAnim
        property bool down: false
        ParallelAnimation {
            PropertyAnimation {
                target: tabStack
                properties: "opacity"
                to: 0
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
            PropertyAnimation {
                target: tabStack.anchors
                properties: "topMargin"
                to: 10 * (switchAnim.down ? -1 : 1)
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
        }
        PropertyAction {
            target: tabStack
            property: "pendingUrl"
            value: root.tabs[Math.max(0, Math.min(root.selectedTab, root.tabs.length - 1))].url
        } // The source change happens here
        ParallelAnimation {
            PropertyAnimation {
                target: tabStack.anchors
                properties: "topMargin"
                from: 10 * -(switchAnim.down ? -1 : 1)
                to: 0
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
            }
            PropertyAnimation {
                target: tabStack
                properties: "opacity"
                to: 1
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
            }
        }
        ScriptAction {
            script: {
                root.previousIndex = root.selectedTab;
            }
        }
    }
}
