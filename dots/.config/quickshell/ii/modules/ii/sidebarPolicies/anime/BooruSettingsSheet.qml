import qs.services
import qs.services.imageBrowsers
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * Full-tab M3E sheet for picking a booru provider, managing API credentials in the
 * keyring, and choosing page size. Mirrors AnkiSheet + ClockFormField / ClockFormChip /
 * ClockSheetAction: no borders (save dashed unselected chips), no nested cards,
 * dynamic-radius grouped list, and exact colour pairs.
 */
Rectangle {
    id: root

    signal closeRequested()

    property string authProviderTab: "danbooru"
    property bool showSecret: false
    property string savedNotice: ""

    color: ClockStyle.colSheet
    radius: ClockStyle.radiusCard

    // Entrance animation (fade + short rise, M3E §8.2)
    opacity: 0
    transform: Translate {
        id: rise
        y: ClockStyle.enterOffset
    }
    ParallelAnimation {
        id: entrance
        NumberAnimation {
            target: root
            property: "opacity"
            to: 1
            duration: ClockStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
        NumberAnimation {
            target: rise
            property: "y"
            to: 0
            duration: ClockStyle.motionEnter.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
    }

    function openFor(providerId) {
        if (providerId === "danbooru" || providerId === "gelbooru" || providerId === "zerochan") {
            authProviderTab = providerId;
        } else if (Booru.currentProvider === "danbooru" || Booru.currentProvider === "gelbooru" || Booru.currentProvider === "zerochan") {
            authProviderTab = Booru.currentProvider;
        }
        syncFieldsFromStorage();
        savedNotice = "";
        if (ClockStyle.reducedMotion) {
            root.opacity = 1;
            rise.y = 0;
        } else {
            root.opacity = 0;
            rise.y = ClockStyle.enterOffset;
            entrance.restart();
        }
    }

    function syncFieldsFromStorage() {
        const creds = Booru.getCredentials(authProviderTab);
        if (authProviderTab === "danbooru") {
            idField.text = creds.username ?? "";
            keyField.text = creds.apiKey ?? "";
        } else if (authProviderTab === "gelbooru") {
            idField.text = creds.userId ?? "";
            keyField.text = creds.apiKey ?? "";
        } else if (authProviderTab === "zerochan") {
            idField.text = creds.username ?? "";
            keyField.text = "";
        }
    }

    onAuthProviderTabChanged: {
        showSecret = false;
        savedNotice = "";
        syncFieldsFromStorage();
    }

    Component.onCompleted: syncFieldsFromStorage()

    Connections {
        target: KeyringStorage
        function onLoadedChanged() {
            if (KeyringStorage.loaded) root.syncFieldsFromStorage();
        }
    }

    Timer {
        id: savedNoticeTimer
        interval: 2400
        onTriggered: root.savedNotice = ""
    }

    function saveCurrentCredentials() {
        if (authProviderTab === "danbooru") {
            Booru.setCredentials("danbooru", {
                username: idField.text,
                apiKey: keyField.text
            });
        } else if (authProviderTab === "gelbooru") {
            Booru.setCredentials("gelbooru", {
                userId: idField.text,
                apiKey: keyField.text
            });
        } else if (authProviderTab === "zerochan") {
            Booru.setCredentials("zerochan", {
                username: idField.text
            });
        }
        root.savedNotice = Translation.tr("Saved to keyring");
        savedNoticeTimer.restart();
    }

    function clearCurrentCredentials() {
        idField.text = "";
        keyField.text = "";
        saveCurrentCredentials();
        root.savedNotice = Translation.tr("Credentials cleared");
        savedNoticeTimer.restart();
    }

    Keys.onEscapePressed: root.closeRequested()

    // Swallow stray clicks so they never leak to the list behind the sheet
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: ClockStyle.gapLarge
        }
        spacing: ClockStyle.gap

        // ── Sheet header ─────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: ClockStyle.gapSmall

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Providers & API Keys")
                    elide: Text.ElideRight
                    font.family: ClockStyle.fontTitle
                    font.variableAxes: ClockStyle.axesTitle
                    font.pixelSize: ClockStyle.textTitle
                    color: ClockStyle.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Switch booru source or store credentials in your keyring")
                    wrapMode: Text.Wrap
                    font.pixelSize: ClockStyle.textSmall
                    color: ClockStyle.colSubtext
                }
            }

            RippleButton {
                Layout.alignment: Qt.AlignTop
                implicitWidth: 40
                implicitHeight: 40
                padding: 0
                horizontalPadding: 0
                verticalPadding: 0
                buttonRadius: Appearance.rounding.full
                buttonRadiusPressed: Appearance.rounding.small
                colBackground: ColorUtils.applyAlpha(ClockStyle.colOnSurface, 0)
                colBackgroundHover: ColorUtils.applyAlpha(ClockStyle.colOnSurface, 0.08)
                colBackgroundActive: ColorUtils.applyAlpha(ClockStyle.colOnSurface, 0.14)
                colRipple: ColorUtils.applyAlpha(ClockStyle.colOnSurface, 0.16)
                onClicked: root.closeRequested()

                contentItem: Item {
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 22
                        color: ClockStyle.colOnSurfaceVariant
                    }
                }

                StyledToolTip {
                    text: Translation.tr("Close (Esc)")
                }
            }
        }

        // ── Scrolling body ───────────────────────────────────────────────
        StyledFlickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: bodyColumn.implicitHeight + ClockStyle.gapSmall
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: bodyColumn
                width: flick.width
                spacing: ClockStyle.gap

                // ── Section 1: Provider grouped list ─────────────────────
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Source")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: ClockStyle.colOnSurfaceVariant
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: Booru.providerList
                        delegate: RippleButton {
                            id: providerRow
                            required property string modelData
                            required property int index
                            readonly property var info: Booru.providers[modelData]
                            readonly property bool selected: Booru.currentProvider === modelData
                            readonly property bool hasKey: Booru.hasCredentials(modelData)
                            readonly property color colMain: selected ? ClockStyle.colOnPrimary : ClockStyle.colOnSurface
                            readonly property color colSub: selected
                                ? ColorUtils.applyAlpha(ClockStyle.colOnPrimary, 0.8)
                                : ClockStyle.colSubtext

                            Layout.fillWidth: true
                            implicitHeight: Math.max(58, providerInner.implicitHeight + 18)
                            padding: 0
                            horizontalPadding: 0
                            verticalPadding: 0
                            useDynamicRadius: true
                            toggled: selected
                            colBackground: ClockStyle.colField
                            colBackgroundHover: ClockStyle.colFieldHover
                            colBackgroundActive: Appearance.colors.colLayer2Active
                            colBackgroundToggled: ClockStyle.colPrimary
                            colBackgroundToggledHover: ClockStyle.colPrimaryHover
                            colBackgroundToggledActive: ClockStyle.colPrimaryActive
                            colRipple: Appearance.colors.colLayer2Active
                            colRippleToggled: ClockStyle.colPrimaryActive

                            onClicked: {
                                Booru.setProvider(modelData, true);
                                if (modelData === "danbooru" || modelData === "gelbooru" || modelData === "zerochan") {
                                    root.authProviderTab = modelData;
                                }
                            }

                            contentItem: Item {
                                RowLayout {
                                    id: providerInner
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                        leftMargin: 14
                                        rightMargin: 14
                                    }
                                    spacing: 10

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            StyledText {
                                                Layout.alignment: Qt.AlignVCenter
                                                text: providerRow.info.name
                                                font.family: ClockStyle.fontTitle
                                                font.variableAxes: ClockStyle.axesTitle
                                                font.pixelSize: Appearance.font.pixelSize.normal
                                                color: providerRow.colMain
                                            }

                                            // Compact status chip (strict colour pairs)
                                            Rectangle {
                                                Layout.alignment: Qt.AlignVCenter
                                                radius: Appearance.rounding.full
                                                implicitHeight: 20
                                                implicitWidth: nsfwLbl.implicitWidth + 12
                                                color: providerRow.selected
                                                    ? ColorUtils.applyAlpha(ClockStyle.colOnPrimary, 0.16)
                                                    : (providerRow.info.nsfwSupported
                                                        ? ClockStyle.colTertiaryContainer
                                                        : ClockStyle.colSecondaryContainer)

                                                StyledText {
                                                    id: nsfwLbl
                                                    anchors.centerIn: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: providerRow.selected
                                                        ? ClockStyle.colOnPrimary
                                                        : (providerRow.info.nsfwSupported
                                                            ? ClockStyle.colOnTertiaryContainer
                                                            : ClockStyle.colOnSecondaryContainer)
                                                    text: providerRow.info.nsfwSupported ? "SFW · NSFW" : "SFW"
                                                }
                                            }

                                            Rectangle {
                                                visible: providerRow.info.authMode !== "none"
                                                Layout.alignment: Qt.AlignVCenter
                                                radius: Appearance.rounding.full
                                                implicitHeight: 20
                                                implicitWidth: keyStatusLbl.implicitWidth + 12
                                                color: providerRow.selected
                                                    ? ColorUtils.applyAlpha(ClockStyle.colOnPrimary, 0.16)
                                                    : (providerRow.hasKey
                                                        ? ClockStyle.colPrimaryContainer
                                                        : (providerRow.info.authMode === "required"
                                                            ? ClockStyle.colTertiaryContainer
                                                            : ClockStyle.colPane))

                                                StyledText {
                                                    id: keyStatusLbl
                                                    anchors.centerIn: parent
                                                    verticalAlignment: Text.AlignVCenter
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: providerRow.selected
                                                        ? ClockStyle.colOnPrimary
                                                        : (providerRow.hasKey
                                                            ? ClockStyle.colOnPrimaryContainer
                                                            : (providerRow.info.authMode === "required"
                                                                ? ClockStyle.colOnTertiaryContainer
                                                                : ClockStyle.colOnSurfaceVariant))
                                                    text: providerRow.hasKey
                                                        ? Translation.tr("Key set")
                                                        : (providerRow.info.authMode === "required"
                                                            ? Translation.tr("Key required")
                                                            : Translation.tr("Optional key"))
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: providerRow.info.description
                                            font.pixelSize: ClockStyle.textSmall
                                            color: providerRow.colSub
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MaterialSymbol {
                                        Layout.alignment: Qt.AlignVCenter
                                        visible: providerRow.selected
                                        text: "check_circle"
                                        fill: 1
                                        iconSize: 20
                                        color: ClockStyle.colOnPrimary
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Section 2: API Keys (direct rows on sheet, no nested card) ──
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: Translation.tr("API Credentials")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        font.weight: Font.Bold
                        color: ClockStyle.colOnSurfaceVariant
                    }

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 30
                        implicitWidth: getKeyRow.implicitWidth + 20
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.full
                        buttonRadiusPressed: Appearance.rounding.small
                        colBackground: ClockStyle.colSecondaryContainer
                        colBackgroundHover: ClockStyle.colSecondaryContainerHover
                        colBackgroundActive: ClockStyle.colSecondaryContainerActive
                        colRipple: ClockStyle.colSecondaryContainerActive
                        onClicked: {
                            const url = Booru.providers[root.authProviderTab]?.authUrl;
                            if (url) Qt.openUrlExternally(url);
                        }

                        contentItem: Item {
                            RowLayout {
                                id: getKeyRow
                                anchors.centerIn: parent
                                spacing: 4
                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: Translation.tr("Get key")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: ClockStyle.colOnSecondaryContainer
                                }
                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "open_in_new"
                                    iconSize: 14
                                    color: ClockStyle.colOnSecondaryContainer
                                }
                            }
                        }
                    }
                }

                // Auth provider selector using M3E dashed/filled ClockFormChips
                Flow {
                    Layout.fillWidth: true
                    spacing: ClockStyle.gapSmall

                    ClockFormChip {
                        label: "Danbooru"
                        symbol: Booru.hasCredentials("danbooru") ? "check_circle" : "key"
                        selected: root.authProviderTab === "danbooru"
                        onTriggered: root.authProviderTab = "danbooru"
                    }
                    ClockFormChip {
                        label: "Gelbooru"
                        symbol: Booru.hasCredentials("gelbooru") ? "check_circle" : "key"
                        selected: root.authProviderTab === "gelbooru"
                        onTriggered: root.authProviderTab = "gelbooru"
                    }
                    ClockFormChip {
                        label: "Zerochan"
                        symbol: Booru.hasCredentials("zerochan") ? "check_circle" : "person"
                        selected: root.authProviderTab === "zerochan"
                        onTriggered: root.authProviderTab = "zerochan"
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: ClockStyle.textSmall
                    color: ClockStyle.colSubtext
                    text: root.authProviderTab === "danbooru"
                        ? Translation.tr("Optional. Removes the 2-tag limit and increases rate limits. Stored in your keyring.")
                        : (root.authProviderTab === "gelbooru"
                            ? Translation.tr("Required by Gelbooru API. Copy User ID and API Key from your Account Options page.")
                            : Translation.tr("Recommended by Zerochan API to identify your client and avoid rate limits."))
                }

                ClockFormField {
                    id: idField
                    symbol: root.authProviderTab === "gelbooru" ? "badge" : "person"
                    shapeKind: MaterialShape.Shape.Cookie7Sided
                    caption: root.authProviderTab === "gelbooru"
                        ? Translation.tr("User ID")
                        : Translation.tr("Username")
                    placeholder: root.authProviderTab === "gelbooru"
                        ? Translation.tr("Numeric user ID")
                        : Translation.tr("Your username")
                    onAccepted: {
                        if (root.authProviderTab === "zerochan") root.saveCurrentCredentials();
                        else keyField.focusInput();
                    }
                }

                // API Key row with visibility toggle aligned cleanly inside
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.authProviderTab !== "zerochan"
                    spacing: ClockStyle.gapSmall

                    ClockFormField {
                        id: keyField
                        Layout.fillWidth: true
                        symbol: "key"
                        shapeKind: MaterialShape.Shape.Clover4Leaf
                        caption: Translation.tr("API Key")
                        placeholder: Translation.tr("Paste your API key")
                        input.echoMode: root.showSecret ? TextInput.Normal : TextInput.Password
                        onAccepted: root.saveCurrentCredentials()
                    }

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 48
                        implicitHeight: 66
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: Appearance.rounding.small
                        buttonRadiusPressed: Appearance.rounding.verysmall
                        colBackground: root.showSecret ? ClockStyle.colSecondaryContainer : ClockStyle.colField
                        colBackgroundHover: root.showSecret ? ClockStyle.colSecondaryContainerHover : ClockStyle.colFieldHover
                        colBackgroundActive: ClockStyle.colSecondaryContainerActive
                        colRipple: ClockStyle.colSecondaryContainerActive
                        onClicked: root.showSecret = !root.showSecret

                        contentItem: Item {
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: root.showSecret ? "visibility_off" : "visibility"
                                iconSize: 20
                                color: root.showSecret ? ClockStyle.colOnSecondaryContainer : ClockStyle.colOnSurfaceVariant
                            }
                        }

                        StyledToolTip {
                            text: root.showSecret ? Translation.tr("Hide API key") : Translation.tr("Show API key")
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.savedNotice.length > 0
                    text: root.savedNotice
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: ClockStyle.colPrimary
                }

                // ── Section 3: Images per page ───────────────────────────
                StyledText {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    text: Translation.tr("Images per page")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: ClockStyle.colOnSurfaceVariant
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: ClockStyle.gapSmall

                    Repeater {
                        model: [10, 20, 30, 40]
                        delegate: ClockFormChip {
                            required property int modelData
                            label: `${modelData}`
                            selected: Config.options.sidebar.booru.limit === modelData
                            onTriggered: Config.options.sidebar.booru.limit = modelData
                        }
                    }
                }
            }
        }

        // ── Sheet footer (M3E §6.1: dashed secondary + filled primary) ───
        RowLayout {
            Layout.fillWidth: true
            spacing: ClockStyle.gapSmall

            ClockSheetAction {
                Layout.fillWidth: true
                label: Translation.tr("Clear")
                symbol: "delete_outline"
                onClicked: root.clearCurrentCredentials()
            }

            ClockSheetAction {
                Layout.fillWidth: true
                primary: true
                label: Translation.tr("Save key")
                symbol: "check"
                onClicked: root.saveCurrentCredentials()
            }
        }
    }
}
