pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Estilo B (§8.3): adaptive stacked dock — mini player on top (36 36 8 8) with usable
// flat seek bar, grouped transport (larger filled play/pause), direct queue access, and
// overflow menu; navigation bar below (8 8 34 34). Fallback for narrow dock windows.
ColumnLayout {
    id: root
    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)
    // The track shown: the player's, or a sample in Preferences previews.
    property var track: MusicPlayer.current
    readonly property bool hasTrack: !!track
    readonly property Item originItem: root

    readonly property bool narrow: width < MusicStyle.dockNarrowWidth
    readonly property bool tight: width < 560
    readonly property bool veryTight: width < 460
    readonly property bool showInlineLike: !tight && overflowMenu.canLike
    readonly property bool showInlinePrev: !veryTight
    readonly property bool sourceDiffers: overflowMenu.sourceDiffers
    readonly property string playingSourceLabel: overflowMenu.playingSourceLabel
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
    readonly property string actionSourceLabel: root.sourceDiffers && root.playingSourceLabel.length > 0
        ? root.playingSourceLabel
        : (root.sourceTarget?.title || "")
    readonly property bool hasActionableSource: !root.veryTight && root.actionSourceLabel.length > 0

    readonly property var navItems: (!MusicSources.online || MusicStore.signedIn) ? [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "liked", label: Translation.tr("Liked"), symbol: "favorite" }
    ] : [
        { id: "home", label: Translation.tr("Home"), symbol: "home" },
        { id: "explore", label: Translation.tr("Explore"), symbol: "explore" },
        { id: "library", label: Translation.tr("Library"), symbol: "library_music" },
        { id: "signin", label: Translation.tr("Sign in"), symbol: "login", accent: true }
    ]

    spacing: MusicStyle.dockGap

    MusicPlayerOverflowMenu {
        id: overflowMenu
        track: root.track
        showQueue: false
        showExpand: true
        showPrev: !root.showInlinePrev
        showNext: false
        showLike: !root.showInlineLike
        showModes: true
        showVolume: true
        showStop: true
        onExpandRequested: root.expandRequested()
    }

    Rectangle {
        id: mini
        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(MusicStyle.dockMiniHeight, 76)
        visible: root.hasTrack
        topLeftRadius: MusicStyle.dockMiniRadius
        topRightRadius: MusicStyle.dockMiniRadius
        bottomLeftRadius: MusicStyle.dockJoinRadius
        bottomRightRadius: MusicStyle.dockJoinRadius
        color: MusicStyle.colFloatingPrimaryContainer
        clip: true

        // Opaque to the page underneath: clicks, hover and wheel stop here.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    root.contextMenuRequested(mouse.x + mini.x, mouse.y + mini.y);
            }
        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -3
            anchors.leftMargin: MusicStyle.dockMiniPadX
            anchors.rightMargin: MusicStyle.dockMiniPadX
            spacing: root.tight ? MusicStyle.gapSmall : MusicStyle.gap

            MusicCover {
                size: root.veryTight ? 44 : MusicStyle.dockCover
                shape: "Cookie12Sided"
                url: root.track?.coverUrl || ""
                fallbackBackground: MusicStyle.colOnPrimaryContainerSoft
                fallbackColor: MusicStyle.colOnPrimaryContainer
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expandRequested()
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                implicitHeight: textCol.implicitHeight
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.expandRequested()
                }
                ColumnLayout {
                    id: textCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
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
                        visible: root.artistLinks.length > 0 || root.sourceText.length > 0 || root.hasActionableSource
                        spacing: MusicStyle.gapTiny
                        MusicArtistLinks {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            visible: root.artistLinks.length > 0 || (!root.hasActionableSource && root.sourceText.length > 0)
                            artists: root.artistLinks
                            suffixText: !root.hasActionableSource && root.artistLinks.length > 0 && root.sourceText.length > 0
                                ? " · " + root.sourceText : ""
                            fallbackText: !root.hasActionableSource ? root.sourceText : ""
                            color: MusicStyle.colOnPrimaryContainer
                            hoverColor: MusicStyle.colOnPrimaryContainer
                            baseOpacity: 0.8
                            hoverOpacity: 1.0
                            pixelSize: MusicStyle.textSmallSize
                            weight: MusicStyle.textSmallWeight
                        }
                        AbstractButton {
                            id: sourceLink
                            visible: root.hasActionableSource
                            Layout.alignment: Qt.AlignVCenter
                            Layout.maximumWidth: Math.min(sourceLinkRow.implicitWidth + 10, 140)
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            activeFocusOnTab: visible
                            implicitWidth: Math.min(sourceLinkRow.implicitWidth + 10, 140)
                            implicitHeight: 18
                            Accessible.role: Accessible.Link
                            Accessible.name: root.sourceDiffers && root.playingSourceLabel.length > 0
                                ? Translation.tr("Open in %1").arg(root.playingSourceLabel)
                                : root.actionSourceLabel
                            onClicked: {
                                if (root.sourceDiffers && root.playingSourceLabel.length > 0)
                                    overflowMenu.openSource();
                                else if (root.sourceTarget)
                                    MusicNav.openEntity(root.sourceTarget.page, root.sourceTarget.title, root.sourceTarget.id);
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: height / 2
                                color: root.sourceDiffers
                                    ? MusicStyle.colOnPrimaryContainerSoft
                                    : "transparent"
                                MusicFocusRing {
                                    active: sourceLink.visualFocus
                                    radiusValue: height / 2
                                }
                            }
                            contentItem: Row {
                                id: sourceLinkRow
                                anchors.centerIn: parent
                                spacing: 2
                                MusicIcon {
                                    visible: root.sourceDiffers
                                    anchors.verticalCenter: parent.verticalCenter
                                    symbol: "open_in_new"
                                    size: 10
                                    color: MusicStyle.colOnPrimaryContainer
                                }
                                MusicText {
                                    id: sourceLinkText
                                    readonly property bool linkActive: sourceLink.hovered || sourceLink.visualFocus || sourceLink.down
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, 114)
                                    text: root.actionSourceLabel
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: MusicStyle.colOnPrimaryContainer
                                    opacity: sourceLink.down ? 0.78 : (linkActive ? 1.0 : 0.85)
                                    font.pixelSize: 11
                                    font.weight: root.sourceDiffers ? Font.Medium : MusicStyle.textSmallWeight
                                    lineHeightMode: Text.FixedHeight
                                    lineHeight: MusicStyle.textSmallLineHeight

                                    Behavior on opacity {
                                        enabled: MusicStyle.animate
                                        NumberAnimation {
                                            duration: MusicStyle.motionFast.duration
                                            easing.type: MusicStyle.motionFast.type
                                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                        }
                                    }

                                    MusicLinkUnderline {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        active: !root.sourceDiffers && sourceLinkText.linkActive
                                        color: MusicStyle.colOnPrimaryContainer
                                        activeOpacity: sourceLink.down ? 0.78 : 1.0
                                    }
                                }
                            }
                        }
                    }
                }
            }

            MixPillButton {
                showLabel: false
                btnHeight: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                btnWidth: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                iconSize: 20
            }

            MusicIconButton {
                visible: root.showInlineLike
                symbol: "favorite"
                label: overflowMenu.isLiked ? Translation.tr("Remove like") : Translation.tr("Like")
                kind: "onpc-soft"
                fillIcon: overflowMenu.isLiked
                size: MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconNormal
                onClicked: MusicStore.toggleLike(root.track)
            }

            // Grouped transport with larger filled play/pause surface.
            RowLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.dockGap
                MusicIconButton {
                    visible: root.showInlinePrev
                    symbol: "skip_previous"
                    label: Translation.tr("Previous")
                    kind: "onpc-soft"
                    fillIcon: true
                    isEnabled: MusicPlayer.canPrevious
                    size: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                    iconPx: root.tight ? MusicStyle.iconNormal : MusicStyle.iconMedium
                    onClicked: MusicPlayer.previous()
                }
                MusicIconButton {
                    symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                    label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    kind: "onpc"
                    fillIcon: true
                    busy: MusicPlayer.isLoading
                    size: root.tight ? MusicStyle.iconButtonMedium : MusicStyle.iconButtonLarge
                    iconPx: MusicStyle.iconPlay
                    onClicked: MusicPlayer.togglePlay()
                }
                MusicIconButton {
                    symbol: "skip_next"
                    label: Translation.tr("Next")
                    kind: "onpc-soft"
                    fillIcon: true
                    isEnabled: MusicPlayer.canNext
                    size: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                    iconPx: root.tight ? MusicStyle.iconNormal : MusicStyle.iconMedium
                    onClicked: MusicPlayer.next()
                }
            }

            MusicIconButton {
                symbol: "queue_music"
                label: Translation.tr("Open queue")
                kind: "onpc-soft"
                size: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconNormal
                onClicked: overflowMenu.openQueue()
            }

            MusicIconButton {
                id: dockMoreBtn
                symbol: "more_vert"
                label: Translation.tr("More player actions")
                kind: "onpc-soft"
                size: root.tight ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
                iconPx: MusicStyle.iconNormal
                onClicked: overflowMenu.popupFrom(dockMoreBtn)
            }
        }

        MusicSeekBar {
            id: dockSeek
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.veryTight ? 62 : 70
            anchors.rightMargin: 22
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            flat: true
            positionMs: MusicPlayer.positionMs
            durationMs: MusicPlayer.durationMs
            mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
            mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
            playing: MusicPlayer.isPlaying
            onSeeked: ms => MusicPlayer.seek(ms)
        }

        MixBarOverlay {
            anchors.fill: parent
            z: 5
            curTrack: root.track
            cornerRadius: mini.topLeftRadius
            showTransport: false
            showArtists: false
            showPercent: false
            showExpand: false
            coverSize: root.veryTight ? 44 : MusicStyle.dockCover
            coverRadius: 15
            onExpandRequested: root.expandRequested()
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
        clip: true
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
            spacing: root.tight ? 2 : MusicStyle.dockGap
            Repeater {
                model: root.navItems
                MusicButton {
                    required property var modelData
                    readonly property bool selected: MusicNav.currentPage === modelData.id
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    stretch: true
                    size: MusicStyle.dockNavItemHeight
                    iconSize: MusicStyle.iconMedium
                    padX: root.tight ? 6 : (root.narrow ? MusicStyle.dockItemPadNarrow : MusicStyle.dockItemPad)
                    labelWeight: selected ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
                    symbol: modelData.symbol
                    fillIcon: selected
                    // Tight: only the current tab keeps its label (it gets the room the
                    // icon-only ones leave); the others name themselves in a tooltip.
                    label: !root.tight || selected ? modelData.label : ""
                    tooltip: label.length > 0 ? "" : modelData.label
                    kind: selected ? "filled" : modelData.accent ? "tertiary-container" : "text-surface"
                    onClicked: MusicNav.go(modelData.id)
                }
            }
        }
    }
}
