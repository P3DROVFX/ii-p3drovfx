import QtQuick

/**
 * Page stack of a section: overview → tasks / habits / space in the Dashboard.
 * The Life section is flat instead: its views sit side by side, without a way
 * back, and slide in the order they are listed.
 * `direction` tells the page transition which way to slide (+1 forward, -1 back).
 */
QtObject {
    id: root

    property var pages: ["overview", "tasks", "habits", "space"]
    property bool flat: false
    readonly property string home: root.pages[0]

    property string page: root.pages[0]
    property var params: ({})
    property var history: []
    property int direction: 1
    readonly property bool canGoBack: root.history.length > 0

    function _valid(page): bool {
        return root.pages.indexOf(String(page)) >= 0;
    }

    function _show(page, params): void {
        root.direction = root.pages.indexOf(page) >= root.pages.indexOf(root.page) ? 1 : -1;
        root.params = params;
        root.page = page;
    }

    function open(page, params): void {
        if (!root._valid(page))
            return;
        const nextParams = params ?? {};
        if (page === root.page && JSON.stringify(nextParams) === JSON.stringify(root.params))
            return;
        if (root.flat) {
            root._show(page, nextParams);
            return;
        }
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

    // Jump straight to a page from outside (IPC): the home page first, then it.
    function reset(page, params): void {
        const target = root._valid(page) ? page : root.home;
        if (root.flat) {
            root._show(target, params ?? {});
            return;
        }
        root.history = target !== root.home ? [{ page: root.home, params: {} }] : [];
        root.direction = 1;
        root.params = params ?? {};
        root.page = target;
    }
}
