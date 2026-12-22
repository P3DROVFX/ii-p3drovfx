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
    id: root

    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    implicitHeight: aliasCapture.active ? aliasCapture.implicitHeight : expressiveHero.implicitHeight

    function activate(): bool {
        return aliasCapture.active || expressiveHero.activate();
    }

    function clicked(): bool {
        return root.activate();
    }

    function runSecondary(index: int) {
        if (!aliasCapture.active)
            expressiveHero.runSecondary(index);
    }

    function resetTransientState(): void {
        aliasCapture.finish();
        expressiveHero.resetTransientState();
    }

    // Ctrl+K opens the hero's own action mode.
    Connections {
        target: host
        function onRequestToggleActions() {
            if (!expressiveHero.isSelected || aliasCapture.active)
                return;
            expressiveHero.actionMode = !expressiveHero.actionMode;
            if (expressiveHero.actionMode)
                expressiveHero.forceActiveFocus();
            else
                host.focusSearchInput();
        }
    }

    HeroAliasCapture {
        id: aliasCapture
        anchors.fill: parent
        host: root.host
        rowDelegate: root.rowDelegate
        results: root.results
    }

    SearchHeroExpressive {
        id: expressiveHero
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
