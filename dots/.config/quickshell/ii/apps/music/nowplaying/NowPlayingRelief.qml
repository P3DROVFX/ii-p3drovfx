pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Relief Now Playing (Tocando agora — relevo): the page is a contour map in the theme colour
// that moves with the music, and the cover is the ground above a certain altitude, so its
// outline is a contour line. Lyrics, queue and related open at the right while the island
// slides aside and gets smaller. Measures are those of the 1280×800 prototype; the rest of the
// sizes follow from the edges they hang from.
Item {
    id: root
    required property var np               // MusicNowPlaying
    readonly property var cur: np.cur
    readonly property string mode: np.shownTab       // "" (title) | lyrics | queue | related
    readonly property bool narrow: width < 1100      // the panel takes the whole width
    readonly property bool tiny: width < 760         // the island sits above the title
    readonly property bool stacked: width < 600      // the two rows of controls, one over the other
    readonly property real foot: height - (stacked ? 60 : 0)     // the controls hang from here
    readonly property int side: stacked ? 16 : 32
    readonly property color ink: MusicStyle.reliefInk
    readonly property bool shown: np.open && MusicPlayer.windowVisible
    readonly property bool going: MusicPlayer.isPlaying || MusicPlayer.isLoading

    // ── Clock ───────────────────────────────────────────────────────────────
    NowPlayingClock {
        id: ticker
        active: root.np.open
    }
    NowPlayingSuggestions {
        id: suggested
        active: root.shown
    }
    MusicSpectrum {
        id: spectrum
        active: MusicStyle.animate && MusicPlayer.isPlaying && root.shown
    }
    ReliefOutput { id: output }
    property real dragRatio: -1
    readonly property bool endless: MusicPlayer.durationMs <= 0 && MusicPlayer.isPlaying
    readonly property real playedMs: root.dragRatio >= 0 ? root.dragRatio * MusicPlayer.durationMs : ticker.ms
    // The map, the wave and the marker share one beat of 30 frames a second, so a frame of the
    // window is drawn once for all of them. Nothing moves, nothing ticks.
    property real shownRatio: 0
    function takeRatio(): void {
        root.shownRatio = MusicPlayer.durationMs > 0 ? Math.max(0, Math.min(1, root.playedMs / MusicPlayer.durationMs)) : 0;
    }
    onPlayedMsChanged: if (!beat.running || root.dragRatio >= 0) root.takeRatio()
    Connections {
        target: MusicPlayer
        function onDurationMsChanged() { root.takeRatio(); }
    }
    Component.onCompleted: root.takeRatio()
    Timer {
        id: beat
        interval: MusicStyle.reliefTick
        repeat: true
        running: MusicStyle.animate && root.shown
            && (root.going || terrain.settling || seek.settling || slide.running)
        onRunningChanged: root.takeRatio()
        onTriggered: {
            terrain.step();
            seek.step();
            root.takeRatio();
        }
    }

    // ── Where the island goes ───────────────────────────────────────────────
    property real aside: root.mode !== "" ? 1 : 0        // 0 title page → 1 panel open
    Behavior on aside {
        enabled: MusicStyle.animate && root.np.progress >= 1
        NumberAnimation { id: slide; duration: MusicStyle.reliefMove; easing.type: Easing.OutCubic }
    }
    function between(a: real, b: real): real { return a + (b - a) * root.aside; }
    readonly property real progressY: foot - 154
    readonly property real roomTop: 84
    readonly property real room: foot - 178 - roomTop          // between head and progress
    readonly property real grown: Math.min(304 / 244, Math.max(1, Math.min(width / 1280, height / 800)))
    readonly property real peakR: tiny ? Math.min(170, width * 0.3, room * 0.25)
        : (narrow ? 190 : 244 * grown) * Math.min(1, room / 538)
    readonly property real peakX: tiny ? width / 2 : narrow ? width - peakR - 60 : width - 396
    readonly property real peakY: tiny ? roomTop + peakR * 1.05 : 330 + (height - 800) * 0.48
    readonly property real titleY: tiny ? peakY + peakR * 1.15 : 373 + (height - 800) * 0.5
    readonly property real titleWidth: tiny ? width - side * 2
        : Math.max(200, Math.min(640 * Math.max(1, width / 1280), peakX - peakR * 0.88 - side))

    readonly property real panelWidth: narrow ? width - side * 2 : MusicStyle.reliefPanel
    readonly property real panelX: width - side - panelWidth
    // Under a full-width panel the song is one small line above the progress.
    readonly property real panelBottom: foot - 190 - (narrow ? 74 : 0)
    readonly property real nameY: narrow ? foot - 254 : foot - 312
    readonly property real asideR: narrow ? peakR : Math.min(184 * Math.max(1, grown * 1.1), (nameY - 68) * 0.438, panelX * 0.305)
    readonly property real asideX: narrow ? -peakR * 2 : panelX * 0.45
    readonly property real asideY: narrow ? peakY : 68 + (nameY - 68) * 0.486

    ReliefMap {
        id: terrain
        anchors.fill: parent
        coverUrl: root.cur?.coverUrl || ""
        playing: root.going
        bands: spectrum.bands
        heard: spectrum.heard
        ticking: beat.running
        peak: Qt.vector2d(root.between(root.peakX, root.asideX), root.between(root.peakY, root.asideY))
        peakRadius: root.between(root.peakR, root.asideR)
        footStart: root.foot - 260
        grain: root.grown
        focusRadius: peakRadius * root.between(340 / 244, 262 / 184)
        calm: root.tiny && root.mode === ""
            ? Qt.vector4d(root.width / 2, root.titleY + 80, root.width * 0.8, 180)
            : Qt.vector4d(root.between(root.titleWidth * 0.424, root.panelX + root.panelWidth * 0.52),
                root.between(root.titleY, (92 + root.panelBottom) / 2 - 11),
                root.between(root.titleWidth * 0.675, root.panelWidth * 0.776),
                root.between(260, 370 + (root.height - 800) / 2))
    }

    component Block: ReliefButton { map: terrain }

    // The cover opens its album.
    MouseArea {
        readonly property real r: terrain.peakRadius * 0.62
        x: terrain.peak.x - r
        y: terrain.peak.y - r
        width: r * 2
        height: r * 2
        enabled: root.np.sameSource && String(root.cur?.albumId || "").length > 0
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: MusicNav.openAlbum(root.np.albumName, root.cur?.albumId || "")
        Accessible.role: Accessible.Button
        Accessible.name: Translation.tr("Open album")
    }

    // ── Head ────────────────────────────────────────────────────────────────
    Row {
        id: head
        x: root.side
        y: 20
        spacing: 8
        Block {
            symbol: "expand_more"
            iconPx: 24
            label: Translation.tr("Close")
            onClicked: MusicStore.nowPlayingOpen = false
        }
        Fact {
            symbol: "queue_music"
            text: root.np.originLabel
            label: (root.np.originAway ? Translation.tr("Playing from another source") : Translation.tr("Playing from")) + " " + root.np.originLabel
            enabled: root.np.canOpenOrigin
            onClicked: MusicNav.openPlayingSource()
        }
        Fact {
            id: outputPill
            visible: output.name.length > 0 && root.width >= 480
            symbol: output.symbol
            text: output.name
            label: Translation.tr("Audio output") + ": " + output.name
            onClicked: output.openMenu(outputPill)
        }
    }
    // Where the music comes from and where it goes: icon and words, only the icon when narrow.
    component Fact: Block {
        id: fact
        readonly property bool wordy: !root.narrow && text.length > 0
        property string words: text
        readonly property real most: Math.max(120, (tabs.x - 32 - 48 - 24) / 2 - 8)
        opacity: 1             // not a button when there is nowhere to go, but never dimmed
        implicitWidth: wordy ? Math.min(most, 20 + 8 + name.implicitWidth + 36) : 48
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: fact.symbol
                    size: 20
                    color: fact.content
                }
                MusicText {
                    id: name
                    anchors.verticalCenter: parent.verticalCenter
                    visible: fact.wordy
                    width: Math.min(implicitWidth, fact.width - 64)
                    text: fact.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: fact.content
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }
        }
    }
    Row {
        id: tabs
        anchors.right: more.left
        anchors.rightMargin: 8
        y: 20
        spacing: 3
        Repeater {
            model: [
                { id: "lyrics", label: Translation.tr("Lyrics"), symbol: "lyrics" },
                { id: "queue", label: Translation.tr("Queue"), symbol: "queue_music" },
                { id: "related", label: Translation.tr("Related"), symbol: "auto_awesome_motion" }
            ]
            Block {
                required property var modelData
                required property int index
                symbol: modelData.symbol
                label: modelData.label
                text: root.narrow ? "" : modelData.label
                iconPx: 20
                pad: 20
                selected: root.mode === modelData.id
                corners: selected ? 24 : index === 0 ? [24, 8, 8, 24] : index === 2 ? [8, 24, 24, 8] : 8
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
        y: 20
        symbol: "more_vert"
        iconPx: 24
        label: Translation.tr("More options")
        onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
    }

    // ── Title ───────────────────────────────────────────────────────────────
    component Artist: MusicArtistLinks {
        artists: MusicNav.artistsOf(root.cur)
        fallbackText: MusicStore.subtitle(root.cur)
        color: root.ink
        hoverColor: root.ink
        weight: MusicStyle.textTitleRowWeight
    }
    Item {
        id: page
        x: root.side
        y: root.tiny ? root.titleY : Math.max(root.roomTop, root.titleY - height / 2)
        width: root.titleWidth
        height: 30 + title.implicitHeight
        opacity: Math.max(0, 1 - root.aside * 2.4)
        visible: opacity > 0
        Artist {
            width: Math.min(implicitWidth, parent.width)
            pixelSize: root.tiny ? 18 : 22
            lineHeight: 28
        }
        ReliefTitle {
            id: title
            y: 30
            width: parent.width
            text: root.cur?.title || Translation.tr("Nothing playing")
            // Two lines have to fit between the head and the progress.
            readonly property real space: root.tiny ? root.foot - 190 - root.titleY - 30 : root.room - 70
            maxSize: Math.max(24, Math.min(root.tiny ? 72 : root.narrow ? 120 : 172, Math.floor(space / 2 / lineRatio)))
            minSize: Math.min(maxSize, root.tiny ? 34 : root.narrow ? 64 : 96)
        }
    }
    Item {
        x: root.side
        y: root.nameY
        width: root.narrow ? root.width - root.side * 2 : Math.max(200, root.panelX - root.side * 2)
        opacity: Math.max(0, (root.aside - 0.45) / 0.55)
        visible: opacity > 0
        ReliefTitle {
            id: name
            width: parent.width
            text: title.text
            maxLines: 1
            maxSize: root.narrow ? 32 : 72
            minSize: root.narrow ? 24 : 44
            lineRatio: 74 / 72
        }
        Artist {
            y: name.implicitHeight
            width: Math.min(implicitWidth, parent.width)
            pixelSize: root.narrow ? 16 : 19
            lineHeight: root.narrow ? 22 : 26
        }
    }

    // ── Panels ──────────────────────────────────────────────────────────────
    // The last panel stays while it leaves.
    property string panel: ""
    onModeChanged: if (root.mode !== "") root.panel = root.mode
    Item {
        id: panels
        readonly property real enter: (1 - root.aside) * 24
        x: root.panelX + enter
        y: root.panel === "lyrics" && !root.narrow ? 122 : 92
        width: root.panelWidth
        height: root.panelBottom - y
        opacity: root.aside
        visible: opacity > 0
        enabled: root.mode !== ""
        Loader {
            anchors.fill: parent
            active: root.panel === "lyrics" && panels.visible
            sourceComponent: ReliefLyrics { clock: ticker; map: terrain }
        }
        Loader {
            anchors.fill: parent
            active: root.panel === "queue" && panels.visible
            sourceComponent: ReliefQueue {
                map: terrain
                suggestions: suggested
                origin: Qt.point(panels.x, panels.y)
            }
        }
        Loader {
            anchors.fill: parent
            active: root.panel === "related" && panels.visible
            sourceComponent: ReliefRelated {
                map: terrain
                origin: Qt.point(panels.x, panels.y)
            }
        }
    }

    // ── Progress ────────────────────────────────────────────────────────────
    MusicText {
        x: root.side
        y: root.progressY - 12
        height: 24
        verticalAlignment: Text.AlignVCenter
        text: MusicStyle.formatTime(root.playedMs)
        color: root.ink
        font.pixelSize: 16
        font.weight: Font.ExtraBold
        font.features: MusicStyle.tabular
    }
    MusicText {
        anchors.right: parent.right
        anchors.rightMargin: root.side
        y: root.progressY - 12
        height: 24
        verticalAlignment: Text.AlignVCenter
        visible: MusicPlayer.durationMs > 0
        text: MusicStyle.formatTime(MusicPlayer.durationMs)
        color: root.ink
        font.pixelSize: 16
        font.weight: Font.ExtraBold
        font.features: MusicStyle.tabular
    }
    ReliefSeekBar {
        id: seek
        readonly property int inset: MusicPlayer.durationMs >= 3600000 || root.playedMs >= 3600000 ? 88 : 64
        x: root.side + inset
        y: root.progressY - 24
        width: root.width - x - root.side - (root.endless ? 0 : inset)
        ratio: root.shownRatio
        playing: root.going
        endless: root.endless
        onScrubbed: r => root.dragRatio = r
        onReleased: {
            const ms = root.dragRatio * MusicPlayer.durationMs;
            if (root.dragRatio >= 0) MusicPlayer.seek(ms);
            root.dragRatio = -1;
            root.takeRatio();
        }
        onCanceled: root.dragRatio = -1
    }

    // ── Controls ────────────────────────────────────────────────────────────
    Row {
        id: transport
        x: root.stacked ? (root.width - width) / 2 : root.side
        y: root.foot - 96
        spacing: 4
        Block {
            implicitWidth: 80
            implicitHeight: 72
            corners: [36, 14, 14, 36]
            symbol: "skip_previous"
            iconPx: 32
            label: Translation.tr("Previous")
            enabled: MusicPlayer.canPrevious
            onClicked: MusicPlayer.previous()
        }
        Block {
            implicitWidth: 128
            implicitHeight: 72
            corners: MusicPlayer.isPlaying || MusicPlayer.isLoading ? 26 : 36
            selected: true
            symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
            busy: MusicPlayer.isLoading
            iconPx: 38
            label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
            onClicked: MusicPlayer.togglePlay()
        }
        Block {
            implicitWidth: 80
            implicitHeight: 72
            corners: [14, 36, 36, 14]
            symbol: "skip_next"
            iconPx: 32
            label: Translation.tr("Next")
            enabled: MusicPlayer.canNext
            onClicked: MusicPlayer.next()
        }
    }
    Row {
        id: modes
        x: root.stacked ? (root.width - width) / 2 : root.width - root.side - width
        y: root.stacked ? root.height - 72 : root.height - 86
        spacing: 3
        component Mode: Block {
            implicitWidth: 52
            implicitHeight: 52
            iconPx: 24
        }
        Mode {
            readonly property string state_: MusicStore.likeState(root.cur)
            readonly property bool liked: state_ === "yes"
            corners: [26, 8, 8, 26]
            enabled: root.np.canLike && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.np.playingId))
            busy: state_ === "pending"
            symbol: "favorite"
            filled: liked
            label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
            Accessible.checkable: true
            Accessible.checked: liked
            onClicked: MusicStore.toggleLike(root.cur)
        }
        Mode {
            corners: 8
            symbol: "shuffle"
            selected: Boolean(MusicPlayer.shuffled)
            enabled: MusicPlayer.queue.count > 1
            label: selected ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
            Accessible.checkable: true
            Accessible.checked: selected
            onClicked: MusicPlayer.toggleShuffle()
        }
        Mode {
            readonly property string mode: MusicPlayer.repeatMode || "off"
            corners: 8
            symbol: mode === "one" ? "repeat_one" : "repeat"
            selected: mode !== "off"
            label: mode === "one" ? Translation.tr("Repeat one song") : mode === "all" ? Translation.tr("Repeat queue") : Translation.tr("Repeat off")
            Accessible.checkable: true
            Accessible.checked: selected
            onClicked: MusicPlayer.cycleRepeat()
        }
        Mode {
            corners: [8, 26, 26, 8]
            symbol: root.np.volumeSymbol
            label: root.np.volumeLabel
            wheelVolume: true
            onClicked: MusicPlayer.toggleMute()
        }
    }

    NowPlayingErrorBar {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.progressY - 34 - height
        width: Math.min(560, root.width - root.side * 2)
    }
}
