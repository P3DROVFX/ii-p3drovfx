import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components

/// Every process in one quiet list: a line per program, a bar only in the sorted column.
FocusScope {
    id: root
    focus: true
    property bool navigating: false // the arrows moved last, not the pointer
    Component.onDestruction: MonitorProcesses.hold = false
    function focusSearch(): void {
        searchInput.forceActiveFocus(Qt.ShortcutFocusReason);
        searchInput.selectAll();
    }

    readonly property bool sheetOpen: MonitorStore.selected > 0 || MonitorStore.sheet.length > 0
    readonly property string sortCol: MonitorProcesses.sort
    readonly property var metrics: MonitorProcesses.metrics
    readonly property var metricLabels: ({
        cpu: Translation.tr("CPU"),
        mem: Translation.tr("Memory"),
        gpu: Translation.tr("GPU"),
        disk: Translation.tr("Disk"),
        net: Translation.tr("Network")
    })
    readonly property var filters: [
        { id: "all", label: Translation.tr("All") },
        { id: "mine", label: Translation.tr("Yours") },
        { id: "root", label: Translation.tr("Root only") }
    ]

    function metricVisible(k: string): bool {
        if (!root.sheetOpen)
            return true;
        if (k === "cpu" || k === "mem" || k === root.sortCol)
            return true;
        return (root.sortCol === "cpu" || root.sortCol === "mem" || root.sortCol === "name") && k === "gpu";
    }

    readonly property var visibleMetrics: {
        const out = [];
        for (let i = 0; i < root.metrics.length; i++)
            if (root.metricVisible(root.metrics[i]))
                out.push(root.metrics[i]);
        return out;
    }

    readonly property int hotWidth: root.sheetOpen ? 138 : 164
    readonly property int metricWidth: root.sheetOpen ? 108 : 128
    readonly property int colGap: 3
    readonly property int inset: 6 // of the rows in their card
    readonly property real metricsWidth: root.visibleMetrics.reduce((a, k) => a + root.columnWidth(k) + root.colGap, 0)
    function columnWidth(k: string): int {
        return k === root.sortCol ? root.hotWidth : root.metricWidth;
    }
    readonly property var widestUnit: ({ cpu: "%", gpu: "%", mem: "MB", disk: "MB/s", net: "MB/s" })

    // The tree: a step to the right per level, shorter where the names would run out of room.
    readonly property bool tree: MonitorProcesses.branching
    readonly property real nameWidth: root.width - root.metricsWidth - 2 * root.inset - 20
    readonly property real step: root.tree ? Math.max(9, Math.min(26, (root.nameWidth - 280) / Math.max(1, MonitorProcesses.depth))) : 0
    function turn(row: var, unfold: bool): void {
        if (root.tree)
            MonitorProcesses.turn(row.pid, unfold);
        else if (MonitorProcesses.open.includes(row.pid) !== unfold)
            MonitorProcesses.toggleOpen(row.pid);
    }

    /// The program under the pointer or in the panel: its parent and children are marked too.
    property int pointed: 0
    readonly property int focusPid: MonitorStore.selected || root.pointed
    readonly property var relatives: root.focusPid ? MonitorProcesses.relatives(root.focusPid) : ({})
    function arrowFor(col: string): string {
        if (col !== root.sortCol)
            return "";
        return (MonitorProcesses.descending !== (col === "name")) ? "arrow_downward" : "arrow_upward";
    }

    // Keyboard navigation: Up/Down moves selection, Enter opens/toggles, Delete ends, any char searches.
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Down) {
            if (processList.count > 0) {
                const next = Math.min(processList.count - 1, Math.max(0, processList.currentIndex + 1));
                processList.currentIndex = next;
                root.navigating = true;
                processList.positionViewAtIndex(next, ListView.Contain);
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Up) {
            if (processList.count > 0) {
                const prev = Math.max(0, (processList.currentIndex < 0 ? 0 : processList.currentIndex - 1));
                processList.currentIndex = prev;
                root.navigating = true;
                processList.positionViewAtIndex(prev, ListView.Contain);
            }
            event.accepted = true;
            return;
        }
        // Right opens a row, Left closes it or goes to the one it is in.
        if ((event.key === Qt.Key_Right || event.key === Qt.Key_Left) && !searchInput.activeFocus) {
            const list = MonitorProcesses.model, at = processList.currentIndex, row = at >= 0 && at < list.count ? list.get(at) : null;
            const unfold = event.key === Qt.Key_Right;
            if (row && row.unfolds && row.unfolded !== unfold)
                root.turn(row, unfold);
            else if (row && !unfold)
                for (let i = at - 1; i >= 0; i--)
                    if (root.tree ? list.get(i).depth < row.depth : row.child && !list.get(i).child) {
                        processList.currentIndex = i;
                        root.navigating = true;
                        processList.positionViewAtIndex(i, ListView.Contain);
                        break;
                    }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            const idx = processList.currentIndex >= 0 ? processList.currentIndex : 0;
            if (idx < MonitorProcesses.model.count) {
                const row = MonitorProcesses.model.get(idx);
                if (row)
                    MonitorStore.selected = MonitorStore.selected === row.group ? 0 : row.group;
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Delete && !searchInput.activeFocus) {
            let pid = MonitorStore.selected;
            if (!pid && processList.currentIndex >= 0 && processList.currentIndex < MonitorProcesses.model.count)
                pid = MonitorProcesses.model.get(processList.currentIndex).group;
            if (pid > 0) {
                if (MonitorStore.settings.confirm)
                    MonitorStore.selected = pid;
                else
                    MonitorStore.endProcess(pid, false);
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape && searchInput.activeFocus) {
            MonitorProcesses.query = "";
            searchInput.focus = false;
            root.forceActiveFocus();
            event.accepted = true;
            return;
        }
        if (!searchInput.activeFocus && event.text.length > 0 && event.text >= " "
            && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            searchInput.forceActiveFocus();
            MonitorProcesses.query += event.text;
            searchInput.cursorPosition = searchInput.text.length;
            event.accepted = true;
        }
    }

    Connections {
        target: MonitorProcesses
        function onFilterChanged() { root.navigating = false; }
        function onQueryChanged() {
            root.navigating = false;
            processList.currentIndex = -1; // Enter opens the best match
            if (searchInput.text !== MonitorProcesses.query)
                searchInput.text = MonitorProcesses.query;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Top toolbar: filters, search, new task
        RowLayout {
            id: toolbar
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.preferredHeight: 44
            spacing: 4

            Row {
                id: filterRow
                Layout.fillWidth: false
                Layout.fillHeight: false
                spacing: 4

                Repeater {
                    model: root.filters
                    DynCard {
                        required property var modelData
                        readonly property bool on: MonitorProcesses.filter === modelData.id
                        height: 44
                        width: filterLabel.implicitWidth + 32
                        radii: on ? 14 : 22
                        base: on ? MonitorStyle.sc : "transparent"
                        clickable: true
                        label: modelData.label
                        onClicked: MonitorProcesses.filter = modelData.id

                        MText {
                            id: filterLabel
                            anchors.centerIn: parent
                            text: modelData.label
                            size: 15
                            axes: MonitorStyle.axesStrong
                            color: on ? MonitorStyle.onsc : MonitorStyle.sub
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }

            // One row per program, or each process under the one that started it
            DynCard {
                id: treeToggle
                readonly property bool on: MonitorStore.settings.tree
                readonly property bool worded: !root.sheetOpen
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.rightMargin: 4
                height: 44
                implicitWidth: treeToggle.worded ? treeRow.implicitWidth + 32 : 44
                radii: treeToggle.on ? 14 : 22
                base: treeToggle.on ? MonitorStyle.sc : MonitorStyle.l1
                clickable: true
                label: Translation.tr("Tree")
                onClicked: MonitorStore.settings.tree = !treeToggle.on

                Row {
                    id: treeRow
                    anchors.centerIn: parent
                    spacing: 8

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "account_tree"
                        iconSize: 20
                        fill: treeToggle.on ? 1 : 0
                        color: treeToggle.on ? MonitorStyle.onsc : MonitorStyle.sub
                    }
                    MText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: treeToggle.worded
                        text: Translation.tr("Tree")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: treeToggle.on ? MonitorStyle.onsc : MonitorStyle.sub
                    }
                }
            }

            // Search pill
            Rectangle {
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.preferredWidth: Math.max(140, Math.min(260, root.width - filterRow.implicitWidth - newTask.width - treeToggle.implicitWidth - 4 - toolbar.spacing * 5))
                height: 44
                radius: 22
                color: MonitorStyle.l1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 10

                    MaterialSymbol {
                        text: "search"
                        iconSize: 20
                        color: MonitorStyle.sub
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        MText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            visible: searchInput.text.length === 0
                            text: Translation.tr("Name, PID or command")
                            size: 15
                            axes: MonitorStyle.axesText
                            color: MonitorStyle.sub
                        }

                        TextInput {
                            id: searchInput
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: MonitorStyle.tx
                            selectionColor: MonitorStyle.sc
                            selectedTextColor: MonitorStyle.onsc
                            font.family: MonitorStyle.family
                            font.pixelSize: 15
                            clip: true
                            text: MonitorProcesses.query
                            Accessible.name: Translation.tr("Search process")
                            onTextEdited: MonitorProcesses.query = text
                        }
                    }
                }

                HoverHandler {
                    cursorShape: Qt.IBeamCursor
                }
                TapHandler {
                    onTapped: searchInput.forceActiveFocus()
                }
            }

            // New task button
            DynCard {
                id: newTask
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.leftMargin: 4
                height: 44
                width: newTaskRow.implicitWidth + 36
                radii: 22
                base: MonitorStyle.p
                clickable: true
                label: Translation.tr("New task")
                onClicked: MonitorStore.toggleSheet("task")

                Row {
                    id: newTaskRow
                    anchors.centerIn: parent
                    spacing: 8

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "add"
                        iconSize: 20
                        color: MonitorStyle.onp
                    }
                    MText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("New task")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.onp
                    }
                }
            }
        }

        // Column headers
        Item {
            id: headerRow
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.topMargin: 12
            Layout.preferredHeight: 42

            Item {
                x: 0
                y: 0
                width: headerRow.width - root.metricsWidth
                height: 42

                readonly property bool on: root.sortCol === "name"

                DynCard {
                    x: 52
                    anchors.verticalCenter: parent.verticalCenter
                    height: 42
                    width: nameHeadRow.implicitWidth + 28
                    radii: 21
                    base: parent.on ? MonitorStyle.sc : "transparent"
                    clickable: true
                    label: Translation.tr("Name")
                    onClicked: MonitorProcesses.sortBy("name")

                    Row {
                        id: nameHeadRow
                        anchors.centerIn: parent
                        spacing: 4

                        MText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Name")
                            size: 18
                            axes: parent.parent.parent.on ? MonitorStyle.axesValue : MonitorStyle.axesStrong
                            color: parent.parent.parent.on ? MonitorStyle.onsc : MonitorStyle.sub
                        }
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: parent.parent.parent.on
                            text: root.arrowFor("name")
                            iconSize: 22
                            color: MonitorStyle.onsc
                        }
                    }
                }
            }

            // Metric headers
            Row {
                anchors.right: parent.right
                anchors.rightMargin: root.inset
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                spacing: root.colGap

                Repeater {
                    model: root.visibleMetrics
                    Item {
                        required property string modelData
                        readonly property bool on: root.sortCol === modelData
                        width: root.columnWidth(modelData)
                        height: 42

                        DynCard {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 42
                            width: metHeadRow.implicitWidth + 32
                            radii: 21
                            base: parent.on ? MonitorStyle.sc : "transparent"
                            clickable: true
                            label: root.metricLabels[modelData]
                            onClicked: MonitorProcesses.sortBy(modelData)

                            Row {
                                id: metHeadRow
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                                anchors.rightMargin: 18
                                spacing: 4

                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: parent.parent.parent.on
                                    text: root.arrowFor(parent.parent.parent.modelData)
                                    iconSize: 22
                                    color: MonitorStyle.onsc
                                }
                                MText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.metricLabels[parent.parent.parent.modelData]
                                    size: 18
                                    axes: parent.parent.parent.on ? MonitorStyle.axesValue : MonitorStyle.axesStrong
                                    color: parent.parent.parent.on ? MonitorStyle.onsc : MonitorStyle.sub
                                }
                            }
                        }
                    }
                }
            }
        }

        // One card, every row in it.
        Rectangle {
            id: listWrap
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 6
            radius: MonitorStyle.radiusChart
            color: MonitorStyle.l1

            HoverHandler {
                onHoveredChanged: {
                    MonitorProcesses.hold = hovered;
                    if (!hovered) {
                        root.pointed = 0;
                        if (MonitorData.live)
                            MonitorProcesses.refresh();
                    }
                }
            }

            ListView {
                id: processList
                anchors.fill: parent
                anchors.margins: root.inset
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: MonitorProcesses.model
                currentIndex: -1
                visible: MonitorProcesses.count > 0

                ScrollBar.vertical: StyledScrollBar {
                    policy: processList.contentHeight > processList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                }

                // A row that changes place fades in there from a short step away. Sliding all the way would
                // draw it over the rows it passes, and the view's own transitions can leave it there.
                delegate: Item {
                    id: slot
                    required property int index
                    required property int pid
                    required property int group
                    required property bool child
                    required property int n
                    required property int depth
                    required property bool unfolds
                    required property bool unfolded
                    required property bool faint

                    width: processList.width
                    height: slot.child ? 44 : 56

                    property bool placed: false
                    property real lastY: 0
                    property real shift: 0
                    property real dim: 0
                    Component.onCompleted: {
                        slot.lastY = slot.y;
                        slot.placed = true;
                    }
                    onYChanged: {
                        const from = slot.shift + slot.lastY - slot.y;
                        slot.lastY = slot.y;
                        if (!slot.placed || MonitorStyle.still || !MonitorData.live)
                            return;
                        slide.stop();
                        slot.shift = Math.max(-14, Math.min(14, from)); // two rows trading places never touch
                        slot.dim = 0.85;
                        slide.start();
                    }
                    ParallelAnimation {
                        id: slide
                        NumberAnimation { target: slot; property: "shift"; to: 0; duration: MonitorStyle.spatial; easing.type: Easing.OutCubic }
                        NumberAnimation { target: slot; property: "dim"; to: 0; duration: MonitorStyle.spatial * 0.7; easing.type: Easing.OutCubic }
                        onStopped: slot.dim = 0
                    }

                    DynCard {
                        id: rowItem
                        readonly property int pid: slot.pid
                        readonly property bool child: slot.child
                        readonly property bool isSelected: !child && MonitorStore.selected === pid
                        readonly property bool isKbFocus: root.navigating && processList.currentIndex === slot.index
                        readonly property bool on: isSelected || isKbFocus || !child && root.pointed === pid && !MonitorStore.selected
                        readonly property string relation: child ? "" : root.relatives[pid] ?? ""
                        readonly property var who: {
                            MonitorData.beat;
                            return MonitorNames.of(pid);
                        }
                        readonly property bool isSuspended: !child && MonitorProcesses.suspended(pid)
                        readonly property color fg: on ? MonitorStyle.onsc : MonitorStyle.tx

                        width: slot.width
                        height: slot.height
                        y: slot.shift
                        opacity: 1 - slot.dim
                        radii: 22
                        base: on ? MonitorStyle.sc : relation ? MonitorStyle.alpha(MonitorStyle.sc, 0.42) : MonitorStyle.alpha(MonitorStyle.sc, 0)
                        clickable: true
                        activationPid: pid
                        tinted: false
                        label: child ? MonitorNames.child(pid) : Translation.tr("Open details for %1").arg(who.name)
                        onHoveredChanged: {
                            if (hovered) {
                                root.navigating = false;
                                root.pointed = slot.group;
                            }
                        }
                        onClicked: {
                            root.navigating = false;
                            processList.currentIndex = slot.index;
                            MonitorStore.selected = MonitorStore.selected === slot.group ? 0 : slot.group;
                        }

                        // One line per level, in front of everything that hangs from it.
                        Repeater {
                            model: root.tree ? slot.depth : 0
                            Rectangle {
                                required property int index
                                x: Math.round(10 + root.step * (index + 1) - Math.min(8, root.step / 2))
                                width: 2
                                height: slot.height
                                color: rowItem.on ? MonitorStyle.alpha(MonitorStyle.onsc, 0.16) : MonitorStyle.hst
                            }
                        }

                        RowLayout {
                            id: nameCell
                            readonly property real room: root.nameWidth - root.step * slot.depth
                            anchors.left: parent.left
                            anchors.leftMargin: 10 + root.step * slot.depth
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, nameCell.room)
                            height: parent.height
                            spacing: 14
                            opacity: slot.faint ? 0.6 : 1

                            Item {
                                // A part of the program above has no icon; the tree already sets it apart.
                                visible: !(root.tree && rowItem.child)
                                Layout.fillWidth: false
                                Layout.fillHeight: false
                                implicitWidth: 36
                                implicitHeight: 36
                                ProgramIcon {
                                    visible: !rowItem.child
                                    who: rowItem.who
                                    size: 36
                                    color: rowItem.fg
                                }
                            }
                            MText { // the one that gives way when the row is short
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.maximumWidth: Math.ceil(implicitWidth)
                                text: rowItem.child ? MonitorNames.child(rowItem.pid) : rowItem.who.name
                                size: rowItem.child ? 18 : 21
                                axes: rowItem.child ? MonitorStyle.axesText : MonitorStyle.axesStrong
                                color: rowItem.child && !rowItem.on ? MonitorStyle.sub : rowItem.fg
                            }
                            MText {
                                Layout.fillWidth: false
                                visible: !root.sheetOpen && nameCell.room > 300
                                text: String(rowItem.pid)
                                size: 16
                                axes: MonitorStyle.axesText
                                color: rowItem.fg
                                opacity: 0.75
                            }
                            // As tall as the row, so it is hard to miss.
                            DynCard {
                                id: unfold
                                Layout.fillWidth: false
                                Layout.fillHeight: false
                                visible: slot.unfolds
                                implicitHeight: Math.min(44, slot.height)
                                implicitWidth: kidCount.visible ? kidCount.implicitWidth + 46 : 36
                                radii: 22
                                base: MonitorStyle.alpha(rowItem.fg, unfold.hovered ? 0.12 : 0)
                                tinted: false
                                clickable: true
                                activationPid: rowItem.pid
                                label: Translation.tr("Show child processes")
                                onClicked: root.turn(slot, !slot.unfolded)

                                MText {
                                    id: kidCount
                                    visible: nameCell.room > 290
                                    x: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String(slot.n)
                                    size: 18
                                    axes: MonitorStyle.axesStrong
                                    color: rowItem.fg
                                }
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    text: "expand_more"
                                    iconSize: 24
                                    color: rowItem.fg
                                    rotation: slot.unfolded ? 180 : 0
                                    Behavior on rotation {
                                        enabled: !MonitorStyle.still
                                        NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                            MaterialSymbol {
                                Layout.fillWidth: false
                                visible: rowItem.isSuspended && nameCell.room <= 290
                                text: "pause_circle"
                                iconSize: 22
                                fill: 1
                                color: MonitorStyle.t
                            }
                            MText {
                                Layout.fillWidth: false
                                visible: rowItem.isSuspended && nameCell.room > 290
                                text: Translation.tr("Suspended")
                                size: 17
                                axes: MonitorStyle.axesStrong
                                color: MonitorStyle.t
                            }
                            MText {
                                Layout.fillWidth: false
                                visible: rowItem.relation.length > 0 && !root.tree
                                text: rowItem.relation === "parent" ? Translation.tr("Parent") : Translation.tr("Child")
                                size: 17
                                axes: MonitorStyle.axesStrong
                                color: MonitorStyle.p
                            }
                        }

                        Row {
                            anchors.right: parent.right
                            height: parent.height
                            spacing: root.colGap

                            Repeater {
                                model: root.visibleMetrics
                                Item {
                                    id: cell
                                    required property string modelData
                                    readonly property bool hot: cell.modelData === root.sortCol
                                    readonly property real amount: root.tree ? MonitorProcesses.branchValue(rowItem.pid, cell.modelData, slot.unfolds && !slot.unfolded) : MonitorProcesses.value(rowItem.pid, cell.modelData)
                                    width: root.columnWidth(cell.modelData)
                                    height: slot.height

                                    Reading {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: MonitorFormat.text(cell.modelData, cell.amount)
                                        widest: root.widestUnit[cell.modelData]
                                        size: slot.child ? (cell.hot ? 20 : 17) : cell.hot ? 24 : 19
                                        unitSize: cell.hot && !slot.child ? 16 : 14
                                        gap: 4
                                        percentGap: 3
                                        axes: cell.hot ? MonitorStyle.axesHeavy : MonitorStyle.axesText
                                        unitAxes: cell.hot ? MonitorStyle.axesValue : MonitorStyle.axesStrong
                                        color: rowItem.on ? rowItem.fg : cell.hot ? MonitorStyle.tx : MonitorStyle.sub
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Empty state when search/filter yields no results
            ColumnLayout {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 60
                visible: MonitorProcesses.count === 0
                spacing: 14

                ShapeBadge {
                    Layout.alignment: Qt.AlignHCenter
                    size: 120
                    iconSize: 52
                    shape: MonitorStyle.shapes.flower
                    icon: "search_off"
                    color: MonitorStyle.sc
                    iconColor: MonitorStyle.onsc
                }

                MLine {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8
                    text: Translation.tr("Nothing with that name")
                    size: 34
                    axes: MonitorStyle.axesWide
                    tightness: 0.94
                    spacing: -0.03
                }

                DynCard {
                    Layout.alignment: Qt.AlignHCenter
                    height: 44
                    width: clearLabel.implicitWidth + 36
                    radii: 22
                    base: MonitorStyle.sc
                    clickable: true
                    label: Translation.tr("Clear the search")
                    onClicked: {
                        MonitorProcesses.query = "";
                        searchInput.focus = false;
                        root.forceActiveFocus();
                    }

                    MText {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: Translation.tr("Clear the search")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.onsc
                    }
                }
            }
        }
    }
}
