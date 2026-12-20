pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Estilo B (§8.3): mini player on top (pc, 36 36 8 8, no progress bar) and the
// navigation bar below (hst, 8 8 34 34), one pill split in half.
ColumnLayout {
    id: root
    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)
    // The track shown: the player's, or a sample in Preferences previews.
    property var track: MusicPlayer.current
    readonly property bool hasTrack: !!track
    readonly property Item originItem: root

    readonly property bool narrow: width < MusicStyle.dockNarrowWidth
    readonly property var artistLinks: MusicNav.artistsOf(root.track)
    readonly property string sourceText: String(root.track?.source || "").trim()
    readonly property var sourceTarget: {
        const cur = root.track;
        if (!cur) return null;
        const page = String(cur.sourcePage || "").trim();
        const id = String(cur.sourceId || "").trim();
        const label = root.sourceText;
        if (!id || !label) return null;
        if (page !== "album" && page !== "playlist" && page !== "artist") return null;
        return { page: page, id: id, title: label };
    }
    readonly property var navItems: (!MusicSources.online || MusicStore.signedIn) ? [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" },
        { id: "history", label: Translation.tr("History"), symbol: "history" }
    ] : [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "signin", label: Translation.tr("Sign in"), symbol: "login", accent: true }
    ]

    spacing: MusicStyle.dockGap

    Rectangle {
        id: mini
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockMiniHeight
        visible: root.hasTrack
        topLeftRadius: MusicStyle.dockMiniRadius
        topRightRadius: MusicStyle.dockMiniRadius
        bottomLeftRadius: MusicStyle.dockJoinRadius
        bottomRightRadius: MusicStyle.dockJoinRadius
        color: MusicStyle.colFloatingPrimaryContainer

        // Opaque to the page underneath: clicks, hover and wheel stop here.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
            onClicked: mouse => { if (mouse.button === Qt.RightButton) root.contextMenuRequested(mouse.x + mini.x, mouse.y + mini.y); }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.dockMiniPadX
            anchors.rightMargin: MusicStyle.dockMiniPadX
            spacing: MusicStyle.gap

            MusicCover {
                size: MusicStyle.dockCover
                shape: "Cookie12Sided"
                url: root.track?.coverUrl || ""
                fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                fallbackColor: MusicStyle.colOnPrimaryContainer
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expandRequested()
                }
                ColumnLayout {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    spacing: 0
                    MusicText {
                        Layout.fillWidth: true
                        text: root.track?.title || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.colOnPrimaryContainer
                        font.pixelSize: MusicStyle.textTitleRowSize
                        font.weight: MusicStyle.textTitleRowWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textTitleRowLineHeight
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.artistLinks.length > 0 || root.sourceText.length > 0
                        spacing: 0
                        MusicArtistLinks {
                            Layout.fillWidth: !root.sourceTarget
                            Layout.maximumWidth: root.sourceTarget ? parent.width * 0.65 : -1
                            visible: root.artistLinks.length > 0 || (!root.sourceTarget && root.sourceText.length > 0)
                            artists: root.artistLinks
                            suffixText: !root.sourceTarget && root.artistLinks.length > 0 && root.sourceText.length > 0
                                ? " · " + root.sourceText : ""
                            fallbackText: !root.sourceTarget ? root.sourceText : ""
                            color: MusicStyle.colOnPrimaryContainer
                            hoverColor: MusicStyle.colOnPrimaryContainer
                            baseOpacity: 0.8
                            hoverOpacity: 1.0
                            pixelSize: MusicStyle.textSmallSize
                            weight: MusicStyle.textSmallWeight
                        }
                        MusicText {
                            visible: !!root.sourceTarget && root.artistLinks.length > 0
                            text: " · "
                            textFormat: Text.PlainText
                            color: MusicStyle.colOnPrimaryContainer
                            opacity: 0.8
                            font.pixelSize: MusicStyle.textSmallSize
                            font.weight: MusicStyle.textSmallWeight
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textSmallLineHeight
                        }
                        AbstractButton {
                            id: sourceLink
                            visible: !!root.sourceTarget
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.maximumWidth: sourceLinkLabel.implicitWidth
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            activeFocusOnTab: visible
                            implicitWidth: sourceLinkLabel.implicitWidth
                            implicitHeight: sourceLinkLabel.implicitHeight
                            Accessible.role: Accessible.Link
                            Accessible.name: root.sourceTarget?.title || ""
                            onClicked: {
                                if (root.sourceTarget)
                                    MusicNav.openEntity(root.sourceTarget.page, root.sourceTarget.title, root.sourceTarget.id);
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: MusicFocusRing {
                                active: sourceLink.visualFocus
                                radiusValue: MusicStyle.radiusTiny
                            }
                            contentItem: MusicText {
                                id: sourceLinkLabel
                                text: root.sourceTarget?.title || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.colOnPrimaryContainer
                                opacity: sourceLink.hovered || sourceLink.visualFocus ? 1.0 : 0.8
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: MusicStyle.textSmallWeight
                                font.underline: sourceLink.hovered || sourceLink.visualFocus
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textSmallLineHeight
                            }
                        }
                        Item {
                            visible: !!root.sourceTarget
                            Layout.fillWidth: true
                        }
                    }
                }
            }
            MusicIconButton {
                visible: MusicStore.caps.like || (root.hasTrack && !MusicSources.isOnlineTrack(root.track))
                symbol: "favorite"
                label: Translation.tr("Like")
                kind: "onpc-soft"
                fillIcon: MusicStore.likeState(root.track) === "yes"
                size: MusicStyle.iconButton
                iconPx: MusicStyle.iconNormal
                onClicked: MusicStore.toggleLike(root.track)
            }
            MusicIconButton {
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                kind: "onpc"
                fillIcon: true
                busy: MusicPlayer.isLoading
                size: MusicStyle.iconButtonLarge
                iconPx: MusicStyle.iconPlay
                onClicked: MusicPlayer.togglePlay()
            }
            MusicIconButton {
                symbol: "skip_next"
                label: Translation.tr("Next")
                kind: "onpc-soft"
                fillIcon: true
                isEnabled: MusicPlayer.canNext
                size: MusicStyle.iconButton
                iconPx: MusicStyle.iconMedium
                onClicked: MusicPlayer.next()
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: MusicStyle.dockNavHeight
        readonly property real joined: root.hasTrack ? MusicStyle.dockJoinRadius : MusicStyle.dockNavRadius
        topLeftRadius: joined
        topRightRadius: joined
        bottomLeftRadius: MusicStyle.dockNavRadius
        bottomRightRadius: MusicStyle.dockNavRadius
        color: MusicStyle.colFloatingSurface
        // Opaque to the page underneath: clicks, hover and wheel stop here.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: MusicStyle.dockNavPad
            spacing: MusicStyle.dockGap
            Repeater {
                model: root.navItems
                MusicButton {
                    required property var modelData
                    readonly property bool selected: MusicNav.currentPage === modelData.id
                    Layout.fillWidth: true
                    stretch: true
                    size: MusicStyle.dockNavItemHeight
                    iconSize: MusicStyle.iconMedium
                    padX: root.narrow ? MusicStyle.dockItemPadNarrow : MusicStyle.dockItemPad
                    labelWeight: selected ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
                    symbol: modelData.symbol
                    fillIcon: selected
                    label: modelData.label
                    kind: selected ? "filled" : modelData.accent ? "tertiary-container" : "text-surface"
                    onClicked: MusicNav.go(modelData.id)
                }
            }
        }
    }
}
