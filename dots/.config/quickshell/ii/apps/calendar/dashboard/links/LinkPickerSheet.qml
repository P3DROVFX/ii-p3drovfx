pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components
import "LinkTypes.js" as Types
import "../DashboardLogic.js" as Logic

/**
 * "Link item": search events, notes, files, emails, reminders, tasks and
 * folders and link the chosen ones to `source`. With `mode: "search"` (the
 * top bar) there is no source: rows open their item instead.
 *
 * Local results are available immediately. Gmail suggestions arrive asynchronously.
 */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "link"
    property var source: null
    property var acceptDraft: null
    property var draftLinks: []
    property string draftSpace: ""
    property var draftDue: null
    property string sourceTitle: ""
    property string typeFilter: "all"
    property string query: ""

    readonly property bool searching: sheet.mode === "search"
    readonly property string sourceKey: sheet.source ? StudyService.keyOf(sheet.source) : ""
    property var selected: ({})        // key → ref
    readonly property int selectedCount: Object.keys(sheet.selected).length

    // The task's (or space's) space and due date drive the suggestions.
    readonly property string spaceId: {
        if (!sheet.source)
            return sheet.draftSpace;
        if (sheet.source.type === "space")
            return sheet.source.id;
        if (sheet.source.type === "task")
            return sheet.host.dash.task(sheet.source.id)?.spaceId ?? sheet.draftSpace;
        const space = StudyService.linksOfType(sheet.source, "space")[0];
        return space?.id ?? "";
    }
    readonly property var space: sheet.spaceId ? StudyService.spaceById(sheet.spaceId) : null
    readonly property var anchorDate: {
        if (sheet.source?.type !== "task")
            return sheet.draftDue;
        const item = Todo.itemById(sheet.source.id);
        return item ? Todo.dueOf(item) : null;
    }
    readonly property var linked: {
        void StudyService.revision;
        const out = {};
        for (const ref of sheet.draftLinks) out[StudyService.keyOf(ref)] = true;
        if (sheet.source?.type === "space")
            for (const task of sheet.host.dash.spaceTasks(sheet.source.id))
                out["task:" + task.id] = true;
        if (sheet.source)
            for (const ref of StudyService.linksOf(sheet.source))
                out[StudyService.keyOf(ref)] = true;
        return out;
    }

    property string debounced: ""
    onQueryChanged: debounce.restart()
    onTypeFilterChanged: debounce.restart()
    Component.onCompleted: {
        NotesService.activate();
        sheet.debounced = sheet.query.trim();
        if (sheet.typeFilter.length === 0)
            sheet.typeFilter = "all";
        debounce.restart();
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    Timer {
        id: debounce
        interval: 200
        onTriggered: {
            sheet.debounced = sheet.query.trim();
            fileSearch.restartSearch();
            mailSearch.restartSearch();
        }
    }

    function handleEscape(): bool {
        if (sheet.query.length > 0 && !sheet.searching) {
            sheet.query = "";
            return true;
        }
        return false;
    }

    function matches(text: string): bool {
        const fold = value => String(value ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
        return !sheet.debounced || fold(text).includes(fold(sheet.debounced));
    }

    function wants(type: string): bool {
        if (sheet.typeFilter === "all")
            return true;
        if (sheet.typeFilter === "file")
            return type === "file" || type === "folder";
        return sheet.typeFilter === type;
    }

    function toggle(ref): void {
        const key = StudyService.keyOf(ref);
        const next = Object.assign({}, sheet.selected);
        if (next[key])
            delete next[key];
        else
            next[key] = ref;
        sheet.selected = next;
    }

    function confirm(): void {
        if (sheet.acceptDraft) {
            sheet.acceptDraft(Object.values(sheet.selected));
            sheet.host.closeLinkPicker();
            return;
        }
        if (!sheet.source)
            return;
        let count = 0;
        for (const key in sheet.selected) {
            const ref = sheet.selected[key];
            if (ref.label)
                StudyService.setLinkLabel(ref, ref.label);
            if (StudyService.link(sheet.source, { type: ref.type, id: ref.id })) {
                if (sheet.source.type === "space" && ref.type === "task" && !StudyService.taskMeta[ref.id]?.spaceId)
                    StudyService.setTaskMeta(ref.id, { spaceId: sheet.source.id });
                count++;
            }
        }
        if (count > 0)
            sheet.host.toast(DashboardFormat.plural(count, "%1 item linked", "%1 items linked"), null, "add_link");
        sheet.host.closeLinkPicker();
    }

    // ── Candidates ──────────────────────────────────────────────────────
    readonly property var eventCandidates: {
        void CalendarService.snapshotRevision;
        const dash = sheet.host.dash;
        const seen = new Set();
        const out = [];
        const now = dash.now.getTime();
        const ordered = (CalendarService.visibleEvents ?? []).filter(e => e?.uid && e.startDate && e.endDate)
            .sort((a, b) => {
                const pastA = a.endDate.getTime() < now;
                const pastB = b.endDate.getTime() < now;
                return pastA !== pastB ? (pastA ? 1 : -1) : pastA ? b.startDate - a.startDate : a.startDate - b.startDate;
            });
        for (const event of ordered) {
            if (seen.has(event.uid))
                continue;
            seen.add(event.uid);
            out.push({ type: "event", id: "uid:" + event.uid, title: dash.eventTitle(event),
                date: event.startDate, keywords: [event.summary, event.location, event.calendar, Logic.dateKey(event.startDate)].join(" ") });
        }
        return out;
    }

    readonly property var otherCandidates: {
        void LinkResolver.revision;
        const out = [];
        for (const note of (NotesService.notes ?? []).slice().sort((a,b) => (b.updatedAt ?? b.modified ?? 0) - (a.updatedAt ?? a.modified ?? 0)))
            out.push({ type: "note", id: String(note.id), title: String(note.title || Translation.tr("Untitled note")), modified: note.modified });
        for (const item of (Todo.list ?? []).slice().reverse())
            if (item?.id && (!item.done || sheet.debounced))
                out.push({ type: "task", id: String(item.id), title: String(item.content ?? "") });
        for (const reminder of RemindersService.liveReminders ?? [])
            out.push({ type: "reminder", id: String(reminder.id), title: String(reminder.title ?? reminder.content ?? "") });
        const labels = StudyService.data?.labels ?? {};
        for (const key in labels) {
            if (!key.startsWith("email:"))
                continue;
            out.push({ type: "email", id: key.slice(6), title: String(labels[key] ?? ""), label: String(labels[key] ?? "") });
        }
        return out;
    }

    function usable(ref): bool {
        const key = StudyService.keyOf(ref);
        return key !== sheet.sourceKey && (sheet.searching || !sheet.linked[key]);
    }

    readonly property var results: {
        const groups = {};
        const seen = new Set();
        const limit = sheet.typeFilter !== "all" ? 60 : sheet.debounced ? 12 : 3;
        const source = sheet.space ? { type: "space", id: sheet.space.id } : null;
        const candidates = sheet.eventCandidates.concat(mailSearch.found, sheet.otherCandidates, fileSearch.found);
        for (const item of candidates) {
            if (!sheet.wants(item.type) || !sheet.usable(item))
                continue;
            if (item.type !== "email" && item.type !== "file" && item.type !== "folder"
                    && !sheet.matches(item.title + " " + (item.keywords ?? "")))
                continue;
            if (item.type === "email" && !sheet.matches(item.title) && !mailSearch.found.some(mail => mail.id === item.id))
                continue;
            const key = StudyService.keyOf(item);
            if (seen.has(key))
                continue;
            seen.add(key);
            const same = source && (StudyService.hasLink(source, item) || (item.type === "task" && sheet.host.dash.task(item.id)?.spaceId === source.id));
            const near = item.date && sheet.anchorDate && Math.abs(Logic.dayDiff(sheet.anchorDate, item.date)) <= 1;
            if (!groups[item.type])
                groups[item.type] = [];
            groups[item.type].push(Object.assign({}, item, {
                rank: same ? 2 : near ? 1 : 0, extra: same ? Translation.tr("same space") : item.extra ?? ""
            }));
        }
        const out = [];
        for (const type of ["event", "task", "note", "email", "reminder", "folder", "file"])
            if (groups[type])
                out.push(...groups[type].sort((a,b) => b.rank - a.rank).slice(0, limit));
        return out;
    }

    // Files and folders under the space folder (or home when searching
    // without one), three levels deep, found by name.
    Process {
        id: fileSearch
        property var found: []
        readonly property string root: sheet.space?.folder ? String(sheet.space.folder) : (sheet.debounced.length >= 3 ? Directories.home : "")

        function restartSearch(): void {
            fileSearch.running = false;
            fileSearch.found = [];
            if (fileSearch.root.length === 0 || sheet.debounced.length < 2 || !(sheet.wants("file") || sheet.wants("folder")))
                return;
            fileSearch.command = ["find", fileSearch.root, "-maxdepth", "3", "-not", "-path", "*/.*", "-iname", "*" + sheet.debounced.replace(/[\[\]*?]/g, "") + "*", "-printf", "%y\t%p\n"];
            fileSearch.running = true;
        }

        stdout: StdioCollector {
            onStreamFinished: {
                fileSearch.found = text.split("\n").filter(line => line.length > 2).slice(0, 40).map(line => {
                    const tab = line.indexOf("\t");
                    const path = line.slice(tab + 1);
                    return { type: line.charAt(0) === "d" ? "folder" : "file", id: path, title: Types.baseName(path) };
                });
            }
        }
    }


    // Emails from every Gmail account of the Email app, through its own
    // scripts (Gmail search syntax). With the Emails chip and no query: the
    // latest inbox messages.
    readonly property var mailAccounts: {
        const data = KeyringStorage.keyringData;
        const accounts = (data?.gmail_accounts ?? []).filter(account => account?.refreshToken);
        if (!accounts.length && data?.gmail_refresh_token && data?.gmail_user_email)
            accounts.push({ email: data.gmail_user_email, refreshToken: data.gmail_refresh_token });
        return accounts.map(account => ({ email: String(account.email ?? ""), refreshToken: String(account.refreshToken) }));
    }
    readonly property bool mailRecent: sheet.wants("email") && sheet.debounced.length === 0

    onMailAccountsChanged: debounce.restart()

    Process {
        id: mailSearch
        property var found: []
        property var failed: []
        property string _query: ""

        function restartSearch(): void {
            mailSearch.running = false;
            mailSearch.found = [];
            mailSearch.failed = [];
            if (sheet.mailAccounts.length === 0 || !sheet.wants("email"))
                return;
            if (sheet.debounced.length < 2 && !sheet.mailRecent)
                return;
            mailSearch._query = sheet.debounced;
            mailSearch.command = ["python3", `${Directories.scriptPath}/email/search_accounts.py`, sheet.debounced, "6"];
            mailSearch.stdinEnabled = true;
            mailSearch.running = true;
        }

        onRunningChanged: {
            if (!mailSearch.running)
                return;
            mailSearch.write(JSON.stringify(sheet.mailAccounts) + "\n");
            mailSearch.stdinEnabled = false;
        }

        stdout: StdioCollector {
            onStreamFinished: {
                let data = null;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    return;
                }
                if (mailSearch._query !== sheet.debounced)
                    return;
                mailSearch.failed = data.errors ?? [];
                mailSearch.found = (data.messages ?? []).map(message => {
                    const sender = String(message.from ?? "").replace(/\s*<[^>]*>\s*$/, "").replace(/^"|"$/g, "") || String(message.from ?? "");
                    const title = sender + " — " + String(message.subject ?? "");
                    return { type: "email", id: message.account + "|" + message.id, title: title, label: title,
                        extra: sheet.mailAccounts.length > 1 ? String(message.account ?? "").split("@")[0] : "" };
                });
            }
        }
    }

    // Picked from the system dialogs: shown with the selection.
    readonly property var picked: Object.keys(sheet.selected).map(key => sheet.selected[key])
        .filter(ref => (ref.type === "file" || ref.type === "folder") && !sheet.results.some(item => item.type === ref.type && item.id === ref.id))

    shape: MaterialShape.Shape.Cookie12Sided
    symbol: sheet.searching ? "search" : "add_link"
    title: sheet.searching ? Translation.tr("Search") : Translation.tr("Link item")
    subtitle: sheet.searching ? Translation.tr("Events, notes, files, emails and tasks") : Translation.tr("to “%1”").arg(sheet.sourceTitle)
    showBack: !sheet.searching && sheet.host.sheetKind.length > 0
    onBackRequested: sheet.host.closeLinkPicker()
    onCloseRequested: sheet.searching || sheet.host.sheetKind.length === 0 ? sheet.host.closeLinkPicker() : sheet.host.closeSheet()

    // Search field (in search mode only when the top bar shows an icon).
    Rectangle {
        Layout.fillWidth: true
        visible: !sheet.searching || sheet.host.compactSearch
        implicitHeight: 52
        radius: DashboardStyle.radiusField
        color: DashboardStyle.hst

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 10

            MaterialSymbol {
                text: "search"
                iconSize: 22
                color: DashboardStyle.sub
            }

            TextInput {

                HoverHandler {

                    cursorShape: Qt.IBeamCursor

                }
                id: searchInput
                Layout.fillWidth: true
                color: DashboardStyle.tx
                font.family: Appearance.font.family.main
                font.pixelSize: 16
                font.variableAxes: ({ "wght": DashboardStyle.weightSemi, "wdth": 100 })
                selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                clip: true
                text: sheet.query
                onTextEdited: sheet.query = text
                Accessible.role: Accessible.EditableText
                Accessible.name: Translation.tr("Search item")

                DText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: searchInput.text.length === 0
                    text: Translation.tr("Search item")
                    size: 16
                    weight: DashboardStyle.weightMedium
                    color: DashboardStyle.sub
                }
            }
        }
    }

    // Keep every type visible when the row wraps.
    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { id: "all", label: Translation.tr("All"), icon: "check" },
                { id: "event", label: Translation.tr("Events"), icon: "event" },
                { id: "note", label: Translation.tr("Notes"), icon: "description" },
                { id: "file", label: Translation.tr("Files"), icon: "folder" },
                { id: "email", label: Translation.tr("Emails"), icon: "mail" },
                { id: "task", label: Translation.tr("Tasks"), icon: "task_alt" },
                { id: "reminder", label: Translation.tr("Reminders"), icon: "alarm" },
                { id: "folder", label: Translation.tr("Folders"), icon: "folder_open" }
            ]

            FilterChip {
                required property var modelData
                label: modelData.label
                symbol: sheet.typeFilter === modelData.id ? "check" : modelData.icon
                selected: sheet.typeFilter === modelData.id
                chipHeight: 36
                fontSize: 13
                onClicked: {
                    sheet.typeFilter = modelData.id;
                }
            }
        }

    }

    SectionCaption {
        visible: !sheet.debounced && sheet.results.length > 0
        caption: Translation.tr("Suggested items")
    }

    DButton {
        id: chooseButton
        Layout.fillWidth: true
        visible: !sheet.searching && (sheet.wants("file") || sheet.wants("folder"))
        variant: "dashed"
        dashedColor: DashboardStyle.p
        symbol: "attach_file"
        label: Translation.tr("Choose file or folder…")
        onClicked: sheet.host.menu.openAtItem(chooseButton, [[
            { icon: "draft", label: Translation.tr("File…"), onClick: () => sheet.host.filePicker.pickFile(Translation.tr("Choose a file to link"), sheet.space?.folder ?? "", path => sheet.toggle({ type: "file", id: path })) },
            { icon: "folder", label: Translation.tr("Folder…"), onClick: () => sheet.host.filePicker.pickFolder(Translation.tr("Choose a folder to link"), sheet.space?.folder ?? "", path => sheet.toggle({ type: "folder", id: path })) }
        ]], { width: 200 })
    }

    // Results.
    SectionCaption {
        visible: sheet.debounced.length > 0
        caption: Translation.tr("Results for “%1”").arg(sheet.debounced)
    }

    ResultGroup {
        items: sheet.picked.concat(sheet.results)
    }

    DText {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        visible: mailSearch.running && sheet.wants("email")
        text: Translation.tr("Searching email…")
        size: 13
        color: DashboardStyle.sub
    }

    // Every account refused its sign-in: the Email app has to sign in again.
    RowLayout {
        Layout.fillWidth: true
        visible: !mailSearch.running && sheet.mailAccounts.length > 0 && mailSearch.failed.length >= sheet.mailAccounts.length
        spacing: 8

        DText {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            text: Translation.tr("Email needs you to sign in again")
            size: 13
            color: DashboardStyle.er
            wrapMode: Text.Wrap
        }

        DButton {
            variant: "tonal"
            symbol: "mail"
            label: Translation.tr("Open Email")
            onClicked: LinkOpener.ipc("email", "open", ["inbox"])
        }
    }

    DText {
        Layout.fillWidth: true
        Layout.leftMargin: 6
        visible: (sheet.debounced || !sheet.wants("file") && !sheet.wants("folder")) && sheet.results.length === 0 && !fileSearch.running && !mailSearch.running
        text: !sheet.wants("email") || sheet.mailAccounts.length > 0 ? Translation.tr("Nothing found.") : Translation.tr("Nothing found. Sign in to the Email app to search your email.")
        size: 13
        color: DashboardStyle.sub
        wrapMode: Text.Wrap
    }

    footer: [
        SheetFooter {
            width: parent.width
            visible: !sheet.searching
            secondaryText: Translation.tr("Cancel")
            primaryText: DashboardFormat.plural(sheet.selectedCount, "Link %1 item", "Link %1 items")
            primarySymbol: "add_link"
            primaryEnabled: sheet.selectedCount > 0
            onSecondaryClicked: sheet.host.closeLinkPicker()
            onPrimaryClicked: sheet.confirm()
        }
    ]

    component ResultGroup: ColumnLayout {
        id: group
        property var items: []
        Layout.fillWidth: true
        visible: group.items.length > 0
        spacing: DashboardStyle.groupGap

        Repeater {
            model: group.items

            LinkRow {
                required property var modelData
                required property int index
                readonly property string key: modelData.type + ":" + modelData.id
                Layout.fillWidth: true
                link: ({ type: modelData.type, id: modelData.id })
                override: modelData.type === "email" ? { title: modelData.title || Translation.tr("Email") } : null
                extra: modelData.extra ?? ""
                position: index
                count: group.items.length
                selectable: !sheet.searching
                selected: sheet.selected[key] !== undefined
                onToggleRequested: sheet.toggle(modelData.label ? { type: modelData.type, id: modelData.id, label: modelData.label } : { type: modelData.type, id: modelData.id })
            }
        }
    }
}
