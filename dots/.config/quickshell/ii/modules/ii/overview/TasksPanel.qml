pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.dashboardWidgets.todo

Item {
    id: root

    signal requestSetSearchQuery(string query)
    signal requestFocusSearchInput()

    property string searchQuery: ""
    property int selectedIndex: 0
    property int selectedTab: 0
    property string noticeText: ""
    property bool editorOpen: false
    property var editingTask: null

    readonly property bool supportsSectionToggle: true
    readonly property bool animationsDisabled: Config.options.overview.animationStyle === "none" || Appearance.reducedMotion
    readonly property bool wideLayout: width >= 620
    readonly property int rightPaneWidth: wideLayout ? Math.round(Math.min(350, Math.max(296, width * 0.39))) : width
    readonly property int fabSize: 52
    readonly property int fabMargins: 14
    readonly property int syncButtonSize: 40
    readonly property var taskSheet: editorLoader.item

    readonly property var tabButtonList: [
        {
            "icon": "checklist",
            "name": Translation.tr("Unfinished")
        },
        {
            "icon": "check_circle",
            "name": Translation.tr("Done")
        }
    ]

    readonly property var unfinishedTasks: {
        const source = Todo.list ?? [];
        const result = [];
        for (let i = 0; i < source.length; i++) {
            const item = source[i];
            if (!item || item.done)
                continue;
            result.push(Object.assign({}, item, {
                "originalIndex": i
            }));
        }
        return result.sort((a, b) => {
            if (a.hasDate && !b.hasDate)
                return -1;
            if (!a.hasDate && b.hasDate)
                return 1;
            if (a.hasDate && b.hasDate && a.date && b.date)
                return new Date(a.date) - new Date(b.date);
            return b.originalIndex - a.originalIndex;
        });
    }

    readonly property var doneTasks: {
        const source = Todo.doneTasks ?? [];
        const result = [];
        for (let i = 0; i < source.length; i++) {
            const item = source[i];
            if (!item)
                continue;
            result.push(Object.assign({}, item, {
                "originalIndex": i
            }));
        }
        return result.sort((a, b) => {
            const timeA = a.completedAt ? Number(a.completedAt) : 0;
            const timeB = b.completedAt ? Number(b.completedAt) : 0;
            if (timeA && timeB && timeA !== timeB)
                return timeB - timeA;
            if (a.hasDate && !b.hasDate)
                return -1;
            if (!a.hasDate && b.hasDate)
                return 1;
            if (a.hasDate && b.hasDate && a.date && b.date)
                return new Date(b.date) - new Date(a.date);
            return a.originalIndex - b.originalIndex;
        });
    }

    readonly property int overdueCount: {
        const todayStart = root.startOfDay(new Date());
        let count = 0;
        for (let i = 0; i < root.unfinishedTasks.length; i++) {
            const task = root.unfinishedTasks[i];
            if (root.isTaskOverdue(task, todayStart))
                count++;
        }
        return count;
    }

    readonly property var rows: root.filteredTasks()
    readonly property var selectedTask: root.selectedIndex >= 0 && root.selectedIndex < root.rows.length
        ? root.rows[root.selectedIndex]
        : null
    readonly property bool selectedTaskEditable: root.selectedTask !== null && Todo.canEditTask(root.selectedTask)

    readonly property string statusText: root.noticeText.length > 0
        ? root.noticeText
        : Todo.syncing
            ? Translation.tr("Syncing %1…").arg(Todo.providerName)
            : !Todo.connected
                ? Translation.tr("%1 is not connected").arg(Todo.providerName)
                : Translation.tr("%1 tasks · %2").arg(String(root.rows.length)).arg(Todo.providerName)

    implicitWidth: Config.options.search.appearance.panelWidth
    implicitHeight: scaffold.implicitHeight

    function startOfDay(date) {
        return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
    }

    function isTaskOverdue(task, todayStart) {
        if (!task || task.done || !task.hasDate || !task.date)
            return false;
        const d = task.date instanceof Date ? task.date : new Date(task.date);
        if (isNaN(d.getTime()))
            return false;
        const ref = todayStart !== undefined ? todayStart : root.startOfDay(new Date());
        return root.startOfDay(d) < ref;
    }

    function normalizedQuery() {
        return root.searchQuery.trim().toLocaleLowerCase();
    }

    function filteredTasks() {
        const query = root.normalizedQuery();
        const source = root.selectedTab === 0 ? root.unfinishedTasks : root.doneTasks;
        if (query.length === 0)
            return source;
        return source.filter(task => {
            const tagsText = Array.isArray(task?.tags) ? task.tags.map(t => "#" + t).join(" ") : "";
            return [task?.content, task?.title, task?.notes, tagsText, task?.dueDate, task?.date]
                .join(" ").toLocaleLowerCase().includes(query);
        });
    }

    function priorityLabel(priority) {
        if (priority >= 5)
            return Translation.tr("High priority");
        if (priority >= 3)
            return Translation.tr("Medium priority");
        if (priority > 0)
            return Translation.tr("Low priority");
        return "";
    }

    function parseQuickTask(input) {
        let title = String(input ?? "").trim();
        let dueDate = null;
        const now = new Date();
        if (/\b(amanh[ãa]|tomorrow)\b/i.test(title)) {
            dueDate = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            title = title.replace(/\b(amanh[ãa]|tomorrow)\b/ig, "").trim();
        } else if (/\b(hoje|today)\b/i.test(title)) {
            dueDate = new Date(now.getFullYear(), now.getMonth(), now.getDate());
            title = title.replace(/\b(hoje|today)\b/ig, "").trim();
        }
        return { title, dueDate };
    }

    function selectTab(index) {
        const target = Math.max(0, Math.min(root.tabButtonList.length - 1, Number(index)));
        if (root.selectedTab === target)
            return;
        root.selectedTab = target;
        root.selectedIndex = 0;
        if (taskListView.count > 0)
            taskListView.positionViewAtBeginning();
    }

    function openEditor(task = null) {
        if (!task && !Config.options.search.modules.tasks.allowCreate)
            return false;
        if (!Todo.connected) {
            root.showNotice(Translation.tr("Connect %1 before creating a task").arg(Todo.providerName));
            return true;
        }
        root.editingTask = task;
        root.editorOpen = true;
        return true;
    }

    function closeEditor() {
        if (!root.editorOpen)
            return false;
        if (root.taskSheet)
            root.taskSheet.clearInput();
        root.editorOpen = false;
        root.editingTask = null;
        Qt.callLater(() => root.requestFocusSearchInput());
        return true;
    }

    function syncTasks(): bool {
        if (Todo.connected) {
            Todo.refresh();
            root.showNotice(Translation.tr("Syncing %1…").arg(Todo.providerName));
        } else {
            GlobalStates.closeSearchSurfaces();
            Qt.callLater(() => GlobalStates.openSettingsPage("tasksAccounts"));
        }
        return true;
    }

    function clampSelection() {
        if (root.rows.length === 0) {
            root.selectedIndex = -1;
            return;
        }
        root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.rows.length - 1));
    }

    function ensureSelectedVisible() {
        if (root.selectedIndex < 0 || root.selectedIndex >= taskListView.count)
            return;
        taskListView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
        const item = taskListView.itemAtIndex(root.selectedIndex);
        const bottomReserve = root.fabSize + root.fabMargins * 2;
        if (item && item.y + item.height > taskListView.contentY + taskListView.height - bottomReserve) {
            taskListView.contentY = Math.max(0, Math.min(taskListView.contentHeight - taskListView.height,
                item.y + item.height - taskListView.height + bottomReserve));
        }
    }

    // ── Keyboard API for SearchKeyRouter & SearchWidget ────────────────────

    function navigateUp(): bool {
        if (root.editorOpen)
            return false;
        if (root.selectedIndex <= 0)
            return false;
        root.selectedIndex--;
        root.ensureSelectedVisible();
        return true;
    }

    function navigateDown(): bool {
        if (root.editorOpen)
            return false;
        if (root.selectedIndex < 0 || root.selectedIndex >= root.rows.length - 1)
            return false;
        root.selectedIndex++;
        root.ensureSelectedVisible();
        return true;
    }

    function navigateLeft(): bool {
        if (root.editorOpen)
            return false;
        root.selectTab(0);
        return true;
    }

    function navigateRight(): bool {
        if (root.editorOpen)
            return false;
        root.selectTab(1);
        return true;
    }

    function toggleSection(): bool {
        if (root.editorOpen)
            return false;
        root.selectTab(root.selectedTab === 0 ? 1 : 0);
        return true;
    }

    function toggleTask(task, delegateIndex = -1): bool {
        if (!task)
            return false;
        const wasDone = task.done === true;
        if (delegateIndex >= 0) {
            const delegate = taskListView.itemAtIndex(delegateIndex);
            if (delegate)
                delegate._optimisticDone = !wasDone;
        }
        if (wasDone)
            Todo.markUnfinished(task);
        else
            Todo.markDone(task);
        root.showNotice(wasDone ? Translation.tr("Task reopened") : Translation.tr("Task completed"));
        return true;
    }

    function activateSelected(): bool {
        if (root.editorOpen) {
            root.taskSheet?.save();
            return true;
        }
        if (!root.selectedTask)
            return false;
        return root.toggleTask(root.selectedTask, root.selectedIndex);
    }

    function createFromQuery(): bool {
        if (root.editorOpen) {
            root.taskSheet?.save();
            return true;
        }
        if (!Config.options.search.modules.tasks.allowCreate)
            return false;
        if (!Todo.connected) {
            root.showNotice(Translation.tr("Connect %1 before creating a task").arg(Todo.providerName));
            return true;
        }
        const parsed = root.parseQuickTask(root.searchQuery);
        if (parsed.title.length === 0)
            return root.openEditor(null);

        Todo.addItem({
            content: parsed.title,
            title: parsed.title,
            done: false,
            date: parsed.dueDate,
            dueDate: parsed.dueDate,
            hasDate: parsed.dueDate !== null
        });
        root.selectTab(0);
        root.requestSetSearchQuery("");
        root.showNotice(Translation.tr("Task created in %1").arg(Todo.providerName));
        return true;
    }

    function createFolder(): bool {
        return root.openEditor(null);
    }

    function editSelected(): bool {
        if (root.editorOpen)
            return true;
        if (!root.selectedTask || !Todo.canEditTask(root.selectedTask))
            return false;
        return root.openEditor(root.selectedTask);
    }

    function deleteTask(task): bool {
        if (!task)
            return false;
        const taskName = String(task.content ?? task.title ?? "");
        Todo.deleteItem(task);
        root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.rows.length - 2));
        root.showNotice(Translation.tr("Deleted %1").arg(taskName));
        return true;
    }

    function deleteSelected(): bool {
        if (root.editorOpen)
            return false;
        return root.deleteTask(root.selectedTask);
    }

    function refreshDirectory(): bool {
        return root.syncTasks();
    }

    function handleEscape(): bool {
        if (!root.editorOpen)
            return false;
        if (root.taskSheet?.datePickerOpen) {
            // Let NewTaskSheet dismiss its date picker first
            return root.taskSheet.handleKey({ key: Qt.Key_Escape, modifiers: Qt.NoModifier, isAutoRepeat: false });
        }
        return root.closeEditor();
    }

    function navigateBack(): bool {
        return root.handleEscape();
    }

    function showNotice(message) {
        root.noticeText = String(message ?? "");
        noticeTimer.restart();
    }

    function focusInput(): bool {
        return false;
    }

    onRowsChanged: root.clampSelection()
    onSearchQueryChanged: root.selectedIndex = 0

    Timer {
        id: noticeTimer
        interval: 3200
        onTriggered: root.noticeText = ""
    }

    SearchPanelScaffold {
        id: scaffold
        anchors.fill: parent
        title: Translation.tr("Tasks")
        icon: "task_alt"
        accent: true
        statusText: root.statusText
        showStatus: true
        primaryHint: root.editorOpen
            ? ({ label: Translation.tr("Save"), actionId: "secondary", keys: ["Ctrl", "↵"] })
            : ({ label: root.selectedTask?.done ? Translation.tr("Reopen") : Translation.tr("Complete"), actionId: "activate", keys: ["↵"] })
        hints: root.editorOpen
            ? [{ label: Translation.tr("Back"), keys: ["Esc"] }]
            : [
                { label: root.selectedTab === 0 ? Translation.tr("Done") : Translation.tr("Unfinished"), actionId: "section", keys: ["Tab"] },
                ...(root.selectedTaskEditable ? [{ label: Translation.tr("Edit"), actionId: "edit", keys: ["Ctrl", "E"] }] : []),
                { label: root.searchQuery.trim().length > 0 ? Translation.tr("New from query") : Translation.tr("Add task"), actionId: "create", keys: ["Ctrl", "N"] },
                { label: Translation.tr("Delete"), actionId: "delete", keys: ["⇧", "Del"] }
            ]

        RowLayout {
            id: horizontalBody
            width: parent.width
            height: parent.height
            spacing: 12

            // ── Left Pane: Dashboard ToDo Slab (colLayer1) + Toolbar + Task List + FAB ─
            Rectangle {
                id: listPane
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.wideLayout || !root.editorOpen
                radius: Appearance.rounding.large
                color: Appearance.colors.colLayer1
                clip: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    // Header row: exact TodoWidget centered ToolbarTabBar + sync circle
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredHeight: Appearance.sizes.toolbarHeight
                        spacing: 6

                        Toolbar {
                            enableShadow: false
                            colBackground: Appearance.colors.colSurfaceContainer

                            ToolbarTabBar {
                                id: tabBar
                                tabButtonList: root.tabButtonList
                                requestOnly: true
                                currentIndex: root.selectedTab
                                onIndexSelected: index => root.selectTab(index)
                                delegate: ToolbarTabButton {
                                    id: taskTab
                                    required property int index
                                    required property var modelData
                                    current: index === root.selectedTab
                                    text: modelData.name
                                    materialSymbol: modelData.icon
                                    onClicked: root.selectTab(index)
                                    Accessible.name: modelData.name
                                    contentItem: Row {
                                        anchors.centerIn: parent
                                        spacing: 6

                                        MaterialSymbol {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: taskTab.materialSymbol
                                            fill: taskTab.current ? 1 : 0
                                            iconSize: Appearance.font.pixelSize.larger
                                            color: taskTab.current
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnSurfaceVariant
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: taskTab.text
                                            color: taskTab.current
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnSurfaceVariant
                                        }
                                    }
                                }
                            }
                        }

                        // Disconnected provider CTA pill
                        RippleButton {
                            visible: !Todo.connected
                            implicitWidth: connectRow.implicitWidth + 20
                            implicitHeight: root.syncButtonSize
                            Layout.alignment: Qt.AlignVCenter
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colErrorContainer
                            colBackgroundHover: Appearance.colors.colErrorContainerHover
                            colBackgroundActive: Appearance.colors.colErrorContainerActive
                            colRipple: colBackgroundActive
                            onClicked: root.syncTasks()

                            contentItem: Row {
                                id: connectRow
                                anchors.centerIn: parent
                                spacing: 6

                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "cloud_off"
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colOnErrorContainer
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Todo.providerName
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnErrorContainer
                                }
                            }

                            StyledToolTip {
                                text: Todo.providerName + " · " + Translation.tr("Not connected. Click to setup.")
                            }
                        }

                        // Sync circle — matches TodoWidget's syncButton
                        RippleButton {
                            id: syncButton
                            visible: Todo.remoteEnabled && Todo.connected
                            implicitWidth: root.syncButtonSize
                            implicitHeight: root.syncButtonSize
                            Layout.alignment: Qt.AlignVCenter
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            colBackgroundActive: Appearance.colors.colSecondaryContainerActive
                            colRipple: Appearance.colors.colOnSecondaryContainer
                            onClicked: root.syncTasks()

                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: Todo.syncing ? "sync" : "cloud_done"
                                fill: 1
                                iconSize: Appearance.font.pixelSize.larger
                                color: Appearance.colors.colOnSecondaryContainer
                            }

                            StyledToolTip {
                                text: Todo.syncing
                                    ? Todo.providerName + " · " + Translation.tr("Syncing...")
                                    : Todo.providerName + " · " + Translation.tr("Synced")
                            }
                        }
                    }

                    // Task list area — mirrors dashboard TaskList.qml
                    Item {
                        id: taskListContainer
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        StyledListView {
                            id: taskListView
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            bottomMargin: root.fabSize + root.fabMargins * 2
                            spacing: 2
                            animateAppearance: false
                            currentIndex: root.selectedIndex
                            keyNavigationEnabled: false
                            model: ScriptModel {
                                values: root.rows
                            }

                            delegate: Item {
                                id: todoItem
                                required property var modelData
                                required property int index

                                property bool _optimisticDone: modelData.done === true
                                onModelDataChanged: _optimisticDone = modelData.done === true

                                readonly property bool isSelected: root.selectedIndex === todoItem.index
                                readonly property int taskPriority: todoItem.modelData.priority ?? 0

                                // Exact priority container palette from TaskList.qml.
                                // Priority 0 uses colPrimaryContainer when keyboard-selected so the
                                // active cursor is unmistakable without adding any border.
                                readonly property color baseSurface: todoItem.taskPriority >= 5 ? Appearance.colors.colError
                                    : todoItem.taskPriority >= 3 ? Appearance.colors.colTertiaryContainer
                                    : todoItem.taskPriority > 0 ? Appearance.colors.colSecondaryContainer
                                    : (todoItem.isSelected ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2)

                                readonly property color hoverSurface: todoItem.taskPriority >= 5 ? Appearance.colors.colErrorHover
                                    : todoItem.taskPriority >= 3 ? Appearance.colors.colTertiaryContainerHover
                                    : todoItem.taskPriority > 0 ? Appearance.colors.colSecondaryContainerHover
                                    : (todoItem.isSelected ? Appearance.colors.colPrimaryContainerHover : Appearance.colors.colSurfaceContainerHigh)

                                readonly property color onSurfaceColor: todoItem.taskPriority >= 5 ? Appearance.colors.colOnError
                                    : todoItem.taskPriority >= 3 ? Appearance.colors.colOnTertiaryContainer
                                    : todoItem.taskPriority > 0 ? Appearance.colors.colOnSecondaryContainer
                                    : (todoItem.isSelected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface)

                                readonly property bool coloredSurface: todoItem.taskPriority > 0 || todoItem.isSelected

                                width: taskListView.width
                                implicitHeight: todoItemRectangle.implicitHeight
                                clip: true

                                Rectangle {
                                    id: todoItemRectangle
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    implicitHeight: cardContent.implicitHeight + 16
                                    radius: Appearance.rounding.normal
                                    color: engaged ? todoItem.hoverSurface : todoItem.baseSurface

                                    readonly property bool engaged: cellHover.hovered
                                        || todoItem.isSelected
                                        || completeButton.activeFocus
                                        || editButton.activeFocus
                                        || deleteButton.activeFocus
                                    readonly property string notes: String(todoItem.modelData.notes ?? "").trim()
                                    readonly property var tags: Array.isArray(todoItem.modelData.tags) ? todoItem.modelData.tags : []

                                    Behavior on color {
                                        enabled: !root.animationsDisabled
                                        ColorAnimation { duration: Appearance.animation.elementMoveFast.duration }
                                    }

                                    HoverHandler { id: cellHover }

                                    TapHandler {
                                        onTapped: root.selectedIndex = todoItem.index
                                        onDoubleTapped: {
                                            root.selectedIndex = todoItem.index;
                                            if (Todo.canEditTask(todoItem.modelData))
                                                root.openEditor(todoItem.modelData);
                                        }
                                    }

                                    // Selection pill indicator for prioritized cards so selection stays
                                    // obvious even when the card already carries a semantic priority fill.
                                    Rectangle {
                                        visible: todoItem.isSelected && todoItem.taskPriority > 0
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 4
                                        width: 3
                                        height: Math.min(parent.height - 16, 22)
                                        radius: Appearance.rounding.full
                                        color: todoItem.onSurfaceColor
                                    }

                                    ColumnLayout {
                                        id: cardContent
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 8
                                        anchors.leftMargin: todoItem.isSelected && todoItem.taskPriority > 0 ? 10 : 4
                                        spacing: 4

                                        Item {
                                            id: taskHeader
                                            Layout.fillWidth: true
                                            implicitHeight: completeButton.implicitHeight

                                            TodoItemActionButton {
                                                id: completeButton
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                implicitWidth: 32
                                                implicitHeight: 40
                                                buttonRadius: Appearance.rounding.full
                                                colBackground: activeFocus ? colBackgroundHover : "transparent"
                                                colBackgroundHover: ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.12)
                                                colBackgroundActive: ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.2)
                                                colRipple: colBackgroundActive
                                                Accessible.name: (todoItem._optimisticDone ? Translation.tr("Mark as unfinished")
                                                    : Translation.tr("Mark as done")) + ": " + String(todoItem.modelData.content ?? "")
                                                onClicked: {
                                                    root.selectedIndex = todoItem.index;
                                                    root.toggleTask(todoItem.modelData, todoItem.index);
                                                }

                                                contentItem: MaterialSymbol {
                                                    anchors.centerIn: parent
                                                    text: todoItem._optimisticDone ? "check_circle" : "radio_button_unchecked"
                                                    fill: todoItem._optimisticDone ? 1 : 0
                                                    iconSize: Appearance.font.pixelSize.larger
                                                    color: todoItem.coloredSurface
                                                        ? todoItem.onSurfaceColor
                                                        : (todoItem._optimisticDone ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1)
                                                }
                                            }

                                            StyledText {
                                                id: todoContentText
                                                x: completeButton.width + 4
                                                width: Math.max(0, (dateChip.visible ? dateChip.x - 6 : actionSlot.x) - x)
                                                clip: true
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: String(todoItem.modelData.content ?? todoItem.modelData.title ?? "")
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                                font.pixelSize: Appearance.font.pixelSize.normal
                                                font.weight: todoItem.isSelected ? Font.DemiBold : Font.Medium
                                                font.strikeout: todoItem._optimisticDone
                                                color: todoItem.onSurfaceColor
                                                opacity: todoItem._optimisticDone ? 0.6 : 1

                                                HoverHandler { id: titleHover }
                                                StyledToolTip {
                                                    extraVisibleCondition: titleHover.hovered && todoContentText.truncated
                                                    text: todoContentText.text
                                                    maxTextWidth: Math.max(120, taskListView.width - 40)
                                                }
                                            }

                                            Rectangle {
                                                id: dateChip
                                                visible: todoItem.modelData.hasDate === true && !!todoItem.modelData.date
                                                anchors.right: actionSlot.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: Math.max(0, Math.min(dateContent.implicitWidth + 16,
                                                    actionSlot.x - completeButton.width - 4 - Appearance.font.pixelSize.normal * 2))
                                                clip: true
                                                height: dateContent.implicitHeight + 8
                                                radius: Appearance.rounding.full
                                                readonly property bool overdue: root.isTaskOverdue(todoItem.modelData) && !todoItem._optimisticDone

                                                color: todoItem.coloredSurface
                                                    ? ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.12)
                                                    : (overdue ? Appearance.colors.colErrorContainer : Appearance.m3colors.m3tertiaryContainer)

                                                RowLayout {
                                                    id: dateContent
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8
                                                    anchors.rightMargin: 8
                                                    spacing: 4

                                                    MaterialSymbol {
                                                        text: dateChip.overdue ? "event_busy" : "event"
                                                        iconSize: Appearance.font.pixelSize.small
                                                        color: dateText.color
                                                    }

                                                    StyledText {
                                                        id: dateText
                                                        Layout.fillWidth: true
                                                        text: dateChip.visible ? Qt.formatDateTime(new Date(todoItem.modelData.date), "dd MMM") : ""
                                                        elide: Text.ElideRight
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Medium
                                                        color: todoItem.coloredSurface
                                                            ? todoItem.onSurfaceColor
                                                            : (dateChip.overdue ? Appearance.colors.colOnErrorContainer : Appearance.m3colors.m3onTertiaryContainer)
                                                    }
                                                }

                                                HoverHandler { id: dateHover }
                                                StyledToolTip {
                                                    extraVisibleCondition: dateHover.hovered
                                                    text: (dateChip.overdue ? Translation.tr("Overdue") + " · " : "")
                                                        + (dateChip.visible ? Qt.formatDateTime(new Date(todoItem.modelData.date), "dddd, dd MMMM yyyy") : "")
                                                }
                                            }

                                            // Hover & selection reveal (exact ToDo pattern from TaskList.qml)
                                            Item {
                                                id: actionSlot
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: (actionButtons.implicitWidth + 4) * revealProgress
                                                height: actionButtons.implicitHeight
                                                clip: true
                                                property real revealProgress: todoItemRectangle.engaged ? 1 : 0

                                                Behavior on revealProgress {
                                                    enabled: !root.animationsDisabled
                                                    NumberAnimation {
                                                        duration: Appearance.animation.elementMoveFast.duration
                                                        easing.type: Appearance.animation.elementMoveFast.type
                                                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                id: actionButtons
                                                parent: actionSlot
                                                anchors.left: parent.left
                                                anchors.leftMargin: 4
                                                anchors.verticalCenter: parent.verticalCenter
                                                enabled: todoItemRectangle.engaged
                                                spacing: 4
                                                opacity: actionSlot.revealProgress

                                                TodoItemActionButton {
                                                    id: editButton
                                                    implicitWidth: 36
                                                    implicitHeight: 36
                                                    visible: Todo.canEditTask(todoItem.modelData)
                                                    enabled: todoItemRectangle.engaged
                                                    hoverEnabled: todoItemRectangle.engaged
                                                    useDynamicRadius: true
                                                    colBackground: ColorUtils.applyAlpha(todoItem.onSurfaceColor, activeFocus ? 0.2 : 0.1)
                                                    colBackgroundHover: ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.18)
                                                    colBackgroundActive: ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.26)
                                                    colRipple: colBackgroundActive
                                                    tooltipText: Translation.tr("Edit task")
                                                    onClicked: {
                                                        root.selectedIndex = todoItem.index;
                                                        root.openEditor(todoItem.modelData);
                                                    }

                                                    contentItem: MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "edit"
                                                        iconSize: Appearance.font.pixelSize.large
                                                        color: todoItem.onSurfaceColor
                                                    }
                                                }

                                                TodoItemActionButton {
                                                    id: deleteButton
                                                    implicitWidth: 36
                                                    implicitHeight: 36
                                                    enabled: todoItemRectangle.engaged
                                                    hoverEnabled: todoItemRectangle.engaged
                                                    useDynamicRadius: true
                                                    colBackground: activeFocus ? colBackgroundHover : Appearance.colors.colErrorContainer
                                                    colBackgroundHover: Appearance.colors.colErrorContainerHover
                                                    colBackgroundActive: Appearance.colors.colErrorContainerActive
                                                    colRipple: colBackgroundActive
                                                    tooltipText: Translation.tr("Delete task")
                                                    Accessible.name: tooltipText
                                                    onClicked: {
                                                        root.selectedIndex = todoItem.index;
                                                        root.deleteTask(todoItem.modelData);
                                                    }

                                                    contentItem: MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "delete"
                                                        iconSize: Appearance.font.pixelSize.large
                                                        color: Appearance.colors.colOnErrorContainer
                                                    }
                                                }
                                            }
                                        }

                                        StyledText {
                                            id: descriptionText
                                            Layout.fillWidth: true
                                            Layout.leftMargin: completeButton.implicitWidth + 4
                                            visible: todoItemRectangle.notes.length > 0
                                            text: todoItemRectangle.notes
                                            textFormat: Text.PlainText
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: todoItem.coloredSurface ? todoItem.onSurfaceColor : Appearance.colors.colOnSurfaceVariant
                                            opacity: todoItem._optimisticDone ? 0.55 : (todoItem.coloredSurface ? 0.85 : 1)
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 1
                                            elide: Text.ElideRight
                                        }

                                        Flow {
                                            id: metadataFlow
                                            Layout.fillWidth: true
                                            Layout.leftMargin: completeButton.implicitWidth + 4
                                            Layout.topMargin: visible ? 2 : 0
                                            visible: todoItem.taskPriority > 0 || tagRepeater.count > 0
                                            spacing: 4

                                            MaterialSymbol {
                                                visible: todoItem.taskPriority > 0
                                                height: 20
                                                verticalAlignment: Text.AlignVCenter
                                                text: "flag"
                                                fill: 1
                                                iconSize: Appearance.font.pixelSize.smallie
                                                color: todoItem.onSurfaceColor

                                                HoverHandler { id: priorityHover }
                                                StyledToolTip {
                                                    extraVisibleCondition: priorityHover.hovered
                                                    text: root.priorityLabel(todoItem.taskPriority)
                                                }
                                            }

                                            Repeater {
                                                id: tagRepeater
                                                model: todoItemRectangle.tags

                                                Rectangle {
                                                    required property var modelData
                                                    width: Math.min(metadataFlow.width, tagText.implicitWidth + 14)
                                                    height: 20
                                                    radius: Appearance.rounding.full
                                                    color: todoItem.coloredSurface
                                                        ? ColorUtils.applyAlpha(todoItem.onSurfaceColor, 0.1)
                                                        : Appearance.colors.colSecondaryContainer

                                                    StyledText {
                                                        id: tagText
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 7
                                                        anchors.rightMargin: 7
                                                        verticalAlignment: Text.AlignVCenter
                                                        text: "#" + modelData
                                                        textFormat: Text.PlainText
                                                        elide: Text.ElideRight
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Medium
                                                        color: todoItem.coloredSurface
                                                            ? todoItem.onSurfaceColor
                                                            : Appearance.colors.colOnSecondaryContainer
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            TouchpadScrollHandler {
                                flickable: taskListView
                            }
                        }

                        ScrollEdgeFade {
                            target: taskListView
                            color: Appearance.colors.colLayer1
                            fadeSize: Math.round(Appearance.font.pixelSize.huge * 1.6)
                        }

                        // Empty state with M3E shape
                        Item {
                            anchors.fill: parent
                            visible: opacity > 0.001
                            opacity: root.rows.length === 0 ? 1 : 0

                            Behavior on opacity {
                                enabled: !root.animationsDisabled
                                NumberAnimation { duration: Appearance.animation.elementMoveFast.duration }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 10

                                MaterialShapeWrappedMaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    shape: root.selectedTab === 0
                                        ? MaterialShape.Shape.Cookie9Sided
                                        : MaterialShape.Shape.SoftBurst
                                    text: root.selectedTab === 0 ? "check_circle" : "checklist"
                                    iconSize: 28
                                    padding: 16
                                    color: Appearance.colors.colSecondaryContainer
                                    colSymbol: Appearance.colors.colOnSecondaryContainer
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnSurface
                                    horizontalAlignment: Text.AlignHCenter
                                    text: root.searchQuery.trim().length > 0
                                        ? Translation.tr("No tasks match — Ctrl+N creates it")
                                        : (root.selectedTab === 0
                                            ? Translation.tr("Nothing here!")
                                            : Translation.tr("Finished tasks will go here"))
                                }
                            }
                        }

                        // Dashboard-matching FAB in bottom-right corner of the list
                        StyledRectangularShadow {
                            target: addFab
                            visible: addFab.visible
                            z: addFab.z
                            radius: addFab.buttonRadius
                            blur: 0.6 * Appearance.sizes.elevationMargin
                        }

                        FloatingActionButton {
                            id: addFab
                            visible: Config.options.search.modules.tasks.allowCreate && !root.editorOpen
                            z: 10
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: root.fabMargins
                            anchors.bottomMargin: root.fabMargins
                            baseSize: root.fabSize
                            iconSize: 24
                            colBackground: Appearance.colors.colPrimaryContainer
                            colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                            colBackgroundActive: Appearance.colors.colPrimaryContainerActive
                            colRipple: colBackgroundActive
                            colOnBackground: Appearance.colors.colOnPrimaryContainer
                            iconText: "add"
                            Accessible.name: Translation.tr("Add task")
                            onClicked: root.openEditor(null)
                        }
                    }
                }
            }

            // ── Right Pane: Summary & Task Inspector ↔ NewTaskSheet Side Sheet ─
            Rectangle {
                id: rightPane
                visible: root.wideLayout || root.editorOpen
                Layout.preferredWidth: root.rightPaneWidth
                Layout.fillWidth: !root.wideLayout
                Layout.fillHeight: true
                radius: Appearance.rounding.large
                color: Appearance.colors.colLayer1
                clip: true

                // ── Browsing State: Expressive Summary + Selected Task Inspector ──
                ColumnLayout {
                    id: inspectorColumn
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 12
                    opacity: root.editorOpen ? 0 : 1
                    visible: opacity > 0.001
                    enabled: !root.editorOpen

                    Behavior on opacity {
                        enabled: !root.animationsDisabled
                        NumberAnimation {
                            duration: Appearance.animation.elementMoveFast.duration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                        }
                    }

                    // Expressive top summary slab (condensed M3E digits + clipped ornament)
                    Rectangle {
                        id: summarySlab
                        Layout.fillWidth: true
                        implicitHeight: 82
                        radius: Appearance.rounding.normal
                        color: root.unfinishedTasks.length > 0
                            ? Appearance.colors.colPrimaryContainer
                            : Appearance.colors.colSecondaryContainer
                        clip: true

                        readonly property color contentCol: root.unfinishedTasks.length > 0
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnSecondaryContainer

                        // Clipped background ornament (MultiEffect mask, never Qt5Compat OpacityMask)
                        Item {
                            id: ornamentLayer
                            anchors.fill: parent
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: ornamentMask
                            }

                            MaterialShape {
                                shape: MaterialShape.Shape.Cookie9Sided
                                implicitSize: summarySlab.height * 1.65
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.rightMargin: -implicitSize * 0.34
                                color: summarySlab.contentCol
                                opacity: 0.09
                            }
                        }

                        Rectangle {
                            id: ornamentMask
                            anchors.fill: parent
                            radius: summarySlab.radius
                            visible: false
                            layer.enabled: true
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 14
                            spacing: 12

                            StyledText {
                                text: String(root.unfinishedTasks.length)
                                font.family: Appearance.font.family.main
                                font.pixelSize: 42
                                font.variableAxes: ({
                                    "wght": 760,
                                    "wdth": 40,
                                    "ROND": 100
                                })
                                color: summarySlab.contentCol
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.unfinishedTasks.length === 0
                                        ? Translation.tr("All caught up!")
                                        : Translation.tr("tasks left")
                                    font.family: Appearance.font.family.title
                                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    color: summarySlab.contentCol
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        visible: root.overdueCount > 0
                                        implicitWidth: overdueChipRow.implicitWidth + 12
                                        implicitHeight: 20
                                        radius: Appearance.rounding.full
                                        color: Appearance.colors.colErrorContainer

                                        Row {
                                            id: overdueChipRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            MaterialSymbol {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "event_busy"
                                                iconSize: 12
                                                color: Appearance.colors.colOnErrorContainer
                                            }

                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: String(root.overdueCount) + " " + Translation.tr("Overdue")
                                                font.pixelSize: Appearance.font.pixelSize.smallest
                                                font.weight: Font.Bold
                                                color: Appearance.colors.colOnErrorContainer
                                            }
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: root.overdueCount === 0
                                        text: Todo.providerName + " · " + Translation.tr("Done") + " " + String(root.doneTasks.length)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: summarySlab.contentCol
                                        opacity: 0.8
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }

                    // Selected task detail inspector
                    ColumnLayout {
                        id: detailColumn
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: root.selectedTask !== null
                        spacing: 10

                        readonly property var task: root.selectedTask
                        readonly property int prio: task?.priority ?? 0
                        readonly property string notesText: String(task?.notes ?? "").trim()
                        readonly property var tagList: Array.isArray(task?.tags) ? task.tags : []
                        readonly property bool hasDue: task?.hasDate === true && !!task?.date
                        readonly property bool isOverdue: root.isTaskOverdue(task)

                        // Status + priority pills
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                implicitWidth: statusPillRow.implicitWidth + 14
                                implicitHeight: 24
                                radius: Appearance.rounding.full
                                color: detailColumn.task?.done
                                    ? Appearance.colors.colSecondaryContainer
                                    : Appearance.colors.colLayer2

                                Row {
                                    id: statusPillRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: detailColumn.task?.done ? "check_circle" : "radio_button_unchecked"
                                        fill: detailColumn.task?.done ? 1 : 0
                                        iconSize: 13
                                        color: detailColumn.task?.done
                                            ? Appearance.colors.colOnSecondaryContainer
                                            : Appearance.colors.colOnSurfaceVariant
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: detailColumn.task?.done
                                            ? Translation.tr("Done")
                                            : Translation.tr("Unfinished")
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: detailColumn.task?.done
                                            ? Appearance.colors.colOnSecondaryContainer
                                            : Appearance.colors.colOnSurfaceVariant
                                    }
                                }
                            }

                            Rectangle {
                                id: prioPill
                                visible: detailColumn.prio > 0
                                implicitWidth: prioPillRow.implicitWidth + 14
                                implicitHeight: 24
                                radius: Appearance.rounding.full
                                color: detailColumn.prio >= 5 ? Appearance.colors.colError
                                    : detailColumn.prio >= 3 ? Appearance.colors.colTertiaryContainer
                                    : Appearance.colors.colSecondaryContainer

                                readonly property color prioOnCol: detailColumn.prio >= 5 ? Appearance.colors.colOnError
                                    : detailColumn.prio >= 3 ? Appearance.colors.colOnTertiaryContainer
                                    : Appearance.colors.colOnSecondaryContainer

                                Row {
                                    id: prioPillRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "flag"
                                        fill: 1
                                        iconSize: 13
                                        color: prioPill.prioOnCol
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.priorityLabel(detailColumn.prio)
                                        font.pixelSize: Appearance.font.pixelSize.smallest
                                        font.weight: Font.Bold
                                        color: prioPill.prioOnCol
                                    }
                                }
                            }
                        }

                        // Full task title
                        StyledText {
                            Layout.fillWidth: true
                            text: String(detailColumn.task?.content ?? detailColumn.task?.title ?? "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.DemiBold
                            font.strikeout: detailColumn.task?.done === true
                            color: Appearance.colors.colOnSurface
                            opacity: detailColumn.task?.done === true ? 0.65 : 1
                        }

                        // Full due date chip
                        Rectangle {
                            visible: detailColumn.hasDue
                            implicitWidth: Math.min(detailColumn.width, detailDateRow.implicitWidth + 18)
                            implicitHeight: 28
                            radius: Appearance.rounding.full
                            color: detailColumn.isOverdue
                                ? Appearance.colors.colErrorContainer
                                : Appearance.m3colors.m3tertiaryContainer

                            RowLayout {
                                id: detailDateRow
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 6

                                MaterialSymbol {
                                    text: detailColumn.isOverdue ? "event_busy" : "event"
                                    iconSize: Appearance.font.pixelSize.small
                                    color: detailColumn.isOverdue
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.m3colors.m3onTertiaryContainer
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: detailColumn.hasDue
                                        ? Qt.formatDateTime(new Date(detailColumn.task.date), "ddd, d MMM yyyy")
                                        : ""
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.Medium
                                    color: detailColumn.isOverdue
                                        ? Appearance.colors.colOnErrorContainer
                                        : Appearance.m3colors.m3onTertiaryContainer
                                }
                            }
                        }

                        // Scrollable notes
                        StyledFlickable {
                            id: detailNotesFlick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: detailColumn.notesText.length > 0
                            clip: true
                            contentWidth: width
                            contentHeight: detailNotesText.implicitHeight

                            StyledText {
                                id: detailNotesText
                                width: detailNotesFlick.width
                                text: detailColumn.notesText
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }

                        Item {
                            Layout.fillHeight: true
                            visible: detailColumn.notesText.length === 0
                        }

                        // Tags
                        Flow {
                            Layout.fillWidth: true
                            visible: detailColumn.tagList.length > 0
                            spacing: 6

                            Repeater {
                                model: detailColumn.tagList

                                Rectangle {
                                    required property var modelData
                                    implicitWidth: detailTagText.implicitWidth + 16
                                    implicitHeight: 24
                                    radius: Appearance.rounding.full
                                    color: Appearance.colors.colSecondaryContainer

                                    StyledText {
                                        id: detailTagText
                                        anchors.centerIn: parent
                                        text: "#" + modelData
                                        textFormat: Text.PlainText
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnSecondaryContainer
                                    }
                                }
                            }
                        }

                        // Bottom action row (M3E pills, no borders)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RippleButton {
                                Layout.fillWidth: true
                                implicitHeight: 38
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colPrimaryContainer
                                colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                                colBackgroundActive: Appearance.colors.colPrimaryContainerActive
                                colRipple: colBackgroundActive
                                onClicked: root.activateSelected()

                                contentItem: Row {
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.selectedTask?.done ? "undo" : "check_circle"
                                        fill: 1
                                        iconSize: Appearance.font.pixelSize.normal
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root.selectedTask?.done ? Translation.tr("Reopen") : Translation.tr("Complete")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                            }

                            RippleButton {
                                visible: root.selectedTaskEditable
                                implicitWidth: 38
                                implicitHeight: 38
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colSecondaryContainer
                                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                                colBackgroundActive: Appearance.colors.colSecondaryContainerActive
                                colRipple: colBackgroundActive
                                onClicked: root.editSelected()

                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "edit"
                                    iconSize: Appearance.font.pixelSize.large
                                    color: Appearance.colors.colOnSecondaryContainer
                                }

                                StyledToolTip { text: Translation.tr("Edit task") }
                            }

                            RippleButton {
                                implicitWidth: 38
                                implicitHeight: 38
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colErrorContainer
                                colBackgroundHover: Appearance.colors.colErrorContainerHover
                                colBackgroundActive: Appearance.colors.colErrorContainerActive
                                colRipple: colBackgroundActive
                                onClicked: root.deleteSelected()

                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "delete"
                                    iconSize: Appearance.font.pixelSize.large
                                    color: Appearance.colors.colOnErrorContainer
                                }

                                StyledToolTip { text: Translation.tr("Delete task") }
                            }
                        }
                    }

                    // Empty inspector state
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: root.selectedTask === null

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - 16
                            spacing: 8

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                text: Config.options.search.modules.tasks.allowCreate
                                    ? Translation.tr("Add task")
                                    : Translation.tr("Nothing here!")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnSurface
                            }

                            RippleButton {
                                visible: Config.options.search.modules.tasks.allowCreate
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: emptyCtaRow.implicitWidth + 24
                                implicitHeight: 38
                                buttonRadius: Appearance.rounding.full
                                colBackground: Appearance.colors.colPrimaryContainer
                                colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                                colBackgroundActive: Appearance.colors.colPrimaryContainerActive
                                colRipple: colBackgroundActive
                                onClicked: root.openEditor(null)

                                contentItem: Row {
                                    id: emptyCtaRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    MaterialSymbol {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "add"
                                        iconSize: Appearance.font.pixelSize.normal
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }

                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: Translation.tr("New task")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Editor Side Sheet: reuses NewTaskSheet.qml verbatim ────────
                Loader {
                    id: editorHostLoader
                    anchors.fill: parent
                    anchors.margins: 12
                    z: 20
                    active: root.editorOpen
                    onActiveChanged: {
                        if (!active)
                            editorLoader.sheetItem = null;
                    }

                    sourceComponent: Item {
                        id: editorHost
                        opacity: 0
                        transform: Translate {
                            id: editorSlide
                            x: root.animationsDisabled ? 0 : 24
                        }

                        Component.onCompleted: {
                            if (root.animationsDisabled) {
                                editorHost.opacity = 1;
                                editorSlide.x = 0;
                            } else {
                                editorEnterAnim.start();
                            }
                        }

                        ParallelAnimation {
                            id: editorEnterAnim
                            NumberAnimation {
                                target: editorHost
                                property: "opacity"
                                from: 0
                                to: 1
                                duration: Appearance.animation.elementMoveFast.duration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                            }
                            NumberAnimation {
                                target: editorSlide
                                property: "x"
                                from: 24
                                to: 0
                                duration: Appearance.animation.elementMoveFast.duration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                            }
                        }

                        Loader {
                            id: innerEditorLoader
                            anchors.fill: parent
                            asynchronous: false

                            Component.onCompleted: {
                                setSource(Qt.resolvedUrl("../../common/dashboardWidgets/todo/NewTaskSheet.qml"), {
                                    editTask: root.editingTask,
                                    showShortcutHints: false
                                });
                            }

                            onItemChanged: editorLoader.sheetItem = item

                            Connections {
                                target: root
                                function onEditingTaskChanged() {
                                    if (innerEditorLoader.item)
                                        innerEditorLoader.item.editTask = root.editingTask;
                                }
                            }

                            Connections {
                                target: innerEditorLoader.item
                                function onCloseRequested() { root.closeEditor(); }
                                function onSaved() {
                                    if (!root.editingTask)
                                        root.selectTab(0);
                                    root.showNotice(root.editingTask
                                        ? Translation.tr("Task updated")
                                        : Translation.tr("Task created in %1").arg(Todo.providerName));
                                }
                            }
                        }

                        // Save FAB inside the editor sheet — matches TodoWidget's save FAB
                        StyledRectangularShadow {
                            target: saveFab
                            visible: saveFab.visible
                            z: saveFab.z
                            radius: saveFab.buttonRadius
                            blur: 0.6 * Appearance.sizes.elevationMargin
                        }

                        FloatingActionButton {
                            id: saveFab
                            visible: !(innerEditorLoader.item?.datePickerOpen ?? false)
                            z: 50
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: 4
                            anchors.bottomMargin: 4
                            baseSize: root.fabSize
                            iconSize: 24
                            enabled: (innerEditorLoader.item?.canSave ?? false) && !(innerEditorLoader.item?.datePickerOpen ?? false)
                            colBackground: Appearance.colors.colTertiaryContainer
                            colBackgroundHover: Appearance.colors.colTertiaryContainerHover
                            colBackgroundActive: Appearance.colors.colTertiaryContainerActive
                            colRipple: colBackgroundActive
                            colOnBackground: Appearance.colors.colOnTertiaryContainer
                            iconText: "check"
                            Accessible.name: Translation.tr("Save task")
                            onClicked: innerEditorLoader.item?.save()
                        }
                    }
                }

                // Proxy to expose the inner NewTaskSheet item to root.taskSheet
                QtObject {
                    id: editorLoader
                    property var sheetItem: null
                    readonly property var item: root.editorOpen ? sheetItem : null
                }
            }
        }
    }
}
