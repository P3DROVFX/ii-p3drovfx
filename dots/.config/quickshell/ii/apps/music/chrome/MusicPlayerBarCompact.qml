import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Compact persistent player (M3 Expressive):
// Prioritizes cover and legible title/artist, groups Anterior / Play-Pause / Próxima
// with a larger filled central action, keeps the seek bar in its own bottom strip
// (no overlap with text or controls), and exposes queue + overflow menu actions.
Rectangle {
    id: root

    signal expandRequested()
    signal contextMenuRequested(real xPos, real yPos)

    readonly property var cur: MusicPlayer.current
    readonly property var artistLinks: MusicNav.artistsOf(root.cur)
    readonly property string timeStr: MusicPlayer.durationMs > 0
        ? (MusicStyle.formatTime(compactSeek.displayMs) + " / " + MusicStyle.formatTime(MusicPlayer.durationMs))
        : MusicStyle.formatTime(compactSeek.displayMs)
    readonly property string artistText: root.cur?.artistsText ?? ""
    readonly property string sourceLabel: MusicNav.playingSourceLabel ?? ""
    readonly property string fullInfoText: {
        const title = root.cur?.title ?? "";
        const sub = root.artistText;
        const parts = [];
        if (title) parts.push(title);
        if (sub) parts.push(sub);
        if (root.sourceLabel) parts.push(root.sourceLabel);
        return parts.join(" · ");
    }

    // Responsive layout thresholds (keeps 720x560 and narrow side-sheet widths legible).
    readonly property bool isTiny: root.width < 380
    readonly property bool showPrev: root.width >= 340
    readonly property bool showQueueButton: root.width >= 410
    readonly property bool showExpandButton: root.width >= 540
    readonly property bool showInlineTime: root.width >= 460
    readonly property bool showSourceChip: overflowMenu.sourceDiffers
        && overflowMenu.playingSourceLabel.length > 0
        && root.width >= 520

    readonly property int barPad: root.isTiny ? MusicStyle.gapSmall : MusicStyle.gap
    readonly property int coverSize: root.isTiny ? MusicStyle.trackCover : MusicStyle.listRowCover
    readonly property int ctlSize: root.isTiny ? 34 : MusicStyle.iconButtonSmall
    readonly property int playSize: root.isTiny ? MusicStyle.iconButtonMedium : MusicStyle.iconButtonLarge
    readonly property int auxSize: root.isTiny ? MusicStyle.iconButtonTiny : MusicStyle.iconButtonSmall
    readonly property int seekStripHeight: 10
    readonly property int seekBottomMargin: 4
    readonly property real seekInset: Math.max(24, Math.round(root.radius * 0.65))

    MusicPlayerOverflowMenu {
        id: overflowMenu
        track: root.cur
        showSource: true
        showQueue: true
        showExpand: true
        showPrev: !root.showPrev
        showNext: false
        showLike: true
        showModes: true
        showVolume: true
        showStop: true
        onExpandRequested: root.expandRequested()
    }

    implicitHeight: MusicStyle.playerBarHeight
    radius: MusicStyle.pill(MusicStyle.playerBarHeight)
    color: MusicStyle.colFloatingSurface
    clip: true

    // Opaque to the page underneath: clicks, hover and wheel stop here.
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

    // Main content row lives strictly above the seek strip so controls and text never collide.
    RowLayout {
        id: mainRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: compactSeek.top
        anchors.leftMargin: root.barPad
        anchors.rightMargin: root.barPad
        anchors.topMargin: MusicStyle.gapTiny
        anchors.bottomMargin: 2
        spacing: root.isTiny ? MusicStyle.gapTiny : MusicStyle.gapSmall

        // 1 · Prioritized cover + legible title / artist block.
        Item {
            id: infoZone
            Layout.fillWidth: true
            Layout.minimumWidth: 72
            Layout.preferredHeight: Math.max(root.coverSize, compactTitleCol.implicitHeight)
            Layout.alignment: Qt.AlignVCenter
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: root.fullInfoText.length > 0
                ? Translation.tr("Open Now playing: %1").arg(root.fullInfoText)
                : Translation.tr("Open Now playing")

            Keys.onSpacePressed: root.expandRequested()
            Keys.onReturnPressed: root.expandRequested()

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
                spacing: root.isTiny ? MusicStyle.gapSmall : MusicStyle.gap

                MusicCover {
                    Layout.alignment: Qt.AlignVCenter
                    size: root.coverSize
                    radius: root.coverSize / 2
                    url: root.cur?.coverUrl ?? ""
                    shape: MusicPlayer.isPlaying ? "Cookie12Sided" : ""
                    fallbackBackground: MusicStyle.colLayer2
                }

                Column {
                    id: compactTitleCol
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 1

                    MusicText {
                        id: titleText
                        width: parent.width
                        text: root.cur?.title ?? ""
                        textFormat: Text.PlainText
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.textTitleRowSize
                        font.weight: MusicStyle.textTitleRowWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textTitleRowLineHeight
                        color: MusicStyle.colOnSurface
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        id: compactArtistRow
                        width: parent.width
                        spacing: MusicStyle.gapSmall
                        MusicArtistLinks {
                            Layout.fillWidth: false
                            Layout.minimumWidth: 0
                            Layout.maximumWidth: Math.max(0, compactArtistRow.width - (sourceChip.visible
                                ? sourceChip.implicitWidth + compactArtistRow.spacing + sourceChip.Layout.leftMargin + sourceChip.Layout.rightMargin
                                : 0))
                            artists: (MusicMix.playback.active && MusicMix.playback.nextMixStartMs >= 0) ? [] : root.artistLinks
                            suffixText: (root.showInlineTime && root.artistLinks.length > 0) ? " · " + root.timeStr : ""
                            suffixTabular: true
                            fallbackText: MusicMix.playback.active && MusicMix.playback.nextMixStartMs >= 0
                                ? Translation.tr("Mix in %1").arg(MusicStyle.formatTime(Math.max(0, MusicMix.playback.nextMixStartMs - MusicPlayer.positionMs)))
                                : (root.showInlineTime
                                    ? (root.artistText.length > 0 ? root.artistText + " · " + root.timeStr : root.timeStr)
                                    : (root.artistText.length > 0 ? root.artistText : root.timeStr))
                            color: MusicStyle.colSubtext
                            hoverColor: MusicStyle.colPrimary
                            pixelSize: MusicStyle.textSmallSize
                            weight: MusicStyle.textSmallWeight
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textSmallLineHeight
                        }
                        AbstractButton {
                            id: sourceChip
                            visible: root.showSourceChip
                            Layout.alignment: Qt.AlignVCenter
                            Layout.leftMargin: 2
                            Layout.rightMargin: 4
                            Layout.maximumWidth: 124
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            activeFocusOnTab: visible
                            implicitWidth: sourceChipRow.implicitWidth + 16
                            implicitHeight: 19
                            Accessible.role: Accessible.Link
                            Accessible.name: Translation.tr("Open in %1").arg(overflowMenu.playingSourceLabel)
                            onClicked: overflowMenu.openSource()
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            background: Rectangle {
                                radius: height / 2
                                color: sourceChip.down
                                    ? MusicStyle.colPrimaryContainerActive
                                    : sourceChip.hovered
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
                                    active: sourceChip.visualFocus
                                    radiusValue: height / 2
                                }
                            }
                            contentItem: Row {
                                id: sourceChipRow
                                anchors.centerIn: parent
                                spacing: 3
                                MusicIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    symbol: "open_in_new"
                                    size: 10
                                    color: MusicStyle.colOnPrimaryContainer
                                }
                                MusicText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, 90)
                                    text: overflowMenu.playingSourceLabel
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                    color: MusicStyle.colOnPrimaryContainer
                                }
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }
                }
            }

            MusicFocusRing {
                target: infoZone
                radiusValue: MusicStyle.radiusNormal
            }

            Loader {
                anchors.fill: parent
                active: infoClickArea.containsMouse && titleText.truncated && root.fullInfoText.length > 0
                sourceComponent: MusicToolTip {
                    requireOverlay: false
                    text: root.fullInfoText
                }
            }
        }

        MusicIconButton {
            visible: MusicMix.playback.active
            Layout.alignment: Qt.AlignVCenter
            symbol: "join_inner"
            label: MusicMix.playback.inTransition
                ? Translation.tr("Mixing, %1%. Open live desk").arg(Math.round(MusicMix.playback.transitionProgress * 100))
                : Translation.tr("Mix on. Open live desk")
            kind: "text-surface"
            pressedState: MusicMix.playback.djDeckOpen
            size: root.ctlSize
            iconPx: MusicStyle.iconNormal
            Accessible.checkable: true
            Accessible.checked: MusicMix.playback.djDeckOpen
            onClicked: MusicMix.playback.djDeckOpen = !MusicMix.playback.djDeckOpen
        }

        // 2 · Grouped transport (Anterior · filled Play/Pause · Próxima).
        Rectangle {
            id: transportGroup
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: transportRow.implicitWidth + 6
            implicitHeight: root.playSize + 4
            radius: MusicStyle.pill(implicitHeight)
            color: MusicStyle.colLayer2

            RowLayout {
                id: transportRow
                anchors.centerIn: parent
                spacing: 2

                MusicIconButton {
                    id: prevBtn
                    visible: root.showPrev
                    symbol: "skip_previous"
                    label: Translation.tr("Previous")
                    kind: "text-surface"
                    size: root.ctlSize
                    iconPx: root.isTiny ? MusicStyle.iconNormal : MusicStyle.iconLarge
                    fillIcon: true
                    isEnabled: MusicPlayer.canPrevious
                    onClicked: MusicPlayer.previous()
                }

                MusicIconButton {
                    id: playBtn
                    symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                    label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    kind: "filled"
                    size: root.playSize
                    iconPx: root.isTiny ? MusicStyle.iconPlay : MusicStyle.iconXL
                    fillIcon: true
                    busy: MusicPlayer.isLoading
                    onClicked: MusicPlayer.togglePlay()
                }

                MusicIconButton {
                    id: nextBtn
                    symbol: "skip_next"
                    label: Translation.tr("Next")
                    kind: "text-surface"
                    size: root.ctlSize
                    iconPx: root.isTiny ? MusicStyle.iconNormal : MusicStyle.iconLarge
                    fillIcon: true
                    isEnabled: MusicPlayer.canNext
                    onClicked: MusicPlayer.next()
                }
            }
        }

        // 3 · Secondary actions: direct queue button, optional expand, and overflow menu (⋯).
        RowLayout {
            id: auxRow
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            MusicIconButton {
                id: queueBtn
                visible: root.showQueueButton
                symbol: "queue_music"
                label: Translation.tr("Open queue")
                kind: "text-surface"
                size: root.auxSize
                iconPx: MusicStyle.iconNormal
                onClicked: overflowMenu.openQueue()
            }

            MusicIconButton {
                id: expandBtn
                visible: root.showExpandButton
                symbol: "expand_less"
                label: Translation.tr("Open Now playing")
                kind: "text-surface"
                size: root.auxSize
                iconPx: MusicStyle.iconNormal
                onClicked: root.expandRequested()
            }

            MusicIconButton {
                id: moreBtn
                symbol: "more_horiz"
                label: Translation.tr("More options")
                kind: "tonal"
                size: root.auxSize
                iconPx: MusicStyle.iconNormal
                onClicked: overflowMenu.popupFrom(moreBtn)
            }
        }
    }

    // Dedicated bottom strip for accessible seek (inset inside pill radius, never overlaps text/controls).
    MusicSeekBar {
        id: compactSeek
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.seekInset
        anchors.rightMargin: root.seekInset
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.seekBottomMargin
        height: root.seekStripHeight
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
        curTrack: root.cur
        cornerRadius: root.radius
        showTransport: false
        showArtists: false
        showPercent: false
        showExpand: false
        coverSize: root.coverSize
        coverRadius: Math.round(root.coverSize / 3)
        onExpandRequested: root.expandRequested()
    }
}
