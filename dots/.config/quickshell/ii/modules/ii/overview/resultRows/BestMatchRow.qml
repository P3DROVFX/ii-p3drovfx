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

// Inset to the same edge as every other row, so the
// prominence comes from its shape rather than from
// it sitting in a different place.
Item {
    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    implicitHeight: heroItem.implicitHeight

    function activate(): bool {
        return heroItem.activate();
    }

    function clicked(): bool {
        heroItem.clicked();
        return true;
    }

    function runSecondary(index: int) {
        heroItem.runSecondary(index);
    }

    SearchBestMatch {
        id: heroItem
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
    }
}
