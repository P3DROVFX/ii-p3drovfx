pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

// Top header for Home C · Immersive (Início C — mídia):
// Left: Cookie9Sided logo + title/subtitle (or Collapse button when Now Playing is open).
// Center: floating 60 px pill nav bar (Home · Explore · Library · Liked),
// smoothly swapping to an inline search pill when Search / Ctrl+F is activated.
// Right: Search, Source, Account (or Preferences when guest), and Close circular buttons.
Item {
    id: root
    property var scheme: null
    property string subtitle: ""
    property bool subtitleClickable: false
    property var suggestions: null
    signal subtitleClicked()
    signal closeRequested()
    signal searchSubmitted(string query)

    property bool searchOpen: false
    readonly property Item searchField: searchInput
    readonly property Item searchFrame: searchBox
    readonly property bool compactNav: root.width < 1120
    // The five buttons on the right come first. What is in the middle moves left to clear them,
    // and the title and then the logo give up their place to it.
    readonly property bool tight: root.width < 500
    readonly property int buttonSize: root.tight ? MusicStyle.iconButtonSmall : MusicStyle.iconButtonMedium
    readonly property int searchMinWidth: 260
    readonly property int titleMinWidth: 140
    readonly property real middleEnd: rightGroup.x - (root.tight ? 0 : MusicStyle.gapSmall)
    readonly property real spare: root.middleEnd - MusicStyle.gapSmall
        - (root.searchOpen ? root.searchMinWidth : MusicStore.nowPlayingOpen ? 0 : navPill.width)

    implicitHeight: MusicStyle.immersiveHeaderHeight

    readonly property var navItems: (!MusicSources.online || MusicStore.signedIn) ? [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" }
    ] : [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" }
    ]

    function focusSearch(): void {
        root.searchOpen = true;
        Qt.callLater(() => {
            searchInput.forceActiveFocus();
            searchInput.selectAll();
        });
    }

    // ── Left: Logo / Collapse + Title & Subtitle ────────────────────────────
    RowLayout {
        id: leftGroup
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: MusicStyle.gapSmall

        MusicIconButton {
            visible: MusicStore.nowPlayingOpen
            symbol: "expand_more"
            label: Translation.tr("Collapse (Esc)")
            kind: "tonal"
            scheme: root.scheme
            size: MusicStyle.iconButtonMedium
            iconPx: MusicStyle.iconMedium
            onClicked: MusicStore.nowPlayingOpen = false
        }

        MusicShapeIcon {
            visible: !MusicStore.nowPlayingOpen && root.spare >= MusicStyle.dockLogo
            size: MusicStyle.dockLogo
            shape: "Cookie9Sided"
            symbol: "music_note"
            iconSize: MusicStyle.iconNormal
            backgroundColor: MusicStyle.sc(root.scheme, "colPrimaryContainer")
            iconColor: MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
            scale: logoHover.hovered ? 1.07 : 1.0
            rotation: logoHover.hovered ? 14 : 0
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
            }
            Behavior on rotation {
                enabled: MusicStyle.animate
                NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
            }
            HoverHandler { id: logoHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: MusicNav.go("home") }
        }

        Column {
            visible: root.spare >= MusicStyle.dockLogo + MusicStyle.gapSmall + 4 + root.titleMinWidth
            Layout.leftMargin: 4
            Layout.preferredWidth: Math.max(root.titleMinWidth, Math.min(240, (root.width - navPill.width) / 2 - 72))
            Layout.maximumWidth: Layout.preferredWidth
            Layout.alignment: Qt.AlignVCenter

            MusicText {
                width: parent.width
                text: Translation.tr("Music")
                font.family: MusicStyle.fontMain
                font.pixelSize: 26
                font.weight: MusicStyle.textAppTitleWeight
                font.letterSpacing: -0.3
                lineHeightMode: Text.FixedHeight
                lineHeight: 30
                color: MusicStyle.sc(root.scheme, "colOnSurface")
                elide: Text.ElideRight
            }

            MusicText {
                width: parent.width
                text: root.subtitle
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.textBodyWeight
                font.underline: root.subtitleClickable && (subtitleHover.hovered || activeFocus)
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textSmallLineHeight
                color: root.subtitleClickable && (subtitleHover.hovered || activeFocus)
                    ? MusicStyle.sc(root.scheme, "colOnSurface")
                    : MusicStyle.sc(root.scheme, "colSubtext")
                elide: Text.ElideRight
                HoverHandler {
                    id: subtitleHover
                    enabled: root.subtitleClickable
                    cursorShape: root.subtitleClickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                }
                TapHandler {
                    enabled: root.subtitleClickable
                    onTapped: root.subtitleClicked()
                }
            }
        }
    }

    // ── Center: Floating Navigation Pill (60 px height, colLayer1) ──────────
    Rectangle {
        id: navPill
        visible: !root.searchOpen && !MusicStore.nowPlayingOpen
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min((root.width - width) / 2, root.middleEnd - width))
        height: MusicStyle.immersiveNavHeight
        width: navRow.implicitWidth + (root.tight ? MusicStyle.gapTiny : 12)
        radius: height / 2
        color: MusicStyle.sc(root.scheme, "colLayer1")

        Row {
            id: navRow
            anchors.centerIn: parent
            spacing: 2

            Repeater {
                model: root.navItems
                Rectangle {
                    id: navTab
                    required property var modelData
                    readonly property bool selected: MusicNav.currentPage === modelData.id
                    height: root.tight ? MusicStyle.iconButtonSmall - MusicStyle.gapTiny : MusicStyle.immersiveNavItemHeight
                    width: root.compactNav ? height : tabContent.implicitWidth + MusicStyle.immersiveNavItemPad * 2
                    radius: height / 2
                    scale: tabTap.pressed ? 0.95 : (tabHover.hovered && !selected ? 1.03 : 1.0)
                    color: selected ? MusicStyle.sc(root.scheme, "colPrimary")
                        : tabHover.hovered ? MusicStyle.sc(root.scheme, "colLayer2Hover")
                        : "transparent"
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionSmall.duration; easing.type: MusicStyle.motionSmall.type; easing.bezierCurve: MusicStyle.motionSmall.bezierCurve }
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.label

                    Row {
                        id: tabContent
                        anchors.centerIn: parent
                        spacing: root.compactNav ? 0 : 8
                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: navTab.modelData.symbol
                            size: MusicStyle.iconNormal
                            color: navTab.selected
                                ? MusicStyle.sc(root.scheme, "colOnPrimary")
                                : MusicStyle.sc(root.scheme, "colOnSurface")
                        }
                        MusicText {
                            visible: !root.compactNav
                            anchors.verticalCenter: parent.verticalCenter
                            text: navTab.modelData.label
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: navTab.selected ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
                            color: navTab.selected
                                ? MusicStyle.sc(root.scheme, "colOnPrimary")
                                : MusicStyle.sc(root.scheme, "colOnSurface")
                        }
                    }

                    HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tabTap; onTapped: MusicNav.go(navTab.modelData.id) }
                }
            }
        }
    }

    // ── Center (when Search active): Expandable Search Pill ─────────────────
    Rectangle {
        id: searchBox
        visible: root.searchOpen
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(0, Math.min((root.width - width) / 2, root.middleEnd - width))
        width: Math.min(root.middleEnd, Math.max(root.searchMinWidth,
            Math.min(MusicStyle.searchMaxWidth, root.width - leftGroup.width - rightGroup.width - 48)))
        height: MusicStyle.searchHeight
        radius: height / 2
        color: MusicStyle.sc(root.scheme, "colSurfaceHigh")

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.searchPadLeft
            anchors.rightMargin: MusicStyle.searchPadRight
            spacing: MusicStyle.searchGap

            MusicIcon {
                symbol: "search"
                size: MusicStyle.iconNormal
                color: MusicStyle.sc(root.scheme, "colSubtext")
            }

            TextInput {
                id: searchInput
                objectName: "musicImmersiveSearchInput"
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                color: MusicStyle.sc(root.scheme, "colOnSurface")
                selectionColor: MusicStyle.sc(root.scheme, "colPrimaryContainer")
                selectedTextColor: MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: Font.Medium
                clip: true
                onAccepted: {
                    if (root.suggestions?.key("enter")) return;
                    const q = text.trim();
                    if (q.length > 0) root.searchSubmitted(q);
                    if (root.suggestions) root.suggestions.dismissed = true;
                }
                Keys.onUpPressed: event => event.accepted = !!root.suggestions?.key("up")
                Keys.onDownPressed: event => event.accepted = !!root.suggestions?.key("down")
                Keys.onEscapePressed: {
                    if (root.suggestions?.key("escape")) return;
                    if (text.length > 0) text = "";
                    else {
                        root.searchOpen = false;
                        focus = false;
                    }
                }
                MusicText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: searchInput.text.length === 0
                    text: MusicSources.online
                        ? Translation.tr("Search songs, albums, artists, podcasts")
                        : MusicSources.local
                            ? Translation.tr("Search in local library")
                            : Translation.tr("Search on %1").arg(MusicSources.name)
                    font: searchInput.font
                    color: MusicStyle.sc(root.scheme, "colSubtext")
                    elide: Text.ElideRight
                }
            }

            MusicIconButton {
                symbol: "close"
                label: Translation.tr("Close")
                kind: "text-neutral"
                scheme: root.scheme
                size: MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconSmall
                onClicked: {
                    searchInput.text = "";
                    root.searchOpen = false;
                }
            }
        }
    }

    // ── Right: Search · Account/Preferences · Close ─────────────────────────
    RowLayout {
        id: rightGroup
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.tight ? MusicStyle.gapTiny : MusicStyle.gapSmall

        MusicIconButton {
            symbol: "search"
            label: Translation.tr("Search") + " (Ctrl+F)"
            kind: root.searchOpen ? "filled" : "tonal"
            scheme: root.scheme
            size: root.buttonSize
            iconPx: MusicStyle.iconMedium
            onClicked: {
                if (root.searchOpen) {
                    root.searchOpen = false;
                } else {
                    root.focusSearch();
                }
            }
        }

        MusicIconButton {
            id: sourceBtn
            objectName: "musicImmersiveSourceButton"
            visible: !MusicStore.nowPlayingOpen
            symbol: MusicSources.online ? "language" : MusicSources.local ? "hard_drive" : (MusicSources.currentOffline ? "cloud_off" : "dns")
            label: Translation.tr("Switch source (%1)").arg(MusicSources.name)
            kind: MusicSources.currentOffline ? "error" : "tonal"
            scheme: root.scheme
            size: root.buttonSize
            iconPx: MusicStyle.iconMedium
            onClicked: MusicSources.openSourceMenu(sourceBtn)
        }

        MusicIconButton {
            symbol: MusicStore.signedIn ? "person" : "settings"
            label: MusicStore.signedIn ? Translation.tr("Account") : Translation.tr("Preferences")
            kind: "tertiary-container"
            scheme: root.scheme
            size: root.buttonSize
            iconPx: MusicStyle.iconMedium
            onClicked: MusicNav.go(MusicStore.signedIn ? "account" : "preferences")
            MusicCover {
                anchors.fill: parent
                size: parent.width
                radius: width / 2
                url: MusicStore.signedIn ? MusicStore.profile?.accountPhotoUrl ?? "" : ""
                visible: hasImage
                opacity: parent.hovered ? MusicStyle.photoHoverOpacity : 1
            }
        }

        MusicIconButton {
            symbol: "minimize"
            label: Translation.tr("Minimize to the tray")
            kind: "tonal"
            scheme: root.scheme
            size: root.buttonSize
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.background = true
        }
        MusicIconButton {
            symbol: "close"
            label: Translation.tr("Close")
            kind: "tonal"
            scheme: root.scheme
            size: root.buttonSize
            iconPx: MusicStyle.iconNormal
            onClicked: root.closeRequested()
        }
    }
}
