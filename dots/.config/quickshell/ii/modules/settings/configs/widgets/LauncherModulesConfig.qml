pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors
import qs.modules.settings.configs.widgets
import qs.services

Item {
    id: root
    anchors.fill: parent
    property bool showBackButton: false
    signal goBack()

    property int category: 0
    readonly property string query: SearchRegistry.normalize(filter.text.trim())
    readonly property var groups: [daily, files, writing, desktop, tools]
    // A punctuation prefix such as "," must not match every sentence containing it.
    readonly property bool prefixMatch: query.length > 0 && groups.some(grid =>
        Array.from(grid.children).some(tile => SearchRegistry.normalize(tile.prefix) === query))
    readonly property int activeCount: groups.reduce((sum, grid) => sum + grid.activeCount, 0)
    readonly property int totalCount: groups.reduce((sum, grid) => sum + grid.children.length, 0)
    readonly property int matches: groups.reduce((sum, grid) => sum + grid.matchCount, 0)

    // Deep links can target a module outside the current category.
    function reveal(target) {
        if (!target)
            return;
        const sections = [dailySection, filesSection, writingSection, desktopSection, toolsSection];
        for (let index = 0; index < groups.length; ++index) {
            if (sections[index].title === target || Array.from(groups[index].children).some(tile => tile.text === target)) {
                category = index;
                filter.clear();
                return;
            }
        }
        for (const section of [fileSearchDetails, browserDetails, sitesDetails]) {
            if (section.title === target
                    || (section === fileSearchDetails && target === Translation.tr("Indexed directory"))
                    || (section === sitesDetails && target === Translation.tr("Browser sites index"))) {
                category = 1;
                filter.clear();
                section.expanded = true;
                return;
            }
        }
    }
    Component.onCompleted: reveal(SearchRegistry.currentSearch)
    Connections {
        target: SearchRegistry
        function onCurrentSearchChanged() {
            if (root.visible)
                root.reveal(SearchRegistry.currentSearch);
        }
    }

    component ModuleGrid: GridLayout {
        Layout.fillWidth: true
        Layout.maximumWidth: matchCount === 1 ? 520 : Infinity
        readonly property bool prefixOnly: root.prefixMatch
        readonly property string moduleQuery: root.query
        readonly property int activeCount: Array.from(children).filter(tile => tile.checked).length
        readonly property int matchCount: Array.from(children).filter(tile => tile.matches).length
        readonly property int capacity: width >= 1080 ? 4 : width >= 440 ? 2 : 1
        columns: Math.max(1, Math.min(capacity, matchCount))
        uniformCellWidths: true
        rowSpacing: 10
        columnSpacing: 10
    }

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false

        WidgetPageHeader {
            visible: root.showBackButton
            title: Translation.tr("Search modules")
            onBack: root.goBack()
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: filters.implicitHeight + 36
            radius: Appearance.rounding.verylarge
            color: Appearance.colors.colLayer1

            ColumnLayout {
                id: filters
                anchors.fill: parent
                anchors.margins: 18
                spacing: 14

                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 610 ? 2 : 1
                    rowSpacing: 12
                    columnSpacing: 16

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        MaterialShapeWrappedMaterialSymbol {
                            text: "dashboard_customize"
                            iconSize: 24
                            padding: 12
                            shape: MaterialShape.Shape.Cookie9Sided
                            color: Appearance.colors.colPrimaryContainer
                            colSymbol: Appearance.colors.colOnPrimaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("%1 of %2 enabled").arg(root.activeCount).arg(root.totalCount)
                                font.family: Appearance.font.family.title
                                font.variableAxes: Appearance.font.variableAxes.titleRounded
                                font.pixelSize: Appearance.font.pixelSize.huge
                                color: Appearance.colors.colOnLayer1
                                wrapMode: Text.Wrap
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Type a prefix in the launcher to jump to a module.")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 260
                        Layout.minimumWidth: 210
                        implicitHeight: 46
                        color: filter.activeFocus ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
                        radius: Appearance.rounding.full

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 6
                            spacing: 8
                            MaterialSymbol { text: "search"; iconSize: 20; color: filter.color }
                            StyledTextInput {
                                id: filter
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                clip: true
                                verticalAlignment: TextInput.AlignVCenter
                                color: activeFocus ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                Accessible.name: Translation.tr("Filter by name or prefix")
                                Keys.onEscapePressed: event => {
                                    event.accepted = filter.length > 0;
                                    filter.clear();
                                }
                                StyledText {
                                    anchors.fill: parent
                                    visible: !filter.length
                                    text: filter.Accessible.name
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    color: filter.color
                                    opacity: 0.75
                                    font: filter.font
                                }
                            }
                            RippleButton {
                                visible: filter.length > 0
                                implicitWidth: 34
                                implicitHeight: 34
                                buttonRadius: Appearance.rounding.full
                                Accessible.name: Translation.tr("Clear search")
                                onClicked: {
                                    filter.clear();
                                    filter.forceActiveFocus();
                                }
                                MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 18; color: filter.color }
                            }
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6
                    Repeater {
                        model: [
                            { label: Translation.tr("Everyday"), icon: "today" },
                            { label: Translation.tr("Files & web"), icon: "folder_open" },
                            { label: Translation.tr("Text & media"), icon: "translate" },
                            { label: Translation.tr("Desktop"), icon: "desktop_windows" },
                            { label: Translation.tr("Tools"), icon: "construction" }
                        ]
                        delegate: ColorsChip {
                            required property var modelData
                            required property int index
                            label: modelData.label
                            symbol: modelData.icon
                            chosen: !root.query && root.category === index
                            Accessible.name: label
                            onClicked: {
                                root.category = index;
                                filter.clear();
                                page.contentY = 0;
                            }
                        }
                    }
                }
            }
        }

        StyledText {
            visible: root.matches === 0
            Layout.fillWidth: true
            Layout.topMargin: 20
            text: Translation.tr("No matching modules. Try a name or prefix.")
            horizontalAlignment: Text.AlignHCenter
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }

        ContentSection {
            id: dailySection
            visible: root.query ? daily.matchCount > 0 : root.category === 0
            customBackgroundColor: "transparent"
            title: Translation.tr("Everyday")
            icon: "today"

            ModuleGrid {
                id: daily

                ConfigModuleTile {
                    buttonIcon: "content_paste"
                    text: Translation.tr("Clipboard")
                    description: Translation.tr("Find and paste copied items")
                    prefix: Config.options.search.prefix.clipboard
                    hint: Translation.tr("Search for ‘clipboard’, ‘clip’, ‘paste’, or type prefix ‘%1’.").arg(String(Config.options.search.prefix.clipboard))
                    checked: Config.options.search.modules.clipboard
                    onCheckedChanged: Config.options.search.modules.clipboard = checked
                }

                ConfigModuleTile {
                    id: calendarTile
                    buttonIcon: "calendar_month"
                    text: Translation.tr("Calendar")
                    description: Translation.tr("View events and meetings")
                    hint: Translation.tr("Search for ‘calendar’, ‘agenda’, ‘event’, or ‘meeting’ to open it.")
                    checked: Config.options.search.modules.calendar.enable
                    onCheckedChanged: Config.options.search.modules.calendar.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "task_alt"
                    text: Translation.tr("Tasks")
                    description: Translation.tr("Find tasks or create one with Ctrl+N")
                    hint: Translation.tr("Search for ‘tasks’, ‘task’, ‘tarefas’, or ‘todo’. Type a task and press Ctrl+N to create it.")
                    checked: Config.options.search.modules.tasks.enable
                    onCheckedChanged: Config.options.search.modules.tasks.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "timer"
                    text: Translation.tr("Timers")
                    description: Translation.tr("Start timers, alarms and Pomodoro sessions")
                    hint: Translation.tr("Search for ‘timer’, ‘timers’, ‘pomodoro’, or ‘alarm’. Use arrows and Enter inside the panel.")
                    checked: Config.options.search.modules.timers.enable
                    onCheckedChanged: Config.options.search.modules.timers.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "mail"
                    text: Translation.tr("Gmail")
                    description: Translation.tr("Check your inbox and unread messages")
                    hint: Translation.tr("Search for ‘gmail’, ‘email’, ‘mail’, ‘inbox’, or ‘unread’.")
                    checked: Config.options.search.modules.cheatsheet.gmailPanel
                    onCheckedChanged: Config.options.search.modules.cheatsheet.gmailPanel = checked
                }

                ConfigModuleTile {
                    buttonIcon: "sports_soccer"
                    text: Translation.tr("Today’s games")
                    description: Translation.tr("Follow today’s matches and scores")
                    hint: Translation.tr("Search for ‘sports’, ‘games’, ‘jogos’, ‘football’, or ‘futebol’ to see every monitored game today.")
                    checked: Config.options.search.modules.sports.enable
                    onCheckedChanged: Config.options.search.modules.sports.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "routine"
                    text: Translation.tr("Modes & routines")
                    description: Translation.tr("Turn modes and routines on or off across the shell")
                    checked: Config.options.modes.enable
                    onCheckedChanged: Config.options.modes.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "menu_book"
                    text: Translation.tr("Cheat Sheet shortcuts")
                    description: Translation.tr("Open reference pages by name")
                    hint: Translation.tr("Lets Search open Cheat Sheet pages such as timetable, elements, amino acids, workspaces, Gmail, and commands.")
                    checked: Config.options.search.modules.cheatsheet.enable
                    onCheckedChanged: Config.options.search.modules.cheatsheet.enable = checked
                }
            }

            AppSettingsSection {
                Layout.topMargin: 12
                visible: calendarTile.matches && Config.options.search.modules.calendar.enable
                title: Translation.tr("Calendar source")
                symbol: "calendar_month"
                ConfigSelectionArray {
                    property string text
                    text: Translation.tr("Calendar source")
                    Accessible.name: text
                    currentValue: Config.options.search.modules.calendar.source
                    options: [
                        { displayName: Translation.tr("khal"), value: "khal" },
                        { displayName: Translation.tr("Google"), value: "google" },
                        { displayName: Translation.tr("Both"), value: "both" }
                    ]
                    onSelected: value => Config.options.search.modules.calendar.source = value
                }
            }
        }

        ContentSection {
            id: filesSection
            visible: root.query ? files.matchCount > 0 : root.category === 1
            customBackgroundColor: "transparent"
            title: Translation.tr("Files & web")
            icon: "folder_open"

            ModuleGrid {
                id: files

                ConfigModuleTile {
                    id: fileSearchTile
                    buttonIcon: "find_in_page"
                    text: Translation.tr("File search")
                    description: Translation.tr("Find files and folders by name")
                    prefix: Config.options.search.prefix.fileSearch
                    hint: Translation.tr("Type prefix ‘%1’ followed by at least two characters to find files.").arg(String(Config.options.search.prefix.fileSearch))
                    checked: Config.options.search.modules.fileSearch
                    onCheckedChanged: Config.options.search.modules.fileSearch = checked
                }

                ConfigModuleTile {
                    id: browserTile
                    buttonIcon: "folder_data"
                    text: Translation.tr("File browser")
                    description: Translation.tr("Browse folders and preview files")
                    prefix: Config.options.search.prefix.fileBrowser
                    hint: Translation.tr("Type ‘%1’ to open the full explorer. Navigate with arrows and Enter; press Ctrl+K for file operations and shortcuts.").arg(String(Config.options.search.prefix.fileBrowser))
                    checked: Config.options.search.modules.fileBrowser
                    onCheckedChanged: Config.options.search.modules.fileBrowser = checked
                }

                ConfigModuleTile {
                    buttonIcon: "find_in_page"
                    text: Translation.tr("File content search")
                    description: Translation.tr("Find text inside files with ripgrep")
                    prefix: Config.options.search.prefix.fileContent
                    hint: Translation.tr("Type prefix ‘%1’ followed by text to find it inside files with ripgrep.").arg(String(Config.options.search.prefix.fileContent))
                    checked: Config.options.search.modules.fileContent
                    onCheckedChanged: Config.options.search.modules.fileContent = checked
                }

                ConfigModuleTile {
                    buttonIcon: "mobile_share"
                    text: Translation.tr("Send files to phone")
                    description: Translation.tr("Share file results with Ctrl+K")
                    hint: Translation.tr("Adds KDE Connect and LocalSend actions (Ctrl+K) to file results when a device is available.")
                    checked: Config.options.search.modules.phoneShare.enable
                    onCheckedChanged: Config.options.search.modules.phoneShare.enable = checked
                }

                ConfigModuleTile {
                    id: sitesTile
                    buttonIcon: "public"
                    text: Translation.tr("Browser sites")
                    description: Translation.tr("Find bookmarks without typing a prefix")
                    checked: Config.options.search.browserSites.enable
                    onCheckedChanged: Config.options.search.browserSites.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "travel_explore"
                    text: Translation.tr("Web search")
                    description: Translation.tr("Search the web in your browser")
                    prefix: Config.options.search.prefix.webSearch
                    hint: Translation.tr("Type prefix ‘%1’ followed by the search terms, or use the fallback result.").arg(String(Config.options.search.prefix.webSearch))
                    checked: Config.options.search.modules.webSearch
                    onCheckedChanged: Config.options.search.modules.webSearch = checked
                }

                ConfigModuleTile {
                    buttonIcon: "download"
                    text: Translation.tr("Media downloader")
                    description: Translation.tr("Download video and audio from links")
                    prefix: Config.options.search.prefix.mediaDownloader
                    hint: Translation.tr("Search for ‘download’, ‘video’, ‘media’, or type prefix ‘%1’. Requires Media Downloader to be enabled.").arg(String(Config.options.search.prefix.mediaDownloader))
                    checked: Config.options.search.modules.mediaDownloader
                    onCheckedChanged: Config.options.search.modules.mediaDownloader = checked
                }

                ConfigModuleTile {
                    buttonIcon: "screenshot"
                    text: Translation.tr("Screenshots")
                    description: Translation.tr("Browse images from clipboard history")
                    hint: Translation.tr("Search for ‘screenshot’, ‘print’, ‘captura’, or ‘imagem’ to browse clipboard images.")
                    checked: Config.options.search.modules.screenshots.enable
                    onCheckedChanged: Config.options.search.modules.screenshots.enable = checked
                }
            }
        }

        ContentSection {
            id: fileSearchDetails
            visible: filesSection.visible && fileSearchTile.matches && Config.options.search.modules.fileSearch
            customBackgroundColor: "transparent"
            icon: "manage_search"
            title: Translation.tr("File search options")
            collapsible: true
            expanded: false

            Loader {
                Layout.fillWidth: true
                active: fileSearchDetails.visible && fileSearchDetails.expanded
                sourceComponent: ColumnLayout {
                    spacing: 4

                    ContentSubsection {
                        title: Translation.tr("Indexed directory")
                        icon: "folder_open"
                        Layout.fillWidth: true
                        enabled: Config.options.search.modules.fileSearch

                        MaterialTextArea {
                            Layout.fillWidth: true
                            text: Config.options.search.fileSearchDirectory
                            wrapMode: TextEdit.NoWrap
                            onTextChanged: Config.options.search.fileSearchDirectory = text
                        }
                    }

                    ConfigSwitch {
                        buttonIcon: "search"
                        text: Translation.tr("Show files and folders without a prefix")
                        description: Translation.tr("List files alongside apps. The file prefix still works.")
                        checked: Config.options.search.fileSearch.inlineResults
                        onCheckedChanged: Config.options.search.fileSearch.inlineResults = checked
                    }

                    ConfigSwitch {
                        buttonIcon: "hide_image"
                        text: Translation.tr("Hide image thumbnails")
                        description: Translation.tr("Use file icons in place of image previews.")
                        checked: Config.options.search.blurFileSearchResultPreviews
                        onCheckedChanged: Config.options.search.blurFileSearchResultPreviews = checked
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: Config.options.search.fileSearch.inlineResults

                        ConfigSwitch {
                            buttonIcon: "visibility"
                            text: Translation.tr("Include hidden files and folders")
                            description: Translation.tr("Search folders such as ~/.config. This can slow down searches.")
                            checked: Config.options.search.fileSearch.includeHidden
                            enabled: Config.options.search.fileSearch.inlineResults
                            onCheckedChanged: Config.options.search.fileSearch.includeHidden = checked
                        }

                        ConfigSpinBox {
                            icon: "text_fields"
                            text: Translation.tr("Start searching files after (characters)")
                            value: Config.options.search.fileSearch.minimumQueryLength
                            from: 2
                            to: 8
                            stepSize: 1
                            enabled: Config.options.search.fileSearch.inlineResults
                            onValueChanged: Config.options.search.fileSearch.minimumQueryLength = value
                            StyledToolTip {
                                text: Translation.tr("One or two letters match a large share of a home directory. Raising this keeps the disk quiet until the query narrows.")
                            }
                        }

                        ConfigSpinBox {
                            icon: "format_list_numbered"
                            text: Translation.tr("File results shown")
                            value: Config.options.search.fileSearch.maxResults
                            from: 1
                            to: 20
                            stepSize: 1
                            enabled: Config.options.search.fileSearch.inlineResults
                            onValueChanged: Config.options.search.fileSearch.maxResults = value
                        }

                        ConfigSpinBox {
                            icon: "account_tree"
                            text: Translation.tr("Maximum folder depth (0 = unlimited)")
                            value: Config.options.search.fileSearch.maxDepth
                            from: 0
                            to: 20
                            stepSize: 1
                            enabled: Config.options.search.fileSearch.inlineResults
                            onValueChanged: Config.options.search.fileSearch.maxDepth = value
                            StyledToolTip {
                                text: Translation.tr("Capping depth shortens a complete filesystem search, at the cost of omitting files buried deeper. The file-search prefix always searches to full depth.")
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            id: browserDetails
            visible: filesSection.visible && browserTile.matches && Config.options.search.modules.fileBrowser
            customBackgroundColor: "transparent"
            icon: "aspect_ratio"
            title: Translation.tr("File browser size")
            collapsible: true
            expanded: false

            Loader {
                Layout.fillWidth: true
                active: browserDetails.visible && browserDetails.expanded
                sourceComponent: ColumnLayout {
                    spacing: 4
                    ConfigSlider {
                        buttonIcon: "width"
                        text: Translation.tr("Panel width (px)")
                        badgeText: String(Math.round(value))
                        value: Config.options.search.fileBrowser.panelWidth
                        from: 860
                        to: 1600
                        stepSize: 20
                        usePercentTooltip: false
                        onValueChanged: Config.options.search.fileBrowser.panelWidth = value
                        StyledToolTip { text: Translation.tr("Controls the room shared by the file list and preview.") }
                    }

                    ConfigSlider {
                        buttonIcon: "height"
                        text: Translation.tr("Panel content height (px)")
                        badgeText: String(Math.round(value))
                        value: Config.options.search.fileBrowser.panelBodyHeight
                        from: 420
                        to: 900
                        stepSize: 20
                        usePercentTooltip: false
                        onValueChanged: Config.options.search.fileBrowser.panelBodyHeight = value
                        StyledToolTip { text: Translation.tr("Controls how many files and metadata rows fit without scrolling.") }
                    }
                }
            }
        }

        ContentSection {
            id: sitesDetails
            visible: filesSection.visible && sitesTile.matches && Config.options.search.browserSites.enable
            customBackgroundColor: "transparent"
            icon: "public"
            title: Translation.tr("Browser sites & privacy")
            collapsible: true
            expanded: false

            Loader {
                Layout.fillWidth: true
                active: sitesDetails.visible && sitesDetails.expanded
                sourceComponent: ColumnLayout {
                    spacing: 4

                    ContentSubsection {
                        visible: Config.options.search.browserSites.enable
                        enabled: visible
                        Layout.fillWidth: true
                        title: Translation.tr("Browser sites index")
                        icon: "language"
                        tooltip: Translation.tr("The index is built outside the typing path and refreshed only after the browser database changes.")

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (BrowserSites.loading)
                                    return Translation.tr("Loading browser sites…");
                                if (BrowserSites.error.length > 0)
                                    return Translation.tr("Error: %1").arg(String(BrowserSites.error));
                                if (BrowserSites.ready)
                                    return Translation.tr("Ready · %1 sites indexed").arg(String(BrowserSites.sites.length));
                                return Translation.tr("Waiting to index browser sites");
                            }
                            color: BrowserSites.error.length > 0
                                ? Appearance.colors.colError
                                : Appearance.colors.colOnLayer2
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: BrowserSites.profilePath.length > 0
                                ? Translation.tr("Profile: %1").arg(String(BrowserSites.profilePath))
                                : Translation.tr("Profile: auto-detect")
                            color: Appearance.colors.colSubtext
                            wrapMode: Text.WrapAnywhere
                        }
                    }

                    ConfigTextField {
                        Layout.fillWidth: true
                        text: Translation.tr("Profile override")
                        icon: "folder_open"
                        placeholderText: Translation.tr("Auto-detect browser profile")
                        tooltip: Translation.tr("Leave empty to detect the newest valid profile. An override must be a profile directory containing places.sqlite.")
                        inputText: Config.options.search.browserSites.profilePath
                        textField.onEditingFinished: Config.options.search.browserSites.profilePath = textField.text.trim()
                    }

                    ConfigSwitch {
                        buttonIcon: "history"
                        text: Translation.tr("Include browsing history")
                        description: Translation.tr("Show frequently visited sites alongside bookmarks.")
                        checked: Config.options.search.browserSites.includeHistory
                        onCheckedChanged: Config.options.search.browserSites.includeHistory = checked
                    }

                    ConfigSwitch {
                        buttonIcon: "database"
                        text: Translation.tr("Use local favicons")
                        description: Translation.tr("Read site icons from the browser cache without network access.")
                        checked: Config.options.search.browserSites.useLocalFavicons
                        onCheckedChanged: Config.options.search.browserSites.useLocalFavicons = checked
                    }

                    ConfigSwitch {
                        buttonIcon: "cloud_download"
                        text: Translation.tr("Allow remote favicons")
                        description: Translation.tr("If an icon is missing, send the site’s domain over the network to fetch it.")
                        checked: Config.options.search.browserSites.allowRemoteFavicons
                        onCheckedChanged: Config.options.search.browserSites.allowRemoteFavicons = checked
                    }

                    ConfigSpinBox {
                        icon: "storage"
                        enabled: Config.options.search.browserSites.includeHistory
                        text: Translation.tr("History sites indexed")
                        value: Config.options.search.browserSites.maxIndexedSites
                        from: 0
                        to: 5000
                        stepSize: 50
                        onValueChanged: Config.options.search.browserSites.maxIndexedSites = value
                        StyledToolTip {
                            text: Translation.tr("Maximum history hosts kept in memory. Every bookmark remains included regardless of this limit.")
                        }
                    }

                    ConfigSpinBox {
                        icon: "format_list_numbered"
                        text: Translation.tr("Site results shown")
                        value: Config.options.search.browserSites.maxResults
                        from: 1
                        to: 20
                        stepSize: 1
                        onValueChanged: Config.options.search.browserSites.maxResults = value
                        StyledToolTip {
                            text: Translation.tr("Maximum browser-site rows contributed to one normal Search query.")
                        }
                    }

                    ConfigSpinBox {
                        icon: "refresh"
                        text: Translation.tr("Refresh interval (minutes)")
                        value: Config.options.search.browserSites.refreshMinutes
                        from: 1
                        to: 1440
                        stepSize: 1
                        onValueChanged: Config.options.search.browserSites.refreshMinutes = value
                        StyledToolTip {
                            text: Translation.tr("Minimum time between index rebuilds. A rebuild still waits until places.sqlite has changed.")
                        }
                    }
                }
            }
        }

        ContentSection {
            id: writingSection
            visible: root.query ? writing.matchCount > 0 : root.category === 2
            customBackgroundColor: "transparent"
            title: Translation.tr("Text & media")
            icon: "translate"

            ModuleGrid {
                id: writing

                ConfigModuleTile {
                    buttonIcon: "translate"
                    text: Translation.tr("Translator")
                    description: Translation.tr("Translate text between languages")
                    prefix: Config.options.search.prefix.translator
                    hint: Translation.tr("Search for ‘translator’, ‘translate’, ‘tradutor’, or type prefix ‘%1’.").arg(String(Config.options.search.prefix.translator))
                    checked: Config.options.search.modules.translator
                    onCheckedChanged: Config.options.search.modules.translator = checked
                }

                ConfigModuleTile {
                    buttonIcon: "spellcheck"
                    text: Translation.tr("Fix grammar")
                    description: Translation.tr("Correct selected text with AI")
                    hint: Translation.tr("Search for ‘grammar’ or ‘corrigir’ to fix the selected text with the configured AI model.")
                    checked: Config.options.search.modules.grammar.enable
                    onCheckedChanged: Config.options.search.modules.grammar.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "dictionary"
                    text: Translation.tr("Dictionary")
                    description: Translation.tr("Look up meanings and synonyms")
                    hint: Translation.tr("Search for ‘dictionary’, ‘define’ or ‘sinônimo’ to look words up with definitions, synonyms, antonyms and examples from Wiktionary.")
                    checked: Config.options.search.modules.dictionary.enable
                    onCheckedChanged: Config.options.search.modules.dictionary.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "text_fields"
                    text: Translation.tr("Fonts")
                    description: Translation.tr("Preview installed typefaces")
                    hint: Translation.tr("Search for ‘font’ or ‘fonte’ to browse installed families drawn in their own face.")
                    checked: Config.options.search.modules.fonts.enable
                    onCheckedChanged: Config.options.search.modules.fonts.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "mood"
                    text: Translation.tr("Emojis")
                    description: Translation.tr("Find and copy emoji")
                    prefix: Config.options.search.prefix.emojis
                    hint: Translation.tr("Search for ‘emoji’ or type the configured emoji prefix to open the grid.")
                    checked: Config.options.search.modules.emojis.enable
                    onCheckedChanged: Config.options.search.modules.emojis.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "emoji_symbols"
                    text: Translation.tr("Symbols")
                    description: Translation.tr("Copy arrows, math symbols and text art")
                    hint: Translation.tr("Search for ‘symbols’, ‘ascii’ or ‘kaomoji’ to browse typographic, math, arrow and box-drawing symbols plus text faces and text art.")
                    checked: Config.options.search.modules.symbols.enable
                    onCheckedChanged: Config.options.search.modules.symbols.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "font_download"
                    text: Translation.tr("Material Symbols")
                    description: Translation.tr("Look up Material icons by name")
                    prefix: Config.options.search.prefix.materialSymbols
                    hint: Translation.tr("Search for ‘material’, ‘symbols’, ‘icons’, or type prefix ‘%1’.").arg(String(Config.options.search.prefix.materialSymbols))
                    checked: Config.options.search.modules.materialSymbols
                    onCheckedChanged: Config.options.search.modules.materialSymbols = checked
                }

                ConfigModuleTile {
                    buttonIcon: "gif_box"
                    text: Translation.tr("GIFs")
                    description: Translation.tr("Find GIFs and memes with KLIPY")
                    hint: Translation.tr("Search for ‘gif’ or ‘meme’. Uses KLIPY; the panel asks for a free app key the first time.")
                    checked: Config.options.search.modules.gifs.enable
                    onCheckedChanged: Config.options.search.modules.gifs.enable = checked
                }
            }
        }

        ContentSection {
            id: desktopSection
            visible: root.query ? desktop.matchCount > 0 : root.category === 3
            customBackgroundColor: "transparent"
            title: Translation.tr("Desktop")
            icon: "desktop_windows"

            ModuleGrid {
                id: desktop

                ConfigModuleTile {
                    buttonIcon: "select_window"
                    text: Translation.tr("Window search")
                    description: Translation.tr("Switch windows by title or app")
                    prefix: Config.options.search.prefix.windowSearch
                    hint: Translation.tr("Type prefix ‘%1’ followed by a window title or app class.").arg(String(Config.options.search.prefix.windowSearch))
                    checked: Config.options.search.modules.windowSearch
                    onCheckedChanged: Config.options.search.modules.windowSearch = checked
                }

                ConfigModuleTile {
                    buttonIcon: "splitscreen"
                    text: Translation.tr("Window management")
                    description: Translation.tr("Move or tile the active window")
                    hint: Translation.tr("Search for ‘window’, ‘tiling’, ‘move’, ‘janela’, or ‘mover’ to act on the window that opened Search.")
                    checked: Config.options.search.modules.windowManagement.enable
                    onCheckedChanged: Config.options.search.modules.windowManagement.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "settings"
                    text: Translation.tr("Settings in Search")
                    description: Translation.tr("Change a setting by name")
                    hint: Translation.tr("Type the name of a setting, such as ‘dark mode’, ‘night light’, or ‘Wi-Fi’, to change it from Search.")
                    checked: Config.options.search.modules.settingsToggles.enable
                    onCheckedChanged: Config.options.search.modules.settingsToggles.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "toggle_on"
                    text: Translation.tr("Quick toggles")
                    description: Translation.tr("Show system switches in results")
                    checked: Config.options.search.modules.quickToggles.enable
                    onCheckedChanged: Config.options.search.modules.quickToggles.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "keyboard"
                    text: Translation.tr("Keybinds")
                    description: Translation.tr("Look up shortcuts by action")
                    hint: Translation.tr("Search for ‘keybind’, ‘shortcut’, ‘atalho’, or the action name.")
                    checked: Config.options.search.modules.keybinds.enable
                    onCheckedChanged: Config.options.search.modules.keybinds.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "bluetooth"
                    text: Translation.tr("Bluetooth")
                    description: Translation.tr("Find and connect paired devices")
                    prefix: Config.options.search.prefix.bluetooth
                    hint: Translation.tr("Search for ‘bluetooth’ or type prefix ‘%1’; device names also appear as results.").arg(String(Config.options.search.prefix.bluetooth))
                    checked: Config.options.search.modules.bluetooth
                    onCheckedChanged: Config.options.search.modules.bluetooth = checked
                }

                ConfigModuleTile {
                    buttonIcon: "power_settings_new"
                    text: Translation.tr("System controls")
                    description: Translation.tr("Lock, suspend, restart or shut down")
                    hint: Translation.tr("Search for ‘lock’, ‘poweroff’, ‘reboot’, ‘suspend’, or ‘restart’; destructive controls require confirmation.")
                    checked: Config.options.search.modules.systemControls
                    onCheckedChanged: Config.options.search.modules.systemControls = checked
                }

                ConfigModuleTile {
                    buttonIcon: "cancel"
                    text: Translation.tr("Quit process")
                    description: Translation.tr("Find and stop a running process")
                    hint: Translation.tr("Search for ‘process’, ‘kill’, ‘quit’, ‘fechar’, or a running process name. Enter requires confirmation.")
                    checked: Config.options.search.modules.processes.enable
                    onCheckedChanged: Config.options.search.modules.processes.enable = checked
                }
            }
        }

        ContentSection {
            id: toolsSection
            visible: root.query ? tools.matchCount > 0 : root.category === 4
            customBackgroundColor: "transparent"
            title: Translation.tr("Tools")
            icon: "construction"

            ModuleGrid {
                id: tools

                ConfigModuleTile {
                    buttonIcon: "calculate"
                    text: Translation.tr("Calculator")
                    description: Translation.tr("Evaluate expressions and convert units")
                    prefix: Config.options.search.prefix.math
                    hint: Translation.tr("Type an expression directly or use prefix ‘%1’.").arg(String(Config.options.search.prefix.math))
                    checked: Config.options.search.modules.math
                    onCheckedChanged: Config.options.search.modules.math = checked
                }

                ConfigModuleTile {
                    buttonIcon: "currency_exchange"
                    text: Translation.tr("Refresh exchange rates daily")
                    description: Translation.tr("Update rates on the first conversion of the day")
                    hint: Translation.tr("The first currency conversion of the day updates qalc's rates. Type ‘%1’ alone to see the calculator history.").arg(String(Config.options.search.prefix.math))
                    checked: Config.options.search.calculator.updateExchangeRates
                    onCheckedChanged: Config.options.search.calculator.updateExchangeRates = checked
                }

                ConfigModuleTile {
                    buttonIcon: "keyboard"
                    text: Translation.tr("Typing test")
                    description: Translation.tr("Measure typing speed and accuracy offline")
                    prefix: Config.options.search.prefix.typingTest
                    hint: Translation.tr("Search for ‘typing’, ‘wpm’, ‘digitação’, or type prefix ‘%1’. The test runs entirely offline.").arg(String(Config.options.search.prefix.typingTest))
                    checked: Config.options.search.modules.typingTest.enable
                    onCheckedChanged: Config.options.search.modules.typingTest.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "speed"
                    text: Translation.tr("Speed test")
                    description: Translation.tr("Test your internet connection")
                    prefix: Config.options.search.prefix.speedTest
                    hint: Translation.tr("Search for ‘speed’, ‘velocidade’, ‘network velocity’, or type prefix ‘%1’.").arg(String(Config.options.search.prefix.speedTest))
                    checked: Config.options.search.modules.speedTest.enable
                    onCheckedChanged: Config.options.search.modules.speedTest.enable = checked
                }

                ConfigModuleTile {
                    buttonIcon: "terminal"
                    text: Translation.tr("Commands")
                    description: Translation.tr("Look up saved commands")
                    hint: Translation.tr("Search for ‘commands’, ‘command’, ‘comando’, ‘cmd’, or the command name. Super+Alt+C opens the panel directly.")
                    checked: Config.options.search.modules.cheatsheet.commandsPanel
                    onCheckedChanged: Config.options.search.modules.cheatsheet.commandsPanel = checked
                }

                ConfigModuleTile {
                    buttonIcon: "terminal"
                    text: Translation.tr("Shell commands")
                    description: Translation.tr("Run a terminal command with Enter")
                    prefix: Config.options.search.prefix.shellCommand
                    hint: Translation.tr("Type prefix ‘%1’ followed by a command. Commands run only after pressing Enter.").arg(String(Config.options.search.prefix.shellCommand))
                    checked: Config.options.search.modules.shellCommand
                    onCheckedChanged: Config.options.search.modules.shellCommand = checked
                }

                ConfigModuleTile {
                    buttonIcon: "widgets"
                    text: Translation.tr("Shell actions")
                    description: Translation.tr("Find the color picker, OCR and recorder")
                    hint: Translation.tr("Makes shell tools such as color picker, wallpaper, OCR, recording, and overlays searchable by name.")
                    checked: Config.options.search.modules.shellActions
                    onCheckedChanged: Config.options.search.modules.shellActions = checked
                }

                ConfigModuleTile {
                    buttonIcon: "wand_stars"
                    text: Translation.tr("Tools & Generators")
                    description: Translation.tr("Generate passwords, UUIDs and sample text")
                    hint: Translation.tr("Search for ‘tools’ or ‘generator’ to browse all, or type ‘uuid’, ‘password’, ‘lorem’, ‘base64’, ‘json’, etc. Enter executes and copies locally.")
                    checked: Config.options.search.modules.tools.enable
                    onCheckedChanged: Config.options.search.modules.tools.enable = checked
                }
            }
        }
    }
}
