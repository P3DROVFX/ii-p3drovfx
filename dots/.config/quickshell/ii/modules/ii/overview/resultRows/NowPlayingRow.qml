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
    implicitHeight: nowPlayingItem.implicitHeight
    readonly property bool supportsHorizontalNavigation: nowPlayingItem.supportsHorizontalNavigation

    function activate(): bool {
        return nowPlayingItem.activate();
    }

    function clicked(): bool {
        return nowPlayingItem.clicked();
    }

    function navigateLeft(): bool {
        return nowPlayingItem.navigateLeft();
    }

    function navigateRight(): bool {
        return nowPlayingItem.navigateRight();
    }

    SearchNowPlaying {
        id: nowPlayingItem
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: host.rowInset
        anchors.rightMargin: host.rowInset
        entry: rowDelegate.rowData?.modelRef ?? null
        listIndex: rowDelegate.index
        listCount: results.count
        listCurrentIndex: results.currentIndex
        isFirst: rowDelegate.rowData?.isFirst === true
        isLast: rowDelegate.rowData?.isLast === true
        onResultExecuted: feedbackText => host.showActionFeedback(feedbackText)
    }
}
