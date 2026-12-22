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

SearchItem {
    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    id: searchItem
    width: rowDelegate.width
    listIndex: rowDelegate.index
    listCurrentIndex: results.currentIndex
    snapSelection: results.snapSelectionVisuals
    recycling: rowDelegate.recycling || results.quietDiff
    // The model row wraps the result; `modelRef` is the
    // original LauncherSearchResult, not a copy of it.
    entry: rowDelegate.rowData?.modelRef ?? null
    isFirst: rowDelegate.rowData?.isFirst === true
    isLast: rowDelegate.rowData?.isLast === true
    horizontalMargin: host.rowInset
    clipInset: host.expressiveResults ? host.rowSideMargin : 0
    // This row's slice of the list-wide selection pill.
    indicatorTop: results.selectionIndicatorY - rowDelegate.y
    indicatorBottom: results.selectionIndicatorY + results.selectionIndicatorHeight - rowDelegate.y
    // The delegate owns the entrance for every row kind,
    // captions included; a second fade underneath it only
    // muddies the curve.
    animateEntrance: false
    query: StringUtils.cleanOnePrefix(host.searchingText, [Config.options.search.prefix.action, Config.options.search.prefix.app, Config.options.search.prefix.clipboard, Config.options.search.prefix.math, Config.options.search.prefix.shellCommand, Config.options.search.prefix.webSearch])
    onResultExecuted: feedbackText => host.showActionFeedback(feedbackText)
    onKeybindCaptureFinished: host.focusSearchInput()
    // Right click opens the row's actions, like Ctrl+K on the selected one.
    altAction: () => {
        results.currentIndex = rowDelegate.index;
        host.requestToggleActions();
    }

    Connections {
        target: host
        function onRequestToggleActions() {
            if (searchItem.listIndex === results.currentIndex) {
                searchItem.actionPanelOpen = !searchItem.actionPanelOpen;
                searchItem.actionSelectedIndex = 0;
                if (searchItem.actionPanelOpen) {
                    searchItem.forceActiveFocus();
                } else {
                    host.focusSearchInput();
                }
            }
        }
    }

    Keys.onPressed: event => {
        // The row's keybind recorder owns every key while open.
        if (searchItem.keybindCaptureOpen || searchItem.aliasCaptureOpen)
            return;
        if (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier)) {
            searchItem.actionPanelOpen = !searchItem.actionPanelOpen;
            searchItem.actionSelectedIndex = 0;
            if (searchItem.actionPanelOpen) {
                searchItem.forceActiveFocus();
            } else {
                host.focusSearchInput();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            if (searchItem.actionPanelOpen)
                return;
            if (host.showNormalCategoryFilter) {
                host.cycleResultCategory(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
            } else if (event.key === Qt.Key_Tab && rowDelegate.rowData?.modelRef) {
                const tabbedText = rowDelegate.rowData.modelRef.name;
                LauncherSearch.query = tabbedText;
                searchField.searchInput.text = tabbedText;
                host.focusSearchInput();
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
