pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import QtQuick.Effects
import qs.modules.common.functions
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
    onCurChanged: if (open && !isSourceTrack && sameSource) MusicStore.loadSongSaved(cur?.videoId || "")
    readonly property var cur: MusicPlayer.current
    // Design picked in Preferences: classic, cover (the cover fills the page), or clean (centered cover + ring).
    readonly property bool coverStyle: MusicStore.npStyle === "cover"
    readonly property bool cleanStyle: MusicStore.npStyle === "clean"
    // Height of the app header above us: the cover backdrop continues behind it (shell).
    property real headerInset: 0
    // The cover palette, owned by the shell (it also themes the app); required.
    property NowPlayingPalette npPal: null
    readonly property NowPlayingPalette coverPalette: npPal
    readonly property var panelScheme: coverStyle ? root.npPal.scheme : null
    // Always identify the playing track's source by its ID, even if the user switched sources.
    readonly property string playingId: cur?.videoId || ""
    readonly property string playingSourceKind: MusicSources.sourceKindOf(playingId)
    readonly property bool isLocalTrack: playingSourceKind === "local"
    readonly property bool isServerTrack: playingSourceKind !== "online" && playingSourceKind !== "local"
    readonly property bool isSourceTrack: isLocalTrack || isServerTrack
    readonly property bool sameSource: playingId.length > 0 && playingSourceKind === MusicSources.current
    readonly property bool isTranscoded: {
        if (!root.isServerTrack) return false;
        if (root.cur?.transcoded === true) return true;
        const q = String(MusicSources.settings?.quality || "original");
        return q !== "original" && q !== "";
    }
    readonly property string techBadgeText: {
        if (!root.isSourceTrack) return "";
        if (root.isTranscoded) {
            const q = String(MusicSources.settings?.quality || "").trim();
            const rawBr = String(root.cur?.transcodedBitrate || (q !== "original" ? q : "")).trim();
            const br = rawBr.replace(/\s*kbps$/i, "");
            return br && Number(br) > 0 ? Translation.tr("Converted · %1 kbps").arg(br) : Translation.tr("Converted");
        }
        const fmt = String(root.cur?.format || "").trim();
        const parts = [];
        let existingLower = "";
        if (fmt.length > 0) {
            for (const p of fmt.split("·")) {
                const trimmed = p.trim();
                if (!trimmed) continue;
                parts.push(trimmed === trimmed.toLowerCase() && /^[a-z0-9]+$/i.test(trimmed) ? trimmed.toUpperCase() : trimmed);
            }
            existingLower = parts.join(" · ").toLowerCase();
        }
        const bits = Number(root.cur?.bitDepth || 0);
        if (bits > 0 && !new RegExp(`\\b${bits}\\s*-?\\s*bit`, "i").test(existingLower)) {
            parts.push(Translation.tr("%1 bits").arg(bits));
        }
        const sr = Number(root.cur?.sampleRate || 0);
        const br = Number(root.cur?.bitrate || 0);
        if (sr > 0 && !/\b\d+(?:\.\d+)?\s*k?hz\b/i.test(existingLower)) {
            const khz = sr >= 1000 ? (sr / 1000) : sr;
            parts.push(`${Number.isInteger(khz) ? khz : khz.toFixed(1)} kHz`);
        } else if (br > 0 && !/\b\d+\s*kbps\b/i.test(existingLower)) {
            parts.push(`${br} kbps`);
        }
        return parts.join(" · ");
    }
    // Latched in handlers, as a plain object (see refreshNext).
    property var nextTrack: null
    function refreshNext(): void {
        const i = MusicPlayer.currentIndex + 1;
        if (i >= MusicPlayer.queue.count) {
            root.nextTrack = null;
            return;
        }
        // A plain copy: reading unknown roles on the model object loops the readers.
        const row = MusicPlayer.queue.get(i);
        root.nextTrack = {
            videoId: row.videoId, title: row.title, coverUrl: row.coverUrl,
            artistNames: row.artistNames, artistIds: row.artistIds, artistsText: row.artistsText
        };
    }
    Connections {
        target: MusicPlayer
        function onCurrentIndexChanged() { Qt.callLater(root.refreshNext); }
    }
    Connections {
        target: MusicPlayer.queue
        function onCountChanged() { Qt.callLater(root.refreshNext); }
        function onRowsMoved() { Qt.callLater(root.refreshNext); }
        function onDataChanged() { Qt.callLater(root.refreshNext); }
    }

    // Container transform: one `progress` (0 closed → 1 open) grows the surface out of the
    // player bar (position, size and corners) and then brings the content in with a fade
    // and a short rise. Opening uses the emphasized-decelerate curve, closing the
    // accelerate one; the first open animates too (the Loader creates us already open).
    property real progress: 0
    // Rect of the player bar in our coordinates, asked for when an animation starts.
    property var originProvider: null
    property rect originRect: Qt.rect(0, height - MusicStyle.playerBarHeight, width, MusicStyle.playerBarHeight)
    readonly property real contentProgress: Math.max(0, Math.min(1, (progress - MusicStyle.npContentDelay) / (1 - MusicStyle.npContentDelay)))
    function animateTo(target: real): void {
        if (root.originProvider) {
            const r = root.originProvider(root);
            if (r && r.width > 0) root.originRect = r;
        }
        progressAnim.stop();
        if (!MusicStyle.animate) {
            root.progress = target;
            return;
        }
        const motion = target > root.progress ? MusicStyle.motionEnter : MusicStyle.motionExit;
        progressAnim.to = target;
        progressAnim.duration = motion.duration;
        progressAnim.easing.type = motion.type;
        progressAnim.easing.bezierCurve = motion.bezierCurve;
        progressAnim.start();
    }
    function consumeQueuePanelRequest(): void {
        if (!MusicStore.queuePanelPending || !root.open) return;
        MusicStore.queuePanelPending = false;
        MusicStore.nowPlayingTab = "queue";
        if (root.panelOverlay) root.overlayOpen = true;
    }
    Connections {
        target: MusicStore
        function onQueuePanelPendingChanged() {
            if (MusicStore.queuePanelPending && root.open)
                root.consumeQueuePanelRequest();
        }
    }
    onOpenChanged: {
        animateTo(open ? 1 : 0);
        if (open) {
            root.consumeQueuePanelRequest();
            if (!isSourceTrack && sameSource) MusicStore.loadSongSaved(cur?.videoId || "");
        }
    }
    Component.onCompleted: {
        root.refreshNext();
        if (open) {
            if (root.width > 0) root.consumeQueuePanelRequest();
            else Qt.callLater(root.consumeQueuePanelRequest);
            Qt.callLater(root.animateTo, 1);
        }
    }
    NumberAnimation {
        id: progressAnim
        target: root
        property: "progress"
    }

    color: "transparent"
    visible: progress > 0
    focus: open

    Rectangle {
        id: surface
        readonly property real p: root.progress
        x: root.originRect.x * (1 - p)
        y: root.originRect.y * (1 - p)
        width: root.originRect.width + (root.width - root.originRect.width) * p
        height: root.originRect.height + (root.height - root.originRect.height) * p
        radius: (root.originRect.height / 2) * (1 - p)
        readonly property color base: root.coverStyle ? root.npPal.surface : MusicStyle.colBackground
        color: p < 1 ? ColorUtils.mix(base, MusicStyle.colFloatingSurface, p) : base
    }

    // Cover design: the scheme made from the cover, and the cover itself filling the page
    // behind everything, fading into that scheme from the middle down (Tocando agora — capa).
    NowPlayingBackdrop {
        id: backdrop
        anchors.fill: parent
        visible: root.coverStyle && opacity > 0
        opacity: root.contentProgress
        coverUrl: root.coverStyle ? (root.cur?.coverUrl || "") : ""
        surface: root.npPal.surface
        pageHeight: height + root.headerInset
        offsetY: root.headerInset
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
    // Clean style uses a fixed 400 px lyrics/side panel matching the prototype.
    readonly property bool inlinePanel: !root.panelOverlay && MusicStore.nowPlayingTab !== ""
    readonly property real panelWidth: root.cleanStyle
        ? Math.min(MusicStyle.npCleanPanelWidth, Math.round((root.width - MusicStyle.windowPadding * 2 - MusicStyle.npColumnGap) * 0.42))
        : Math.max(MusicStyle.npPanelMinWidth,
            Math.round((root.width - MusicStyle.windowPadding * 2 - MusicStyle.npColumnGap) * MusicStyle.npPanelRatio))
    // Which panel tab is on screen (inline or overlaid), for the toggles in the actions row.
    readonly property string shownTab: (root.inlinePanel || (root.panelOverlay && root.overlayOpen)) ? (MusicStore.nowPlayingTab || "queue") : ""

    RowLayout {
        anchors.fill: parent
        anchors.margins: MusicStyle.windowPadding
        spacing: MusicStyle.npColumnGap
        opacity: root.contentProgress
        transform: Translate { y: (1 - root.contentProgress) * MusicStyle.npContentRise }

        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            readonly property int artSize: root.single ? MusicStyle.npArtNarrow
                : Math.round(Math.max(MusicStyle.npArtNarrow, Math.min(MusicStyle.npArtWidth, stage.width * 0.4)))

        // Cover design: its own stage over the backdrop.
        Loader {
            anchors.fill: parent
            active: root.coverStyle
            sourceComponent: NowPlayingCoverStage {
                np: root
                pal: root.npPal
            }
        }

        // Clean design: centered Cookie12Sided cover with progress ring and clean controls.
        Loader {
            anchors.fill: parent
            active: root.cleanStyle
            sourceComponent: NowPlayingCleanStage {
                np: root
            }
        }

        // Centred block: with the panel closed the controls keep a readable width.
        GridLayout {
            visible: !root.coverStyle && !root.cleanStyle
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
                Layout.fillHeight: false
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
                    visible: !root.isSourceTrack && MusicSources.online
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
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        onClicked: root.showTab("queue")
                    }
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
                        MusicArtistLinks {
                            Layout.fillWidth: true
                            artists: MusicNav.artistsOf(root.nextTrack)
                            prefixText: root.nextTrack?.title ? root.nextTrack.title + " · " : ""
                            fallbackText: root.nextTrack?.title || ""
                            color: MusicStyle.colOnSurface
                            hoverColor: MusicStyle.colPrimary
                            pixelSize: MusicStyle.textBodySize
                            weight: MusicStyle.textCardTitleWeight
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textBodyLineHeight
                        }
                    }
                }
            }

            // 2 · Metadata and controls. fillHeight off: a nested layout fills by default and
            // would spread the caption, title and artists over the whole height.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.gapSmall
                Flow {
                    Layout.fillWidth: true
                    visible: npAlbumText.visible || techBadge.visible
                    spacing: MusicStyle.gapSmall
                    MusicText {
                        id: npAlbumText
                        visible: text.length > 0
                        text: root.cur?.album || ""
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, parent.width)
                        color: root.sameSource && npAlbumMouse.containsMouse ? MusicStyle.colPrimary : MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.heroCaptionSize
                        font.weight: MusicStyle.textCaptionWeight
                        font.letterSpacing: MusicStyle.heroCaptionTracking
                        font.capitalization: Font.AllUppercase
                        font.underline: root.sameSource && npAlbumMouse.containsMouse
                        MouseArea {
                            id: npAlbumMouse
                            width: Math.min(parent.width, npAlbumText.implicitWidth)
                            height: parent.height
                            enabled: root.sameSource && npAlbumText.text.length > 0
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: MusicNav.openAlbum(root.cur?.album || "", root.cur?.albumId || "")
                        }
                    }
                    // Technical detail badge (Local & Server only, per Seletor rules).
                    Rectangle {
                        id: techBadge
                        visible: root.isSourceTrack && root.techBadgeText.length > 0
                        implicitHeight: MusicStyle.badgeHeight
                        implicitWidth: techBadgeLabel.implicitWidth + MusicStyle.badgePadX * 2
                        radius: MusicStyle.pill(implicitHeight)
                        color: root.isTranscoded ? MusicStyle.colTertiaryContainer : MusicStyle.colSecondaryContainer
                        MusicText {
                            id: techBadgeLabel
                            anchors.centerIn: parent
                            text: root.techBadgeText
                            font.family: MusicStyle.fontMain
                            font.pixelSize: MusicStyle.badgeTextSize
                            font.weight: Font.Bold
                            color: root.isTranscoded ? MusicStyle.colOnTertiaryContainer : MusicStyle.colOnSecondaryContainer
                        }
                    }
                }
                // Title fit: the largest size at which the title wraps on whole words into at
                // most npTitleLines lines. A hidden probe runs Qt's Fit in that box (Fit
                // measures the variable axes, TextMetrics does not); the visible title takes the
                // probe's size and keeps its natural height, so short titles stay one big line.
                MusicText {
                    id: npTitle
                    readonly property int maxSize: root.wide ? MusicStyle.npTitleWide : MusicStyle.npTitleCompact
                    Layout.fillWidth: true
                    text: root.cur?.title || Translation.tr("Nothing playing")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    maximumLineCount: MusicStyle.npTitleLines
                    elide: Text.ElideRight
                    axes: MusicStyle.axesNowPlaying
                    color: MusicStyle.colPrimary
                    font.pixelSize: titleFit.fontInfo.pixelSize > 0 ? titleFit.fontInfo.pixelSize : maxSize
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: MusicStyle.npTitleLineRatio

                    MusicText {
                        id: titleFit
                        visible: false
                        width: npTitle.width
                        height: Math.ceil(npTitle.maxSize * MusicStyle.npTitleLineRatio * MusicStyle.npTitleLines)
                        text: npTitle.text
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        fontSizeMode: Text.Fit
                        minimumPixelSize: Math.round(npTitle.maxSize * MusicStyle.npTitleMinFit)
                        axes: MusicStyle.axesNowPlaying
                        font.pixelSize: npTitle.maxSize
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: MusicStyle.npTitleLineRatio
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gap
                    Repeater {
                        model: MusicNav.artistsOf(root.cur)
                        MusicText {
                            id: npArtistText
                            required property var modelData
                            text: modelData.name
                            color: MusicStyle.colPrimary
                            font.pixelSize: MusicStyle.npArtistsSize
                            font.weight: MusicStyle.textSectionWeight
                            font.letterSpacing: MusicStyle.npArtistsTracking
                            font.capitalization: Font.AllUppercase
                            font.underline: root.sameSource && artistMouse.containsMouse
                            MouseArea {
                                id: artistMouse
                                anchors.fill: parent
                                enabled: root.sameSource
                                acceptedButtons: Qt.LeftButton
                                hoverEnabled: true
                                preventStealing: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: MusicNav.openArtist(npArtistText.modelData.name, npArtistText.modelData.id)
                            }
                        }
                    }
                }
                MusicButton {
                    id: npOpenSourceBtn
                    objectName: "npOpenSourceButton"
                    Layout.topMargin: MusicStyle.gapSmall
                    visible: !root.sameSource && root.playingId.length > 0 && MusicNav.playingSourceLabel.length > 0
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    symbol: "open_in_new"
                    label: Translation.tr("Open in %1").arg(MusicNav.playingSourceLabel)
                    tooltip: label
                    onClicked: MusicNav.openPlayingSource()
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
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: MusicStyle.listTitleGap
                            MusicText {
                                Layout.fillWidth: true
                                text: Translation.tr("Could not play %1").arg(root.cur?.title || "")
                                wrapMode: Text.Wrap
                                color: MusicStyle.colOnErrorContainer
                                font.pixelSize: MusicStyle.textBodySize
                                font.weight: Font.DemiBold
                            }
                            MusicText {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: MusicPlayer.errorReason
                                wrapMode: Text.Wrap
                                color: MusicStyle.colOnErrorContainer
                                opacity: 0.85
                                font.pixelSize: MusicStyle.textSmallSize
                            }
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
                // Transport: a press takes width from the neighbour (play ↔ next, previous ↔
                // seek); the corners stay put. Only `next`/`previous` animate their width, the
                // filling sibling follows, so each pair moves once.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.npControlsTop
                    spacing: MusicStyle.npTransportGap
                    MusicButton {
                        id: npPlay
                        Layout.fillWidth: true
                        stretch: true
                        kind: "filled"
                        size: MusicStyle.npControl
                        iconSize: MusicStyle.npPlayIcon
                        buttonRadiusPressed: buttonRadius
                        symbol: MusicPlayer.isPlaying ? "pause" : "play_arrow"
                        label: (MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")).toLocaleUpperCase()
                        busy: MusicPlayer.isLoading
                        labelWeight: MusicStyle.textCardTitleWeight
                        onClicked: MusicPlayer.togglePlay()
                    }
                    MusicIconButton {
                        id: npNext
                        Layout.preferredWidth: MusicStyle.npControl + (npNext.down ? MusicStyle.npPressGrow : npPlay.down ? -MusicStyle.npPressGrow : 0)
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
                        kind: "tonal"
                        size: MusicStyle.npControl
                        iconPx: MusicStyle.npPlayIcon
                        buttonRadiusPressed: buttonRadius
                        isEnabled: MusicPlayer.canNext
                        onClicked: MusicPlayer.next()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: MusicStyle.gap
                    MusicIconButton {
                        id: npPrev
                        Layout.preferredWidth: MusicStyle.npControl + (npPrev.down ? MusicStyle.npPressGrow : 0)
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
                        kind: "tonal"
                        size: MusicStyle.npControl
                        iconPx: MusicStyle.npPlayIcon
                        buttonRadiusPressed: buttonRadius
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
                // Playback modes: shuffle and repeat sit quietly under the seek bar; an active
                // sleep timer surfaces as a pill that jumps to the queue tab.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: MusicStyle.gapSmall
                    spacing: MusicStyle.gapSmall
                    MusicIconButton {
                        readonly property bool on: !!MusicPlayer.shuffled
                        symbol: "shuffle"
                        label: on ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
                        kind: "text-neutral"
                        pressedState: on
                        customIconColor: on ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.buttonHeightSmall
                        iconPx: MusicStyle.iconNormal
                        isEnabled: MusicPlayer.queue.count > 1
                        Accessible.checkable: true
                        Accessible.checked: on
                        onClicked: MusicPlayer.toggleShuffle()
                    }
                    MusicIconButton {
                        readonly property string mode: MusicPlayer.repeatMode || "off"
                        symbol: mode === "one" ? "repeat_one" : "repeat"
                        label: mode === "one" ? Translation.tr("Repeat one song")
                            : mode === "all" ? Translation.tr("Repeat queue")
                            : Translation.tr("Repeat off")
                        kind: "text-neutral"
                        pressedState: mode !== "off"
                        customIconColor: mode !== "off" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.buttonHeightSmall
                        iconPx: MusicStyle.iconNormal
                        Accessible.checkable: true
                        Accessible.checked: mode !== "off"
                        onClicked: MusicPlayer.cycleRepeat()
                    }
                    Item { Layout.fillWidth: true }
                    MusicButton {
                        readonly property int mins: Math.max(0, Number(MusicStore.sleepMinutesLeft || 0))
                        visible: mins > 0
                        kind: "tonal"
                        size: MusicStyle.buttonHeightSmall
                        symbol: "bedtime"
                        label: Translation.tr("%1m").arg(mins)
                        tooltip: Translation.tr("Sleep timer · %1 min left").arg(mins)
                        onClicked: root.showTab("queue")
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
                        visible: !!root.playingId && root.sameSource && (root.isSourceTrack || MusicStore.caps.like)
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                    }
                    Item { Layout.fillWidth: true; visible: likeAction.visible }
                    MusicIconButton {
                        id: saveAction
                        readonly property string st: MusicStore.songSavedState(root.cur?.videoId)
                        visible: !root.isSourceTrack && root.sameSource && MusicStore.caps.saveSong && MusicStore.signedIn && !!root.cur?.videoId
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
                        visible: !!root.playingId && root.sameSource && (root.isSourceTrack || MusicStore.signedIn) && root.cur?.type !== "episode" && !root.cur?.isEpisode
                        symbol: "playlist_add"
                        label: Translation.tr("Add to playlist")
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        customIconColor: MusicStyle.colPrimary
                        onClicked: MusicStore.openSheet("addToPlaylist", { item: root.cur })
                    }
                    Item { Layout.fillWidth: true; visible: playlistAction.visible }
                    MusicIconButton {
                        id: radioAction
                        visible: !!root.playingId && !root.isLocalTrack && (root.isServerTrack || MusicSources.online)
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
                    Item { Layout.fillWidth: true; visible: radioAction.visible }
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
            id: panelRect
            radius: MusicStyle.bannerRadius
            color: root.coverStyle ? "transparent"
                : root.panelOverlay ? MusicStyle.colFloatingSurface : MusicStyle.colLayer1

            // Cover style: frosted glass. The backdrop again, at this spot of the page,
            // blurred under the tint. Padded by the blur radius so its edges never darken.
            readonly property point pageAt: {
                // Re-map when the panel moves: layout, resize, the open rise.
                panelRect.parent?.x; panelRect.parent?.y; panelRect.width; panelRect.height;
                root.contentProgress; root.width; root.height;
                return panelRect.mapToItem(backdrop, 0, 0);
            }
            ClippingRectangle {
                anchors.fill: parent
                visible: root.coverStyle
                radius: panelRect.radius
                color: "transparent"
                NowPlayingBackdrop {
                    readonly property real pad: MusicStyle.npPanelBlur
                    x: -pad
                    y: -pad
                    width: panelRect.width + pad * 2
                    height: panelRect.height + pad * 2
                    coverUrl: backdrop.coverUrl
                    surface: root.npPal.surface
                    pageWidth: backdrop.width
                    pageHeight: backdrop.pageHeight
                    offsetX: panelRect.pageAt.x - pad
                    offsetY: panelRect.pageAt.y + backdrop.offsetY - pad
                    layer.enabled: visible
                    layer.effect: MultiEffect {
                        autoPaddingEnabled: false
                        blurEnabled: true
                        blur: 1
                        blurMax: MusicStyle.npPanelBlur
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    color: root.npPal.panelTint
                }
            }
            // In clean style (inline), the stage top bar already holds the Lyrics / Queue / Related chips,
            // so the side panel header always shows the clean title (+ Synchronized badge on lyrics) + close button.
            readonly property bool cleanPanelHeader: root.cleanStyle && !root.panelOverlay
            readonly property bool cleanLyricsTab: cleanPanelHeader && MusicStore.nowPlayingTab === "lyrics"
            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad
                anchors.bottomMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad
                anchors.rightMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad
                anchors.leftMargin: panelRect.cleanLyricsTab ? MusicStyle.npCleanPanelPadLeft : (panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad)
                spacing: panelRect.cleanLyricsTab ? MusicStyle.npCleanLyricGap : MusicStyle.gap

                // Clean panel header: title + optional Synchronized badge + close button (no duplicate tab chips).
                RowLayout {
                    Layout.fillWidth: true
                    visible: panelRect.cleanPanelHeader
                    spacing: 10
                    MusicText {
                        Layout.fillWidth: true
                        text: MusicStore.nowPlayingTab === "lyrics" ? Translation.tr("Lyrics")
                            : MusicStore.nowPlayingTab === "related" ? Translation.tr("Related")
                            : Translation.tr("Queue")
                        color: MusicStyle.colOnSurface
                        font.pixelSize: MusicStyle.sheetTitleSize
                        font.weight: Font.Bold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.sheetTitleLineHeight
                    }
                    Rectangle {
                        visible: panelRect.cleanLyricsTab && Boolean(panelContentLoader.item && panelContentLoader.item.showSynced)
                        implicitHeight: 26
                        implicitWidth: syncBadgeText.implicitWidth + 20
                        radius: height / 2
                        color: MusicStyle.colSecondaryContainer
                        MusicText {
                            id: syncBadgeText
                            anchors.centerIn: parent
                            text: Translation.tr("Synchronized")
                            color: MusicStyle.colOnSecondaryContainer
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: Font.Bold
                        }
                    }
                    MusicIconButton {
                        symbol: "close"
                        label: Translation.tr("Close")
                        kind: "text-surface"
                        size: MusicStyle.iconButton
                        iconPx: MusicStyle.iconNormal
                        onClicked: MusicStore.nowPlayingTab = ""
                    }
                }

                // Standard panel header (classic, cover, or narrow overlay where the stage top bar is covered).
                RowLayout {
                    Layout.fillWidth: true
                    visible: !panelRect.cleanPanelHeader
                    MusicChipRow {
                        Layout.fillWidth: true
                        scheme: root.panelScheme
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
                        customIconColor: root.coverStyle ? root.npPal.fg : "transparent"
                        onClicked: {
                            if (root.panelOverlay) root.overlayOpen = false;
                            else MusicStore.nowPlayingTab = "";
                        }
                    }
                }
                Loader {
                    id: panelContentLoader
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    sourceComponent: MusicStore.nowPlayingTab === "lyrics" ? lyricsTab
                        : MusicStore.nowPlayingTab === "related" ? relatedTab : queueTab
                }
            }
        }
    }
    Component { id: queueTab; NowPlayingQueue { scheme: root.panelScheme } }
    Component { id: lyricsTab; NowPlayingLyrics { scheme: root.panelScheme; cleanStyle: root.cleanStyle; fadeColor: root.panelOverlay ? MusicStyle.colFloatingSurface : MusicStyle.colLayer1 } }
    Component { id: relatedTab; NowPlayingRelated { scheme: root.panelScheme } }
}
