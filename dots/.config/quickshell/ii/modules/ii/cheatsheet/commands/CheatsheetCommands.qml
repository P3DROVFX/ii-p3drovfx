import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.common.models
import qs.services
import qs.services.desktopTools
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel

Item {
    id: root

    readonly property color colBg: Config.options.appearance.transparency.enable ? Appearance.colors.colLayer0 : Appearance.m3colors.m3surfaceContainerLow
    readonly property color colTitle: Appearance.colors.colOnSurface
    readonly property color colSubtitle: Appearance.colors.colOnSurfaceVariant
    readonly property color colAccent: Appearance.colors.colPrimary
    readonly property color colAccentHover: Appearance.colors.colPrimaryHover
    readonly property color colOnAccent: Appearance.colors.colOnPrimary

    property string activeTag: ""
    property string searchText: ""
    property var allTags: []

    readonly property bool isCurrentTab: {
        try {
            return swipeView.currentIndex === index;
        } catch (e) {
            return true;
        }
    }
    readonly property bool isTabActive: root.visible && root.isCurrentTab

    property bool importSuccess: false
    property bool importError: false
    property string lastImportError: ""
    property var filteredIndices: {
        const model = CommandsService.commandsModel;
        if (!model || model.count === undefined)
            return [];
        
        // Force re-evaluation when model changes
        const _count = model.count;
        const _tags = CommandsService.tagCounts;
        
        const q = (root.searchText || "").toLowerCase();
        const tag = root.activeTag;
        const result = [];
        for (let i = 0; i < model.count; i++) {
            const item = model.get(i);
            if (!item || item.command === undefined)
                continue;
            
            let tagMatch = tag === "";
            if (!tagMatch && item.tags && item.tags.count !== undefined) {
                for (let t = 0; t < item.tags.count; t++) {
                    const tagObj = item.tags.get(t);
                    if (tagObj && tagObj.modelData === tag) {
                        tagMatch = true;
                        break;
                    }
                }
            }
            const textMatch = q === "" || (item.command && item.command.toLowerCase().includes(q)) || (item.description && item.description.toLowerCase().includes(q));
            if (tagMatch && textMatch)
                result.push(i);
        }
        return result;
    }
    // Model index -> position among the filtered cards. Replaces a per-card
    // filteredIndices.includes() scan and gives each card its settled row.
    readonly property var filteredRank: {
        const rank = {};
        const indices = root.filteredIndices;
        for (let i = 0; i < indices.length; i++)
            rank[indices[i]] = i;
        return rank;
    }
    readonly property bool formShown: commandFormLoader.item !== null && (commandFormLoader.item.isOpen || commandFormLoader.item.isAnimating)

    // The form is built on first use and kept, so a later open keeps its
    // animation state and costs nothing extra.
    function openForm(mode, id, command, description, tags) {
        commandFormLoader.active = true;
        const form = commandFormLoader.item;
        form.mode = mode;
        form.editId = id;
        form.editCommand = command;
        form.editDescription = description;
        form.editTags = tags;
        form.isOpen = true;
    }

    onFocusChanged: focus => {
        if (focus)
            extraOptions.forceActiveFocus();
    }

    // Injected by Cheatsheet.qml so the search field can hand focus to
    // cheatsheetBackground when Ctrl is held (enabling Ctrl+N tab switching).
    property Item keyNavTarget: null

    // Keybind hints, revealed while Ctrl is held (injected by Cheatsheet.qml).
    property bool showShortcutHints: false
    readonly property bool hintsVisible: root.showShortcutHints && (root.Window.window?.active ?? false)
    // Keyboard-selected card (model index). Its action buttons and their
    // hints appear with it (MonthDayCell pattern).
    property int selectedModelIdx: -1
    readonly property bool pageKeysEnabled: root.isTabActive && !root.formShown && !qmlFilePicker.visible

    onFilteredIndicesChanged: {
        if (root.selectedModelIdx >= 0 && root.filteredIndices.indexOf(root.selectedModelIdx) < 0)
            root.selectedModelIdx = -1;
    }

    function moveSelection(delta) {
        const list = root.filteredIndices;
        if (list.length === 0)
            return;
        const pos = list.indexOf(root.selectedModelIdx);
        const next = pos < 0 ? (delta > 0 ? 0 : list.length - 1)
            : Math.max(0, Math.min(list.length - 1, pos + delta));
        root.selectedModelIdx = list[next];
        root.ensureSelectionVisible();
    }

    function ensureSelectionVisible() {
        const card = cardRepeater.itemAt(root.selectedModelIdx);
        if (!card)
            return;
        const top = card.y, bottom = card.y + card.height;
        const viewTop = cardFlickable.contentY, viewBottom = viewTop + cardFlickable.height;
        if (top < viewTop)
            cardFlickable.contentY = Math.max(0, top - 10);
        else if (bottom > viewBottom)
            cardFlickable.contentY = Math.min(cardFlickable.contentHeight - cardFlickable.height, bottom - cardFlickable.height + 10);
    }

    function selectedCommand() {
        return root.selectedModelIdx >= 0 ? CommandsService.commandsModel.get(root.selectedModelIdx) : null;
    }

    function copySelected() {
        const item = root.selectedCommand();
        if (!item)
            return;
        const card = cardRepeater.itemAt(root.selectedModelIdx)?.card;
        if (card)
            card.copyCommand();
        else
            Quickshell.clipboardText = item.command;
    }

    function editSelected() {
        const item = root.selectedCommand();
        if (!item)
            return;
        const tagArr = [];
        if (item.tags) {
            for (let i = 0; i < item.tags.count; i++)
                tagArr.push(item.tags.get(i).modelData);
        }
        root.openForm("edit", item.id, item.command, item.description, tagArr.join(", "));
    }

    function deleteSelected() {
        const item = root.selectedCommand();
        if (!item)
            return;
        root.selectedModelIdx = -1;
        CommandsService.deleteCommand(item.id);
    }

    // ── Keyboard ────────────────────────────────────────────────────────────
    // Shortcut (not Keys) so every action works no matter which control holds
    // focus. Ctrl+1..9 and Tab stay with the cheatsheet chrome; the text
    // editing chords (Ctrl+C/V/…) and "/" typing stay with the filter field.
    Shortcut {
        enabled: root.pageKeysEnabled
        sequence: "Ctrl+F"
        onActivated: extraOptions.forceActiveFocus()
    }
    Shortcut {
        enabled: root.pageKeysEnabled
        sequence: "Ctrl+N"
        onActivated: root.openForm("add", "", "", "", "")
    }
    Shortcut {
        enabled: root.pageKeysEnabled
        sequence: "Ctrl+I"
        onActivated: qmlFilePicker.visible = true
    }
    Shortcut {
        enabled: root.pageKeysEnabled
        sequence: "Down"
        onActivated: root.moveSelection(1)
    }
    Shortcut {
        enabled: root.pageKeysEnabled
        sequence: "Up"
        onActivated: root.moveSelection(-1)
    }
    Shortcut {
        enabled: root.pageKeysEnabled && root.selectedModelIdx >= 0
        sequences: ["Ctrl+Return", "Ctrl+Enter"]
        onActivated: root.copySelected()
    }
    Shortcut {
        enabled: root.pageKeysEnabled && root.selectedModelIdx >= 0
        sequence: "Ctrl+E"
        onActivated: root.editSelected()
    }
    Shortcut {
        enabled: root.pageKeysEnabled && root.selectedModelIdx >= 0
        sequence: "Ctrl+D"
        onActivated: root.deleteSelected()
    }
    // Esc steps back first: close the picker, then clear a filled filter.
    // With nothing to step back from, the shortcut is off and Esc keeps
    // closing the cheatsheet as usual.
    Shortcut {
        enabled: root.isTabActive && !root.formShown && (qmlFilePicker.visible || root.searchText !== "")
        sequence: "Escape"
        onActivated: {
            if (qmlFilePicker.visible)
                qmlFilePicker.visible = false;
            else
                extraOptions.clear();
        }
    }

    // Tag filters: Alt+1..9 picks the chip at that position ("All" first),
    // mirroring its click. Ctrl+digits belong to the cheatsheet's tab bar, so
    // the in-page modifier is Alt (like DevTools' tool/category steps). The
    // second sequence mirrors the Workspaces page for number-row layouts
    // where the digit needs Shift.
    Repeater {
        model: 9
        delegate: Item {
            id: tagShortcut
            required property int index
            readonly property string tagValue: ([""].concat(root.allTags))[tagShortcut.index]
            readonly property var shiftedDigits: ["&", "é", "\"", "'", "(", "-", "è", "_", "ç"]
            Shortcut {
                enabled: root.pageKeysEnabled && tagShortcut.tagValue !== undefined
                sequences: ["Alt+" + (tagShortcut.index + 1), "Alt+" + tagShortcut.shiftedDigits[tagShortcut.index]]
                onActivated: root.activeTag = tagShortcut.tagValue === "" ? "" : (root.activeTag === tagShortcut.tagValue ? "" : tagShortcut.tagValue)
            }
        }
    }

    function refreshTags() {
        if (CommandsService)
            allTags = CommandsService.allTags();
    }

    Connections {
        target: CommandsService.commandsModel
        function onCountChanged() {
            if (!CommandsService.importing)
                root.refreshTags();
        }
    }

    Connections {
        target: CommandsService
        function onImportFinished(success, errorMsg) {
            root.refreshTags();
            if (success) {
                root.importSuccess = true;
                root.importError = false;
                successTimer.restart();
            } else {
                root.importSuccess = false;
                root.importError = true;
                root.lastImportError = errorMsg;
                errorTimer.restart();
            }
        }
    }

    Timer {
        id: successTimer
        interval: 2000
        onTriggered: root.importSuccess = false
    }

    Timer {
        id: errorTimer
        interval: 4000
        onTriggered: root.importError = false
    }



    // Text chip whose label gives way to its keybind hint. The reserved
    // width (OptionChip rule) keeps the chip row still while Ctrl is held.
    component TagChip: SelectionGroupButton {
        id: tagChip
        property string shortcut: ""
        property bool hintsVisible: false
        contentItem: TaskShortcutContent {
            labelText: tagChip.buttonText
            shortcut: tagChip.shortcut
            showHint: tagChip.hintsVisible && tagChip.shortcut.length > 0
            labelPixelSize: Appearance.font.pixelSize.small
            color: tagChip.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
        }
    }

    Component.onCompleted: root.refreshTags()

    Rectangle {
        anchors.fill: parent
        color: root.colBg
        radius: Appearance.rounding.windowRounding
        antialiasing: true
    }

    Item {
        id: inboxContent
        anchors.fill: parent

        opacity: (root.formShown || qmlFilePicker.visible) ? 0.0 : 1.0
        enabled: !root.formShown && !qmlFilePicker.visible

        Behavior on opacity {
            NumberAnimation {
                duration: 350
                easing.type: Easing.OutCubic
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 14
                Layout.leftMargin: 20
                Layout.rightMargin: 16
                Layout.bottomMargin: 4
                spacing: 12

                ColumnLayout {
                    spacing: 1
                    StyledText {
                        text: "CHEATSHEET"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.colSubtitle
                        font.family: Appearance.font.family.main
                    }
                    StyledText {
                        text: qsTr("Commands")
                        font.pixelSize: Appearance.font.pixelSize.huge
                        font.weight: Font.Bold
                        color: root.colTitle
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                RippleButton {
                    implicitHeight: 44
                    implicitWidth: importRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: root.importError ? Appearance.colors.colError : (root.importSuccess ? Appearance.colors.colTertiary : Appearance.colors.colSecondaryContainer)
                    colBackgroundHover: root.importError ? Appearance.colors.colErrorHover : (root.importSuccess ? Appearance.colors.colTertiaryHover : Appearance.colors.colSecondaryContainerHover)
                    onClicked: qmlFilePicker.visible = true

                    RowLayout {
                        id: importRow
                        anchors.centerIn: parent
                        spacing: 6
                        TaskShortcutContent {
                            id: importContent
                            Layout.alignment: Qt.AlignVCenter
                            symbol: root.importError ? "close" : (root.importSuccess ? "done" : "folder_open")
                            labelText: qsTr("Import commands")
                            shortcut: "Ctrl + I"
                            showHint: root.hintsVisible
                            iconSize: Appearance.font.pixelSize.large
                            labelPixelSize: Appearance.font.pixelSize.small
                            color: root.importError ? Appearance.colors.colOnError : (root.importSuccess ? Appearance.colors.colOnTertiary : Appearance.colors.colOnSecondaryContainer)

                            Behavior on symbol {
                                SequentialAnimation {
                                    NumberAnimation {
                                        target: importContent
                                        property: "scale"
                                        to: 0
                                        duration: 100
                                    }
                                    PropertyAction {}
                                    NumberAnimation {
                                        target: importContent
                                        property: "scale"
                                        to: 1
                                        duration: 100
                                    }
                                }
                            }
                        }
                    }

                    StyledToolTip {
                        text: qsTr("Import commands") + " (Ctrl+I)"
                    }
                }

            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                Rectangle {
                    id: tagSidebar
                    Layout.fillHeight: true
                    width: Config.options.cheatsheet.commandsTagsSidebar ? 260 : 0
                    visible: Config.options.cheatsheet.commandsTagsSidebar
                    color: "transparent"
                    clip: true

                    Behavior on width {
                        NumberAnimation {
                            duration: 250
                            easing.type: Easing.OutCubic
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: 20
                        anchors.bottomMargin: 20
                        spacing: 4

                        StyledFlickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: sidebarTagsColumn.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: sidebarTagsColumn
                                width: parent.width
                                spacing: 2

                                Repeater {
                                    model: [""].concat(root.allTags)
                                    delegate: MouseArea {
                                        id: tagMa
                                        property string tagValue: modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 40
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.activeTag = tagValue

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            radius: Appearance.rounding.large
                                            color: root.activeTag === tagMa.tagValue ? Qt.alpha(root.colAccent, 0.15) : tagMa.containsMouse ? Appearance.colors.colLayer2Hover : "transparent"

                                            Behavior on color {
                                                ColorAnimation {
                                                    duration: 150
                                                }
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 16
                                                anchors.rightMargin: 12
                                                spacing: 8

                                                TaskShortcutContent {
                                                    readonly property int tagPosition: tagMa.tagValue === "" ? 1 : root.allTags.indexOf(tagMa.tagValue) + 2
                                                    labelText: tagMa.tagValue === "" ? qsTr("All") : tagMa.tagValue
                                                    shortcut: tagPosition <= 9 ? "Alt + " + tagPosition : ""
                                                    showHint: root.hintsVisible
                                                    labelPixelSize: Appearance.font.pixelSize.normal
                                                    labelFontWeight: root.activeTag === tagMa.tagValue ? Font.Medium : Font.Normal
                                                    color: root.activeTag === tagMa.tagValue ? root.colTitle : root.colSubtitle
                                                    Layout.fillWidth: true
                                                }

                                                Rectangle {
                                                    implicitWidth: countText.implicitWidth + 14
                                                    implicitHeight: 22
                                                    radius: 11
                                                    color: root.activeTag === tagMa.tagValue ? root.colAccent : Appearance.colors.colSecondaryContainer

                                                    StyledText {
                                                        id: countText
                                                        anchors.centerIn: parent
                                                        text: CommandsService.tagCounts[tagMa.tagValue] || 0
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Bold
                                                        color: root.activeTag === tagMa.tagValue ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 1
                        color: Appearance.colors.colLayer3Base
                        opacity: 0.3
                    }
                }

                ColumnLayout {
                    id: mainContentArea
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 4

                    Item {
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        Layout.bottomMargin: 4
                        implicitHeight: Config.options.cheatsheet.commandsTagsSidebar ? 0 : tagFlickable.height
                        visible: !Config.options.cheatsheet.commandsTagsSidebar
                        clip: true

                        Flickable {
                            id: tagFlickable
                            width: parent.width
                            height: tagButtonGroup.implicitHeight
                            contentWidth: tagButtonGroup.implicitWidth
                            contentHeight: height
                            flickableDirection: Flickable.HorizontalFlick
                            clip: true

                            TouchpadScrollHandler {
                                flickable: tagFlickable
                                orientation: Qt.Horizontal
                            }

                            ButtonGroup {
                                id: tagButtonGroup
                                spacing: 4
                                padding: 0

                                TagChip {
                                    buttonText: qsTr("All")
                                    toggled: root.activeTag === ""
                                    onClicked: root.activeTag = ""
                                    leftmost: true
                                    rightmost: root.allTags.length === 0
                                    shortcut: "Alt + 1"
                                    hintsVisible: root.hintsVisible
                                }

                                Repeater {
                                    model: root.allTags
                                    delegate: TagChip {
                                        required property string modelData
                                        required property int index
                                        buttonText: modelData
                                        toggled: root.activeTag === modelData
                                        onClicked: root.activeTag = (root.activeTag === modelData ? "" : modelData)
                                        leftmost: false
                                        rightmost: index === root.allTags.length - 1
                                        shortcut: index + 2 <= 9 ? "Alt + " + (index + 2) : ""
                                        hintsVisible: root.hintsVisible
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 4

                        StyledText {
                            Layout.leftMargin: 20
                            text: root.filteredIndices.length + " " + qsTr("commands")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: root.colSubtitle
                        }

                        Item { Layout.fillWidth: true }

                        // Subtle keybind line revealed while Ctrl is held
                        // (Notes widget pattern); it names the keys that act on
                        // the list, which have no button to hang a hint on.
                        StyledText {
                            Layout.rightMargin: 20
                            text: root.selectedModelIdx >= 0
                                ? "↑ / ↓  ·  Ctrl + ↵  ·  Ctrl + E  ·  Ctrl + D"
                                : "↑ / ↓  ·  Ctrl + N  ·  Ctrl + I  ·  Ctrl + F"
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            color: root.colSubtitle
                            opacity: root.hintsVisible ? 1 : 0
                            Behavior on opacity {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                        }
                    }

                    Item {
                        id: cardsViewport
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        layer.enabled: visible && (Appearance.rounding.normal > 0 || edgeFade.overflowing)
                        layer.effect: OpacityMask {
                            maskSource: Rectangle {
                                id: cardsMask
                                width: cardsViewport.width
                                height: cardsViewport.height
                                radius: Appearance.rounding.normal
                                readonly property real fadeFraction: Math.min(0.5, edgeFade.fadeSize / Math.max(1, height))
                                property real topAlpha: edgeFade.overflowing && edgeFade.startGap > edgeFade.edgeTolerance ? 0 : 1
                                property real bottomAlpha: edgeFade.overflowing && edgeFade.endGap > edgeFade.edgeTolerance ? 0 : 1
                                Behavior on topAlpha {
                                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                                }
                                Behavior on bottomAlpha {
                                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                                }
                                gradient: Gradient {
                                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, cardsMask.topAlpha) }
                                    GradientStop { position: cardsMask.fadeFraction; color: "white" }
                                    GradientStop { position: 1 - cardsMask.fadeFraction; color: "white" }
                                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, cardsMask.bottomAlpha) }
                                }
                            }
                        }

                    StyledFlickable {
                        id: cardFlickable
                        anchors.fill: parent
                        contentHeight: gridArea.implicitHeight + 100
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        Item {
                            id: gridArea
                            width: parent.width

                            readonly property real cardSpacing: 10
                            readonly property real cardWidth: (width - cardSpacing) / 2
                            property int visibleCardCount: 0

                            Connections {
                                target: root
                                function onIsTabActiveChanged() {
                                    gridArea.triggerLayout();
                                }
                            }

                            Connections {
                                target: CommandsService.commandsModel
                                function onCountChanged() {
                                    gridArea.triggerLayout();
                                }
                            }

                            function recalculateLayout() {
                                var heights = [0, 0];
                                var isActive = root.isTabActive;
                                for (var i = 0; i < cardRepeater.count; i++) {
                                    var card = cardRepeater.itemAt(i);
                                    if (!card)
                                        continue;
                                    if (card.visible) {
                                        if (isActive) {
                                            var minCol = (heights[0] <= heights[1]) ? 0 : 1;
                                            card.x = minCol * (cardWidth + cardSpacing);
                                            card.y = heights[minCol];
                                            heights[minCol] += card.implicitHeight + cardSpacing;
                                        } else {
                                            // Stacked at center and staggered slightly downwards
                                            card.x = (width - cardWidth) / 2;
                                            card.y = i * 20;
                                        }
                                    }
                                }
                                var maxH = Math.max(heights[0], heights[1]);
                                gridArea.implicitHeight = (maxH > cardSpacing) ? maxH - cardSpacing : 0;
                            }

                            function triggerLayout() {
                                layoutTimer.restart();
                            }

                            function recountVisible() {
                                var n = 0;
                                for (var i = 0; i < cardRepeater.count; i++) {
                                    var item = cardRepeater.itemAt(i);
                                    if (item && item.visible)
                                        n++;
                                }
                                visibleCardCount = n;
                            }

                            Repeater {
                                id: cardRepeater
                                model: CommandsService.commandsModel
                                onCountChanged: gridArea.triggerLayout()

                                delegate: Item {
                                    id: cardDelegate
                                    width: gridArea.cardWidth

                                    required property string id
                                    required property string command
                                    required property string description
                                    required property var tags
                                    required property int index

                                    readonly property var filteredRank: root.filteredRank[index]
                                    property bool hasMatches: filteredRank !== undefined
                                    property bool entered: false
                                    // Loaded CommandCard, reachable by the keyboard actions.
                                    readonly property var card: cardLoader.item

                                    // Only cards within a screen of the viewport build their
                                    // content; the rest stay empty placeholders that still
                                    // take part in the layout and its animations. The row
                                    // is the settled one, so the entrance cascade (cards
                                    // start at y 0) does not make every card look visible.
                                    readonly property real settledY: hasMatches ? Math.floor(filteredRank / 2) * (180 + gridArea.cardSpacing) : 0
                                    readonly property bool nearViewport: hasMatches && settledY + 180 >= cardFlickable.contentY - cardFlickable.height && settledY <= cardFlickable.contentY + cardFlickable.height * 2
                                    property bool contentWanted: false
                                    onNearViewportChanged: if (nearViewport) contentWanted = true

                                    visible: hasMatches || opacity > 0.0
                                    opacity: entered && hasMatches ? 1.0 : 0.0
                                    scale: entered && hasMatches ? 1.0 : 0.97

                                    // Height driven by content and filter matching
                                    height: entered && hasMatches ? implicitHeight : 0
                                    implicitHeight: entered && hasMatches ? 180 : 0

                                    Behavior on opacity {
                                        NumberAnimation {
                                            duration: 180
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Appearance.animationCurves.emphasized
                                        }
                                    }

                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: 180
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Appearance.animationCurves.emphasized
                                        }
                                    }

                                    Behavior on height {
                                        NumberAnimation {
                                            duration: 180
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Appearance.animationCurves.emphasized
                                        }
                                    }

                                    Behavior on x {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Appearance.animationCurves.emphasized
                                        }
                                    }

                                    Behavior on y {
                                        NumberAnimation {
                                            duration: 220
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: Appearance.animationCurves.emphasized
                                        }
                                    }

                                    onImplicitHeightChanged: gridArea.triggerLayout()
                                    onVisibleChanged: {
                                        gridArea.triggerLayout();
                                        gridArea.recountVisible();
                                    }
                                    Component.onCompleted: {
                                        if (nearViewport)
                                            contentWanted = true;
                                        entranceTimer.start();
                                    }
                                    Component.onDestruction: Qt.callLater(gridArea.recountVisible)

                                    Timer {
                                        id: entranceTimer
                                        interval: (index % 4) * 45
                                        onTriggered: cardDelegate.entered = true
                                    }

                                    Loader {
                                        id: cardLoader
                                        anchors.fill: parent
                                        anchors.margins: 5
                                        active: cardDelegate.contentWanted
                                        asynchronous: true

                                        sourceComponent: CommandCard {
                                        commandId: cardDelegate.id
                                        command: cardDelegate.command
                                        description: cardDelegate.description
                                        keyboardSelected: cardDelegate.index === root.selectedModelIdx
                                        showShortcutHints: root.hintsVisible
                                        tags: {
                                            if (!cardDelegate.tags) return [];
                                            const t = [];
                                            for (let i = 0; i < cardDelegate.tags.count; i++)
                                                t.push(cardDelegate.tags.get(i).modelData);
                                            return t;
                                        }

                                        onEditClicked: {
                                            const tagArr = [];
                                            for (let i = 0; i < cardDelegate.tags.count; i++)
                                                tagArr.push(cardDelegate.tags.get(i).modelData);

                                            root.openForm("edit", cardDelegate.id, cardDelegate.command, cardDelegate.description, tagArr.join(", "));
                                        }

                                        onDeleteClicked: CommandsService.deleteCommand(commandId)
                                        }
                                    }
                                }
                            }

                            // layout debounce timer
                            Timer {
                                id: layoutTimer
                                interval: 20
                                repeat: false
                                onTriggered: gridArea.recalculateLayout()
                            }

                            Component.onCompleted: {
                                gridArea.triggerLayout();
                                gridArea.recountVisible();
                            }
                        }

                        ScrollBar.vertical: StyledScrollBar {}
                    }
                        ScrollEdgeFade {
                            id: edgeFade
                            target: cardFlickable
                            blurEdges: true
                            fadeSize: Math.round(Appearance.font.pixelSize.huge * 1.8)
                            color: "transparent"
                        }
                    }
                }
            }
        }

        PagePlaceholder {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.horizontalCenterOffset: Config.options.cheatsheet.commandsTagsSidebar ? (tagSidebar.width / 2) : 0
            anchors.verticalCenter: parent.verticalCenter

            Behavior on anchors.horizontalCenterOffset {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            shown: root.filteredIndices.length === 0
            icon: (root.searchText !== "" || root.activeTag !== "") ? "search_off" : "terminal"
            description: (root.searchText !== "" || root.activeTag !== "") ? qsTr("No results") : qsTr("No commands yet.\nClick \"Add command\" to get started.")
            shape: MaterialShape.Shape.Ghostish
            descriptionHorizontalAlignment: Text.AlignHCenter
        }

        // Floating search pill with the command creation FAB on its left.
        FloatingSearchBar {
            id: extraOptions
            z: 5
            tabActive: root.isTabActive
            blurSourceItem: cardFlickable
            keyNavTarget: root.keyNavTarget
            showShortcutHints: root.hintsVisible
            searchShortcut: "Ctrl\n+ F"
            fabShortcut: "Ctrl\n+ N"
            placeholderText: qsTr("Filter commands")
            fabIcon: "add"
            fabText: qsTr("Add command")
            fabTooltip: qsTr("Add command") + " (Ctrl+N)"
            onFabClicked: {
                root.openForm("add", "", "", "", "");
            }
            placeholderTooltip: qsTr("Filter commands") + " (Ctrl+F)"
            onTextChanged: root.searchText = text
            onAccepted: root.searchText = text
        }
    }

    Loader {
        id: commandFormLoader
        anchors.fill: parent
        z: 10
        active: false
        visible: root.formShown
        sourceComponent: CommandForm {
            showShortcutHints: root.hintsVisible
            onCloseRequested: root.refreshTags()
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 80
        z: 150
        radius: Appearance.rounding.normal
        color: Appearance.colors.colErrorContainer
        border.color: Appearance.colors.colError
        border.width: 1
        width: errorLabel.implicitWidth + 32
        height: errorLabel.implicitHeight + 16
        opacity: root.importError ? 1.0 : 0.0
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                duration: 200
                easing.type: Easing.OutCubic
            }
        }

        StyledText {
            id: errorLabel
            anchors.centerIn: parent
            text: root.lastImportError
            color: Appearance.colors.colOnErrorContainer
            font.pixelSize: Appearance.font.pixelSize.small
        }
    }

    // ── Internal File Picker Overlay ──────────────────────────────────────────
    Rectangle {
        id: qmlFilePicker
        anchors.fill: parent
        color: Config.options.appearance.transparency.enable ? Appearance.colors.colLayer1Base : Appearance.m3colors.m3surfaceContainerLow
        visible: false
        z: 100
        radius: Appearance.rounding.windowRounding
        antialiasing: true
        clip: true

        // Only built while the picker is open; the folder survives closing.
        property url folder: "file://" + (Directories.home ? FileUtils.trimFileProtocol(Directories.home) : "")

        Loader {
            anchors.fill: parent
            active: qmlFilePicker.visible
            sourceComponent: Item {
                id: pickerContent

                FolderListModelWithHistory {
                    id: localFolderModel
                    folder: qmlFilePicker.folder
                    onFolderChanged: qmlFilePicker.folder = folder
                    showDirs: true
                    showDotAndDotDot: false
                    sortField: FolderListModel.Name
                    nameFilters: ["*.json"]
                }

                // Keyboard: rows up/down; Ctrl+Return opens the selected one.
                // Bare Return stays with the address bar's path input.
                function moveRow(delta) {
                    const count = localFileView.count;
                    if (count === 0)
                        return;
                    const pos = localFileView.currentIndex;
                    const next = pos < 0 ? (delta > 0 ? 0 : count - 1)
                        : Math.max(0, Math.min(count - 1, pos + delta));
                    localFileView.currentIndex = next;
                    localFileView.positionViewAtIndex(next, ListView.Contain);
                }

                function openRow() {
                    const item = localFolderModel.get(localFileView.currentIndex);
                    if (!item)
                        return;
                    if (item.fileIsDir) {
                        localFolderModel.folder = "file://" + item.filePath;
                    } else {
                        qmlFilePicker.visible = false;
                        CommandsService.importCommands(item.filePath);
                    }
                }

                Shortcut {
                    enabled: root.isTabActive
                    sequence: "Down"
                    onActivated: pickerContent.moveRow(1)
                }
                Shortcut {
                    enabled: root.isTabActive
                    sequence: "Up"
                    onActivated: pickerContent.moveRow(-1)
                }
                Shortcut {
                    enabled: root.isTabActive && localFileView.currentIndex >= 0
                    sequences: ["Ctrl+Return", "Ctrl+Enter"]
                    onActivated: pickerContent.openRow()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        MaterialSymbol {
                            text: "attach_file"
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            text: qsTr("Select JSON to Import")
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurface
                            Layout.fillWidth: true
                        }

                        RippleButton {
                            implicitWidth: 36
                            implicitHeight: 36
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colLayer2Base
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: qmlFilePicker.visible = false

                            TaskShortcutContent {
                                anchors.centerIn: parent
                                symbol: "close"
                                shortcut: "Esc"
                                showHint: root.hintsVisible
                                iconSize: 18
                                color: Appearance.colors.colOnSurface
                            }
                        }
                    }

                    AddressBar {
                        id: pickerAddressBar
                        Layout.fillWidth: true
                        directory: localFolderModel.folder ? FileUtils.trimFileProtocol(localFolderModel.folder) : ""
                        onNavigateToDirectory: path => {
                            if (!path)
                                return;
                            localFolderModel.folder = Qt.resolvedUrl(path.startsWith("/") ? "file://" + path : path);
                        }
                        radius: Appearance.rounding.normal
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Appearance.rounding.large
                        color: Appearance.colors.colLayer2Base
                        clip: true

                        ListView {
                            id: localFileView
                            anchors.fill: parent
                            anchors.margins: 6
                            clip: true
                            spacing: 2
                            model: localFolderModel

                            delegate: MouseArea {
                                id: fileDelegate
                                width: localFileView.width
                                height: 48
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                property bool capturedIsDir: fileIsDir
                                property string capturedPath: filePath
                                property string capturedName: fileName

                                onClicked: {
                                    if (fileDelegate.capturedIsDir) {
                                        localFolderModel.folder = "file://" + fileDelegate.capturedPath;
                                    } else {
                                        qmlFilePicker.visible = false;
                                        CommandsService.importCommands(fileDelegate.capturedPath);
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Appearance.rounding.small
                                    color: fileDelegate.pressed ? Appearance.colors.colLayer3Active : (fileDelegate.containsMouse || fileDelegate.ListView.isCurrentItem) ? Appearance.colors.colLayer3Hover : "transparent"
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    TaskShortcutContent {
                                        symbol: fileDelegate.capturedIsDir ? "folder" : "code"
                                        shortcut: "Ctrl\n+ ↵"
                                        showHint: root.hintsVisible && fileDelegate.ListView.isCurrentItem
                                        iconSize: 18
                                        color: fileDelegate.capturedIsDir ? Appearance.colors.colSecondary : Appearance.colors.colPrimary
                                    }

                                    StyledText {
                                        text: fileDelegate.capturedName
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        color: Appearance.colors.colOnSurface
                                    }
                                }
                            }
                            ScrollBar.vertical: StyledScrollBar {}

                            TouchpadScrollHandler {
                                flickable: localFileView
                            }
                        }
                    }
                }
            }
        }
    }
}
