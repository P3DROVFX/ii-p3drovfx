pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.clock.components
import qs.programs.components
import qs.modules.common
import qs.modules.common.widgets
import qs.weather.components

/**
 * The installed programs: install types on the left, the list, and a side sheet with what
 * uninstalling the picked one would do. Nothing is removed outside that sheet's button.
 */
FocusScope {
    id: root

    signal closeRequested()

    readonly property bool compact: root.width < ProgramsStyle.compactMax
    readonly property real sheetWidth: root.compact ? root.width - ClockStyle.paneGap * 2 : ProgramsStyle.sheetWidth
    // Decided on the settled width, so rows do not change shape while the sheet slides.
    readonly property real listLayoutWidth: root.width - ClockStyle.paneGap * 2
        - (root.compact ? 0 : ProgramsStyle.railWidth + ClockStyle.paneGap)
        - (sidePanel.open && !root.compact ? root.sheetWidth + ClockStyle.paneGap : 0)
    readonly property bool narrowRows: root.listLayoutWidth < 640

    property string filter: "all"
    property string sort: "name"
    readonly property string query: search.text.trim().toLowerCase()

    readonly property var programs: ProgramsService.programs
    readonly property real totalSize: root.programs.reduce((sum, p) => sum + p.size, 0)
    readonly property var filters: {
        const counts = {};
        for (const p of root.programs) {
            const type = ProgramsStyle.typeOf(p);
            counts[type] = (counts[type] ?? 0) + 1;
        }
        const present = ProgramsStyle.kinds.filter(k => counts[k.id]).map(k => Object.assign({ count: counts[k.id] }, k));
        return [{ id: "all", label: Translation.tr("All"), icon: "apps", count: root.programs.length }].concat(present);
    }
    // The last program of a type is gone: fall back to everything.
    onFiltersChanged: {
        if (!root.filters.some(f => f.id === root.filter))
            root.filter = "all";
    }

    readonly property var shown: {
        const words = root.query.split(/\s+/).filter(Boolean);
        const rows = root.programs.filter(p => {
            if (root.filter !== "all" && ProgramsStyle.typeOf(p) !== root.filter)
                return false;
            const text = [p.name, p.comment, p.package ?? "", p.path].concat(p.also, p.desktopIds).join(" ").toLowerCase();
            return words.every(w => text.includes(w));
        });
        if (root.sort === "size")
            rows.sort((a, b) => b.size - a.size);
        else if (root.sort === "recent")
            rows.sort((a, b) => b.installed - a.installed);
        return rows;
    }

    function open(program: var): void {
        if (ProgramsService.busy && sidePanel.open)
            return;
        ProgramsService.select(program.key);
        sidePanel.show(sheet, { program: program });
    }

    /// From Search: a desktop id to uninstall. Waits for the list when it is not in yet.
    property string pendingId: ""
    function openDesktopId(id: string): void {
        if (id.length === 0)
            return;
        root.pendingId = id;
        if (!ProgramsService.loading)
            root.takePending();
    }
    function takePending(): void {
        if (root.pendingId.length === 0)
            return;
        const program = ProgramsService.byDesktopId(root.pendingId);
        const id = root.pendingId;
        root.pendingId = "";
        if (!program) {
            root.notify("shield", Translation.tr("%1 is part of the desktop and can't be uninstalled here").arg(id));
            return;
        }
        root.filter = "all";
        search.text = "";
        root.open(program);
        list.positionViewAtIndex(root.shown.findIndex(p => p.key === program.key), ListView.Center);
    }

    function notify(icon: string, text: string): void {
        snackbar.toast = { icon: icon, text: text };
        toastTimer.restart();
    }

    Component.onCompleted: search.forceActiveFocus()

    Connections {
        target: ProgramsService
        function onLoaded(): void {
            root.takePending();
        }
        function onFinished(program: var, result: var): void {
            if (result.ok) {
                sidePanel.close();
                if (result.handoff) {
                    root.notify("stadia_controller", Translation.tr("Finish uninstalling %1 in Steam").arg(program.name));
                } else if ((result.kept ?? []).length > 0) {
                    root.notify("warning", Translation.tr("%1 uninstalled, but %2 could not be removed").arg(program.name).arg(ProgramsStyle.shortPath(result.kept[0])));
                } else {
                    const freed = ProgramsStyle.bytes(result.freed ?? 0);
                    root.notify("check_circle", freed ? Translation.tr("%1 uninstalled · %2").arg(program.name).arg(freed)
                        : Translation.tr("%1 uninstalled").arg(program.name));
                }
            } else if (result.blocked === "cancelled") {
                root.notify("lock", Translation.tr("Nothing was removed: the password request was cancelled"));
            } else if (result.blocked === "changed") {
                root.notify("sync", Translation.tr("What would be removed has changed. Check it again."));
            } else {
                console.warn("[Programs] uninstall failed:", program.key, JSON.stringify(result.detail));
                const reason = String(result.detail ?? "").split("\n").pop();
                root.notify("error", reason ? Translation.tr("%1 was not uninstalled: %2").arg(program.name).arg(reason)
                    : Translation.tr("%1 was not uninstalled").arg(program.name));
            }
        }
    }

    Connections {
        target: sidePanel
        function onClosed(): void {
            ProgramsService.select("");
            search.forceActiveFocus();
        }
    }

    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (ctrl && (event.key === Qt.Key_W || event.key === Qt.Key_Q)) {
            root.closeRequested();
        } else if (ctrl && event.key === Qt.Key_F) {
            search.forceActiveFocus();
            search.selectAll();
        } else if (event.key === Qt.Key_F5 || (ctrl && event.key === Qt.Key_R)) {
            ProgramsService.refresh();
        } else if (event.key === Qt.Key_Escape && sidePanel.open) {
            sidePanel.close();
        } else if (event.key === Qt.Key_Escape && search.text.length > 0) {
            search.text = "";
        } else {
            return;
        }
        event.accepted = true;
    }

    Component {
        id: sheet
        ProgramSheet {}
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: ClockStyle.paneGap
        anchors.topMargin: ClockStyle.gapTiny
        spacing: ClockStyle.gapTiny

        ClockTopBar {
            Layout.fillWidth: true
            title: Translation.tr("Programs")
            subtitle: ProgramsService.loading && root.programs.length === 0 ? Translation.tr("Looking for installed programs…")
                : root.compact ? Translation.tr("%1 installed · %2").arg(root.programs.length).arg(ProgramsStyle.bytes(root.totalSize))
                : Translation.tr("Everything you installed, and a clean way to remove it")
            onCloseRequested: root.closeRequested()

            ClockIconButton {
                symbol: "refresh"
                tooltip: Translation.tr("Refresh")
                enabled: !ProgramsService.loading
                onClicked: ProgramsService.refresh()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            ProgramsRail {
                visible: !root.compact
                Layout.fillHeight: true
                Layout.preferredWidth: ProgramsStyle.railWidth
                Layout.rightMargin: ClockStyle.paneGap
                filters: root.filters
                current: root.filter
                count: root.programs.length
                totalSize: root.totalSize
                onSelected: id => root.filter = id
            }

            ColumnLayout {
                visible: !(root.compact && sidePanel.open)
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: ClockStyle.gap

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ClockStyle.gapSmall

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 48
                        radius: ClockStyle.pill(height)
                        color: ClockStyle.colPane

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: ClockStyle.gapLarge
                            anchors.rightMargin: ClockStyle.gapTiny
                            spacing: ClockStyle.gapSmall

                            MaterialSymbol {
                                text: "search"
                                iconSize: ClockStyle.iconNormal
                                color: search.activeFocus ? ClockStyle.colPrimary : ClockStyle.colOnSurfaceVariant
                            }

                            StyledTextInput {
                                id: search
                                Layout.fillWidth: true
                                focus: true
                                clip: true
                                verticalAlignment: TextInput.AlignVCenter
                                color: ClockStyle.colOnSurface
                                onTextChanged: list.currentIndex = -1
                                Keys.onDownPressed: list.incrementCurrentIndex()
                                Keys.onUpPressed: list.decrementCurrentIndex()
                                onAccepted: {
                                    const row = root.shown[list.currentIndex] ?? (root.query.length > 0 ? root.shown[0] : null);
                                    if (row)
                                        root.open(row);
                                }

                                StyledText {
                                    anchors.fill: parent
                                    visible: search.text.length === 0
                                    text: Translation.tr("Search programs")
                                    elide: Text.ElideRight
                                    font.pixelSize: search.font.pixelSize
                                    color: ClockStyle.colSubtext
                                }
                            }

                            ClockIconButton {
                                visible: search.text.length > 0
                                symbol: "close"
                                tooltip: Translation.tr("Clear")
                                onClicked: {
                                    search.text = "";
                                    search.forceActiveFocus();
                                }
                            }
                        }
                    }

                    WeatherSegmented {
                        segmentHeight: 48
                        iconOnly: root.narrowRows
                        currentId: root.sort
                        items: [
                            { id: "name", label: Translation.tr("Name"), icon: "sort_by_alpha" },
                            { id: "size", label: Translation.tr("Size"), icon: "hard_drive" },
                            { id: "recent", label: Translation.tr("Recent"), icon: "schedule" }
                        ]
                        onSelected: id => {
                            root.sort = id;
                            list.positionViewAtBeginning();
                        }
                    }
                }

                ListView {
                    visible: root.compact
                    Layout.fillWidth: true
                    implicitHeight: ClockStyle.chipHeight
                    orientation: ListView.Horizontal
                    spacing: ClockStyle.gapSmall
                    clip: true
                    model: root.filters
                    delegate: ClockChip {
                        required property var modelData
                        symbol: modelData.icon
                        label: `${modelData.label} ${modelData.count}`
                        selected: root.filter === modelData.id
                        onClicked: root.filter = modelData.id
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    StyledListView {
                        id: list
                        anchors.fill: parent
                        clip: true
                        spacing: ProgramsStyle.groupGap
                        popin: false
                        animateAppearance: false
                        currentIndex: -1
                        bottomMargin: ClockStyle.gap
                        cacheBuffer: ProgramsStyle.rowHeight * 4
                        model: ScriptModel {
                            objectProp: "key"
                            values: root.shown
                        }
                        delegate: ProgramRow {
                            required property var modelData
                            required property int index
                            width: list.width
                            program: modelData
                            selected: sidePanel.open && ProgramsService.selectedKey === modelData.key
                            underCursor: list.currentIndex === index
                            removing: ProgramsService.removingKey === modelData.key
                            narrow: root.narrowRows
                            isFirst: index === 0
                            isLast: index === list.count - 1
                            onOpened: root.open(modelData)
                        }
                    }

                    Loader {
                        anchors.centerIn: parent
                        active: root.shown.length === 0
                        sourceComponent: ProgramsService.loading ? loadingState : emptyState
                    }

                    Component {
                        id: loadingState
                        MaterialLoadingIndicator {
                            implicitSize: 72
                        }
                    }

                    Component {
                        id: emptyState
                        ClockEmptyState {
                            symbol: ProgramsService.failed ? "error" : "search_off"
                            shape: "Cookie9Sided"
                            title: ProgramsService.failed ? Translation.tr("Couldn't read the installed programs") : Translation.tr("No program found")
                            subtitle: ProgramsService.failed ? Translation.tr("Check that Python 3 works, then refresh.")
                                : Translation.tr("Try another name, or pick a different install type.")
                        }
                    }
                }
            }

            // The slot animates and clips; the sheet inside keeps its width and slides.
            Item {
                id: sheetSlot
                Layout.fillHeight: true
                Layout.fillWidth: root.compact && sidePanel.open
                Layout.preferredWidth: sidePanel.open ? root.sheetWidth + (root.compact ? 0 : ClockStyle.paneGap) : 0
                clip: true

                Behavior on Layout.preferredWidth {
                    enabled: !root.compact && !ClockStyle.reducedMotion
                    animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
                }

                ClockSidePanel {
                    id: sidePanel
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: root.sheetWidth
                }
            }
        }
    }

    M3ESnackbar {
        id: snackbar
        onDismissed: snackbar.toast = null
    }

    Timer {
        id: toastTimer
        interval: 6000
        onTriggered: snackbar.toast = null
    }
}
