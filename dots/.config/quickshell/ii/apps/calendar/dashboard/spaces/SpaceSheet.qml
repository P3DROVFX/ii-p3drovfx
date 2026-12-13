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

/** Space draft. A step owns a Todo task. Links and dates are staged until Save. */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "new"
    property string spaceId: ""
    property bool addStep: false
    readonly property var dash: sheet.host.dash
    readonly property var existing: sheet.spaceId ? StudyService.spaceById(sheet.spaceId) : null
    readonly property bool creating: sheet.existing === null

    readonly property var icons: DashboardStyle.spaceIcons
    readonly property var shapes: ["Cookie7Sided", "Cookie9Sided", "Cookie12Sided", "Clover4Leaf", "Sunny", "Burst", "Flower", "Circle"]

    // Draft.
    property string name: sheet.existing?.name ?? ""
    property string icon: sheet.existing?.icon ?? "work"
    property string shapeName: sheet.existing?.shape ?? "Cookie7Sided"
    property string kind: sheet.existing?.milestone.kind ?? "none"
    property string notebookId: sheet.existing?.notebookId ?? ""
    property string goalTitle: sheet.existing?.milestone.title ?? ""
    property var at: sheet.existing?.milestone.at ? new Date(sheet.existing.milestone.at) : null
    property string location: sheet.existing?.milestone.location ?? ""
    property var steps: (sheet.existing?.steps ?? []).map(step => Object.assign({}, step))
    property int goalMinutes: sheet.existing?.milestone.durationMin ?? 60
    property bool calendarGoal: !!sheet.existing?.milestone.eventKey
    property bool reviews: sheet.existing?.reviewsInCalendar ?? false
    property string folder: sheet.existing?.folder ?? ""
    property string senders: (sheet.existing?.emailRule.senders ?? []).join(", ")
    property string subjects: (sheet.existing?.emailRule.subjectContains ?? []).join(", ")
    property int hoursGoal: sheet.existing?.hoursGoal ?? 0
    property bool showIcons: false
    property bool showMore: false
    property string error: ""

    readonly property string dateCaption: sheet.kind === "custom" ? Translation.tr("Milestone date") : sheet.kind === "deadline" ? Translation.tr("Deadline date")
        : sheet.kind === "seminar" ? Translation.tr("Seminar date") : Translation.tr("Exam date")
    readonly property var lastReviewDay: sheet.at ? Logic.addDays(Logic.startOfDay(sheet.at), -1) : null

    Component.onCompleted: {
        if (sheet.addStep)
            Qt.callLater(() => stepInput.forceActiveFocus());
        else if (sheet.creating)
            Qt.callLater(() => nameInput.forceActiveFocus());
    }

    function handleEscape(): bool {
        if (sheet.showIcons) {
            sheet.showIcons = false;
            return true;
        }
        return false;
    }

    function pickDate(): void {
        sheet.host.pickDate(sheet.at ?? Logic.addDays(sheet.dash.today, 14), sheet.dateCaption, date => {
            const base = sheet.at ?? new Date(date.getFullYear(), date.getMonth(), date.getDate(), 8, 0);
            sheet.host.pickTime(base.getHours(), base.getMinutes(), Translation.tr("Time"), (hour, minute) => {
                sheet.at = new Date(date.getFullYear(), date.getMonth(), date.getDate(), hour, minute);
            });
        });
    }

    function addStepNamed(text: string): void {
        const title = text.trim();
        if (!title)
            return;
        sheet.steps = sheet.steps.concat([{ id: "st_" + Date.now().toString(36) + sheet.steps.length, title: title, taskId: "", eventKey: null, due: "" }]);
    }

    function linkStep(step): void {
        const task = sheet.dash.task(step.taskId);
        const ref = task ? { type: "task", id: task.id } : null;
        sheet.host.openLinkPicker({
            source: ref, sourceTitle: task?.content || step.title,
            draftSpace: sheet.spaceId, draftLinks: step.pendingLinks ?? [],
            draftDue: step.due ? Logic.parseDateKey(step.due) : null,
            acceptDraft: refs => {
                sheet.steps = sheet.steps.map(item => item.id === step.id
                    ? Object.assign({}, item, { pendingLinks: (item.pendingLinks ?? []).concat(refs) }) : item);
            }
        });
    }

    function moveStep(index: int, step: int): void {
        const list = sheet.steps.slice();
        const target = index + step;
        if (target < 0 || target >= list.length)
            return;
        const [item] = list.splice(index, 1);
        list.splice(target, 0, item);
        sheet.steps = list;
    }

    function removeStep(index: int): void {
        const list = sheet.steps.slice();
        list.splice(index, 1);
        sheet.steps = list;
    }

    function milestone(eventKey): var {
        return {
            kind: sheet.kind,
            title: sheet.kind === "none" ? "" : sheet.goalTitle.trim() || DashboardFormat.milestoneKind(sheet.kind),
            at: sheet.kind !== "none" && sheet.at ? sheet.at.toISOString() : "",
            location: sheet.location.trim(),
            durationMin: sheet.goalMinutes,
            eventKey: eventKey
        };
    }

    function split(text: string): var {
        return text.split(",").map(part => part.trim()).filter(part => part.length > 0);
    }

    function eventFields(uid: string, title: string, start, minutes: int, links): var {
        const end = new Date(start.getTime() + minutes * 60000);
        return {
            uid: uid,
            summary: title,
            start: CalendarService.localIso(start, Qt.formatTime(start, "hh:mm")),
            end: CalendarService.localIso(end, Qt.formatTime(end, "hh:mm")),
            allDay: false,
            location: sheet.location.trim(),
            links: links
        };
    }

    // Tasks (and reviews) for steps that have none yet. Returns what it made.
    function materializeSteps(space, steps): var {
        const made = { tasks: [], events: [] };
        const fresh = steps.filter(step => !step.taskId);
        const end = sheet.lastReviewDay && Logic.dayDiff(sheet.dash.today, sheet.lastReviewDay) >= 0 ? sheet.lastReviewDay : Logic.addDays(sheet.dash.today, Math.max(0, fresh.length - 1));
        const dues = Logic.distributeDue(fresh.length, sheet.dash.today, end);
        fresh.forEach((step, i) => {
            step.due = step.due || (sheet.reviews ? dues[i] : "");
            step.taskId = sheet.dash.createTask({ content: step.title, due: step.due || null, spaceId: space.id, status: "todo" });
            if (step.taskId)
                made.tasks.push(step.taskId);
            if (sheet.reviews && CalendarService.canCreate) {
                const key = sheet.dash.scheduleReview(space, Translation.tr("Review · %1").arg(step.title), step.taskId, Logic.parseDateKey(step.due), null);
                if (key) {
                    step.eventKey = key;
                    made.events.push(StudyService.parseEventId(key).uid);
                }
            }
        });
        for (const step of steps) {
            if (!step.taskId)
                continue;
            for (const ref of step.pendingLinks ?? []) {
                if (ref.label)
                    StudyService.setLinkLabel(ref, ref.label);
                StudyService.link({ type: "task", id: step.taskId }, ref);
            }
        }
        return made;
    }

    function save(): void {
        const name = sheet.name.trim();
        if (!name) {
            nameInput.forceActiveFocus();
            return;
        }
        if (sheet.kind !== "none" && !sheet.at) {
            sheet.error = Translation.tr("Pick the %1").arg(sheet.dateCaption.toLowerCase());
            return;
        }
        if (sheet.calendarGoal && sheet.kind !== "none" && (sheet.goalMinutes < 1 || sheet.goalMinutes > 1440)) {
            sheet.error = Translation.tr("Duration (minutes)") + " · 1–1440";
            return;
        }
        sheet.error = "";
        sheet.addStepNamed(stepInput.text);
        stepInput.clear();
        const common = {
            name: name,
            icon: sheet.icon,
            shape: sheet.shapeName,
            folder: sheet.folder.trim(),
            notebookId: sheet.notebookId,
            emailRule: { senders: sheet.split(sheet.senders), subjectContains: sheet.split(sheet.subjects) },
            hoursGoal: Math.max(0, sheet.hoursGoal),
            reviewsInCalendar: sheet.reviews
        };
        if (sheet.creating)
            sheet.createSpace(common);
        else
            sheet.updateSpace(common);
    }

    function createSpace(common): void {
        const id = StudyService.createSpace(Object.assign({}, common, { milestone: sheet.milestone(null), steps: [] }));
        const space = StudyService.spaceById(id) ?? { id: id, name: common.name, steps: [] };
        const made = { tasks: [], events: [] };
        let milestoneKey = null;
        if (sheet.calendarGoal && sheet.kind !== "none" && sheet.at && CalendarService.canCreate) {
            const uid = CalendarService.newEventUid();
            const title = sheet.milestone(null).title + " · " + common.name;
            if (CalendarService.createEventFields(CalendarService.defaultCalendar, sheet.eventFields(uid, title, sheet.at, sheet.goalMinutes, [{ type: "space", id: id }]), reply => {
                if (!reply?.ok)
                    sheet.host.toast(reply?.error || Translation.tr("Could not create the event"), null, "error");
            })) {
                milestoneKey = "uid:" + uid;
                made.events.push(uid);
                StudyService.link({ type: "event", id: milestoneKey }, { type: "space", id: id });
            }
        }
        const steps = sheet.steps.map(step => Object.assign({}, step));
        const stepsMade = sheet.materializeSteps(space, steps);
        made.tasks.push(...stepsMade.tasks);
        made.events.push(...stepsMade.events);
        StudyService.updateSpace(id, { milestone: sheet.milestone(milestoneKey), steps: steps });
        CalendarService.notifyShellReload();
        sheet.host.closeSheet();
        sheet.host.nav.open("space", { spaceId: id });
        const text = made.events.length > 0 ? Translation.tr("Space created · %1").arg(DashboardFormat.plural(made.events.length, "%1 event in the calendar", "%1 events in the calendar"))
            : Translation.tr("Space created");
        sheet.host.toast(text, () => {
            made.events.forEach(uid => CalendarService.removeEventByUid(uid));
            made.tasks.forEach(taskId => sheet.dash.deleteTask(taskId));
            StudyService.deleteSpace(id);
            sheet.host.nav.reset("overview", {});
        }, "auto_stories");
    }

    function updateSpace(common): void {
        const space = sheet.existing;
        let key = space.milestone.eventKey;
        const parsed = key ? StudyService.parseEventId(key) : null;
        const event = parsed ? LinkResolver.eventFor(key) : null;
        if (sheet.calendarGoal && sheet.kind !== "none" && sheet.at) {
            const fields = sheet.eventFields(parsed?.uid ?? CalendarService.newEventUid(), sheet.milestone(null).title + " · " + common.name, sheet.at, sheet.goalMinutes, [{ type: "space", id: space.id }]);
            if (event) {
                delete fields.uid;
                CalendarService.saveEventFields(event, fields, "all", () => CalendarService.notifyShellReload());
            } else if (!parsed && CalendarService.canCreate && CalendarService.createEventFields(CalendarService.defaultCalendar, fields, null)) {
                key = "uid:" + fields.uid;
                StudyService.link({ type: "event", id: key }, { type: "space", id: space.id });
            }
        }
        const steps = sheet.steps.map(step => Object.assign({}, step));
        for (const step of steps)
            if (step.taskId && step.dueChanged)
                sheet.dash.updateTask(step.taskId, { due: step.due });
        sheet.materializeSteps(space, steps);
        StudyService.updateSpace(space.id, Object.assign({}, common, { milestone: sheet.milestone(key), steps: steps }));
        sheet.host.toast(Translation.tr("Space saved"), null, "check");
        sheet.host.closeSheet();
    }

    function archive(): void {
        if (SpacesService.session?.spaceId === sheet.spaceId) {
            sheet.host.openSheet("session", { spaceId: sheet.spaceId });
            return;
        }
        StudyService.updateSpace(sheet.spaceId, { archived: true });
        sheet.host.closeSheet();
        sheet.host.nav.reset("overview", {});
        const id = sheet.spaceId;
        sheet.host.toast(Translation.tr("Space archived"), () => StudyService.updateSpace(id, { archived: false }), "archive");
    }

    shape: MaterialShape.Shape.Cookie12Sided
    symbol: sheet.creating ? "auto_stories" : sheet.icon
    title: sheet.creating ? Translation.tr("New space") : Translation.tr("Edit space")
    subtitle: Translation.tr("Groups events, tasks, notes and files")
    onCloseRequested: sheet.host.closeSheet()

    // NAME, with the icon and shape.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: Math.max(64, nameColumn.implicitHeight + 16)
        radius: DashboardStyle.radiusField
        color: DashboardStyle.hst

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 12

            ShapeIcon {
                size: 44
                shape: DashboardStyle.shapeByName(sheet.shapeName, MaterialShape.Shape.Cookie7Sided)
                color: DashboardStyle.pc
                symbol: sheet.icon
                iconSize: 22
                iconColor: DashboardStyle.onpc
                morphable: true
            }

            ColumnLayout {
                id: nameColumn
                Layout.fillWidth: true
                spacing: 0

                DText {
                    text: Translation.tr("Name").toUpperCase()
                    size: DashboardStyle.captionSize
                    weight: DashboardStyle.weightBold
                    tracking: 0.2
                    color: DashboardStyle.sub
                }

                TextInput {

                    HoverHandler {

                        cursorShape: Qt.IBeamCursor

                    }
                    id: nameInput
                    Layout.fillWidth: true
                    color: DashboardStyle.tx
                    font.family: Appearance.font.family.main
                    font.pixelSize: 16
                    font.variableAxes: ({ "wght": DashboardStyle.weightBold, "wdth": 100 })
                    selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                    clip: true
                    text: sheet.name
                    onTextEdited: sheet.name = text
                    Accessible.role: Accessible.EditableText
                    Accessible.name: Translation.tr("Name")

                    DText {
                        anchors.fill: parent
                        visible: nameInput.text.length === 0
                        text: Translation.tr("Product launch, home, travel…")
                        size: 16
                        weight: DashboardStyle.weightMedium
                        color: DashboardStyle.sub
                    }
                }
            }

            IconButton {
                symbol: "palette"
                bg: sheet.showIcons ? DashboardStyle.sc : DashboardStyle.l1
                tooltip: Translation.tr("Change icon and shape")
                onClicked: sheet.showIcons = !sheet.showIcons
            }
        }
    }

    // Icon and shape grid.
    Rectangle {
        Layout.fillWidth: true
        visible: sheet.showIcons
        implicitHeight: pickerColumn.implicitHeight + 20
        radius: DashboardStyle.radiusField
        color: DashboardStyle.hst

        ColumnLayout {
            id: pickerColumn
            anchors.fill: parent
            anchors.margins: 10
            spacing: 10

            Grid {
                Layout.alignment: Qt.AlignHCenter
                columns: 8
                spacing: 4

                Repeater {
                    model: sheet.icons

                    IconButton {
                        required property string modelData
                        size: 40
                        iconSize: 20
                        symbol: modelData
                        bg: sheet.icon === modelData ? DashboardStyle.pc : "transparent"
                        fg: sheet.icon === modelData ? DashboardStyle.onpc : DashboardStyle.tx
                        tooltip: modelData
                        onClicked: sheet.icon = modelData
                    }
                }
            }

            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: 6

                Repeater {
                    model: sheet.shapes

                    RippleButton {
                        id: shapeButton
                        required property string modelData
                        implicitWidth: 36
                        implicitHeight: 36
                        buttonRadius: 18
                        colBackground: sheet.shapeName === shapeButton.modelData ? DashboardStyle.sc : "transparent"
                        Accessible.name: shapeButton.modelData
                        onClicked: sheet.shapeName = shapeButton.modelData

                        // The content lays itself out over the whole control (Button pads 8 px by default).
                        padding: 0
                        contentItem: Item {
                            MaterialShape {
                                anchors.centerIn: parent
                                implicitSize: 26
                                width: 26
                                height: 26
                                shape: DashboardStyle.shapeByName(shapeButton.modelData, MaterialShape.Shape.Circle)
                                color: sheet.shapeName === shapeButton.modelData ? DashboardStyle.p : DashboardStyle.sub
                            }
                        }
                    }
                }
            }
        }
    }

    // GOAL.
    SectionCaption {
        caption: Translation.tr("Goal")
    }

    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { id: "custom", label: Translation.tr("Custom") },
                { id: "exam", label: Translation.tr("Exam") },
                { id: "seminar", label: Translation.tr("Seminar") },
                { id: "deadline", label: Translation.tr("Deadline") },
                { id: "none", label: Translation.tr("None") }
            ]

            FilterChip {
                required property var modelData
                label: modelData.label
                symbol: sheet.kind === modelData.id ? "check" : ""
                selected: sheet.kind === modelData.id
                chipHeight: 36
                fontSize: 13
                onClicked: { sheet.kind = modelData.id; sheet.goalTitle = "" }
            }
        }
    }

    SheetTextField {
        Layout.fillWidth: true
        visible: sheet.kind !== "none"
        caption: Translation.tr("Goal title")
        placeholder: DashboardFormat.milestoneKind(sheet.kind)
        text: sheet.goalTitle
        onEdited: text => sheet.goalTitle = text
    }

    RowLayout {
        Layout.fillWidth: true
        visible: sheet.kind !== "none"
        spacing: 8

        SheetField {
            Layout.fillWidth: true
            Layout.preferredWidth: 1.4
            caption: sheet.dateCaption
            value: sheet.at ? DashboardFormat.capitalize(DashboardFormat.weekdayShort(sheet.at)) + ", " + DashboardFormat.dayMonth(sheet.at) + " · " + DashboardFormat.time(sheet.at) : Translation.tr("Pick a date")
            valueColor: sheet.at ? DashboardStyle.tx : DashboardStyle.sub
            onClicked: sheet.pickDate()
        }

        SheetTextField {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            caption: Translation.tr("Place")
            placeholder: Translation.tr("Room")
            text: sheet.location
            onEdited: text => sheet.location = text
        }
    }

    DText {
        Layout.fillWidth: true
        visible: sheet.error.length > 0
        text: sheet.error
        size: 13
        color: DashboardStyle.er
    }

    AutomationRow {
        Layout.fillWidth: true
        visible: sheet.kind !== "none" && !sheet.existing?.milestone.eventKey
        caption: Translation.tr("Create milestone event")
        value: Translation.tr("Show this goal in Calendar")
        symbol: "event"
        active: sheet.calendarGoal
        onSwitched: on => sheet.calendarGoal = on
    }

    SheetTextField {
        Layout.fillWidth: true
        visible: sheet.calendarGoal && sheet.kind !== "none"
        caption: Translation.tr("Duration (minutes)")
        input.validator: IntValidator { bottom: 1; top: 1440 }
        text: String(sheet.goalMinutes)
        onEdited: text => sheet.goalMinutes = Number(text)
    }

    // Steps.
    SectionCaption {
        caption: Translation.tr("Steps")
        count: String(sheet.steps.length)
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: sheet.steps

            Rectangle {
                id: stepRow
                required property var modelData
                required property int index
                readonly property real topR: stepRow.index === 0 ? 12 : 4
                readonly property real bottomR: stepRow.index === sheet.steps.length - 1 ? 12 : 4
                Layout.fillWidth: true
                implicitHeight: 86
                topLeftRadius: stepRow.topR
                topRightRadius: stepRow.topR
                bottomLeftRadius: stepRow.bottomR
                bottomRightRadius: stepRow.bottomR
                color: DashboardStyle.hst

                HoverHandler {
                    id: stepHover
                }

                RowLayout {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 10
                    anchors.rightMargin: 4
                    spacing: 4

                    MaterialSymbol {
                        text: "drag_indicator"
                        iconSize: 20
                        color: DashboardStyle.sub
                    }

                    DText {
                        Layout.fillWidth: true
                        text: sheet.dash.task(stepRow.modelData.taskId)?.content ?? stepRow.modelData.title
                        size: 15
                        weight: DashboardStyle.weightSemi
                    }

                    IconButton {
                        visible: stepHover.hovered && stepRow.index > 0
                        size: 32
                        iconSize: 18
                        symbol: "arrow_upward"
                        tooltip: Translation.tr("Move up")
                        onClicked: sheet.moveStep(stepRow.index, -1)
                    }

                    IconButton {
                        visible: stepHover.hovered && stepRow.index < sheet.steps.length - 1
                        size: 32
                        iconSize: 18
                        symbol: "arrow_downward"
                        tooltip: Translation.tr("Move down")
                        onClicked: sheet.moveStep(stepRow.index, 1)
                    }

                    IconButton {
                        size: 40
                        iconSize: 20
                        symbol: "close"
                        fg: DashboardStyle.sub
                        tooltip: Translation.tr("Remove %1").arg(stepRow.modelData.title)
                        onClicked: sheet.removeStep(stepRow.index)
                    }
                }

                RowLayout {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 6
                    spacing: 6

                    DButton {
                        implicitHeight: 34
                        fontSize: 13
                        variant: "tonal"
                        symbol: "event"
                        readonly property string due: stepRow.modelData.taskId && !stepRow.modelData.dueChanged
                            ? sheet.dash.task(stepRow.modelData.taskId)?.dueKey ?? "" : stepRow.modelData.due
                        label: due ? DashboardFormat.dayMonth(Logic.parseDateKey(due)) : Translation.tr("Due")
                        onClicked: sheet.host.pickDate(due ? Logic.parseDateKey(due) : sheet.dash.today, Translation.tr("Due date"), day => {
                            const key = Logic.dateKey(day);
                            const step = stepRow.modelData;
                            sheet.steps = sheet.steps.map(item => item.id === step.id ? Object.assign({}, item, { due: key, dueChanged: true }) : item);
                        })
                    }

                    DButton {
                        implicitHeight: 34
                        fontSize: 13
                        symbol: "add_link"
                        label: Translation.tr("Links") + " · " + ((stepRow.modelData.pendingLinks?.length ?? 0)
                            + (stepRow.modelData.taskId ? StudyService.linksOf({ type: "task", id: stepRow.modelData.taskId }).filter(ref => ref.type !== "space").length : 0))
                        onClicked: sheet.linkStep(stepRow.modelData)
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: sheet.steps.length > 0 ? 4 : 0
            implicitHeight: 40
            radius: 20
            color: stepInput.activeFocus ? DashboardStyle.hst : "transparent"

            DashedBorder {
                anchors.fill: parent
                visible: !stepInput.activeFocus
                radius: parent.radius
                borderWidth: 1.5
                color: DashboardStyle.ol
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                spacing: 8

                MaterialSymbol {
                    text: "add"
                    iconSize: 20
                    color: DashboardStyle.p
                }

                TextInput {

                    HoverHandler {

                        cursorShape: Qt.IBeamCursor

                    }
                    id: stepInput
                    Layout.fillWidth: true
                    color: DashboardStyle.tx
                    font.family: Appearance.font.family.main
                    font.pixelSize: 15
                    font.variableAxes: ({ "wght": DashboardStyle.weightSemi, "wdth": 100 })
                    selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                    clip: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: Translation.tr("Add step")
                    onEditingFinished: {
                        sheet.addStepNamed(stepInput.text);
                        stepInput.clear();
                    }
                    Keys.onReturnPressed: {
                        sheet.addStepNamed(stepInput.text);
                        stepInput.text = "";
                    }

                    DText {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: stepInput.text.length === 0
                        text: Translation.tr("Add step")
                        size: 15
                        weight: DashboardStyle.weightSemi
                        color: DashboardStyle.p
                    }
                }
            }
        }
    }

    AutomationRow {
        Layout.fillWidth: true
        visible: sheet.steps.some(step => !step.taskId)
        caption: Translation.tr("Reviews in the calendar")
        value: sheet.lastReviewDay ? Translation.tr("1 review per step until %1").arg(DashboardFormat.dayMonth(sheet.lastReviewDay)) : Translation.tr("1 review per step")
        symbol: "event_repeat"
        active: sheet.reviews
        onSwitched: on => sheet.reviews = on
    }

    SheetField {
        id: notebookField
        Layout.fillWidth: true
        caption: Translation.tr("Notes notebook")
        value: NotesService.notebooks.find(b => b.id === sheet.notebookId)?.title || Translation.tr("Linked notes only")
        Component.onCompleted: NotesService.activate()
        onClicked: sheet.host.menu.openAtItem(notebookField, [
            [{ icon: "link", label: Translation.tr("Linked notes only"), onClick: () => sheet.notebookId = "" }],
            NotesService.notebooks.map(b => ({ icon: "book", label: b.title, onClick: () => sheet.notebookId = b.id }))
        ], { width: 240 })
    }

    // More: folder, email rule, hours goal.
    DButton {
        Layout.fillWidth: true
        variant: "custom"
        bg: "transparent"
        fg: DashboardStyle.sub
        symbol: sheet.showMore ? "expand_less" : "expand_more"
        label: Translation.tr("More")
        onClicked: sheet.showMore = !sheet.showMore
    }

    SheetField {
        Layout.fillWidth: true
        visible: sheet.showMore
        caption: Translation.tr("Space folder")
        value: sheet.folder || Translation.tr("Choose a folder")
        valueColor: sheet.folder ? DashboardStyle.tx : DashboardStyle.sub
        onClicked: sheet.host.filePicker.pickFolder(Translation.tr("Choose the space folder"), sheet.folder, path => sheet.folder = path)
    }

    SheetTextField {
        Layout.fillWidth: true
        visible: sheet.showMore
        caption: Translation.tr("Emails from")
        placeholder: "team@example.com"
        text: sheet.senders
        onEdited: text => sheet.senders = text
    }

    SheetTextField {
        Layout.fillWidth: true
        visible: sheet.showMore
        caption: Translation.tr("Subject contains")
        placeholder: Translation.tr("Project, team…")
        text: sheet.subjects
        onEdited: text => sheet.subjects = text
    }

    SheetTextField {
        Layout.fillWidth: true
        visible: sheet.showMore
        caption: Translation.tr("Planned hours goal")
        placeholder: "15"
        text: sheet.hoursGoal > 0 ? String(sheet.hoursGoal) : ""
        input.inputMethodHints: Qt.ImhDigitsOnly
        input.validator: IntValidator { bottom: 0; top: 999 }
        onEdited: text => sheet.hoursGoal = parseInt(text) || 0
    }


    footer: [
        SheetFooter {
            width: parent.width
            destructive: !sheet.creating
            confirmText: Translation.tr("Confirm archive")
            secondaryText: sheet.creating ? Translation.tr("Cancel") : Translation.tr("Archive")
            secondarySymbol: sheet.creating ? "" : "archive"
            primaryText: sheet.creating ? Translation.tr("Create space") : Translation.tr("Save")
            primarySymbol: sheet.creating ? "add" : "check"
            primaryEnabled: sheet.name.trim().length > 0
            onSecondaryClicked: sheet.creating ? sheet.host.closeSheet() : sheet.archive()
            onPrimaryClicked: sheet.save()
        }
    ]
}
