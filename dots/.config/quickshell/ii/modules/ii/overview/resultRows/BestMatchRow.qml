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
    id: root

    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    implicitHeight: aliasCapture.active ? aliasCapture.implicitHeight : heroItem.implicitHeight

    function activate(): bool {
        return aliasCapture.active || heroItem.activate();
    }

    function clicked(): bool {
        return root.activate();
    }

    function runSecondary(index: int) {
        if (!aliasCapture.active)
            heroItem.runSecondary(index);
    }

    function resetTransientState(): void {
        aliasCapture.finish();
        heroItem.resetTransientState();
    }

    Connections {
        target: host
        function onRequestToggleActions() {
            if (!heroItem.isSelected || aliasCapture.active)
                return;
            if (heroItem.actionMode) {
                heroItem.closeActionMode();
            } else {
                heroItem.actionIndex = 0;
                heroItem.actionMode = true;
                heroItem.forceActiveFocus();
            }
        }
    }

    HeroAliasCapture {
        id: aliasCapture
        anchors.fill: parent
        host: root.host
        rowDelegate: root.rowDelegate
        results: root.results
    }

    SearchBestMatch {
        id: heroItem
        visible: !aliasCapture.active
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
        onAliasRequested: aliasCapture.active = true
        // Right click opens the row's actions, like Ctrl+K on the selected one.
        altAction: () => {
            results.currentIndex = rowDelegate.index;
            host.requestToggleActions();
        }
    }
}
