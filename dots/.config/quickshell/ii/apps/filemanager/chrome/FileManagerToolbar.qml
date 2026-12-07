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
 * Material 3 Expressive toolbar matching Expressive File Manager's TopBar.tsx:
 *   NavGroup | Interactive Breadcrumb | Expanding SearchBox | Edit Actions |
 *   Inline-expanding "More" pill | SplitButtons (New, View) | Details toggle
 */
Rectangle {
    id: root

    required property var store
    required property var menuHost
    property bool firstTabActive: true

    signal createFolderRequested()
    signal createFileRequested(string name)
    signal copyRequested(bool cut)
    signal pasteRequested()
    signal renameRequested()
    signal trashRequested()
    signal selectAllRequested()
    signal invertSelectionRequested()
    signal compressRequested()
    signal shareRequested()

    readonly property var pane: root.store?.activePane ?? null
    readonly property string loc: root.store?.currentLocation ?? "home"
    readonly property bool isVirtual: root.store ? root.store.isVirtual(loc) : true
    readonly property bool isFolder: !isVirtual && loc.length > 0
    readonly property var sel: pane?.sel ?? []
    readonly property bool hasSelection: sel.length > 0
    readonly property bool hasClip: !!(root.store?.clip && root.store.clip.paths && root.store.clip.paths.length > 0)
    readonly property bool detailsVisible: root.store?.detailsVisible ?? false
    readonly property bool searchInputActiveFocus: searchInput.activeFocus

    property bool moreExpanded: false
    property bool searchOpen: false
    property bool breadcrumbEditing: false
    property bool newMenuOpen: false
    property bool viewMenuOpen: false

    function focusSearch(): void {
        root.searchOpen = true;
        searchInput.forceActiveFocus();
        searchInput.selectAll();
    }

    function focusSearchWithText(ch: string): void {
        const next = String(root.pane?.query ?? "") + String(ch ?? "");
        root.searchOpen = true;
        root.store.setPane({ query: next });
        searchInput.text = next;
        searchInput.forceActiveFocus();
        searchInput.cursorPosition = searchInput.text.length;
    }

    function focusBreadcrumbEdit(): void {
        breadcrumbInput.text = root.displayFullPath();
        root.breadcrumbEditing = true;
        breadcrumbInput.forceActiveFocus();
        breadcrumbInput.selectAll();
    }

    function matchedRoot(): var {
        if (root.isVirtual)
            return null;
        const roots = FileManagerService.roots ?? [];
        let best = null;
        for (let i = 0; i < roots.length; i++) {
            const r = roots[i];
            const m = String(r.mount ?? "");
            if (!m)
                continue;
            const match = (m === "/") || (root.loc === m) || root.loc.startsWith(m + "/");
            if (match && (!best || m.length > String(best.mount ?? "").length))
                best = r;
        }
        return best;
    }

    function displayFullPath(): string {
        if (root.isVirtual)
            return "fm://" + root.loc;
        return root.loc;
    }

    function breadcrumbSegments(): var {
        if (root.isVirtual)
            return [];
        const mr = root.matchedRoot();
        const mount = mr ? String(mr.mount ?? "/") : "/";
        const rootLabel = mr ? String(mr.label ?? "System") : "System";
        const rootIcon = mr ? String(mr.icon ?? "hard_drive_2") : "hard_drive_2";
        const out = [{ path: mount, name: rootLabel, icon: rootIcon, isRoot: true }];
        let rel = mount === "/" ? root.loc.replace(/^\/+/, "") : root.loc.slice(mount.length).replace(/^\/+/, "");
        if (rel.length === 0)
            return out;
        const parts = rel.split("/");
        let cur = mount === "/" ? "" : mount;
        for (let i = 0; i < parts.length; i++) {
            if (!parts[i])
                continue;
            cur = cur + "/" + parts[i];
            out.push({ path: cur, name: parts[i], icon: "folder", isRoot: false });
        }
        return out;
    }

    implicitHeight: 64
    color: FileManagerStyle.colSurfaceLow
    topLeftRadius: root.firstTabActive ? 0 : FileManagerStyle.radiusToolbar
    topRightRadius: FileManagerStyle.radiusToolbar
    bottomLeftRadius: FileManagerStyle.radiusToolbar
    bottomRightRadius: FileManagerStyle.radiusToolbar

    Behavior on topLeftRadius {
        enabled: !FileManagerStyle.reducedMotion
        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        spacing: 8

        // ── 1. Connected NavGroup (Back / Forward / Up) ─────────────────
        Row {
            id: navGroup
            spacing: 3
            property int pressedIdx: -1

            readonly property var navItems: [
                {
                    icon: "arrow_back",
                    tip: Translation.tr("Back (Alt+Left)"),
                    disabled: !root.pane || (root.pane.idx ?? 0) <= 0,
                    run: () => root.store.back()
                },
                {
                    icon: "arrow_forward",
                    tip: Translation.tr("Forward (Alt+Right)"),
                    disabled: !root.pane || (root.pane.idx ?? 0) >= ((root.pane.history?.length ?? 1) - 1),
                    run: () => root.store.forward()
                },
                {
                    icon: "arrow_upward",
                    tip: Translation.tr("Up one folder (Alt+Up)"),
                    disabled: root.loc === "home",
                    run: () => root.store.up()
                }
            ]

            Repeater {
                model: navGroup.navItems

                delegate: RippleButton {
                    id: navBtn
                    required property var modelData
                    required property int index

                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === 2
                    readonly property bool isPressed: navGroup.pressedIdx === index

                    implicitWidth: isPressed ? 58 : 46
                    implicitHeight: 44
                    padding: 0
                    enabled: !modelData.disabled
                    colBackground: FileManagerStyle.colLayer2
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    topLeftRadius: (isFirst || isPressed) ? 22 : 8
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: (isLast || isPressed) ? 22 : 8
                    bottomRightRadius: topRightRadius

                    Behavior on implicitWidth {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                    }
                    Behavior on topLeftRadius {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                    }
                    Behavior on topRightRadius {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                    }

                    onDownChanged: navGroup.pressedIdx = down ? index : (navGroup.pressedIdx === index ? -1 : navGroup.pressedIdx)
                    onClicked: modelData.run()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: navBtn.modelData.icon
                        iconSize: 20
                        color: navBtn.enabled ? FileManagerStyle.colOnSurface : Qt.alpha(FileManagerStyle.colOnSurface, 0.3)
                    }

                    StyledToolTip {
                        text: navBtn.modelData.tip
                    }
                }
            }
        }

        // ── 2. Interactive Breadcrumb / Direct Path Input ───────────────
        Rectangle {
            id: breadcrumbBox
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 44
            radius: 22
            clip: true
            color: FileManagerStyle.colLayer2

            HoverHandler {
                id: crumbHover
            }

            readonly property var allSegs: root.breadcrumbSegments()
            readonly property bool hasOverflow: allSegs.length > 4
            readonly property var shownSegs: hasOverflow
                ? [allSegs[0], { overflow: true }, allSegs[allSegs.length - 2], allSegs[allSegs.length - 1]]
                : allSegs
            readonly property var hiddenSegs: hasOverflow ? allSegs.slice(1, -2) : []
            readonly property var activeRoot: root.matchedRoot()

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4
                anchors.rightMargin: 6
                spacing: 2

                // Direct path editing mode
                MaterialSymbol {
                    visible: root.breadcrumbEditing
                    Layout.leftMargin: 10
                    Layout.rightMargin: 6
                    text: "edit_location_alt"
                    iconSize: 20
                    fill: 1
                    color: FileManagerStyle.colPrimary
                }

                TextInput {
                    id: breadcrumbInput
                    visible: root.breadcrumbEditing
                    Layout.fillWidth: true
                    verticalAlignment: TextInput.AlignVCenter
                    color: FileManagerStyle.colOnSurface
                    selectionColor: FileManagerStyle.colPrimaryContainer
                    selectedTextColor: FileManagerStyle.colOnPrimaryContainer
                    font.family: FileManagerStyle.fontMain
                    font.pixelSize: 14
                    font.variableAxes: FileManagerStyle.axesCondensed
                    clip: true

                    property var suggestions: []
                    property int suggestIdx: 0
                    property int _compToken: 0

                    Timer {
                        id: compDebounce
                        interval: 90
                        repeat: false
                        onTriggered: {
                            const raw = breadcrumbInput.text.trim();
                            if (!root.breadcrumbEditing || !raw || raw.startsWith("fm://")) {
                                breadcrumbInput.suggestions = [];
                                return;
                            }
                            const tok = ++breadcrumbInput._compToken;
                            FileManagerService.completePath(raw, res => {
                                if (tok !== breadcrumbInput._compToken || !root.breadcrumbEditing)
                                    return;
                                breadcrumbInput.suggestions = (res && res.ok && Array.isArray(res.items)) ? res.items : [];
                                breadcrumbInput.suggestIdx = 0;
                            });
                        }
                    }

                    onTextEdited: compDebounce.restart()

                    onAccepted: {
                        const raw = text.trim();
                        breadcrumbInput.suggestions = [];
                        root.breadcrumbEditing = false;
                        if (raw.length === 0)
                            return;
                        if (raw.startsWith("fm://")) {
                            const v = raw.slice(5).trim();
                            if (root.store.isVirtual(v)) {
                                root.store.navigate(v);
                                return;
                            }
                        }
                        root.store.navigate(raw);
                    }
                    onActiveFocusChanged: {
                        if (!activeFocus) {
                            breadcrumbInput.suggestions = [];
                            root.breadcrumbEditing = false;
                        }
                    }
                    Keys.onEscapePressed: {
                        breadcrumbInput.suggestions = [];
                        root.breadcrumbEditing = false;
                    }
                    Keys.onTabPressed: event => {
                        event.accepted = true;
                        const list = breadcrumbInput.suggestions ?? [];
                        if (list.length > 0) {
                            const pick = String(list[Math.max(0, Math.min(breadcrumbInput.suggestIdx, list.length - 1))]);
                            breadcrumbInput.text = pick;
                            breadcrumbInput.cursorPosition = pick.length;
                            compDebounce.restart();
                        } else {
                            compDebounce.triggered();
                        }
                    }
                    Keys.onDownPressed: event => {
                        const list = breadcrumbInput.suggestions ?? [];
                        if (list.length > 0) {
                            breadcrumbInput.suggestIdx = (breadcrumbInput.suggestIdx + 1) % list.length;
                            event.accepted = true;
                        }
                    }
                    Keys.onUpPressed: event => {
                        const list = breadcrumbInput.suggestions ?? [];
                        if (list.length > 0) {
                            breadcrumbInput.suggestIdx = (breadcrumbInput.suggestIdx - 1 + list.length) % list.length;
                            event.accepted = true;
                        }
                    }
                }

                // Floating M3E Path Autocomplete Popup (Phase 15 — 0 RAM when closed)
                Popup {
                    id: compPopup
                    parent: breadcrumbInput
                    x: -10
                    y: breadcrumbInput.height + 10
                    width: Math.max(280, breadcrumbInput.width + 64)
                    padding: 6
                    visible: root.breadcrumbEditing && (breadcrumbInput.suggestions?.length ?? 0) > 0
                    closePolicy: Popup.NoAutoClose
                    background: Rectangle {
                        radius: 18
                        color: FileManagerStyle.colSurfaceHigh
                    }
                    contentItem: Column {
                        spacing: 2
                        Repeater {
                            model: (breadcrumbInput.suggestions ?? []).slice(0, 8)
                            delegate: RippleButton {
                                id: sgBtn
                                required property string modelData
                                required property int index
                                readonly property bool sel: index === breadcrumbInput.suggestIdx
                                width: compPopup.width - 12
                                implicitHeight: 32
                                buttonRadius: 12
                                padding: 0
                                colBackground: sel ? FileManagerStyle.colSecondaryContainer : "transparent"
                                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                                onClicked: {
                                    breadcrumbInput.text = sgBtn.modelData;
                                    breadcrumbInput.cursorPosition = sgBtn.modelData.length;
                                    breadcrumbInput.suggestions = [];
                                    root.breadcrumbEditing = false;
                                    root.store.navigate(sgBtn.modelData);
                                }
                                contentItem: RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8
                                    MaterialSymbol {
                                        text: "folder"
                                        iconSize: 16
                                        color: sgBtn.sel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurfaceVariant
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: sgBtn.modelData
                                        elide: Text.ElideMiddle
                                        font.pixelSize: 12
                                        font.weight: sgBtn.sel ? Font.Bold : Font.Normal
                                        color: sgBtn.sel ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                                    }
                                }
                            }
                        }
                    }
                }

                StyledText {
                    visible: root.breadcrumbEditing
                    Layout.rightMargin: 8
                    text: "Enter ↵"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: FileManagerStyle.colSubtext
                }

                // Virtual location badge (Home / Recent / Starred / Trash / Repositories)
                RowLayout {
                    visible: !root.breadcrumbEditing && root.isVirtual
                    spacing: 8
                    Layout.leftMargin: 2

                    MaterialShapeWrappedMaterialSymbol {
                        shape: MaterialShape.Shape.Cookie12Sided
                        text: root.store.locationIcon(root.loc)
                        iconSize: 18
                        padding: 8
                        color: FileManagerStyle.colPrimaryContainer
                        colSymbol: FileManagerStyle.colOnPrimaryContainer
                    }

                    StyledText {
                        text: Translation.tr(root.store.locationLabel(root.loc))
                        font.pixelSize: 15
                        font.variableAxes: FileManagerStyle.axesRound
                        font.weight: (root.loc === "repos" && root.store.repoSel.length > 0) ? Font.Medium : Font.Bold
                        color: (root.loc === "repos" && root.store.repoSel.length > 0)
                            ? FileManagerStyle.colOnSurfaceVariant
                            : FileManagerStyle.colOnSurface
                    }
                }

                // Real filesystem path segments
                Row {
                    visible: !root.breadcrumbEditing && !root.isVirtual
                    width: Math.min(implicitWidth, Math.max(80, breadcrumbBox.width - 52))
                    Layout.fillWidth: false
                    spacing: 0
                    clip: true

                    Repeater {
                        model: breadcrumbBox.shownSegs

                        delegate: Row {
                            id: segDelegate
                            required property var modelData
                            required property int index
                            readonly property bool isLast: index === (breadcrumbBox.shownSegs.length - 1)
                            spacing: 0

                            MaterialSymbol {
                                visible: segDelegate.index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                iconSize: 16
                                color: FileManagerStyle.colSubtext
                            }

                            RippleButton {
                                visible: !!segDelegate.modelData.overflow
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 30
                                implicitHeight: 34
                                buttonRadius: 17
                                padding: 0
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                onClicked: {
                                    const entries = breadcrumbBox.hiddenSegs.map(h => ({
                                        icon: "folder",
                                        label: h.name,
                                        onClick: () => root.store.navigate(h.path)
                                    }));
                                    root.menuHost.openAtItem(this, [entries], { width: 220 });
                                }
                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "more_horiz"
                                    iconSize: 18
                                    color: FileManagerStyle.colOnSurface
                                }
                            }

                            RippleButton {
                                visible: !segDelegate.modelData.overflow
                                anchors.verticalCenter: parent.verticalCenter
                                implicitHeight: 36
                                implicitWidth: Math.min(180, segRow.implicitWidth + (segDelegate.modelData.isRoot ? 12 : 16))
                                buttonRadius: 18
                                padding: 0
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                onClicked: root.store.navigate(segDelegate.modelData.path)

                                contentItem: Item {
                                    anchors.fill: parent

                                    Row {
                                        id: segRow
                                        anchors.centerIn: parent
                                        spacing: 6

                                        MaterialShapeWrappedMaterialSymbol {
                                            visible: !!segDelegate.modelData.isRoot
                                            anchors.verticalCenter: parent.verticalCenter
                                            shape: MaterialShape.Shape.Cookie9Sided
                                            text: String(segDelegate.modelData.icon ?? "hard_drive_2")
                                            iconSize: 16
                                            padding: 8
                                            color: FileManagerStyle.colPrimaryContainer
                                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                                        }

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.min(implicitWidth, 136)
                                            text: String(segDelegate.modelData.name ?? "")
                                            elide: Text.ElideRight
                                            font.pixelSize: 14
                                            font.variableAxes: segDelegate.isLast ? FileManagerStyle.axesRound : ({})
                                            font.weight: segDelegate.isLast ? Font.Bold : Font.Medium
                                            color: segDelegate.isLast ? FileManagerStyle.colOnSurface : FileManagerStyle.colOnSurfaceVariant
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Clickable empty space -> switch to direct path edit
                MouseArea {
                    visible: !root.breadcrumbEditing
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 16
                    cursorShape: Qt.IBeamCursor
                    onClicked: root.focusBreadcrumbEdit()
                }

                // Hover Copy Path button (solid background, no transparency)
                RippleButton {
                    visible: !root.breadcrumbEditing
                    opacity: crumbHover.hovered ? 1.0 : 0.0
                    enabled: crumbHover.hovered
                    implicitWidth: 34
                    implicitHeight: 34
                    buttonRadius: 17
                    colBackground: FileManagerStyle.colLayer3
                    colBackgroundHover: FileManagerStyle.colLayer3Hover
                    onClicked: {
                        const p = root.displayFullPath();
                        Quickshell.execDetached(["wl-copy", p]);
                        root.store.showToast(Translation.tr("Path copied · %1").arg(p), "link", "", null);
                    }

                    Behavior on opacity {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                    }

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "content_copy"
                        iconSize: 17
                        color: FileManagerStyle.colOnSurface
                    }

                    StyledToolTip {
                        text: Translation.tr("Copy path")
                    }
                }
            }
        }

        // ── 3. Expanding SearchBox (Ctrl+F) ─────────────────────────────
        Rectangle {
            id: searchBox
            readonly property bool expanded: root.searchOpen || String(root.pane?.query ?? "").length > 0
            implicitWidth: expanded ? 230 : 44
            implicitHeight: 44
            radius: expanded ? 16 : 22
            clip: true
            color: expanded ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colLayer2

            Behavior on implicitWidth {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
            }
            Behavior on radius {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
            }
            Behavior on color {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionFast.colorAnimation.createObject(this)
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                RippleButton {
                    implicitWidth: 44
                    implicitHeight: 44
                    buttonRadius: 22
                    colBackground: "transparent"
                    colBackgroundHover: searchBox.expanded ? "transparent" : FileManagerStyle.colLayer2Hover
                    onClicked: root.focusSearch()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "search"
                        iconSize: 21
                        color: searchBox.expanded
                            ? FileManagerStyle.colOnSecondaryContainer
                            : FileManagerStyle.colOnSurface
                    }

                    StyledToolTip {
                        text: Translation.tr("Search (Ctrl+F)")
                        extraVisibleCondition: !searchBox.expanded
                    }
                }

                TextInput {
                    id: searchInput
                    visible: searchBox.expanded
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    verticalAlignment: TextInput.AlignVCenter
                    text: String(root.pane?.query ?? "")
                    color: FileManagerStyle.colOnSecondaryContainer
                    selectionColor: FileManagerStyle.colPrimary
                    selectedTextColor: FileManagerStyle.colOnPrimary
                    font.family: FileManagerStyle.fontMain
                    font.pixelSize: 14
                    font.weight: Font.Medium
                    clip: true

                    HoverHandler {
                        enabled: searchBox.expanded
                        cursorShape: Qt.IBeamCursor
                    }

                    onTextEdited: root.store.setPane({ query: text })
                    onActiveFocusChanged: {
                        if (!activeFocus && text.length === 0)
                            root.searchOpen = false;
                    }
                    Keys.onEscapePressed: {
                        root.store.setPane({ query: "" });
                        root.searchOpen = false;
                        searchInput.focus = false;
                    }

                    StyledText {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: searchInput.text.length === 0
                        text: Translation.tr("Search here…")
                        font.pixelSize: 14
                        color: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.6)
                    }
                }

                RippleButton {
                    visible: String(root.pane?.query ?? "").length > 0
                    Layout.rightMargin: 4
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: 16
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSecondaryContainer, 0.12)
                    onClicked: root.store.setPane({ query: "" })

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: 18
                        color: FileManagerStyle.colOnSecondaryContainer
                    }
                }
            }
        }

        // ── 4. Primary Edit Actions (Cut / Copy / Paste / Rename / Trash) ─
        Row {
            spacing: 0

            Repeater {
                model: [
                    { icon: "content_cut", tip: Translation.tr("Cut (Ctrl+X)"), disabled: !root.hasSelection || !root.isFolder, run: () => root.copyRequested(true) },
                    { icon: "content_copy", tip: Translation.tr("Copy (Ctrl+C)"), disabled: !root.hasSelection, run: () => root.copyRequested(false) },
                    { icon: "content_paste", tip: Translation.tr("Paste (Ctrl+V)"), disabled: !root.hasClip || !root.isFolder, run: () => root.pasteRequested() },
                    { icon: "drive_file_rename_outline", tip: Translation.tr("Rename (F2 / Ctrl+R)"), disabled: root.sel.length !== 1 || !root.isFolder, run: () => root.renameRequested() },
                    { icon: "delete", tip: Translation.tr("Move to trash (Del)"), disabled: !root.hasSelection || root.loc === "trash", run: () => root.trashRequested() }
                ]

                delegate: RippleButton {
                    id: actBtn
                    required property var modelData
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: 20
                    enabled: !modelData.disabled
                    opacity: enabled ? 1.0 : 0.35
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    onClicked: modelData.run()

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: actBtn.modelData.icon
                        iconSize: 20
                        fill: 1
                        color: FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledToolTip {
                        text: actBtn.modelData.tip
                    }
                }
            }
        }

        // ── 5. Inline-Expanding "More" Actions Pill ─────────────────────
        Rectangle {
            id: morePill
            implicitHeight: 44
            implicitWidth: moreInner.implicitWidth + 8
            radius: 22
            color: FileManagerStyle.colLayer2

            RowLayout {
                id: moreInner
                anchors.centerIn: parent
                spacing: 0

                Item {
                    id: extraSlot
                    implicitHeight: 36
                    implicitWidth: root.moreExpanded ? extraRow.implicitWidth : 0
                    opacity: root.moreExpanded ? 1.0 : 0.0
                    clip: true

                    Behavior on implicitWidth {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                    }
                    Behavior on opacity {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                    }

                    Row {
                        id: extraRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Repeater {
                            model: [
                                { icon: "share", tip: Translation.tr("Share"), disabled: !root.hasSelection, selected: false, run: () => root.shareRequested() },
                                { icon: "folder_zip", tip: Translation.tr("Compress"), disabled: !root.hasSelection, selected: false, run: () => root.compressRequested() },
                                { icon: "terminal", tip: Translation.tr("Open in terminal"), disabled: false, selected: false, run: () => FileManagerService.openInTerminal(root.isFolder ? root.loc : root.store.homePath) },
                                { icon: "select_all", tip: Translation.tr("Select all"), disabled: !root.isFolder, selected: false, run: () => root.selectAllRequested() },
                                { icon: "flip", tip: Translation.tr("Invert selection"), disabled: !root.isFolder, selected: false, run: () => root.invertSelectionRequested() },
                                { icon: root.store.showHidden ? "visibility" : "visibility_off", tip: Translation.tr("Hidden files"), disabled: false, selected: root.store.showHidden, run: () => root.store.setShowHidden(!root.store.showHidden) },
                                { icon: "tune", tip: Translation.tr("Properties"), disabled: false, selected: false, run: () => root.store.setDetails("pinned") }
                            ]

                            delegate: RippleButton {
                                id: exBtn
                                required property var modelData
                                implicitWidth: 36
                                implicitHeight: 36
                                buttonRadius: modelData.selected ? 11 : 18
                                enabled: !modelData.disabled
                                opacity: enabled ? 1.0 : 0.35
                                toggled: !!modelData.selected
                                colBackground: "transparent"
                                colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                                colBackgroundToggled: FileManagerStyle.colSecondaryContainer
                                onClicked: modelData.run()

                                contentItem: MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: exBtn.modelData.icon
                                    iconSize: 18
                                    fill: 1
                                    color: exBtn.modelData.selected
                                        ? FileManagerStyle.colOnSecondaryContainer
                                        : FileManagerStyle.colOnSurfaceVariant
                                }

                                StyledToolTip {
                                    text: exBtn.modelData.tip
                                }
                            }
                        }
                    }
                }

                RippleButton {
                    implicitWidth: 36
                    implicitHeight: 36
                    buttonRadius: root.moreExpanded ? 11 : 18
                    toggled: root.moreExpanded
                    colBackground: "transparent"
                    colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
                    colBackgroundToggled: FileManagerStyle.colSecondaryContainer
                    onClicked: root.moreExpanded = !root.moreExpanded

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: root.moreExpanded ? "close" : "more_horiz"
                        iconSize: 19
                        color: root.moreExpanded
                            ? FileManagerStyle.colOnSecondaryContainer
                            : FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledToolTip {
                        text: root.moreExpanded ? Translation.tr("Fewer actions") : Translation.tr("More actions")
                    }
                }
            }
        }

        // ── 6. SplitButton: New (Primary) ───────────────────────────────
        Row {
            id: newSplit
            spacing: 3
            opacity: root.isFolder ? 1.0 : 0.4
            enabled: root.isFolder

            RippleButton {
                implicitHeight: 44
                implicitWidth: newMainRow.implicitWidth + 30
                padding: 0
                topLeftRadius: 22
                bottomLeftRadius: 22
                topRightRadius: 6
                bottomRightRadius: 6
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                onClicked: root.createFolderRequested()

                contentItem: Item {
                    anchors.fill: parent

                    Row {
                        id: newMainRow
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "add"
                            iconSize: 20
                            color: FileManagerStyle.colOnPrimary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("New")
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnPrimary
                        }
                    }
                }
            }

            RippleButton {
                id: newChevBtn
                implicitHeight: 44
                implicitWidth: root.newMenuOpen ? 44 : 36
                padding: 0
                topLeftRadius: root.newMenuOpen ? 22 : 6
                bottomLeftRadius: topLeftRadius
                topRightRadius: 22
                bottomRightRadius: 22
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover

                Behavior on implicitWidth {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                }
                Behavior on topLeftRadius {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                }

                onClicked: {
                    root.newMenuOpen = true;
                    root.menuHost.openAtItem(newChevBtn, [
                        [
                            { icon: "create_new_folder", label: Translation.tr("Folder"), shortcut: "Ctrl+Shift+N", onClick: () => root.createFolderRequested() },
                            { icon: "note_add", label: Translation.tr("Text document"), onClick: () => root.createFileRequested("New document.txt") }
                        ],
                        [
                            { icon: "description", label: Translation.tr("Document (.docx)"), onClick: () => root.createFileRequested("Untitled document.docx") },
                            { icon: "table_chart", label: Translation.tr("Spreadsheet (.xlsx)"), onClick: () => root.createFileRequested("Untitled spreadsheet.xlsx") },
                            { icon: "slideshow", label: Translation.tr("Presentation (.pptx)"), onClick: () => root.createFileRequested("Untitled presentation.pptx") }
                        ]
                    ], { align: "right", width: 250, onClose: () => { root.newMenuOpen = false; } });
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "keyboard_arrow_down"
                    iconSize: 20
                    rotation: root.newMenuOpen ? 180 : 0
                    color: FileManagerStyle.colOnPrimary
                    Behavior on rotation {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                    }
                }

                StyledToolTip {
                    text: Translation.tr("More creation options")
                }
            }
        }

        // ── 7. SplitButton: View & Sort (Tonal) ─────────────────────────
        Row {
            id: viewSplit
            spacing: 3
            readonly property string curView: root.pane?.view ?? "grid"
            readonly property string curSort: root.pane?.sort ?? "name"
            readonly property int curDir: root.pane?.dir ?? 1

            RippleButton {
                implicitHeight: 44
                implicitWidth: 44
                padding: 0
                topLeftRadius: 22
                bottomLeftRadius: 22
                topRightRadius: 6
                bottomRightRadius: 6
                colBackground: FileManagerStyle.colLayer2
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.store.setPane({ view: viewSplit.curView === "grid" ? "list" : "grid" })

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: viewSplit.curView === "grid" ? "grid_view" : "view_list"
                    iconSize: 20
                    color: FileManagerStyle.colOnSurface
                }

                StyledToolTip {
                    text: viewSplit.curView === "grid" ? Translation.tr("Switch to list view") : Translation.tr("Switch to grid view")
                }
            }

            RippleButton {
                id: viewChevBtn
                implicitHeight: 44
                implicitWidth: root.viewMenuOpen ? 44 : 36
                padding: 0
                topLeftRadius: root.viewMenuOpen ? 22 : 6
                bottomLeftRadius: topLeftRadius
                topRightRadius: 22
                bottomRightRadius: 22
                colBackground: root.viewMenuOpen ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colLayer2
                colBackgroundHover: root.viewMenuOpen ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colLayer2Hover

                Behavior on implicitWidth {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                }
                Behavior on topLeftRadius {
                    enabled: !FileManagerStyle.reducedMotion
                    animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
                }

                onClicked: {
                    root.viewMenuOpen = true;
                    root.menuHost.openAtItem(viewChevBtn, [
                        [
                            { icon: "grid_view", label: Translation.tr("Grid"), checked: viewSplit.curView === "grid", onClick: () => root.store.setPane({ view: "grid" }) },
                            { icon: "view_list", label: Translation.tr("List"), checked: viewSplit.curView === "list", onClick: () => root.store.setPane({ view: "list" }) }
                        ],
                        [
                            { icon: "sort_by_alpha", label: Translation.tr("Sort by name"), checked: viewSplit.curSort === "name", onClick: () => root.store.setPane({ sort: "name" }) },
                            { icon: "schedule", label: Translation.tr("Sort by date"), checked: viewSplit.curSort === "date", onClick: () => root.store.setPane({ sort: "date" }) },
                            { icon: "straighten", label: Translation.tr("Sort by size"), checked: viewSplit.curSort === "size", onClick: () => root.store.setPane({ sort: "size" }) },
                            { icon: "category", label: Translation.tr("Sort by type"), checked: viewSplit.curSort === "type", onClick: () => root.store.setPane({ sort: "type" }) },
                            { icon: viewSplit.curDir === 1 ? "arrow_downward" : "arrow_upward", label: viewSplit.curDir === 1 ? Translation.tr("Descending") : Translation.tr("Ascending"), onClick: () => root.store.setPane({ dir: viewSplit.curDir === 1 ? -1 : 1 }) }
                        ],
                        [
                            { icon: "visibility", label: Translation.tr("Show hidden files"), checked: root.store.showHidden, onClick: () => root.store.setShowHidden(!root.store.showHidden) }
                        ]
                    ], { align: "right", width: 250, onClose: () => { root.viewMenuOpen = false; } });
                }

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "keyboard_arrow_down"
                    iconSize: 20
                    rotation: root.viewMenuOpen ? 180 : 0
                    color: root.viewMenuOpen ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface
                    Behavior on rotation {
                        enabled: !FileManagerStyle.reducedMotion
                        animation: FileManagerStyle.motionFast.numberAnimation.createObject(this)
                    }
                }

                StyledToolTip {
                    text: Translation.tr("View & sort options")
                }
            }
        }

        // ── 8. Details Side Sheet Toggle ────────────────────────────────
        RippleButton {
            implicitWidth: 42
            implicitHeight: 42
            buttonRadius: root.detailsVisible ? 13 : 21
            toggled: root.detailsVisible
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.08)
            colBackgroundToggled: FileManagerStyle.colSecondaryContainer
            onClicked: root.store.setDetails(root.detailsVisible ? "off" : "pinned")

            Behavior on buttonRadius {
                enabled: !FileManagerStyle.reducedMotion
                animation: FileManagerStyle.motionSmall.numberAnimation.createObject(this)
            }

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "side_navigation"
                rotation: 180
                iconSize: 20
                fill: 1
                color: root.detailsVisible
                    ? FileManagerStyle.colOnSecondaryContainer
                    : FileManagerStyle.colOnSurfaceVariant
            }

            StyledToolTip {
                text: root.detailsVisible ? Translation.tr("Hide details") : Translation.tr("Show details")
            }
        }
    }
}
