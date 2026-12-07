pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Item {
    id: root
    // Every motion in the overview and its panels answers to one switch:
    // Settings -> Overview -> Animation style -> None.
    readonly property bool animationsDisabled: Config.options.overview.animationStyle === "none"
    property bool hyprscrollingEnabled: false //FIXME
    readonly property bool enableManualScale: Config.options.overview.enableManualScale ?? false
    readonly property bool enableCascade: !root.animationsDisabled && !root.suppressEntrance
        && (Config.options.overview.enableCascadeAnimation ?? true)
    readonly property real autoScaleFactor: Config.options.overview.autoScaleFactor ?? 1.0

    // ── Layout, overridable by the host ──────────────────────────────────────
    /**
     * The grid and its scale normally come straight from the user's Overview
     * settings. A host that has its own fixed layout - the Dynamic Island, which
     * shows a small 2x3 grid whatever the desktop overview is set to - overrides
     * them here rather than writing to the settings everyone else reads.
     */
    property int gridRows: Config.options.overview.rows
    property int gridColumns: Config.options.overview.columns
    /** Greater than zero pins the scale, ignoring both automatic and manual scaling. */
    property real fixedScale: 0
    /** The host plays the entrance itself, so the overview does not play its own. */
    property bool suppressEntrance: false
    /**
     * Drawn on the host's own surface rather than on a panel of its own.
     *
     * Inside the Dynamic Island the grid is part of the island's body, so a second
     * rounded rectangle with its own colour and its own shadow inside it read as a
     * panel stacked on a panel. Hosted, the background and shadow go and the widget
     * measures itself with no elevation margin around it.
     */
    property bool hosted: false
    // One clock drives both the workspace cells and their window previews.
    // The previous implementation created a timer, animation and two signal
    // connections for every delegate, which made opening the overview compete
    // with the GNOME-like background and with search input.
    readonly property int cascadeDelayBase: root.hosted ? 20 : 80
    readonly property int cascadeDelayStep: root.hosted ? 25 : 55
    readonly property int cascadeItemDuration: Math.round((root.hosted ? 260 : 380) * Appearance.animMultiplier)
    readonly property int cascadeDuration: cascadeDelayBase
        + Math.max(0, workspacesShown - 1) * cascadeDelayStep
        + cascadeItemDuration
    property real cascadeClock: 1.0

    function cascadeProgressFor(index) {
        if (!root.enableCascade)
            return 1.0;
        const elapsed = root.cascadeClock * root.cascadeDuration;
        return Math.max(0.0, Math.min(1.0,
            (elapsed - root.cascadeDelayBase - index * root.cascadeDelayStep)
            / Math.max(1, root.cascadeItemDuration)));
    }

    function syncCascade() {
        if (!cascadeAnimation)
            return;
        cascadeAnimation.stop();
        if (!root.enableCascade || !root.visible || !GlobalStates.overviewOpen) {
            root.cascadeClock = 1.0;
            return;
        }
        root.cascadeClock = 0.0;
        cascadeAnimation.start();
    }

    NumberAnimation {
        id: cascadeAnimation
        target: root
        property: "cascadeClock"
        from: 0.0
        to: 1.0
        duration: root.cascadeDuration
        easing.type: Easing.OutCubic
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            root.syncCascade();
        }
    }

    onVisibleChanged: {
        if (!root.visible) {
            root.syncCascade();
        } else if (GlobalStates.overviewOpen && root.enableCascade && root.cascadeClock >= 1.0) {
            // The overview reveal can map this item one frame after the
            // global open signal. Start the shared clock when pixels become
            // visible instead of losing the entrance animation.
            root.syncCascade();
        }
    }
    onEnableCascadeChanged: root.syncCascade()
    Component.onCompleted: Qt.callLater(root.syncCascade)

    readonly property real autoScale: {
        let cols = Math.max(1, root.gridColumns || 5);
        let rows = Math.max(1, root.gridRows || 2);
        let widthScale = 0.88 / cols;
        let heightScale = 0.74 / rows;
        let baseScale = Math.min(widthScale, heightScale);
        return baseScale * root.autoScaleFactor;
    }
    readonly property real activeScale: root.fixedScale > 0 ? root.fixedScale
        : (enableManualScale ? Config.options.overview.scale : autoScale)
    property real scale: activeScale
    readonly property real monitorScale: (monitor?.scale > 0) ? monitor.scale : 1
    readonly property real workspaceLayoutScale: root.scale / root.monitorScale
    property int minWorkspaceWidth: (monitorData?.transform % 2 === 1) 
        ? ((monitor.height - (monitorData ? (monitorData.reserved?.[1] ?? 0) : 0) - (monitorData ? (monitorData.reserved?.[3] ?? 0) : 0)) * root.workspaceLayoutScale) 
        : ((monitor.width - (monitorData ? (monitorData.reserved?.[0] ?? 0) : 0) - (monitorData ? (monitorData.reserved?.[2] ?? 0) : 0)) * root.workspaceLayoutScale)
    required property var panelWindow
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
    readonly property var toplevels: ToplevelManager.toplevels
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    readonly property int workspacesShown: root.gridRows * root.gridColumns
    //TODO: I may have to use effectibeActiveWorkspace ID like this:
    // readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    // readonly property int workspaceGroup: Math.floor((effectiveActiveWorkspaceId - 1) / workspacesShown)

    readonly property int hyprlandMonitorIndex: {
        if (!monitor || !monitor.name) return 0;
        let idx = HyprlandData.monitors.findIndex(mon => mon.name === monitor.name);
        return idx !== -1 ? idx : 0;
    }

    readonly property bool useWorkspaceMap: HyprlandData.workspaceMapActive && Config.options.overview.useWorkspaceMap
    readonly property list<int> workspaceMap: Config.options.bar.workspaces.workspaceMap
    property int monitorIndex // to be set by parent
    property int workspaceOffset: useWorkspaceMap ? (workspaceMap.length > hyprlandMonitorIndex ? workspaceMap[hyprlandMonitorIndex] : hyprlandMonitorIndex * (Config.options.bar.workspaces.shown || 10)) : 0

    readonly property int workspaceGroup: {
        let activeId = monitor.activeWorkspace?.id;
        if (!activeId) return 0;
        if (activeId <= workspaceOffset) return 0;
        if (useWorkspaceMap && workspaceMap.length > hyprlandMonitorIndex + 1) {
            let nextMonitorStart = workspaceMap[hyprlandMonitorIndex + 1];
            if (activeId > nextMonitorStart) return 0;
        }
        let group = Math.floor((activeId - workspaceOffset - 1) / workspacesShown);
        return Math.max(0, group);
    }
    readonly property bool isWorkspaceActiveInRange: {
        let activeId = monitor.activeWorkspace?.id;
        if (!activeId) return false;
        let startWs = workspaceOffset + workspaceGroup * workspacesShown + 1;
        let endWs = workspaceOffset + (workspaceGroup + 1) * workspacesShown;
        return activeId >= startWs && activeId <= endWs;
    }
    property bool monitorIsFocused: (Hyprland.focusedMonitor?.name == monitor.name)
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var windowAddresses: HyprlandData.addresses
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)

    property real workspaceImplicitWidth: minWorkspaceWidth
    property real workspaceImplicitHeight: (monitorData?.transform % 2 === 1) 
        ? ((monitor.width - (monitorData ? (monitorData.reserved?.[0] ?? 0) : 0) - (monitorData ? (monitorData.reserved?.[2] ?? 0) : 0)) * root.workspaceLayoutScale) 
        : ((monitor.height - (monitorData ? (monitorData.reserved?.[1] ?? 0) : 0) - (monitorData ? (monitorData.reserved?.[3] ?? 0) : 0)) * root.workspaceLayoutScale)
    property real largeWorkspaceRadius: OverviewStyle.radiusCellOuter
    property real smallWorkspaceRadius: OverviewStyle.radiusCellJoin

    // We are using a width map to get all windows width and setting workspaceImplicitWidth to the maximum item of this list/map
    property list<int> widthMap: []

    onMinWorkspaceWidthChanged: {
        if (!root.hyprscrollingEnabled)
            root.workspaceImplicitWidth = minWorkspaceWidth;
    }

    onWorkspaceGroupChanged: {
        root.widthMap = [];
        root.workspaceImplicitWidth = minWorkspaceWidth;
    }

    onWidthMapChanged: {
        if (root.hyprscrollingEnabled) {
            root.workspaceImplicitWidth = getMaxWidth();
        } else {
            root.workspaceImplicitWidth = minWorkspaceWidth;
        }
    }

    function getMaxWidth() {
        if (widthMap.length === 0)
            return minWorkspaceWidth;
        const max = Math.max(...widthMap);
        return Math.max(max, minWorkspaceWidth);
    }

    property real workspaceNumberMargin: 80
    readonly property real workspaceNumberPixelSize: Math.round(Math.min(root.workspaceImplicitWidth, root.workspaceImplicitHeight) * (OverviewStyle.recents ? OverviewStyle.numberRatio : OverviewStyle.classicNumberRatio))
    property int workspaceZ: 0
    property int windowZ: 1
    property int windowDraggingZ: 99999
    /** The window whose menu is open, if any: a press anywhere else only closes it. */
    property OverviewWindow menuOwner: null
    property real workspaceSpacing: OverviewStyle.cellSpacing

    // ── The current workspace: one cell that rounds out of the group ─────
    readonly property int activeWorkspaceCellId: {
        const actId = monitor.activeWorkspace?.id;
        return (!actId || !root.isWorkspaceActiveInRange) ? root.workspaceOffset + 1 : actId;
    }
    readonly property bool activeWorkspaceOccupied: root.windows.some(w => w.workspace?.id === root.activeWorkspaceCellId)
    readonly property int activeRow: getWsRow(root.activeWorkspaceCellId)
    readonly property int activeColumn: getWsColumn(root.activeWorkspaceCellId)

    /** Outer corners of the grid are large, joins small, and the current cell large all round. */
    function cellRadius(rowIndex, colIndex, top, left) {
        if (OverviewStyle.recents && root.isWorkspaceActiveInRange && rowIndex === root.activeRow && colIndex === root.activeColumn)
            return OverviewStyle.radiusCellActive;
        const atRow = top ? rowIndex === 0 : rowIndex === root.gridRows - 1;
        const atCol = left ? colIndex === 0 : colIndex === root.gridColumns - 1;
        return atRow && atCol ? root.largeWorkspaceRadius : root.smallWorkspaceRadius;
    }

    /** A window is being dragged (past the press threshold). */
    property bool windowDragging: false

    OverviewWarpGuard {
        suspended: root.windowDragging
    }

    property int dragDropType: -1 // 0: workspace, 1: window

    property string draggingFromWindowAddress
    property string draggingTargetWindowAdress
    property string draggingDirection  // options: 'l' or 'r' // only for window dragging

    property bool draggingWindowsFloating

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1

    readonly property real surfaceMargin: root.hosted ? 0 : Appearance.sizes.elevationMargin
    implicitWidth: overviewBackground.implicitWidth + root.surfaceMargin * 2
    implicitHeight: overviewBackground.implicitHeight + root.surfaceMargin * 2

    Behavior on workspaceImplicitWidth {
        enabled: !root.animationsDisabled
        animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
    }

    property Component windowComponent: OverviewWindow {}
    property list<OverviewWindow> windowWidgets: []

    property var activeWindow: windows.find(w => w.focusHistoryID === 0 && w.workspace?.id === monitor.activeWorkspace?.id && w.monitor === monitor.id)

    property var activeWindowData

    function getWsRow(ws) {
        var wsAdjusted = ws - root.workspaceOffset;
        var normalRow = Math.floor((wsAdjusted - 1) / root.gridColumns) % root.gridRows;
        return (Config.options.overview.orderBottomUp ? root.gridRows - normalRow - 1 : normalRow);
    }

    function getWsColumn(ws) {
        var wsAdjusted = ws - root.workspaceOffset;
        var normalCol = (wsAdjusted - 1) % root.gridColumns;
        return (Config.options.overview.orderRightLeft ? root.gridColumns - normalCol - 1 : normalCol);
    }

    function getWsInCell(ri, ci) {
        var wsInCell = (Config.options.overview.orderBottomUp ? root.gridRows - ri - 1 : ri) * root.gridColumns + (Config.options.overview.orderRightLeft ? root.gridColumns - ci - 1 : ci) + 1;
        return wsInCell + root.workspaceOffset;
    }

    StyledRectangularShadow {
        target: overviewBackground
        visible: !root.hosted && !Config.options.appearance.transparency.popups && !Config.options.appearance.transparency.enable
    }
    Rectangle { // Background
        id: overviewBackground
        property real padding: OverviewStyle.panelPadding
        anchors.fill: parent
        anchors.margins: root.surfaceMargin

        implicitWidth: workspaceColumnLayout.implicitWidth + padding * 2
        implicitHeight: workspaceColumnLayout.implicitHeight + padding * 2
        radius: root.largeWorkspaceRadius + padding
        color: root.hosted ? "transparent" : OverviewStyle.colPanel

        /**
         * Static workspace surfaces, painted from the first frame.
         *
         * The cascade used to fade each cell's own background in. Until a cell
         * arrived, only the translucent panel covered that spot, and on its own
         * the panel stays under the overview layer's `ignore_alpha` threshold —
         * so the compositor left those spots unblurred and the grid opened as a
         * frosted sheet with clear holes in it. The surfaces never animate now;
         * the cascade moves only what sits on them (numbers and windows).
         */
        Column {
            id: workspaceBackdropLayout
            anchors.centerIn: parent
            spacing: workspaceSpacing

            Repeater {
                model: root.gridRows
                delegate: Row {
                    id: backdropRow
                    required property int index
                    spacing: workspaceSpacing

                    Repeater {
                        model: root.gridColumns
                        Rectangle {
                            id: backdropCell
                            required property int index
                            implicitWidth: root.workspaceImplicitWidth
                            implicitHeight: root.workspaceImplicitHeight
                            color: OverviewStyle.colCell
                            topLeftRadius: root.cellRadius(backdropRow.index, backdropCell.index, true, true)
                            topRightRadius: root.cellRadius(backdropRow.index, backdropCell.index, true, false)
                            bottomLeftRadius: root.cellRadius(backdropRow.index, backdropCell.index, false, true)
                            bottomRightRadius: root.cellRadius(backdropRow.index, backdropCell.index, false, false)
                            Behavior on topLeftRadius {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                            }
                            Behavior on topRightRadius {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                            }
                            Behavior on bottomLeftRadius {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                            }
                            Behavior on bottomRightRadius {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                            }
                        }
                    }
                }
            }
        }

        // The current workspace as a filled cell that slides between workspaces.
        Item {
            anchors.centerIn: parent
            width: workspaceColumnLayout.implicitWidth
            height: workspaceColumnLayout.implicitHeight

            Rectangle {
                id: focusedWorkspaceIndicator
                visible: OverviewStyle.recents && root.isWorkspaceActiveInRange
                x: root.hyprscrollingEnabled ? root.activeWindowData?.x ?? 0 : (root.workspaceImplicitWidth + workspaceSpacing) * root.activeColumn
                y: root.hyprscrollingEnabled ? root.activeWindowData?.y ?? 0 : (root.workspaceImplicitHeight + workspaceSpacing) * root.activeRow
                width: root.hyprscrollingEnabled ? root.activeWindowData?.width ?? 0 : root.workspaceImplicitWidth
                height: root.hyprscrollingEnabled ? root.activeWindowData?.height ?? 0 : root.workspaceImplicitHeight
                radius: OverviewStyle.radiusCellActive
                color: OverviewStyle.colCellActive
                // Under windows it would only show as a ring in the gaps around them.
                opacity: root.activeWorkspaceOccupied ? 0 : 1
                Behavior on opacity {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on x {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }
                Behavior on y {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }
                Behavior on width {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }
                Behavior on height {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }
            }
        }

        Column { // Workspaces
            id: workspaceColumnLayout

            z: root.workspaceZ
            anchors.centerIn: parent
            spacing: workspaceSpacing

            Repeater {
                model: root.gridRows
                delegate: Row {
                    id: row
                    required property int index
                    spacing: workspaceSpacing

                    Repeater { // Workspace repeater
                        model: root.gridColumns
                        Rectangle { // Workspace
                            id: workspace
                            required property int index
                            property int colIndex: index
                            property int workspaceValue: root.workspaceGroup * root.workspacesShown + getWsInCell(row.index, colIndex)
                            property bool hoveredWhileDragging: false
                            readonly property bool isActive: root.isWorkspaceActiveInRange && row.index === root.activeRow && colIndex === root.activeColumn
                            readonly property bool pointed: OverviewStyle.recents && workspaceArea.containsMouse && !root.windowDragging

                            // The shared clock keeps the same stagger without
                            // allocating per-cell timers and animations.
                            property int cellIndex: row.index * root.gridColumns + colIndex
                            readonly property real animProgress: root.cascadeProgressFor(cellIndex)

                            opacity: root.enableCascade ? workspace.animProgress : 1.0
                            transform: [
                                Translate {
                                    x: root.enableCascade ? (1.0 - workspace.animProgress) * -15 : 0
                                    y: root.enableCascade ? (1.0 - workspace.animProgress) * -20 : 0
                                },
                                Scale {
                                    origin.x: workspace.implicitWidth / 2
                                    origin.y: workspace.implicitHeight / 2
                                    xScale: root.enableCascade ? (0.85 + 0.15 * workspace.animProgress) : 1.0
                                    yScale: root.enableCascade ? (0.85 + 0.15 * workspace.animProgress) : 1.0
                                }
                            ]

                            implicitWidth: root.workspaceImplicitWidth
                            implicitHeight: root.workspaceImplicitHeight
                            // The surface itself is the static backdrop underneath;
                            // this cell only adds the pointer tint on top of it.
                            color: !OverviewStyle.recents ? (hoveredWhileDragging ? OverviewStyle.classicColDropTint : "transparent")
                                : workspace.pointed && !workspace.isActive ? OverviewStyle.colCellHover : "transparent"
                            border.width: OverviewStyle.recents ? 0 : OverviewStyle.classicActiveOutlineWidth
                            border.color: !OverviewStyle.recents && hoveredWhileDragging ? OverviewStyle.classicColDropOutline : "transparent"
                            topLeftRadius: root.cellRadius(row.index, colIndex, true, true)
                            topRightRadius: root.cellRadius(row.index, colIndex, true, false)
                            bottomLeftRadius: root.cellRadius(row.index, colIndex, false, true)
                            bottomRightRadius: root.cellRadius(row.index, colIndex, false, false)
                            Behavior on color {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionFast.colorAnimation.createObject(this)
                            }

                            property real boldness: workspace.isActive || workspace.pointed ? 1 : 0
                            Behavior on boldness {
                                enabled: !root.animationsDisabled
                                animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                            }

                            StyledText {
                                anchors.centerIn: parent
                                text: workspace.workspaceValue
                                font.family: OverviewStyle.recents ? OverviewStyle.numberFamily : OverviewStyle.classicNumberFamily
                                font.pixelSize: root.workspaceNumberPixelSize
                                font.weight: OverviewStyle.recents ? Font.Normal : Font.DemiBold
                                font.variableAxes: OverviewStyle.recents ? OverviewStyle.numberAxes(workspace.boldness) : ({})
                                color: !OverviewStyle.recents ? OverviewStyle.classicColOnCell
                                    : workspace.isActive ? OverviewStyle.colOnCellActive
                                    : workspace.pointed ? OverviewStyle.colOnCellHover : OverviewStyle.colOnCell
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                Behavior on color {
                                    enabled: !root.animationsDisabled
                                    animation: OverviewStyle.motionFast.colorAnimation.createObject(this)
                                }
                            }

                            MouseArea {
                                id: workspaceArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton
                                onPressed: {
                                    if (root.draggingTargetWorkspace === -1) {
                                        GlobalStates.overviewOpen = false;
                                        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.workspaceValue} })`);
                                    }
                                }
                            }

                            DropArea { // Workspace drop
                                anchors.fill: parent
                                onEntered: drag => {
                                    root.dragDropType = 0;
                                    root.draggingTargetWorkspace = workspace.workspaceValue;
                                    if (root.draggingFromWorkspace == root.draggingTargetWorkspace)
                                        return;
                                    hoveredWhileDragging = true;
                                }
                                onExited: {
                                    root.dragDropType = -1;
                                    hoveredWhileDragging = false;
                                    if (root.draggingTargetWorkspace == workspace.workspaceValue)
                                        root.draggingTargetWorkspace = -1;
                                }
                            }
                        }
                    }
                }
            }
        }

        Item { // Windows & focused workspace indicator
            id: windowSpace
            anchors.centerIn: parent
            implicitWidth: workspaceColumnLayout.implicitWidth
            implicitHeight: workspaceColumnLayout.implicitHeight

            Repeater { // Window repeater
                id: windowRepeater
                model: ScriptModel {
                    values: {
                        return ToplevelManager.toplevels.values.filter(toplevel => {
                            const address = `0x${toplevel.HyprlandToplevel?.address}`;
                            const win = windowByAddress[address];
                            if (!win)
                                return false;

                            const inWorkspaceGroup = (root.workspaceGroup * root.workspacesShown + root.workspaceOffset < win.workspace?.id && win.workspace?.id <= (root.workspaceGroup + 1) * root.workspacesShown + root.workspaceOffset);

                            return inWorkspaceGroup;
                        });
                    }
                }
                delegate: OverviewWindow {
                    id: window
                    required property int index
                    required property var modelData
                    property int monitorId: windowData?.monitor
                    property var windowMonitorData: HyprlandData.monitors.find(m => m.id == monitorId)
                    property var address: `0x${modelData.HyprlandToplevel.address}`
                    toplevel: modelData
                    monitorData: windowMonitorData
                    scale: root.scale
                    widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor.id)
                    windowData: windowByAddress[address]
                    hyprscrollingEnabled: root.hyprscrollingEnabled
                    onMenuOpenChanged: {
                        if (window.menuOpen) {
                            if (root.menuOwner && root.menuOwner !== window)
                                root.menuOwner.menuOpen = false;
                            root.menuOwner = window;
                        } else if (root.menuOwner === window) {
                            root.menuOwner = null;
                        }
                    }
                    Component.onDestruction: if (root.menuOwner === window) root.menuOwner = null

                    // Cascading entrance calculation matching the workspace
                    // cell, driven by the monitor-level clock.
                    property int cellIndex: workspaceRowIndex * root.gridColumns + workspaceColIndex
                    readonly property real animProgress: root.cascadeProgressFor(cellIndex)

                    opacity: root.enableCascade ? window.animProgress : 1.0
                    transform: [
                        Translate {
                            x: root.enableCascade ? (1.0 - window.animProgress) * -15 : 0
                            y: root.enableCascade ? (1.0 - window.animProgress) * -20 : 0
                        },
                        Scale {
                            origin.x: window.width / 2
                            origin.y: window.height / 2
                            xScale: root.enableCascade ? (0.85 + 0.15 * window.animProgress) : 1.0
                            yScale: root.enableCascade ? (0.85 + 0.15 * window.animProgress) : 1.0
                        }
                    ]

                    property int wsId: windowData?.workspace?.id

                    property var wsWindowsSorted: {
                        const arr = [];
                        const all = windowRepeater.model.values;

                        for (let i = 0; i < all.length; i++) {
                            const t = all[i];
                            const addr = `0x${t.HyprlandToplevel.address}`;
                            const w = windowByAddress[addr];

                            if (!w)
                                continue;
                            if (w.floating)
                                continue;
                            if (w.workspace?.id !== wsId)
                                continue;
                            arr.push(w);
                        }

                        arr.sort((a, b) => a.at[0] - b.at[0]);
                        return arr;
                    }

                    property int wsIndex: {
                        for (let i = 0; i < wsWindowsSorted.length; i++) {
                            if (wsWindowsSorted[i].address === windowData.address)
                                return i;
                        }
                        return 0;
                    }

                    property real workspaceTotalWindowWidth: {
                        let sum = 0;
                        for (let i = 0; i < wsWindowsSorted.length; i++) {
                            const w = wsWindowsSorted[i];
                            sum += w.size?.[0] ?? 0;
                        }
                        return sum * root.scale;
                    }

                    onWorkspaceTotalWindowWidthChanged: { // we have to update widthMap here to prevent 'Binding Loop' error
                        if (workspaceTotalWindowWidth > 0 && root.hyprscrollingEnabled) {
                            root.widthMap.push(workspaceTotalWindowWidth);
                        }
                    }

                    property real windowWidthRatio: {
                        if (!windowData?.size?.[0] || workspaceTotalWindowWidth === 0)
                            return 1 / wsCount;

                        return (windowData.size[0] * root.scale) / workspaceTotalWindowWidth;
                    }

                    function calculateXPos() {
                        let x = xOffset;
                        for (let i = 0; i < wsIndex; i++) {
                            const w = wsWindowsSorted[i];
                            const wRatio = (w.size?.[0] ?? 0) * root.scale / workspaceTotalWindowWidth;
                            x += root.workspaceImplicitWidth * wRatio;
                        }
                        return x;
                    }

                    property int wsCount: wsWindowsSorted.length || 1

                    scrollWidth: windowData.floating ? window.targetWindowWidth : root.workspaceImplicitWidth * windowWidthRatio
                    scrollHeight: windowData.floating ? window.targetWindowHeight : root.workspaceImplicitHeight

                    scrollX: windowData.floating ? xOffset + xWithinWorkspaceWidget : calculateXPos()
                    scrollY: windowData.floating ? yOffset + yWithinWorkspaceWidget : yOffset

                    property bool isActiveWindow: { // we have to set root.activeWindowData here instead of component.oncompleted
                        if (window.address == root.activeWindow?.address) {
                            root.activeWindowData = {
                                x: scrollX,
                                y: scrollY,
                                width: scrollWidth,
                                height: scrollHeight
                            };
                            return true;
                        }
                        return false;
                    }

                    property bool atInitPosition: (initX == x && initY == y)

                    // Offset on the canvas
                    property int workspaceColIndex: getWsColumn(windowData?.workspace.id)
                    property int workspaceRowIndex: getWsRow(windowData?.workspace.id)
                    xOffset: (root.workspaceImplicitWidth + workspaceSpacing) * workspaceColIndex
                    yOffset: (root.workspaceImplicitHeight + workspaceSpacing) * workspaceRowIndex
                    property real xWithinWorkspaceWidget: Math.max((windowData?.at[0] - (windowMonitorData?.x ?? 0) - (windowMonitorData?.reserved?.[0] ?? 0)) * window.widthRatio * root.scale, 0)
                    property real yWithinWorkspaceWidget: Math.max((windowData?.at[1] - (windowMonitorData?.y ?? 0) - (windowMonitorData?.reserved?.[1] ?? 0)) * window.heightRatio * root.scale, 0)

                    // Radius: the cell's corner, less the window's distance from it
                    property real minRadius: OverviewStyle.radiusWindowMin
                    property real distanceFromLeftEdge: xWithinWorkspaceWidget
                    property real distanceFromRightEdge: root.workspaceImplicitWidth - (xWithinWorkspaceWidget + targetWindowWidth)
                    property real distanceFromTopEdge: yWithinWorkspaceWidget
                    property real distanceFromBottomEdge: root.workspaceImplicitHeight - (yWithinWorkspaceWidget + targetWindowHeight)
                    property real distanceFromTopLeftCorner: Math.max(distanceFromLeftEdge, distanceFromTopEdge)
                    property real distanceFromTopRightCorner: Math.max(distanceFromRightEdge, distanceFromTopEdge)
                    property real distanceFromBottomLeftCorner: Math.max(distanceFromLeftEdge, distanceFromBottomEdge)
                    property real distanceFromBottomRightCorner: Math.max(distanceFromRightEdge, distanceFromBottomEdge)
                    topLeftRadius: Math.max(root.cellRadius(workspaceRowIndex, workspaceColIndex, true, true) - distanceFromTopLeftCorner, minRadius)
                    topRightRadius: Math.max(root.cellRadius(workspaceRowIndex, workspaceColIndex, true, false) - distanceFromTopRightCorner, minRadius)
                    bottomLeftRadius: Math.max(root.cellRadius(workspaceRowIndex, workspaceColIndex, false, true) - distanceFromBottomLeftCorner, minRadius)
                    bottomRightRadius: Math.max(root.cellRadius(workspaceRowIndex, workspaceColIndex, false, false) - distanceFromBottomRightCorner, minRadius)

                    focusedWindow: window.isActiveWindow
                    onActiveWorkspace: window.wsId === root.monitor?.activeWorkspace?.id
                    interactionsSuppressed: root.windowDragging
                    gridWidth: windowSpace.implicitWidth
                    gridHeight: windowSpace.implicitHeight
                    swapTarget: OverviewStyle.recents && window.hovering && root.windowDragging && root.dragDropType === 1 && !window.Drag.active && !root.hyprscrollingEnabled

                    property int hoveringDir: 0 // 0: none, 1: right, 2: left
                    property bool hovering: false

                    Loader { // Hover indicator (only works with hyprscrolling)
                        active: root.hyprscrollingEnabled && !root.draggingWindowsFloating
                        anchors.verticalCenter: parent.verticalCenter
                        sourceComponent: Rectangle {
                            anchors.verticalCenter: parent.verticalCenter

                            x: hoveringDir == 1 ? window.width / 2 : 0
                            implicitWidth: window.hovering ? window.width / 2 : 0
                            implicitHeight: window.height

                            color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.8)
                            opacity: window.hovering ? 1 : 0
                            topRightRadius: window.topLeftRadius
                            bottomRightRadius: window.topLeftRadius
                            topLeftRadius: window.topLeftRadius
                            bottomLeftRadius: window.topLeftRadius

                            Behavior on x {
                                enabled: !root.animationsDisabled
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                            Behavior on opacity {
                                enabled: !root.animationsDisabled
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                        }
                    }

                    DropArea { // Window drop
                        anchors.fill: parent
                        onEntered: drag => {
                            parent.hovering = true;
                            root.dragDropType = 1; // window
                            root.draggingTargetWindowAdress = windowData?.address;
                            root.draggingTargetWorkspace = window?.wsId;
                            const localX = drag.x;
                            const half = width / 2;

                            if (localX < half) {
                                root.draggingDirection = "l";
                                hoveringDir = 2;
                            } else {
                                root.draggingDirection = "r";
                                hoveringDir = 1;
                            }
                        }
                        onExited: {
                            parent.hovering = false;
                            root.dragDropType = -1;
                            if (root.draggingTargetWindowAdress == windowData?.address)
                                root.draggingTargetWindowAdress = "";
                        }
                    }

                    Timer {
                        id: updateWindowPosition
                        interval: Config.options.hacks.arbitraryRaceConditionDelay
                        repeat: false
                        running: false
                        onTriggered: {
                            if (windowData?.floating)
                                return;
                            window.x = calculateXPos();
                            window.y = yOffset;
                        }
                    }

                    z: Drag.active ? root.windowDraggingZ : window.menuOpen ? root.windowDraggingZ - 2 : (root.windowZ + windowData?.floating + windowData?.fullscreen * 2)
                    Drag.hotSpot.x: width / 2
                    Drag.hotSpot.y: height / 2
                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: hovered = true // For hover color change
                        onExited: hovered = false // For hover color change
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        drag.target: parent
                        drag.onActiveChanged: root.windowDragging = dragArea.drag.active
                        onPressed: mouse => {
                            // Pressing the card of an open menu only closes the menu: the
                            // press falls through to the catcher below, which does that.
                            if (window.menuOpen) {
                                mouse.accepted = false;
                                return;
                            }
                            root.draggingFromWorkspace = windowData?.workspace.id;
                            root.draggingFromWindowAddress = windowData?.address;
                            root.draggingWindowsFloating = windowData?.floating;
                            window.pressed = true;
                            window.Drag.active = true;
                            window.Drag.source = window;
                            window.Drag.hotSpot.x = mouse.x;
                            window.Drag.hotSpot.y = mouse.y;
                        // console.log(`[OverviewWindow] Dragging window ${windowData?.address} from position (${window.x}, ${window.y})`)
                        }
                        onReleased: { // Dropping Event

                            if (root.dragDropType === 0) { // Workspace drop
                                const targetWorkspace = root.draggingTargetWorkspace;
                                window.pressed = false;
                                window.Drag.active = false;
                                root.draggingFromWorkspace = -1;
                                if (targetWorkspace !== -1 && targetWorkspace !== windowData?.workspace.id) {
                                    Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${window.windowData?.address}" })`);
                                    updateWindowPosition.restart();
                                } else {
                                    if (!window.windowData.floating) {
                                        updateWindowPosition.restart();
                                        return;
                                    }
                                    const percentageX = Math.round((window.x - xOffset) / root.workspaceImplicitWidth * 100);
                                    const percentageY = Math.round((window.y - yOffset) / root.workspaceImplicitHeight * 100);
                                    Hyprland.dispatch(`hl.dsp.window.move({ x = "${percentageX * root.screen.width}", y = "${percentageY * root.screen.height}", window = "address:${window.windowData?.address}" })`);
                                }
                            } else if (root.dragDropType === 1) { // Window drop
                                const targetWindowAdress = root.draggingTargetWindowAdress;
                                const targetWorkspace = root.draggingTargetWorkspace;
                                window.pressed = false;
                                window.Drag.active = false;
                                if (targetWindowAdress !== "" && targetWindowAdress !== windowData?.address) {
                                    if (root.draggingTargetWorkspace === root.draggingFromWorkspace) { // direct same workspace swap
                                        Hyprland.dispatch(`hl.dsp.window.swap({ target = "address:${targetWindowAdress}", window = "address:${window.windowData?.address}" })`);
                                    } else { // different workspace
                                        Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${root.draggingFromWindowAddress}" })`);
                                        Qt.callLater(() => {
                                            Hyprland.dispatch(`hl.dsp.window.swap({ target = "address:${targetWindowAdress}", window = "address:${window.windowData?.address}" })`);
                                        });
                                    }
                                }
                                Qt.callLater(() => {
                                    root.draggingFromWindowAddress = "";
                                    root.draggingTargetWindowAdress = "";
                                    updateWindowPosition.restart();
                                    HyprlandData.updateWindowList();
                                });
                            }
                        }
                        onClicked: event => {
                            if (!windowData)
                                return;

                            if (event.button === Qt.LeftButton) {
                                Hyprland.dispatch(`hl.dsp.focus({window = "address:${windowData.address}"})`);
                                GlobalStates.overviewOpen = false;
                                event.accepted = true;
                            } else if (event.button === Qt.MiddleButton) {
                                Hyprland.dispatch(`hl.dsp.window.close({window = "address:${windowData.address}"})`);
                                event.accepted = true;
                            }
                        }

                        StyledToolTip {
                            extraVisibleCondition: false
                            alternativeVisibleCondition: dragArea.containsMouse && !window.Drag.active && !root.windowDragging
                            text: `${windowData?.title}${windowData?.xwayland ? "[XWayland] " : ""}`
                        }
                    }
                }
            }

            // Classic design: the current workspace outlined over its windows.
            Rectangle {
                visible: !OverviewStyle.recents && root.isWorkspaceActiveInRange
                z: 999
                x: root.hyprscrollingEnabled ? root.activeWindowData?.x ?? 0 : (root.workspaceImplicitWidth + workspaceSpacing) * root.activeColumn
                y: root.hyprscrollingEnabled ? root.activeWindowData?.y ?? 0 : (root.workspaceImplicitHeight + workspaceSpacing) * root.activeRow
                width: root.hyprscrollingEnabled ? root.activeWindowData?.width ?? 0 : root.workspaceImplicitWidth
                height: root.hyprscrollingEnabled ? root.activeWindowData?.height ?? 0 : root.workspaceImplicitHeight
                topLeftRadius: root.cellRadius(root.activeRow, root.activeColumn, true, true)
                topRightRadius: root.cellRadius(root.activeRow, root.activeColumn, true, false)
                bottomLeftRadius: root.cellRadius(root.activeRow, root.activeColumn, false, true)
                bottomRightRadius: root.cellRadius(root.activeRow, root.activeColumn, false, false)
                color: "transparent"
                border.width: OverviewStyle.classicActiveOutlineWidth
                border.color: OverviewStyle.classicColActiveOutline
                Behavior on x {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on y {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on width {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on height {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on topLeftRadius {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionEnter.numberAnimation.createObject(this)
                }
                Behavior on topRightRadius {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomLeftRadius {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionEnter.numberAnimation.createObject(this)
                }
                Behavior on bottomRightRadius {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionEnter.numberAnimation.createObject(this)
                }
            }

            // While a window menu is open: under that window, over everything else on
            // the surface (the margins reach past the grid and panel), so a press
            // elsewhere closes the menu instead of reaching what is under it.
            MouseArea {
                z: root.windowDraggingZ - 3
                anchors.fill: parent
                anchors.margins: -10000
                visible: root.menuOwner !== null
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onPressed: if (root.menuOwner) root.menuOwner.menuOpen = false
            }

            // Where a dragged window would go: the target cell fills over its windows.
            Rectangle {
                id: workspaceDropTarget
                readonly property bool shown: OverviewStyle.recents && root.windowDragging && root.dragDropType === 0
                    && root.draggingTargetWorkspace !== -1 && root.draggingTargetWorkspace !== root.draggingFromWorkspace
                readonly property int targetId: root.draggingTargetWorkspace !== -1 ? root.draggingTargetWorkspace : root.activeWorkspaceCellId
                readonly property int rowIndex: getWsRow(targetId)
                readonly property int colIndex: getWsColumn(targetId)
                z: root.windowDraggingZ - 1
                x: (root.workspaceImplicitWidth + workspaceSpacing) * colIndex
                y: (root.workspaceImplicitHeight + workspaceSpacing) * rowIndex
                width: root.workspaceImplicitWidth
                height: root.workspaceImplicitHeight
                radius: OverviewStyle.radiusCellActive
                color: OverviewStyle.colDropTarget
                opacity: shown ? 1 : 0
                visible: opacity > 0
                Behavior on opacity {
                    enabled: !root.animationsDisabled
                    animation: OverviewStyle.motionFast.numberAnimation.createObject(this)
                }
                Behavior on x {
                    enabled: !root.animationsDisabled && workspaceDropTarget.visible
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }
                Behavior on y {
                    enabled: !root.animationsDisabled && workspaceDropTarget.visible
                    animation: OverviewStyle.motionMove.numberAnimation.createObject(this)
                }

                StyledText {
                    anchors.centerIn: parent
                    text: workspaceDropTarget.targetId
                    font.family: OverviewStyle.numberFamily
                    font.pixelSize: root.workspaceNumberPixelSize
                    font.variableAxes: OverviewStyle.numberAxes(1)
                    color: OverviewStyle.colOnDropTarget
                }
            }
        }
    }
}
