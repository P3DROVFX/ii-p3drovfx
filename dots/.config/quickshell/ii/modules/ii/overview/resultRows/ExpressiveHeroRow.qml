pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import ".."

Item {
    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    implicitHeight: expressiveHero.implicitHeight

    function activate(): bool {
        return expressiveHero.activate();
    }

    function clicked(): bool {
        expressiveHero.clicked();
        return true;
    }

    function runSecondary(index: int) {
        expressiveHero.runSecondary(index);
    }

    function resetTransientState(): void {
        expressiveHero.resetTransientState();
    }

    // Ctrl+K opens the hero's own action mode.
    Connections {
        target: host
        function onRequestToggleActions() {
            if (expressiveHero.listIndex !== results.currentIndex)
                return;
            expressiveHero.actionMode = !expressiveHero.actionMode;
            if (expressiveHero.actionMode)
                expressiveHero.forceActiveFocus();
            else
                host.focusSearchInput();
        }
    }

    SearchHeroExpressive {
        id: expressiveHero
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: host.rowSideMargin
        anchors.rightMargin: host.rowSideMargin
        entry: rowDelegate.rowData?.modelRef ?? null
        query: host.searchingText
        listIndex: rowDelegate.index
        listCurrentIndex: results.currentIndex
        secondaryLimit: Config.options.search.bestMatch?.secondaryActions ?? 4
        onResultExecuted: feedbackText => host.showActionFeedback(feedbackText)
        onActionModeClosed: host.focusSearchInput()
    }
}
