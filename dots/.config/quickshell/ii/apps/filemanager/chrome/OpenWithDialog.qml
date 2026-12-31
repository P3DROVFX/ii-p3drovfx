pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Material 3 Expressive "Open with" modal popup.
 *
 * Fixed-size centered card with scrollable virtualized app list, live search,
 * Recommended / All apps filter, "Always use" default toggle, keyboard navigation,
 * and zero RAM when closed (hosted inside a Loader in filemanager.qml).
 */
Item {
    id: root

    required property var store

    readonly property var targetItem: root.store?.openWithItem ?? null
    readonly property var targetPaths: {
        const list = root.store?.openWithPaths ?? [];
        if (Array.isArray(list) && list.length > 0)
            return list;
        const p = String(root.targetItem?.path ?? "");
        return p.length > 0 ? [p] : [];
    }
    readonly property string primaryPath: targetPaths.length > 0 ? String(targetPaths[0]) : ""
    readonly property string fileName: {
        const n = String(root.targetItem?.name ?? "");
        if (n.length > 0) return n;
        const p = root.primaryPath;
        const idx = p.lastIndexOf("/");
        return idx >= 0 ? p.slice(idx + 1) : p;
    }

    property bool loading: true
    property bool launching: false
    property string mime: ""
    property string mimeDesc: ""
    property var recommendedApps: []
    property var otherApps: []
    property string searchQuery: ""
    property bool showAllApps: false
    property string selectedAppId: ""
    property bool setAsDefault: false
    property bool _entered: false
    property string _lastFetchedPath: ""

    readonly property var displayedApps: {
        const q = root.searchQuery.trim().toLowerCase();
        const rec = Array.isArray(root.recommendedApps) ? root.recommendedApps : [];
        const oth = Array.isArray(root.otherApps) ? root.otherApps : [];
        const base = (root.showAllApps || q.length > 0 || rec.length === 0)
            ? rec.concat(oth)
            : rec;
        if (q.length === 0)
            return base;
        const out = [];
        for (let i = 0; i < base.length; i++) {
            const a = base[i];
            const nm = String(a?.name ?? "").toLowerCase();
            const ds = String(a?.description ?? "").toLowerCase();
            const id = String(a?.id ?? "").toLowerCase();
            if (nm.indexOf(q) >= 0 || ds.indexOf(q) >= 0 || id.indexOf(q) >= 0)
                out.push(a);
        }
        return out;
    }

    readonly property var selectedApp: {
        const list = root.displayedApps;
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.id ?? "") === root.selectedAppId)
                return list[i];
        }
        return null;
    }

    function resolveIconSource(rawIcon: string): string {
        const s = String(rawIcon ?? "").trim();
        if (s.length === 0)
            return "";
        if (s.startsWith("/"))
            return "file://" + s;
        return Quickshell.iconPath(s, true);
    }

    function fetchApps(): void {
        if (root.primaryPath.length === 0) {
            root.loading = false;
            return;
        }
        if (root._lastFetchedPath === root.primaryPath)
            return;
        root._lastFetchedPath = root.primaryPath;
        root.loading = true;
        root.recommendedApps = [];
        root.otherApps = [];
        root.selectedAppId = "";
        root.mime = "";
        root.mimeDesc = "";
        FileManagerService.loadOpenWithApps(root.primaryPath, res => {
            root.loading = false;
            if (!res || !res.ok) {
                root.recommendedApps = [];
                root.otherApps = [];
                return;
            }
            root.mime = String(res.mime ?? "");
            root.mimeDesc = String(res.mimeDesc ?? res.mime ?? "");
            const rec = Array.isArray(res.recommended) ? res.recommended : [];
            const oth = Array.isArray(res.other) ? res.other : [];
            root.recommendedApps = rec;
            root.otherApps = oth;
            if (rec.length > 0) {
                root.selectedAppId = String(rec[0].id ?? "");
            } else if (oth.length > 0) {
                root.showAllApps = true;
                root.selectedAppId = String(oth[0].id ?? "");
            }
        });
    }

    function closeDialog(): void {
        if (root.store)
            root.store.closeOpenWith();
    }

    function launchSelected(): void {
        if (root.launching || root.selectedAppId.length === 0 || root.targetPaths.length === 0)
            return;
        const appName = String(root.selectedApp?.name ?? root.selectedAppId);
        root.launching = true;
        FileManagerService.launchOpenWithApp(
            root.selectedAppId,
            root.targetPaths,
            root.setAsDefault,
            root.mime,
            res => {
                root.launching = false;
                if (res && res.ok) {
                    if (root.store) {
                        const msg = root.setAsDefault
                            ? Translation.tr("Opened with %1 (set as default)").arg(appName)
                            : Translation.tr("Opened with %1").arg(appName);
                        root.store.showToast(msg, "open_in_new", "", null);
                    }
                    root.closeDialog();
                } else {
                    if (root.store)
                        root.store.showToast(String(res?.error ?? Translation.tr("Failed to launch %1").arg(appName)), "error", "", null);
                }
            }
        );
    }

    function moveSelection(delta: int): void {
        const list = root.displayedApps;
        if (list.length === 0)
            return;
        let idx = -1;
        for (let i = 0; i < list.length; i++) {
            if (String(list[i]?.id ?? "") === root.selectedAppId) {
                idx = i;
                break;
            }
        }
        const nextIdx = idx < 0
            ? (delta > 0 ? 0 : list.length - 1)
            : Math.max(0, Math.min(list.length - 1, idx + delta));
        root.selectedAppId = String(list[nextIdx]?.id ?? "");
        appListView.positionViewAtIndex(nextIdx, ListView.Contain);
    }

    onPrimaryPathChanged: fetchApps()

    Component.onCompleted: {
        fetchApps();
        Qt.callLater(() => {
            root._entered = true;
            searchInput.forceActiveFocus();
        });
    }

    focus: true
    Keys.onEscapePressed: root.closeDialog()
    Keys.onReturnPressed: root.launchSelected()
    Keys.onEnterPressed: root.launchSelected()
    Keys.onDownPressed: root.moveSelection(1)
    Keys.onUpPressed: root.moveSelection(-1)

    // Scrim backdrop — blocks all clicks, hover, and scroll wheel from reaching background views
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.44)
        opacity: root._entered ? 1.0 : 0.0
        Behavior on opacity {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.AllButtons
            onClicked: root.closeDialog()
            onWheel: wheel => wheel.accepted = true
        }

        WheelHandler {
            acceptedDevices: PointerDevice.AllDevices
            onWheel: event => event.accepted = true
        }
    }

    // Shadow behind fixed-size M3E dialog card
    StyledRectangularShadow {
        target: dialogCard
        radius: dialogCard.radius
        blur: 0.9 * Appearance.sizes.elevationMargin
        spread: 0
        opacity: dialogCard.opacity
    }

    // Fixed-size M3E Dialog Card
    Rectangle {
        id: dialogCard
        anchors.centerIn: parent
        width: Math.min(460, Math.max(340, root.width - 48))
        height: Math.min(540, Math.max(380, root.height - 48))
        radius: Math.round(28 * Appearance.rounding.scale)
        color: FileManagerStyle.colSurfaceHigh
        clip: true

        opacity: root._entered ? 1.0 : 0.0
        scale: root._entered ? 1.0 : 0.94
        transformOrigin: Item.Center

        Behavior on opacity {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: !FileManagerStyle.reducedMotion
            NumberAnimation {
                duration: 280
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
        }

        // Absorb clicks, hover, and wheel inside the card so nothing bleeds to background
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.AllButtons
            onClicked: mouse => mouse.accepted = true
            onWheel: wheel => wheel.accepted = true
        }

        WheelHandler {
            acceptedDevices: PointerDevice.AllDevices
            onWheel: event => event.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 14

            // ── 1. Header ───────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignVCenter
                    shape: MaterialShape.Shape.Cookie7Sided
                    text: "apps"
                    iconSize: 22
                    padding: 10
                    color: FileManagerStyle.colPrimaryContainer
                    colSymbol: FileManagerStyle.colOnPrimaryContainer
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Open with")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 19
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: FileManagerStyle.colOnSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.mimeDesc.length > 0
                            ? `${root.fileName} · ${root.mimeDesc}`
                            : root.fileName
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                        elide: Text.ElideMiddle
                    }
                }

                RippleButton {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    padding: 0
                    horizontalPadding: 0
                    verticalPadding: 0
                    buttonRadius: 18
                    colBackground: FileManagerStyle.colSurfaceHighest
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    colRipple: FileManagerStyle.colLayer2Active
                    onClicked: root.closeDialog()

                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "close"
                            iconSize: 18
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }
            }

            // ── 2. Search & Scope Filter Row ────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    Layout.alignment: Qt.AlignVCenter
                    radius: 20
                    color: FileManagerStyle.colSurface

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 8

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "search"
                            iconSize: 18
                            color: FileManagerStyle.colOnSurfaceVariant
                        }

                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            text: root.searchQuery
                            onTextChanged: root.searchQuery = text
                            color: FileManagerStyle.colOnSurface
                            selectionColor: FileManagerStyle.colPrimaryContainer
                            selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                            font.family: FileManagerStyle.fontMain
                            font.pixelSize: 13
                            clip: true

                            HoverHandler {
                                cursorShape: Qt.IBeamCursor
                            }

                            Keys.onEscapePressed: root.closeDialog()
                            Keys.onReturnPressed: root.launchSelected()
                            Keys.onEnterPressed: root.launchSelected()
                            Keys.onDownPressed: root.moveSelection(1)
                            Keys.onUpPressed: root.moveSelection(-1)

                            StyledText {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: searchInput.text.length === 0
                                text: Translation.tr("Filter applications…")
                                font.pixelSize: 13
                                color: FileManagerStyle.colSubtext
                            }
                        }

                        RippleButton {
                            visible: root.searchQuery.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            padding: 0
                            horizontalPadding: 0
                            verticalPadding: 0
                            buttonRadius: 13
                            colBackground: "transparent"
                            colBackgroundHover: FileManagerStyle.colLayer2Hover
                            onClicked: {
                                root.searchQuery = "";
                                searchInput.forceActiveFocus();
                            }

                            contentItem: Item {
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 15
                                    color: FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }
                    }
                }

                M3EChip {
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 40
                    symbol: root.showAllApps ? "apps" : "auto_awesome"
                    label: root.showAllApps ? Translation.tr("All apps") : Translation.tr("Recommended")
                    selected: root.showAllApps
                    onClicked: root.showAllApps = !root.showAllApps
                }
            }

            // ── 3. Scrollable Fixed-Viewport App List ───────────────────
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Loading state
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: root.loading
                    spacing: 10

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: "progress_activity"
                        iconSize: 28
                        color: FileManagerStyle.colPrimary
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Translation.tr("Finding compatible applications…")
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Empty state
                ColumnLayout {
                    anchors.centerIn: parent
                    visible: !root.loading && root.displayedApps.length === 0
                    spacing: 8

                    MaterialShapeWrappedMaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        shape: MaterialShape.Shape.Circle
                        text: "search_off"
                        iconSize: 24
                        padding: 12
                        color: FileManagerStyle.colSurfaceHighest
                        colSymbol: FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.searchQuery.length > 0
                            ? Translation.tr("No matching applications")
                            : Translation.tr("No compatible applications found")
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        color: FileManagerStyle.colOnSurface
                    }

                    RippleButtonWithIcon {
                        visible: !root.showAllApps && root.otherApps.length > 0
                        Layout.alignment: Qt.AlignHCenter
                        implicitHeight: 36
                        buttonRadius: 18
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        colText: FileManagerStyle.colOnSecondaryContainer
                        materialIcon: "apps"
                        mainText: Translation.tr("Show all applications")
                        textPixelSize: 12
                        iconPixelSize: 16
                        onClicked: root.showAllApps = true
                    }
                }

                // Virtualized scrollable ListView
                ListView {
                    id: appListView
                    anchors.fill: parent
                    visible: !root.loading && root.displayedApps.length > 0
                    clip: true
                    spacing: 3
                    cacheBuffer: 240
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.displayedApps

                    TouchpadScrollHandler {
                        flickable: appListView
                        forceEnabled: root.store ? root.store.smoothScroll : true
                        bounce: true
                    }

                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: Rectangle {
                        id: appRow
                        required property var modelData
                        required property int index

                        readonly property string appId: String(modelData?.id ?? "")
                        readonly property bool isSel: appId.length > 0 && appId === root.selectedAppId
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === (appListView.count - 1)
                        readonly property string iconSrc: root.resolveIconSource(String(modelData?.icon ?? ""))
                        readonly property real outerR: Math.round(20 * Appearance.rounding.scale)
                        readonly property real innerR: Math.round(6 * Appearance.rounding.scale)

                        width: appListView.width - (appListView.contentHeight > appListView.height ? 10 : 0)
                        height: 58
                        topLeftRadius: (isSel || isFirst) ? outerR : innerR
                        topRightRadius: (isSel || isFirst) ? outerR : innerR
                        bottomLeftRadius: (isSel || isLast) ? outerR : innerR
                        bottomRightRadius: (isSel || isLast) ? outerR : innerR
                        color: isSel
                            ? FileManagerStyle.colSecondaryContainer
                            : (rowHover.hovered ? FileManagerStyle.colSurfaceHighest : FileManagerStyle.colSurface)

                        Behavior on color {
                            enabled: !FileManagerStyle.reducedMotion
                            ColorAnimation { duration: 120 }
                        }

                        HoverHandler { id: rowHover }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.selectedAppId = appRow.appId
                            onDoubleClicked: {
                                root.selectedAppId = appRow.appId;
                                root.launchSelected();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 14
                            spacing: 12

                            // App icon
                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 38
                                radius: Math.round(12 * Appearance.rounding.scale)
                                color: appRow.isSel
                                    ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.10)
                                    : FileManagerStyle.colSurfaceHigh

                                Image {
                                    id: appIconImg
                                    anchors.centerIn: parent
                                    width: 26
                                    height: 26
                                    visible: appRow.iconSrc.length > 0 && status === Image.Ready
                                    source: appRow.iconSrc
                                    sourceSize: Qt.size(48, 48)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: !Appearance.kdePlatformTheme || !source.toString().startsWith("image://")
                                    smooth: true
                                }

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: !appIconImg.visible
                                    text: "apps"
                                    iconSize: 20
                                    fill: 1
                                    color: appRow.isSel
                                        ? FileManagerStyle.colOnSecondaryContainer
                                        : FileManagerStyle.colOnSurfaceVariant
                                }
                            }

                            // App name & description
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(appRow.modelData?.name ?? "")
                                    font.pixelSize: 14
                                    font.weight: appRow.isSel ? Font.Bold : Font.DemiBold
                                    color: appRow.isSel
                                        ? FileManagerStyle.colOnSecondaryContainer
                                        : FileManagerStyle.colOnSurface
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    visible: String(appRow.modelData?.description ?? "").length > 0
                                    Layout.fillWidth: true
                                    text: String(appRow.modelData?.description ?? "")
                                    font.pixelSize: 11
                                    color: appRow.isSel
                                        ? Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.78)
                                        : FileManagerStyle.colSubtext
                                    elide: Text.ElideRight
                                }
                            }

                            // Default pill badge
                            Rectangle {
                                visible: !!appRow.modelData?.isDefault
                                Layout.alignment: Qt.AlignVCenter
                                implicitHeight: 22
                                implicitWidth: defLbl.implicitWidth + 14
                                radius: 11
                                color: FileManagerStyle.colTertiaryContainer

                                StyledText {
                                    id: defLbl
                                    anchors.centerIn: parent
                                    text: Translation.tr("Default")
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesCondensed
                                    color: FileManagerStyle.colOnTertiaryContainer
                                }
                            }

                            // Selection checkmark
                            MaterialSymbol {
                                visible: appRow.isSel
                                Layout.alignment: Qt.AlignVCenter
                                text: "check_circle"
                                iconSize: 20
                                fill: 1
                                color: FileManagerStyle.colPrimary
                            }
                        }
                    }
                }
            }

            // ── 4. Footer: Set as default + Perfectly Aligned Actions ───
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    visible: root.mime.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    radius: Math.round(16 * Appearance.rounding.scale)
                    color: FileManagerStyle.colSurface

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 10

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: "star"
                            iconSize: 18
                            fill: root.setAsDefault ? 1 : 0
                            color: root.setAsDefault ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Translation.tr("Always use for %1").arg(root.mimeDesc || root.mime)
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: FileManagerStyle.colOnSurface
                            elide: Text.ElideRight
                        }

                        StyledSwitch {
                            Layout.alignment: Qt.AlignVCenter
                            checked: root.setAsDefault
                            onClicked: root.setAsDefault = checked
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Item { Layout.fillWidth: true }

                    RippleButton {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredHeight: 40
                        Layout.preferredWidth: Math.max(96, cancelLbl.implicitWidth + 36)
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: 20
                        colBackground: FileManagerStyle.colSurfaceHighest
                        colBackgroundHover: FileManagerStyle.colLayer2Hover
                        colRipple: FileManagerStyle.colLayer2Active
                        onClicked: root.closeDialog()

                        contentItem: Item {
                            StyledText {
                                id: cancelLbl
                                anchors.centerIn: parent
                                text: Translation.tr("Cancel")
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnSurface
                            }
                        }
                    }

                    RippleButton {
                        readonly property bool canOpen: !root.loading && !root.launching && root.selectedAppId.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredHeight: 40
                        Layout.preferredWidth: Math.max(118, openBtnRow.implicitWidth + 36)
                        padding: 0
                        horizontalPadding: 0
                        verticalPadding: 0
                        buttonRadius: 20
                        enabled: canOpen
                        opacity: canOpen ? 1.0 : 0.45
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        colRipple: FileManagerStyle.colPrimaryActive
                        onClicked: root.launchSelected()

                        contentItem: Item {
                            Row {
                                id: openBtnRow
                                anchors.centerIn: parent
                                spacing: 6

                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "open_in_new"
                                    iconSize: 17
                                    color: FileManagerStyle.colOnPrimary
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Open")
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnPrimary
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
