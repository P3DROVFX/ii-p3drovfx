pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.clock.components
import qs.weather.components
import qs.weather.pages
import qs.weather.sheets
import "logic/WeatherLogic.js" as WL

/**
 * Main frame of ii Weather: top bar with view switcher, unit toggle & refresh,
 * collapsible left places rail, single-page Loader, side sheet host, compact chip bar
 * and bottom navigation, error banners, and keyboard shortcuts.
 */
FocusScope {
    id: root

    signal closeRequested()

    // ── Layout ──────────────────────────────────────────────────────────
    readonly property bool compact: root.width < WeatherStyle.compactMax
    readonly property bool canExpandRail: root.width >= WeatherStyle.wideMin
    readonly property bool railExpanded: root.canExpandRail && WeatherAppService.railExpanded
    readonly property real railWidth: root.railExpanded ? ClockStyle.railExpandedWidth : ClockStyle.railCollapsedWidth
    readonly property real sheetWidth: root.compact
        ? root.width - ClockStyle.paneGap * 2
        : Math.max(ClockStyle.sheetWidthMin, Math.min(ClockStyle.sheetWidth, root.width * 0.28))
    readonly property real pageLayoutWidth: Math.max(0, root.width - ClockStyle.paneGap * 2
        - (root.compact ? 0 : root.railWidth + ClockStyle.paneGap)
        - (sidePanel.open && !root.compact ? root.sheetWidth + ClockStyle.paneGap : 0))

    // ── State ───────────────────────────────────────────────────────────
    readonly property bool shown: root.Window.window?.visible ?? true
    property real now: Date.now()
    property string currentPage: "overview"
    property string shownPage: "overview"
    property bool settingsOpen: false
    property bool ready: false

    readonly property var selectedPlace: {
        const list = WeatherAppService.places || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === WeatherAppService.selectedId) return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property string placeLabel: root.selectedPlace?.name && root.selectedPlace.name.length > 0
        ? root.selectedPlace.name
        : Translation.tr("My location")

    readonly property string tempUnit: WeatherAppService.settings?.units?.temp ?? "C"
    readonly property bool hasPlaces: (WeatherAppService.places?.length ?? 0) > 0
    readonly property bool isBusy: WeatherAppService.loading || WeatherAppService.refreshing

    readonly property var viewTabs: WeatherStyle.views.map(v => ({
        id: v.id,
        icon: v.icon,
        label: Translation.tr(v.label)
    }))

    readonly property var pageComponents: ({
        overview: overviewComponent,
        forecast: forecastComponent,
        air: airComponent,
        map: mapComponent
    })

    readonly property string topTitle: {
        if (root.settingsOpen) return Translation.tr("Settings");
        if (root.currentPage === "forecast") return Translation.tr("Forecast");
        if (root.currentPage === "air") return Translation.tr("Air quality");
        if (root.currentPage === "map") return Translation.tr("Map");
        return Translation.tr("Weather");
    }

    readonly property string topSubtitle: {
        if (root.settingsOpen) return Translation.tr("Units, refresh and your OpenWeather key");
        if (!root.hasPlaces) return "";
        const b = WeatherAppService.selected;
        if (WeatherAppService.refreshing || WeatherAppService.loading) {
            return Translation.tr("%1 · Updating…").arg(root.placeLabel);
        }
        if (WeatherAppService.offline && b && b.fetchedAt) {
            const d = new Date(b.fetchedAt);
            const hhmm = WL.pad2(d.getHours()) + ":" + WL.pad2(d.getMinutes());
            return Translation.tr("%1 · Offline, data from %2").arg(root.placeLabel).arg(hhmm);
        }
        if (root.currentPage === "forecast") {
            return Translation.tr("%1 · Next 5 days, 3-hour steps").arg(root.placeLabel);
        }
        if (root.currentPage === "air") {
            const aqi = Number(b?.air?.aqi ?? 0);
            if (aqi > 0) {
                return Translation.tr("%1 · Index %2 of 5, %3")
                    .arg(root.placeLabel).arg(aqi).arg(Translation.tr(WL.aqiLabel(aqi)));
            }
            return root.placeLabel;
        }
        if (root.currentPage === "map") {
            const layer = WeatherAppService.settings?.map?.layer ?? "precipitation_new";
            const names = {
                "precipitation_new": Translation.tr("Precipitation"),
                "clouds_new": Translation.tr("Clouds"),
                "wind_new": Translation.tr("Wind"),
                "temp_new": Translation.tr("Temperature"),
                "pressure_new": Translation.tr("Pressure")
            };
            return Translation.tr("%1 · %2 layer").arg(root.placeLabel).arg(names[layer] ?? Translation.tr("Precipitation"));
        }
        if (b && b.current) {
            const d = new Date(b.fetchedAt || Date.now());
            const hhmm = WL.pad2(d.getHours()) + ":" + WL.pad2(d.getMinutes());
            return Translation.tr("%1 · %2 · Updated %3")
                .arg(root.placeLabel)
                .arg(b.current.desc || "")
                .arg(hhmm);
        }
        return root.placeLabel;
    }

    // Banner priority: 401 (only on Map, since Overview/Forecast/Air use keyless Open-Meteo) > 429 > offline
    readonly property string activeBanner: {
        if (root.settingsOpen) return "";
        if (WeatherAppService.authError && root.currentPage === "map") return "auth401";
        if (WeatherAppService.rateLimited) return "rate429";
        if (WeatherAppService.offline) return "offline";
        return "";
    }

    Binding {
        target: WeatherAppService
        property: "shown"
        value: root.shown
    }

    Timer {
        interval: 30000
        repeat: true
        running: root.shown
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    function consumePending(): void {
        if (!root.ready) return;
        const pending = GlobalStates.weatherAppPendingPage;
        GlobalStates.weatherAppPendingPage = "";
        if (pending === "settings") {
            root.openSettings();
            return;
        }
        if (pending.length > 0 && root.pageComponents[pending]) {
            root.settingsOpen = false;
            root.selectPage(pending);
        }
    }

    function selectPage(pageId: string): void {
        if (!root.pageComponents[pageId]) return;
        root.settingsOpen = false;
        WeatherAppService.setPage(pageId);
        if (pageId !== root.currentPage) {
            sidePanel.closeNow();
            root.currentPage = pageId;
        }
    }

    function openSettings(): void {
        sidePanel.closeNow();
        root.settingsOpen = true;
    }

    function toggleSettings(): void {
        if (root.settingsOpen) root.settingsOpen = false;
        else root.openSettings();
    }

    function openAddPlace(): void {
        if ((WeatherAppService.places?.length ?? 0) >= 10) return;
        sidePanel.show(addPlaceSheetComponent, {});
    }

    function openPlaceMenu(placeId: string): void {
        sidePanel.show(placeMenuSheetComponent, { placeId: placeId });
    }

    function stepPlace(delta: int): void {
        const list = WeatherAppService.places || [];
        if (list.length <= 1) return;
        let idx = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === WeatherAppService.selectedId) {
                idx = i;
                break;
            }
        }
        const nextIdx = (idx + delta + list.length) % list.length;
        WeatherAppService.select(list[nextIdx].id);
    }

    Component.onCompleted: {
        const saved = WeatherAppService.currentPage;
        if (root.pageComponents[saved]) {
            root.currentPage = saved;
            root.shownPage = saved;
        }
        root.ready = true;
        root.consumePending();
    }

    onCurrentPageChanged: {
        if (root.currentPage === root.shownPage) return;
        if (ClockStyle.reducedMotion) {
            root.shownPage = root.currentPage;
            return;
        }
        pageSwitch.restart();
    }

    onShownChanged: {
        if (root.shown) {
            root.consumePending();
            Qt.callLater(() => root.forceActiveFocus());
        } else {
            sidePanel.closeNow();
        }
    }

    Connections {
        target: GlobalStates
        function onWeatherAppPendingPageChanged() {
            if (GlobalStates.weatherAppPendingPage.length > 0)
                root.consumePending();
        }
    }

    Connections {
        target: WeatherAppService
        function onReadyChanged() {
            if (WeatherAppService.ready && GlobalStates.weatherAppPendingPage.length === 0
                && root.pageComponents[WeatherAppService.currentPage]) {
                root.currentPage = WeatherAppService.currentPage;
                root.shownPage = WeatherAppService.currentPage;
            }
        }
    }

    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            if (root.Window.window && !root.Window.window.activeFocusItem)
                Qt.callLater(() => root.forceActiveFocus());
        }
    }

    Connections {
        target: sidePanel
        function onClosed() {
            Qt.callLater(() => {
                if (pageLoader.item) pageLoader.item.forceActiveFocus();
                else root.forceActiveFocus();
            });
        }
    }

    Keys.onPressed: event => {
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (ctrl && event.key === Qt.Key_1) {
            root.selectPage("overview");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_2) {
            root.selectPage("forecast");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_3) {
            root.selectPage("air");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_4) {
            root.selectPage("map");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_Comma) {
            root.toggleSettings();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_R) {
            WeatherAppService.refresh(true);
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_N) {
            root.openAddPlace();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_Up) {
            root.stepPlace(-1);
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_Down) {
            root.stepPlace(1);
            event.accepted = true;
        } else if (ctrl && (event.key === Qt.Key_W || event.key === Qt.Key_Q)) {
            root.closeRequested();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape && sidePanel.open) {
            sidePanel.close();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape && root.settingsOpen) {
            root.settingsOpen = false;
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape && pageLoader.item?.handleEscape()) {
            event.accepted = true;
        }
    }

    SequentialAnimation {
        id: pageSwitch

        NumberAnimation {
            target: pageHost
            property: "opacity"
            to: 0
            duration: ClockStyle.motionExit.duration / 2
            easing.type: Easing.BezierSpline
            easing.bezierCurve: ClockStyle.motionExit.bezierCurve
        }
        ScriptAction {
            script: {
                root.shownPage = root.currentPage;
                pageTranslate.y = ClockStyle.enterOffset;
            }
        }
        ParallelAnimation {
            NumberAnimation {
                target: pageHost
                property: "opacity"
                to: 1
                duration: ClockStyle.motionEnter.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: ClockStyle.motionEnter.bezierCurve
            }
            NumberAnimation {
                target: pageTranslate
                property: "y"
                to: 0
                duration: ClockStyle.motionDefault.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: ClockStyle.motionDefault.bezierCurve
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: WeatherStyle.colBackground
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: ClockStyle.paneGap
        anchors.topMargin: ClockStyle.gapTiny
        spacing: ClockStyle.gapTiny

        // ── Top bar ─────────────────────────────────────────────────────
        ClockTopBar {
            Layout.fillWidth: true
            title: root.topTitle
            subtitle: root.topSubtitle
            subtitleOpacity: pageHost.opacity
            showBack: false
            showRailToggle: !root.compact && root.canExpandRail
            railExpanded: root.railExpanded
            onBackRequested: root.settingsOpen = false
            onRailToggled: WeatherAppService.setRailExpanded(!WeatherAppService.railExpanded)
            onCloseRequested: root.closeRequested()

            // 1. Connected views switcher (stays visible even in Settings, matching prototype)
            WeatherSegmented {
                visible: !root.compact && root.hasPlaces
                currentId: root.settingsOpen ? "" : root.currentPage
                iconOnly: root.width < WeatherStyle.topBarIconOnlyMax
                items: root.viewTabs
                onSelected: id => root.selectPage(id)
            }

            // 2. Unit toggle °C / °F (circular 44x44 tonal button matching prototype)
            RippleButton {
                visible: root.hasPlaces
                implicitWidth: ClockStyle.buttonHeight
                implicitHeight: ClockStyle.buttonHeight
                buttonRadius: WeatherStyle.pill(ClockStyle.buttonHeight)
                buttonRadiusPressed: WeatherStyle.radiusSmall
                colBackground: WeatherStyle.colLayer1
                colBackgroundHover: WeatherStyle.colLayer2
                colRipple: ClockStyle.colRailRowActive
                onClicked: WeatherAppService.setUnit("temp", root.tempUnit === "F" ? "C" : "F")

                contentItem: Item {
                    StyledText {
                        anchors.centerIn: parent
                        text: root.tempUnit === "F" ? "°F" : "°C"
                        font.family: WeatherStyle.fontMain
                        font.pixelSize: 15
                        font.weight: Font.Bold
                        color: WeatherStyle.colOnSurface
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Switch temperature unit")
                }
            }

            // 3. Refresh button (circular 44x44, rotates progress_activity only while busy)
            RippleButton {
                visible: root.hasPlaces
                implicitWidth: ClockStyle.buttonHeight
                implicitHeight: ClockStyle.buttonHeight
                buttonRadius: WeatherStyle.pill(ClockStyle.buttonHeight)
                buttonRadiusPressed: WeatherStyle.radiusSmall
                colBackground: WeatherStyle.colLayer1
                colBackgroundHover: WeatherStyle.colLayer2
                colRipple: ClockStyle.colRailRowActive
                onClicked: WeatherAppService.refresh(true)

                contentItem: Item {
                    MaterialSymbol {
                        id: refreshSym
                        anchors.centerIn: parent
                        text: root.isBusy ? "progress_activity" : "refresh"
                        iconSize: 22
                        color: WeatherStyle.colOnSurface

                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: 900
                            loops: Animation.Infinite
                            running: root.isBusy && root.shown
                            onRunningChanged: {
                                if (!running) refreshSym.rotation = 0;
                            }
                        }
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Refresh (Ctrl+R)")
                }
            }

            // Settings button in compact mode (since rail is hidden)
            ClockIconButton {
                visible: root.compact && !root.settingsOpen
                symbol: "settings"
                tooltip: Translation.tr("Settings (Ctrl+,)")
                onClicked: root.openSettings()
            }
        }

        // Indeterminate bar below top bar only on initial load
        StyledIndeterminateProgressBar {
            Layout.fillWidth: true
            visible: WeatherAppService.loading && !WeatherAppService.selected && !root.settingsOpen
        }

        // Compact places chip strip (< 700 px)
        Flickable {
            visible: root.compact && !root.settingsOpen && root.hasPlaces
            Layout.fillWidth: true
            implicitHeight: 40
            clip: true
            contentWidth: compactChipsRow.implicitWidth
            contentHeight: height
            boundsBehavior: Flickable.StopAtBounds

            RowLayout {
                id: compactChipsRow
                height: parent.height
                spacing: 6

                Repeater {
                    model: WeatherAppService.places

                    delegate: ClockChip {
                        required property var modelData
                        symbol: modelData.kind === "location" ? "my_location" : "location_on"
                        label: modelData.name || Translation.tr("My location")
                        selected: modelData.id === WeatherAppService.selectedId
                        onClicked: WeatherAppService.select(modelData.id)
                    }
                }

                ClockIconButton {
                    symbol: "add"
                    size: 36
                    iconSize: 20
                    enabled: (WeatherAppService.places?.length ?? 0) < 10
                    colBackground: WeatherStyle.colLayer2
                    tooltip: Translation.tr("Add place")
                    onClicked: root.openAddPlace()
                }
            }
        }

        // ── Main body: Rail + Page + Side Sheet ─────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            WeatherPlaceRail {
                Layout.fillHeight: true
                Layout.preferredWidth: root.railWidth
                Layout.rightMargin: ClockStyle.paneGap
                visible: !root.compact
                places: WeatherAppService.places
                selectedId: WeatherAppService.selectedId
                tempUnit: root.tempUnit
                expanded: root.railExpanded
                settingsOpen: root.settingsOpen
                canAddPlace: (WeatherAppService.places?.length ?? 0) < 10
                onPlaceSelected: id => {
                    root.settingsOpen = false;
                    WeatherAppService.select(id);
                }
                onPlaceMenuRequested: id => root.openPlaceMenu(id)
                onAddPlaceRequested: root.openAddPlace()
                onSettingsRequested: root.toggleSettings()

                Behavior on Layout.preferredWidth {
                    enabled: !ClockStyle.reducedMotion
                    animation: ClockStyle.motionFast.numberAnimation.createObject(this)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !(root.compact && sidePanel.open)
                spacing: WeatherStyle.tileGap

                // Global error/offline banner (priority 401 > 429 > offline)
                WeatherBanner {
                    visible: root.activeBanner.length > 0
                    tone: root.activeBanner === "auth401" ? "error" : "tertiary"
                    symbol: root.activeBanner === "auth401" ? "key_off"
                        : root.activeBanner === "rate429" ? "hourglass_top"
                        : "cloud_off"
                    title: root.activeBanner === "auth401" ? Translation.tr("Key not accepted (401)")
                        : root.activeBanner === "rate429" ? Translation.tr("Too many requests (429)")
                        : Translation.tr("No connection")
                    subtitle: root.activeBanner === "auth401" ? Translation.tr("Check your OpenWeather API key in Settings.")
                        : root.activeBanner === "rate429" ? Translation.tr("Paused for 60 seconds before retrying.")
                        : Translation.tr("Showing saved data until connection returns.")
                    actionLabel: root.activeBanner === "auth401" ? Translation.tr("Settings")
                        : (root.activeBanner === "offline" ? Translation.tr("Retry") : "")
                    actionSymbol: root.activeBanner === "auth401" ? "settings"
                        : (root.activeBanner === "offline" ? "refresh" : "")
                    onActionTriggered: {
                        if (root.activeBanner === "auth401") root.openSettings();
                        else if (root.activeBanner === "offline") WeatherAppService.refresh(true);
                    }
                }

                Item {
                    id: pageArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    Item {
                        id: pageHost
                        anchors.fill: parent
                        transform: Translate { id: pageTranslate }

                        Loader {
                            id: pageLoader
                            anchors.fill: parent
                            focus: !root.settingsOpen && !sidePanel.open
                            visible: !root.settingsOpen || settingsLoader.progress < 1
                            enabled: !root.settingsOpen
                            sourceComponent: !WeatherAppService.ready ? null
                                : !root.hasPlaces ? emptyPlacesComponent
                                : (root.pageComponents[root.shownPage] ?? overviewComponent)
                        }
                    }

                    // Settings slides over the page (same as Vitals/Clock)
                    Loader {
                        id: settingsLoader
                        property real progress: root.settingsOpen ? 1 : 0

                        anchors.fill: parent
                        active: root.settingsOpen || progress > 0
                        visible: progress > 0
                        z: 10
                        opacity: progress

                        Behavior on progress {
                            enabled: !ClockStyle.reducedMotion
                            NumberAnimation {
                                duration: root.settingsOpen ? ClockStyle.motionEnter.duration : ClockStyle.motionExit.duration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: root.settingsOpen
                                    ? Appearance.animationCurves.emphasizedDecel
                                    : Appearance.animationCurves.emphasizedAccel
                            }
                        }

                        sourceComponent: SettingsPage {
                            compact: root.compact
                            layoutWidth: root.pageLayoutWidth
                            panels: sidePanel
                            now: root.now
                        }

                        transform: Translate {
                            x: (1 - settingsLoader.progress) * Math.min(pageArea.width * 0.1, 96)
                        }
                    }
                }

                // Bottom navigation bar in compact mode
                ClockNavigation {
                    Layout.fillWidth: true
                    visible: root.compact && root.hasPlaces && !root.settingsOpen
                    tabs: root.viewTabs
                    currentTab: root.currentPage
                    onSelected: tabId => root.selectPage(tabId)
                }
            }

            // Side sheet slot (Add place / Place menu)
            Item {
                id: sheetSlot
                Layout.fillHeight: true
                Layout.preferredWidth: sidePanel.open ? root.sheetWidth + (root.compact ? 0 : ClockStyle.paneGap) : 0
                visible: Layout.preferredWidth > 1
                clip: true

                Behavior on Layout.preferredWidth {
                    enabled: !ClockStyle.reducedMotion
                    animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
                }

                ClockSidePanel {
                    id: sidePanel
                    anchors {
                        top: parent.top
                        bottom: parent.bottom
                        right: parent.right
                    }
                    width: root.sheetWidth
                }
            }
        }
    }

    // ── Page & Sheet Components ─────────────────────────────────────────
    Component {
        id: emptyPlacesComponent
        EmptyPage {
            mode: "noPlaces"
            compact: root.compact
            layoutWidth: root.pageLayoutWidth
            panels: sidePanel
            now: root.now
            onAddPlaceRequested: root.openAddPlace()
            onSettingsRequested: root.openSettings()
        }
    }

    Component {
        id: overviewComponent
        OverviewPage {
            compact: root.compact
            layoutWidth: root.pageLayoutWidth
            panels: sidePanel
            now: root.now
            onPageRequested: p => root.selectPage(p)
            onAddPlaceRequested: root.openAddPlace()
            onSettingsRequested: root.openSettings()
        }
    }

    Component {
        id: forecastComponent
        ForecastPage {
            compact: root.compact
            layoutWidth: root.pageLayoutWidth
            panels: sidePanel
            now: root.now
            onPageRequested: p => root.selectPage(p)
        }
    }

    Component {
        id: airComponent
        AirPage {
            compact: root.compact
            layoutWidth: root.pageLayoutWidth
            panels: sidePanel
            now: root.now
            onPageRequested: p => root.selectPage(p)
        }
    }

    Component {
        id: mapComponent
        MapPage {
            compact: root.compact
            layoutWidth: root.pageLayoutWidth
            panels: sidePanel
            now: root.now
            onPageRequested: p => root.selectPage(p)
            onSettingsRequested: root.openSettings()
        }
    }

    Component {
        id: addPlaceSheetComponent
        AddPlaceSheet {}
    }

    Component {
        id: placeMenuSheetComponent
        PlaceMenuSheet {}
    }
}
