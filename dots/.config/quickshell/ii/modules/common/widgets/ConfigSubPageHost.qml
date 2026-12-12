import QtQuick
import Quickshell
import qs.modules.common

/**
 * Slide-in sub-page overlay shared by settings pages that host widget config
 * sub-pages. Fill the page root with it (z above the main content) and bind
 * the main content's opacity to `slideProgress` for the cross-fade.
 * Sub-pages are expected to expose `showBackButton` and a `goBack` signal
 * (ContentPage does).
 */
Item {
    id: host

    // URL of the open sub-page; empty = closed. Resolve relative paths at the
    // call site (Qt.resolvedUrl) so they stay relative to the caller's file.
    property url activeSubPage: ""
    property bool asynchronous: true
    readonly property bool isOpen: activeSubPage.toString() !== ""
    readonly property Item subPageItem: subPageLoader.current ? subPageLoader.item : null
    signal subPageLoaded(var item)
    signal navigationChanged()
    // The Settings window uses this path to keep nested configuration pages
    // in the local mouse-back history (for example Drive -> Advanced Drive).
    readonly property var navigationPath: {
        const first = activeSubPage.toString();
        if (first === "")
            return [];

        const path = [first];
        const nested = host.nestedHost;
        if (nested && nested.navigationPath.length > 0)
            return path.concat(nested.navigationPath);
        return path;
    }

    // Hosts announce themselves to the nearest host above them, or to the
    // Settings window when there is none. Finding them used to be a binding
    // that walked the whole sub-page tree, and re-ran for every item added
    // to it while the page was being built.
    property var nestedHosts: []
    property var registeredWith: null

    readonly property Item nestedHost: {
        const page = host.subPageItem;
        if (!page)
            return null;
        if (page.navigationPath !== undefined && page !== host)
            return page;
        for (const nested of host.nestedHosts) {
            if (nested && host.isWithin(nested, page))
                return nested;
        }
        return null;
    }

    function isWithin(node, ancestor) {
        for (let p = node; p; p = p.parent) {
            if (p === ancestor)
                return true;
        }
        return false;
    }

    function registerNestedHost(nested) {
        if (host.nestedHosts.indexOf(nested) === -1)
            host.nestedHosts = host.nestedHosts.concat([nested]);
    }

    function unregisterNestedHost(nested) {
        if (host.nestedHosts.indexOf(nested) !== -1)
            host.nestedHosts = host.nestedHosts.filter(entry => entry !== nested);
    }

    Component.onCompleted: {
        for (let p = host.parent; p; p = p.parent) {
            if (typeof p.registerNestedHost === "function") {
                p.registerNestedHost(host);
                host.registeredWith = p;
                return;
            }
        }
        const win = host.QsWindow.window?.settingsController;
        if (win && typeof win.registerSubPageHost === "function") {
            win.registerSubPageHost(host);
            host.registeredWith = win;
        }
    }

    Component.onDestruction: {
        const owner = host.registeredWith;
        if (!owner)
            return;
        if (typeof owner.unregisterNestedHost === "function")
            owner.unregisterNestedHost(host);
        else if (typeof owner.unregisterSubPageHost === "function")
            owner.unregisterSubPageHost(host);
    }
    // 1 when closed, 0 when fully open — bind the main page's opacity to this
    readonly property real slideProgress: width > 0 ? slider.x / width : 1

    function open(url) {
        activeSubPage = url;
    }

    function close() {
        activeSubPage = "";
    }

    function dismissFailedPage() {
        if (!subPageLoader.current || subPageLoader.status !== Loader.Error)
            return;
        const controller = host.QsWindow.window?.settingsController;
        if (controller)
            controller.finishNavigationRestore();
        host.close();
    }

    function requestBack() {
        const win = host.QsWindow.window?.settingsController;
        if (win && win.navigateBack !== undefined && win.navigateBack())
            return;
        host.close();
    }

    // Keep the remaining path until the new page and its nested host
    // exist. A single callLater is too early for an asynchronous Loader.
    property var pendingPath: null

    function restoreNavigationPath(path) {
        const entries = Array.isArray(path) ? path : [];
        const next = entries.length ? entries[0] : "";
        activeSubPage = next;
        pendingPath = next ? entries.slice(1) : null;
        applyPendingPath();
    }

    function applyPendingPath() {
        if (pendingPath === null || subPageLoader.status !== Loader.Ready || !nestedHost)
            return;
        const path = pendingPath;
        pendingPath = null;
        if (nestedHost.restoreNavigationPath)
            nestedHost.restoreNavigationPath(path);
    }

    onNestedHostChanged: Qt.callLater(host.applyPendingPath)

    // Keep the host interactive while the close animation is leaving the
    // screen. Without this, the page underneath becomes hover/clickable for
    // the last frames of every sub-page transition.
    enabled: isOpen || slider.overlayActive
    onIsOpenChanged: {
        if (isOpen)
            slider.overlayActive = true;
    }
    onActiveSubPageChanged: {
        pendingPath = null;
        subPageLoader.syncSource();
        host.navigationChanged();
    }

    // Cover the entire host, including the area left behind while the page
    // slides closed. The loaded page is declared after this shield and stays
    // above it, so its controls remain usable while the parent page cannot
    // receive hover/click events.
    MouseArea {
        anchors.fill: parent
        enabled: host.enabled
        visible: host.enabled
        hoverEnabled: true
        // Leave the mouse side button for SettingsWindow's local history
        // handler. Normal buttons are still blocked from reaching the page
        // underneath while the sub-page is open or closing.
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: event => event.accepted = true
    }

    Item {
        id: slider
        z: 1

        // overlayActive stays true during the close animation (until x reaches width)
        property bool overlayActive: host.isOpen

        width: parent.width
        height: parent.height
        y: 0
        onXChanged: {
            if (!host.isOpen && x >= slider.width - 1)
                overlayActive = false;

        }
        // Open: x=0. Closed: x=width (off-screen right).
        x: host.isOpen ? 0 : slider.width

        Loader {
            id: subPageLoader

            anchors.fill: parent
            // Let Qt finish an in-flight incubation before changing its URL.
            // An obsolete result must never consume the new page's setup.
            // Loader.source resolves relative URLs. Compare the requested
            // URLs before resolution so relative callers work as well.
            property url requestedSource: ""
            readonly property bool current: requestedSource.toString() === host.activeSubPage.toString()
            asynchronous: host.asynchronous
            visible: current && status === Loader.Ready

            function syncSource() {
                if (status === Loader.Loading)
                    return;
                requestedSource = host.activeSubPage;
                source = requestedSource;
            }

            Component.onCompleted: syncSource()
            onStatusChanged: {
                if (!current && (status === Loader.Ready || status === Loader.Error)) {
                    Qt.callLater(subPageLoader.syncSource);
                    return;
                }
                if (status === Loader.Error) {
                    console.error("[Settings] cannot load subpage", source);
                    Qt.callLater(host.dismissFailedPage);
                }
            }
            onLoaded: {
                if (!current)
                    return;
                if (item.hasOwnProperty("showBackButton"))
                    item.showBackButton = true;

                if (item.goBack !== undefined)
                    item.goBack.connect(host.requestBack);

                host.subPageLoaded(item);
                host.applyPendingPath();
            }
        }

        Behavior on x {
            NumberAnimation {
                duration: Appearance.animation.elementMove.duration
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
            }

        }

    }

}
