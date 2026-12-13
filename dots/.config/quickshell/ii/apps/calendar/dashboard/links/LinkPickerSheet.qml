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
 * Reads only local data. Email results are the messages the dashboard
 * already knows (linked before, with their stored label): the app keeps no
 * mail cache and the picker never goes to the network.
 */
SheetFrame {
    id: sheet

    property var host: null
    property string mode: "link"
    property var source: null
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
            return "";
        if (sheet.source.type === "space")
            return sheet.source.id;
        if (sheet.source.type === "task")
            return String(StudyService.taskMetaOf(sheet.source.id, false).spaceId ?? "");
        const space = StudyService.linksOfType(sheet.source, "space")[0];
        return space?.id ?? "";
    }
    readonly property var space: sheet.spaceId ? StudyService.spaceById(sheet.spaceId) : null
    readonly property var anchorDate: {
        if (sheet.source?.type !== "task")
            return null;
        const item = Todo.itemById(sheet.source.id);
        return item?.dueDate ? Logic.parseDateKey(String(item.dueDate).slice(0, 10)) : null;
    }
    readonly property var linked: {
        void StudyService.revision;
        const out = {};
        if (sheet.source)
            for (const ref of StudyService.linksOf(sheet.source))
                out[StudyService.keyOf(ref)] = true;
        return out;
    }

    property string debounced: ""
    onQueryChanged: debounce.restart()
    onTypeFilterChanged: mailSearch.restartSearch()
    Component.onCompleted: {
        NotesService.activate();
        sheet.debounced = sheet.query.trim();
        if (sheet.typeFilter.length === 0)
            sheet.typeFilter = "all";
        mailSearch.restartSearch();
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
        const needle = sheet.debounced.toLowerCase();
        return needle.length === 0 || String(text ?? "").toLowerCase().indexOf(needle) >= 0;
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
        if (!sheet.source)
            return;
        let count = 0;
        for (const key in sheet.selected) {
            const ref = sheet.selected[key];
            if (ref.label)
                StudyService.setLinkLabel(ref, ref.label);
            if (StudyService.link(sheet.source, { type: ref.type, id: ref.id }))
                count++;
        }
        if (count > 0)
            sheet.host.toast(DashboardFormat.plural(count, "%1 item linked", "%1 items linked"), null, "add_link");
        sheet.host.closeLinkPicker();
    }

    // ── Candidates ──────────────────────────────────────────────────────
    readonly property var eventCandidates: {
        void CalendarService.snapshotRevision;
        const dash = sheet.host.dash;
        const seen = {};
        const out = [];
        for (const event of dash.eventsBetween(Logic.addDays(dash.today, -14), Logic.addDays(dash.today, 60))) {
            if (!event.uid || seen[event.uid])
                continue;
            seen[event.uid] = true;
            out.push({ type: "event", id: "uid:" + event.uid, title: event.content || event.summary || "", date: event.startDate });
        }
        return out;
    }

    readonly property var otherCandidates: {
        void LinkResolver.revision;
        const out = [];
        for (const note of NotesService.notes ?? [])
            out.push({ type: "note", id: String(note.id), title: String(note.title ?? ""), modified: note.modified });
        for (const item of Todo.list ?? [])
            if (item?.id && !item.done)
                out.push({ type: "task", id: String(item.id), title: String(item.content ?? "") });
        for (const reminder of RemindersService.liveReminders ?? [])
            out.push({ type: "reminder", id: String(reminder.id), title: String(reminder.title ?? "") });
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

    readonly property var suggestions: {
        if (sheet.searching || !sheet.source)
            return [];
        const out = [];
        const inSpace = {};
        if (sheet.space)
            for (const ref of StudyService.linksOf({ type: "space", id: sheet.space.id }))
                inSpace[StudyService.keyOf(ref)] = true;
        const near = sheet.anchorDate;
        for (const item of sheet.eventCandidates) {
            const sameSpace = inSpace["event:" + item.id] === true;
            const close = near && Math.abs(Logic.dayDiff(near, item.date)) <= 1;
            if ((sameSpace || close) && sheet.usable(item) && sheet.wants("event"))
                out.push(Object.assign({ extra: sameSpace ? Translation.tr("same space") : "" }, item));
        }
        for (const item of sheet.otherCandidates)
            if (inSpace[item.type + ":" + item.id] && sheet.usable(item) && sheet.wants(item.type))
                out.push(Object.assign({ extra: Translation.tr("same space") }, item));
        return out.slice(0, 6);
    }

    readonly property var results: {
        if (sheet.debounced.length === 0)
            return [];
        const perType = {};
        const out = [];
        const push = item => {
            perType[item.type] = (perType[item.type] ?? 0) + 1;
            if (perType[item.type] <= 8)
                out.push(item);
        };
        for (const item of sheet.eventCandidates)
            if (sheet.wants("event") && sheet.matches(item.title) && sheet.usable(item))
                push(item);
        for (const item of sheet.otherCandidates)
            if (sheet.wants(item.type) && sheet.matches(item.title) && sheet.usable(item))
                push(item);
        for (const item of fileSearch.found)
            if (sheet.wants(item.type) && sheet.usable(item))
                push(item);
        for (const item of mailSearch.found)
            if (sheet.wants("email") && sheet.usable(item) && !out.some(other => other.type === "email" && other.id === item.id))
                push(item);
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
    readonly property var mailAccounts: (KeyringStorage.keyringData?.gmail_accounts ?? [])
        .filter(account => account?.refreshToken).map(account => ({ email: String(account.email ?? ""), refreshToken: String(account.refreshToken) }))
    readonly property bool mailRecent: sheet.typeFilter === "email" && sheet.debounced.length === 0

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

    // Type chips; the rest live in "More".
    Flow {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { id: "all", label: Translation.tr("All"), icon: "check" },
                { id: "event", label: Translation.tr("Events"), icon: "event" },
                { id: "note", label: Translation.tr("Notes"), icon: "description" },
                { id: "file", label: Translation.tr("Files"), icon: "folder" },
                { id: "email", label: Translation.tr("Emails"), icon: "mail" }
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
                    fileSearch.restartSearch();
                }
            }
        }

        FilterChip {
            id: moreChip
            readonly property var extra: [
                { id: "reminder", label: Translation.tr("Reminders"), icon: "alarm" },
                { id: "task", label: Translation.tr("Tasks"), icon: "task_alt" },
                { id: "folder", label: Translation.tr("Folders"), icon: "folder_open" }
            ]
            readonly property var current: moreChip.extra.find(item => item.id === sheet.typeFilter) ?? null
            label: moreChip.current?.label ?? Translation.tr("More")
            symbol: moreChip.current ? "check" : "expand_more"
            selected: moreChip.current !== null
            chipHeight: 36
            fontSize: 13
            onClicked: sheet.host.menu.openAtItem(moreChip, [moreChip.extra.map(item => ({
                icon: item.icon, label: item.label, checked: item.id === sheet.typeFilter,
                onClick: () => {
                    sheet.typeFilter = item.id;
                    fileSearch.restartSearch();
                }
            }))], { width: 200 })
        }
    }

    // Suggestions.
    SectionCaption {
        visible: sheet.suggestions.length > 0
        caption: Translation.tr("Suggested · same space and time")
    }

    ResultGroup {
        items: sheet.suggestions
    }

    // Results.
    SectionCaption {
        visible: sheet.debounced.length > 0
        caption: Translation.tr("Results for “%1”").arg(sheet.debounced)
    }

    ResultGroup {
        items: sheet.results.concat(sheet.picked)
    }

    SectionCaption {
        visible: sheet.mailRecent && mailSearch.found.length > 0
        caption: Translation.tr("Latest emails")
    }

    ResultGroup {
        items: sheet.mailRecent ? mailSearch.found.filter(item => sheet.usable(item)) : []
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
        visible: sheet.debounced.length > 0 && sheet.results.length === 0 && !fileSearch.running && !mailSearch.running
        text: sheet.mailAccounts.length > 0 ? Translation.tr("Nothing found.") : Translation.tr("Nothing found. Sign in to the Email app to search your email.")
        size: 13
        color: DashboardStyle.sub
        wrapMode: Text.Wrap
    }

    DButton {
        id: chooseButton
        Layout.fillWidth: true
        visible: !sheet.searching
        variant: "dashed"
        dashedColor: DashboardStyle.p
        symbol: "attach_file"
        label: Translation.tr("Choose file or folder…")
        onClicked: sheet.host.menu.openAtItem(chooseButton, [[
            { icon: "draft", label: Translation.tr("File…"), onClick: () => sheet.host.filePicker.pickFile(Translation.tr("Choose a file to link"), sheet.space?.folder ?? "", path => sheet.toggle({ type: "file", id: path })) },
            { icon: "folder", label: Translation.tr("Folder…"), onClick: () => sheet.host.filePicker.pickFolder(Translation.tr("Choose a folder to link"), sheet.space?.folder ?? "", path => sheet.toggle({ type: "folder", id: path })) }
        ]], { width: 200 })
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
