pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.texteditor
import "../logic/TeText.js" as TeText

/**
 * Single-page Settings tab matching prototype `01_Settings_aberto_como_aba.html` (§8.10, §10.2, §11).
 *
 * Layout:
 *   - Top Settings nav toolbar (Back, Search settings pill with settings badge, section chips with icons)
 *   - Single scrollable Flickable containing:
 *       * Left hero column (fixed 380 px when wide): Editor hero card + Live preview + Open settings.json,
 *         Colours follow the shell card + Shell appearance button, Format card.
 *       * Right section cards (individual `colPane` radius-32 cards, 2 columns >= 1320 px, 1 column below):
 *         Editor, System integration, Appearance, Markdown, Files and saving, Shortcuts, Reset to defaults.
 */
ColumnLayout {
    id: root

    required property TeStore store
    readonly property TeSettings s: store.settings
    readonly property TeSystemIntegration integ: store.integration
    readonly property bool wideHero: width >= 980
    readonly property bool twoSectionCols: width >= 1360

    property string searchQuery: ""
    property string activeSection: "editor"

    function matchesSearch(keywords: string): bool {
        const q = String(root.searchQuery || "").trim().toLowerCase();
        if (!q)
            return true;
        return String(keywords || "").toLowerCase().indexOf(q) >= 0;
    }

    function scrollToSection(id: string): void {
        root.activeSection = id;
        let target = secEditor;
        if (id === "appearance") target = secAppearance;
        else if (id === "markdown") target = secMarkdown;
        else if (id === "files") target = secFiles;
        else if (id === "system") target = secSystem;
        else if (id === "shortcuts") target = secShortcuts;
        const pt = target.mapToItem(pageContent, 0, 0);
        const maxY = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);
        settingsFlick.contentY = Math.max(0, Math.min(maxY, pt.y - 8));
    }

    spacing: TeStyle.paneGap

    // ── Settings Toolbar (matches prototype lines 291-305) ──────────────
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: TeStyle.toolbarHeight
        radius: TeStyle.radiusToolbar
        color: TeStyle.colPane

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            TeIconButton {
                symbol: "arrow_back"
                iconSize: 22
                variant: "control"
                tooltip: Translation.tr("Back to editor")
                onClicked: root.store.closeSettingsTab()
            }

            // Search settings pill with leading settings badge (colPrimaryContainer)
            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 200
                Layout.maximumWidth: 380
                implicitHeight: 48
                radius: TeStyle.pill(height)
                color: TeStyle.colControl

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 14
                    spacing: 10

                    TeShapeBadge {
                        badgeSize: 36
                        icon: "settings"
                        iconSize: 18
                        colBackground: TeStyle.colPrimaryContainer
                        colIcon: TeStyle.colOnPrimaryContainer
                    }

                    TextInput {
                        id: settingsSearch
                        Layout.fillWidth: true
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                        color: TeStyle.colOnControl
                        selectionColor: TeStyle.colPrimaryContainer
                        selectedTextColor: TeStyle.colOnPrimaryContainer
                        font.family: TeStyle.fontMain
                        font.pixelSize: TeStyle.sizeBody
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true

                        StyledText {
                            visible: settingsSearch.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Search settings")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeBody
                            color: TeStyle.colSubtext
                        }
                    }

                    MaterialSymbol {
                        width: 20
                        height: 20
                        iconSize: 20
                        text: "search"
                        color: TeStyle.colSubtext
                    }
                }
            }

            // Section jump pills with icons
            Flickable {
                Layout.fillWidth: true
                implicitHeight: TeStyle.controlHeight
                contentWidth: chipsRow.implicitWidth
                clip: true

                Row {
                    id: chipsRow
                    spacing: 6
                    Repeater {
                        model: [
                            { id: "editor", icon: "edit_note", label: Translation.tr("Editor") },
                            { id: "appearance", icon: "palette", label: Translation.tr("Appearance") },
                            { id: "markdown", icon: "markdown", label: Translation.tr("Markdown") },
                            { id: "files", icon: "save", label: Translation.tr("Files and saving") },
                            { id: "shortcuts", icon: "keyboard", label: Translation.tr("Shortcuts") },
                            { id: "system", icon: "desktop_windows", label: Translation.tr("System") }
                        ]
                        delegate: TeButton {
                            required property var modelData
                            readonly property bool isSel: root.activeSection === modelData.id
                            symbol: modelData.icon
                            iconSize: 18
                            label: modelData.label
                            variant: isSel ? "filled" : "control"
                            implicitHeight: TeStyle.controlHeight
                            sidePadding: 14
                            onClicked: root.scrollToSection(modelData.id)
                        }
                    }
                }
            }
        }
    }

    // ── Scrollable Settings Page Body ───────────────────────────────────
    Flickable {
        id: settingsFlick
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: pageContent.implicitHeight + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        TouchpadScrollHandler { flickable: settingsFlick }
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        // Main layout: Hero column (380 px) + Right sections area (remaining width)
        Flow {
            id: pageContent
            width: settingsFlick.width
            spacing: TeStyle.paneGap

            readonly property real heroColWidth: root.wideHero ? 380 : width
            readonly property real sectionsAreaWidth: root.wideHero ? Math.max(420, width - heroColWidth - spacing) : width

            // ── Left Hero Column ────────────────────────────────────────
            ColumnLayout {
                width: pageContent.heroColWidth
                spacing: TeStyle.paneGap

                // Hero card (colPrimaryContainer, radius 32)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: heroCol.implicitHeight + 48
                    radius: TeStyle.radiusPane
                    color: TeStyle.colPrimaryContainer
                    clip: true

                    // Prototype-exact watermark (right: -36, top: -36, 220px, 16% opacity)
                    // masked cleanly to the rounded 32px card via MultiEffect
                    Item {
                        id: watermarkLayer
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true

                        MaterialShape {
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.rightMargin: -36
                            anchors.topMargin: -36
                            implicitSize: 220
                            shape: MaterialShape.Shape.Cookie12Sided
                            color: Qt.alpha(TeStyle.colOnPrimaryContainer, 0.16)
                        }
                    }

                    Rectangle {
                        id: heroCardMask
                        anchors.fill: parent
                        radius: TeStyle.radiusPane
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: watermarkLayer
                        maskEnabled: true
                        maskSource: heroCardMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    ColumnLayout {
                        id: heroCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 24
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 24
                            spacing: 4

                            StyledText {
                                text: Translation.tr("Settings")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaption
                                font.weight: Font.Bold
                                color: TeStyle.colOnPrimaryContainer
                            }

                            StyledText {
                                text: Translation.tr("Editor")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeHero
                                font.weight: Font.Bold
                                font.variableAxes: TeStyle.axesHero
                                color: TeStyle.colOnPrimaryContainer
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: TeStyle.editorFontFamily(root.s.fontFamily) + " · " + root.s.fontSize + " px · " + Translation.tr("line") + " " + root.s.lineHeight.toFixed(1) + " · " + root.s.columnWidthCh + " ch"
                                elide: Text.ElideRight
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeBody
                                color: Qt.alpha(TeStyle.colOnPrimaryContainer, 0.85)
                            }
                        }

                        // Live preview inner card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: prevCol.implicitHeight + 32
                            radius: TeStyle.radiusLarge
                            color: TeStyle.colPane

                            ColumnLayout {
                                id: prevCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 16
                                spacing: 8

                                StyledText {
                                    text: Translation.tr("Live preview")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeCaptionBold
                                    font.weight: Font.Bold
                                    color: TeStyle.colSubtext
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: "Milestones"
                                    font.family: TeStyle.editorFontFamily(root.s.fontFamily)
                                    font.pixelSize: Math.min(26, root.s.fontSize + 5)
                                    font.weight: Font.DemiBold
                                    color: TeStyle.colOnPane
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: Translation.tr("Keep the toolbar shallow: every action is one click or one shortcut.")
                                    font.family: TeStyle.editorFontFamily(root.s.fontFamily)
                                    font.pixelSize: root.s.fontSize
                                    lineHeight: root.s.lineHeight
                                    color: TeStyle.colOnPane
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        implicitWidth: 18
                                        implicitHeight: 18
                                        radius: 6
                                        color: TeStyle.colPrimary

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            width: 16
                                            height: 16
                                            iconSize: 16
                                            text: "check"
                                            color: TeStyle.colOnPrimary
                                        }
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Write, Split and Read modes")
                                        font.family: TeStyle.editorFontFamily(root.s.fontFamily)
                                        font.pixelSize: root.s.fontSize
                                        color: TeStyle.colOnPane
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        // Open settings.json button
                        TeButton {
                            symbol: "description"
                            iconSize: 18
                            label: Translation.tr("Open settings.json")
                            colBackground: TeStyle.colOnPrimaryContainer
                            colBackgroundHover: Qt.alpha(TeStyle.colOnPrimaryContainer, 0.9)
                            colContent: TeStyle.colPrimaryContainer
                            onClicked: {
                                root.s.flush();
                                root.store.openPath(root.s.settingsPath);
                            }
                        }
                    }
                }

                // Colours follow the shell card (colTertiaryContainer)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: colCardCol.implicitHeight + 40
                    radius: TeStyle.radiusPane
                    color: TeStyle.colTertiaryContainer

                    ColumnLayout {
                        id: colCardCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 12

                        TeShapeBadge {
                            badgeSize: 48
                            icon: "palette"
                            iconSize: 24
                            colBackground: TeStyle.colTertiary
                            colIcon: TeStyle.colOnTertiary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Translation.tr("Colours follow the shell")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeCardTitle
                            font.weight: Font.DemiBold
                            color: TeStyle.colOnTertiaryContainer
                        }

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: Translation.tr("The editor uses the palette matugen makes from your wallpaper, like every ii app.")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeBody
                            color: Qt.alpha(TeStyle.colOnTertiaryContainer, 0.88)
                        }

                        TeButton {
                            symbol: "open_in_new"
                            iconSize: 18
                            label: Translation.tr("Shell appearance")
                            variant: "tertiary"
                            onClicked: {
                                Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "settings", "openPage", "appearance"]);
                            }
                        }
                    }
                }

                // Format card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: fmtCol.implicitHeight + 40
                    radius: TeStyle.radiusPane
                    color: TeStyle.colPane

                    ColumnLayout {
                        id: fmtCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 20
                        spacing: 4

                        StyledText {
                            text: Translation.tr("Format")
                            font.family: TeStyle.fontMain
                            font.pixelSize: TeStyle.sizeCaptionBold
                            font.weight: Font.Bold
                            color: TeStyle.colSubtext
                        }

                        StyledText {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: Translation.tr("CommonMark with GitHub tables and task lists")
                            font.family: TeStyle.fontMain
                            font.pixelSize: 16
                            font.weight: Font.Bold
                            color: TeStyle.colOnPane
                        }
                    }
                }
            }

            // ── Right Sections Area (2 columns when wide, 1 column below) ──
            Flow {
                id: sectionsGrid
                width: pageContent.sectionsAreaWidth
                spacing: TeStyle.paneGap

                readonly property real colW: root.twoSectionCols
                    ? Math.floor((width - spacing) / 2)
                    : width

                // ── Column 1: Editor + System integration + Appearance ──
                ColumnLayout {
                    width: sectionsGrid.colW
                    spacing: TeStyle.paneGap

                    // Section: Editor
                    Rectangle {
                        id: secEditor
                        Layout.fillWidth: true
                        visible: root.matchesSearch("editor typeface font family size line height column width line numbers highlight current line typewriter")
                        implicitHeight: edSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: edSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 16

                            StyledText {
                                text: Translation.tr("Editor")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            // Typeface chips
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                StyledText {
                                    text: Translation.tr("Typeface")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeCaptionBold
                                    font.weight: Font.Bold
                                    color: TeStyle.colSubtext
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { id: "main", label: TeStyle.fontMain },
                                            { id: "monospace", label: TeStyle.fontMono },
                                            { id: "reading", label: TeStyle.fontReading }
                                        ]
                                        delegate: TeChip {
                                            required property var modelData
                                            label: modelData.label
                                            selected: root.s.fontFamily === modelData.id
                                            onClicked: { root.s.fontFamily = modelData.id; root.s.scheduleSave(); }
                                        }
                                    }
                                }
                            }

                            // Text size + Line height connected cards
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: szCol.implicitHeight + 28
                                    color: TeStyle.colControl
                                    topLeftRadius: TeStyle.radiusLarge
                                    bottomLeftRadius: TeStyle.radiusLarge
                                    topRightRadius: TeStyle.radiusVerySmall
                                    bottomRightRadius: TeStyle.radiusVerySmall

                                    ColumnLayout {
                                        id: szCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 14
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: Translation.tr("Text size")
                                                font.family: TeStyle.fontMain
                                                font.pixelSize: TeStyle.sizeCaptionBold
                                                font.weight: Font.Bold
                                                color: TeStyle.colSubtext
                                            }
                                            StyledText {
                                                text: root.s.fontSize + " px"
                                                font.family: TeStyle.fontMain
                                                font.pixelSize: 16
                                                font.weight: Font.Bold
                                                color: TeStyle.colOnControl
                                            }
                                        }

                                        M3ESplitTrackSlider {
                                            Layout.fillWidth: true
                                            leadingIcon: ""
                                            trailingIcon: ""
                                            trackWidth: Math.max(100, szCol.width)
                                            from: 12; to: 28; stepSize: 1
                                            value: root.s.fontSize
                                            onMoved: newValue => { root.s.fontSize = Math.round(newValue); root.s.scheduleSave(); }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: lhCol.implicitHeight + 28
                                    color: TeStyle.colControl
                                    topLeftRadius: TeStyle.radiusVerySmall
                                    bottomLeftRadius: TeStyle.radiusVerySmall
                                    topRightRadius: TeStyle.radiusLarge
                                    bottomRightRadius: TeStyle.radiusLarge

                                    ColumnLayout {
                                        id: lhCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 14
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: Translation.tr("Line height")
                                                font.family: TeStyle.fontMain
                                                font.pixelSize: TeStyle.sizeCaptionBold
                                                font.weight: Font.Bold
                                                color: TeStyle.colSubtext
                                            }
                                            StyledText {
                                                text: root.s.lineHeight.toFixed(1)
                                                font.family: TeStyle.fontMain
                                                font.pixelSize: 16
                                                font.weight: Font.Bold
                                                color: TeStyle.colOnControl
                                            }
                                        }

                                        M3ESplitTrackSlider {
                                            Layout.fillWidth: true
                                            leadingIcon: ""
                                            trailingIcon: ""
                                            trackWidth: Math.max(100, lhCol.width)
                                            from: 1.2; to: 2.0; stepSize: 0.1
                                            value: root.s.lineHeight
                                            onMoved: newValue => { root.s.lineHeight = Math.round(newValue * 10) / 10; root.s.scheduleSave(); }
                                        }
                                    }
                                }
                            }

                            // Column width chips
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                StyledText {
                                    text: Translation.tr("Column width")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeCaptionBold
                                    font.weight: Font.Bold
                                    color: TeStyle.colSubtext
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            { id: "narrow", label: Translation.tr("Narrow · 60 ch") },
                                            { id: "comfortable", label: Translation.tr("Comfortable · 72 ch") },
                                            { id: "wide", label: Translation.tr("Wide · Full") }
                                        ]
                                        delegate: TeChip {
                                            required property var modelData
                                            label: modelData.label
                                            selected: root.s.columnWidth === modelData.id
                                            onClicked: { root.s.columnWidth = modelData.id; root.s.scheduleSave(); }
                                        }
                                    }
                                }
                            }

                            // Grouped shell-native ConfigSwitch rows
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Line numbers")
                                    description: Translation.tr("In the gutter of Write and Split")
                                    checked: root.s.lineNumbers
                                    onClicked: { root.s.lineNumbers = checked; root.s.scheduleSave(); }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Highlight current line")
                                    description: Translation.tr("A soft fill behind the line with the cursor")
                                    checked: root.s.highlightCurrentLine
                                    onClicked: { root.s.highlightCurrentLine = checked; root.s.scheduleSave(); }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Typewriter scrolling")
                                    description: Translation.tr("Keep the cursor line in the middle of the pane")
                                    checked: root.s.typewriter
                                    onClicked: { root.s.typewriter = checked; root.s.scheduleSave(); }
                                }
                            }
                        }
                    }

                    // Section: System integration
                    Rectangle {
                        id: secSystem
                        Layout.fillWidth: true
                        visible: root.matchesSearch("system integration launcher desktop default markdown plain text shortcut")
                        implicitHeight: sysSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: sysSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 14

                            StyledText {
                                text: Translation.tr("System integration")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            StyledText {
                                visible: root.integ.errorText.length > 0
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: root.integ.errorText
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaption
                                color: TeStyle.colError
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Show in app launcher")
                                    description: root.integ.busy
                                        ? Translation.tr("Updating…")
                                        : Translation.tr("Installs ii-texteditor.desktop in ~/.local/share/applications")
                                    checked: root.integ.showInLauncher
                                    enabled: root.integ.xdgMimeAvailable && !root.integ.busy
                                    onClicked: {
                                        const next = checked;
                                        checked = Qt.binding(() => root.integ.showInLauncher);
                                        root.integ.setShowInLauncher(next);
                                    }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Default app for Markdown")
                                    description: root.integ.busy
                                        ? Translation.tr("Updating…")
                                        : (root.integ.previousMarkdown.length > 0
                                            ? (Translation.tr("was ") + root.integ.previousMarkdown)
                                            : Translation.tr(".md and .markdown open here"))
                                    checked: root.integ.defaultMarkdown
                                    enabled: root.integ.xdgMimeAvailable && !root.integ.busy
                                    onClicked: {
                                        const next = checked;
                                        checked = Qt.binding(() => root.integ.defaultMarkdown);
                                        root.integ.setDefaultMarkdown(next);
                                    }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Default app for plain text")
                                    description: root.integ.busy
                                        ? Translation.tr("Updating…")
                                        : (root.integ.previousText.length > 0
                                            ? (Translation.tr("was ") + root.integ.previousText)
                                            : Translation.tr(".txt, .log and files without an extension"))
                                    checked: root.integ.defaultText
                                    enabled: root.integ.xdgMimeAvailable && !root.integ.busy
                                    onClicked: {
                                        const next = checked;
                                        checked = Qt.binding(() => root.integ.defaultText);
                                        root.integ.setDefaultText(next);
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 60
                                radius: TeStyle.radiusLarge
                                color: TeStyle.colControl

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        StyledText {
                                            text: Translation.tr("Shortcut")
                                            font.family: TeStyle.fontMain
                                            font.pixelSize: TeStyle.sizeCaptionBold
                                            font.weight: Font.Bold
                                            color: TeStyle.colSubtext
                                        }
                                        StyledText {
                                            text: Translation.tr("Configure in Hyprland Shortcuts")
                                            font.family: TeStyle.fontMain
                                            font.pixelSize: TeStyle.sizeCaption
                                            color: TeStyle.colOnControl
                                        }
                                    }

                                    TeButton {
                                        symbol: "open_in_new"
                                        iconSize: 18
                                        label: Translation.tr("Shell shortcuts")
                                        variant: "tonal"
                                        onClicked: root.integ.openShellShortcuts()
                                    }
                                }
                            }

                            StyledText {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: Translation.tr("Turning a default off gives the files back to the app you had before.")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaption
                                color: TeStyle.colSubtext
                            }
                        }
                    }

                    // Section: Appearance
                    Rectangle {
                        id: secAppearance
                        Layout.fillWidth: true
                        visible: root.matchesSearch("appearance status bar toolbar icons labels")
                        implicitHeight: appSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: appSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 14

                            StyledText {
                                text: Translation.tr("Appearance")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            StyledText {
                                text: Translation.tr("Status bar")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.Bold
                                color: TeStyle.colSubtext
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "always", label: Translation.tr("Always") },
                                        { id: "idle", label: Translation.tr("While typing pauses") },
                                        { id: "hidden", label: Translation.tr("Hidden") }
                                    ]
                                    delegate: TeChip {
                                        required property var modelData
                                        label: modelData.label
                                        selected: root.s.statusBar === modelData.id
                                        onClicked: { root.s.statusBar = modelData.id; root.s.scheduleSave(); }
                                    }
                                }
                            }

                            StyledText {
                                text: Translation.tr("Toolbar")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.Bold
                                color: TeStyle.colSubtext
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "iconsAndLabels", label: Translation.tr("Icons and labels") },
                                        { id: "iconsOnly", label: Translation.tr("Icons only") }
                                    ]
                                    delegate: TeChip {
                                        required property var modelData
                                        label: modelData.label
                                        selected: root.s.toolbarLabels === modelData.id
                                        onClicked: { root.s.toolbarLabels = modelData.id; root.s.scheduleSave(); }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Column 2: Markdown + Files and saving + Shortcuts + Reset ──
                ColumnLayout {
                    width: sectionsGrid.colW
                    spacing: TeStyle.paneGap

                    // Section: Markdown
                    Rectangle {
                        id: secMarkdown
                        Layout.fillWidth: true
                        visible: root.matchesSearch("markdown live render write auto pair continue lists math paste images")
                        implicitHeight: mdSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: mdSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 14

                            StyledText {
                                text: Translation.tr("Markdown")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Live render in Write")
                                    description: Translation.tr("Style headings, bold, italic, code and links while writing")
                                    checked: root.s.liveRender
                                    onClicked: { root.s.liveRender = checked; root.s.scheduleSave(); }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Auto-pair brackets and quotes")
                                    description: Translation.tr("Also ** and ` around a selection")
                                    checked: root.s.autoPair
                                    onClicked: { root.s.autoPair = checked; root.s.scheduleSave(); }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Continue lists on Enter")
                                    description: Translation.tr("Bullets, numbers and checkboxes")
                                    checked: root.s.continueLists
                                    onClicked: { root.s.continueLists = checked; root.s.scheduleSave(); }
                                }

                                ConfigSwitch {
                                    Layout.fillWidth: true
                                    text: Translation.tr("Math blocks ($$)")
                                    description: Translation.tr("Recognize fenced $$ blocks in preview")
                                    checked: root.s.math
                                    onClicked: { root.s.math = checked; root.s.scheduleSave(); }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12

                                StyledText {
                                    text: Translation.tr("Paste images to")
                                    font.family: TeStyle.fontMain
                                    font.pixelSize: TeStyle.sizeButton
                                    color: TeStyle.colOnPane
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 42
                                    radius: TeStyle.radiusSmall
                                    color: TeStyle.colField

                                    TextInput {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        text: root.s.pasteImagesTo
                                        onEditingFinished: {
                                            if (text.trim().length > 0) {
                                                root.s.pasteImagesTo = text.trim();
                                                root.s.scheduleSave();
                                            }
                                        }
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: TeStyle.colOnSurface
                                        font.family: TeStyle.fontMono
                                        font.pixelSize: TeStyle.sizeButton
                                    }
                                }
                            }
                        }
                    }

                    // Section: Files and saving
                    Rectangle {
                        id: secFiles
                        Layout.fillWidth: true
                        visible: root.matchesSearch("files saving default mode autosave restore tabs folder line endings lf crlf")
                        implicitHeight: filesSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: filesSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 14

                            StyledText {
                                text: Translation.tr("Files and saving")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            StyledText {
                                text: Translation.tr("Default mode for new tabs")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.Bold
                                color: TeStyle.colSubtext
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "write", label: Translation.tr("Write") },
                                        { id: "split", label: Translation.tr("Split") },
                                        { id: "read", label: Translation.tr("Read") }
                                    ]
                                    delegate: TeChip {
                                        required property var modelData
                                        label: modelData.label
                                        selected: root.s.defaultMode === modelData.id
                                        onClicked: { root.s.defaultMode = modelData.id; root.s.scheduleSave(); }
                                    }
                                }
                            }

                            StyledText {
                                text: Translation.tr("Autosave")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.Bold
                                color: TeStyle.colSubtext
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "off", label: Translation.tr("Off") },
                                        { id: "idle2s", label: Translation.tr("After 2 s idle") },
                                        { id: "focusLost", label: Translation.tr("When focus leaves") }
                                    ]
                                    delegate: TeChip {
                                        required property var modelData
                                        label: modelData.label
                                        selected: root.s.autosave === modelData.id
                                        onClicked: { root.s.autosave = modelData.id; root.s.scheduleSave(); }
                                    }
                                }
                            }

                            ConfigSwitch {
                                Layout.fillWidth: true
                                forceUniformRadius: true
                                text: Translation.tr("Restore tabs on startup")
                                description: Translation.tr("Reopen files from your last session")
                                checked: root.s.restoreTabs
                                onClicked: { root.s.restoreTabs = checked; root.s.scheduleSave(); }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 58
                                radius: TeStyle.radiusLarge
                                color: TeStyle.colControl

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        StyledText {
                                            text: Translation.tr("Default folder")
                                            font.family: TeStyle.fontMain
                                            font.pixelSize: TeStyle.sizeCaptionBold
                                            font.weight: Font.Bold
                                            color: TeStyle.colSubtext
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: TeText.displayFolder(root.s.defaultFolder + "/x", String(Quickshell.env("HOME") ?? "")) || root.s.defaultFolder
                                            elide: Text.ElideMiddle
                                            font.family: TeStyle.fontMain
                                            font.pixelSize: TeStyle.sizeButton
                                            color: TeStyle.colOnControl
                                        }
                                    }

                                    TeButton {
                                        label: Translation.tr("Change")
                                        variant: "tonal"
                                        implicitHeight: 38
                                        onClicked: {
                                            root.store.requestOpenFolderPicker(picked => {
                                                if (picked && picked.length > 0) {
                                                    root.s.defaultFolder = picked;
                                                    root.s.scheduleSave();
                                                }
                                            });
                                        }
                                    }
                                }
                            }

                            StyledText {
                                text: Translation.tr("Line endings for new files")
                                font.family: TeStyle.fontMain
                                font.pixelSize: TeStyle.sizeCaptionBold
                                font.weight: Font.Bold
                                color: TeStyle.colSubtext
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "lf", label: "LF (Unix)" },
                                        { id: "crlf", label: "CRLF (Windows)" }
                                    ]
                                    delegate: TeChip {
                                        required property var modelData
                                        label: modelData.label
                                        selected: root.s.newFileLineEndings === modelData.id
                                        onClicked: { root.s.newFileLineEndings = modelData.id; root.s.scheduleSave(); }
                                    }
                                }
                            }
                        }
                    }

                    // Section: Shortcuts
                    Rectangle {
                        id: secShortcuts
                        Layout.fillWidth: true
                        visible: root.matchesSearch("shortcuts keyboard keys hotkeys")
                        implicitHeight: scSecCol.implicitHeight + 40
                        radius: TeStyle.radiusPane
                        color: TeStyle.colPane

                        ColumnLayout {
                            id: scSecCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 20
                            spacing: 12

                            StyledText {
                                text: Translation.tr("Shortcuts")
                                font.family: TeStyle.fontTitle
                                font.pixelSize: TeStyle.sizeSection
                                font.weight: Font.DemiBold
                                color: TeStyle.colOnPane
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Repeater {
                                    model: root.store.shortcutsTable

                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        readonly property bool isFirst: index === 0
                                        readonly property bool isLast: index === (root.store.shortcutsTable.length - 1)

                                        Layout.fillWidth: true
                                        implicitHeight: 46
                                        color: TeStyle.colControl
                                        topLeftRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                                        topRightRadius: isFirst ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                                        bottomLeftRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall
                                        bottomRightRadius: isLast ? TeStyle.radiusLarge : TeStyle.radiusVerySmall

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 16
                                            anchors.rightMargin: 12

                                            StyledText {
                                                Layout.fillWidth: true
                                                text: Translation.tr(modelData.action)
                                                font.family: TeStyle.fontMain
                                                font.pixelSize: TeStyle.sizeButton
                                                color: TeStyle.colOnControl
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                implicitHeight: 26
                                                implicitWidth: keyLbl.implicitWidth + 18
                                                radius: TeStyle.radiusVerySmall
                                                color: TeStyle.colField

                                                StyledText {
                                                    id: keyLbl
                                                    anchors.centerIn: parent
                                                    text: modelData.keys
                                                    font.family: TeStyle.fontMono
                                                    font.pixelSize: TeStyle.sizeCaptionBold
                                                    font.weight: Font.DemiBold
                                                    color: TeStyle.colOnSurface
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Reset to defaults
                    RowLayout {
                        Layout.fillWidth: true

                        TeButton {
                            symbol: "restart_alt"
                            iconSize: 18
                            label: Translation.tr("Reset to defaults")
                            variant: "dashedError"
                            onClicked: root.store.openSheet("resetSettings", {})
                        }

                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }
    }
}
