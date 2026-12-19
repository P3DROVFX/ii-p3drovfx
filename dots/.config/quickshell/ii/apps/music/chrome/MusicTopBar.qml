import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property string subtitle: ""
    property bool showRailToggle: true
    property bool railCollapsed: false
    // Cabeçalho B (§8.3): logo shape, no back/forward, fixed-width search on the right.
    property bool dockHeader: false
    signal toggleRail()
    signal closeRequested()
    signal searchSubmitted(string query)
    property var suggestions: null
    readonly property Item searchField: searchInput
    readonly property Item searchFrame: searchBox

    implicitHeight: MusicStyle.topBarHeight

    function focusSearch(): void {
        searchInput.forceActiveFocus();
        searchInput.selectAll();
    }

    RowLayout {
        anchors.fill: parent
        spacing: MusicStyle.gapSmall

        // Now playing open: its collapse button takes this slot (§9.18).
        MusicIconButton {
            visible: MusicStore.nowPlayingOpen
            symbol: "expand_more"
            label: Translation.tr("Collapse (Esc)")
            kind: "tonal"
            size: root.dockHeader ? MusicStyle.dockLogo : MusicStyle.iconButton
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.nowPlayingOpen = false
        }

        MusicShapeIcon {
            visible: root.dockHeader && !MusicStore.nowPlayingOpen
            size: MusicStyle.dockLogo
            shape: "Circle"

            CustomIcon {
                anchors.centerIn: parent
                width: MusicStyle.iconMedium
                height: width
                readonly property string iconName: Config.options.appIcons?.music ?? ""
                readonly property string overrideUrl: iconName ? Quickshell.iconPath(iconName, true) : ""
                iconFolder: ""
                source: overrideUrl || Qt.resolvedUrl("../../assets/icons/ii-music-symbolic.svg")
                colorize: !overrideUrl
                color: MusicStyle.colOnPrimaryContainer
            }
        }

        MusicIconButton {
            visible: root.showRailToggle && !root.dockHeader && !MusicStore.nowPlayingOpen
            symbol: root.railCollapsed ? "menu" : "menu_open"
            label: root.railCollapsed
                ? Translation.tr("Expand sidebar")
                : Translation.tr("Collapse sidebar")
            kind: "text-surface"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconNormal
            onClicked: root.toggleRail()
        }

        Column {
            Layout.preferredWidth: MusicStyle.topBarTitleWidth
            Layout.leftMargin: MusicStyle.gapTiny
            Layout.alignment: Qt.AlignVCenter

            MusicText {
                width: parent.width
                text: Translation.tr("Music")
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textAppTitleSize
                font.weight: MusicStyle.textAppTitleWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textAppTitleLineHeight
                color: MusicStyle.colOnSurface
                elide: Text.ElideRight
            }

            MusicText {
                width: parent.width
                text: root.subtitle
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textBodySize
                font.weight: MusicStyle.textBodyWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textSmallLineHeight
                color: MusicStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        // The space between the side groups. Classic header: the search sits centred on
        // the window (clamped to this slot); B header: fixed width at the slot's right end.
        Item {
            id: searchSlot
            Layout.fillWidth: true
            Layout.fillHeight: true

            Rectangle {
                id: searchBox
                readonly property real w: Math.min(root.dockHeader ? MusicStyle.dockSearchWidth : MusicStyle.searchMaxWidth,
                                                   searchSlot.width - MusicStyle.gapSmall * 2)
                width: Math.max(0, w)
                x: root.dockHeader ? searchSlot.width - width
                    : Math.max(MusicStyle.gapSmall, Math.min(searchSlot.width - width - MusicStyle.gapSmall, (root.width - width) / 2 - searchSlot.x))
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: MusicStyle.searchHeight
                height: implicitHeight
                radius: MusicStyle.pill(MusicStyle.searchHeight)
                color: (searchInput.activeFocus || searchInput.text.length > 0)
                    ? MusicStyle.colSurfaceHigh
                    : MusicStyle.colLayer1

                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.searchPadLeft
                    anchors.rightMargin: MusicStyle.searchPadRight
                    spacing: MusicStyle.searchGap

                    MusicIcon {
                        symbol: "search"
                        size: MusicStyle.iconNormal
                        color: MusicStyle.colSubtext
                    }

                    TextInput {
                        id: searchInput
                        objectName: "musicSearchInput"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        color: MusicStyle.colOnSurface
                        selectionColor: MusicStyle.colPrimaryContainer
                        selectedTextColor: MusicStyle.colOnPrimaryContainer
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
                        // First Esc closes the suggestions, the second clears the field.
                        Keys.onEscapePressed: {
                            if (root.suggestions?.key("escape")) return;
                            if (text.length > 0) text = "";
                            else focus = false;
                        }

                        MusicText {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: searchInput.text.length === 0
                            text: Translation.tr("Search songs, albums, artists, podcasts")
                            font: searchInput.font
                            color: MusicStyle.colSubtext
                            elide: Text.ElideRight
                        }
                    }

                    MusicKeycap {
                        visible: searchInput.text.length === 0
                        text: "Ctrl F"
                        variant: "search"
                    }

                    MusicIconButton {
                        visible: searchInput.text.length > 0
                        symbol: "close"
                        label: Translation.tr("Clear search")
                        kind: "text-neutral"
                        size: MusicStyle.iconButtonSmall
                        iconPx: MusicStyle.iconSmall
                        onClicked: {
                            searchInput.text = "";
                            searchInput.forceActiveFocus();
                        }
                    }
                }

                MusicFocusRing {
                    target: searchBox
                    radiusValue: searchBox.radius
                    active: searchInput.activeFocus && MusicStore.keyboardNav
                }
            }
        }

        MusicIconButton {
            visible: MusicStore.signedIn
            symbol: "person"
            label: Translation.tr("Account")
            kind: "tertiary-container"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconMedium
            fillIcon: true
            onClicked: MusicNav.go("account")
            // Signed in: the account photo covers the button once it has loaded.
            MusicCover {
                id: accountPhoto
                anchors.fill: parent
                size: parent.width
                radius: width / 2
                url: MusicStore.signedIn ? MusicStore.profile?.accountPhotoUrl ?? "" : ""
                visible: hasImage
                opacity: parent.hovered ? MusicStyle.photoHoverOpacity : 1
            }
        }

        MusicButton {
            visible: !MusicStore.signedIn
            label: Translation.tr("Sign in")
            kind: "filled"
            size: MusicStyle.buttonHeight
            onClicked: MusicNav.go("signin")
        }

        MusicIconButton {
            symbol: "close"
            label: Translation.tr("Close")
            kind: "tonal"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconNormal
            onClicked: root.closeRequested()
        }
    }
}
