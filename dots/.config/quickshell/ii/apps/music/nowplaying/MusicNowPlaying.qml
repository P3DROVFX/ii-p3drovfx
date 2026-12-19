pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 18 Tocando agora (§9.18): covers rail and content (not the window header), slides up.
// Closing keeps the page underneath, its scroll and the queue. Independent of homeStyle.
Rectangle {
    id: root
    property bool open: MusicStore.nowPlayingOpen
    property string tab: MusicStore.nowPlayingTab   // queue | lyrics | related | "" (panel closed)
    readonly property bool wide: width >= MusicStyle.npWide
    readonly property bool single: width < MusicStyle.npNarrow
    readonly property bool panelOverlay: !wide
    property bool overlayOpen: false
    property int shapeIndex: 0
    onCurChanged: if (open) MusicStore.loadSongSaved(cur?.videoId || "")
    onOpenChanged: if (open) MusicStore.loadSongSaved(cur?.videoId || "")
    readonly property var cur: MusicPlayer.current
    readonly property var nextTrack: MusicPlayer.currentIndex + 1 < MusicPlayer.queue.count ? MusicPlayer.queue.get(MusicPlayer.currentIndex + 1) : null

    color: MusicStyle.colBackground
    visible: open || slide.running
    opacity: open ? 1 : 0
    focus: open
    transform: Translate {
        y: root.open ? 0 : root.height / 4
        Behavior on y {
            enabled: MusicStyle.animate
            NumberAnimation {
                id: slide
                duration: MusicStyle.motion.duration
                easing.type: MusicStyle.motion.type
                easing.bezierCurve: MusicStyle.motion.bezierCurve
            }
        }
    }
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation { duration: MusicStyle.motionFast.duration }
    }
    // Swallow pointer events for the page underneath.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onWheel: wheel => wheel.accepted = true
    }
    Keys.onEscapePressed: {
        if (overlayOpen) overlayOpen = false;
        else MusicStore.nowPlayingOpen = false;
    }

    function showTab(t) {
        if (panelOverlay) {
            if (overlayOpen && MusicStore.nowPlayingTab === t) overlayOpen = false;
            else {
                MusicStore.nowPlayingTab = t;
                overlayOpen = true;
            }
            return;
        }
        MusicStore.nowPlayingTab = MusicStore.nowPlayingTab === t ? "" : t;
    }

    // Player (65 %) and side panel (35 %) side by side when wide; the panel overlays below that.
    readonly property bool inlinePanel: !root.panelOverlay && MusicStore.nowPlayingTab !== ""
    readonly property real panelWidth: Math.max(MusicStyle.npPanelMinWidth,
        Math.round((root.width - MusicStyle.windowPadding * 2 - MusicStyle.npColumnGap) * MusicStyle.npPanelRatio))
    // Which panel tab is on screen (inline or overlaid), for the toggles in the actions row.
    readonly property string shownTab: (root.inlinePanel || (root.panelOverlay && root.overlayOpen)) ? (MusicStore.nowPlayingTab || "queue") : ""

    RowLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.windowPadding
        spacing: MusicStyle.npColumnGap

        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property int artSize: root.single ? MusicStyle.npArtNarrow
                : Math.round(Math.max(MusicStyle.npArtNarrow, Math.min(MusicStyle.npArtWidth, stage.width * 0.4)))

        // Centred block: with the panel closed the controls keep a readable width.
        GridLayout {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.single ? parent.width : Math.min(parent.width, stage.artSize + MusicStyle.npColumnGap + MusicStyle.npMetaMaxWidth)
            columns: root.single ? 1 : 2
            columnSpacing: MusicStyle.npColumnGap
            rowSpacing: MusicStyle.gapLarge

            // 1 · Art, the Music/Video switch and (when the queue is not on screen) what comes next.
            ColumnLayout {
                Layout.alignment: Qt.AlignCenter
                Layout.preferredWidth: stage.artSize
                Layout.fillWidth: false
                spacing: MusicStyle.gapLarge
                MusicCover {
                    id: art
                    Layout.alignment: Qt.AlignHCenter
                    size: stage.artSize
                    shape: MusicStyle.npArtShapes[root.shapeIndex % MusicStyle.npArtShapes.length]
                    url: root.cur?.coverUrl || ""
                    // The outline turns once per 60 s; paused keeps the angle. A click morphs to the next shape.
                    spinning: root.open && MusicStyle.animate && hasImage
                    spinPaused: !MusicPlayer.isPlaying
                    Accessible.role: Accessible.Button
                    Accessible.name: Translation.tr("Change cover shape")
                    TapHandler { onTapped: root.shapeIndex++ }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
                MusicSegmented {
                    Layout.alignment: Qt.AlignHCenter
                    items: [
                        { id: "audio", label: Translation.tr("Music"), symbol: "music_note" },
                        { id: "video", label: MusicPlayer.videoState === "loading" ? Translation.tr("Loading video") : Translation.tr("Video"), symbol: "smart_display" }
                    ]
                    selectedId: MusicPlayer.videoState === "off" ? "audio" : "video"
                    onSelected: id => MusicPlayer.setVideo(id === "video")
                }
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: stage.artSize
                    visible: !!root.nextTrack && root.shownTab !== "queue"
                    implicitHeight: MusicStyle.npNextPill
                    implicitWidth: nextRow.implicitWidth + MusicStyle.npNextPadLeft + MusicStyle.npNextPadRight
                    radius: height / 2
                    color: MusicStyle.colLayer1
                    TapHandler { onTapped: root.showTab("queue") }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    RowLayout {
                        id: nextRow
                        anchors.fill: parent
                        anchors.leftMargin: MusicStyle.npNextPadLeft
                        anchors.rightMargin: MusicStyle.npNextPadRight
                        spacing: MusicStyle.gap
                        MusicCover {
                            size: MusicStyle.npNextCover
                            radius: MusicStyle.npNextCover / 2
                            url: root.nextTrack?.coverUrl || ""
                        }
                        MusicText {
                            text: Translation.tr("Up next")
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textBodySize
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: [root.nextTrack?.title || ""].concat(root.nextTrack?.artistsText ? [root.nextTrack.artistsText] : []).join(" · ")
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textBodySize
                            font.weight: MusicStyle.textCardTitleWeight
                        }
                    }
                }
            }

            // 2 · Metadata and controls
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.gap
                MusicText {
                    visible: text.length > 0
                    text: root.cur?.album || ""
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.heroCaptionSize
                    font.weight: MusicStyle.textCaptionWeight
                    font.letterSpacing: MusicStyle.heroCaptionTracking
                    font.capitalization: Font.AllUppercase
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.cur?.title || Translation.tr("Nothing playing")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Math.round(font.pixelSize * MusicStyle.heroMinFit)
                    axes: MusicStyle.axesNowPlaying
                    color: MusicStyle.colPrimary
                    font.pixelSize: root.wide ? MusicStyle.npTitleWide : MusicStyle.npTitleCompact
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: MusicStyle.npTitleLineRatio
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gap
                    Repeater {
                        model: ((root.cur?.artists || []).some(n => n) ? root.cur.artists.filter(n => n) : [MusicStore.subtitle(root.cur)].filter(x => x)).map((n, i) => ({ name: n, id: (root.cur?.artistIds || [])[i] || "" }))
                        MusicText {
                            required property var modelData
                            text: modelData.name
                            color: MusicStyle.colPrimary
                            font.pixelSize: MusicStyle.npArtistsSize
                            font.weight: MusicStyle.textSectionWeight
                            font.letterSpacing: MusicStyle.npArtistsTracking
                            font.capitalization: Font.AllUppercase
                            font.underline: artistHover.hovered && !!modelData.id
                            HoverHandler {
                                id: artistHover
                                enabled: !!parent.modelData.id
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                enabled: !!parent.modelData.id
                                onTapped: {
                                    MusicStore.nowPlayingOpen = false;
                                    MusicNav.go("artist", { id: parent.modelData.id, title: parent.modelData.name });
                                }
                            }
                        }
                    }
                }
                // Playback failure banner (er) inside column 2.
                Rectangle {
                    Layout.fillWidth: true
                    visible: MusicPlayer.state === "error"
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
                            text: Translation.tr("Could not play %1").arg(root.cur?.title || "")
                            wrapMode: Text.Wrap
                            color: MusicStyle.colOnErrorContainer
                            font.pixelSize: MusicStyle.textBodySize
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
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.npControlsTop
                    spacing: MusicStyle.gap
                    MusicButton {
                        Layout.fillWidth: true
                        stretch: true
                        kind: "filled"
                        size: MusicStyle.npControl
                        iconSize: MusicStyle.npPlayIcon
                        symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                        label: (MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")).toLocaleUpperCase()
                        busy: MusicPlayer.isLoading
                        labelWeight: MusicStyle.textCardTitleWeight
                        onClicked: MusicPlayer.togglePlay()
                    }
                    MusicIconButton {
                        symbol: "skip_next"
                        label: Translation.tr("Next")
                        kind: "tonal"
                        size: MusicStyle.npControl
                        iconPx: MusicStyle.npPlayIcon
                        isEnabled: MusicPlayer.canNext
                        onClicked: MusicPlayer.next()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gap
                    MusicIconButton {
                        symbol: "skip_previous"
                        label: Translation.tr("Previous")
                        kind: "tonal"
                        size: MusicStyle.npControl
                        iconPx: MusicStyle.npPlayIcon
                        isEnabled: MusicPlayer.canPrevious
                        onClicked: MusicPlayer.previous()
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicSeekBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: MusicStyle.npSeekHeight
                            positionMs: MusicPlayer.positionMs
                            durationMs: MusicPlayer.durationMs
                            playing: MusicPlayer.isPlaying
                            onSeeked: ms => MusicPlayer.seek(ms)
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            MusicText {
                                text: MusicStyle.formatTime(MusicPlayer.positionMs)
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            Item { Layout.fillWidth: true }
                            MusicText {
                                text: MusicStyle.formatTime(MusicPlayer.durationMs)
                                color: MusicStyle.colSubtext
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: MusicStyle.textLabelWeight
                            }
                        }
                    }
                }
                // Actions, spread edge to edge; a hidden action takes its gap with it.
                // The panel toggles (lyrics, queue) and the menu live here, so the page needs no header.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.npActionsTop
                    spacing: 0
                    MusicLikeButton {
                        id: likeAction
                        item: root.cur
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                    }
                    Item { Layout.fillWidth: true; visible: likeAction.visible }
                    MusicIconButton {
                        id: saveAction
                        readonly property string st: MusicStore.songSavedState(root.cur?.videoId)
                        visible: MusicStore.caps.saveSong && MusicStore.signedIn && !!root.cur?.videoId
                        symbol: st === "yes" ? "library_add_check" : "library_add"
                        label: st === "yes" ? Translation.tr("Saved in library") : Translation.tr("Save to library")
                        kind: st === "yes" ? "tonal" : "text-neutral"
                        customIconColor: st === "yes" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        busy: st === "pending"
                        onClicked: MusicStore.toggleSongSaved(root.cur)
                    }
                    Item { Layout.fillWidth: true; visible: saveAction.visible }
                    MusicIconButton {
                        id: playlistAction
                        visible: MusicStore.signedIn
                        symbol: "playlist_add"
                        label: Translation.tr("Add to playlist")
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        customIconColor: MusicStyle.colPrimary
                        onClicked: MusicStore.openSheet("addToPlaylist", { item: root.cur })
                    }
                    Item { Layout.fillWidth: true; visible: playlistAction.visible }
                    MusicIconButton {
                        symbol: "sensors"
                        label: Translation.tr("Start radio")
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        customIconColor: MusicStyle.colPrimary
                        onClicked: {
                            MusicStore.nowPlayingOpen = false;
                            MusicStore.startRadio(root.cur);
                        }
                    }
                    Item { Layout.fillWidth: true }
                    // Click mutes; the wheel sets the volume.
                    MusicIconButton {
                        symbol: MusicPlayer.muted || MusicPlayer.volume <= 0.001 ? "volume_off" : MusicPlayer.volume < 0.5 ? "volume_down" : "volume_up"
                        label: MusicPlayer.muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        customIconColor: MusicStyle.colPrimary
                        onClicked: MusicPlayer.toggleMute()
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => MusicPlayer.adjustVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
                        }
                    }
                    Item { Layout.fillWidth: true }
                    MusicIconButton {
                        symbol: "lyrics"
                        label: Translation.tr("Lyrics")
                        kind: root.shownTab === "lyrics" ? "filled" : "text-neutral"
                        customIconColor: root.shownTab === "lyrics" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        onClicked: root.showTab("lyrics")
                    }
                    Item { Layout.fillWidth: true }
                    MusicIconButton {
                        symbol: "queue_music"
                        label: Translation.tr("Queue")
                        kind: root.shownTab === "queue" || root.shownTab === "related" ? "filled" : "text-neutral"
                        customIconColor: root.shownTab === "queue" || root.shownTab === "related" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        onClicked: root.showTab(root.shownTab === "related" ? "related" : "queue")
                    }
                    Item { Layout.fillWidth: true }
                    MusicIconButton {
                        id: npMore
                        symbol: "more_vert"
                        label: Translation.tr("More options")
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        customIconColor: MusicStyle.colPrimary
                        onClicked: MusicStore.openMenu("player", root.cur, npMore, 0, 0)
                    }
                }
            }
        }
        }

        // 3 · Side panel, inline when wide: 35 % of the page.
        Loader {
            Layout.preferredWidth: root.panelWidth
            Layout.fillWidth: false
            Layout.fillHeight: true
            visible: root.inlinePanel
            active: visible && root.open
            sourceComponent: panel
        }
    }

    // Narrow: the panel overlays on the right (full width below npNarrow) with a scrim.
    Rectangle {
        anchors.fill: parent
        visible: root.panelOverlay && root.overlayOpen
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            onClicked: root.overlayOpen = false
        }
    }
    Loader {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: MusicStyle.windowPadding
        width: root.single ? parent.width - MusicStyle.windowPadding * 2 : root.panelWidth
        active: root.panelOverlay && root.overlayOpen && root.open
        sourceComponent: panel
    }

    Component {
        id: panel
        Rectangle {
            radius: MusicStyle.bannerRadius
            color: root.panelOverlay ? MusicStyle.colFloatingSurface : MusicStyle.colLayer1
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: MusicStyle.npPanelPad
                spacing: MusicStyle.gap
                RowLayout {
                    Layout.fillWidth: true
                    MusicChipRow {
                        Layout.fillWidth: true
                        items: [
                            { id: "queue", label: Translation.tr("Queue") },
                            { id: "lyrics", label: Translation.tr("Lyrics") },
                            { id: "related", label: Translation.tr("Related") }
                        ]
                        selectedId: MusicStore.nowPlayingTab || "queue"
                        onSelected: id => MusicStore.nowPlayingTab = id
                    }
                    MusicIconButton {
                        symbol: root.panelOverlay ? "close" : "right_panel_close"
                        label: root.panelOverlay ? Translation.tr("Close") : Translation.tr("Hide panel")
                        size: MusicStyle.iconButtonSmall
                        onClicked: {
                            if (root.panelOverlay) root.overlayOpen = false;
                            else MusicStore.nowPlayingTab = "";
                        }
                    }
                }
                Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    sourceComponent: MusicStore.nowPlayingTab === "lyrics" ? lyricsTab
                        : MusicStore.nowPlayingTab === "related" ? relatedTab : queueTab
                }
            }
        }
    }
    Component { id: queueTab; NowPlayingQueue {} }
    Component { id: lyricsTab; NowPlayingLyrics {} }
    Component { id: relatedTab; NowPlayingRelated {} }
}
