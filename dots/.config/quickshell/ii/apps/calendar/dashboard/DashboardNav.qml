import QtQuick

/**
 * Page stack of the Dashboard section: overview → tasks / habits / space.
 * `direction` tells the page transition which way to slide (+1 forward, -1 back).
 */
QtObject {
    id: root

    readonly property var pages: ["overview", "tasks", "habits", "space"]

    property string page: "overview"
    property var params: ({})
    property var history: []
    property int direction: 1
    readonly property bool canGoBack: root.history.length > 0

    function _valid(page): bool {
        return root.pages.indexOf(String(page)) >= 0;
    }

    function open(page, params): void {
        if (!root._valid(page))
            return;
        const nextParams = params ?? {};
        if (page === root.page && JSON.stringify(nextParams) === JSON.stringify(root.params))
            return;
        root.history = root.history.concat([{ page: root.page, params: root.params }]);
        root.direction = 1;
        root.params = nextParams;
        root.page = page;
    }

    function replace(page, params): void {
        if (!root._valid(page))
            return;
        root.direction = 1;
        root.params = params ?? {};
        root.page = page;
    }

    function back(): bool {
        if (root.history.length === 0)
            return false;
        const previous = root.history[root.history.length - 1];
        root.history = root.history.slice(0, -1);
        root.direction = -1;
        root.params = previous.params ?? {};
        root.page = previous.page;
        return true;
    }

    // Jump straight to a page from outside (IPC): overview first, then the page.
    function reset(page, params): void {
        root.history = page && page !== "overview" ? [{ page: "overview", params: {} }] : [];
        root.direction = 1;
        root.params = params ?? {};
        root.page = root._valid(page) ? page : "overview";
    }
}
