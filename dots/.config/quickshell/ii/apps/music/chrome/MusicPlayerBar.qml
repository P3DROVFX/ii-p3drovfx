import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Persistent player (§8.6), a floating pill in three zones:
//   now playing (cover + title/artist) · transport + seek, centred on the bar · like, volume, expand.
// Both ends hold a circle concentric with the pill's rounded end: the cover (a circle,
// the cookie while playing) and the expand button. Every control in a zone shares one
// size, and the centre zone is centred on the bar, not on the leftover space.
Rectangle {
    id: root

    property bool showVolume: true
    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)

    readonly property var cur: MusicPlayer.current
    readonly property var artistLinks: MusicNav.artistsOf(cur)
    readonly property real coverPad: Math.round((height - MusicStyle.playerBarCover) / 2)
    readonly property real endPad: Math.round((height - MusicStyle.playerEndButton) / 2)
    readonly property string volumeSymbol: {
        if (MusicPlayer.muted || MusicPlayer.volume <= 0.001) return "volume_off";
        if (MusicPlayer.volume < 0.5) return "volume_down";
        return "volume_up";
    }
    // Room each side zone needs, so the centre can be centred on the bar without
    // touching them. The volume slider is the first thing to go when the bar is short.
    readonly property real transportWidth: transport.implicitWidth + MusicStyle.gapLarge
        + MusicStyle.playerTimeWidth * 2 + MusicStyle.gapSmall * 2
    readonly property real infoMin: root.coverPad + MusicStyle.playerBarCover + MusicStyle.gap + MusicStyle.playerInfoMinText
    readonly property real actionsCore: MusicStyle.playerTransport * 2 + MusicStyle.playerEndButton + MusicStyle.gapTiny * 2 + root.endPad
    readonly property real sliderExtra: MusicStyle.playerVolumeWidth + MusicStyle.gapSmall + MusicStyle.gapTiny
    function sideFor(slider: bool): real {
        return Math.max(root.infoMin, root.actionsCore + (slider ? root.sliderExtra : 0)) + MusicStyle.playerZoneGap;
    }
    readonly property bool sliderShown: root.showVolume
        && root.width - root.sideFor(true) * 2 - root.transportWidth >= MusicStyle.playerSeekMinWidth
    readonly property real sideReserve: root.sideFor(root.sliderShown)
    // The seek grows only once the title has its preferred room; below that it gives
    // way down to its minimum before the title shrinks further.
    readonly property real sideComfort: Math.max(root.infoMin - MusicStyle.playerInfoMinText + MusicStyle.playerInfoPrefText,
        root.actionsCore + (root.sliderShown ? root.sliderExtra : 0)) + MusicStyle.playerZoneGap
    readonly property real seekWidth: Math.max(MusicStyle.playerSeekFloor, Math.min(MusicStyle.playerSeekPrefWidth,
        Math.max(root.width - root.sideComfort * 2 - root.transportWidth,
            Math.min(MusicStyle.playerSeekMinWidth, root.width - root.sideReserve * 2 - root.transportWidth))))

    implicitHeight: MusicStyle.playerBarHeight
    radius: height / 2
    color: MusicStyle.colFloatingSurface

    // Opaque to the page underneath: clicks, hover and wheel stop here.
    // Right click opens the player menu (§8.6).
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
        onClicked: mouse => { if (mouse.button === Qt.RightButton) root.contextMenuRequested(mouse.x, mouse.y); }
    }

    // 1 · Now playing. A click anywhere here opens Now playing.
    Item {
        id: info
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
                MusicArtistLinks {
                    Layout.fillWidth: true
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
            }
            Item { Layout.fillWidth: true }
        }

        StyledToolTip {
            requireOverlay: false
            text: (root.cur?.title ?? "") + (MusicStore.subtitle(root.cur) ? " · " + MusicStore.subtitle(root.cur) : "")
            extraVisibleCondition: infoClickArea.containsMouse && titleText.truncated
        }
    }

    // 2 · Transport and seek, centred on the bar.
    RowLayout {
        id: center
        anchors.centerIn: parent
        spacing: 0

        RowLayout {
            id: transport
            // A press widens the button and narrows its neighbours by the same amount, so
            // the centred group keeps its width; corners never morph.
            readonly property real grow: MusicStyle.playerPressGrow
            spacing: MusicStyle.gapTiny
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
            playing: MusicPlayer.isPlaying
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

    // 3 · Like, volume (inline slider, no popup) and expand.
    RowLayout {
        id: actions
        anchors.right: parent.right
        anchors.rightMargin: root.endPad
        anchors.verticalCenter: parent.verticalCenter
        spacing: MusicStyle.gapTiny

        MusicLikeButton {
            item: root.cur
            size: MusicStyle.playerTransport
            iconPx: MusicStyle.iconNormal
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
            visible: root.sliderShown
            Layout.preferredWidth: MusicStyle.playerVolumeWidth
            Layout.rightMargin: MusicStyle.gapSmall
            configuration: StyledSlider.Configuration.XS
            from: 0
            to: 1
            value: MusicPlayer.muted ? 0 : MusicPlayer.volume
            onMoved: MusicPlayer.setVolume(value)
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
}
