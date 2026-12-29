pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Persistent player (§8.6), a floating pill with real adaptive layout:
// - Wide / comfortable widths: three centred zones
//     now playing (cover + title/artist + optional source link)
//     transport + wavy seek (centred on the bar)
//     like, queue, volume (+ inline slider when room), overflow menu, expand.
// - Narrow widths (or zoomed text / tight rail): compact single pill prioritizing
//     cover + title/artist + grouped transport (larger filled play/pause)
//     + direct queue access + secondary overflow menu + usable flat seek bar.
Rectangle {
    id: root

    property bool showVolume: true
    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)

    readonly property var cur: MusicPlayer.current
    readonly property var artistLinks: MusicNav.artistsOf(cur)
    readonly property string playingId: String(cur?.videoId || "")
    readonly property string playingSourceKind: playingId.length > 0
        ? MusicSources.sourceKindOf(playingId)
        : MusicSources.current
    readonly property bool sourceDiffers: playingId.length > 0
        && playingSourceKind !== MusicSources.current
    readonly property string playingSourceLabel: overflowMenu.playingSourceLabel

    readonly property real coverPad: Math.round((height - MusicStyle.playerBarCover) / 2)
    readonly property real endPad: Math.round((height - MusicStyle.playerEndButton) / 2)
    readonly property string volumeSymbol: {
        if (MusicPlayer.muted || MusicPlayer.volume <= 0.001) return "volume_off";
        if (MusicPlayer.volume < 0.5) return "volume_down";
        return "volume_up";
    }

    // Full 3-zone room calculations.
    readonly property real baseTransportWidth: MusicStyle.playerTransport * 2 + MusicStyle.playerEndButton
        + MusicStyle.gapTiny * 2 + MusicStyle.gapLarge + MusicStyle.playerTimeWidth * 2 + MusicStyle.gapSmall * 2
    readonly property real modesTransportWidth: MusicStyle.playerTransport * 4 + MusicStyle.playerEndButton
        + MusicStyle.gapTiny * 4 + MusicStyle.gapLarge + MusicStyle.playerTimeWidth * 2 + MusicStyle.gapSmall * 2
    readonly property real infoMin: root.coverPad + MusicStyle.playerBarCover + MusicStyle.gap + MusicStyle.playerInfoMinText
    readonly property real actionsCore: MusicStyle.playerTransport * (MusicMix.playback.active ? 4 : 3) + MusicStyle.playerEndButton
        + MusicStyle.gapTiny * (MusicMix.playback.active ? 4 : 3) + root.endPad
    readonly property real moreExtra: MusicStyle.playerTransport + MusicStyle.gapTiny
    readonly property real sliderExtra: MusicStyle.playerVolumeWidth + MusicStyle.gapSmall + MusicStyle.gapTiny

    function sideFor(slider: bool, withMore: bool): real {
        const right = root.actionsCore + (withMore ? root.moreExtra : 0) + (slider ? root.sliderExtra : 0);
        return Math.max(root.infoMin, right) + MusicStyle.playerZoneGap;
    }

    readonly property bool modesShown: !root.isCompact
        && !MusicMix.playback.active
        && root.width - root.sideFor(false, root.sourceDiffers) * 2 - root.modesTransportWidth >= MusicStyle.playerSeekFloor
    readonly property bool sliderShown: !root.isCompact
        && root.showVolume
        && root.width - root.sideFor(true, !root.modesShown || root.sourceDiffers) * 2 - root.transportWidth >= MusicStyle.playerSeekMinWidth
    readonly property bool moreShown: !root.modesShown || !root.sliderShown || root.sourceDiffers || !!root.cur
    readonly property real transportWidth: root.modesShown ? root.modesTransportWidth : root.baseTransportWidth
    readonly property real sideReserve: root.sideFor(root.sliderShown, root.moreShown)
    readonly property bool isCompact: root.width - root.sideFor(false, true) * 2 - root.baseTransportWidth < MusicStyle.playerSeekFloor

    // Compact mode is delegated to MusicPlayerBarCompact via Loader below.
    readonly property bool fullSourceShown: !root.isCompact
        && root.sourceDiffers
        && root.playingSourceLabel.length > 0
        && info.width >= 250

    // The seek grows only once the title has its preferred room; below that it gives
    // way down to its minimum before the title shrinks further.
    readonly property real sideComfort: Math.max(
        root.infoMin - MusicStyle.playerInfoMinText + MusicStyle.playerInfoPrefText,
        root.actionsCore + (root.moreShown ? root.moreExtra : 0) + (root.sliderShown ? root.sliderExtra : 0)
    ) + MusicStyle.playerZoneGap
    readonly property real seekWidth: Math.max(MusicStyle.playerSeekFloor, Math.min(MusicStyle.playerSeekPrefWidth,
        Math.max(root.width - root.sideComfort * 2 - root.transportWidth,
            Math.min(MusicStyle.playerSeekMinWidth, root.width - root.sideReserve * 2 - root.transportWidth))))

    implicitHeight: MusicStyle.playerBarHeight
    radius: height / 2
    color: MusicStyle.colFloatingSurface
    clip: true

    MusicPlayerOverflowMenu {
        id: overflowMenu
        track: root.cur
        showQueue: false
        showExpand: true
        showPrev: false
        showNext: false
        showLike: false
        showModes: !root.modesShown
        showVolume: !root.sliderShown
        showStop: true
        onExpandRequested: root.expandRequested()
    }

    // Opaque to the page underneath: clicks, hover and wheel stop here.
    // Right click opens the player menu (§8.6).
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                root.contextMenuRequested(mouse.x, mouse.y);
        }
    }

    // =========================================================================
    // FULL 3-ZONE LAYOUT
    // =========================================================================

    // 1 · Now playing. A click anywhere here opens Now playing.
    Item {
        id: info
        visible: !root.isCompact
        anchors.left: parent.left
        anchors.leftMargin: root.coverPad
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, center.x - MusicStyle.playerZoneGap - root.coverPad)
        height: MusicStyle.playerBarCover

        MouseArea {
            id: infoClickArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expandRequested()
        }

        RowLayout {
            anchors.fill: parent
            spacing: MusicStyle.gap

            MusicCover {
                Layout.alignment: Qt.AlignVCenter
                size: MusicStyle.playerBarCover
                radius: MusicStyle.playerBarCover / 2
                url: root.cur?.coverUrl ?? ""
                shape: MusicPlayer.isPlaying ? "Cookie12Sided" : ""
                fallbackBackground: MusicStyle.colLayer2
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.maximumWidth: MusicStyle.playerInfoMaxWidth
                Layout.alignment: Qt.AlignVCenter
                spacing: 0

                MusicText {
                    id: titleText
                    Layout.fillWidth: true
                    text: root.cur?.title ?? ""
                    textFormat: Text.PlainText
                    font.pixelSize: MusicStyle.textTitleRowSize
                    font.weight: MusicStyle.textTitleRowWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textTitleRowLineHeight
                    color: MusicStyle.colOnSurface
                    elide: Text.ElideRight
                }
                RowLayout {
                    id: artistRow
                    Layout.fillWidth: true
                    spacing: MusicStyle.gapSmall
                    MusicArtistLinks {
                        // Only up to its text. Never bound to the width of the row: that became the
                        // least the row could shrink to, and long names ran under the controls.
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.maximumWidth: implicitWidth
                        visible: hasLinks || fallbackText.length > 0
                        artists: root.artistLinks
                        fallbackText: MusicStore.subtitle(root.cur)
                        color: MusicStyle.colSubtext
                        hoverColor: MusicStyle.colPrimary
                        pixelSize: MusicStyle.textSmallSize
                        weight: MusicStyle.textSmallWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textSmallLineHeight
                    }
                    AbstractButton {
                        id: fullSourceChip
                        visible: root.fullSourceShown
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: 2
                        Layout.rightMargin: 4
                        Layout.maximumWidth: 148
                        padding: 0
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        activeFocusOnTab: visible
                        implicitWidth: fullSourceRow.implicitWidth + 20
                        implicitHeight: 20
                        Accessible.role: Accessible.Link
                        Accessible.name: Translation.tr("Open in %1").arg(root.playingSourceLabel)
                        onClicked: overflowMenu.openSource()
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: height / 2
                            color: fullSourceChip.down
                                ? MusicStyle.colPrimaryContainerActive
                                : fullSourceChip.hovered
                                    ? MusicStyle.colPrimaryContainerHover
                                    : MusicStyle.colPrimaryContainer
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation {
                                    duration: MusicStyle.motionFast.duration
                                    easing.type: MusicStyle.motionFast.type
                                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                }
                            }
                            MusicFocusRing {
                                active: fullSourceChip.visualFocus
                                radiusValue: height / 2
                            }
                        }
                        contentItem: Row {
                            id: fullSourceRow
                            anchors.centerIn: parent
                            spacing: 4
                            MusicIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                symbol: "open_in_new"
                                size: 11
                                color: MusicStyle.colOnPrimaryContainer
                            }
                            MusicText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, 108)
                                text: root.playingSourceLabel
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: MusicStyle.colOnPrimaryContainer
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
            Item { Layout.fillWidth: true }
        }

        MusicToolTip {
            requireOverlay: false
            text: (root.cur?.title ?? "") + (MusicStore.subtitle(root.cur) ? " · " + MusicStore.subtitle(root.cur) : "")
            extraVisibleCondition: infoClickArea.containsMouse && titleText.truncated
        }
    }

    // 2 · Transport and seek, centred on the bar.
    RowLayout {
        id: center
        visible: !root.isCompact
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 0

        RowLayout {
            id: transport
            // A press widens the button and narrows its neighbours by the same amount, so
            // the centred group keeps its width; corners never morph.
            readonly property real grow: MusicStyle.playerPressGrow
            spacing: MusicStyle.gapTiny
            MusicIconButton {
                id: barShuffle
                readonly property bool on: !!MusicPlayer.shuffled
                visible: root.modesShown
                symbol: "shuffle"
                label: on ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
                kind: "text-surface"
                pressedState: on
                size: MusicStyle.playerTransport
                iconPx: MusicStyle.iconNormal
                isEnabled: MusicPlayer.queue.count > 1
                Accessible.checkable: true
                Accessible.checked: on
                onClicked: MusicPlayer.toggleShuffle()
            }
            MusicIconButton {
                id: barPrev
                Layout.preferredWidth: MusicStyle.playerTransport + (barPrev.down ? transport.grow : barPlay.down ? -transport.grow / 2 : 0)
                Behavior on Layout.preferredWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionSmall.duration
                        easing.type: MusicStyle.motionSmall.type
                        easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
                    }
                }
                symbol: "skip_previous"
                label: Translation.tr("Previous")
                kind: "text-surface"
                size: MusicStyle.playerTransport
                iconPx: MusicStyle.iconLarge
                buttonRadiusPressed: buttonRadius
                isEnabled: MusicPlayer.canPrevious
                onClicked: MusicPlayer.previous()
            }
            MusicIconButton {
                id: barPlay
                Layout.preferredWidth: MusicStyle.playerEndButton + (barPlay.down ? transport.grow : barPrev.down || barNext.down ? -transport.grow : 0)
                Behavior on Layout.preferredWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionSmall.duration
                        easing.type: MusicStyle.motionSmall.type
                        easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
                    }
                }
                symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                kind: "filled"
                size: MusicStyle.playerEndButton
                iconPx: MusicStyle.iconXL
                buttonRadiusPressed: buttonRadius
                busy: MusicPlayer.isLoading
                onClicked: MusicPlayer.togglePlay()
            }
            MusicIconButton {
                id: barNext
                Layout.preferredWidth: MusicStyle.playerTransport + (barNext.down ? transport.grow : barPlay.down ? -transport.grow / 2 : 0)
                Behavior on Layout.preferredWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionSmall.duration
                        easing.type: MusicStyle.motionSmall.type
                        easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
                    }
                }
                symbol: "skip_next"
                label: Translation.tr("Next")
                kind: "text-surface"
                size: MusicStyle.playerTransport
                iconPx: MusicStyle.iconLarge
                buttonRadiusPressed: buttonRadius
                isEnabled: MusicPlayer.canNext
                onClicked: MusicPlayer.next()
            }
            MusicIconButton {
                id: barRepeat
                readonly property string mode: MusicPlayer.repeatMode || "off"
                visible: root.modesShown
                symbol: mode === "one" ? "repeat_one" : "repeat"
                label: mode === "one" ? Translation.tr("Repeat one song")
                    : mode === "all" ? Translation.tr("Repeat queue")
                    : Translation.tr("Repeat off")
                kind: "text-surface"
                pressedState: mode !== "off"
                size: MusicStyle.playerTransport
                iconPx: MusicStyle.iconNormal
                Accessible.checkable: true
                Accessible.checked: mode !== "off"
                onClicked: MusicPlayer.cycleRepeat()
            }
        }

        MusicText {
            Layout.leftMargin: MusicStyle.gapLarge
            Layout.preferredWidth: MusicStyle.playerTimeWidth
            horizontalAlignment: Text.AlignRight
            text: MusicStyle.formatTime(seekBar.displayMs)
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
            color: MusicStyle.colSubtext
        }
        MusicSeekBar {
            id: seekBar
            Layout.leftMargin: MusicStyle.gapSmall
            Layout.rightMargin: MusicStyle.gapSmall
            Layout.preferredWidth: root.seekWidth
            Layout.preferredHeight: MusicStyle.playerSeekHeight
            positionMs: MusicPlayer.positionMs
            durationMs: MusicPlayer.durationMs
            mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
            mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
            // Covered by a full-page Now Playing, its wave would redraw the window 60 times a second.
            playing: MusicPlayer.isPlaying && !(MusicStore.nowPlayingOpen && MusicStore.npFullPage)
            showHandle: true
            onSeeked: ms => MusicPlayer.seek(ms)
        }
        MusicText {
            Layout.preferredWidth: MusicStyle.playerTimeWidth
            horizontalAlignment: Text.AlignLeft
            text: MusicPlayer.durationMs > 0 ? MusicStyle.formatTime(MusicPlayer.durationMs) : "–:––"
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textLabelWeight
            font.features: MusicStyle.tabular
            color: MusicStyle.colSubtext
        }
    }

    // 3 · Like, queue, volume (inline slider, no popup), overflow menu and expand.
    RowLayout {
        id: actions
        visible: !root.isCompact
        anchors.right: parent.right
        anchors.rightMargin: root.endPad
        anchors.verticalCenter: parent.verticalCenter
        spacing: MusicStyle.gapTiny

        MusicIconButton {
            id: fullMixBtn
            visible: MusicMix.playback.active
            symbol: "join_inner"
            label: MusicMix.playback.inTransition
                ? Translation.tr("Mixing, %1%. Open live desk").arg(Math.round(MusicMix.playback.transitionProgress * 100))
                : Translation.tr("Mix on. Open live desk")
            kind: "text-surface"
            pressedState: MusicMix.playback.djDeckOpen
            size: MusicStyle.playerTransport
            iconPx: MusicStyle.iconNormal
            Accessible.checkable: true
            Accessible.checked: MusicMix.playback.djDeckOpen
            onClicked: MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen
        }

        MusicLikeButton {
            item: root.cur
            size: MusicStyle.playerTransport
            iconPx: MusicStyle.iconNormal
        }

        MusicIconButton {
            id: fullQueueBtn
            symbol: "queue_music"
            label: Translation.tr("Open queue")
            kind: "text-surface"
            size: MusicStyle.playerTransport
            iconPx: MusicStyle.iconNormal
            onClicked: overflowMenu.openQueue()
        }

        Item {
            implicitWidth: MusicStyle.playerTransport
            implicitHeight: MusicStyle.playerTransport
            MusicIconButton {
                anchors.fill: parent
                symbol: root.volumeSymbol
                label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                kind: "text-surface"
                size: MusicStyle.playerTransport
                iconPx: MusicStyle.iconNormal
                onClicked: MusicPlayer.toggleMute()
            }
            // The wheel over the icon changes the volume, also when the slider is hidden.
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => MusicPlayer.adjustVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
            }
        }
        StyledSlider {
            id: volumeSlider
            visible: root.sliderShown
            Layout.preferredWidth: MusicStyle.playerVolumeWidth
            Layout.rightMargin: MusicStyle.gapSmall
            configuration: StyledSlider.Configuration.XS
            highlightColor: MusicStyle.colPrimary
            trackColor: MusicStyle.colSecondaryContainer
            handleColor: MusicStyle.colPrimary
            dotColor: MusicStyle.colOnSecondaryContainer
            dotColorHighlighted: MusicStyle.colOnPrimary
            from: 0
            to: 1
            value: MusicPlayer.muted ? 0 : MusicPlayer.volume
            onMoved: MusicPlayer.setVolume(value)

            handle: Rectangle {
                implicitWidth: volumeSlider.handleWidth
                implicitHeight: volumeSlider.handleHeight
                x: volumeSlider.leftPadding + (volumeSlider.visualPosition * volumeSlider.effectiveDraggingWidth) - (width / 2)
                anchors.verticalCenter: parent?.verticalCenter
                radius: MusicStyle.pill(Math.max(width, height))
                color: volumeSlider.handleColor

                Behavior on implicitWidth {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                Behavior on implicitHeight {
                    enabled: MusicStyle.animate
                    NumberAnimation {
                        duration: MusicStyle.motionFast.duration
                        easing.type: MusicStyle.motionFast.type
                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                    }
                }

                MusicToolTip {
                    requireOverlay: false
                    extraVisibleCondition: volumeSlider.pressed
                    text: volumeSlider.tooltipContent
                    font.features: MusicStyle.tabular
                }
            }
        }

        MusicIconButton {
            id: fullMoreBtn
            visible: root.moreShown
            symbol: "more_vert"
            label: Translation.tr("More player actions")
            kind: "text-surface"
            size: MusicStyle.playerTransport
            iconPx: MusicStyle.iconNormal
            onClicked: overflowMenu.popupFrom(fullMoreBtn)
        }

        MusicIconButton {
            symbol: "expand_less"
            label: Translation.tr("Open Now playing")
            kind: "tonal"
            size: MusicStyle.playerEndButton
            iconPx: MusicStyle.iconLarge
            onClicked: root.expandRequested()
        }
    }

    // =========================================================================
    // LIVE MIXING OVERLAY (two-colour split with transport, %, expand)
    // =========================================================================
    MixBarOverlay {
        anchors.fill: parent
        z: 5
        visible: !root.isCompact && opacity > 0.01
        curTrack: root.cur
        cornerRadius: root.radius
        showTransport: true
        showArtists: true
        showPercent: true
        showExpand: true
        coverSize: MusicStyle.playerBarCover
        coverRadius: Math.round(MusicStyle.playerBarCover / 3)
        onExpandRequested: root.expandRequested()
    }

    // =========================================================================
    // ADAPTIVE COMPACT LAYOUT (reuses MusicPlayerBarCompact directly)
    // =========================================================================
    Loader {
        id: compactBarLoader
        anchors.fill: parent
        active: root.isCompact
        visible: active
        sourceComponent: MusicPlayerBarCompact {
            color: "transparent"
            radius: root.radius
            onExpandRequested: root.expandRequested()
            onContextMenuRequested: (xPos, yPos) => root.contextMenuRequested(xPos, yPos)
        }
    }
}
