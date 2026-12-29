pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.functions
import qs.services
import qs.music

// Cover Now Playing, the stage beside the panel (Tocando agora — capa). The cover itself is
// the page's backdrop (MusicNowPlaying); here, over it: where it plays from and the
// Music/Video, lyrics, queue and menu buttons on glass at the top; at the foot the caption,
// the giant title with artist and like, the wavy seek and a grid of large controls —
// play spanning two rows, previous/next, playlist/radio/save, and the volume card.
Item {
    id: root
    required property var np      // MusicNowPlaying: track flags, panel toggles
    required property var pal     // NowPlayingPalette
    readonly property var cur: np.cur
    readonly property bool showVolume: width >= MusicStyle.npCoverVolumeMin
    readonly property bool showLabels: width >= MusicStyle.npCoverLabelsMin
    // Phone widths: Music/Video as icons, so the top row keeps its buttons on screen.
    readonly property bool compactTop: width < MusicStyle.npCoverCompactTop

    readonly property NowPlayingTurn turn: np.turn

    // ── Top: where it plays from · Music/Video · lyrics · queue · menu ───────
    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: MusicStyle.npCoverTop
        spacing: MusicStyle.npCoverGlassGap

        // Music/Video sits where the "Playing from" chip was: the header's subtitle
        // already names (and opens) the source.
        Row {
            visible: !root.np.isSourceTrack
            spacing: MusicStyle.npCoverSegGap
            NowPlayingCoverSegment {
                pal: root.pal
                first: true
                symbol: "music_note"
                label: root.compactTop ? "" : Translation.tr("Music")
                selected: MusicPlayer.videoState === "off"
                onActivated: MusicPlayer.setVideo(false)
            }
            NowPlayingCoverSegment {
                pal: root.pal
                symbol: "smart_display"
                label: root.compactTop ? "" : MusicPlayer.videoState === "loading" ? Translation.tr("Loading video") : Translation.tr("Video")
                selected: MusicPlayer.videoState !== "off"
                onActivated: MusicPlayer.setVideo(true)
            }
        }
        MusicButton {
            id: openSourceChip
            objectName: "npCoverOpenSourceButton"
            visible: !root.np.sameSource && root.np.playingId.length > 0 && MusicNav.playingSourceLabel.length > 0
            size: MusicStyle.npToolbarButton
            symbol: "open_in_new"
            label: Translation.tr("Open in %1").arg(MusicNav.playingSourceLabel)
            tooltip: label
            colBackground: root.pal.glass
            colBackgroundHover: Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.78)
            colBackgroundActive: ColorUtils.mix(Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.86), root.pal.ink, 0.88)
            colRipple: Qt.rgba(root.pal.ink.r, root.pal.ink.g, root.pal.ink.b, 0.2)
            customContentColor: root.pal.ink
            onClicked: MusicNav.openPlayingSource()
        }
        Item { Layout.fillWidth: true }
        NowPlayingCoverGlass {
            pal: root.pal
            readonly property bool on: !!MusicPlayer.shuffled
            symbol: "shuffle"
            label: on ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
            lit: on
            isEnabled: MusicPlayer.queue.count > 1
            Accessible.checkable: true
            Accessible.checked: on
            onClicked: MusicPlayer.toggleShuffle()
        }
        NowPlayingCoverGlass {
            pal: root.pal
            readonly property string mode: MusicPlayer.repeatMode || "off"
            symbol: mode === "one" ? "repeat_one" : "repeat"
            label: mode === "one" ? Translation.tr("Repeat one song")
                : mode === "all" ? Translation.tr("Repeat queue")
                : Translation.tr("Repeat off")
            lit: mode !== "off"
            Accessible.checkable: true
            Accessible.checked: mode !== "off"
            onClicked: MusicPlayer.cycleRepeat()
        }
        // The phone layout has the queue, lyrics and related as tabs at the foot.
        NowPlayingCoverGlass {
            pal: root.pal
            visible: !root.np.sheetMode
            symbol: "queue_music"
            label: Translation.tr("Queue")
            lit: root.np.shownTab !== ""
            onClicked: root.np.showTab(root.np.shownTab || "queue")
        }
        NowPlayingCoverGlass {
            pal: root.pal
            visible: !root.np.sheetMode && root.np.deskTab.length > 0
            symbol: root.np.deskEntry.symbol
            label: MusicMix.playback.active ? Translation.tr("Live desk") : root.np.deskEntry.label
            lit: root.np.deskOpen
            onClicked: root.np.showTab(root.np.deskEntry.id)
        }
        NowPlayingCoverGlass {
            pal: root.pal
            id: more
            symbol: "more_vert"
            label: Translation.tr("More options")
            onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
        }
    }

    // ── Foot: caption, title + artist + like, seek, controls ─────────────────
    // One name for each of the two songs, both standing on the artist line. In a mix they are
    // side by side, each under its half of the page.
    component Name: NowPlayingTurnItem {
        id: name
        turn: root.turn
        readonly property real half: names.width / 2 - 14
        width: names.width
        height: title.y + title.height + (artist.visible ? MusicStyle.gapSmall + artist.height : 0)
        homeY: names.height - height
        travel: Math.max(first.inkWidth, second.inkWidth) + 48
        readonly property real inkWidth: Math.max(title.contentWidth, artist.width, caption.visible ? Math.min(caption.implicitWidth, width) : 0)
        pairX: coming ? names.width / 2 + 14 : 0
        pairScale: Math.min(0.72, half / 1.08 / Math.max(1, title.contentWidth, artist.width, caption.shownWidth))
        sway: 0.08
        transformOrigin: Item.BottomLeft
        MusicText {
            id: caption
            readonly property real shownWidth: visible ? Math.min(implicitWidth, half) : 0
            readonly property real half: name.half / 0.72
            width: root.turn.paired ? Math.min(parent.width, half) : parent.width
            visible: text.length > 0
            text: root.np.captionOf(name.song.track).toLocaleUpperCase()
            elide: Text.ElideRight
            color: root.pal.sub
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: 2
        }
        ReliefTitle {
            id: title
            y: caption.visible ? caption.implicitHeight + 6 : 0
            width: parent.width
            text: name.song.track?.title || ""
            maxLines: 1
            maxSize: MusicStyle.npCoverTitle
            minSize: MusicStyle.npCoverTitleMin
            lineRatio: MusicStyle.npCoverTitleLine / MusicStyle.npCoverTitle
            family: MusicStyle.fontMain
            axes: MusicStyle.axesDisplay
            tracking: 0
            bearing: 0
            ink: root.pal.ink
        }
        MusicArtistLinks {
            id: artist
            y: title.y + title.height + MusicStyle.gapSmall
            width: Math.min(implicitWidth, parent.width)
            visible: hasLinks || fallbackText.length > 0
            artists: MusicNav.artistsOf(name.song.track)
            fallbackText: MusicStore.subtitle(name.song.track)
            color: root.pal.ink
            hoverColor: root.pal.ink
            pixelSize: MusicStyle.npCoverArtist
            weight: MusicStyle.dockTitleWeight
            lineHeight: MusicStyle.npCoverArtistLine
        }
    }
    NowPlayingMixPill {
        np: root.np
        turn: root.turn
        // On the front that crosses the page.
        x: Math.max(0, Math.min(root.width - width, root.width * (1 - root.turn.ease(-0.05, 1)) - width / 2))
        y: root.height * 0.3
        bg: root.pal.accent
        bgHover: root.pal.accent
        bgActive: root.pal.accent
        ink: root.pal.accentInk
    }

    ColumnLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: MusicStyle.npCoverPad
        anchors.bottomMargin: MusicStyle.npCoverPad
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapLarge
            Item {
                id: names
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBottom
                Layout.preferredHeight: Math.max(first.height, second.height)
                Name { id: first; song: root.turn.one }
                Name { id: second; song: root.turn.two }
            }
            MusicIconButton {
                visible: !!root.np.playingId && root.np.sameSource && (root.np.isSourceTrack || MusicStore.caps.like)
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 2
                readonly property bool liked: MusicStore.likeState(root.cur) === "yes"
                isEnabled: !!root.cur?.videoId && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.cur.videoId))
                symbol: "favorite"
                label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
                fillIcon: liked
                size: MusicStyle.npCoverLike
                iconPx: MusicStyle.dockPlayIcon
                // A toggle: liked fills with the accent (like play) and squares off; not
                // liked stays the tonal circle with the outlined heart.
                buttonRadius: liked ? Math.round(size * MusicStyle.npLikedRadius) : size / 2
                colBackground: liked ? root.pal.accent : root.pal.tonal
                colBackgroundHover: liked
                    ? ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.92)
                    : ColorUtils.mix(root.pal.tonal, root.pal.tonalInk, 0.92)
                colBackgroundActive: liked
                    ? ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.88)
                    : ColorUtils.mix(root.pal.tonal, root.pal.tonalInk, 0.88)
                colRipple: liked
                    ? Qt.rgba(root.pal.accentInk.r, root.pal.accentInk.g, root.pal.accentInk.b, 0.2)
                    : Qt.rgba(root.pal.tonalInk.r, root.pal.tonalInk.g, root.pal.tonalInk.b, 0.2)
                customIconColor: liked ? root.pal.accentInk : root.pal.tonalInk
                Accessible.checkable: true
                Accessible.checked: liked
                onClicked: MusicStore.toggleLike(root.cur)
            }
        }

        // Could not play: the reason and a way on.
        Rectangle {
            visible: MusicPlayer.state === "error"
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.gapLarge
            implicitHeight: errRow.implicitHeight + MusicStyle.gap * 2
            radius: MusicStyle.trackGroupRadius
            color: MusicStyle.colErrorContainer
            RowLayout {
                id: errRow
                anchors.fill: parent
                anchors.margins: MusicStyle.gap
                spacing: MusicStyle.gap
                MusicIcon {
                    symbol: "error"
                    size: MusicStyle.iconMedium
                    color: MusicStyle.colOnErrorContainer
                }
                MusicText {
                    Layout.fillWidth: true
                    text: [Translation.tr("Could not play %1").arg(root.cur?.title || ""), MusicPlayer.errorReason].filter(Boolean).join(" · ")
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textBodySize
                    font.weight: Font.DemiBold
                }
                MusicButton {
                    kind: "tonal"
                    label: Translation.tr("Try again")
                    onClicked: MusicPlayer.selectTrack(MusicPlayer.currentIndex)
                }
                MusicButton {
                    kind: "text"
                    label: Translation.tr("Skip")
                    onClicked: MusicPlayer.next()
                }
            }
        }

        // Seek: times either side of the wave.
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.npCoverBlockGap
            spacing: MusicStyle.gap + 2
            MusicText {
                Layout.preferredWidth: MusicStyle.npCoverTime
                horizontalAlignment: Text.AlignRight
                text: MusicStyle.formatTime(MusicPlayer.positionMs)
                color: root.pal.sub
                font.pixelSize: MusicStyle.textBodySize
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            MusicSeekBar {
                Layout.fillWidth: true
                Layout.preferredHeight: MusicStyle.npCoverWaveHeight
                positionMs: root.turn.ratio * MusicPlayer.durationMs
                gliding: root.turn.turning
                durationMs: MusicPlayer.durationMs
                mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
                mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
                playing: MusicPlayer.isPlaying
                strokeWidth: MusicStyle.npCoverWaveStroke
                wavelength: MusicStyle.npCoverWaveLength
                amplitude: MusicStyle.npCoverWaveAmp
                indicatorColor: root.pal.ink
                trackColor: root.pal.track
                showHandle: true
                handleWidth: MusicStyle.npCoverHandleW
                handleHeight: MusicStyle.npCoverWaveHeight
                onSeeked: ms => MusicPlayer.seek(ms)
            }
            MusicText {
                Layout.preferredWidth: MusicStyle.npCoverTime
                text: MusicStyle.formatTime(MusicPlayer.durationMs)
                color: root.pal.sub
                font.pixelSize: MusicStyle.textBodySize
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }

        // Controls: play over two rows · previous/next · playlist/radio/save · volume.
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: MusicStyle.npCoverBlockGap
            spacing: MusicStyle.npCoverGridGap

            MusicIconButton {
                id: coverPlay
                // Pressed, play takes width from the column of controls beside it.
                property real pressShift: down ? MusicStyle.npPressGrow : 0
                Behavior on pressShift {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionSmall.duration
                        easing.type: MusicStyle.motionSmall.type
                        easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
                    }
                }
                Layout.preferredWidth: MusicStyle.npCoverPlay + pressShift
                Layout.preferredHeight: MusicStyle.npCoverRow1 + MusicStyle.npCoverRow2 + MusicStyle.npCoverGridGap
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                fillIcon: true
                busy: MusicPlayer.isLoading
                iconPx: MusicStyle.npCoverPlayIcon
                buttonRadius: MusicStyle.npCoverPlayRadius
                buttonRadiusPressed: MusicStyle.npCoverBtnRadius
                colBackground: root.pal.accent
                colBackgroundHover: ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.92)
                colBackgroundActive: ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.88)
                colRipple: Qt.rgba(root.pal.accentInk.r, root.pal.accentInk.g, root.pal.accentInk.b, 0.2)
                customIconColor: root.pal.accentInk
                onClicked: MusicPlayer.togglePlay()
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.npCoverGridGap
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.npCoverGridGap
                    NowPlayingCoverButton {
                        pal: root.pal
                        size: MusicStyle.npCoverRow1
                        symbol: "skip_previous"
                        fillIcon: true
                        iconSize: MusicStyle.npCoverSkipIcon
                        tooltip: Translation.tr("Previous")
                        isEnabled: MusicPlayer.canPrevious
                        onClicked: MusicPlayer.previous()
                    }
                    NowPlayingCoverButton {
                        pal: root.pal
                        size: MusicStyle.npCoverRow1
                        symbol: "skip_next"
                        fillIcon: true
                        iconSize: MusicStyle.npCoverSkipIcon
                        tooltip: Translation.tr("Next")
                        isEnabled: MusicPlayer.canNext
                        onClicked: MusicPlayer.next()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.npCoverGridGap
                    NowPlayingCoverButton {
                        pal: root.pal
                        tonal: false
                        visible: !!root.np.playingId && root.np.sameSource && (root.np.isSourceTrack || MusicStore.signedIn) && root.cur?.type !== "episode" && !root.cur?.isEpisode
                        size: MusicStyle.npCoverRow2
                        symbol: "playlist_add"
                        label: root.showLabels ? Translation.tr("Playlist") : ""
                        tooltip: Translation.tr("Add to playlist")
                        onClicked: MusicStore.openSheet("addToPlaylist", { item: root.cur })
                    }
                    NowPlayingCoverButton {
                        pal: root.pal
                        tonal: false
                        visible: !!root.np.playingId && !root.np.isLocalTrack && (root.np.isServerTrack || MusicSources.online)
                        size: MusicStyle.npCoverRow2
                        symbol: "sensors"
                        label: root.showLabels ? Translation.tr("Radio") : ""
                        tooltip: Translation.tr("Start radio")
                        onClicked: {
                            MusicStore.nowPlayingOpen = false;
                            MusicStore.startRadio(root.cur);
                        }
                    }
                    NowPlayingCoverButton {
                        pal: root.pal
                        readonly property string st: MusicStore.songSavedState(root.cur?.videoId)
                        tonal: false
                        visible: !root.np.isSourceTrack && root.np.sameSource && MusicStore.caps.saveSong && MusicStore.signedIn && !!root.cur?.videoId
                        size: MusicStyle.npCoverRow2
                        symbol: st === "yes" ? "library_add_check" : "library_add"
                        fillIcon: st === "yes"
                        busy: st === "pending"
                        label: root.showLabels ? (st === "yes" ? Translation.tr("Saved") : Translation.tr("Save")) : ""
                        tooltip: st === "yes" ? Translation.tr("Saved in library") : Translation.tr("Save to library")
                        onClicked: MusicStore.toggleSongSaved(root.cur)
                    }
                }
            }

            // Volume: drag or wheel the bar; the icon mutes.
            Rectangle {
                id: volCard
                visible: root.showVolume
                Layout.preferredWidth: MusicStyle.npCoverVolume
                Layout.preferredHeight: MusicStyle.npCoverRow1 + MusicStyle.npCoverRow2 + MusicStyle.npCoverGridGap
                radius: MusicStyle.npCoverVolumeRadius
                color: root.pal.row
                readonly property real level: MusicPlayer.muted ? 0 : MusicPlayer.volume
                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    anchors.topMargin: 16
                    anchors.bottomMargin: 20
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: MusicStyle.gapSmall
                        MusicIcon {
                            id: volMuteIcon
                            symbol: MusicPlayer.muted || MusicPlayer.volume <= 0.001 ? "volume_off" : MusicPlayer.volume < 0.5 ? "volume_down" : "volume_up"
                            size: MusicStyle.iconMedium
                            color: volMuteHover.hovered || volMuteIcon.activeFocus ? root.pal.ink : root.pal.tonalInk
                            opacity: volMuteTap.pressed ? 0.65 : 1.0
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                            Keys.onReturnPressed: MusicPlayer.toggleMute()
                            Keys.onSpacePressed: MusicPlayer.toggleMute()
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            MusicFocusRing {
                                target: volMuteIcon
                                radiusValue: MusicStyle.radiusTiny
                                ringColor: root.pal.ink
                            }
                            HoverHandler { id: volMuteHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: volMuteTap; onTapped: MusicPlayer.toggleMute() }
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: Translation.tr("Volume")
                            elide: Text.ElideRight
                            color: root.pal.tonalInk
                            font.pixelSize: MusicStyle.textBodySize + 1
                            font.weight: Font.DemiBold
                        }
                        MusicText {
                            text: Math.round(volCard.level * 100) + "%"
                            color: root.pal.sub
                            font.pixelSize: MusicStyle.textBodySize
                            font.weight: MusicStyle.dockTitleWeight
                            font.features: { "tnum": 1 }
                        }
                    }
                    Item { Layout.fillHeight: true }
                    Rectangle {
                        id: volBar
                        readonly property real level: volCard.level
                        Layout.fillWidth: true
                        Layout.preferredHeight: MusicStyle.npCoverVolumeBar
                        radius: height / 2
                        color: root.pal.track
                        clip: true
                        Accessible.role: Accessible.Slider
                        Accessible.name: Translation.tr("Volume")
                        Rectangle {
                            width: Math.max(parent.height, parent.width * volBar.level)
                            height: parent.height
                            radius: parent.radius
                            color: root.pal.ink
                            opacity: volBar.level > 0 ? 1 : 0.35
                            Rectangle {
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 4
                                height: 16
                                radius: 2
                                color: root.pal.accentInk
                                opacity: volMouse.pressed ? 1.0 : volMouse.containsMouse ? 0.95 : 0.8
                                Behavior on opacity {
                                    enabled: MusicStyle.animate
                                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                                }
                            }
                        }
                        MouseArea {
                            id: volMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            function apply(x) { MusicPlayer.setVolume(Math.max(0, Math.min(1, x / width))); }
                            onPressed: mouse => apply(mouse.x)
                            onPositionChanged: mouse => { if (pressed) apply(mouse.x); }
                            onWheel: wheel => MusicPlayer.adjustVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
                        }
                    }
                }
            }
        }
    }
}
