pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard.components as Dash

Item {
    id: root
    required property var note
    required property var blocks
    required property string selectedText
    signal dismissed()
    readonly property var ref: ({ type: "note", id: root.note?.id ?? "" })
    readonly property var links: StudyService.linksOf(root.ref)
    readonly property var spaces: SpacesService.spacesFor(root.ref)
    property string query: ""
    property string message: ""
    readonly property var choices: {
        const list = SpacesService.choices(false);
        const term = root.query.toLowerCase().trim();
        return list.filter(c => !StudyService.hasLink(root.ref, c.ref) && c.title.toLowerCase().includes(term)).slice(0, 12);
    }
    Component.onCompleted: CalendarService.activate()

    function createTask(text) {
        const id = Todo.addItemFull({ content: text.trim(), done: false });
        if (!id) {
            root.message = Translation.tr("Could not create task");
            return;
        }
        const task = { type: "task", id };
        StudyService.link(root.ref, task);
        if (root.spaces.length) {
            StudyService.setTaskMeta(id, { spaceId: root.spaces[0].id, status: "todo" });
            for (const space of root.spaces)
                StudyService.link(task, { type: "space", id: space.id });
        }
        root.message = Translation.tr("Task created");
    }

    MouseArea { anchors.fill: parent; onClicked: root.dismissed() }
    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        width: Math.min(380, parent.width)
        height: Math.min(parent.height, body.implicitHeight + 32)
        color: Appearance.colors.colLayer1
        radius: 24
        MouseArea { anchors.fill: parent }
        StyledFlickable {
            anchors.fill: parent
            anchors.margins: 16
            contentWidth: width
            contentHeight: body.implicitHeight
            clip: true
            ColumnLayout {
                id: body
                width: parent.width
                spacing: 6
                RowLayout {
                    Dash.DText { Layout.fillWidth: true; text: Translation.tr("Spaces"); weight: 650 }
                    NotesIconButton { symbol: "close"; tooltipText: Translation.tr("Close"); onTriggered: root.dismissed() }
                }
                Repeater {
                    model: SpacesService.spaces
                    RowLayout {
                        required property var modelData
                        readonly property var ref: ({ type: "space", id: modelData.id })
                        readonly property bool linked: StudyService.hasLink(root.ref, ref)
                        Dash.DButton {
                            constrainLabel: true
                            Layout.fillWidth: true
                            label: parent.modelData.name
                            symbol: parent.linked ? "check" : "add_link"
                            variant: parent.linked ? "tonal" : "dashed"
                            onClicked: parent.linked ? StudyService.unlink(root.ref, parent.ref) : StudyService.link(root.ref, parent.ref)
                        }
                        NotesIconButton {
                            symbol: "arrow_outward"
                            tooltipText: Translation.tr("Open space")
                            onTriggered: SpacesService.openSpace(parent.modelData.id)
                        }
                    }
                }
                Dash.DButton {
                    constrainLabel: true
                    Layout.fillWidth: true
                    symbol: "timer"
                    label: Translation.tr("Focus") + " · " + Math.round(TimerService.focusTime / 60) + " min"
                    enabled: !TimerService.pomodoroRunning && !TimerService.focusSessionActive
                    onClicked: {
                        TimerService.startFocusSession(root.note.title, TimerService.focusTime, TimerService.breakTime, 1, root.ref);
                        root.dismissed();
                    }
                }
                Dash.DButton {
                    constrainLabel: true
                    Layout.fillWidth: true
                    symbol: "add_task"
                    label: Translation.tr("Task from selection")
                    visible: !!root.selectedText.trim()
                    onClicked: root.createTask(root.selectedText)
                }
                Repeater {
                    model: root.blocks.filter(b => b.style === "checkbox" && !b.checked && b.text?.trim())
                    Dash.DButton {
                        constrainLabel: true
                        required property var modelData
                        Layout.fillWidth: true
                        symbol: "add_task"
                        label: modelData.text
                        enabled: !root.links.some(r => r.type === "task" && Todo.itemById(r.id)?.content === modelData.text.trim())
                        onClicked: root.createTask(modelData.text)
                    }
                }
                Dash.DText { visible: !!text; text: root.message }
                Repeater {
                    model: root.links.filter(r => ["task", "event", "file", "folder", "note"].includes(r.type))
                    RowLayout {
                        required property var modelData
                        readonly property var entry: SpacesService.describe(modelData)
                        Dash.DButton {
                            constrainLabel: true
                            Layout.fillWidth: true
                            label: parent.entry.title
                            symbol: parent.entry.icon
                            onClicked: SpacesService.openItem(parent.modelData)
                        }
                        NotesIconButton {
                            symbol: "link_off"
                            tooltipText: Translation.tr("Remove link")
                            onTriggered: StudyService.unlink(root.ref, parent.modelData)
                        }
                    }
                }
                Dash.SheetTextField {
                    Layout.fillWidth: true
                    caption: Translation.tr("Link task, step or event")
                    placeholder: Translation.tr("Search")
                    onEdited: text => root.query = text
                }
                Repeater {
                    model: root.choices
                    Dash.DButton {
                        constrainLabel: true
                        required property var modelData
                        Layout.fillWidth: true
                        label: modelData.title
                        symbol: modelData.icon
                        variant: "dashed"
                        onClicked: StudyService.link(root.ref, modelData.ref)
                    }
                }
            }
        }
    }
}
