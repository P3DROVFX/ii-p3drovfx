pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.ii.overview as Overview
import qs.modules.ii.overview.resultRows as Rows
import qs.services

// A close-up for appearance, or a whole desktop for placement. None of the
// sample results has an execution handler, a search backend or a key binding.
Item {
    id: preview

    property string scene: "results"
    readonly property bool sizing: scene === "searchSize" || scene === "toolSize"
    readonly property bool tools: scene === "tools" || scene === "toolSize"
    readonly property bool opening: scene === "opening"
    readonly property bool apps: opening && Config.options.search.alwaysListApps
    readonly property bool suggest: opening && !apps && Config.options.search.suggestions.enable
    readonly property bool centered: Config.options.search.positionStyle === "center"
    readonly property bool bottomBar: Config.options.bar.bottom && !Config.options.bar.vertical
    readonly property bool expressive: Config.options.search.appearance.resultsStyle === "expressive"
    readonly property bool hero: !opening && !tools && (expressive || Config.options.search.bestMatch.enable)
    readonly property real screenWidth: Screen.width || 1920
    readonly property real screenHeight: Screen.height || 1080
    readonly property string animationStyle: Config.options.overview.animationStyle
    readonly property bool zoomOnly: centered || Config.options.search.suggestions.enable
    readonly property bool zoom: zoomOnly || animationStyle === "zoom"
    readonly property bool animate: !Appearance.reducedMotion && animationStyle !== "none"

    // Mirrors the entrance in Overview.qml, including the centered/idle override.
    function replay() {
        entrance.stop();
        surface.opacity = 1;
        slide.y = 0;
        if (!animate || sizing || tools)
            return;
        entrance.restart();
    }
    onAnimationStyleChanged: replay()
    onSceneChanged: replay()

    ParallelAnimation {
        id: entrance
        NumberAnimation {
            target: slide
            property: "y"
            from: (preview.bottomBar ? 1 : -1) * (preview.zoomOnly ? 0 : preview.zoom ? 20 : surface.height + 60)
            to: 0
            duration: Math.round(420 * Appearance.animMultiplier)
            easing.type: preview.animationStyle === "bounce" ? Easing.OutBack : Easing.OutCubic
            easing.overshoot: 1.2
        }
        NumberAnimation {
            target: surface
            property: "opacity"
            from: 0
            to: 1
            duration: Math.round(420 * Appearance.animMultiplier)
            easing.type: Easing.OutCubic
        }
    }

    ClippingRectangle {
        id: desktop
        anchors.centerIn: parent
        readonly property real fit: Math.min(preview.width / preview.screenWidth, preview.height / preview.screenHeight)
        width: preview.sizing ? preview.screenWidth * fit : preview.width
        height: preview.sizing ? preview.screenHeight * fit : preview.height
        radius: Appearance.rounding.verylarge
        color: Appearance.colors.colLayer1Base

        ColorsWallpaperImage { anchors.fill: parent }
        Rectangle {
            anchors.fill: parent
            color: Appearance.m3colors.m3surface
            opacity: 0.24
        }

        HoverHandler {
            enabled: preview.sizing && preview.centered
            cursorShape: Qt.SizeVerCursor
        }
        DragHandler {
            target: null
            enabled: preview.sizing && preview.centered
            xAxis.enabled: false
            property real startRatio
            onActiveChanged: {
                if (active)
                    startRatio = (surface.y + 29) / preview.screenHeight;
            }
            onActiveTranslationChanged: {
                if (!active || desktop.height <= 0)
                    return;
                const ratio = startRatio + activeTranslation.y / desktop.height;
                Config.options.search.centerVerticalRatio = Math.max(10, Math.min(90, Math.round(ratio * 100))) / 100;
            }
        }

        // Keep the logical viewport fixed during sizing. Fitting each panel to
        // the available width would make the width and height sliders look inert.
        Item {
            id: viewport
            anchors.centerIn: parent
            width: preview.sizing ? preview.screenWidth : surface.width
            height: preview.sizing ? preview.screenHeight : surface.height
            scale: preview.sizing ? desktop.fit
                : Math.max(0, Math.min(1, (desktop.width - 36) / width, (desktop.height - 32) / height))

            ClippingRectangle {
                id: surface
                enabled: false
                readonly property real preferredWidth: preview.tools ? Config.options.search.appearance.panelWidth
                    : preview.opening && !preview.apps && !preview.suggest ? Appearance.sizes.searchWidthCollapsed + 64
                    : Config.options.search.baseWidth
                width: preview.sizing ? Math.min(preferredWidth, preview.screenWidth - 32)
                    : preview.tools ? 760 : Math.max(420, Math.min(690, preferredWidth))
                height: preview.scene === "searchSize" ? Math.min(preview.screenHeight - 40, Config.options.search.baseHeight)
                    : Math.min(preview.screenHeight - 40, header.height + 8 + (body.active ? body.implicitHeight + 10 : 0))
                x: (viewport.width - width) / 2
                readonly property real lowest: Math.max(20, viewport.height - height - 20)
                y: !preview.sizing ? 0 : preview.centered
                    ? Math.max(20, Math.min(lowest, viewport.height * Config.options.search.centerVerticalRatio - 29))
                    : preview.bottomBar ? lowest : 20
                radius: Appearance.rounding.verylarge
                color: Appearance.m3colors.m3surfaceContainer
                transform: [
                    Translate { id: slide },
                    Scale {
                        origin.x: surface.width / 2
                        origin.y: surface.height / 2
                        xScale: preview.zoom ? 0.92 + 0.08 * surface.opacity : 1
                        yScale: xScale
                    }
                ]

                Rectangle {
                    anchors.fill: parent
                    color: preview.tools ? Appearance.colors.colBackgroundSurfaceContainerAccent
                                         : Appearance.colors.colBackgroundSurfaceContainer
                }

                Overview.SearchBar {
                    id: header
                    x: 10
                    y: preview.bottomBar && preview.sizing ? surface.height - height - 4 : 4
                    width: surface.width - 20
                    height: implicitHeight
                    activePanelMode: preview.tools
                    activePanel: preview.tools ? { searchIcon: "emoji_symbols", searchShape: "Clover4Leaf" } : null
                    showSuggestionsPanel: preview.suggest
                    searchingText: preview.tools ? Translation.tr("Symbols") : preview.opening ? "" : "cal"
                    searchInput.focus: false
                    searchInput.readOnly: true
                }

                Loader {
                    id: body
                    x: 10
                    y: preview.bottomBar && preview.sizing ? 6 : header.height + 8
                    width: surface.width - 20
                    height: Math.max(0, surface.height - header.height - 18)
                    clip: true
                    active: !preview.opening || preview.apps || preview.suggest
                    sourceComponent: preview.tools ? symbols : resultList
                }
            }
        }
    }

    Component {
        id: symbols
        Overview.SymbolsPanel {
            recentSymbols: []
            selectedCategory: "shapes"
            // In the close-up, keep the footer at reading size even if the
            // panel has to shrink. Size mode uses the actual desktop scale.
            bodyHeight: preview.sizing ? Config.options.search.appearance.panelBodyHeight : 320
            hintScale: preview.sizing ? 1 : Math.min(2.4, Math.max(1,
                760 / Math.max(1, desktop.width - 36), 455 / Math.max(1, desktop.height - 32)))
        }
    }

    readonly property var calendar: ({
        name: Translation.tr("Calendar"), iconName: "calendar_month",
        iconType: LauncherSearchResult.IconType.Material, type: Translation.tr("App"),
        verb: Translation.tr("Open")
    })
    readonly property var sampleActions: [
        { name: Translation.tr("Open"), icon: "open_in_new" },
        { name: Translation.tr("New event"), icon: "event" }
    ]

    Component {
        id: resultList
        Column {
            id: list
            spacing: 4

            Loader {
                width: list.width
                active: preview.hero
                visible: active
                sourceComponent: preview.expressive ? expressiveHero : classicHero
                Component {
                    id: expressiveHero
                    Overview.SearchHeroExpressive {
                        entry: preview.calendar
                        actionItems: preview.sampleActions
                        listCurrentIndex: 0
                        bottomGap: 4
                        opacity: 1
                    }
                }
                Component {
                    id: classicHero
                    Overview.SearchBestMatch {
                        entry: preview.calendar
                        actionItems: preview.sampleActions
                        listCurrentIndex: 0
                        opacity: 1
                    }
                }
            }

            // Sample data only. Use the same captions and the same selected
            // result geometry as a live search, without opening a result.
            Repeater {
                model: preview.groups
                delegate: Rectangle {
                    id: group
                    required property int index
                    required property var modelData
                    readonly property bool caption: preview.expressive || (preview.groups.length > 1
                        && !(preview.hero && Config.options.search.bestMatch.uniformList))
                    width: list.width
                    implicitHeight: groupContent.implicitHeight + (preview.expressive ? 12 : 0)
                    color: preview.expressive ? Appearance.colors.colSurfaceContainerHigh : "transparent"
                    radius: Appearance.rounding.large

                    Column {
                        id: groupContent
                        width: group.width
                        spacing: 3

                        Rows.SectionCaption {
                            width: group.width
                            visible: group.caption
                            host: group
                            rowDelegate: ({ rowData: { isFirst: true } })
                            results: null
                            searchField: null
                        }
                        Repeater {
                            model: group.modelData.items
                            delegate: Overview.SearchItem {
                                required property int index
                                required property var modelData
                                width: group.width
                                entry: null
                                allActionItems: []
                                animateEntrance: false
                                listIndex: index
                                listCount: group.modelData.items.length
                                listCurrentIndex: !preview.hero && group.index === 0 ? 0 : -1
                                horizontalMargin: preview.expressive ? 8 : 0
                                itemName: modelData.name
                                itemClickActionName: Translation.tr("Open")
                                iconType: LauncherSearchResult.IconType.Material
                                materialSymbol: modelData.iconName
                            }
                        }
                    }

                    // SectionCaption's host contract.
                    readonly property bool expressiveResults: preview.expressive
                    readonly property int rowInset: 8
                    readonly property bool showNormalCategoryFilter: false
                    readonly property var activeResultCategory: ({ label: "" })
                    function sectionPresentation() { return modelData; }
                }
            }
        }
    }

    readonly property var groups: {
        const calendar = preview.calendar;
        const calculator = { name: Translation.tr("Calculator"), iconName: "calculate" };
        const clock = { name: Translation.tr("Clock"), iconName: "schedule" };
        const apps = { label: Translation.tr("Applications"), icon: "apps", items: [calculator, calendar, clock] };
        if (preview.apps)
            return [apps];
        if (preview.suggest) {
            const options = Config.options.search.suggestions;
            const groups = [];
            if (options.showFrecency)
                groups.push({ label: Translation.tr("Suggestions"), icon: "history", items: [clock, calculator] });
            if (options.showApps)
                groups.push({ label: apps.label, icon: apps.icon, items: [calendar] });
            if (options.showToggles)
                groups.push({ label: Translation.tr("Quick toggles"), icon: "toggle_on", items: [{ name: Translation.tr("Wi-Fi"), iconName: "wifi" }] });
            if (options.showPanels)
                groups.push({ label: Translation.tr("Search panels"), icon: "widgets", items: [{ name: Translation.tr("Clipboard"), iconName: "content_paste" }] });
            if (options.showCommands)
                groups.push({ label: Translation.tr("System controls"), icon: "terminal", items: [{ name: Translation.tr("Lock"), iconName: "lock" }] });
            if (options.showQuicklinks)
                groups.push({ label: Translation.tr("Quicklinks"), icon: "link", items: [{ name: Translation.tr("Search the web"), iconName: "travel_explore" }] });
            if (options.showAliases)
                groups.push({ label: Translation.tr("Aliases"), icon: "shortcut", items: [{ name: "cal", iconName: "calendar_month" }] });
            return groups.slice(0, 2);
        }
        const items = preview.hero ? [calculator] : [calendar, calculator];
        if (preview.sizing) {
            // Fill the available result area so the height limit is visible.
            const files = [];
            for (let i = 1; i <= Math.ceil(Config.options.search.baseHeight / 52); ++i)
                files.push({ name: "calendar-" + String(i).padStart(2, "0") + ".ics", iconName: "event" });
            return [{ label: apps.label, icon: apps.icon, items: items },
                { label: Translation.tr("Files"), icon: "folder", items: files }];
        }
        return [{ label: apps.label, icon: apps.icon, items: items }];
    }
}
