import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.network

/**
 * Wi-Fi, Bluetooth, hotspot and wired settings, on one page.
 *
 * Each tab lives in its own file under configs/network/ and is built only
 * while it is the visible tab. Those files are indexed for search through the
 * page's `searchSources`, so a hit inside a tab that isn't open still arrives
 * here — `focusSectionTab` then brings the tab that owns the section forward.
 */
Item {
    id: root
    anchors.fill: parent

    property alias activeSubPage: subPageOverlay.activeSubPage

    // How the settings window restores a page's scroll position.
    property real contentY: 0

    /**
     * The wired tab is only built where there is a socket to talk about, so the
     * list is computed rather than fixed. The port is appended last so that
     * unplugging a USB adapter cannot renumber the three tabs that are always
     * there.
     */
    readonly property var tabs: NetworkState.hasWiredDevice
        ? [...root.baseTabs, root.wiredTab] : root.baseTabs

    readonly property var baseTabs: [
        {
            "key": "wifi",
            "source": "network/WifiTab.qml",
            "icon": "wifi",
            "name": Translation.tr("Wi-Fi"),
            "sections": [Translation.tr("Wi-Fi"), Translation.tr("Connected network"),
                Translation.tr("Available networks"), Translation.tr("Saved networks"),
                Translation.tr("Hidden network"), Translation.tr("Connection details")]
        },
        {
            "key": "bluetooth",
            "source": "network/BluetoothTab.qml",
            "icon": "bluetooth",
            "name": Translation.tr("Bluetooth"),
            "sections": [Translation.tr("Bluetooth"), Translation.tr("Connected"),
                Translation.tr("Nearby devices"), Translation.tr("Paired devices"),
                Translation.tr("BudsLink"), Translation.tr("Earbuds"), Translation.tr("Noise control")]
        },
        {
            "key": "hotspot",
            "source": "network/HotspotTab.qml",
            "icon": "wifi_tethering",
            "name": Translation.tr("Hotspot"),
            "sections": [Translation.tr("Hotspot"), Translation.tr("Access point"),
                Translation.tr("Connected devices")]
        }
    ]

    readonly property var wiredTab: ({
        "key": "wired",
        "source": "network/WiredTab.qml",
        "icon": "settings_ethernet",
        "name": Translation.tr("Wired"),
        "sections": [Translation.tr("Ethernet ports"), Translation.tr("Saved connections"),
            Translation.tr("Addressing")]
    })

    readonly property Item currentPage: tabLoader.item

    readonly property string currentSearch: SearchRegistry.currentSearch

    // A search result or a deep link only names a section. Bring the tab that
    // owns it forward, or the highlight plays out on a page nobody can see.
    function focusSectionTab(title: string): void {
        if (!title || title.length === 0)
            return;
        const needle = title.toLowerCase();
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].sections.some(section => section.toLowerCase() === needle)) {
                root.selectTab(i);
                return;
            }
        }
    }

    /** The tab on screen. The tiles and the loader both read it. */
    property int wantedTab: 0

    // Let the remembered tab and a deep link settle before incubating any
    // page, so the way to the chosen tab never starts Wi-Fi scans or builds
    // the Bluetooth/hotspot pages it passes through.
    property bool tabLoadArmed: false
    onWantedTabChanged: root.scheduleTab()

    function scheduleTab(): void {
        root.tabLoadArmed = false;
        tabActivation.restart();
    }

    Timer {
        id: tabActivation
        interval: 16
        onTriggered: root.tabLoadArmed = true
    }

    function selectTab(index: int): void {
        if (index < 0 || index >= root.tabs.length)
            return;
        root.wantedTab = index;
        GlobalStates.settingsNetworkTab = index;
    }

    // Unplugging the USB adapter takes the Wired tab away from under the page.
    onTabsChanged: if (root.wantedTab >= root.tabs.length) root.wantedTab = 0

    onContentYChanged: {
        const page = root.currentPage;
        if (page && page.contentY !== undefined)
            page.contentY = root.contentY;
    }
    onCurrentSearchChanged: root.focusSectionTab(root.currentSearch)

    // Come back to the tab this page was left on, but let a deep link or a
    // search hit override it — those name a section and mean to go there.
    Component.onCompleted: {
        const remembered = GlobalStates.settingsNetworkTab;
        root.selectTab(remembered >= 0 && remembered < root.tabs.length ? remembered : 0);
        root.focusSectionTab(SearchRegistry.currentSearch);
        root.scheduleTab();
    }

    NetworkTabTiles {
        id: tabTiles
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
        }
        // Opacity is for looks; this is what takes the tiles out of input
        // while a sub-page covers them.
        visible: root.tabs.length > 1 && subPageOverlay.slideProgress > 0
        enabled: subPageOverlay.slideProgress > 0
        height: root.tabs.length > 1 ? tabTiles.implicitHeight : 0
        opacity: subPageOverlay.slideProgress
        tabs: root.tabs
        currentIndex: root.wantedTab
        onTabClicked: index => root.selectTab(index)
    }

    Item {
        id: tabHost


        anchors {
            top: tabTiles.bottom
            topMargin: tabTiles.visible ? 8 : 0
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        opacity: subPageOverlay.slideProgress
        visible: opacity > 0

        Loader {
            id: tabLoader
            anchors.fill: parent
            active: root.tabLoadArmed
            asynchronous: true
            source: root.tabs[root.wantedTab]
                ? Qt.resolvedUrl(root.tabs[root.wantedTab].source) : ""
            // A fresh tab already starts at the top, so only a restored position
            // is carried over. Writing 0 as well would undo a deep link, which
            // finds and scrolls to its target while the tab is still incubating.
            onLoaded: {
                if (item.contentY !== undefined && root.contentY !== 0)
                    item.contentY = root.contentY;
            }
        }

        Connections {
            target: tabLoader.item
            ignoreUnknownSignals: true

            function onOpenSubPage(page): void {
                root.activeSubPage = page;
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
