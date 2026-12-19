pragma Singleton
import QtQuick
import Quickshell

// Pilha de navegação com voltar/avançar e restauração de estado de vista (§6.4).
Singleton {
    id: root

    readonly property int maxHistory: 50

    property var current: ({ page: "home", args: ({}), view: ({}) })
    property var backStack: []
    property var forwardStack: []
    property var captureViewFn: null

    readonly property string currentPage: root.current?.page ?? "home"
    readonly property var currentArgs: root.current?.args ?? ({})
    readonly property bool canGoBack: root.backStack.length > 0
    readonly property bool canGoForward: root.forwardStack.length > 0

    signal navigated(var entry, bool restored)

    function captureCurrentView(): var {
        if (typeof root.captureViewFn === "function") {
            const v = root.captureViewFn();
            if (v) return v;
        }
        return root.current?.view ?? ({});
    }

    function sameRoute(a, page, args): bool {
        if (!a || a.page !== page) return false;
        const left = JSON.stringify(a.args ?? {});
        const right = JSON.stringify(args ?? {});
        return left === right;
    }

    function go(page: string, args): void {
        const nextArgs = args ?? ({});
        if (sameRoute(root.current, page, nextArgs)) return;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextBack = root.backStack.slice();
        nextBack.push(savedCurrent);
        if (nextBack.length > root.maxHistory)
            nextBack.shift();

        root.backStack = nextBack;
        root.forwardStack = [];
        root.current = { page: page, args: nextArgs, view: ({}) };
        root.navigated(root.current, false);
    }

    function back(): void {
        if (!root.canGoBack) return;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextForward = root.forwardStack.slice();
        nextForward.push(savedCurrent);
        if (nextForward.length > root.maxHistory)
            nextForward.shift();

        const nextBack = root.backStack.slice();
        const target = nextBack.pop();

        root.backStack = nextBack;
        root.forwardStack = nextForward;
        root.current = target;
        root.navigated(root.current, true);
    }

    function forward(): void {
        if (!root.canGoForward) return;

        const savedCurrent = {
            page: root.current.page,
            args: root.current.args,
            view: captureCurrentView()
        };
        const nextBack = root.backStack.slice();
        nextBack.push(savedCurrent);
        if (nextBack.length > root.maxHistory)
            nextBack.shift();

        const nextForward = root.forwardStack.slice();
        const target = nextForward.pop();

        root.backStack = nextBack;
        root.forwardStack = nextForward;
        root.current = target;
        root.navigated(root.current, true);
    }

    function reset(page: string, args): void {
        root.backStack = [];
        root.forwardStack = [];
        root.current = { page: page || "home", args: args ?? ({}), view: ({}) };
        root.navigated(root.current, false);
    }
}
