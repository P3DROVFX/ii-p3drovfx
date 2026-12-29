pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell.Widgets
import qs.modules.common.widgets
import qs.services
import qs.music

// Clean Now Playing stage (Tocando agora — limpo):
// Top bar with panel toggle chips (Lyrics / Queue / Related) and menu button,
// centered Cookie12Sided cover surrounded by a soft glow and interactive 12-lobed
// progress ring, centered caption/title/artist+time, and connected bottom transport.
Item {
    id: root
    required property var np // MusicNowPlaying
    readonly property var cur: np.cur
    readonly property bool compactChips: width < 520

    readonly property NowPlayingTurn turn: np.turn

    // ── Top bar: Music/Video (when online) · Lyrics / Queue / Related chips · More ──
    RowLayout {
        id: topBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: MusicStyle.npCleanTopButton
        spacing: MusicStyle.gapSmall

        MusicSegmented {
            visible: !root.np.isSourceTrack && MusicSources.online && root.width >= 680
            items: [
                { id: "audio", label: Translation.tr("Music"), symbol: "music_note" },
                { id: "video", label: MusicPlayer.videoState === "loading" ? Translation.tr("Loading video") : Translation.tr("Video"), symbol: "smart_display" }
            ]
            selectedId: MusicPlayer.videoState === "off" ? "audio" : "video"
            onSelected: id => MusicPlayer.setVideo(id === "video")
        }

        MusicButton {
            objectName: "npCleanOpenSourceButton"
            visible: !root.np.sameSource && root.np.playingId.length > 0 && MusicNav.playingSourceLabel.length > 0
            kind: "tonal"
            size: MusicStyle.buttonHeightSmall
            symbol: "open_in_new"
            label: Translation.tr("Open in %1").arg(MusicNav.playingSourceLabel)
            tooltip: label
            onClicked: MusicNav.openPlayingSource()
        }

        Item { Layout.fillWidth: true }

        // The phone layout has these as tabs at the foot.
        Row {
            visible: !root.np.sheetMode
            spacing: MusicStyle.gapSmall
            MusicChip {
                readonly property bool active: root.np.shownTab === "lyrics"
                implicitHeight: MusicStyle.npCleanChipHeight
                selected: active
                symbol: active ? "check" : "lyrics"
                label: root.compactChips ? "" : Translation.tr("Lyrics")
                onClicked: root.np.showTab("lyrics")
            }
            MusicChip {
                readonly property bool active: root.np.shownTab === "queue"
                implicitHeight: MusicStyle.npCleanChipHeight
                selected: active
                symbol: active ? "check" : "queue_music"
                label: root.compactChips ? "" : Translation.tr("Queue")
                onClicked: root.np.showTab("queue")
            }
            MusicChip {
                readonly property bool active: root.np.shownTab === "related"
                implicitHeight: MusicStyle.npCleanChipHeight
                selected: active
                symbol: active ? "check" : "auto_awesome_motion"
                label: root.compactChips ? "" : Translation.tr("Related")
                onClicked: root.np.showTab("related")
            }
            MusicChip {
                visible: root.np.deskTab.length > 0
                implicitHeight: MusicStyle.npCleanChipHeight
                selected: root.np.deskOpen
                symbol: selected ? "check" : root.np.deskEntry.symbol
                label: root.compactChips ? "" : root.np.deskEntry.label
                onClicked: root.np.showTab(root.np.deskEntry.id)
            }
        }

        MusicIconButton {
            id: cleanMore
            symbol: "more_vert"
            label: Translation.tr("More options")
            kind: "tonal"
            size: MusicStyle.npCleanTopButton
            iconPx: MusicStyle.iconMedium
            onClicked: MusicStore.openMenu("player", root.cur, cleanMore, 0, 0)
        }
    }

    // ── Centerpiece: Cookie12Sided cover + glow + progress ring + metadata ──────
    // One for each of the two songs: they change sides whole, and in a mix they stand side by side.
    Item {
        id: centerArea
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: topBar.bottom
        anchors.bottom: bottomControls.top
        anchors.topMargin: 4
        anchors.bottomMargin: 8

        readonly property int ringSize: Math.round(Math.max(
            MusicStyle.npCleanRingMin,
            Math.min(MusicStyle.npCleanRingMax, width * 0.72, height - 134)
        ))
        readonly property int coverSize: Math.round(ringSize * MusicStyle.npCleanCoverRatio)

        Hero { id: heroOne; song: root.turn.one }
        Hero { id: heroTwo; song: root.turn.two }
        NowPlayingMixPill {
            np: root.np
            turn: root.turn
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - height
            room: parent.width / 2
        }
    }
    component Hero: NowPlayingTurnItem {
        id: hero
        turn: root.turn
        readonly property bool reach: root.np.sameSource && !coming
        readonly property string album: String(song.track?.albumName || (typeof song.track?.album === "string" ? song.track.album : "") || "")
        readonly property real textWidth: Math.max(captionText.width, cleanTitle.contentWidth, credits.width)
        width: Math.min(600, centerArea.width - 24)
        height: heroCol.height
        homeX: (centerArea.width - width) / 2
        homeY: (centerArea.height - height) / 2
        travel: Math.max(centerArea.ringSize, heroOne.textWidth, heroTwo.textWidth) * 1.08
        shrink: 0.28
        pairX: homeX + (coming ? 1 : -1) * centerArea.width * 0.25
        pairScale: Math.min(0.84, (centerArea.width / 2 - 20) / 1.09 / Math.max(1, centerArea.ringSize, textWidth))
        // Both rings start at the same height.
        pairY: (centerArea.height - Math.max(heroOne.height, heroTwo.height) * pairScale) / 2 - height * (1 - pairScale) / 2
        sway: 0.09
        Column {
            id: heroCol
            width: parent.width
            spacing: 0

            // Ring + glow + Cookie12Sided cover art
            Item {
                id: ringBox
                anchors.horizontalCenter: parent.horizontalCenter
                width: centerArea.ringSize
                height: centerArea.ringSize

                // Soft circular ambient halo from the cover behind the cookie.
                // Blurred in a small padded offscreen buffer (64 px circle inside 192 px
                // canvas, blurMax 64) then scaled up smoothly: equivalent to CSS blur(70px),
                // completely cloud-soft with zero square edges or recognizable cover detail.
                Item {
                    id: glowLayer
                    anchors.centerIn: parent
                    readonly property int buf: 192
                    width: buf
                    height: buf
                    scale: (centerArea.ringSize * 1.48) / buf
                    opacity: glowImg.status === Image.Ready ? 0.30 : 0
                    visible: opacity > 0
                    layer.enabled: visible
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blur: 1.0
                        blurMax: 64
                        saturation: 0.15
                    }
                    ClippingRectangle {
                        anchors.centerIn: parent
                        width: 72
                        height: 72
                        radius: 36
                        color: "transparent"
                        Image {
                            id: glowImg
                            anchors.fill: parent
                            source: MusicStyle.thumb(hero.song.track?.coverUrl || "", 120)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            sourceSize: Qt.size(72, 72)
                        }
                    }
                }

                MusicCover {
                    id: cleanArt
                    anchors.centerIn: parent
                    size: centerArea.coverSize
                    decodeSize: MusicStyle.npCleanRingMax * MusicStyle.npCleanCoverRatio
                    shape: "Cookie12Sided"
                    shapeRotation: 15
                    url: hero.song.coverUrl
                    fadeIn: true
                }

                NowPlayingCookieRing {
                    id: cookieRing
                    anchors.fill: parent
                    z: 2
                    positionMs: hero.song.ms
                    durationMs: hero.song.durationMs
                    mixStart: !hero.live ? -1 : root.np.mixStart
                    mixEnd: !hero.live ? -1 : root.np.mixEnd
                    onSeeked: ms => MusicPlayer.seek(ms)
                }
            }

            // Overline caption (album · tech info)
            Item {
                width: parent.width
                height: captionText.visible ? MusicStyle.npCleanCaptionTop : 12
            }
            MusicText {
                id: captionText
                readonly property bool linkEnabled: hero.reach && hero.album.length > 0
                readonly property bool linkActive: linkEnabled && (captionMouse.containsMouse || captionMouse.pressed || activeFocus)
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, parent.width)
                visible: text.length > 0
                text: root.np.captionOf(hero.song.track)
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                color: linkActive ? MusicStyle.colPrimary : MusicStyle.colSubtext
                opacity: linkEnabled && captionMouse.pressed ? 0.72 : 1.0
                font.pixelSize: MusicStyle.npCleanCaptionSize
                font.weight: Font.ExtraBold
                font.letterSpacing: MusicStyle.npCleanCaptionTracking
                font.capitalization: Font.AllUppercase
                lineHeightMode: Text.FixedHeight
                lineHeight: 16
                activeFocusOnTab: linkEnabled
                Accessible.role: linkEnabled ? Accessible.Link : Accessible.StaticText
                Accessible.name: text
                Keys.onReturnPressed: if (linkEnabled) MusicNav.openAlbum(hero.album, hero.song.track?.albumId || "")
                Keys.onSpacePressed: if (linkEnabled) MusicNav.openAlbum(hero.album, hero.song.track?.albumId || "")
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                MusicLinkUnderline {
                    id: captionUnderline
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    active: captionText.linkActive
                    activeOpacity: 0.85
                    lineWidth: Math.min(captionText.width, captionText.contentWidth > 0 ? captionText.contentWidth : captionText.width)
                    thickness: 1.5
                    color: captionText.color
                }
                MusicFocusRing {
                    target: captionText
                    radiusValue: MusicStyle.radiusTiny
                }
                MouseArea {
                    id: captionMouse
                    anchors.fill: parent
                    enabled: hero.reach && hero.album.length > 0
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MusicNav.openAlbum(hero.album, hero.song.track?.albumId || "")
                }
            }

            // Display title (60px, axesHero: wght 820, wdth 112, ROND 100, colOnSecondaryContainer)
            Item { width: 1; height: 4 }
            ReliefTitle {
                id: cleanTitle
                width: parent.width
                align: Text.AlignHCenter
                text: hero.song.track?.title || (hero.coming ? "" : Translation.tr("Nothing playing"))
                maxLines: 1
                maxSize: MusicStyle.npCleanTitleSize
                minSize: MusicStyle.npCleanTitleMin
                lineRatio: MusicStyle.npCleanTitleLine / MusicStyle.npCleanTitleSize
                family: MusicStyle.fontMain
                axes: MusicStyle.axesHero
                tracking: MusicStyle.npCleanTitleTracking / MusicStyle.npCleanTitleSize
                ink: MusicStyle.colOnSecondaryContainer
            }

            // Artist link + tabular time readout
            Item { width: 1; height: 6 }
            Row {
                id: credits
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                MusicArtistLinks {
                    id: artistLinks
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, hero.width - timeLabel.implicitWidth - 16)
                    visible: hasLinks || fallbackText.length > 0
                    artists: MusicNav.artistsOf(hero.song.track)
                    fallbackText: MusicStore.subtitle(hero.song.track)
                    color: MusicStyle.colPrimary
                    hoverColor: MusicStyle.colPrimary
                    pixelSize: MusicStyle.npCleanArtistSize
                    weight: MusicStyle.textTitleRowWeight
                    lineHeight: MusicStyle.npCleanArtistLine
                }
                MusicText {
                    id: timeLabel
                    anchors.verticalCenter: parent.verticalCenter
                    text: MusicStyle.formatTime(cookieRing.shownPositionMs) + " / " + MusicStyle.formatTime(hero.song.durationMs)
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.npCleanTimeSize
                    font.weight: Font.DemiBold
                    font.features: MusicStyle.tabular
                }
            }
        }
    }
    NowPlayingErrorBar {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: bottomControls.top
        anchors.bottomMargin: 8
        width: Math.min(parent.width, 460)
    }

    // ── Bottom controls: Like · [Prev | Play/Pause | Next] · Volume ─────────────
    Row {
        id: bottomControls
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: MusicStyle.npCleanControlsBottom
        spacing: MusicStyle.npCleanControlsGap

        // Like (52x52 circle, colLayer2 bg)
        MusicIconButton {
            id: cleanLike
            anchors.verticalCenter: parent.verticalCenter
            visible: !!root.np.playingId && root.np.sameSource && (root.np.isSourceTrack || MusicStore.caps.like)
            readonly property string likeSt: MusicStore.likeState(root.cur)
            readonly property bool liked: likeSt === "yes"
            isEnabled: !!root.cur?.videoId && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.cur.videoId))
            busy: likeSt === "pending"
            // A toggle: liked fills with primary and squares off.
            kind: liked ? "filled" : "layer"
            buttonRadius: liked ? Math.round(size * MusicStyle.npLikedRadius) : size / 2
            size: MusicStyle.npCleanSideBtn
            iconPx: MusicStyle.iconMedium
            symbol: "favorite"
            fillIcon: liked
            customIconColor: liked ? "transparent" : MusicStyle.colOnSurface
            Accessible.checkable: true
            Accessible.checked: liked
            label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
            onClicked: MusicStore.toggleLike(root.cur)
        }

        // Connected transport group (gap 4px): Prev (72x64) · Play (104x64) · Next (72x64)
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: MusicStyle.gapTiny

            // Previous: pill left, 12px right
            Rectangle {
                id: prevBtn
                width: MusicStyle.npCleanSkipWidth
                height: MusicStyle.npCleanTransportHeight
                topLeftRadius: height / 2
                bottomLeftRadius: height / 2
                topRightRadius: MusicStyle.npCleanSkipInnerRadius
                bottomRightRadius: MusicStyle.npCleanSkipInnerRadius
                opacity: MusicPlayer.canPrevious ? 1 : MusicStyle.disabledOpacity
                color: prevMouse.pressed ? MusicStyle.colSecondaryContainerActive
                    : prevMouse.containsMouse || activeFocus ? MusicStyle.colSecondaryContainerHover
                    : MusicStyle.colSecondaryContainer
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                activeFocusOnTab: MusicPlayer.canPrevious
                Keys.onReturnPressed: if (MusicPlayer.canPrevious) MusicPlayer.previous()
                Keys.onSpacePressed: if (MusicPlayer.canPrevious) MusicPlayer.previous()
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Previous")
                MusicFocusRing {
                    target: prevBtn
                    radiusValue: prevBtn.topLeftRadius
                }
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "skip_previous"
                    size: MusicStyle.npCleanSkipIcon
                    color: MusicStyle.colOnSecondaryContainer
                }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: MusicPlayer.canPrevious
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MusicPlayer.previous()
                }
            }

            // Play / Pause: 104x64, radius 22, filled colPrimary
            MusicIconButton {
                id: playBtn
                implicitWidth: MusicStyle.npCleanPlayWidth
                implicitHeight: MusicStyle.npCleanTransportHeight
                size: MusicStyle.npCleanTransportHeight
                buttonRadius: MusicStyle.npCleanPlayRadius
                buttonRadiusPressed: MusicStyle.radiusNormal
                kind: "filled"
                symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
                fillIcon: true
                busy: MusicPlayer.isLoading
                iconPx: MusicStyle.npCleanPlayIcon
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                onClicked: MusicPlayer.togglePlay()
            }

            // Next: 12px left, pill right
            Rectangle {
                id: nextBtn
                width: MusicStyle.npCleanSkipWidth
                height: MusicStyle.npCleanTransportHeight
                topLeftRadius: MusicStyle.npCleanSkipInnerRadius
                bottomLeftRadius: MusicStyle.npCleanSkipInnerRadius
                topRightRadius: height / 2
                bottomRightRadius: height / 2
                opacity: MusicPlayer.canNext ? 1 : MusicStyle.disabledOpacity
                color: nextMouse.pressed ? MusicStyle.colSecondaryContainerActive
                    : nextMouse.containsMouse || activeFocus ? MusicStyle.colSecondaryContainerHover
                    : MusicStyle.colSecondaryContainer
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                activeFocusOnTab: MusicPlayer.canNext
                Keys.onReturnPressed: if (MusicPlayer.canNext) MusicPlayer.next()
                Keys.onSpacePressed: if (MusicPlayer.canNext) MusicPlayer.next()
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Next")
                MusicFocusRing {
                    target: nextBtn
                    radiusValue: nextBtn.topRightRadius
                }
                MusicIcon {
                    anchors.centerIn: parent
                    symbol: "skip_next"
                    size: MusicStyle.npCleanSkipIcon
                    color: MusicStyle.colOnSecondaryContainer
                }
                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: MusicPlayer.canNext
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: MusicPlayer.next()
                }
            }
        }

        // Volume (52x52 circle, colLayer2 bg, click mutes, wheel adjusts)
        MusicIconButton {
            id: cleanVolume
            anchors.verticalCenter: parent.verticalCenter
            kind: "layer"
            size: MusicStyle.npCleanSideBtn
            iconPx: MusicStyle.iconMedium
            symbol: MusicPlayer.muted || MusicPlayer.volume <= 0.001 ? "volume_off"
                : MusicPlayer.volume < 0.5 ? "volume_down" : "volume_up"
            customIconColor: MusicStyle.colOnSurface
            label: Translation.tr("Volume: %1%").arg(Math.round((MusicPlayer.muted ? 0 : MusicPlayer.volume) * 100))
            onClicked: MusicPlayer.toggleMute()
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => MusicPlayer.adjustVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
            }
        }
    }
}
