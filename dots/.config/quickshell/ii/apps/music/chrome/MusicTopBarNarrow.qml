import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

Item {
    id: root

    property string subtitle: ""
    property bool showRailToggle: true
    property bool railCollapsed: true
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
        spacing: MusicStyle.topBarNarrowGap

        // Now playing open: its collapse button takes this slot (§9.18).
        MusicIconButton {
            visible: MusicStore.nowPlayingOpen
            symbol: "expand_more"
            label: Translation.tr("Collapse (Esc)")
            kind: "tonal"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconNormal
            onClicked: MusicStore.nowPlayingOpen = false
        }

        MusicIconButton {
            visible: root.showRailToggle && !MusicStore.nowPlayingOpen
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
            Layout.leftMargin: MusicStyle.gapTiny / 2
            Layout.rightMargin: MusicStyle.topBarNarrowGap
            Layout.alignment: Qt.AlignVCenter

            MusicText {
                text: Translation.tr("Music")
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.topBarTitleNarrowSize
                font.weight: MusicStyle.textAppTitleWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.topBarTitleNarrowLineHeight
                color: MusicStyle.colOnSurface
            }

            MusicText {
                text: root.subtitle
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.textSmallWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textCaptionLineHeight
                color: MusicStyle.colSubtext
                elide: Text.ElideRight
            }
        }

        Rectangle {
            id: searchBox
            Layout.fillWidth: true
            implicitHeight: MusicStyle.searchHeight
            radius: MusicStyle.pill(MusicStyle.searchHeight)
            color: (searchInput.activeFocus || searchInput.text.length > 0)
                ? MusicStyle.colSurfaceHigh
                : MusicStyle.colLayer1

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
                        text: Translation.tr("Search")
                        font: searchInput.font
                        color: MusicStyle.colSubtext
                        elide: Text.ElideRight
                    }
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

        MusicIconButton {
            symbol: MusicStore.signedIn ? "person" : "login"
            label: MusicStore.signedIn ? Translation.tr("Account") : Translation.tr("Sign in")
            kind: MusicStore.signedIn ? "tertiary-container" : "filled"
            size: MusicStyle.iconButton
            iconPx: MusicStyle.iconMedium
            fillIcon: true
            onClicked: MusicNav.go(MusicStore.signedIn ? "account" : "signin")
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
