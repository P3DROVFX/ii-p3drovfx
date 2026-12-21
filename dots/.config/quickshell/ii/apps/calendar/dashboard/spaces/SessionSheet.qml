pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "../../../modules/common/functions/SpaceSession.js" as Session

SheetFrame {
    id: sheet
    required property var host
    required property string spaceId
    readonly property var space: StudyService.spaceById(sheet.spaceId)
    readonly property var session: SpacesService.session?.spaceId === sheet.spaceId ? SpacesService.session : null
    readonly property bool ended: !!sheet.session?.end
    readonly property var tasks: sheet.space ? sheet.host.dash.spaceTasks(sheet.spaceId) : []
    readonly property var history: sheet.space?.sessionHistory ?? []
    readonly property var saved: sheet.space?.sessionPreferences ?? {}
    readonly property var notes: SpacesService.notesFor(sheet.space)
    property string files: sheet.saved.files ?? ""
    property string project: sheet.saved.project ?? ""
    property string tabs: (sheet.saved.tabs ?? []).join("\n")
    property var selected: sheet.saved.notes ?? []
    property int workspace: sheet.saved.workspace ?? 0
    property bool pomo: sheet.saved.pomodoro ?? false
    property int minutes: sheet.saved.minutes ?? Math.round(TimerService.focusTime / 60)
    property string profile: sheet.saved.profile ?? "normal"
    property bool dnd: sheet.saved.dnd ?? false
    property bool choosing: false
    property string result: sheet.history.find(h => h.id === sheet.session?.id)?.result ?? ""
    property var workspaces: [
        { id: "ws-projects", name: Translation.tr("Active Projects") },
        { id: "ws-downloads", name: Translation.tr("Downloads Triage") },
        { id: "ws-docs", name: Translation.tr("Documents & Study") }
    ]
    readonly property var profiles: [
        { id: "normal", name: Translation.tr("Keep current settings") },
        { id: "quiet", name: Translation.tr("Mute notification sounds") },
        { id: "noPopups", name: Translation.tr("Hide popups") }
    ]
    readonly property var preferences: ({
        files, project, tabs: Session.urls(sheet.tabs), notes: sheet.selected,
        workspace, profile, dnd, pomodoro: sheet.pomo, minutes
    })
    readonly property bool conflict: sheet.pomo && (TimerService.pomodoroRunning || TimerService.focusSessionActive)
    readonly property string warning: {
        if (sheet.session) return "";
        if (sheet.conflict) return Translation.tr("A Pomodoro is already active.");
        if (sheet.files && !sheet.workspaces.some(w => w.id === sheet.files)) return Translation.tr("Choose an available Files workspace.");
        if (sheet.selected.some(id => !sheet.notes.some(n => n.id === id))) return Translation.tr("Remove unavailable notes before starting.");
        if (!sheet.preferences.tabs.every(Session.validUrl)) return Translation.tr("Use one HTTP or HTTPS address per line.");
        if (!Session.valid(sheet.preferences)) return Translation.tr("Check the session settings.");
        return "";
    }
    readonly property var summary: sheet.session?.completed ? sheet.session : sheet.session ? Session.summary(sheet.session, sheet.tasks,
        sheet.session.end || Math.max(sheet.session.start, sheet.host.dash.now.getTime())) : null

    symbol: sheet.ended ? "summarize" : "center_focus_strong"
    title: sheet.ended ? Translation.tr("Session summary") : sheet.session ? Translation.tr("Session in progress") : Translation.tr("Start session")
    subtitle: sheet.space?.name ?? ""
    onCloseRequested: sheet.host.closeSheet()
    Component.onCompleted: {
        NotesService.activate();
        SpacesService.sessionError = "";
    }
    FileView {
        id: filesState
        path: Directories.appsState + "/filemanager.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const list = JSON.parse(text()).workspaces;
                if (list?.length) sheet.workspaces = list;
            } catch (_) {}
        }
    }
    Connections {
        target: SpacesService
        function onSessionAccepted(action) {
            if (action !== "finishHere" && sheet.host.sheetItem === sheet) sheet.host.closeSheet();
        }
    }
    function savePreferences() {
        StudyService.updateSpace(sheet.spaceId, { sessionPreferences: sheet.preferences });
    }
    function submit() {
        if (sheet.ended) {
            const entry = { id: sheet.summary.id, start: sheet.summary.start, end: sheet.summary.end,
                minutes: sheet.summary.minutes, completed: sheet.summary.completed, result: sheet.result.trim() };
            SpacesService.saveSummary(sheet.spaceId, entry);
        } else if (sheet.session) {
            SpacesService.sessionCommand("finishHere", sheet.session.id);
        } else {
            sheet.savePreferences();
            SpacesService.sessionCommand("start", JSON.stringify({
                spaceId: sheet.spaceId, name: sheet.space.name, preferences: sheet.preferences,
                tasks: sheet.tasks.map(t => t.id),
                done: sheet.tasks.filter(t => t.done).map(t => t.id)
            }));
        }
    }

    component Hint: DText {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        size: 13
        color: DashboardStyle.sub
    }
    component Memo: Rectangle {
        id: box
        property alias text: editor.text
        property string placeholder
        Layout.fillWidth: true
        color: DashboardStyle.hst
        radius: DashboardStyle.radiusField
        implicitHeight: Math.max(92, editor.contentHeight + 28)
        TextEdit {
            id: editor
            anchors.fill: parent
            anchors.margins: 14
            color: DashboardStyle.tx
            font.family: Appearance.font.family.main
            font.pixelSize: 14
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            textFormat: TextEdit.PlainText
            Accessible.name: box.placeholder
            DText {
                width: parent.width
                visible: !editor.text
                text: box.placeholder
                wrapMode: Text.Wrap
                color: DashboardStyle.sub
                size: 14
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: !!sheet.session
        spacing: 12
        DText {
            Layout.fillWidth: true
            weight: 650
            size: 22
            text: (sheet.summary?.minutes ?? 0) + " min · " + Translation.tr("%1 tasks completed").arg(sheet.summary?.completed.length ?? 0)
        }
        Hint {
            text: sheet.summary ? Qt.formatDateTime(new Date(sheet.summary.start), "dd MMM · hh:mm")
                + (sheet.ended ? " – " + Qt.formatTime(new Date(sheet.summary.end), "hh:mm") : "") : ""
        }
        Repeater {
            model: sheet.summary?.completed ?? []
            Hint { required property string modelData; text: "✓  " + modelData }
        }
        Memo {
            enabled: !SpacesService.sessionBusy
            visible: sheet.ended
            placeholder: Translation.tr("What did you accomplish?")
            text: sheet.result
            onTextChanged: sheet.result = text
        }
        Hint {
            visible: !sheet.ended
            text: Translation.tr("Ending restores notifications and leaves your apps open.")
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: !sheet.session
        spacing: 10
        Hint { text: Translation.tr("Choose what opens with this space. Your choices are saved for next time.") }
        AutomationRow {
            Layout.fillWidth: true
            symbol: "timer"
            caption: Translation.tr("Pomodoro")
            value: Translation.tr("End the session with the timer")
            active: sheet.pomo
            onSwitched: on => sheet.pomo = on
        }
        SheetTextField {
            visible: sheet.pomo
            Layout.fillWidth: true
            caption: Translation.tr("Focus minutes") + " · 1–180"
            text: String(sheet.minutes || "")
            input.validator: IntValidator { bottom: 1; top: 180 }
            onEdited: text => sheet.minutes = Number(text)
        }
        AutomationRow {
            Layout.fillWidth: true
            symbol: "do_not_disturb_on"
            caption: Translation.tr("Do not disturb")
            value: Translation.tr("Only during this session")
            active: sheet.dnd
            onSwitched: on => sheet.dnd = on
        }
        SheetField {
            id: profileField
            Layout.fillWidth: true
            visible: !sheet.dnd
            caption: Translation.tr("Notification profile")
            value: sheet.profiles.find(p => p.id === sheet.profile)?.name ?? ""
            onClicked: sheet.host.menu.openAtItem(profileField, [sheet.profiles.map(p => ({
                label: p.name, checked: sheet.profile === p.id, onClick: () => sheet.profile = p.id
            }))], { width: 285 })
        }
        SheetTextField {
            Layout.fillWidth: true
            caption: Translation.tr("Hyprland workspace") + " · 1–100"
            placeholder: Translation.tr("Stay here")
            text: sheet.workspace ? String(sheet.workspace) : ""
            input.validator: IntValidator { bottom: 1; top: 100 }
            onEdited: text => sheet.workspace = Number(text)
        }
        SheetField {
            id: filesField
            Layout.fillWidth: true
            caption: Translation.tr("Files workspace")
            value: sheet.workspaces.find(w => w.id === sheet.files)?.name || Translation.tr("None")
            onClicked: sheet.host.menu.openAtItem(filesField, [
                [{ label: Translation.tr("None"), icon: "block", onClick: () => sheet.files = "" }],
                sheet.workspaces.map(w => ({ label: w.name, icon: w.icon || "folder", checked: w.id === sheet.files, onClick: () => sheet.files = w.id }))
            ], { width: 260 })
        }
        RowLayout {
            SheetField {
                Layout.fillWidth: true
                caption: "VS Code"
                value: sheet.project || Translation.tr("Choose a project folder")
                onClicked: sheet.host.filePicker.pickFolder(Translation.tr("Choose a project folder"), sheet.project || sheet.space?.folder || "", path => sheet.project = path)
            }
            IconButton { visible: !!sheet.project; symbol: "close"; tooltip: Translation.tr("Remove"); onClicked: sheet.project = "" }
        }
        SheetField {
            Layout.fillWidth: true
            caption: Translation.tr("Notes")
            value: sheet.notes.length || sheet.selected.length ? Translation.tr("%1 selected").arg(sheet.selected.length) : Translation.tr("No linked notes")
            onClicked: sheet.choosing = !sheet.choosing
        }
        Repeater {
            model: sheet.choosing ? sheet.notes.concat(sheet.selected.filter(id => !sheet.notes.some(n => n.id === id))
                .map(id => ({ id, title: Translation.tr("Unavailable note") }))) : []
            AutomationRow {
                required property var modelData
                Layout.fillWidth: true
                symbol: "description"
                caption: modelData.title || Translation.tr("Untitled note")
                value: modelData.locked ? Translation.tr("Locked") : Qt.formatDate(new Date(modelData.modified || Date.now()), "dd MMM yyyy")
                active: sheet.selected.includes(modelData.id)
                onSwitched: on => sheet.selected = on ? sheet.selected.concat([modelData.id]) : sheet.selected.filter(id => id !== modelData.id)
            }
        }
        Hint { text: Translation.tr("Browser tabs") }
        Memo {
            placeholder: Translation.tr("One URL per line")
            text: sheet.tabs
            onTextChanged: sheet.tabs = text
        }
        DButton {
            Layout.fillWidth: true
            variant: "dashed"
            label: Translation.tr("Save preferences")
            enabled: Session.valid(sheet.preferences)
            onClicked: { sheet.savePreferences(); sheet.host.closeSheet(); }
        }
        DText { visible: sheet.history.length > 0; text: Translation.tr("History"); weight: 650 }
        Repeater {
            model: sheet.history
            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                Hint { text: Qt.formatDateTime(new Date(parent.modelData.start), "dd MMM yyyy · hh:mm") + " · " + parent.modelData.minutes + " min" }
                DText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: [parent.modelData.result, ...parent.modelData.completed.map(t => "✓ " + t)].filter(Boolean).join("\n")
                    visible: !!text
                }
            }
        }
    }
    Hint { visible: !!text; color: DashboardStyle.er; text: sheet.warning || SpacesService.sessionError }
    footer: [
        SheetFooter {
            width: parent.width
            primaryEnabled: !SpacesService.sessionBusy && (!!sheet.session || (!SpacesService.session && !sheet.conflict && Session.valid(sheet.preferences)
                && !sheet.warning))
            primaryText: sheet.ended ? Translation.tr("Save") : sheet.session ? Translation.tr("End session") : Translation.tr("Start session")
            primarySymbol: sheet.ended ? "check" : sheet.session ? "stop_circle" : "play_arrow"
            onSecondaryClicked: sheet.host.closeSheet()
            onPrimaryClicked: sheet.submit()
        }
    ]
}
