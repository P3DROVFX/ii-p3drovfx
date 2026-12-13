pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import qs.calendar.dashboard.links
import "../DashboardLogic.js" as Logic

/**
 * The task's side sheet: title (double click or F2 to edit), STATUS / DUE /
 * SPACE, subtasks, links, the focus-on-event automation and Delete /
 * Complete. `mode: "new"` creates the task on "Create task".
 */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "edit"
    property string taskId: ""
    // Presets for a new task.
    property string status: "todo"
    property string boardId: ""
    property string spaceId: ""
    property bool planStep: false
    property var draftLinks: []
    readonly property string currentBoard: sheet.creating ? sheet.boardId : (sheet.task?.boardId ?? "")
    readonly property var board: sheet.dash.boards.find(item => item.id === sheet.currentBoard) ?? null

    function setBoard(id: string): void {
        if (sheet.creating)
            sheet.boardId = id;
        else {
            StudyService.setTaskMeta(sheet.taskId, { boardId: id || null });
            StudyService.placeTask(sheet.taskId, id, sheet.currentStatus, -1);
        }
        if (!sheet.currentSpace && sheet.board?.spaceId)
            sheet.setSpace(sheet.board.spaceId);
    }

    readonly property var dash: sheet.host.dash
    readonly property bool creating: sheet.mode === "new" && sheet.taskId.length === 0
    readonly property var task: sheet.creating ? null : sheet.dash.task(sheet.taskId)
    readonly property var ref: ({ type: "task", id: sheet.taskId })

    // Draft of a new task.
    property string draftContent: ""
    property string draftStatus: sheet.status
    property var draftDue: null
    property string draftSpace: sheet.spaceId || sheet.board?.spaceId || ""

    readonly property string currentStatus: sheet.creating ? sheet.draftStatus : (sheet.task?.status ?? "todo")
    readonly property var currentDue: sheet.creating ? sheet.draftDue : (sheet.task?.due ?? null)
    readonly property string currentSpace: sheet.creating ? sheet.draftSpace : (sheet.task?.spaceId ?? "")
    readonly property var space: sheet.currentSpace ? StudyService.spaceById(sheet.currentSpace) : null
    readonly property var subtasks: sheet.task?.subtasks ?? []
    readonly property var links: {
        void StudyService.revision;
        return sheet.creating ? sheet.draftLinks : StudyService.linksOf(sheet.ref).filter(link => link.type !== "space");
    }
    readonly property var eventLink: sheet.links.find(link => link.type === "event") ?? null
    readonly property var eventInfo: sheet.eventLink ? LinkResolver.resolve(sheet.eventLink) : null
    onEventInfoChanged: if (sheet.eventInfo?.event) StudyService.syncEventLinks(sheet.eventInfo.event)

    function handleEscape(): bool {
        return false;
    }

    function setStatus(status: string): void {
        if (sheet.creating)
            sheet.draftStatus = status;
        else
            sheet.dash.moveTask(sheet.taskId, status, -1);
    }

    function setDue(due): void {
        if (sheet.creating)
            sheet.draftDue = due ? (due instanceof Date ? due : Logic.parseDateKey(String(due))) : null;
        else
            sheet.dash.updateTask(sheet.taskId, { due: due });
    }

    function setSpace(spaceId: string): void {
        if (sheet.creating) {
            sheet.draftSpace = spaceId;
            return;
        }
        const previous = sheet.task?.spaceId;
        if (previous === spaceId)
            return;
        if (previous && sheet.space?.steps.some(step => step.taskId === sheet.taskId))
            StudyService.updateSpace(previous, { steps: sheet.space.steps.filter(step => step.taskId !== sheet.taskId) });
        if (previous)
            StudyService.unlink(sheet.ref, { type: "space", id: previous });
        sheet.dash.updateTask(sheet.taskId, { spaceId: spaceId || null });
        if (spaceId)
            StudyService.link(sheet.ref, { type: "space", id: spaceId });
    }

    function create(): void {
        const content = sheet.draftContent.trim();
        if (content.length === 0) {
            titleInput.forceActiveFocus();
            return;
        }
        const id = sheet.dash.createTask({
            content: content,
            due: sheet.draftDue ? Logic.dateKey(sheet.draftDue) : null,
            status: sheet.draftStatus,
            boardId: sheet.boardId || null,
            spaceId: sheet.draftSpace || null
        });
        if (id) {
            const ref = { type: "task", id: id };
            for (const link of sheet.draftLinks) {
                if (link.label)
                    StudyService.setLinkLabel(link, link.label);
                StudyService.link(ref, link);
            }
            if (sheet.planStep && sheet.space) {
                const step = { id: StudyService.newId("st"), title: content, taskId: id, due: sheet.draftDue ? Logic.dateKey(sheet.draftDue) : "" };
                StudyService.updateSpace(sheet.space.id, { steps: sheet.space.steps.concat([step]) });
            }
            sheet.host.toast(Translation.tr("Task created"), null, "add_task");
            sheet.host.openSheet("task", { taskId: id });
        }
    }

    function dueText(): string {
        const due = sheet.currentDue;
        if (!due)
            return Translation.tr("No date");
        return DashboardFormat.capitalize(DashboardFormat.weekdayShort(due)) + ", " + DashboardFormat.dayMonth(due);
    }

    function addSubtask(text: string): void {
        const list = sheet.subtasks.map(step => Object.assign({}, step));
        list.push({ id: "st_" + Date.now().toString(36), text: text, done: false });
        StudyService.setTaskMeta(sheet.taskId, { subtasks: list });
    }

    function removeSubtask(index: int): void {
        const list = sheet.subtasks.map(step => Object.assign({}, step));
        list.splice(index, 1);
        StudyService.setTaskMeta(sheet.taskId, { subtasks: list });
    }

    function moveSubtask(index: int, step: int): void {
        const list = sheet.subtasks.map(item => Object.assign({}, item));
        const target = index + step;
        if (target < 0 || target >= list.length)
            return;
        const [item] = list.splice(index, 1);
        list.splice(target, 0, item);
        StudyService.setTaskMeta(sheet.taskId, { subtasks: list });
    }

    shape: MaterialShape.Shape.Cookie12Sided
    symbol: "task_alt"
    title: sheet.creating ? (sheet.planStep ? Translation.tr("New step") : Translation.tr("New task")) : (sheet.task?.content ?? Translation.tr("Task not found"))
    subtitle: sheet.creating ? Translation.tr("In %1").arg(DashboardFormat.statusName(sheet.draftStatus))
        : [sheet.space?.name ?? "", DashboardFormat.statusName(sheet.currentStatus),
           sheet.subtasks.length > 0 ? Translation.tr("%1 of %2 subtasks").arg(sheet.subtasks.filter(step => step.done).length).arg(sheet.subtasks.length) : ""].filter(part => part).join(" · ")
    editableTitle: !sheet.creating && sheet.task !== null
    onTitleEdited: text => sheet.dash.updateTask(sheet.taskId, { content: text })
    onCloseRequested: sheet.host.closeSheet()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F2) {
            sheet.editTitle();
            event.accepted = true;
        }
    }

    // New task: its title.
    Rectangle {
        Layout.fillWidth: true
        visible: sheet.creating
        implicitHeight: 52
        radius: DashboardStyle.radiusField
        color: DashboardStyle.hst

        TextInput {

            HoverHandler {

                cursorShape: Qt.IBeamCursor

            }
            id: titleInput
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            verticalAlignment: TextInput.AlignVCenter
            color: DashboardStyle.tx
            font.family: Appearance.font.family.main
            font.pixelSize: 16
            font.variableAxes: ({ "wght": DashboardStyle.weightSemi, "wdth": 100 })
            selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
            clip: true
            text: sheet.draftContent
            onTextEdited: sheet.draftContent = text
            Keys.onReturnPressed: sheet.create()
            Component.onCompleted: if (sheet.creating) Qt.callLater(() => titleInput.forceActiveFocus())
            Accessible.role: Accessible.EditableText
            Accessible.name: Translation.tr("Task title")

            DText {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: titleInput.text.length === 0
                text: Translation.tr("What needs doing?")
                size: 16
                color: DashboardStyle.sub
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        SheetField {
            id: statusField
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Status")
            value: DashboardFormat.statusName(sheet.currentStatus)
            onClicked: sheet.host.menu.openAtItem(statusField, [sheet.dash.statuses.map(status => ({
                label: sheet.dash.columnName(sheet.board, status), checked: status === sheet.currentStatus,
                onClick: () => sheet.setStatus(status)
            }))], { width: 200 })
        }

        SheetField {
            id: dueField
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Due")
            value: sheet.dueText()
            valueColor: sheet.task?.overdue ? DashboardStyle.er : DashboardStyle.tx
            onClicked: sheet.host.menu.openAtItem(dueField, [[
                { icon: "today", label: Translation.tr("Today"), onClick: () => sheet.setDue(sheet.dash.todayKey) },
                { icon: "event", label: Translation.tr("Tomorrow"), onClick: () => sheet.setDue(Logic.dateKey(Logic.addDays(sheet.dash.today, 1))) },
                { icon: "calendar_month", label: Translation.tr("Pick a date…"), onClick: () => sheet.host.pickDate(sheet.currentDue ?? sheet.dash.today, Translation.tr("Due date"), date => sheet.setDue(Logic.dateKey(date))) }
            ], [
                { icon: "event_busy", label: Translation.tr("No date"), disabled: !sheet.currentDue, onClick: () => sheet.setDue(null) }
            ]], { width: 220 })
        }

        SheetField {
            id: spaceField
            enabled: !sheet.planStep
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Space")
            value: sheet.space?.name ?? Translation.tr("None")
            onClicked: sheet.host.menu.openAtItem(spaceField, [
                StudyService.activeSpaces.map(space => ({ icon: space.icon, label: space.name, checked: space.id === sheet.currentSpace, onClick: () => sheet.setSpace(space.id) })),
                [{ icon: "block", label: Translation.tr("None"), checked: !sheet.currentSpace, onClick: () => sheet.setSpace("") }]
            ], { align: "right", width: 220 })
        }
    }

    SheetField {
        id: boardField
        Layout.fillWidth: true
        caption: Translation.tr("Board")
        value: sheet.board?.name ?? Translation.tr("No board")
        onClicked: sheet.host.menu.openAtItem(boardField, [
            sheet.dash.boards.map(board => ({ label: board.name, checked: board.id === sheet.currentBoard, onClick: () => sheet.setBoard(board.id) })),
            [{ label: Translation.tr("No board"), checked: !sheet.currentBoard, onClick: () => sheet.setBoard("") }]
        ], { width: 230 })
    }

    DButton {
        Layout.fillWidth: true
        visible: !sheet.creating && !!sheet.task
        symbol: "event"
        variant: "tonal"
        label: Translation.tr("Schedule event or Pomodoro")
        onClicked: sheet.host.openSheet("schedule", { spaceId: sheet.currentSpace, taskId: sheet.taskId })
    }

    AutomationRow {
        Layout.fillWidth: true
        visible: !sheet.creating && !!sheet.space && !!sheet.task
        caption: Translation.tr("Plan step")
        value: Translation.tr("Count this task toward space progress")
        symbol: "route"
        active: sheet.space?.steps.some(step => step.taskId === sheet.taskId) ?? false
        onSwitched: on => {
            const steps = sheet.space.steps.filter(step => step.taskId !== sheet.taskId);
            if (on)
                steps.push({ id: StudyService.newId("st"), taskId: sheet.taskId, title: sheet.task.content, due: sheet.task.dueKey });
            StudyService.updateSpace(sheet.space.id, { steps: steps });
        }
    }

    // Subtasks.
    SectionCaption {
        visible: !sheet.creating && sheet.task !== null
        caption: Translation.tr("Subtasks")
        count: sheet.subtasks.length > 0 ? sheet.subtasks.filter(step => step.done).length + "/" + sheet.subtasks.length : ""
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: !sheet.creating && sheet.task !== null
        spacing: DashboardStyle.groupGap

        Repeater {
            model: sheet.subtasks

            Rectangle {
                id: stepRow
                required property var modelData
                required property int index
                readonly property real topR: stepRow.index === 0 ? 12 : 4
                Layout.fillWidth: true
                implicitHeight: 44
                topLeftRadius: stepRow.topR
                topRightRadius: stepRow.topR
                bottomLeftRadius: 4
                bottomRightRadius: 4
                color: DashboardStyle.hst

                HoverHandler {
                    id: stepHover
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    spacing: 4

                    RippleButton {
                        implicitWidth: 36
                        implicitHeight: 36
                        buttonRadius: 18
                        colBackground: "transparent"
                        colBackgroundHover: DashboardStyle.tint(DashboardStyle.tx, 8)
                        Accessible.role: Accessible.CheckBox
                        Accessible.checked: stepRow.modelData.done
                        Accessible.name: stepRow.modelData.text
                        onClicked: sheet.dash.toggleSubtask(sheet.taskId, stepRow.index)

                        // The content lays itself out over the whole control (Button pads 8 px by default).
                        padding: 0
                        contentItem: Item {
                            Rectangle {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                radius: 10
                                color: stepRow.modelData.done ? DashboardStyle.p : DashboardStyle.l1

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: stepRow.modelData.done
                                    text: "check"
                                    iconSize: 15
                                    color: DashboardStyle.onp
                                }
                            }
                        }
                    }

                    DText {
                        Layout.fillWidth: true
                        text: stepRow.modelData.text
                        size: 14
                        weight: DashboardStyle.weightMedium
                        color: stepRow.modelData.done ? DashboardStyle.sub : DashboardStyle.tx
                        font.strikeout: stepRow.modelData.done
                    }

                    Row {
                        visible: stepHover.hovered
                        spacing: 0

                        IconButton {
                            size: 32
                            iconSize: 18
                            symbol: "arrow_upward"
                            enabled: stepRow.index > 0
                            tooltip: Translation.tr("Move up")
                            onClicked: sheet.moveSubtask(stepRow.index, -1)
                        }

                        IconButton {
                            size: 32
                            iconSize: 18
                            symbol: "arrow_downward"
                            enabled: stepRow.index < sheet.subtasks.length - 1
                            tooltip: Translation.tr("Move down")
                            onClicked: sheet.moveSubtask(stepRow.index, 1)
                        }

                        IconButton {
                            size: 32
                            iconSize: 18
                            symbol: "close"
                            tooltip: Translation.tr("Remove")
                            onClicked: sheet.removeSubtask(stepRow.index)
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 44
            topLeftRadius: sheet.subtasks.length === 0 ? 12 : 4
            topRightRadius: topLeftRadius
            bottomLeftRadius: 12
            bottomRightRadius: 12
            color: subInput.activeFocus ? DashboardStyle.hst : DashboardStyle.tint(DashboardStyle.hst, 50)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                MaterialSymbol {
                    text: "add"
                    iconSize: 20
                    color: DashboardStyle.sub
                }

                TextInput {

                    HoverHandler {

                        cursorShape: Qt.IBeamCursor

                    }
                    id: subInput
                    Layout.fillWidth: true
                    color: DashboardStyle.tx
                    font.family: Appearance.font.family.main
                    font.pixelSize: 14
                    selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: Translation.tr("Add subtask")
                    Keys.onReturnPressed: {
                        const text = subInput.text.trim();
                        if (text.length > 0)
                            sheet.addSubtask(text);
                        subInput.text = "";
                    }

                    DText {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: subInput.text.length === 0
                        text: Translation.tr("Add subtask")
                        size: 14
                        color: DashboardStyle.sub
                    }
                }
            }
        }
    }

    // Links.
    SectionCaption {
        caption: Translation.tr("Links")
        count: String(sheet.links.length)
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: sheet.links.length > 0
        spacing: DashboardStyle.groupGap

        Repeater {
            model: sheet.links

            LinkRow {
                required property var modelData
                required property int index
                Layout.fillWidth: true
                link: modelData
                position: index
                count: sheet.links.length
                menu: sheet.host.menu
                onRemoveRequested: {
                    if (sheet.creating)
                        sheet.draftLinks = sheet.draftLinks.filter((link, i) => i !== index);
                    else {
                        if (modelData.type === "event" && sheet.task?.focus?.eventKey === modelData.id)
                            sheet.dash.updateTask(sheet.taskId, { focus: null });
                        StudyService.unlink(sheet.ref, modelData);
                    }
                }
            }
        }
    }

    DButton {
        Layout.fillWidth: true
        variant: "dashed"
        dashedColor: DashboardStyle.p
        symbol: "add_link"
        label: Translation.tr("Link event, note, file…")
        onClicked: sheet.host.openLinkPicker(sheet.creating ? {
            sourceTitle: sheet.draftContent || Translation.tr("New task"), draftSpace: sheet.draftSpace,
            draftDue: sheet.draftDue, draftLinks: sheet.draftLinks,
            acceptDraft: refs => sheet.draftLinks = sheet.draftLinks.concat(refs)
        } : { source: sheet.ref, sourceTitle: sheet.task?.content ?? "" })
    }

    // Automation: only with a linked event.
    SectionCaption {
        visible: !sheet.creating && sheet.eventInfo !== null && sheet.eventInfo.event !== undefined
        caption: Translation.tr("Automation")
    }

    AutomationRow {
        Layout.fillWidth: true
        visible: !sheet.creating && sheet.eventInfo !== null && sheet.eventInfo.event !== undefined
        readonly property int minutes: sheet.eventInfo?.event ? Math.round((sheet.eventInfo.event.endDate - sheet.eventInfo.event.startDate) / 60000) : 50
        readonly property var plan: Logic.focusPlan(minutes, TimerService.focusTime, TimerService.breakTime)
        caption: Translation.tr("Focus on the event")
        value: Translation.tr("Pomodoro %1 × %2 min when %3 starts").arg(plan.cycles).arg(plan.focusMin).arg(sheet.eventInfo?.title ?? "")
        symbol: "timer"
        active: sheet.task?.focus?.enabled === true
        onSwitched: on => sheet.dash.updateTask(sheet.taskId, { focus: { enabled: on, durationMin: minutes, eventKey: sheet.eventLink?.id ?? "" } })
    }

    footer: [
        SheetFooter {
            width: parent.width
            destructive: !sheet.creating
            secondaryText: sheet.creating ? Translation.tr("Cancel") : Translation.tr("Delete")
            secondarySymbol: sheet.creating ? "" : "delete"
            primaryText: sheet.creating ? (sheet.planStep ? Translation.tr("Add step") : Translation.tr("Create task")) : (sheet.task?.done ? Translation.tr("Reopen") : Translation.tr("Complete task"))
            primarySymbol: sheet.creating ? "add" : (sheet.task?.done ? "undo" : "check")
            primaryEnabled: sheet.creating ? sheet.draftContent.trim().length > 0 : sheet.task !== null
            onSecondaryClicked: sheet.creating ? sheet.host.closeSheet() : sheet.host.deleteTask(sheet.taskId)
            onPrimaryClicked: {
                if (sheet.creating) {
                    sheet.create();
                } else {
                    const id = sheet.taskId;
                    const wasDone = sheet.task?.done === true;
                    sheet.dash.toggleDone(id);
                    sheet.host.toast(wasDone ? Translation.tr("Task reopened") : Translation.tr("Task completed"),
                        () => sheet.dash.setDone(id, wasDone), wasDone ? "undo" : "task_alt");
                }
            }
        }
    ]
}
