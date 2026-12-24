pragma ComponentBehavior: Bound

import QtQuick
import qs
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.hyprland

/**
 * Settings -> Hyprland.
 *
 * An overview: one card per subject, each showing what that subject is set to, and each opening
 * its own page. The pages push their editors in turn, so going deeper is always a push and
 * coming back is always the same button.
 *
 * Everything written from here lands in a fenced block at the end of the matching file in
 * ~/.config/hypr/custom/. An edit is staged, not written: the bar that floats over every page is
 * the only thing that touches the files, and it only appears once there is something to save.
 */
Item {
    id: hubRoot
    anchors.fill: parent

    property alias activeSubPage: subPageOverlay.activeSubPage
    property alias contentY: overview.contentY

    readonly property bool wide: hubRoot.width >= 720

    /// What a deep link calls each page (HyprlandGui.openTab).
    readonly property var pages: ({
        "input": Qt.resolvedUrl("hyprland/HyprInputPage.qml"),
        "layout": Qt.resolvedUrl("hyprland/HyprLayoutPage.qml"),
        "shortcuts": Qt.resolvedUrl("hyprland/HyprShortcutsPage.qml"),
        "defaultApps": Qt.resolvedUrl("hyprland/HyprDefaultAppsPage.qml"),
        "rules": Qt.resolvedUrl("hyprland/HyprRulesPage.qml"),
        "environment": Qt.resolvedUrl("hyprland/HyprCursorIconsPage.qml"),
        "extensions": Qt.resolvedUrl("hyprland/HyprExtensionsPage.qml"),
        "allOptions": Qt.resolvedUrl("hyprland/HyprAllOptionsPage.qml")
    })

    /// An editor open on top of the page is closed: the link asked for the page, and landing
    /// behind an editor would look like nothing happened.
    function showPage(id: string) {
        const url = hubRoot.pages[id];
        if (url === undefined)
            return;
        if (hubRoot.activeSubPage.toString() === url.toString())
            subPageOverlay.nestedHost?.close();
        else
            hubRoot.activeSubPage = url;
    }

    function takePendingTab() {
        hubRoot.showPage(HyprlandGui.takePendingTab());
    }

    /// A link by title: a card's own page, or the page that has the heading.
    function revealSection(title: string) {
        if (title === "")
            return;
        const card = Array.from(cards.children).find(item => item.title === title);
        if (card !== undefined) {
            hubRoot.showPage(card.page);
            return;
        }
        const urls = Array.from(SearchRegistry.landmarks)
            .filter(entry => entry.pageId === "hyprland" && entry.subPage !== "" && entry.text === title)
            .map(entry => Qt.resolvedUrl(entry.subPage));
        if (urls.length > 0 && !urls.some(url => url.toString() === hubRoot.activeSubPage.toString()))
            hubRoot.activeSubPage = urls[0];
    }

    /// Screenshot capture hides the window without ending the editing session.
    readonly property bool onScreen: GlobalStates.settingsOpen || GlobalStates.settingsSuspendedForScreenshot
    property bool subscribed: false

    function syncSubscription() {
        if (hubRoot.onScreen === hubRoot.subscribed)
            return;
        hubRoot.subscribed = hubRoot.onScreen;
        if (hubRoot.subscribed)
            HyprlandGui.attach();
        else
            HyprlandGui.detach();
    }

    onOnScreenChanged: hubRoot.syncSubscription()

    Component.onCompleted: {
        hubRoot.syncSubscription();
        hubRoot.takePendingTab();
        DefaultApps.refresh();
        HyprlandEnv.refreshThemes();
        HyprlandGui.watch(["input:kb_layout", "input:repeat_delay", "input:touchpad:tap_to_click",
            "input:touchpad:natural_scroll", "general:layout"]);
    }
    Component.onDestruction: {
        if (hubRoot.subscribed) {
            hubRoot.subscribed = false;
            HyprlandGui.detach();
        }
    }

    Connections {
        target: SearchRegistry
        function onCurrentSearchChanged() {
            hubRoot.revealSection(SearchRegistry.currentSearch);
        }
    }

    // The page outlives the settings window being hidden, so a second deep link arrives while
    // this is already built and never reaches Component.onCompleted.
    Connections {
        target: HyprlandGui
        function onPendingTabChanged() {
            hubRoot.takePendingTab();
        }
    }

    ContentPage {
        id: overview
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        // Six columns, so a card is a half or the whole width. Placed by calculation: a layout
        // sizes the columns a card spans by what is in them, and the cards come out uneven.
        Item {
            id: cards

            readonly property real column: (width + 12) / 6
            readonly property real row: 184
            /// The picture on top needs more than the usual height once it has the whole width.
            readonly property real firstRow: hubRoot.wide ? cards.row : diagram.implicitHeight + 116

            Layout.fillWidth: true
            implicitHeight: 3 * cards.row - 12 + cards.firstRow

            HubCard {
                page: "layout"
                symbol: "dashboard"
                title: Translation.tr("Layout")
                line: [diagram.engineName, diagram.engineSummary].filter(part => part !== "").join(" · ")
                span: hubRoot.wide ? 3 : 6
                height: hubRoot.wide ? 2 * cards.row - 12 : cards.firstRow - 12

                HyprLayoutPreview {
                    id: diagram
                    anchors.centerIn: parent
                    width: hubRoot.wide ? parent.width : Math.min(parent.width, 380)
                    height: Math.min(implicitHeight, parent.height)
                    engine: String(HyprlandGui.displayValue("general:layout", "dwindle") ?? "dwindle")
                }
            }

            HubCard {
                page: "input"
                column: hubRoot.wide ? 3 : 0
                row: hubRoot.wide ? 0 : 1
                symbol: "keyboard"
                title: Translation.tr("Input")
                line: {
                    const isOn = key => [true, 1].includes(HyprlandGui.displayValue(key, false));
                    const parts = [];
                    if (isOn("input:touchpad:tap_to_click")) parts.push(Translation.tr("Tap to click"));
                    if (isOn("input:touchpad:natural_scroll")) parts.push(Translation.tr("Natural scrolling"));
                    parts.push(Translation.tr("Repeat after %1 ms").arg(HyprlandGui.displayValue("input:repeat_delay", 600)));
                    return parts.join(" · ");
                }

                StyledText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: XkbCatalog.layoutLabel(String(HyprlandGui.displayValue("input:kb_layout", "us") ?? ""))
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Appearance.font.pixelSize.large
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: 40
                    color: Appearance.colors.colOnLayer1
                }
            }

            HubCard {
                page: "shortcuts"
                column: 3
                row: 1
                symbol: "keyboard_command_key"
                title: Translation.tr("Shortcuts")
                line: {
                    const changed = HyprlandBinds.listed.filter(row => row.managed === true).length;
                    const total = Translation.tr("%1 shortcuts").arg(HyprlandBinds.listed.length);
                    return changed === 0 ? total : `${total} · ${Translation.tr("%1 changed").arg(changed)}`;
                }

                Row {
                    id: keys
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 16

                    Repeater {
                        model: HyprlandBinds.listed.filter(row => row.resolved && row.mods.length > 0
                                && !String(row.key).toUpperCase().startsWith("SUPER"))
                            .slice(0, keys.parent.width >= 260 ? 2 : 1)

                        delegate: Row {
                            id: combo
                            required property var modelData
                            spacing: 4

                            Repeater {
                                model: HyprlandBinds.sortMods(combo.modelData.mods)
                                delegate: HyprKeyChip {
                                    required property var modelData
                                    subdued: true
                                    symbolKey: modelData
                                    text: HyprlandBinds.modLabels[modelData] ?? modelData
                                }
                            }
                            HyprKeyChip {
                                symbolKey: combo.modelData.key
                                text: HyprlandBinds.keyLabel(combo.modelData.key)
                            }
                        }
                    }
                }
            }

            HubCard {
                page: "defaultApps"
                column: 0
                row: 2
                symbol: "apps"
                title: Translation.tr("Default apps")
                line: DefaultApps.categories.map(entry => DefaultApps.appName(entry.id))
                    .filter((name, index, all) => all.indexOf(name) === index).slice(0, 3).join(", ")

                IconRow {
                    icons: DefaultApps.categories.map(entry => DefaultApps.appIcon(entry.id))
                }
            }

            HubCard {
                page: "rules"
                column: 3
                row: 2
                symbol: "filter_alt"
                title: Translation.tr("App rules")
                line: HyprlandRules.appIds.length === 0 ? Translation.tr("None yet")
                    : HyprlandRules.appIds.length === 1 ? Translation.tr("1 app")
                    : Translation.tr("%1 apps").arg(HyprlandRules.appIds.length)

                IconRow {
                    icons: HyprlandRules.appIds.map(id => {
                        const match = HyprlandRules.find("windowrule", id)?.match ?? {};
                        const windowClass = HyprlandRules.patternLabel(String(match.class ?? ""));
                        return HyprlandRules.appEntry(windowClass)?.icon || AppSearch.guessIcon(windowClass);
                    })
                }

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: HyprlandRules.appIds.length === 0
                    text: "select_window"
                    iconSize: 40
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            HubCard {
                page: "environment"
                row: 3
                symbol: "arrow_selector_tool"
                title: Translation.tr("Cursor & icons")
                line: `${HyprlandEnv.themeEntry(HyprlandEnv.cursorTheme)?.title ?? HyprlandEnv.cursorTheme} · ${HyprlandEnv.cursorSize} px`

                HyprCursorShapes {
                    anchors.verticalCenter: parent.verticalCenter
                    theme: HyprlandEnv.cursorTheme
                    spacing: 12
                }
            }

            HubCard {
                id: extensionsCard
                page: "extensions"
                column: 3
                row: 3
                symbol: "extension"
                title: Translation.tr("Extensions")
                line: {
                    const all = Object.values(ExtensionManager.installed);
                    if (all.length === 0)
                        return Translation.tr("Add features made by other people");
                    const on = all.filter(entry => entry.enabled).map(entry => entry.manifest.name);
                    return on.length === 0 ? Translation.tr("All off") : on.join(", ");
                }

                Row {
                    id: extensionIcons
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    // With nothing installed, one shape invites the first.
                    Repeater {
                        model: ExtensionManager.ids.length === 0 ? [""]
                            : ExtensionManager.ids.slice(0, Math.max(1, Math.min(4, Math.floor((extensionIcons.parent.width + 10) / 58))))

                        delegate: MaterialShapeWrappedMaterialSymbol {
                            required property string modelData
                            readonly property var entry: ExtensionManager.installed[modelData] ?? null
                            readonly property bool on: entry?.enabled ?? false

                            text: entry ? (entry.manifest.icon ?? "extension") : "add"
                            iconSize: 24
                            padding: 12
                            fill: on ? 1 : 0
                            shape: on || (!entry && extensionsCard.hovered) ? MaterialShape.Shape.Cookie12Sided
                                : entry ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie7Sided
                            color: on ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                            colSymbol: on ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }
        }

        HyprFooter {}

        RelatedChip {
            Layout.topMargin: 4
            pageId: "power"
            subPage: "power/IdleTimeoutsConfig.qml"
            label: Translation.tr("Lock & suspend")
        }
    }

    /// One subject: its name, a picture of what it is set to, and that in a line.
    component HubCard: RippleButton {
        id: card

        property string page: ""
        property string symbol: ""
        property string title: ""
        property string line: ""
        /// Where it sits in the grid of six.
        property int column: 0
        property int row: 0
        property int span: 3
        default property alias picture: pictureHolder.data

        x: card.column * cards.column
        y: card.row === 0 ? 0 : cards.firstRow + (card.row - 1) * cards.row
        width: card.span * cards.column - 12
        height: cards.row - 12
        padding: 18
        scale: 1
        buttonRadius: Appearance.rounding.verylarge
        colBackground: Appearance.colors.colLayer1
        colBackgroundHover: Appearance.colors.colLayer1Hover
        colRipple: Appearance.colors.colLayer1Active
        Accessible.name: `${card.title}: ${card.line}`
        onClicked: hubRoot.showPage(card.page)

        contentItem: ColumnLayout {
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MaterialSymbol {
                    text: card.symbol
                    iconSize: 22
                    fill: 1
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: card.title
                    elide: Text.ElideRight
                    font.family: Appearance.font.family.title
                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                    font.pixelSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1
                }
                MaterialSymbol {
                    text: "chevron_right"
                    iconSize: 22
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            Item {
                id: pictureHolder
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            StyledText {
                Layout.fillWidth: true
                text: card.line
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }

    /// As many different app icons as fit, up to four.
    component IconRow: Row {
        id: iconRow

        property var icons: []

        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        Repeater {
            model: iconRow.icons.filter((icon, index, all) => icon !== "" && all.indexOf(icon) === index)
                .slice(0, Math.max(1, Math.min(4, Math.floor((iconRow.parent.width + 10) / 50))))

            delegate: IconImage {
                required property string modelData
                implicitSize: 40
                source: Quickshell.iconPath(modelData, "application-x-executable")
            }
        }
    }

    // ── Remove one hand-written line ──────────────────────────────────────────
    /// Sections ask for this by walking up the parent chain: they are several files deep and a
    /// confirmation has to live where it can cover the window.
    property string dropKey: ""
    property string dropDiff: ""
    property string dropError: ""

    function requestDropInherited(key: string) {
        hubRoot.dropKey = key;
        hubRoot.dropDiff = "";
        hubRoot.dropError = "";
        dropDialog.show = true;
        HyprlandGui.dropInherited(key, true, result => {
            if (hubRoot.dropKey !== key) return;
            hubRoot.dropDiff = result.diff ?? "";
            hubRoot.dropError = result.ok ? "" : (result.error ?? "");
        });
    }

    WindowDialog {
        id: dropDialog
        parent: hubRoot.parent ?? hubRoot
        anchors.fill: parent
        show: false
        backgroundWidth: 620
        onDismiss: show = false
        z: 100000

        WindowDialogTitle {
            text: Translation.tr("Remove the hand-written line?")
        }

        WindowDialogParagraph {
            Layout.fillWidth: true
            text: Translation.tr("This page already sets %1, and its block loads after that line, so the line has no effect any more. Removing it changes nothing about how Hyprland behaves. The file is backed up first.").arg(hubRoot.dropKey)
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: dropText.implicitHeight + 16
            radius: Appearance.rounding.small
            color: Appearance.colors.colSurfaceContainerHigh

            StyledText {
                id: dropText
                anchors.fill: parent
                anchors.margins: 8
                text: hubRoot.dropError !== "" ? hubRoot.dropError
                    : (hubRoot.dropDiff === "" ? Translation.tr("Working out what would change…") : hubRoot.dropDiff)
                font.family: Appearance.font.family.monospace || "monospace"
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: hubRoot.dropError !== "" ? Appearance.colors.colError : Appearance.colors.colOnSurface
                wrapMode: Text.WrapAnywhere
            }
        }

        WindowDialogButtonRow {
            DialogButton {
                buttonText: Translation.tr("Cancel")
                onClicked: dropDialog.show = false
            }
            DialogButton {
                buttonText: Translation.tr("Remove the line")
                enabled: hubRoot.dropDiff !== "" && hubRoot.dropError === ""
                colText: Appearance.colors.colError
                onClicked: {
                    HyprlandGui.dropInherited(hubRoot.dropKey, false, result => {
                        if (!result.ok) hubRoot.dropError = result.error ?? "";
                    });
                    dropDialog.show = false;
                }
            }
        }
    }

    // ── Remove-all confirmation ───────────────────────────────────────────────
    function requestRemoveAll() {
        removeDialog.show = true;
    }

    WindowDialog {
        id: removeDialog
        parent: hubRoot.parent ?? hubRoot
        anchors.fill: parent
        show: false
        backgroundWidth: 400
        onDismiss: show = false
        z: 100000

        WindowDialogTitle {
            text: Translation.tr("Remove every managed setting?")
        }

        WindowDialogParagraph {
            Layout.fillWidth: true
            text: Translation.tr("The block this page writes is deleted from every file in ~/.config/hypr/custom/. Your own Lua above it is left alone, and each file is backed up first.")
        }

        WindowDialogButtonRow {
            DialogButton {
                buttonText: Translation.tr("Cancel")
                onClicked: removeDialog.show = false
            }
            DialogButton {
                buttonText: Translation.tr("Remove")
                colText: Appearance.colors.colError
                onClicked: {
                    HyprlandGui.stripAll();
                    removeDialog.show = false;
                }
            }
        }
    }

    /// Above the sub-page overlay rather than inside the page: there is no sense in having to
    /// come back out of an editor to save.
    HyprSaveBar {
        parent: hubRoot.parent ?? hubRoot
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 20
        width: Math.min(implicitWidth, parent.width - 24)
        z: 9999
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
