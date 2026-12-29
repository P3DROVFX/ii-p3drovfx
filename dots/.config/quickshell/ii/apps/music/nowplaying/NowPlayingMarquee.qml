pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.functions
import qs.services
import qs.music
import "MarqueeLayout.js" as Layout

// Marquee Now Playing (Tocando agora — letreiro): the title fills the page and is the seek
// bar, lighting up in reading order as the song plays; drag anywhere on it. Lyrics, queue and
// related take the page in turn, with the title shrunk to one line above the last two.
Item {
    id: root
    required property var np               // MusicNowPlaying
    readonly property var cur: np.cur
    readonly property string mode: np.shownTab       // "" (title) | lyrics | queue | related
    readonly property bool listMode: mode === "queue" || mode === "related"
    readonly property bool narrow: width < 780
    readonly property int side: narrow ? 16 : 32
    readonly property int headTop: narrow ? 12 : 20
    readonly property int headBottom: headTop + 48
    readonly property int playHeight: narrow || height < 620 ? 64 : 72
    readonly property int footHeight: narrow ? playHeight + 12 + 52 : playHeight
    readonly property int footTop: height - (narrow ? 16 : 28) - footHeight
    readonly property NowPlayingTurn turn: np.turn

    readonly property color ink: MusicStyle.marqueeInk
    readonly property color bg: MusicStyle.marqueeBg

    NowPlayingSuggestions {
        id: suggested
        active: root.np.open && MusicPlayer.windowVisible
    }
    readonly property var clock: np.clock
    property real dragRatio: -1
    readonly property real ratio: root.dragRatio >= 0 ? root.dragRatio
        : turn.ratio
    readonly property string timeText: MusicStyle.formatTime(root.dragRatio >= 0 ? root.dragRatio * MusicPlayer.durationMs : clock.ms)
    function commitDrag(): void {
        if (root.dragRatio < 0) return;
        const ms = root.dragRatio * MusicPlayer.durationMs;
        MusicPlayer.seek(ms);
        root.dragRatio = -1;
    }

    component Block: NowPlayingStageButton {
        bg: MusicStyle.marqueeWell
        bgHover: MusicStyle.marqueeWellHover
        bgActive: MusicStyle.marqueeWellActive
        ink: MusicStyle.marqueeInk
        selectedBg: MusicStyle.marqueeInk
        selectedInk: MusicStyle.marqueeBg
    }
    component Pill: Rectangle {
        property alias text: pillText.text
        height: 32
        width: pillText.implicitWidth + 28
        radius: height / 2
        color: root.ink
        MusicText {
            id: pillText
            anchors.centerIn: parent
            color: root.bg
            font.pixelSize: 15
            font.weight: Font.ExtraBold
            font.features: MusicStyle.tabular
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.bg
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: 400 }
        }
    }

    // ── Head ────────────────────────────────────────────────────────────────
    Block {
        id: collapse
        x: root.side
        y: root.headTop
        symbol: "expand_more"
        iconPx: 24
        label: Translation.tr("Close")
        onClicked: MusicStore.nowPlayingOpen = false
    }
    Column {
        id: origin
        anchors.left: collapse.right
        anchors.leftMargin: 14
        anchors.right: tabs.left
        anchors.rightMargin: 14
        anchors.verticalCenter: collapse.verticalCenter
        visible: width > 60
        MusicText {
            width: parent.width
            text: root.np.originAway ? Translation.tr("Playing from another source") : Translation.tr("Playing from")
            elide: Text.ElideRight
            color: root.ink
            font.pixelSize: 11
            font.weight: Font.ExtraBold
            font.letterSpacing: 1.4
            font.capitalization: Font.AllUppercase
        }
        MusicText {
            id: originName
            width: Math.min(implicitWidth, parent.width)
            text: root.np.originLabel
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.ink
            font.pixelSize: 15
            font.weight: MusicStyle.textTitleRowWeight
            font.underline: originMouse.containsMouse
            MouseArea {
                id: originMouse
                anchors.fill: parent
                enabled: root.np.canOpenOrigin
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: MusicNav.openPlayingSource()
            }
        }
    }
    Row {
        id: tabs
        anchors.right: more.left
        anchors.rightMargin: 14
        y: root.headTop
        spacing: 3
        Repeater {
            model: [
                { id: "lyrics", label: Translation.tr("Lyrics"), symbol: "lyrics" },
                { id: "queue", label: Translation.tr("Queue"), symbol: "queue_music" },
                { id: "related", label: Translation.tr("Related"), symbol: "auto_awesome_motion" }
            ].concat(root.np.deskTab)
            Block {
                required property var modelData
                required property int index
                symbol: modelData.symbol
                label: modelData.label
                text: root.narrow ? "" : modelData.label
                iconPx: 20
                pad: 20
                selected: root.mode === modelData.id || (modelData.id === "desk" && root.np.deskOpen)
                corners: selected ? 24 : index === 0 ? [24, 8, 8, 24] : index === 2 + root.np.deskTab.length ? [8, 24, 24, 8] : 8
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: root.np.showTab(modelData.id)
            }
        }
    }
    Block {
        id: more
        anchors.right: parent.right
        anchors.rightMargin: root.side
        y: root.headTop
        symbol: "more_vert"
        iconPx: 24
        label: Translation.tr("More options")
        onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
    }

    // ── Title: the seek bar ─────────────────────────────────────────────────
    // One for each of the two songs, with its cover, its handle and its times. In a mix the
    // two titles share the page, one from the top left and one down to the bottom right.
    readonly property Board shownBoard: turn.flipped ? boardTwo : boardOne
    readonly property Board nextBoard: turn.flipped ? boardOne : boardTwo
    readonly property real titleRoom: root.footTop - root.headBottom - 15 - 40
    component Board: NowPlayingTurnItem {
        id: board
        turn: root.turn
        readonly property var title: Layout.splitTitle(song.track?.title || "")
        readonly property real ratio: live && root.dragRatio >= 0 ? root.dragRatio : song.ratio
        readonly property real clockY: titleStage.clockY
        readonly property real tall: name.height + 60
        width: root.width
        height: root.height
        travel: root.width
        transformOrigin: Item.TopLeft
        side: root.mode === "" ? 1 : 0
        pairScale: Math.min(0.62, (root.titleRoom - 24) / Math.max(1, root.shownBoard.tall + root.nextBoard.tall))
        readonly property real slack: Math.max(0, root.titleRoom - (root.shownBoard.tall + root.nextBoard.tall) * pairScale) / 3
        pairX: coming ? root.width - root.side - (root.width - root.side) * pairScale : root.side * (1 - pairScale)
        pairY: coming ? root.footTop - 24 - slack - (name.y + tall) * pairScale : root.headBottom + 15 + slack - name.y * pairScale
    Item {
        id: titleStage
        anchors.fill: parent
        visible: root.mode !== "lyrics"
        // Title and one-line title are two settings of the same text: fade between them.
        Connections {
            target: root
            enabled: MusicStyle.animate
            function onListModeChanged() { titleIn.restart(); }
        }
        NumberAnimation { id: titleIn; target: titleStage; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }

        MarqueeText {
            id: name
            readonly property real topY: root.headBottom + (root.listMode ? 16 : 15)
            x: root.side
            // A short title does not fill the height: it sits in the middle of it.
            y: topY + (root.listMode ? 0 : Math.max(0, (boxHeight - implicitHeight) / 2))
            width: root.width - root.side * 2
            height: implicitHeight
            text: board.title.main || (board.coming ? "" : Translation.tr("Nothing playing"))
            maxLines: root.listMode ? 1 : root.narrow ? 5 : 4
            maxSize: root.listMode ? (root.narrow ? 96 : 152) : 100000
            boxHeight: root.listMode ? 160 : Math.max(60, root.footTop - topY - 85)
            coverRatio: root.listMode || root.narrow && root.height < 560 ? 0 : 0.83
            coverMin: root.narrow ? 72 : 110
            coverMax: Math.min(320, width * 0.3)
            coverGap: root.narrow ? 16 : 34
            ratio: board.ratio
            // Hardly sung yet, but it is the name of what is coming in.
            dim: ColorUtils.mix(root.ink, root.bg, 0.34 + (board.coming ? 0.36 * board.there * board.beside : 0))
            cut: 9
            markFrom: board.live ? root.np.mixStart : -1
            markTo: board.live ? root.np.mixEnd : -1
        }
        readonly property real handleHeight: name.cap + Math.max(8, Math.min(24, name.cap * 0.16))
        readonly property real handleX: name.x + name.at.x - 3
        readonly property real handleY: name.y + name.atCapTop - (handleHeight - name.cap) / 2
        readonly property real clockY: name.y + name.height + (root.listMode ? 13 : 20)
        readonly property bool lastLine: name.layout ? name.at.line === name.layout.lines.length - 1 : true

        MouseArea {
            x: name.x - 12
            y: name.y - 8
            width: name.width + 24
            height: name.height + 16
            enabled: board.live && MusicPlayer.durationMs > 0
            hoverEnabled: true
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            function at(mouse): real { return name.ratioAt(mouse.x - 12, mouse.y - 8); }
            onPressed: mouse => root.dragRatio = at(mouse)
            onPositionChanged: mouse => { if (pressed) root.dragRatio = at(mouse); }
            onReleased: root.commitDrag()
            onCanceled: root.dragRatio = -1
        }
        Rectangle {
            id: handle
            visible: board.song.durationMs > 0
            x: titleStage.handleX
            y: titleStage.handleY
            width: 6
            height: titleStage.handleHeight
            radius: 3
            color: root.ink
            activeFocusOnTab: true
            Accessible.role: Accessible.Slider
            Accessible.name: Translation.tr("Position in the song")
            Keys.onLeftPressed: MusicPlayer.seek(MusicPlayer.positionMs - 5000)
            Keys.onRightPressed: MusicPlayer.seek(MusicPlayer.positionMs + 5000)
            MusicFocusRing {
                target: handle
                radiusValue: 3
                ringColor: root.ink
            }
        }
        Pill {
            id: nowPill
            visible: handle.visible
            height: root.listMode ? 28 : 32
            text: MusicStyle.formatTime(board.ratio * board.song.durationMs)
            x: Math.max(root.side, Math.min(root.width - root.side - width, handle.x + 3 - width / 2))
            // Under the handle; on the last line it shares the total's row.
            y: titleStage.lastLine ? titleStage.clockY : handle.y + handle.height + 4
        }
        MusicText {
            id: total
            anchors.right: parent.right
            anchors.rightMargin: root.side
            y: titleStage.clockY + (nowPill.height - height) / 2
            visible: handle.visible
            opacity: titleStage.lastLine && nowPill.x + nowPill.width > x - 10 ? 0 : 1
            text: MusicStyle.formatTime(board.song.durationMs)
            color: root.ink
            font.pixelSize: root.listMode ? 14 : 15
            font.weight: Font.ExtraBold
            font.features: MusicStyle.tabular
        }
    }
        // The cover ends the first line of the title, or sits beside the verse.
        MusicCover {
            id: cover
            readonly property bool inLyrics: root.mode === "lyrics"
            readonly property bool shown: inLyrics || (!root.listMode && name.coverSize > 0)
            width: inLyrics ? root.lyricCover.width : name.coverSize
            // Beside a verse set small it is no taller than its line, or it would cover the next.
            height: inLyrics ? Math.min(root.lyricCover.height, lyricStage.item?.verseCap ?? root.lyricCover.height) : name.cap
            x: root.width - root.side - width
            y: inLyrics ? root.headBottom + 68 : name.y + name.capTop
            radius: Math.min(48, height * 0.28)
            url: board.song.coverUrl
            fadeIn: true
            fallbackBackground: MusicStyle.marqueeWell
            fallbackColor: root.ink
            opacity: shown ? 1 : 0
            visible: opacity > 0 && width > 0
            Behavior on x { enabled: MusicStyle.animate && cover.shown && !root.turn.turning; NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
            Behavior on y { enabled: MusicStyle.animate && cover.shown && !root.turn.turning; NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
            Behavior on width { enabled: MusicStyle.animate && cover.shown && !root.turn.turning; NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
            Behavior on height { enabled: MusicStyle.animate && cover.shown && !root.turn.turning; NumberAnimation { duration: 380; easing.type: Easing.OutQuint } }
            Behavior on opacity { enabled: MusicStyle.animate; NumberAnimation { duration: 200 } }
            readonly property bool canOpen: inLyrics || (board.live && root.np.sameSource && String(root.cur?.albumId || "").length > 0)
            activeFocusOnTab: canOpen && shown
            Accessible.role: canOpen ? Accessible.Button : Accessible.Graphic
            Accessible.name: inLyrics ? Translation.tr("Back to the title") : Translation.tr("Open album")
            function open(): void {
                if (inLyrics) root.np.showTab("lyrics");
                else if (canOpen) MusicNav.openAlbum(root.np.albumName, root.cur?.albumId || "");
            }
            Keys.onReturnPressed: open()
            Keys.onSpacePressed: open()
            MouseArea {
                id: coverMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: cover.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: cover.open()
            }
            MusicFocusRing {
                target: cover
                radiusValue: cover.radius
                ringColor: root.ink
            }
            Loader {
                anchors.fill: parent
                active: coverMouse.containsMouse && cover.canOpen
                sourceComponent: MusicToolTip {
                    requireOverlay: false
                    text: cover.Accessible.name
                }
            }
        }
    }
    Board { id: boardOne; song: root.turn.one }
    Board { id: boardTwo; song: root.turn.two }
    NowPlayingMixPill {
        np: root.np
        turn: root.turn
        side: root.mode === "" ? 1 : 0
        // The free corner, across from the title that comes in.
        x: root.side
        y: root.footTop - 24 - height
        bg: MusicStyle.marqueeInk
        bgHover: MusicStyle.marqueeInk
        bgActive: MusicStyle.marqueeInk
        ink: MusicStyle.marqueeBg
    }

    // ── Lyrics ──────────────────────────────────────────────────────────────
    readonly property size lyricCover: root.narrow ? Qt.size(96, 72) : Qt.size(226, 142)
    Loader {
        id: lyricStage
        x: root.side
        y: root.headBottom + 18
        width: root.width - root.side * 2
        height: seekRow.y - 18 - y
        active: root.mode === "lyrics"
        sourceComponent: MarqueeLyrics {
            clock: root.clock
            coverWidth: root.lyricCover.width
        }
    }
    Item {
        id: seekRow
        x: root.side
        y: root.footTop - 44
        width: root.width - root.side * 2
        height: 28
        visible: root.mode === "lyrics"
        MusicText {
            id: seekNow
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(34, implicitWidth)
            text: root.timeText
            color: root.ink
            font.pixelSize: 15
            font.weight: Font.ExtraBold
            font.features: MusicStyle.tabular
        }
        Item {
            id: rail
            anchors.left: seekNow.right
            anchors.right: seekTotal.left
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: parent.height
            readonly property real cutAt: root.ratio * width
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.np.mixStart >= 0
                x: root.np.mixStart * rail.width
                width: Math.max(12, (root.np.mixEnd - root.np.mixStart) * rail.width)
                height: 22
                radius: 11
                color: "transparent"
                border.width: 2
                border.color: root.ink
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, rail.cutAt - 8)
                height: 12
                radius: 6
                color: root.ink
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: rail.cutAt + 8
                width: Math.max(0, rail.width - x)
                height: 12
                radius: 6
                color: MusicStyle.marqueeDim
            }
            Rectangle {
                x: rail.cutAt - 2.5
                width: 5
                height: 28
                radius: 2.5
                color: root.ink
            }
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                enabled: MusicPlayer.durationMs > 0
                function at(mouse): real { return Math.max(0, Math.min(1, (mouse.x - 6) / rail.width)); }
                onPressed: mouse => root.dragRatio = at(mouse)
                onPositionChanged: mouse => { if (pressed) root.dragRatio = at(mouse); }
                onReleased: root.commitDrag()
                onCanceled: root.dragRatio = -1
            }
        }
        MusicText {
            id: seekTotal
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: MusicStyle.formatTime(MusicPlayer.durationMs)
            color: root.ink
            font.pixelSize: 15
            font.weight: Font.ExtraBold
            font.features: MusicStyle.tabular
        }
    }

    // ── Queue and related ───────────────────────────────────────────────────
    Item {
        id: lists
        // Between two titles of different heights the list glides.
        readonly property real topY: 41 + root.shownBoard.clockY + (root.nextBoard.clockY - root.shownBoard.clockY) * (root.turn.turning ? root.turn.step(0.05, 0.95) : 0)
        x: root.side
        y: topY
        width: root.width - root.side * 2
        height: root.footTop - 12 - topY
        visible: root.listMode

        MusicText {
            id: listTitle
            height: 44
            verticalAlignment: Text.AlignVCenter
            text: root.mode === "queue" ? Translation.tr("Up next") : Translation.tr("More like this")
            axes: MusicStyle.axesMarqueeText
            color: root.ink
            font.pixelSize: 24
        }
        MusicText {
            anchors.left: listTitle.right
            anchors.leftMargin: 14
            anchors.right: actions.left
            anchors.rightMargin: 14
            height: 44
            verticalAlignment: Text.AlignVCenter
            visible: root.mode === "queue" && width > 60
            text: queueLoader.item?.summary ?? ""
            elide: Text.ElideRight
            color: root.ink
            font.pixelSize: 15
            font.weight: Font.Medium
        }
        Row {
            id: actions
            anchors.right: parent.right
            spacing: 6
            Block {
                id: sleepBtn
                visible: root.mode === "queue"
                implicitHeight: 44
                symbol: "bedtime"
                iconPx: 20
                selected: MusicStore.sleepActive
                text: MusicStore.sleepActive && !root.narrow ? MusicStore.sleepShort : ""
                label: MusicStore.sleepText
                onClicked: queueLoader.item?.openSleep(sleepBtn)
            }
            Block {
                visible: root.mode === "queue"
                implicitHeight: 44
                pad: 18
                symbol: "playlist_add"
                iconPx: 20
                enabled: MusicPlayer.queue.count > 0
                text: root.width < 1000 ? "" : Translation.tr("Save queue")
                label: Translation.tr("Save queue as playlist")
                onClicked: MusicStore.openSheet("saveQueue", {})
            }
            Block {
                visible: root.mode === "queue"
                implicitHeight: 44
                pad: 18
                symbol: "all_inclusive"
                iconPx: 20
                enabled: MusicPlayer.autoplayAvailable
                selected: MusicPlayer.autoplay && MusicPlayer.autoplayAvailable
                text: root.width < 1000 ? "" : Translation.tr("Autoplay")
                label: Translation.tr("Autoplay")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicPlayer.setAutoplay(!MusicPlayer.autoplay)
            }
            Repeater {
                model: root.mode === "related" ? [
                    { id: "all", label: Translation.tr("All") },
                    { id: "song", label: Translation.tr("Songs") },
                    { id: "artist", label: Translation.tr("Artists") },
                    { id: "album", label: Translation.tr("Albums and playlists") }
                ] : []
                Block {
                    required property var modelData
                    implicitHeight: 44
                    pad: root.narrow ? 12 : 18
                    visible: !root.narrow || modelData.id !== "album"
                    selected: relatedLoader.filter === modelData.id
                    symbol: selected && !root.narrow ? "check" : ""
                    iconPx: 20
                    text: modelData.label
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: relatedLoader.filter = modelData.id
                }
            }
        }
        Loader {
            id: queueLoader
            y: 58
            width: parent.width
            height: parent.height - y
            active: root.mode === "queue"
            sourceComponent: NowPlayingUpNext {
                suggestions: suggested
                big: true
                rowColor: MusicStyle.marqueeWell
                rowHover: MusicStyle.marqueeWellHover
                rowActive: MusicStyle.marqueeWellActive
                ink: root.ink
                sub: root.ink
                nowBg: root.ink
                nowInk: root.bg
            }
        }
        Loader {
            id: relatedLoader
            property string filter: "all"
            y: 58
            width: parent.width
            height: parent.height - y
            active: root.mode === "related"
            onActiveChanged: if (!active) filter = "all"
            sourceComponent: MarqueeRelated { filter: relatedLoader.filter }
        }
        // More below: the list sinks into the page.
        Rectangle {
            readonly property var view: queueLoader.item ?? relatedLoader.item?.view ?? null
            anchors.bottom: parent.bottom
            width: parent.width
            height: root.mode === "queue" ? 44 : 16
            visible: Boolean(view) && !view.atYEnd
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(root.bg.r, root.bg.g, root.bg.b, 0) }
                GradientStop { position: 1; color: root.bg }
            }
        }
    }

    // Who plays it, at the foot: one line changes for the other.
    component Credit: NowPlayingTurnItem {
        id: credit
        turn: root.turn
        side: 0
        strip: false
        width: credits.width
        height: lines.height
        homeY: (credits.height - height) / 2
        travel: 70
        Column {
            id: lines
            width: parent.width
            // The title is on the page itself except beside the lyrics.
            MusicText {
                width: parent.width
                visible: root.mode === "lyrics"
                text: credit.song.track?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                axes: MusicStyle.axesMarqueeText
                color: root.ink
                font.pixelSize: 20
            }
            MusicArtistLinks {
                width: Math.min(implicitWidth, parent.width)
                artists: MusicNav.artistsOf(credit.song.track)
                fallbackText: MusicStore.subtitle(credit.song.track)
                color: root.ink
                hoverColor: root.ink
                pixelSize: root.mode === "lyrics" ? 14 : root.narrow ? 20 : 24
                weight: root.mode === "lyrics" ? 550 : 800
                lineHeight: root.mode === "lyrics" ? 18 : root.narrow ? 24 : 28
            }
            MusicText {
                width: parent.width
                visible: root.mode !== "lyrics" && text.length > 0
                text: [Layout.splitTitle(credit.song.track?.title || "").rest, root.np.captionOf(credit.song.track)].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.ink
                font.pixelSize: 14
                font.weight: Font.Medium
            }
        }
    }

    // ── Foot ────────────────────────────────────────────────────────────────
    Item {
        x: root.side
        y: root.footTop
        width: root.width - root.side * 2
        height: root.footHeight

        Row {
            id: transport
            readonly property real skip: root.narrow ? (parent.width - 8) * 0.29 : 80
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 4
            Block {
                implicitWidth: transport.skip
                implicitHeight: root.playHeight
                corners: [36, 14, 14, 36]
                symbol: "skip_previous"
                iconPx: 32
                label: Translation.tr("Previous")
                enabled: MusicPlayer.canPrevious
                onClicked: MusicPlayer.previous()
            }
            Block {
                implicitWidth: root.narrow ? parent.parent.width - transport.skip * 2 - 8 : 128
                implicitHeight: root.playHeight
                corners: 26
                selected: true
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                busy: MusicPlayer.isLoading
                iconPx: 38
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                onClicked: MusicPlayer.togglePlay()
            }
            Block {
                implicitWidth: transport.skip
                implicitHeight: root.playHeight
                corners: [14, 36, 36, 14]
                symbol: "skip_next"
                iconPx: 32
                label: Translation.tr("Next")
                enabled: MusicPlayer.canNext
                onClicked: MusicPlayer.next()
            }
        }

        Item {
            id: about
            anchors.left: parent.left
            anchors.right: root.narrow ? modes.left : transport.left
            anchors.rightMargin: 24
            y: root.narrow ? root.playHeight + 12 : (root.playHeight - 52) / 2
            height: 52
            Block {
                id: like
                implicitWidth: visible ? 52 : 0
                implicitHeight: 52
                visible: root.np.canLike
                readonly property string state_: MusicStore.likeState(root.cur)
                readonly property bool liked: state_ === "yes"
                enabled: MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.np.playingId))
                busy: state_ === "pending"
                symbol: "favorite"
                iconPx: 24
                selected: liked
                corners: 26
                label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
                Accessible.checkable: true
                Accessible.checked: liked
                onClicked: MusicStore.toggleLike(root.cur)
            }
            Item {
                id: credits
                anchors.left: like.visible ? like.right : parent.left
                anchors.leftMargin: like.visible ? 16 : 0
                anchors.right: parent.right
                height: parent.height
                Credit { song: root.turn.one }
                Credit { song: root.turn.two }
            }
        }

        Row {
            id: modes
            anchors.right: parent.right
            y: about.y
            spacing: 3
            Block {
                implicitWidth: 52
                implicitHeight: 52
                symbol: "shuffle"
                iconPx: 24
                selected: Boolean(MusicPlayer.shuffled)
                corners: selected ? 26 : [26, 8, 8, 26]
                enabled: MusicPlayer.queue.count > 1
                label: selected ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicPlayer.toggleShuffle()
            }
            Block {
                readonly property string mode: MusicPlayer.repeatMode || "off"
                implicitWidth: 52
                implicitHeight: 52
                symbol: mode === "one" ? "repeat_one" : "repeat"
                iconPx: 24
                selected: mode !== "off"
                corners: selected ? 26 : 8
                label: mode === "one" ? Translation.tr("Repeat one song") : mode === "all" ? Translation.tr("Repeat queue") : Translation.tr("Repeat off")
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: MusicPlayer.cycleRepeat()
            }
            Block {
                implicitWidth: 52
                implicitHeight: 52
                corners: [8, 26, 26, 8]
                symbol: root.np.volumeSymbol
                iconPx: 24
                label: root.np.volumeLabel
                wheelVolume: true
                onClicked: MusicPlayer.toggleMute()
            }
        }
    }

    NowPlayingErrorBar {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.footTop - height - 16
        width: Math.min(560, root.width - root.side * 2)
    }
}
