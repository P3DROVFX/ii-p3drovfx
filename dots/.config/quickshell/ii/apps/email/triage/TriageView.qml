import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import ".."
import "../EmailIconRules.js" as IconRules

Item {
    id: root

    property ListModel model: ListModel {}
    property bool loading: false
    property string activeTab: "inbox"

    // Optional overrides for sandbox / unit testing (falls back to EmailService)
    property var externalCardsById: null
    property var currentCard: {
        const card = externalCardsById ? externalCardsById[selectedMessageId] : EmailService.currentTriageCard;
        return card?.messageId === selectedMessageId ? card : null;
    }
    property bool loadingCard: externalCardsById ? false : EmailService.loadingTriageCard
    property bool enrichingCard: externalCardsById ? false : EmailService.enrichingTriageCard

    signal viewOriginalRequested(string messageId, string threadId)
    signal composeRequested
    signal actionDispatched(string actionId, var action, string extraText)

    property string selectedServiceFilter: "all"
    property string readFilter: "all" // "all" | "unread" | "snoozed"
    property string searchQuery: ""
    property bool searchExpanded: false
    property string selectedMessageId: ""
    property bool showDetails: false
    property bool laterMenuOpen: false
    property string toastText: ""
    property bool toastError: false

    // Trigger reactive recomputation when model or snooze state changes
    property int _modelRev: 0

    Connections {
        target: root.model
        function onCountChanged() { root._modelRev++; root._ensureSelection(); }
        function onDataChanged() { root._modelRev++; }
    }

    Connections {
        target: EmailService
        function onTriageStateVersionChanged() { root._modelRev++; }
        function onTriageActionResult(actionId, ok, message) {
            if (message && message.length > 0) {
                root.showToast(message, !ok);
            }
            if (ok && (actionId === "snooze" || actionId === "mark_read")) {
                root._advanceSelection();
            }
        }
    }

    Component.onCompleted: {
        if (!externalCardsById) {
            EmailService.loadTriageState();
        }
        root._ensureSelection();
    }

    Timer {
        id: toastTimer
        interval: 3200
        onTriggered: root.toastText = ""
    }

    function showToast(msg, isErr) {
        root.toastText = msg;
        root.toastError = Boolean(isErr);
        toastTimer.restart();
    }

    function _kindIcon(kind) {
        switch (kind) {
        case "security_alert": return "shield";
        case "github_ci": return "error_outline";
        case "github_review_comment": return "chat_bubble_outline";
        case "github_review_request": return "rate_review";
        case "calendar_invite": return "event";
        case "bill": return "receipt_long";
        case "otp": return "pin";
        case "order": return "local_shipping";
        case "offer": return "local_offer";
        case "activity": return "notifications";
        case "service_update": return "campaign";
        default: return "mail";
        }
    }

    function _shortRelativeTime(timestamp) {
        if (!timestamp) return "";
        const diff = Math.max(0, Math.floor(Date.now() / 1000) - Number(timestamp));
        if (diff < 120) return "now";
        if (diff < 3600) return Math.floor(diff / 60) + "m";
        if (diff < 86400) return Math.floor(diff / 3600) + "h";
        return Math.floor(diff / 86400) + "d";
    }

    function _allItemsSnapshot() {
        const rev = root._modelRev; // reactive dependency
        let arr = [];
        if (!root.model) return arr;
        for (let i = 0; i < root.model.count; i++) {
            const it = root.model.get(i);
            const snoozed = !root.externalCardsById && EmailService.isSnoozed(it.id);
            const svcId = it.triageServiceId || IconRules.classify(it.subject || "", it.from || "", it.snippet || "");
            const svcName = it.triageServiceName || (svcId.charAt(0).toUpperCase() + svcId.slice(1));
            const svcIcon = it.triageServiceIcon || svcId;
            arr.push({
                id: it.id,
                threadId: it.threadId || "",
                subject: it.subject || "(no subject)",
                from: it.from || "",
                snippet: it.snippet || "",
                unread: Boolean(it.unread),
                timestamp: Number(it.timestamp || 0),
                serviceId: svcId,
                serviceName: svcName,
                serviceIcon: svcIcon,
                kind: it.triageKind || "generic",
                badge: it.triageBadge || "Message",
                shortTitle: it.triageShortTitle || it.subject || "(no subject)",
                snoozed: snoozed
            });
        }
        return arr;
    }

    // Dynamic top service chips (All + unique services with count)
    readonly property var serviceChips: {
        const items = root._allItemsSnapshot();
        let activeItems = items.filter(it => !it.snoozed || root.readFilter === "snoozed");
        let map = {};
        let order = [];
        for (let i = 0; i < activeItems.length; i++) {
            const it = activeItems[i];
            if (!map[it.serviceId]) {
                map[it.serviceId] = {
                    id: it.serviceId,
                    name: it.serviceName,
                    icon: it.serviceIcon,
                    count: 0
                };
                order.push(it.serviceId);
            }
            map[it.serviceId].count++;
        }
        let chips = [{ id: "all", name: Translation.tr("All"), icon: "", count: activeItems.length }];
        for (let j = 0; j < order.length && chips.length < 8; j++) {
            chips.push(map[order[j]]);
        }
        return chips;
    }

    readonly property var filteredItems: {
        const items = root._allItemsSnapshot();
        const q = root.searchQuery.trim().toLowerCase();
        return items.filter(it => {
            if (root.readFilter === "snoozed") {
                if (!it.snoozed) return false;
            } else {
                if (it.snoozed) return false;
                if (root.readFilter === "unread" && !it.unread) return false;
            }
            if (root.selectedServiceFilter !== "all" && it.serviceId !== root.selectedServiceFilter)
                return false;
            if (q.length > 0) {
                const hay = (it.badge + " " + it.shortTitle + " " + it.subject + " " + it.from + " " + it.serviceName).toLowerCase();
                if (hay.indexOf(q) === -1) return false;
            }
            return true;
        });
    }

    readonly property var selectedListItem: {
        const list = root.filteredItems;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === root.selectedMessageId) return list[i];
        }
        return null;
    }

    function _ensureSelection() {
        if (!visible) return;
        const list = root.filteredItems;
        if (list.length === 0) {
            root.selectedMessageId = "";
            return;
        }
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === root.selectedMessageId) return;
        }
        selectItem(list[0]);
    }

    function _advanceSelection() {
        const list = root.filteredItems;
        let idx = -1;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === root.selectedMessageId) { idx = i; break; }
        }
        if (idx >= 0 && idx + 1 < list.length) {
            selectItem(list[idx + 1]);
        } else if (list.length > 0) {
            selectItem(list[0]);
        }
    }

    function selectItem(item) {
        if (!item) return;
        root.selectedMessageId = item.id;
        root.showDetails = false;
        root.laterMenuOpen = false;
        if (!root.externalCardsById) {
            EmailService.fetchTriageCard(item.id);
        }
    }

    function _handleCardAction(action, extraText) {
        if (!action) return;
        root.actionDispatched(action.id || action.handler || "", action, extraText || "");
        if (action.handler === "view_original") {
            if (root.selectedListItem) {
                root.viewOriginalRequested(root.selectedListItem.id, root.selectedListItem.threadId);
            }
            return;
        }
        if (!root.externalCardsById) {
            EmailService.runTriageAction(action, extraText || "");
        } else {
            root.showToast((action.label || action.id || "Action") + " triggered", false);
        }
    }

    function _markCurrentRead() {
        const item = root.selectedListItem;
        if (!item) return;
        if (!root.externalCardsById) {
            EmailService.markAsRead(item.id);
            for (let i = 0; i < root.model.count; i++) {
                if (root.model.get(i).id === item.id) {
                    root.model.setProperty(i, "unread", false);
                    break;
                }
            }
            EmailService.decrementUnreadForModel(root.model);
        }
        root.showToast(Translation.tr("Marked as read"), false);
        root._advanceSelection();
    }

    onFilteredItemsChanged: _ensureSelection()
    onVisibleChanged: _ensureSelection()

    // Outer container surface matching EmailInbox (colLayer0)
    Rectangle {
        id: outerSurface
        anchors.fill: parent
        color: Config.options.appearance.transparency.enable ? Appearance.colors.colLayer0 : Appearance.m3colors.m3surfaceContainerLow
        topLeftRadius: Appearance.rounding.verysmall
        topRightRadius: Appearance.rounding.windowRounding
        bottomLeftRadius: Appearance.rounding.verysmall
        bottomRightRadius: Appearance.rounding.windowRounding
        antialiasing: true

        // ─── TOP SERVICE FILTER BAR (anchored to top, fixed height) ─────────
        RowLayout {
            id: topBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 14
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            height: 40
            spacing: 8

            Flickable {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                contentWidth: chipRow.implicitWidth
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                RowLayout {
                    id: chipRow
                    height: parent.height
                    spacing: 8

                    Repeater {
                        model: root.serviceChips
                        delegate: RippleButton {
                            id: svcChip
                            required property var modelData
                            readonly property bool selected: root.selectedServiceFilter === modelData.id

                            implicitWidth: chipInner.implicitWidth + 24
                            implicitHeight: 34
                            Layout.alignment: Qt.AlignVCenter
                            buttonRadius: Math.min(height / 2, Appearance.rounding.large)

                            colBackground: selected ? Appearance.colors.colSecondaryContainer : "transparent"
                            colBackgroundHover: selected ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                            colRipple: selected ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active

                            onClicked: root.selectedServiceFilter = modelData.id

                            DashedBorder {
                                anchors.fill: parent
                                visible: !svcChip.selected
                                radius: svcChip.buttonRadius
                                borderWidth: 1
                                dashLength: 5
                                gapLength: 4
                                color: svcChip.hovered ? Appearance.colors.colOutline : Appearance.colors.colOutlineVariant
                            }

                            contentItem: RowLayout {
                                id: chipInner
                                anchors.centerIn: parent
                                spacing: 7

                                EmailIcon {
                                    visible: modelData.icon !== ""
                                    icon: modelData.icon
                                    iconSize: 15
                                    Layout.preferredWidth: 16
                                    Layout.preferredHeight: 16
                                    color: svcChip.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                                }

                                StyledText {
                                    text: modelData.name
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: svcChip.selected ? Font.DemiBold : Font.Medium
                                    color: svcChip.selected ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                                }

                                Rectangle {
                                    implicitWidth: Math.max(20, cntTxt.implicitWidth + 10)
                                    implicitHeight: 20
                                    radius: 10
                                    color: svcChip.selected ? Appearance.colors.colPrimary : Appearance.colors.colLayer2

                                    StyledText {
                                        id: cntTxt
                                        anchors.centerIn: parent
                                        text: String(modelData.count)
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: svcChip.selected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurfaceVariant
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Expandable search input (surface fill, no solid border)
            Rectangle {
                visible: root.searchExpanded
                Layout.preferredWidth: 200
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                radius: Math.min(height / 2, Appearance.rounding.large)
                color: searchInput.activeFocus ? Appearance.m3colors.m3surfaceContainerHighest : Appearance.m3colors.m3surfaceContainerHigh

                Behavior on color {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(parent)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 6

                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.small
                        clip: true
                        onTextChanged: root.searchQuery = text

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !searchInput.text && !searchInput.activeFocus
                            text: Translation.tr("Filter tasks...")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnSurfaceVariant
                            opacity: 0.7
                        }
                    }

                    RippleButton {
                        visible: searchInput.text.length > 0
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        buttonRadius: 11
                        colBackground: "transparent"
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        onClicked: searchInput.text = ""
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 15
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                    }
                }
            }

            // Search toggle button (DashedBorder when idle, secondaryContainer when active)
            RippleButton {
                id: searchToggleBtn
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                buttonRadius: 17
                colBackground: root.searchExpanded ? Appearance.colors.colSecondaryContainer : "transparent"
                colBackgroundHover: root.searchExpanded ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                colRipple: root.searchExpanded ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                onClicked: {
                    root.searchExpanded = !root.searchExpanded;
                    if (root.searchExpanded) searchInput.forceActiveFocus();
                    else searchInput.text = "";
                }

                DashedBorder {
                    anchors.fill: parent
                    visible: !root.searchExpanded
                    radius: searchToggleBtn.buttonRadius
                    borderWidth: 1
                    dashLength: 5
                    gapLength: 4
                    color: searchToggleBtn.hovered ? Appearance.colors.colOutline : Appearance.colors.colOutlineVariant
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "search"
                    iconSize: 18
                    color: root.searchExpanded ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                }
            }

            // Read filter cycler (All -> Unread -> Later)
            RippleButton {
                id: filterBtn
                implicitWidth: filterRow.implicitWidth + 22
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                buttonRadius: Math.min(height / 2, Appearance.rounding.large)
                colBackground: root.readFilter !== "all" ? Appearance.colors.colSecondaryContainer : "transparent"
                colBackgroundHover: root.readFilter !== "all" ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
                colRipple: root.readFilter !== "all" ? Appearance.colors.colSecondaryContainerActive : Appearance.colors.colLayer2Active
                onClicked: {
                    if (root.readFilter === "all") root.readFilter = "unread";
                    else if (root.readFilter === "unread") root.readFilter = "snoozed";
                    else root.readFilter = "all";
                }

                DashedBorder {
                    anchors.fill: parent
                    visible: root.readFilter === "all"
                    radius: filterBtn.buttonRadius
                    borderWidth: 1
                    dashLength: 5
                    gapLength: 4
                    color: filterBtn.hovered ? Appearance.colors.colOutline : Appearance.colors.colOutlineVariant
                }

                contentItem: RowLayout {
                    id: filterRow
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialSymbol {
                        text: "filter_list"
                        iconSize: 17
                        color: root.readFilter !== "all" ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                    }

                    StyledText {
                        text: root.readFilter === "all" ? Translation.tr("All")
                            : (root.readFilter === "unread" ? Translation.tr("Unread") : Translation.tr("Later"))
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: root.readFilter !== "all" ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                    }
                }
            }
        }

        // ─── MASTER-DETAIL BODY (anchored below topBar, fills remaining height) ──
        Item {
            id: masterDetailArea
            anchors.top: topBar.bottom
            anchors.topMargin: 12
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.bottomMargin: 14

            // LEFT COLUMN: Task list matching EmailInbox.qml (dynamic radius, EmailIcon, click bounce, real subject + tags)
            ClippingRectangle {
                id: leftListColumn
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                width: Math.min(370, Math.max(270, masterDetailArea.width * 0.32))
                color: "transparent"
                radius: Appearance.rounding.large

                property int pressedIndex: -1
                readonly property int selectedIndex: {
                    const list = root.filteredItems;
                    for (let i = 0; i < list.length; i++) {
                        if (list[i].id === root.selectedMessageId) return i;
                    }
                    return -1;
                }

                ListView {
                    id: taskListView
                    anchors.fill: parent
                    spacing: 4
                    clip: true
                    model: root.filteredItems
                    boundsBehavior: Flickable.StopAtBounds

                    footer: Item {
                        width: taskListView.width
                        height: pager.visible ? pager.implicitHeight + 56 : 0

                        EmailPagination {
                            id: pager
                            anchors.top: parent.top
                            anchors.topMargin: 24
                            anchors.horizontalCenter: parent.horizontalCenter
                            tab: root.activeTab
                            loading: root.loading
                            onCurrentPageChanged: taskListView.positionViewAtBeginning()
                        }
                    }

                    delegate: Item {
                        id: rowShell
                        required property var modelData
                        required property int index

                        readonly property bool selected: root.selectedMessageId === modelData.id
                        readonly property bool isPressed: rowMouse.pressed
                        readonly property bool isAbovePressed: leftListColumn.pressedIndex === index + 1 && leftListColumn.pressedIndex !== -1
                        readonly property bool isBelowPressed: leftListColumn.pressedIndex === index - 1 && leftListColumn.pressedIndex !== -1
                        readonly property bool isAboveSelected: leftListColumn.selectedIndex === index + 1 && leftListColumn.selectedIndex !== -1
                        readonly property bool isBelowSelected: leftListColumn.selectedIndex === index - 1 && leftListColumn.selectedIndex !== -1

                        width: taskListView.width
                        height: 76

                        transformOrigin: Item.Center
                        scale: isPressed ? 0.96 : 1.0
                        Behavior on scale {
                            enabled: !Appearance.reducedMotion
                            NumberAnimation {
                                duration: rowShell.isPressed ? 60 : 300
                                easing.type: rowShell.isPressed ? Easing.OutQuad : Easing.OutBack
                            }
                        }

                        Rectangle {
                            id: listRow
                            anchors.fill: parent
                            antialiasing: true

                            color: rowShell.selected
                                ? (rowShell.isPressed ? Appearance.colors.colPrimaryActive : (rowMouse.containsMouse ? Appearance.colors.colPrimaryHover : Appearance.colors.colPrimary))
                                : (rowShell.isPressed ? Appearance.colors.colSecondaryContainerActive : (rowMouse.containsMouse ? Appearance.colors.colSecondaryContainerHover : (modelData.unread ? Appearance.colors.colSecondaryContainer : Appearance.colors.colSurfaceContainerHigh)))

                            Behavior on color {
                                enabled: !Appearance.reducedMotion
                                ColorAnimation { duration: 200 }
                            }

                            readonly property real pillR: Math.min(height / 2, Appearance.rounding.verylarge)
                            topLeftRadius: rowShell.isPressed || rowShell.selected ? pillR : (index === 0 ? Appearance.rounding.large : (rowShell.isBelowPressed || rowShell.isBelowSelected ? Appearance.rounding.large : Appearance.rounding.small))
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: rowShell.isPressed || rowShell.selected ? pillR : (index === taskListView.count - 1 ? Appearance.rounding.large : (rowShell.isAbovePressed || rowShell.isAboveSelected ? Appearance.rounding.large : Appearance.rounding.small))
                            bottomRightRadius: bottomLeftRadius

                            Behavior on topLeftRadius {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }
                            Behavior on topRightRadius {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }
                            Behavior on bottomLeftRadius {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }
                            Behavior on bottomRightRadius {
                                enabled: !Appearance.reducedMotion
                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                            }

                            readonly property color fgPrimary: rowShell.selected
                                ? Appearance.colors.colOnPrimary
                                : (modelData.unread ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface)
                            readonly property color fgSecondary: rowShell.selected
                                ? Appearance.colors.colOnPrimary
                                : (modelData.unread ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                spacing: 10

                                // Same EmailIcon avatar system as normal EmailInbox
                                Rectangle {
                                    Layout.preferredWidth: 44
                                    Layout.preferredHeight: 44
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: Appearance.rounding.full
                                    antialiasing: true
                                    color: rowShell.selected
                                        ? Appearance.colors.colPrimaryContainer
                                        : (rowShell.isPressed ? Appearance.colors.colSurfaceContainerHigh : Appearance.colors.colSurfaceContainerHighest)

                                    Behavior on color {
                                        enabled: !Appearance.reducedMotion
                                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                    }

                                    EmailIcon {
                                        anchors.centerIn: parent
                                        subject: modelData.subject
                                        sender: modelData.from
                                        snippet: modelData.snippet
                                        unread: modelData.unread
                                        iconSize: 20
                                        isPressed: rowShell.isPressed
                                        color: rowShell.selected ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurfaceVariant
                                    }
                                }

                                // Unread dot (same as EmailInbox)
                                Rectangle {
                                    visible: modelData.unread && !rowShell.selected
                                    Layout.preferredWidth: 7
                                    Layout.preferredHeight: 7
                                    Layout.alignment: Qt.AlignVCenter
                                    radius: Appearance.rounding.full
                                    color: Appearance.colors.colPrimary
                                }

                                // Real email subject on top + task tag & sender below
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: false
                                        spacing: 6

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.subject
                                            font.pixelSize: Appearance.font.pixelSize.normal
                                            font.weight: (modelData.unread || rowShell.selected) ? Font.Bold : Font.Medium
                                            color: listRow.fgPrimary
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            text: root._shortRelativeTime(modelData.timestamp)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: listRow.fgSecondary
                                            opacity: 0.85
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: false
                                        spacing: 6

                                        // Task kind tag pill (shown for actionable kinds, hidden for generic "Message")
                                        Rectangle {
                                            visible: modelData.kind !== "generic"
                                            implicitWidth: tagRow.implicitWidth + 12
                                            implicitHeight: 20
                                            radius: 10
                                            color: rowShell.selected
                                                ? Appearance.colors.colPrimaryContainer
                                                : Appearance.colors.colSurfaceContainerHighest

                                            RowLayout {
                                                id: tagRow
                                                anchors.centerIn: parent
                                                spacing: 4

                                                MaterialSymbol {
                                                    text: root._kindIcon(modelData.kind)
                                                    iconSize: 12
                                                    color: rowShell.selected
                                                        ? Appearance.colors.colOnPrimaryContainer
                                                        : Appearance.colors.colOnSurfaceVariant
                                                }

                                                StyledText {
                                                    text: Translation.tr(modelData.badge)
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: rowShell.selected
                                                        ? Appearance.colors.colOnPrimaryContainer
                                                        : Appearance.colors.colOnSurfaceVariant
                                                }
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.serviceName
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: listRow.fgSecondary
                                            opacity: rowShell.selected ? 0.9 : 0.78
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: leftListColumn.pressedIndex = index
                                onReleased: if (leftListColumn.pressedIndex === index) leftListColumn.pressedIndex = -1
                                onCanceled: if (leftListColumn.pressedIndex === index) leftListColumn.pressedIndex = -1
                                onClicked: root.selectItem(modelData)
                            }
                        }
                    }

                    // Empty list state (Expressive shape §4)
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: taskListView.count === 0 && !root.loading
                        spacing: 10

                        MaterialShape {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: 64
                            implicitHeight: 64
                            shape: MaterialShape.Shape.Flower
                            color: Appearance.colors.colSecondaryContainer

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "done_all"
                                iconSize: 30
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Translation.tr("All caught up")
                            font.family: Appearance.font.family.title
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.Bold
                            color: Appearance.colors.colOnSurface
                        }
                    }
                }
            }

            // RIGHT COLUMN: Active Task Card (colLayer1 slab, NO border)
            Rectangle {
                id: detailCard
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: leftListColumn.right
                anchors.leftMargin: 12
                anchors.right: parent.right
                radius: Appearance.rounding.verylarge
                color: Appearance.colors.colLayer1
                clip: true

                Item {
                    id: detailContent
                    anchors.fill: parent
                    anchors.margins: 24
                    visible: root.selectedListItem !== null

                    // 1. Card Top Header (anchored top, fixed height, compact left/right groups)
                    RowLayout {
                        id: cardHeader
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 44
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            Layout.fillWidth: false
                            Layout.alignment: Qt.AlignVCenter
                            radius: 19
                            color: Appearance.colors.colSurfaceContainerHighest

                            EmailIcon {
                                anchors.centerIn: parent
                                icon: root.currentCard ? root.currentCard.service.icon : (root.selectedListItem ? root.selectedListItem.serviceIcon : "person")
                                iconSize: 18
                                width: 20
                                height: 20
                                color: Appearance.colors.colOnSurface
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: false
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 1

                            StyledText {
                                text: root.currentCard ? root.currentCard.service.name : (root.selectedListItem ? root.selectedListItem.serviceName : "")
                                font.pixelSize: Appearance.font.pixelSize.large
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnSurface
                            }

                            StyledText {
                                readonly property string badgeTxt: root.currentCard ? root.currentCard.badge : (root.selectedListItem ? root.selectedListItem.badge : "")
                                readonly property string relTxt: root.selectedListItem ? EmailService.formatRelativeDate(root.selectedListItem.timestamp) : ""
                                text: Translation.tr(badgeTxt) + (relTxt ? (" · " + relTxt) : "")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Details toggle
                        TriageActionButton {
                            Layout.alignment: Qt.AlignVCenter
                            label: Translation.tr("Details")
                            style: root.showDetails ? "tonal" : "outlined"
                            onClicked: root.showDetails = !root.showDetails
                        }

                        // Pop-out original email icon button
                        TriageActionButton {
                            Layout.alignment: Qt.AlignVCenter
                            iconName: "open_in_new"
                            style: "icon"
                            onClicked: {
                                if (root.selectedListItem) {
                                    root.viewOriginalRequested(root.selectedListItem.id, root.selectedListItem.threadId);
                                }
                            }
                        }
                    }

                    // 2. Bottom Stack (Toast + Later Picker + Universal Footer, anchored bottom)
                    Column {
                        id: cardFooterStack
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 10

                        // Inline action feedback toast
                        Rectangle {
                            visible: root.toastText !== ""
                            width: parent.width
                            height: 36
                            radius: Appearance.rounding.normal
                            color: root.toastError ? Appearance.m3colors.m3errorContainer : Appearance.m3colors.m3successContainer

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 8

                                MaterialSymbol {
                                    text: root.toastError ? "error" : "check_circle"
                                    iconSize: 16
                                    color: root.toastError ? Appearance.m3colors.m3onErrorContainer : Appearance.m3colors.m3onSuccessContainer
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.toastText
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.Medium
                                    color: root.toastError ? Appearance.m3colors.m3onErrorContainer : Appearance.m3colors.m3onSuccessContainer
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        // Quick Snooze ("Later") picker bar
                        RowLayout {
                            visible: root.laterMenuOpen
                            width: parent.width
                            height: 42
                            spacing: 8

                            StyledText {
                                text: Translation.tr("Remind me:")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                            }

                            Repeater {
                                model: [
                                    { label: Translation.tr("1 hour"), mins: 60 },
                                    { label: Translation.tr("3 hours"), mins: 180 },
                                    { label: Translation.tr("Tomorrow"), mins: 1440 }
                                ]
                                delegate: TriageActionButton {
                                    required property var modelData
                                    label: modelData.label
                                    style: "tonal"
                                    onClicked: {
                                        root.laterMenuOpen = false;
                                        if (root.selectedListItem) {
                                            if (!root.externalCardsById) {
                                                EmailService.snoozeMessage(root.selectedListItem.id, modelData.mins);
                                            }
                                            root.showToast(Translation.tr("Snoozed for ") + modelData.label, false);
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
                        }

                        // Universal Footer: View original email | Later | Mark read
                        RowLayout {
                            width: parent.width
                            height: 44
                            spacing: 10

                            // View original email button (dashed outlined button with surface fill)
                            TriageActionButton {
                                Layout.alignment: Qt.AlignVCenter
                                label: Translation.tr("View original email") + " ↗"
                                iconName: "mail_outline"
                                style: "outlined"
                                onClicked: {
                                    if (root.selectedListItem) {
                                        root.viewOriginalRequested(root.selectedListItem.id, root.selectedListItem.threadId);
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            TriageActionButton {
                                Layout.alignment: Qt.AlignVCenter
                                label: root.readFilter === "snoozed" ? Translation.tr("Unsnooze") : Translation.tr("Later")
                                iconName: "schedule"
                                style: "tonal"
                                onClicked: {
                                    if (root.readFilter === "snoozed" && root.selectedListItem) {
                                        if (!root.externalCardsById) EmailService.unsnoozeMessage(root.selectedListItem.id);
                                        root.showToast(Translation.tr("Moved back to inbox"), false);
                                    } else {
                                        root.laterMenuOpen = !root.laterMenuOpen;
                                    }
                                }
                            }

                            TriageActionButton {
                                Layout.alignment: Qt.AlignVCenter
                                label: Translation.tr("Mark read")
                                iconName: "done_all"
                                style: "tonal"
                                onClicked: root._markCurrentRead()
                            }
                        }
                    }

                    // 3. Card Body (anchored strictly between cardHeader and cardFooterStack)
                    Item {
                        id: cardBodyArea
                        anchors.top: cardHeader.bottom
                        anchors.topMargin: 20
                        anchors.bottom: cardFooterStack.top
                        anchors.bottomMargin: 16
                        anchors.left: parent.left
                        anchors.right: parent.right

                        // Loading indicator while fetching full card
                        ColumnLayout {
                            anchors.centerIn: parent
                            visible: root.loadingCard && !root.currentCard
                            spacing: 12

                            MaterialLoadingIndicator {
                                Layout.alignment: Qt.AlignHCenter
                                implicitSize: 48
                                loading: parent.visible
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Translation.tr("Preparing task card...")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }

                        StyledFlickable {
                            id: cardScroll
                            anchors.fill: parent
                            visible: root.currentCard !== null
                            contentHeight: cardLoader.implicitHeight + 12
                            clip: true

                            Connections {
                                target: root
                                function onSelectedMessageIdChanged() {
                                    cardScroll.contentY = 0;
                                }
                            }

                            Loader {
                                id: cardLoader
                                width: parent.width
                                source: {
                                    if (!root.currentCard) return "";
                                    switch (root.currentCard.kind) {
                                    case "security_alert": return "TriageSecurityCard.qml";
                                    case "github_review_comment": return "TriageGithubCommentCard.qml";
                                    case "github_review_request": return "TriageGithubPrCard.qml";
                                    case "calendar_invite": return "TriageCalendarCard.qml";
                                    case "bill": return "TriageBillCard.qml";
                                    case "order": return "TriageOrderCard.qml";
                                    default: return "TriageGenericCard.qml";
                                    }
                                }
                                onLoaded: {
                                    if (!item) return;
                                    item.card = Qt.binding(() => root.currentCard);
                                    item.showDetails = Qt.binding(() => root.showDetails);
                                    if (item.hasOwnProperty("enriching")) {
                                        item.enriching = Qt.binding(() => root.enrichingCard);
                                    }
                                    if (item.hasOwnProperty("paid")) {
                                        item.paid = Qt.binding(() => {
                                            const _v = EmailService.triageStateVersion;
                                            return root.currentCard ? EmailService.isPaid(root.currentCard.messageId) : false;
                                        });
                                    }
                                    item.actionTriggered.connect(root._handleCardAction);
                                }
                            }
                        }
                    }
                }

                // Empty selection placeholder
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: root.selectedListItem === null
                    spacing: 10

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: "inbox"
                        iconSize: 44
                        color: Appearance.colors.colOnSurfaceVariant
                        opacity: 0.5
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Select a task to view details")
                        font.pixelSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }
            }
        }
    }
}
