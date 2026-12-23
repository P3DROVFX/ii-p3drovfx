import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * The Dashboard's top bar. Three columns: title on the left, the section tabs
 * (drawn by the window, so they never move) in the middle, search / create /
 * close on the right. `centerWidth` is the room the tabs take. A section with
 * `views` shows their switcher in the title's place, like the calendar does.
 */
Item {
    id: root

    property string title: ""
    property string subtitle: ""
    property bool showBack: false
    property bool showSearch: true
    property bool showAdd: true
    property var views: []              // [{ id, icon, name }]
    property string currentView: ""
    property real centerWidth: 0
    property bool compactSearch: false
    property bool showShortcutHints: false
    property alias searchText: searchInput.text
    readonly property alias searchField: searchInput
    readonly property alias addButton: addButton

    signal backRequested()
    signal viewRequested(string view)
    signal searchActivated(string text)
    signal searchCleared()
    signal addRequested()
    signal closeRequested()

    function focusSearch(): void {
        if (root.compactSearch) {
            root.searchActivated("");
            return;
        }
        searchInput.forceActiveFocus();
        searchInput.selectAll();
    }

    implicitHeight: DashboardStyle.topBarHeight
    readonly property real sideWidth: Math.max(0, (root.width - root.centerWidth) / 2 - 12)

    Loader {
        id: viewTabs
        active: root.views.length > 0
        anchors.left: parent.left
        anchors.leftMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: SectionTabs {
            model: root.views
            section: root.currentView
            numbered: false
            compact: root.sideWidth < 340
            onSectionRequested: view => root.viewRequested(view)
        }
    }

    RowLayout {
        id: left
        visible: root.views.length === 0
        anchors.left: parent.left
        anchors.leftMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        width: root.sideWidth - 4
        spacing: 12

        IconButton {
            visible: root.showBack
            symbol: "arrow_back"
            tooltip: Translation.tr("Back") + " (Alt+←)"
            onClicked: root.backRequested()
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            DText {
                Layout.fillWidth: true
                text: root.title
                size: DashboardStyle.pageTitleSize
                lineHeightPx: DashboardStyle.pageTitleLine
                weight: DashboardStyle.weightTitle
                tracking: -0.3
                Accessible.role: Accessible.Heading
            }

            DText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtitle
                size: 14
                color: DashboardStyle.sub
            }
        }
    }

    RowLayout {
        id: right
        anchors.right: parent.right
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Rectangle {
            id: searchBox
            visible: root.showSearch && !root.compactSearch
            Layout.preferredWidth: Math.min(DashboardStyle.searchWidth, root.sideWidth - 2 * DashboardStyle.controlHeight - 24)
            implicitHeight: DashboardStyle.controlHeight
            radius: height / 2
            color: searchMouse.containsMouse && !searchInput.activeFocus ? DashboardStyle.l1Hover : DashboardStyle.l1

            MouseArea {
                id: searchMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                onClicked: searchInput.forceActiveFocus()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 8
                spacing: 10

                MaterialSymbol {
                    text: "search"
                    iconSize: 20
                    color: DashboardStyle.sub
                }

                TextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    clip: true
                    color: DashboardStyle.tx
                    selectionColor: DashboardStyle.tint(DashboardStyle.p, 30)
                    selectedTextColor: DashboardStyle.tx
                    font.family: Appearance.font.family.main
                    font.pixelSize: DashboardStyle.bodySize
                    font.variableAxes: Appearance.font.variableAxes.main
                    verticalAlignment: TextInput.AlignVCenter
                    Accessible.role: Accessible.EditableText
                    Accessible.name: Translation.tr("Search or link…")
                    onTextEdited: root.searchActivated(searchInput.text)
                    Keys.onEscapePressed: event => {
                        if (searchInput.text.length > 0) {
                            searchInput.text = "";
                            root.searchCleared();
                        } else {
                            searchInput.focus = false;
                        }
                        event.accepted = true;
                    }
                    Keys.onReturnPressed: root.searchActivated(searchInput.text)

                    DText {
                        anchors.fill: parent
                        visible: searchInput.text.length === 0
                        text: Translation.tr("Search or link…")
                        size: DashboardStyle.bodySize
                        color: DashboardStyle.sub
                    }
                }

                Rectangle {
                    implicitHeight: 26
                    implicitWidth: kbd.implicitWidth + 16
                    radius: 8
                    color: DashboardStyle.l2

                    DText {
                        id: kbd
                        anchors.centerIn: parent
                        text: "Ctrl K"
                        size: DashboardStyle.smallSize
                        weight: DashboardStyle.weightBold
                        color: DashboardStyle.sub
                        elide: Text.ElideNone
                    }
                }
            }
        }

        IconButton {
            visible: root.showSearch && root.compactSearch
            symbol: "search"
            bg: DashboardStyle.l1
            tooltip: Translation.tr("Search or link…") + " (Ctrl+K)"
            onClicked: root.searchActivated("")
        }

        IconButton {
            id: addButton
            visible: root.showAdd
            symbol: "add"
            bg: DashboardStyle.sc
            fg: DashboardStyle.onsc
            tooltip: Translation.tr("Create") + " (Ctrl+N)"
            onClicked: root.addRequested()
        }

        IconButton {
            symbol: "close"
            bg: DashboardStyle.sc
            fg: DashboardStyle.onsc
            tooltip: Translation.tr("Close") + " (Esc)"
            onClicked: root.closeRequested()
        }
    }
}
