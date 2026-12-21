pragma ComponentBehavior: Bound

import QtQuick
import ".."

Loader {
    id: root

    required property var host
    required property var rowDelegate
    required property var results
    readonly property var entry: root.rowDelegate.rowData?.modelRef ?? null

    active: false
    onLoaded: item.openAliasCapture()
    onEntryChanged: root.finish()

    function finish(): void {
        if (!root.active)
            return;
        root.active = false;
        root.host.focusSearchInput();
    }

    sourceComponent: SearchItem {
        entry: root.entry
        listIndex: root.rowDelegate.index
        listCurrentIndex: root.results.currentIndex
        horizontalMargin: root.host.rowSideMargin
        animateEntrance: false
        onResultExecuted: feedbackText => root.host.showActionFeedback(feedbackText)
        onKeybindCaptureFinished: root.finish()
    }
}
