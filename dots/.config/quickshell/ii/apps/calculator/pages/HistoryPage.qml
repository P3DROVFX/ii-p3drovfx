pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.calculator.components

Rectangle {
    id: root
    property bool pane: false
    property bool wide: false
    function focusSearch() {
        search.forceActiveFocus();
        search.selectAll();
    }
    color: pane ? CalculatorStyle.colPane : "transparent"
    radius: CalculatorStyle.card
    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(720, parent.width - (root.pane ? 32 : 0))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: root.pane ? 20 : 0
        anchors.bottomMargin: root.pane ? 12 : 0
        spacing: root.pane ? 14 : 12
        Column {
            visible: root.pane
            Layout.leftMargin: 4
            Layout.fillWidth: true
            CalcText {
                text: Translation.tr("History")
                size: 24
                weight: 650
            }
            CalcText {
                width: parent.width
                text: CalculatorService.countText + " · " + CalculatorService.pinText + " · " + Translation.tr("tap one to reuse it")
                size: 13
                color: CalculatorStyle.colSubtext
                wrapMode: Text.Wrap
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.pane ? 48 : 52
            radius: 26
            color: root.pane ? CalculatorStyle.colRailRow : CalculatorStyle.colPane
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 18
                anchors.rightMargin: 12
                spacing: 10
                CalcSymbol {
                    text: "search"
                    iconSize: 22
                    color: CalculatorStyle.colSubtext
                }
                TextInput {
                    id: search
                    objectName: "historySearch"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    clip: true
                    verticalAlignment: Text.AlignVCenter
                    font.family: CalculatorStyle.fontMain
                    font.pixelSize: 15
                    font.weight: 500
                    color: CalculatorStyle.colOnSurface
                    selectionColor: CalculatorStyle.colPrimary
                    selectedTextColor: CalculatorStyle.colOnPrimary
                    selectByMouse: true
                    text: CalculatorService.query
                    onTextEdited: CalculatorService.setQuery(text)
                    Accessible.name: placeholder.text
                    CalcText {
                        id: placeholder
                        anchors.fill: parent
                        visible: !search.text
                        text: root.pane ? Translation.tr("Search history") : Translation.tr("Search expressions or results")
                        color: CalculatorStyle.colSubtext
                    }
                }
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            CalcHistoryList {
                anchors.fill: parent
                rows: CalculatorService.rows
                pane: root.pane
                format: CalculatorService.settings.format
                onReuse: entryId => {
                    CalculatorService.useHistory(entryId);
                    root.forceActiveFocus();
                }
                onPin: entryId => CalculatorService.togglePin(entryId)
            }
            CalcEmptyState {
                visible: !CalculatorService.rows.length
                anchors.horizontalCenter: parent.horizontalCenter
                y: 48
                width: parent.width - 48
                title: CalculatorService.history.length ? Translation.tr("No matches") : Translation.tr("No calculations yet")
                message: CalculatorService.history.length ? Translation.tr("Nothing matches “%1”. Try a number or an operator.").arg(CalculatorService.query) : Translation.tr("Results you get with = show up here.")
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !root.pane || CalculatorService.removable > 0
            CalcText {
                visible: !root.pane
                Layout.leftMargin: 8
                Layout.fillWidth: true
                size: 13
                color: CalculatorStyle.colSubtext
                text: Translation.tr("Tap an entry to reuse it")
            }
            Item {
                visible: root.pane
                Layout.fillWidth: true
            }
            CalcButton {
                visible: CalculatorService.removable > 0
                label: root.pane ? Translation.tr("Clear history") : Translation.tr("Clear")
                symbol: "delete"
                variant: "text"
                ink: CalculatorStyle.colError
                onClicked: CalculatorService.requestClear()
            }
        }
    }
}
