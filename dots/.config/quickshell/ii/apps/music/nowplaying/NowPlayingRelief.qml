pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Relief Now Playing (Tocando agora — relevo): the page is a contour map in the theme colour
// that moves with the music, and the cover is the ground above a certain altitude, so its
// outline is a contour line. Lyrics, queue and related open at the right while the island
// slides aside and gets smaller. A change of song is a passage of the same page (ReliefTurn):
// the next cover rises on one side, the ink of its colours spreads over the map, the titles
// follow their covers. Measures are those of the 1280×800 prototype; the rest of the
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
        // cava takes most of a second to start: it is up while the song loads and stays a while
        // after a pause, or the first hits are over before it hears anything.
        active: MusicStyle.animate && root.shown && (root.going || listening.running)
    }
    Timer { id: listening; interval: 60000 }
    onGoingChanged: if (!root.going) listening.restart()
    ReliefOutput { id: output }
    property real dragRatio: -1
    readonly property bool endless: MusicPlayer.durationMs <= 0 && MusicPlayer.isPlaying
    readonly property real playedMs: root.dragRatio >= 0 ? root.dragRatio * MusicPlayer.durationMs : ticker.ms
    // The map, the wave and the marker share one beat of 30 frames a second, so a frame of the
    // window is drawn once for all of them. Nothing moves, nothing ticks.
    property real shownRatio: 0
    function takeRatio(): void {
        const to = MusicPlayer.durationMs > 0 ? Math.max(0, Math.min(1, root.playedMs / MusicPlayer.durationMs)) : 0;
        root.shownRatio = glide.running && root.dragRatio < 0 ? root.shownRatio + (to - root.shownRatio) * 0.18 : to;
    }
    // A new song: the marker travels to its place.
    Timer { id: glide; interval: 1000 }
    onCurChanged: if (turn.from.track && !turn.same(turn.from.track, root.cur) && MusicStyle.animate && root.shown) glide.restart()
    onPlayedMsChanged: if (!beat.running || root.dragRatio >= 0) root.takeRatio()
    Connections {
        target: MusicPlayer
        function onDurationMsChanged() { root.takeRatio(); }
    }
    Component.onCompleted: {
        MusicStyle.reliefTurn = turn;
        root.takeRatio();
    }
    Timer {
        id: beat
        interval: MusicStyle.reliefTick
        repeat: true
        running: MusicStyle.animate && root.shown
            && (root.going || terrain.settling || seek.settling || slide.running || lyricsSlide.running || turn.turning || glide.running)
        onRunningChanged: root.takeRatio()
        onTriggered: {
            if (turn.driven && turn.turning) turn.advance();
            terrain.step();
            seek.step();
            root.takeRatio();
        }
    }

    // ── Where the island goes ───────────────────────────────────────────────
    readonly property bool lyricsMode: root.mode === "lyrics"
    readonly property bool sidePanelMode: root.mode === "queue" || root.mode === "related"
    property real aside: root.sidePanelMode ? 1 : 0      // 0 title/lyrics → 1 queue/related panel open
    Behavior on aside {
        enabled: MusicStyle.animate && root.np.progress >= 1
        NumberAnimation { id: slide; duration: MusicStyle.reliefMove; easing.type: Easing.OutCubic }
    }
    property real lyricsProgress: root.lyricsMode ? 1 : 0
    Behavior on lyricsProgress {
        enabled: MusicStyle.animate && root.np.progress >= 1
        NumberAnimation { id: lyricsSlide; duration: MusicStyle.reliefMove; easing.type: Easing.OutCubic }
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

    // ── From one song to the next ───────────────────────────────────────────
    // Every place below is the page's own at both ends, so nothing moves when the songs change
    // places. In between, a mix sets the two songs side by side (`pair`).
    ReliefTurn {
        id: turn
        np: root.np
        shown: root.shown
        // A mix is slow: it moves with the map, which would be drawn twice as often on its own.
        driven: beat.running && paired && aim < 1
        onTicked: terrain.apply()
    }
    Component.onDestruction: if (MusicStyle.reliefTurn === turn) MusicStyle.reliefTurn = null
    function mix(a: real, b: real, t: real): real { return a + (b - a) * t; }
    readonly property real pair: turn.paired ? 1 - root.aside : 0
    readonly property real gather: turn.ease(0, 0.28)          // page → side by side
    readonly property real part: turn.ease(0.72, 1)            // side by side → page
    readonly property real sway: turn.ease(0.2, 0.85)          // the next one takes the room
    readonly property real mainX: root.between(root.peakX, root.asideX)
    readonly property real mainY: root.between(root.peakY, root.asideY)
    readonly property real mainR: root.between(root.peakR, root.asideR)
    readonly property real pairR: Math.min(root.peakR * 0.84, root.width * 0.17, root.room * 0.3)
    readonly property real pairY: root.roomTop + root.pairR * 1.04 + Math.max(0, (root.room - root.pairR * 2.1 - 140) / 2)
    // The song that leaves.
    readonly property real outX: root.mix(root.mainX - turn.direction * root.width * 0.16 * turn.ease(0, 0.75),
        root.mix(root.mainX, root.width * (0.27 - 0.03 * root.sway), turn.ease(0.05, 0.28)) - root.part * root.width * 0.1, root.pair)
    readonly property real outY: root.mix(root.mainY, root.mix(root.mainY, root.pairY, root.gather), root.pair)
    readonly property real outR: root.mix(root.mainR * (1 - 0.3 * turn.ease(0, 0.7)),
        root.mix(root.mainR, root.pairR * (1.06 - 0.24 * root.sway), root.gather) * (1 - 0.25 * root.part), root.pair)
    readonly property real outRise: root.mix(1 - turn.ease(0, 0.62), 1 - turn.ease(0.74, 0.95), root.pair)
    // The song that comes.
    readonly property real inX: root.mix(root.mainX + turn.direction * root.width * 0.26 * (1 - turn.ease(0.1, 1)),
        root.mix(root.width * (0.75 - 0.02 * root.sway) + (1 - root.gather) * root.width * 0.18, root.mainX, root.part), root.pair)
    readonly property real inY: root.mix(root.mainY, root.mix(root.pairY, root.mainY, root.part), root.pair)
    readonly property real inR: root.mix(root.mainR * (0.72 + 0.28 * turn.ease(0.1, 1)),
        root.mix(root.pairR * (0.8 + 0.28 * root.sway), root.mainR, root.part), root.pair)
    readonly property real inRise: turn.turning ? root.mix(turn.ease(0.14, 0.72), turn.ease(0.02, 0.26), root.pair) : 0
    readonly property vector4d calmHere: root.tiny && !root.sidePanelMode
        ? Qt.vector4d(root.width / 2, root.titleY + 80, root.width * 0.8, 180)
        : Qt.vector4d(root.between(root.titleWidth * 0.424, root.panelX + root.panelWidth * 0.52),
            root.between(root.titleY, (92 + root.panelBottom) / 2 - 11),
            root.between(root.titleWidth * 0.675, root.panelWidth * 0.776),
            root.between(root.mix(260, Math.max(280, root.room * 0.56), root.lyricsProgress), 370 + (root.height - 800) / 2))
    readonly property real beside: root.pair * root.gather * (1 - root.part)     // 1 while they are side by side

    ReliefMap {
        id: terrain
        anchors.fill: parent
        cover: turn.from.cover
        cover2: turn.to.cover
        baseColor: turn.from.base
        inkColor: turn.from.ink
        baseColor2: turn.to.base
        inkColor2: turn.to.ink
        loading: turn.from.fading || turn.to.fading
        spread: turn.spread
        origin: Qt.vector2d(turn.direction > 0 ? width : 0, 0)
        rise: root.outRise
        rise2: root.inRise
        peak2: Qt.vector2d(root.inX, root.inY)
        peakRadius2: root.inR
        focusRadius2: peakRadius2 * root.between(340 / 244, 262 / 184)
        playing: root.going
        levels: spectrum.levels
        bands: spectrum.bands
        heard: spectrum.heard
        ticking: beat.running
        peak: Qt.vector2d(root.outX, root.outY)
        peakRadius: root.outR
        footStart: root.foot - 260
        grain: root.grown
        focusRadius: peakRadius * root.between(340 / 244, 262 / 184)
        calm: Qt.vector4d(root.mix(root.calmHere.x, width / 2, root.beside), root.mix(root.calmHere.y, root.pairTop + 60, root.beside),
            root.mix(root.calmHere.z, width * 0.52, root.beside), root.mix(root.calmHere.w, 110, root.beside))
    }

    component Block: ReliefButton { map: terrain }

    // The cover opens its album.
    MouseArea {
        readonly property real r: terrain.peakRadius * 0.62
        x: terrain.peak.x - r
        y: terrain.peak.y - r
        width: r * 2
        height: r * 2
        enabled: !turn.turning && root.np.sameSource && String(root.cur?.albumId || "").length > 0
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
        y: 20
        symbol: "more_vert"
        iconPx: 24
        label: Translation.tr("More options")
        onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
    }

    // ── Title ───────────────────────────────────────────────────────────────
    // One name for each of the two songs. The words are set once, at their size on the page, and
    // only scaled beside each other, so no line breaks on the way.
    readonly property real pairTop: root.pairY + root.pairR * 1.2
    component Artist: MusicArtistLinks {
        required property ReliefSong song
        artists: MusicNav.artistsOf(song.track)
        fallbackText: MusicStore.subtitle(song.track)
        color: song.ink
        hoverColor: song.ink
        weight: MusicStyle.textTitleRowWeight
    }
    component Name: Item {
        id: page
        required property ReliefSong song
        readonly property bool coming: song !== turn.from
        readonly property real homeY: root.tiny ? root.titleY : Math.max(root.roomTop, root.titleY - height / 2)
        readonly property real wide: Math.max(title.contentWidth, artist.width)
        readonly property real small: Math.min(1, (root.width / 2 - root.side - 16) / Math.max(1, wide), 92 / Math.max(1, title.size),
            (root.progressY - 28 - root.pairTop) / Math.max(1, height))
        readonly property real smallX: {
            const half = wide * small / 2, least = root.side + (coming ? root.width / 2 - root.side + 8 : 0);
            return Math.max(least, Math.min(least + root.width / 2 - root.side - 8 - half * 2, (coming ? root.width * 0.73 : root.width * 0.27) - half));
        }
        // 1 under its cover. Down before the cover comes over, and up once it is out of the way.
        readonly property real there: coming ? 1 - turn.ease(0.72, 0.92) : turn.ease(0.04, 0.26)
        readonly property real below: coming ? 1 - turn.ease(0.8, 1) : turn.ease(0, 0.17)
        x: coming ? root.mix(root.side + turn.direction * root.width * 0.1 * (1 - turn.ease(0.2, 1)),
                root.mix(root.side, smallX + (1 - root.gather) * root.width * 0.1, there), root.pair)
            : root.mix(root.side - turn.direction * root.width * 0.08 * turn.ease(0, 0.5),
                root.mix(root.side, smallX, there) - turn.ease(0.62, 0.84) * 80, root.pair)
        y: root.mix(homeY, root.pairTop, below * root.pair)
        scale: root.mix(1, small, below * root.pair)
        transformOrigin: Item.TopLeft
        width: root.titleWidth
        height: 30 + title.implicitHeight
        // Hidden while inline lyrics replace the title, except during a paired mix transition
        // where both covers stand side by side and their titles appear underneath.
        readonly property real lyricsHide: Math.max(0, 1 - root.lyricsProgress * 2.2)
        readonly property real mixTitleGate: root.pair > 0
            ? (coming ? (turn.turning ? turn.ease(0.1, 0.3) * (1 - turn.ease(0.72, 0.9)) : 0)
                : turn.ease(0.04, 0.22) * (1 - turn.ease(0.62, 0.82)))
            : 0
        readonly property real normalOpacity: coming
            ? (turn.turning ? root.mix(turn.ease(0.32, 0.86), turn.ease(0.1, 0.3), root.pair) : 0)
            : root.mix(1 - turn.ease(0, 0.42), 1 - turn.ease(0.62, 0.82), root.pair)
        opacity: Math.max(0, 1 - root.aside * 2.4) * Math.max(normalOpacity * lyricsHide, mixTitleGate * root.lyricsProgress)
        visible: opacity > 0
        enabled: !turn.turning && root.lyricsProgress < 0.5
        Artist {
            id: artist
            song: page.song
            width: Math.min(implicitWidth, parent.width)
            pixelSize: root.tiny ? 18 : 22
            lineHeight: 28
        }
        ReliefTitle {
            id: title
            y: 30
            width: parent.width
            text: page.song.track?.title || (page.coming ? "" : Translation.tr("Nothing playing"))
            ink: page.song.ink
            // Two lines have to fit between the head and the progress.
            readonly property real space: root.tiny ? root.foot - 190 - root.titleY - 30 : root.room - 70
            maxSize: Math.max(24, Math.min(root.tiny ? 72 : root.narrow ? 120 : 172, Math.floor(space / 2 / lineRatio)))
            minSize: Math.min(maxSize, root.tiny ? 34 : root.narrow ? 64 : 96)
        }
    }
    component AsideName: Item {
        id: line
        required property ReliefSong song
        readonly property bool coming: song !== turn.from
        x: root.side + turn.direction * 60 * (coming ? 1 - turn.ease(0.2, 1) : -turn.ease(0, 0.5))
        y: root.nameY
        width: root.narrow ? root.width - root.side * 2 : Math.max(200, root.panelX - root.side * 2)
        opacity: Math.max(0, (root.aside - 0.45) / 0.55) * (coming ? (turn.turning ? turn.ease(0.32, 0.86) : 0) : 1 - turn.ease(0, 0.42))
        visible: opacity > 0
        enabled: !turn.turning
        ReliefTitle {
            id: name
            width: parent.width
            text: line.song.track?.title || (line.coming ? "" : Translation.tr("Nothing playing"))
            ink: line.song.ink
            maxLines: 1
            maxSize: root.narrow ? 32 : 72
            minSize: root.narrow ? 24 : 44
            lineRatio: 74 / 72
        }
        Artist {
            song: line.song
            y: name.implicitHeight
            width: Math.min(implicitWidth, parent.width)
            pixelSize: root.narrow ? 16 : 19
            lineHeight: root.narrow ? 22 : 26
        }
    }
    Name { song: turn.one }
    Name { song: turn.two }
    AsideName { song: turn.one }
    AsideName { song: turn.two }

    // ── Inline Lyrics (replaces the title directly over the topography) ─────
    // Smoothly yields during song transitions: fades/drifts out with the leaving song on skip,
    // and clears while two covers stand side-by-side in a mix so the covers never collide with lyrics.
    Item {
        id: inlineLyrics
        readonly property real skipFade: turn.turning && !turn.paired
            ? Math.max(1 - turn.ease(0, 0.38), turn.ease(0.58, 1))
            : 1
        readonly property real skipShift: turn.turning && !turn.paired
            ? (turn.ease(0, 0.45) < 0.99
                ? -turn.direction * 36 * turn.ease(0, 0.45)
                : turn.direction * 36 * (1 - turn.ease(0.52, 1)))
            : 0
        readonly property real mixFade: root.pair > 0
            ? Math.max(1 - turn.ease(0, 0.22), turn.ease(0.76, 0.98))
            : 1
        readonly property real enterShift: (1 - root.lyricsProgress) * 18
        x: root.side + skipShift
        y: (root.tiny ? root.titleY - 4 : root.roomTop + 8) + enterShift
        width: root.titleWidth
        height: Math.max(80, root.progressY - (root.tiny ? 28 : 34) - (root.tiny ? root.titleY - 4 : root.roomTop + 8))
        opacity: root.lyricsProgress * Math.max(0, 1 - root.aside * 2.4) * skipFade * mixFade
        visible: opacity > 0
        enabled: root.lyricsMode && !turn.turning

        Loader {
            anchors.fill: parent
            active: root.lyricsMode || root.lyricsProgress > 0
            sourceComponent: ReliefLyrics {
                clock: ticker
                map: terrain
                coming: turn.paired && !turn.toPlays && turn.p > 0.5 ? turn.to.track : null
                pageOrigin: Qt.point(inlineLyrics.x, inlineLyrics.y)
            }
        }
    }

    // How they are being mixed, between the two covers; opens the desk.
    Block {
        id: how
        readonly property real gap: root.inX - root.inR * 0.85 - (root.outX + root.outR * 0.85)
        x: (root.inX - root.inR * 0.85 + root.outX + root.outR * 0.85 - width) / 2
        y: root.pairY - height / 2
        opacity: root.pair * turn.ease(0.16, 0.3) * (1 - turn.ease(0.68, 0.78))
        visible: opacity > 0 && root.np.deskTab.length > 0
        symbol: "instant_mix"
        iconPx: 20
        pad: 18
        text: gap > 190 ? root.np.mixPreset : ""
        label: Translation.tr("Mixing") + (root.np.mixPreset ? ": " + root.np.mixPreset : "")
        onClicked: root.np.showTab("desk")
    }

    // ── Panels (Queue / Related) ────────────────────────────────────────────
    // The last panel stays while it leaves. Check `root.mode` directly inside onModeChanged
    // (derived `sidePanelMode` may not have re-evaluated yet when the signal fires).
    property string panel: (root.mode === "queue" || root.mode === "related") ? root.mode : ""
    onModeChanged: if (root.mode === "queue" || root.mode === "related") root.panel = root.mode
    Item {
        id: panels
        readonly property real enter: (1 - root.aside) * 24
        x: root.panelX + enter
        y: 92
        width: root.panelWidth
        height: root.panelBottom - y
        opacity: root.aside
        visible: opacity > 0
        enabled: root.sidePanelMode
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
        mixStart: turn.turning ? -1 : root.np.mixStart
        mixEnd: turn.turning ? -1 : root.np.mixEnd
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
