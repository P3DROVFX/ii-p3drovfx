pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Curtain Now Playing (Tocando agora — cortina): the cover hangs from the top in bars that
// are the seek bar (CurtainBars); the title and the controls sit below. Queue, lyrics and
// related open in a panel at the right and the curtain draws in to make room.
Item {
    id: root
    required property var np               // MusicNowPlaying
    readonly property var cur: np.cur
    readonly property string tab: np.shownTab
    readonly property bool narrow: width < 780         // the panel covers the page
    readonly property real panelSpace: narrow ? 0 : panel.width + 24
    property real reveal: tab !== "" ? 1 : 0           // the panel, 0 closed → 1 open
    Behavior on reveal {
        enabled: MusicStyle.animate
        NumberAnimation { duration: 380; easing.type: Easing.OutQuint }
    }
    // The page settles at its new width at once; only the panel slides.
    readonly property real pageWidth: width - (tab !== "" ? panelSpace : 0)
    readonly property bool tight: pageWidth < 1000     // smaller title, icon tabs when needed
    readonly property bool stacked: pageWidth < 760    // title above the controls
    readonly property int side: stacked ? 16 : 32
    readonly property int controlHeight: height < 640 ? 84 : 104
    readonly property real curtainHeight: Math.max(160, height - (stacked ? controlHeight + 170 : Math.max(200, height * 0.3)))

    readonly property NowPlayingTurn turn: np.turn
    readonly property var clock: np.clock
    NowPlayingSuggestions {
        id: suggested
        active: root.np.open && MusicPlayer.windowVisible
    }
    MusicSpectrum {
        id: spectrum
        active: MusicStyle.animate && MusicPlayer.isPlaying && root.np.open && MusicPlayer.windowVisible
    }
    property real dragRatio: -1
    readonly property real ratio: dragRatio >= 0 ? dragRatio
        : turn.ratio

    component Tool: NowPlayingStageButton {
        bg: root.solid(MusicStyle.colLayer1)
        bgHover: root.solid(MusicStyle.colSurfaceHigh)
        bgActive: root.solid(MusicStyle.colSurfaceHighest)
        ink: MusicStyle.colOnSurface
    }
    component Skip: NowPlayingStageButton {
        implicitWidth: 68
        implicitHeight: root.controlHeight
        corners: 34
        iconPx: 30
        bg: MusicStyle.colSecondaryContainer
        bgHover: MusicStyle.colSecondaryContainerHover
        bgActive: MusicStyle.colSecondaryContainerActive
        ink: MusicStyle.colOnSecondaryContainer
    }
    component Small: NowPlayingStageButton {
        implicitWidth: 60
        implicitHeight: (root.controlHeight - 4) / 2
        iconPx: 24
        bg: root.solid(MusicStyle.colLayer2)
        bgHover: root.solid(MusicStyle.colLayer2Hover)
        bgActive: root.solid(MusicStyle.colLayer2Active)
    }
    function solid(c: color): color { return Qt.rgba(c.r, c.g, c.b, 1); }

    Rectangle {
        anchors.fill: parent
        color: root.solid(MusicStyle.colBackground)
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: 400 }
        }
    }

    CurtainBars {
        id: bars
        width: root.pageWidth
        height: root.curtainHeight
        ratio: root.ratio
        turn: root.turn
        mixStart: root.np.mixStart
        mixEnd: root.np.mixEnd
        timeText: MusicStyle.formatTime(root.dragRatio >= 0 ? root.dragRatio * MusicPlayer.durationMs : clock.ms)
        totalText: MusicStyle.formatTime(MusicPlayer.durationMs)
        bands: spectrum.bands
        listening: spectrum.heard
        enabled: MusicPlayer.durationMs > 0
        onScrubbed: r => root.dragRatio = r
        onReleased: {
            const ms = root.dragRatio * MusicPlayer.durationMs;
            if (root.dragRatio >= 0) MusicPlayer.seek(ms);
            root.dragRatio = -1;
        }
        onCanceled: root.dragRatio = -1
        activeFocusOnTab: true
        Accessible.role: Accessible.Slider
        Accessible.name: Translation.tr("Position in the song")
        Keys.onLeftPressed: MusicPlayer.seek(MusicPlayer.positionMs - 5000)
        Keys.onRightPressed: MusicPlayer.seek(MusicPlayer.positionMs + 5000)
        MusicFocusRing {
            target: bars
            inset: true
            radiusValue: 16
        }
    }

    // ── Head ────────────────────────────────────────────────────────────────
    Tool {
        id: collapse
        x: 20
        y: 20
        symbol: "expand_more"
        iconPx: 24
        label: Translation.tr("Close")
        onClicked: MusicStore.nowPlayingOpen = false
    }
    Rectangle {
        anchors.left: collapse.right
        anchors.leftMargin: 8
        y: 20
        height: 48
        readonly property real room: tabs.x - x - 8
        width: Math.min(room, from.implicitWidth + origin.implicitWidth + 46)
        visible: room > 120
        radius: 24
        color: originMouse.containsMouse ? root.solid(MusicStyle.colSurfaceHigh) : root.solid(MusicStyle.colLayer1)
        MusicText {
            id: from
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            text: Translation.tr("Playing from")
            color: MusicStyle.colSubtext
            font.pixelSize: 15
            font.weight: Font.Medium
        }
        MusicText {
            id: origin
            anchors.left: from.right
            anchors.leftMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 19
            anchors.verticalCenter: parent.verticalCenter
            text: root.np.originLabel
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colOnSurface
            font.pixelSize: 15
            font.weight: Font.Bold
        }
        MouseArea {
            id: originMouse
            anchors.fill: parent
            enabled: root.np.canOpenOrigin
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: MusicNav.openPlayingSource()
        }
    }
    Rectangle {
        id: tabs
        x: more.x - width - 8
        y: 20
        width: tabRow.width + 8
        height: 48
        radius: 24
        color: root.solid(MusicStyle.colLayer1)
        Row {
            id: tabRow
            x: 4
            y: 4
            spacing: 3
            Repeater {
                model: [
                    { id: "lyrics", label: Translation.tr("Lyrics"), symbol: "lyrics" },
                    { id: "queue", label: Translation.tr("Queue"), symbol: "queue_music" },
                    { id: "related", label: Translation.tr("Related"), symbol: "auto_awesome_motion" }
                ].concat(root.np.deskTab)
                Tool {
                    required property var modelData
                    required property int index
                    implicitHeight: 40
                    pad: 16
                    symbol: modelData.symbol
                    label: modelData.label
                    text: root.pageWidth < 720 ? "" : modelData.label
                    iconPx: 20
                    bg: root.solid(MusicStyle.colSurfaceHighest)
                    bgActive: MusicStyle.colSecondaryContainerActive
                    selected: root.tab === modelData.id || (modelData.id === "desk" && root.np.deskOpen)
                    corners: selected ? 20 : index === 0 ? [20, 6, 6, 20] : index === 2 + root.np.deskTab.length ? [6, 20, 20, 6] : 6
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: root.np.showTab(modelData.id)
                }
            }
        }
    }
    Tool {
        id: more
        x: root.pageWidth - 20 - width
        y: 20
        symbol: "more_vert"
        iconPx: 24
        label: Translation.tr("More options")
        onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
    }

    // ── Title and controls ──────────────────────────────────────────────────
    // One name for each of the two songs, both standing on the same line. In a mix each takes
    // half of the room.
    Item {
        // A name on its way in or out goes behind the edge of the page, not behind the controls.
        width: root.stacked ? root.pageWidth : controls.x - 12
        height: parent.height
        clip: root.turn.turning
        Item {
            id: about
            x: root.side
            width: (root.stacked ? root.pageWidth : controls.x) - root.side * 2
            height: Math.max(nameOne.height, nameTwo.height)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.stacked ? root.controlHeight + 40 : 32
            Name { id: nameOne; song: root.turn.one }
            Name { id: nameTwo; song: root.turn.two }
        }
    }
    component Name: NowPlayingTurnItem {
        id: name
        turn: root.turn
        readonly property real room: Math.min(root.height - root.curtainHeight - 80, root.tight ? 84 : 150)
        width: about.width
        height: heading.height + 30
        homeY: about.height - height
        readonly property real inkWidth: Math.max(heading.contentWidth, artist.width)
        travel: Math.max(nameOne.inkWidth, nameTwo.inkWidth) + 48
        pairX: coming ? about.width / 2 + 12 : 0
        pairScale: Math.min(0.66, (about.width / 2 - 12) / 1.08 / Math.max(1, inkWidth))
        sway: 0.08
        transformOrigin: Item.BottomLeft
        ReliefTitle {
            id: heading
            width: parent.width
            text: name.song.track?.title || (name.coming ? "" : Translation.tr("Nothing playing"))
            // Down to half its size on one line, then two lines, then an ellipsis.
            maxLines: name.room / 2 / lineRatio >= minSize ? 2 : 1
            maxSize: root.tight ? 56 : 108
            minSize: root.tight ? 34 : 52
            maxHeight: name.room
            lineRatio: 0.94
            family: MusicStyle.fontMain
            axes: MusicStyle.axesMarqueeText
            tracking: root.tight ? -0.021 : -0.027
            bearing: 0.028
            ink: MusicStyle.colOnBackground
        }
        MusicArtistLinks {
            id: artist
            y: heading.height + 4
            width: Math.min(implicitWidth, parent.width)
            artists: MusicNav.artistsOf(name.song.track)
            fallbackText: MusicStore.subtitle(name.song.track)
            color: MusicStyle.colPrimary
            hoverColor: MusicStyle.colPrimary
            pixelSize: 20
            weight: 700
            lineHeight: 26
        }
        MusicText {
            x: artist.width + 10
            y: artist.y
            width: Math.max(0, parent.width - x)
            visible: width > 60
            // Beside another song there is no room for it.
            opacity: 1 - name.there * name.beside
            height: 26
            verticalAlignment: Text.AlignVCenter
            text: root.np.captionOf(name.song.track)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: MusicStyle.colSubtext
            font.pixelSize: 15
            font.weight: Font.Medium
        }
    }
    NowPlayingMixPill {
        np: root.np
        turn: root.turn
        x: (root.pageWidth - width) / 2
        y: root.curtainHeight - height - 20
        bg: MusicStyle.colPrimary
        bgHover: MusicStyle.colPrimary
        bgActive: MusicStyle.colPrimary
        ink: MusicStyle.colOnPrimary
    }
    Row {
        id: controls
        x: root.stacked ? (root.pageWidth - width) / 2 : root.pageWidth - root.side - width
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.stacked ? 20 : 32
        spacing: 12
        Row {
            spacing: 6
            Skip {
                symbol: "skip_previous"
                label: Translation.tr("Previous")
                enabled: MusicPlayer.canPrevious
                onClicked: MusicPlayer.previous()
            }
            Skip {
                implicitWidth: root.pageWidth < 440 ? 84 : 120
                corners: 32
                selected: true
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                busy: MusicPlayer.isLoading
                iconPx: 44
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                onClicked: MusicPlayer.togglePlay()
            }
            Skip {
                symbol: "skip_next"
                label: Translation.tr("Next")
                enabled: MusicPlayer.canNext
                onClicked: MusicPlayer.next()
            }
        }
        Grid {
            columns: 2
            spacing: 4
            Small {
                readonly property string state_: MusicStore.likeState(root.cur)
                readonly property bool liked: state_ === "yes"
                corners: [24, 8, 8, 8]
                enabled: root.np.canLike && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.np.playingId))
                busy: state_ === "pending"
                symbol: "favorite"
                ink: liked ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
                Accessible.checkable: true
                Accessible.checked: liked
                onClicked: MusicStore.toggleLike(root.cur)
            }
            Small {
                corners: [8, 24, 8, 8]
                symbol: "shuffle"
                selected: Boolean(MusicPlayer.shuffled)
                enabled: MusicPlayer.queue.count > 1
                label: selected ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicPlayer.toggleShuffle()
            }
            Small {
                corners: [8, 8, 8, 24]
                symbol: root.np.volumeSymbol
                label: root.np.volumeLabel
                wheelVolume: true
                onClicked: MusicPlayer.toggleMute()
            }
            Small {
                readonly property string mode: MusicPlayer.repeatMode || "off"
                corners: [8, 8, 24, 8]
                symbol: mode === "one" ? "repeat_one" : "repeat"
                selected: mode !== "off"
                label: mode === "one" ? Translation.tr("Repeat one song") : mode === "all" ? Translation.tr("Repeat queue") : Translation.tr("Repeat off")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicPlayer.cycleRepeat()
            }
        }
    }

    NowPlayingErrorBar {
        x: (root.pageWidth - width) / 2
        y: root.curtainHeight - height - 16
        width: Math.min(560, root.pageWidth - 32)
    }

    // ── Panel ───────────────────────────────────────────────────────────────
    Rectangle {
        id: panel
        property string shown: root.tab !== "" ? root.tab : lastTab      // kept while sliding out
        property string lastTab: "queue"
        Connections {
            target: root
            function onTabChanged() { if (root.tab !== "") panel.lastTab = root.tab; }
        }
        width: root.narrow ? root.width - 24 : Math.min(392, root.width * 0.4)
        height: parent.height - 24
        x: root.width - 12 - width + (1 - root.reveal) * (width + 24)
        y: 12
        radius: 32
        visible: root.reveal > 0
        color: root.solid(MusicStyle.colLayer1)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Item {
            id: panelHead
            x: 16
            y: 16
            width: parent.width - 32
            height: 44
            MusicText {
                anchors.left: parent.left
                anchors.leftMargin: 8
                anchors.right: panelTools.left
                anchors.verticalCenter: parent.verticalCenter
                text: panel.shown === "lyrics" ? Translation.tr("Lyrics") : panel.shown === "related" ? Translation.tr("Related") : Translation.tr("Queue")
                elide: Text.ElideRight
                axes: MusicStyle.axesMarqueeText
                color: MusicStyle.colOnSurface
                font.pixelSize: 24
            }
            Row {
                id: panelTools
                anchors.right: parent.right
                spacing: 2
                Tool {
                    id: sleepBtn
                    visible: panel.shown === "queue"
                    implicitHeight: 44
                    symbol: "bedtime"
                    iconPx: 22
                    selected: MusicStore.sleepActive
                    label: MusicStore.sleepText
                    onClicked: panelLoader.item?.openSleep(sleepBtn)
                }
                Tool {
                    visible: panel.shown === "queue"
                    implicitHeight: 44
                    symbol: "playlist_add"
                    iconPx: 22
                    enabled: MusicPlayer.queue.count > 0
                    label: Translation.tr("Save queue as playlist")
                    onClicked: MusicStore.openSheet("saveQueue", {})
                }
                Tool {
                    visible: panel.shown === "queue"
                    implicitHeight: 44
                    symbol: "all_inclusive"
                    iconPx: 22
                    enabled: MusicPlayer.autoplayAvailable
                    selected: MusicPlayer.autoplay && MusicPlayer.autoplayAvailable
                    label: Translation.tr("Autoplay")
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
                }
                Tool {
                    implicitHeight: 44
                    symbol: "close"
                    iconPx: 22
                    label: Translation.tr("Close")
                    onClicked: root.np.showTab(root.tab)
                }
            }
        }
        Loader {
            id: panelLoader
            x: 16
            y: 72
            width: parent.width - 32
            height: parent.height - y - 16
            active: root.reveal > 0
            sourceComponent: panel.shown === "lyrics" ? lyricsTab : panel.shown === "related" ? relatedTab : queueTab
        }
    }
    Component {
        id: lyricsTab
        NowPlayingLyrics { fadeColor: panel.color }
    }
    Component {
        id: relatedTab
        NowPlayingRelated {}
    }
    Component {
        id: queueTab
        Item {
            function openSleep(anchor): void { next.openSleep(anchor); }
            Rectangle {
                id: nowCard
                width: parent.width
                height: 80
                radius: 23
                color: MusicStyle.marqueeBg
                MusicCover {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    size: 56
                    radius: 14
                    url: root.cur?.coverUrl || ""
                }
                Column {
                    x: 80
                    width: parent.width - x - 60
                    anchors.verticalCenter: parent.verticalCenter
                    MusicText {
                        width: parent.width
                        text: root.cur?.title || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.marqueeInk
                        font.pixelSize: 17
                        font.weight: 750
                    }
                    MusicText {
                        width: parent.width
                        text: MusicStore.subtitle(root.cur)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: MusicStyle.marqueeInk
                        font.pixelSize: 14
                    }
                }
                MusicIcon {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: MusicPlayer.isPlaying ? "graphic_eq" : "pause"
                    size: 24
                    color: MusicStyle.marqueeInk
                }
            }
            MusicText {
                id: nextTitle
                x: 8
                y: nowCard.height + 12
                height: 24
                verticalAlignment: Text.AlignVCenter
                text: Translation.tr("Up next")
                color: MusicStyle.colOnSurface
                font.pixelSize: 15
                font.weight: Font.Bold
            }
            MusicText {
                anchors.right: parent.right
                anchors.rightMargin: 8
                y: nextTitle.y
                height: 24
                verticalAlignment: Text.AlignVCenter
                text: next.summary
                color: MusicStyle.colSubtext
                font.pixelSize: 13
            }
            NowPlayingUpNext {
                id: next
                suggestions: suggested
                y: nextTitle.y + 32
                width: parent.width
                height: parent.height - y
                rowColor: root.solid(MusicStyle.colLayer2)
                rowHover: root.solid(MusicStyle.colLayer2Hover)
                rowActive: root.solid(MusicStyle.colLayer2Active)
            }
        }
    }
}
