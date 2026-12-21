import qs
import qs.services
import qs.services.imageBrowsers
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components
import qs.modules.ii.sidebarPolicies.anime
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    property real padding: 6

    property var inputField: tagInputField
    readonly property var responses: Booru.responses
    property string previewDownloadPath: Directories.booruPreviews
    property string downloadPath: Directories.booruDownloads
    property string nsfwPath: Directories.booruDownloadsNsfw
    property string commandPrefix: "/"
    property real scrollOnNewResponse: 100
    property int tagSuggestionDelay: 210
    property var suggestionQuery: ""
    property var suggestionList: []

    property bool settingsOpen: false
    property bool pullLoading: false
    property int pullLoadingGap: 80
    property real normalizedPullDistance: Math.max(0, (1 - Math.exp(-booruResponseListView.verticalOvershoot / 50)) * booruResponseListView.dragging)

    readonly property var currentProviderInfo: Booru.providers[Booru.currentProvider]
    readonly property bool currentProviderNeedsKey: (currentProviderInfo?.authMode === "required") && !Booru.hasCredentials(Booru.currentProvider)
    readonly property bool currentProviderHasKey: Booru.hasCredentials(Booru.currentProvider)
    readonly property bool nsfwAvailable: Booru.providerSupportsNsfw(Booru.currentProvider)
    readonly property bool nsfwEnabled: nsfwAvailable && Persistent.states.booru.allowNsfw

    function openSettings(providerId) {
        settingsSheet.openFor(providerId || Booru.currentProvider);
        root.settingsOpen = true;
    }

    // Entrance Animations Trigger
    property int entranceTrigger: -1
    function triggerContentEntrance() {
        root.entranceTrigger++;
    }

    onEntranceTriggerChanged: {
        if (entranceTrigger >= 0 && !ClockStyle.reducedMotion) {
            columnLayout.opacity = 0
            columnLayoutTrans.y = 20

            tagInputContainer.opacity = 0
            tagInputContainerTrans.y = 14

            Qt.callLater(function() {
                animeEntranceAnim.stop()
                animeEntranceAnim.start()
            })
        }
    }

    ParallelAnimation {
        id: animeEntranceAnim

        SequentialAnimation {
            PauseAnimation { duration: 40 }
            ParallelAnimation {
                NumberAnimation { target: columnLayout; property: "opacity"; to: 1.0; duration: ClockStyle.motionEnter.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                NumberAnimation { target: columnLayoutTrans; property: "y"; to: 0; duration: ClockStyle.motionEnter.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
            }
        }

        SequentialAnimation {
            PauseAnimation { duration: 100 }
            ParallelAnimation {
                NumberAnimation { target: tagInputContainer; property: "opacity"; to: 1.0; duration: ClockStyle.motionEnter.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
                NumberAnimation { target: tagInputContainerTrans; property: "y"; to: 0; duration: ClockStyle.motionEnter.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.emphasizedDecel }
            }
        }
    }

    Connections {
        target: Booru
        function onTagSuggestion(query, suggestions) {
            root.suggestionQuery = query;
            root.suggestionList = suggestions;
        }
        function onRunningRequestsChanged() {
            if (Booru.runningRequests === 0) {
                root.pullLoading = false;
            }
        }
    }

    property var allCommands: [
        {
            name: "mode",
            description: Translation.tr("Set the current API provider"),
            execute: (args) => {
                Booru.setProvider(args[0]);
            }
        },
        {
            name: "keys",
            description: Translation.tr("Configure providers and API keys"),
            execute: () => {
                root.openSettings(Booru.currentProvider);
            }
        },
        {
            name: "clear",
            description: Translation.tr("Clear the current list of images"),
            execute: () => {
                Booru.clearResponses();
            }
        },
        {
            name: "next",
            description: Translation.tr("Get the next page of results"),
            execute: () => {
                if (root.responses.length > 0) {
                    const lastResponse = root.responses[root.responses.length - 1];
                    root.handleInput(`${lastResponse.tags.join(" ")} ${parseInt(lastResponse.page) + 1}`);
                } else {
                    root.handleInput("");
                }
            }
        },
        {
            name: "safe",
            description: Translation.tr("Disable NSFW content"),
            execute: () => {
                Persistent.states.booru.allowNsfw = false;
            }
        },
        {
            name: "lewd",
            description: Translation.tr("Allow NSFW content"),
            execute: () => {
                Persistent.states.booru.allowNsfw = true;
            }
        },
    ]

    function handleInput(inputText) {
        if (inputText.startsWith(root.commandPrefix)) {
            const command = inputText.split(" ")[0].substring(1);
            const args = inputText.split(" ").slice(1);
            const commandObj = root.allCommands.find(cmd => cmd.name === `${command}`);
            if (commandObj) {
                commandObj.execute(args);
            } else {
                Booru.addSystemMessage(Translation.tr("Unknown command: ") + command);
            }
        }
        else if (inputText.trim() == "+") {
            root.handleInput(`${root.commandPrefix}next`);
        }
        else {
            const tagList = inputText.split(/\s+/).filter(tag => tag.length > 0);
            let pageIndex = 1;
            for (let i = 0; i < tagList.length; ++i) {
                if (/^\d+$/.test(tagList[i])) {
                    pageIndex = parseInt(tagList[i], 10);
                    tagList.splice(i, 1);
                    break;
                }
            }
            Booru.makeRequest(tagList, Persistent.states.booru.allowNsfw, Config.options.sidebar.booru.limit, pageIndex);
        }
    }

    onFocusChanged: (focus) => {
        if (focus && !root.settingsOpen) {
            tagInputField.forceActiveFocus()
        }
    }

    property real pageKeyScrollAmount: booruResponseListView.height / 2
    Keys.onPressed: (event) => {
        if (root.settingsOpen) {
            if (event.key === Qt.Key_Escape) {
                root.settingsOpen = false;
                event.accepted = true;
            }
            return;
        }
        tagInputField.forceActiveFocus()
        if (event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_PageUp) {
                if (booruResponseListView.atYBeginning) return;
                booruResponseListView.contentY = Math.max(0, booruResponseListView.contentY - root.pageKeyScrollAmount)
                event.accepted = true
            } else if (event.key === Qt.Key_PageDown) {
                if (booruResponseListView.atYEnd) return;
                booruResponseListView.contentY = Math.min(booruResponseListView.contentHeight, booruResponseListView.contentY + root.pageKeyScrollAmount)
                event.accepted = true
            }
        }
        if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_O) {
            Booru.clearResponses()
        }
    }

    ColumnLayout {
        id: columnLayout
        anchors {
            fill: parent
            margins: root.padding
        }
        spacing: ClockStyle.gapSmall

        transform: Translate {
            id: columnLayoutTrans
            y: 0
        }

        // ── Main content area ────────────────────────────────────────────
        Item {
            id: listContainer
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ScrollEdgeFade {
                z: 1
                target: booruResponseListView
                vertical: true
            }

            StyledListView {
                id: booruResponseListView
                z: 0
                anchors.fill: parent
                spacing: ClockStyle.gapSmall

                touchpadScrollFactor: Config.options.interactions.scrolling.touchpadScrollFactor * 1.4
                mouseScrollFactor: Config.options.interactions.scrolling.mouseScrollFactor * 1.4

                property int lastResponseLength: 0
                Connections {
                    target: root
                    function onResponsesChanged() {
                        if (root.responses.length > booruResponseListView.lastResponseLength) {
                            if (booruResponseListView.lastResponseLength > 0 && root.responses[booruResponseListView.lastResponseLength].provider != "system")
                                booruResponseListView.contentY = booruResponseListView.contentY + root.scrollOnNewResponse
                            booruResponseListView.lastResponseLength = root.responses.length
                        } else if (root.responses.length === 0) {
                            booruResponseListView.lastResponseLength = 0
                        }
                    }
                }

                model: ScriptModel {
                    values: root.responses
                }
                delegate: BooruResponse {
                    responseData: modelData
                    tagInputField: root.inputField
                    previewDownloadPath: root.previewDownloadPath
                    downloadPath: root.downloadPath
                    nsfwPath: root.nsfwPath
                    onOpenSettingsRequested: (providerId) => root.openSettings(providerId)
                }

                onDragEnded: {
                    const gap = booruResponseListView.verticalOvershoot
                    if (gap > root.pullLoadingGap) {
                        root.pullLoading = true
                        root.handleInput(`${root.commandPrefix}next`)
                    }
                }
            }

            // ── M3E Empty State ──────────────────────────────────────────
            Item {
                id: emptyState
                z: 2
                anchors.fill: parent
                visible: root.responses.length === 0

                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 24, 340)
                    spacing: ClockStyle.gap

                    MaterialShape {
                        Layout.alignment: Qt.AlignHCenter
                        implicitSize: 68
                        shape: MaterialShape.Shape.Bun
                        color: ClockStyle.colPrimaryContainer

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "bookmark_heart"
                            fill: 1
                            iconSize: 30
                            color: ClockStyle.colOnPrimaryContainer
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            font.family: ClockStyle.fontTitle
                            font.variableAxes: ClockStyle.axesTitle
                            font.pixelSize: ClockStyle.textTitle
                            color: ClockStyle.colOnSurface
                            text: root.currentProviderInfo?.name ?? Translation.tr("Anime boorus")
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            font.pixelSize: ClockStyle.textSmall
                            color: ClockStyle.colSubtext
                            text: root.currentProviderInfo?.description ?? ""
                        }
                    }

                    // Action pills (exact M3E AnkiChip centering)
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: ClockStyle.gapSmall

                        RippleButton {
                            implicitHeight: 40
                            implicitWidth: primaryEmptyRow.implicitWidth + 32
                            padding: 0
                            horizontalPadding: 0
                            verticalPadding: 0
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.small
                            colBackground: ClockStyle.colPrimary
                            colBackgroundHover: ClockStyle.colPrimaryHover
                            colBackgroundActive: ClockStyle.colPrimaryActive
                            colRipple: ClockStyle.colPrimaryActive
                            onClicked: {
                                if (root.currentProviderNeedsKey) {
                                    root.openSettings(Booru.currentProvider);
                                } else {
                                    root.handleInput("");
                                }
                            }

                            contentItem: Item {
                                RowLayout {
                                    id: primaryEmptyRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: root.currentProviderNeedsKey ? "key" : "explore"
                                        iconSize: 18
                                        color: ClockStyle.colOnPrimary
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: root.currentProviderNeedsKey
                                            ? Translation.tr("Configure API Key")
                                            : Translation.tr("Browse latest")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: ClockStyle.colOnPrimary
                                    }
                                }
                            }
                        }

                        RippleButton {
                            implicitHeight: 40
                            implicitWidth: secondaryEmptyRow.implicitWidth + 28
                            padding: 0
                            horizontalPadding: 0
                            verticalPadding: 0
                            buttonRadius: Appearance.rounding.full
                            buttonRadiusPressed: Appearance.rounding.small
                            colBackground: ClockStyle.colSecondaryContainer
                            colBackgroundHover: ClockStyle.colSecondaryContainerHover
                            colBackgroundActive: ClockStyle.colSecondaryContainerActive
                            colRipple: ClockStyle.colSecondaryContainerActive
                            onClicked: root.openSettings(Booru.currentProvider)

                            contentItem: Item {
                                RowLayout {
                                    id: secondaryEmptyRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "tune"
                                        iconSize: 18
                                        color: ClockStyle.colOnSecondaryContainer
                                    }
                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: Translation.tr("Providers")
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: Font.DemiBold
                                        color: ClockStyle.colOnSecondaryContainer
                                    }
                                }
                            }
                        }
                    }

                    // Quick-start chips using M3E ClockFormChip (centered Flow)
                    Flow {
                        visible: !root.currentProviderNeedsKey
                        Layout.alignment: Qt.AlignHCenter
                        Layout.maximumWidth: parent.width
                        spacing: ClockStyle.gapSmall

                        Repeater {
                            model: {
                                if (root.currentProviderInfo?.fixedTags) {
                                    return root.currentProviderInfo.fixedTags.map(t => ({
                                        tag: t.name,
                                        label: t.count || t.name
                                    }));
                                }
                                if (Booru.currentProvider === "zerochan") {
                                    return [
                                        { tag: "Hatsune Miku", label: "Hatsune Miku" },
                                        { tag: "blue", label: "Blue" },
                                        { tag: "pink", label: "Pink" },
                                        { tag: "scenery", label: "Scenery" },
                                    ];
                                }
                                return [
                                    { tag: "scenery", label: "scenery" },
                                    { tag: "1girl", label: "1girl" },
                                    { tag: "cat_ears", label: "cat_ears" },
                                    { tag: "original", label: "original" },
                                ];
                            }
                            delegate: ClockFormChip {
                                required property var modelData
                                label: modelData.label
                                selected: false
                                onTriggered: root.handleInput(modelData.tag)
                            }
                        }
                    }
                }
            }

            ScrollToBottomButton {
                z: 3
                target: booruResponseListView
            }

            MaterialLoadingIndicator {
                id: loadingIndicator
                z: 4
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    bottom: parent.bottom
                    bottomMargin: 20 + (root.pullLoading ? 0 : Math.max(0, (root.normalizedPullDistance - 0.5) * 50))
                    Behavior on bottomMargin {
                        enabled: !ClockStyle.reducedMotion
                        NumberAnimation {
                            duration: 200
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                        }
                    }
                }
                loading: root.pullLoading || Booru.runningRequests > 0
                pullProgress: Math.min(1, booruResponseListView.verticalOvershoot / root.pullLoadingGap * booruResponseListView.dragging)
                scale: root.pullLoading ? 1 : Math.min(1, root.normalizedPullDistance * 2)
            }
        }

        DescriptionBox {
            text: root.suggestionList[tagSuggestions.selectedIndex]?.description ?? ""
            showArrows: root.suggestionList.length > 1
        }

        // ── Tag suggestions ──────────────────────────────────────────────
        Flow {
            id: tagSuggestions
            visible: root.suggestionList.length > 0 && tagInputField.text.length > 0
            property int selectedIndex: 0
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                id: tagSuggestionRepeater
                model: {
                    tagSuggestions.selectedIndex = 0
                    return root.suggestionList.slice(0, 10)
                }
                delegate: RippleButton {
                    id: tagButton
                    required property var modelData
                    required property int index
                    readonly property bool isSelected: tagSuggestions.selectedIndex === index

                    implicitHeight: 30
                    implicitWidth: tagChipRow.implicitWidth + 20
                    padding: 0
                    horizontalPadding: 0
                    verticalPadding: 0
                    buttonRadius: Appearance.rounding.full
                    buttonRadiusPressed: Appearance.rounding.small
                    colBackground: isSelected ? ClockStyle.colPrimaryContainer : ClockStyle.colSecondaryContainer
                    colBackgroundHover: isSelected ? ClockStyle.colPrimaryContainerHover : ClockStyle.colSecondaryContainerHover
                    colBackgroundActive: ClockStyle.colSecondaryContainerActive
                    colRipple: ClockStyle.colSecondaryContainerActive

                    contentItem: Item {
                        RowLayout {
                            id: tagChipRow
                            anchors.centerIn: parent
                            spacing: 5
                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.DemiBold
                                color: tagButton.isSelected ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSecondaryContainer
                                text: tagButton.modelData.displayName ?? tagButton.modelData.name
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                verticalAlignment: Text.AlignVCenter
                                visible: tagButton.modelData.count !== undefined
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: ColorUtils.applyAlpha(
                                    tagButton.isSelected ? ClockStyle.colOnPrimaryContainer : ClockStyle.colOnSecondaryContainer,
                                    0.72
                                )
                                text: tagButton.modelData.count ?? ""
                            }
                        }
                    }

                    onHoveredChanged: {
                        if (tagButton.hovered) {
                            tagSuggestions.selectedIndex = index;
                        }
                    }
                    onClicked: {
                        tagSuggestions.acceptTag(modelData.name)
                    }
                }
            }

            function acceptTag(tag) {
                const words = tagInputField.text.trim().split(/\s+/);
                if (words.length > 0) {
                    words[words.length - 1] = tag;
                } else {
                    words.push(tag);
                }
                const updatedText = words.join(" ") + " ";
                tagInputField.text = updatedText;
                tagInputField.cursorPosition = tagInputField.text.length;
                tagInputField.forceActiveFocus();
            }

            function acceptSelectedTag() {
                if (tagSuggestions.selectedIndex >= 0 && tagSuggestions.selectedIndex < tagSuggestionRepeater.count) {
                    const tag = root.suggestionList[tagSuggestions.selectedIndex].name;
                    tagSuggestions.acceptTag(tag);
                }
            }
        }

        // ── Bottom composer & controls surface ───────────────────────────
        Rectangle {
            id: tagInputContainer
            Layout.fillWidth: true
            radius: Appearance.rounding.large
            color: ClockStyle.colPane
            implicitHeight: composerColumn.implicitHeight + 16
            clip: true

            transform: Translate {
                id: tagInputContainerTrans
                y: 0
            }

            Behavior on implicitHeight {
                enabled: !ClockStyle.reducedMotion
                animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
            }

            ColumnLayout {
                id: composerColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 8
                }
                spacing: 8

                RowLayout {
                    id: inputFieldRowLayout
                    Layout.fillWidth: true
                    spacing: 6

                    StyledTextArea {
                        id: tagInputField
                        wrapMode: TextArea.Wrap
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        leftPadding: 10
                        rightPadding: 6
                        topPadding: 8
                        bottomPadding: 8
                        color: activeFocus ? ClockStyle.colOnSurface : ClockStyle.colOnSurfaceVariant
                        renderType: Text.NativeRendering
                        placeholderText: Translation.tr('Search tags, page number, or "%1"').arg(root.commandPrefix)

                        background: null

                        property Timer searchTimer: Timer {
                            interval: root.tagSuggestionDelay
                            repeat: false
                            onTriggered: {
                                const inputText = tagInputField.text
                                const words = inputText.trim().split(/\s+/);
                                if (words.length > 0) {
                                    Booru.triggerTagSearch(words[words.length - 1]);
                                }
                            }
                        }

                        onTextChanged: {
                            if (tagInputField.text.length === 0) {
                                root.suggestionQuery = ""
                                root.suggestionList = []
                                searchTimer.stop();
                                return
                            }
                            if (tagInputField.text.startsWith(`${root.commandPrefix}mode`)) {
                                root.suggestionQuery = tagInputField.text.split(" ")[1] ?? ""
                                const providerResults = Fuzzy.go(root.suggestionQuery, Booru.providerList.map(provider => {
                                    return {
                                        name: Fuzzy.prepare(provider),
                                        obj: provider,
                                    }
                                }), {
                                    all: true,
                                    key: "name"
                                })
                                root.suggestionList = providerResults.map(provider => {
                                    return {
                                        name: `${tagInputField.text.trim().split(" ").length == 1 ? (root.commandPrefix + "mode ") : ""}${provider.target}`,
                                        displayName: `${Booru.providers[provider.target].name}`,
                                        description: `${Booru.providers[provider.target].description}`,
                                    }
                                })
                                searchTimer.stop();
                                return
                            }
                            if (tagInputField.text.startsWith(root.commandPrefix)) {
                                root.suggestionQuery = tagInputField.text
                                root.suggestionList = root.allCommands.filter(cmd => cmd.name.startsWith(tagInputField.text.substring(1))).map(cmd => {
                                    return {
                                        name: `${root.commandPrefix}${cmd.name}`,
                                        description: `${cmd.description}`,
                                    }
                                })
                                searchTimer.stop();
                                return
                            }
                            searchTimer.restart();
                        }

                        function accept() {
                            root.handleInput(text)
                            text = ""
                        }

                        Keys.onPressed: (event) => {
                            if (event.key === Qt.Key_Tab) {
                                tagSuggestions.acceptSelectedTag();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                tagSuggestions.selectedIndex = Math.max(0, tagSuggestions.selectedIndex - 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                tagSuggestions.selectedIndex = Math.min(root.suggestionList.length - 1, tagSuggestions.selectedIndex + 1);
                                event.accepted = true;
                            } else if ((event.key === Qt.Key_Enter || event.key === Qt.Key_Return)) {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    tagInputField.insert(tagInputField.cursorPosition, "\n")
                                    event.accepted = true
                                } else {
                                    const inputText = tagInputField.text
                                    root.handleInput(inputText)
                                    tagInputField.clear()
                                    event.accepted = true
                                }
                            }
                        }
                    }

                    // Send / Explore button (shape = state: circle idle → rounded square when typing)
                    RippleButton {
                        id: sendButton
                        readonly property bool hasText: tagInputField.text.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 40
                        implicitHeight: 40
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: hasText ? Appearance.rounding.normal : Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: hasText ? ClockStyle.colPrimary : ClockStyle.colSecondaryContainer
                        colBackgroundHover: hasText ? ClockStyle.colPrimaryHover : ClockStyle.colSecondaryContainerHover
                        colBackgroundActive: hasText ? ClockStyle.colPrimaryActive : ClockStyle.colSecondaryContainerActive
                        colRipple: hasText ? ClockStyle.colPrimaryActive : ClockStyle.colSecondaryContainerActive
                        onClicked: {
                            const inputText = tagInputField.text
                            root.handleInput(inputText)
                            tagInputField.clear()
                        }

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 20
                                color: sendButton.hasText ? ClockStyle.colOnPrimary : ClockStyle.colOnSecondaryContainer
                                text: sendButton.hasText ? "arrow_upward" : "explore"
                            }
                        }

                        StyledToolTip {
                            text: sendButton.hasText ? Translation.tr("Search") : Translation.tr("Browse latest")
                        }
                    }
                }

                // Controls row — every control is 34px tall, perfectly centered
                RowLayout {
                    id: commandButtonsRow
                    Layout.fillWidth: true
                    spacing: 6

                    // Provider selector pill
                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 34
                        implicitWidth: providerChipRow.implicitWidth + 22
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: ClockStyle.colSecondaryContainer
                        colBackgroundHover: ClockStyle.colSecondaryContainerHover
                        colBackgroundActive: ClockStyle.colSecondaryContainerActive
                        colRipple: ClockStyle.colSecondaryContainerActive
                        onClicked: root.openSettings(Booru.currentProvider)

                        StyledToolTip {
                            text: Translation.tr("Switch provider or configure API keys (%1)").arg(root.currentProviderInfo?.url ?? "")
                        }

                        contentItem: Item {
                            RowLayout {
                                id: providerChipRow
                                anchors.centerIn: parent
                                spacing: 5
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "api"
                                    iconSize: 16
                                    color: ClockStyle.colOnSecondaryContainer
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    verticalAlignment: Text.AlignVCenter
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: ClockStyle.colOnSecondaryContainer
                                    text: root.currentProviderInfo?.name ?? Booru.currentProvider
                                }
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "expand_more"
                                    iconSize: 16
                                    color: ClockStyle.colOnSecondaryContainer
                                }
                            }
                        }
                    }

                    // API Keys icon button (34x34 circle)
                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 34
                        implicitWidth: 34
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: root.currentProviderNeedsKey
                            ? ClockStyle.colTertiaryContainer
                            : (root.currentProviderHasKey
                                ? ClockStyle.colPrimaryContainer
                                : ClockStyle.colField)
                        colBackgroundHover: root.currentProviderNeedsKey
                            ? ColorUtils.mix(ClockStyle.colTertiaryContainer, ClockStyle.colOnTertiaryContainer, 0.9)
                            : (root.currentProviderHasKey
                                ? ClockStyle.colPrimaryContainerHover
                                : ClockStyle.colFieldHover)
                        colBackgroundActive: ClockStyle.colSecondaryContainerActive
                        colRipple: ClockStyle.colSecondaryContainerActive
                        onClicked: root.openSettings(Booru.currentProvider)

                        StyledToolTip {
                            text: root.currentProviderNeedsKey
                                ? Translation.tr("API key required for %1").arg(root.currentProviderInfo?.name ?? "")
                                : (root.currentProviderHasKey
                                    ? Translation.tr("API key configured")
                                    : Translation.tr("Configure API keys"))
                        }

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "key"
                                fill: root.currentProviderHasKey ? 1 : 0
                                iconSize: 18
                                color: root.currentProviderNeedsKey
                                    ? ClockStyle.colOnTertiaryContainer
                                    : (root.currentProviderHasKey
                                        ? ClockStyle.colOnPrimaryContainer
                                        : ClockStyle.colOnSurfaceVariant)
                            }
                        }
                    }

                    // NSFW toggle chip (34px ClockFormChip — dashed when SFW, filled when NSFW)
                    ClockFormChip {
                        Layout.alignment: Qt.AlignVCenter
                        visible: root.nsfwAvailable
                        label: Translation.tr("NSFW")
                        symbol: root.nsfwEnabled ? "visibility" : "shield"
                        selected: root.nsfwEnabled
                        onTriggered: Persistent.states.booru.allowNsfw = !Persistent.states.booru.allowNsfw
                    }

                    Item { Layout.fillWidth: true }

                    // Clear responses button (34x34 circle)
                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        visible: root.responses.length > 0
                        implicitHeight: 34
                        implicitWidth: 34
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: ClockStyle.colField
                        colBackgroundHover: ClockStyle.colFieldHover
                        colBackgroundActive: Appearance.colors.colLayer2Active
                        colRipple: Appearance.colors.colLayer2Active
                        onClicked: {
                            Booru.clearResponses();
                            tagInputField.text = "";
                        }

                        StyledToolTip {
                            text: Translation.tr("Clear results")
                        }

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete_sweep"
                                iconSize: 18
                                color: ClockStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }
        }
    }

    BooruSettingsSheet {
        id: settingsSheet
        anchors {
            fill: parent
            margins: root.padding
        }
        z: 10
        visible: root.settingsOpen
        onCloseRequested: root.settingsOpen = false
    }
}
