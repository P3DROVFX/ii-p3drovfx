pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import QtQuick.Effects
import qs.modules.common.functions
import qs.services
import qs.music
import "../MusicQueueLogic.js" as QueueLogic

// 18 Tocando agora (§9.18): covers rail and content (not the window header), slides up.
// Closing keeps the page underneath, its scroll and the queue. Independent of homeStyle.
Rectangle {
    id: root
    property bool open: MusicStore.nowPlayingOpen
    property string tab: MusicStore.nowPlayingTab   // queue | lyrics | related | "" (panel closed)
    readonly property bool wide: width >= MusicStyle.npWide
    readonly property bool single: width < MusicStyle.npNarrow
    readonly property bool panelOverlay: !wide && !fullPage
    property bool overlayOpen: false
    // Phone layout (below npNarrow): one centred column, the queue/lyrics/related tabs along
    // the foot, and the panel as a sheet that slides up over the player.
    readonly property bool sheetMode: single && !fullPage
    property int shapeIndex: 0
    onCurChanged: if (open && !isSourceTrack && sameSource) MusicStore.loadSongSaved(cur?.videoId || "")
    readonly property var cur: MusicPlayer.current
    // Design picked in Preferences: classic, cover (the cover fills the page), or clean (centered cover + ring).
    readonly property bool coverStyle: MusicStore.npStyle === "cover"
    readonly property bool cleanStyle: MusicStore.npStyle === "clean"
    // Marquee (the title is the seek bar) and curtain (the cover in bars is): whole-window
    // stages with their own head, panels and tabs.
    readonly property bool marqueeStyle: MusicStore.npStyle === "marquee"
    readonly property bool curtainStyle: MusicStore.npStyle === "curtain"
    readonly property bool reliefStyle: MusicStore.npStyle === "relief"
    readonly property bool fullPage: MusicStore.npFullPage
    // Classic and clean sit on the window's own background, which may be translucent: the shell
    // fades the page out under the growing surface, and only then does the surface clear.
    readonly property bool onWindowBackground: !coverStyle && !marqueeStyle && !curtainStyle && !reliefStyle
    readonly property real pageHidden: onWindowBackground ? Math.max(0, Math.min(1, (progress - 0.35) / 0.4)) : 0
    readonly property bool canLike: !!root.playingId && root.sameSource && (root.isSourceTrack || MusicStore.caps.like)
    readonly property string albumName: String(cur?.albumName || (typeof cur?.album === "string" ? cur.album : "") || "").trim()
    readonly property string caption: [root.albumName !== cur?.title ? root.albumName : "", root.techBadgeText].filter(Boolean).join(" · ")
    readonly property bool originAway: MusicNav.playingFromOtherSource && MusicNav.playingSourceLabel.length > 0
    readonly property string originLabel: (originAway ? "" : cur?.source) || MusicNav.playingSourceLabel || Translation.tr("Queue")
    readonly property bool canOpenOrigin: originAway || MusicNav.sourceTargetOf(cur) !== null
    readonly property string volumeSymbol: MusicPlayer.muted || MusicPlayer.volume <= 0.001 ? "volume_off" : MusicPlayer.volume < 0.5 ? "volume_down" : "volume_up"
    readonly property string volumeLabel: Translation.tr("Volume: %1%").arg(Math.round((MusicPlayer.muted ? 0 : MusicPlayer.volume) * 100))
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
    readonly property bool isTranscoded: root.transcoded(root.cur)
    readonly property string techBadgeText: root.badgeOf(root.cur)
    function transcoded(track: var): bool {
        const kind = MusicSources.sourceKindOf(track?.videoId || "");
        if (kind === "online" || kind === "local") return false;
        if (track?.transcoded === true) return true;
        const q = String(MusicSources.settings?.quality || "original");
        return q !== "original" && q !== "";
    }
    function badgeOf(track: var): string {
        if (!track || MusicSources.sourceKindOf(track.videoId || "") === "online") return "";
        if (root.transcoded(track)) {
            const q = String(MusicSources.settings?.quality || "").trim();
            const rawBr = String(track?.transcodedBitrate || (q !== "original" ? q : "")).trim();
            const br = rawBr.replace(/\s*kbps$/i, "");
            return br && Number(br) > 0 ? Translation.tr("Converted · %1 kbps").arg(br) : Translation.tr("Converted");
        }
        const fmt = String(track?.format || "").trim();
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
        const bits = Number(track?.bitDepth || 0);
        if (bits > 0 && !new RegExp(`\\b${bits}\\s*-?\\s*bit`, "i").test(existingLower)) {
            parts.push(Translation.tr("%1 bits").arg(bits));
        }
        const sr = Number(track?.sampleRate || 0);
        const br = Number(track?.bitrate || 0);
        if (sr > 0 && !/\b\d+(?:\.\d+)?\s*k?hz\b/i.test(existingLower)) {
            const khz = sr >= 1000 ? (sr / 1000) : sr;
            parts.push(`${Number.isInteger(khz) ? khz : khz.toFixed(1)} kHz`);
        } else if (br > 0 && !/\b\d+\s*kbps\b/i.test(existingLower)) {
            parts.push(`${br} kbps`);
        }
        return parts.join(" · ");
    }
    // ── From one song to the next ───────────────────────────────────────────
    // Every design but relief, which has its own with the ink of both covers.
    readonly property NowPlayingTurn turn: songTurn
    readonly property NowPlayingClock clock: smooth
    NowPlayingTurn {
        id: songTurn
        np: root
        first: NowPlayingSong {}
        second: NowPlayingSong {}
        shown: root.open && MusicPlayer.windowVisible && !root.reliefStyle
        playedMs: smooth.active ? smooth.ms : MusicPlayer.positionMs
    }
    // The big seek surfaces glide between the player's ticks.
    NowPlayingClock {
        id: smooth
        active: root.open && (root.marqueeStyle || root.curtainStyle)
    }
    Binding {
        target: MusicStyle
        property: "leadCover"
        value: root.open && !root.reliefStyle && songTurn.turning ? songTurn.lead.coverUrl : ""
    }
    Component.onDestruction: MusicStyle.leadCover = ""
    // Where in this song the next one is mixed in, 0…1, or -1.
    readonly property bool mixAhead: MusicMix.playback.active && !MusicMix.playback.nextMixBypass && MusicPlayer.durationMs > 0
        && MusicMix.playback.nextMixStartMs >= 0 && MusicMix.playback.nextMixStartMs < MusicPlayer.durationMs - 100
    readonly property real mixStart: mixAhead ? MusicMix.playback.nextMixStartMs / MusicPlayer.durationMs : -1
    readonly property real mixEnd: !mixAhead ? -1 : MusicMix.playback.nextMixDurationMs <= 0 ? 1
        : Math.min(1, (MusicMix.playback.nextMixStartMs + MusicMix.playback.nextMixDurationMs) / MusicPlayer.durationMs)
    // Album and, for local and server songs, the file.
    function captionOf(track: var): string {
        const album = String(track?.albumName || (typeof track?.album === "string" ? track.album : "") || "").trim();
        return [album !== track?.title ? album : "", root.badgeOf(track)].filter(Boolean).join(" · ");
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
        root.nextTrack = QueueLogic.copyRow(MusicPlayer.queue.get(i));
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

    // Container transform: two coordinated channels so spatial motion and content effects
    // stay expressive and never pop (M3 Expressive):
    //   - `progress` (0 closed → 1 open): morphs the surface geometry from the origin player
    //     (rail bar, compact bar, or dock) to full view using emphasized-decel / accel curves.
    //   - `contentProgress` (0 → 1): fades and settles content (scale + short rise) with the
    //     effects curve — briefly delayed on open, leading on close so content clears before
    //     the surface finishes collapsing.
    // Both channels are interruptible from their current value for fluid rapid toggling.
    property real progress: 0
    property real contentProgress: 0
    // Short fade-in for the header cover backdrop once the surface has docked at the top;
    // resets instantaneously when closing, leaving cover style, or not docked.
    property real headerReveal: (root.open && root.coverStyle && root.progress >= 1) ? 1 : 0
    Behavior on headerReveal {
        enabled: root.open && root.coverStyle && root.progress >= 1 && MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionFast.duration
            easing.type: MusicStyle.motionFast.type
            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
        }
    }
    // Header cover backdrop stays hidden (0) until the expanding surface touches the top edge
    // (zero cover art while the Home strip separates header and panel), and clears immediately
    // on close or while not open.
    readonly property real headerBackdropProgress: (root.open && root.progress >= 1)
        ? root.contentProgress * root.headerReveal
        : 0
    // Rect & corner radius of the player bar/dock in our coordinates, asked for on transition start.
    property var originProvider: null
    property var originRadiusProvider: null
    property rect originRect: Qt.rect(0, Math.max(0, height - MusicStyle.playerBarHeight), width, MusicStyle.playerBarHeight)
    property real originRadius: MusicStyle.playerBarHeight / 2
    readonly property real startRadius: Math.max(0, Math.min(
        root.originRadius > 0 ? root.originRadius : root.originRect.height / 2,
        root.originRect.width / 2,
        root.originRect.height / 2
    ))
    property int _contentDelay: 0
    property int _contentDuration: 0
    property int _contentEasingType: Easing.BezierSpline
    property var _contentBezier: MusicStyle.motionFast.bezierCurve
    function _refreshOrigin(): void {
        if (root.originProvider) {
            const r = root.originProvider(root);
            if (r && r.width > 0 && r.height > 0) root.originRect = r;
        }
        if (root.originRadiusProvider) {
            const rad = root.originRadiusProvider();
            if (typeof rad === "number" && isFinite(rad) && rad >= 0) root.originRadius = rad;
        } else {
            root.originRadius = root.originRect.height / 2;
        }
    }
    function _scaledDuration(base: int, remaining: real): int {
        if (base <= 0 || remaining <= 0.001) return 0;
        return Math.max(60, Math.round(base * Math.min(1, remaining + 0.15)));
    }
    function animateTo(target: real): void {
        root._refreshOrigin();
        progressAnim.stop();
        contentAnim.stop();
        const clamped = Math.max(0, Math.min(1, target));
        if (!MusicStyle.animate) {
            root.progress = clamped;
            root.contentProgress = clamped;
            return;
        }
        const opening = clamped > root.progress || (clamped === 1 && root.progress < 1);
        const spatialMotion = opening ? MusicStyle.motionEnter : MusicStyle.motionExit;
        const spatialBase = opening ? spatialMotion.duration : Math.round(spatialMotion.duration * 1.3);
        const spatialRem = Math.abs(clamped - root.progress);
        if (spatialRem > 0.001) {
            progressAnim.from = root.progress;
            progressAnim.to = clamped;
            progressAnim.duration = root._scaledDuration(spatialBase, spatialRem);
            progressAnim.easing.type = spatialMotion.type;
            progressAnim.easing.bezierCurve = spatialMotion.bezierCurve;
            progressAnim.start();
        } else {
            root.progress = clamped;
        }

        const contentRem = Math.abs(clamped - root.contentProgress);
        if (contentRem > 0.001) {
            const fxMotion = opening ? MusicStyle.motionFast : MusicStyle.motionExit;
            const fxBase = opening
                ? Math.round(fxMotion.duration * 1.2)
                : Math.round(MusicStyle.motionFast.duration * 0.7);
            const delayBase = opening && root.contentProgress < 0.05
                ? Math.round(spatialBase * 0.14)
                : 0;
            root._contentDelay = delayBase;
            root._contentDuration = root._scaledDuration(fxBase, contentRem);
            root._contentEasingType = fxMotion.type;
            root._contentBezier = fxMotion.bezierCurve;
            contentFade.from = root.contentProgress;
            contentFade.to = clamped;
            contentAnim.start();
        } else {
            root.contentProgress = clamped;
        }
    }
    function consumeQueuePanelRequest(): void {
        if (!MusicStore.queuePanelPending || !root.open) return;
        MusicStore.queuePanelPending = false;
        MusicMix.playback.npDeskOpen = false;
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
        if (tab !== "") panelTab = tab;
        if (open) {
            if (root.width > 0) root.consumeQueuePanelRequest();
            else Qt.callLater(root.consumeQueuePanelRequest);
            Qt.callLater(() => { if (root.open) root.animateTo(1); });
        }
        if (root.sheetWanted) root.sheetTo(1);
    }
    NumberAnimation {
        id: progressAnim
        target: root
        property: "progress"
    }
    SequentialAnimation {
        id: contentAnim
        PauseAnimation { duration: root._contentDelay }
        NumberAnimation {
            id: contentFade
            target: root
            property: "contentProgress"
            duration: root._contentDuration
            easing.type: root._contentEasingType
            easing.bezierCurve: root._contentBezier
        }
    }

    color: "transparent"
    visible: progress > 0 || contentProgress > 0
    focus: open

    Rectangle {
        id: surface
        readonly property real p: root.progress
        x: root.originRect.x * (1 - p)
        y: root.originRect.y * (1 - p)
        width: root.originRect.width + (root.width - root.originRect.width) * p
        height: root.originRect.height + (root.height - root.originRect.height) * p
        radius: root.startRadius * (1 - p)
        opacity: p < 1 ? Math.min(1, p / 0.12) : 1
        readonly property color base: root.coverStyle ? root.npPal.surface : root.marqueeStyle ? MusicStyle.marqueeBg : root.reliefStyle ? MusicStyle.reliefBase
            : root.curtainStyle ? Qt.rgba(MusicStyle.colBackground.r, MusicStyle.colBackground.g, MusicStyle.colBackground.b, 1) : MusicStyle.colBackground
        // On the window's background: opaque until the page is gone, then clear, so the open
        // player has exactly the window's colour and transparency (one layer, not two).
        readonly property real baseAlpha: root.onWindowBackground ? 1 - Math.max(0, Math.min(1, (p - 0.75) / 0.25)) : 1
        readonly property color morph: p < 1 ? ColorUtils.mix(base, MusicStyle.colFloatingSurface, p) : base
        color: root.onWindowBackground ? Qt.rgba(morph.r, morph.g, morph.b, baseAlpha) : morph
    }

    // Clip animated contents to the morphing surface bounds without resizing inner layouts
    // each frame (zero relayout jitter, works identically on hardware and software backends).
    Item {
        id: surfaceClip
        x: surface.x
        y: surface.y
        width: surface.width
        height: surface.height
        clip: root.progress < 1

        // Cover design: the scheme made from the cover, and the cover itself filling the page
        // behind everything, fading into that scheme from the middle down (Tocando agora — capa).
        NowPlayingBackdrop {
            id: backdrop
            x: -surface.x
            y: -surface.y
            width: root.width
            height: root.height
            visible: root.coverStyle && opacity > 0
            opacity: root.contentProgress
            turn: root.coverStyle ? root.turn : null
            surface: root.npPal.surface
            pageHeight: height + root.headerInset
            offsetY: root.headerInset
        }
        // Swallow pointer events for the page underneath while open.
        MouseArea {
            x: -surface.x
            y: -surface.y
            width: root.width
            height: root.height
            enabled: root.open
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            onWheel: wheel => wheel.accepted = true
        }
        Item {
            id: contentHost
            x: -surface.x
            y: -surface.y
            width: root.width
            height: root.height
            enabled: root.open
            opacity: root.contentProgress
            transform: [
                Scale {
                    origin.x: contentHost.width / 2
                    origin.y: contentHost.height * 0.45
                    xScale: 0.97 + 0.03 * root.contentProgress
                    yScale: 0.97 + 0.03 * root.contentProgress
                },
                Translate {
                    y: (1 - root.contentProgress) * Math.round(MusicStyle.npContentRise * 0.6)
                }
            ]

    // Behind the desk, the colour of the page it pushed aside.
    Rectangle {
        anchors.fill: parent
        visible: root.fullPage && root.deskSpace > 0
        color: root.marqueeStyle ? MusicStyle.marqueeBg : root.reliefStyle ? MusicStyle.reliefBase : Qt.alpha(MusicStyle.colBackground, 1)
    }
    Loader {
        anchors.fill: parent
        anchors.rightMargin: root.deskSpace
        active: root.marqueeStyle
        sourceComponent: NowPlayingMarquee { np: root }
    }
    Loader {
        anchors.fill: parent
        anchors.rightMargin: root.deskSpace
        active: root.curtainStyle
        sourceComponent: NowPlayingCurtain { np: root }
    }
    Loader {
        anchors.fill: parent
        anchors.rightMargin: root.deskSpace
        active: root.reliefStyle
        sourceComponent: NowPlayingRelief { np: root }
    }

    RowLayout {
        visible: !root.fullPage
        anchors.fill: parent
        anchors.margins: MusicStyle.windowPadding
        anchors.rightMargin: MusicStyle.windowPadding + root.deskSpace
        anchors.bottomMargin: MusicStyle.windowPadding + (root.sheetMode ? sheetTabs.height + MusicStyle.gapLarge : 0)
        spacing: MusicStyle.npColumnGap

        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Phone layout: smaller transport, so the cover keeps some of the height.
            readonly property int controlSize: root.sheetMode ? MusicStyle.npControlCompact : MusicStyle.npControl
            // Phone layout: the cover takes the height the column leaves, within npArtMin…npArtWidth.
            readonly property int artSize: root.single
                ? Math.round(Math.max(MusicStyle.npArtMin, Math.min(MusicStyle.npArtWidth, stage.width * 0.7,
                    stage.height - metaCol.implicitHeight - MusicStyle.gapLarge
                        - (npSeg.visible ? npSeg.implicitHeight + MusicStyle.gapLarge : 0))))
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

        // Classic: a cover and a name for each of the two songs. In a mix the covers share the
        // square, one corner each, and the names stand one over the other.
        component Art: NowPlayingTurnItem {
            id: artItem
            turn: songTurn
            width: stage.artSize
            height: stage.artSize
            travel: stage.artSize * 0.26
            shrink: 0.3
            pairX: (coming ? 1 : -1) * stage.artSize * 0.18
            pairY: pairX
            pairScale: 0.62
            sway: 0.07
            MusicCover {
                size: stage.artSize
                decodeSize: MusicStyle.npArtWidth
                shape: MusicStyle.npArtShapes[root.shapeIndex % MusicStyle.npArtShapes.length]
                url: artItem.song.coverUrl
                fadeIn: true
                // The outline turns once per 60 s; paused keeps the angle. A click morphs to the next shape.
                // Hidden under another style it must not turn: it would redraw the window every frame.
                spinning: root.open && visible && MusicStyle.animate && hasImage
                spinPaused: !MusicPlayer.isPlaying
                Accessible.role: Accessible.Button
                Accessible.name: Translation.tr("Change cover shape")
                TapHandler { onTapped: root.shapeIndex++ }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }

        component Name: NowPlayingTurnItem {
            id: name
            turn: songTurn
            readonly property bool reach: root.sameSource && !coming
            readonly property string album: String(song.track?.albumName || (typeof song.track?.album === "string" ? song.track.album : "") || "")
            width: names.width
            height: nameCol.height
            travel: 130
            strip: false
            pairY: coming ? names.from.height * names.pairScale + names.pairGap : 0
            pairScale: names.pairScale
            transformOrigin: Item.TopLeft
            Column {
                id: nameCol
                width: parent.width
                spacing: MusicStyle.gapSmall
            Flow {
                width: parent.width
                visible: npAlbumText.visible || techBadge.visible
                spacing: MusicStyle.gapSmall
                MusicText {
                    id: npAlbumText
                    readonly property bool linkEnabled: name.reach && text.length > 0
                    readonly property bool linkActive: linkEnabled && (npAlbumMouse.containsMouse || npAlbumMouse.pressed || activeFocus)
                    visible: text.length > 0
                    text: name.album
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width)
                    color: linkActive ? MusicStyle.colPrimary : MusicStyle.colSubtext
                    opacity: linkEnabled && npAlbumMouse.pressed ? 0.72 : 1.0
                    font.pixelSize: MusicStyle.heroCaptionSize
                    font.weight: MusicStyle.textCaptionWeight
                    font.letterSpacing: MusicStyle.heroCaptionTracking
                    font.capitalization: Font.AllUppercase
                    activeFocusOnTab: linkEnabled
                    Accessible.role: linkEnabled ? Accessible.Link : Accessible.StaticText
                    Accessible.name: text
                    Keys.onReturnPressed: if (linkEnabled) MusicNav.openAlbum(name.album, name.song.track?.albumId || "")
                    Keys.onSpacePressed: if (linkEnabled) MusicNav.openAlbum(name.album, name.song.track?.albumId || "")
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration }
                    }
                    MusicLinkUnderline {
                        id: npAlbumUnderline
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        active: npAlbumText.linkActive
                        activeOpacity: 0.85
                        lineWidth: Math.min(npAlbumText.width, npAlbumText.contentWidth > 0 ? npAlbumText.contentWidth : npAlbumText.width)
                        thickness: 1.5
                        color: npAlbumText.color
                    }
                    MusicFocusRing {
                        target: npAlbumText
                        radiusValue: MusicStyle.radiusTiny
                    }
                    MouseArea {
                        id: npAlbumMouse
                        width: Math.min(parent.width, npAlbumText.implicitWidth)
                        height: parent.height
                        enabled: name.reach && npAlbumText.text.length > 0
                        acceptedButtons: Qt.LeftButton
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: MusicNav.openAlbum(name.album, name.song.track?.albumId || "")
                    }
                }
                // Technical detail badge (Local & Server only, per Seletor rules).
                Rectangle {
                    id: techBadge
                    visible: techBadgeLabel.text.length > 0
                    implicitHeight: MusicStyle.badgeHeight
                    implicitWidth: techBadgeLabel.implicitWidth + MusicStyle.badgePadX * 2
                    radius: MusicStyle.pill(implicitHeight)
                    color: root.transcoded(name.song.track) ? MusicStyle.colTertiaryContainer : MusicStyle.colSecondaryContainer
                    MusicText {
                        id: techBadgeLabel
                        anchors.centerIn: parent
                        text: root.badgeOf(name.song.track)
                        font.family: MusicStyle.fontMain
                        font.pixelSize: MusicStyle.badgeTextSize
                        font.weight: Font.Bold
                        color: root.transcoded(name.song.track) ? MusicStyle.colOnTertiaryContainer : MusicStyle.colOnSecondaryContainer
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
                width: parent.width
                text: name.song.track?.title || (name.coming ? "" : Translation.tr("Nothing playing"))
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
                width: parent.width
                spacing: MusicStyle.gap
                Repeater {
                    model: MusicNav.artistsOf(name.song.track)
                    MusicText {
                        id: npArtistText
                        required property var modelData
                        readonly property bool linkActive: name.reach && (artistMouse.containsMouse || artistMouse.pressed || activeFocus)
                        text: modelData.name
                        color: MusicStyle.colPrimary
                        opacity: name.reach && artistMouse.pressed ? 0.72 : 1.0
                        font.pixelSize: MusicStyle.npArtistsSize
                        font.weight: MusicStyle.textSectionWeight
                        font.letterSpacing: MusicStyle.npArtistsTracking
                        font.capitalization: Font.AllUppercase
                        activeFocusOnTab: name.reach
                        Accessible.role: name.reach ? Accessible.Link : Accessible.StaticText
                        Accessible.name: modelData.name
                        Keys.onReturnPressed: if (name.reach) MusicNav.openArtist(npArtistText.modelData.name, npArtistText.modelData.id)
                        Keys.onSpacePressed: if (name.reach) MusicNav.openArtist(npArtistText.modelData.name, npArtistText.modelData.id)
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        MusicLinkUnderline {
                            id: npArtistUnderline
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            active: npArtistText.linkActive
                            activeOpacity: 0.85
                            lineWidth: Math.min(npArtistText.width, npArtistText.contentWidth > 0 ? npArtistText.contentWidth : npArtistText.width)
                            thickness: 1.5
                            color: npArtistText.color
                        }
                        MusicFocusRing {
                            target: npArtistText
                            radiusValue: MusicStyle.radiusTiny
                        }
                        MouseArea {
                            id: artistMouse
                            anchors.fill: parent
                            enabled: name.reach
                            acceptedButtons: Qt.LeftButton
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: MusicNav.openArtist(npArtistText.modelData.name, npArtistText.modelData.id)
                        }
                    }
                }
            }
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
                id: artCol
                Layout.alignment: Qt.AlignCenter
                // At least as wide as the switch, or a small cover drags the column off-centre.
                Layout.preferredWidth: Math.max(stage.artSize, npSeg.visible ? npSeg.implicitWidth : 0)
                Layout.fillWidth: false
                Layout.fillHeight: false
                spacing: MusicStyle.gapLarge
                Item {
                    id: art
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: stage.artSize
                    implicitHeight: stage.artSize
                    Art { id: artOne; song: songTurn.one }
                    Art { id: artTwo; song: songTurn.two }
                    NowPlayingMixPill {
                        np: root
                        turn: songTurn
                        anchors.centerIn: parent
                        room: parent.width / 2
                    }
                }
                MusicSegmented {
                    id: npSeg
                    Layout.alignment: Qt.AlignHCenter
                    visible: !root.isSourceTrack && MusicSources.online
                    items: [
                        { id: "audio", label: Translation.tr("Music"), symbol: "music_note" },
                        { id: "video", label: MusicPlayer.videoState === "loading" ? Translation.tr("Loading video") : Translation.tr("Video"), symbol: "smart_display" }
                    ]
                    selectedId: MusicPlayer.videoState === "off" ? "audio" : "video"
                    onSelected: id => MusicPlayer.setVideo(id === "video")
                }
                // Hangs below the column without counting in it: coming and going with the
                // panel's tab, it leaves the cover where it is.
                Item {
                    id: nextSlot
                    Layout.fillWidth: true
                    Layout.preferredHeight: 0
                    Layout.topMargin: -MusicStyle.gapLarge
                Rectangle {
                    readonly property bool shown: !!root.nextTrack && root.shownTab !== "queue" && !root.sheetMode
                        && (stage.height - artCol.height) / 2 >= height + MusicStyle.gapLarge
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: MusicStyle.gapLarge + (1 - opacity) * MusicStyle.gapSmall
                    width: Math.min(implicitWidth, stage.artSize)
                    height: implicitHeight
                    visible: opacity > 0
                    enabled: shown
                    // The phone layout's foot tabs already lead to the queue.
                    opacity: shown ? 1 : 0
                    Behavior on opacity {
                        enabled: MusicStyle.animate
                        NumberAnimation {
                            duration: MusicStyle.motionFast.duration
                            easing.type: MusicStyle.motionFast.type
                            easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                        }
                    }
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
            }

            // 2 · Metadata and controls. fillHeight off: a nested layout fills by default and
            // would spread the caption, title and artists over the whole height.
            ColumnLayout {
                id: metaCol
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.alignment: Qt.AlignVCenter
                spacing: MusicStyle.gapSmall
                Item {
                    id: names
                    // The controls below glide between the heights of the two names.
                    readonly property real pairGap: MusicStyle.gapLarge
                    readonly property real pairScale: 0.6
                    readonly property NowPlayingTurnItem from: songTurn.flipped ? nameTwo : nameOne
                    readonly property NowPlayingTurnItem to: songTurn.flipped ? nameOne : nameTwo
                    readonly property real both: (from.height + to.height) * pairScale + pairGap
                    Layout.fillWidth: true
                    Layout.preferredHeight: !songTurn.turning ? from.height
                        : songTurn.paired ? from.height + (both - from.height) * songTurn.ease(0.02, 0.26) + (to.height - both) * songTurn.ease(0.72, 0.96)
                        : from.height + (to.height - from.height) * songTurn.ease(0.05, 0.95)
                    Name { id: nameOne; song: songTurn.one }
                    Name { id: nameTwo; song: songTurn.two }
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
                // Transport on one line: previous · play · next. A press takes width from the
                // neighbour; the corners stay put. Only the side buttons animate their width,
                // play fills what is left.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.sheetMode ? MusicStyle.gapLarge : MusicStyle.npControlsTop
                    spacing: MusicStyle.npTransportGap
                    MusicIconButton {
                        id: npPrev
                        Layout.preferredWidth: stage.controlSize + (npPrev.down ? MusicStyle.npPressGrow : npPlay.down ? -MusicStyle.npPressGrow : 0)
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
                        size: stage.controlSize
                        iconPx: MusicStyle.npPlayIcon
                        buttonRadiusPressed: buttonRadius
                        isEnabled: MusicPlayer.canPrevious
                        onClicked: MusicPlayer.previous()
                    }
                    MusicButton {
                        id: npPlay
                        Layout.fillWidth: true
                        stretch: true
                        kind: "filled"
                        size: stage.controlSize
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
                        Layout.preferredWidth: stage.controlSize + (npNext.down ? MusicStyle.npPressGrow : npPlay.down ? -MusicStyle.npPressGrow : 0)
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
                        size: stage.controlSize
                        iconPx: MusicStyle.npPlayIcon
                        buttonRadiusPressed: buttonRadius
                        isEnabled: MusicPlayer.canNext
                        onClicked: MusicPlayer.next()
                    }
                }
                // Shuffle and repeat close the ends of the seek bar.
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
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicSeekBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: MusicStyle.npSeekHeight
                            positionMs: songTurn.ratio * MusicPlayer.durationMs
                            gliding: songTurn.turning
                            durationMs: MusicPlayer.durationMs
                            mixMarkerMs: MusicMix.playback.active ? MusicMix.playback.nextMixStartMs : -1
                            mixDurationMs: MusicMix.playback.active ? MusicMix.playback.nextMixDurationMs : 0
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
                }
                // An active sleep timer surfaces as a pill that jumps to the queue tab.
                MusicButton {
                    visible: MusicStore.sleepActive
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    symbol: "bedtime"
                    label: MusicStore.sleepShort
                    tooltip: MusicStore.sleepText
                    onClicked: root.showTab("queue")
                }
                // Actions, spread edge to edge; a hidden action takes its gap with it.
                // The panel toggles (lyrics, queue) and the menu live here, so the page needs no header.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: root.sheetMode ? MusicStyle.gapSmall : MusicStyle.npActionsTop
                    spacing: 0
                    MusicLikeButton {
                        id: likeAction
                        item: root.cur
                        visible: !!root.playingId && root.sameSource && (root.isSourceTrack || MusicStore.caps.like)
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        filledWhenLiked: true
                    }
                    Item { Layout.fillWidth: true; visible: likeAction.visible }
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
                    MusicSpeedButton { id: speedAction; size: MusicStyle.npToolbarButton }
                    Item { Layout.fillWidth: true; visible: speedAction.visible }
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
                    // Lyrics and queue: the phone layout has them as tabs at the foot.
                    MusicIconButton {
                        visible: !root.sheetMode
                        symbol: "lyrics"
                        label: Translation.tr("Lyrics")
                        kind: root.shownTab === "lyrics" ? "filled" : "text-neutral"
                        customIconColor: root.shownTab === "lyrics" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        onClicked: root.showTab("lyrics")
                    }
                    Item { Layout.fillWidth: true; visible: !root.sheetMode }
                    MusicIconButton {
                        visible: !root.sheetMode
                        symbol: "queue_music"
                        label: Translation.tr("Queue")
                        kind: root.shownTab === "queue" || root.shownTab === "related" ? "filled" : "text-neutral"
                        customIconColor: root.shownTab === "queue" || root.shownTab === "related" ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        onClicked: root.showTab(root.shownTab === "related" ? "related" : "queue")
                    }
                    Item { Layout.fillWidth: true; visible: root.deskTab.length > 0 }
                    MusicIconButton {
                        visible: root.deskTab.length > 0
                        symbol: root.deskEntry.symbol
                        label: MusicMix.playback.active ? Translation.tr("Live desk") : root.deskEntry.label
                        kind: root.deskOpen ? "filled" : "text-neutral"
                        customIconColor: root.deskOpen ? "transparent" : MusicStyle.colPrimary
                        size: MusicStyle.npToolbarButton
                        iconPx: MusicStyle.npActionIcon
                        onClicked: root.showTab(root.deskEntry.id)
                    }
                    Item { Layout.fillWidth: true; visible: !root.sheetMode }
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
        // The slot opens and the player makes room; the panel keeps its full width and slides
        // in from the page's edge, so its own content never reflows.
        Item {
            Layout.preferredWidth: root.panelWidth * root.panelReveal
            Layout.leftMargin: -MusicStyle.npColumnGap * (1 - root.panelReveal)
            Layout.fillWidth: false
            Layout.fillHeight: true
            clip: root.deskReveal > 0
            visible: root.panelReveal > 0
            enabled: root.inlinePanel
            Loader {
                width: root.panelWidth
                height: parent.height
                opacity: Math.min(1, root.panelReveal * 1.25)
                active: parent.visible && !root.fullPage && !root.panelOverlay
                    && (root.open || root.progress > 0 || root.contentProgress > 0)
                sourceComponent: panel
            }
        }
    }

    // Phone layout: queue, lyrics and related as one strip along the foot of the page.
    NowPlayingSheetTabs {
        id: sheetTabs
        np: root
        visible: root.sheetMode
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: MusicStyle.windowPadding
        // The cover design's foot is its solid surface: the tonal row of its buttons, not glass.
        colBackground: root.coverStyle ? root.npPal.row : MusicStyle.colSecondaryContainer
        colBackgroundHover: root.coverStyle ? Qt.rgba(root.npPal.ink.r, root.npPal.ink.g, root.npPal.ink.b, 0.12) : MusicStyle.colSecondaryContainerHover
        colBackgroundActive: root.coverStyle ? Qt.rgba(root.npPal.ink.r, root.npPal.ink.g, root.npPal.ink.b, 0.22) : MusicStyle.colSecondaryContainerActive
        colContent: root.coverStyle ? root.npPal.tonalInk : MusicStyle.colOnSecondaryContainer
    }
    } // end contentHost

    Rectangle {
        x: -surface.x
        y: -surface.y
        width: root.width
        height: root.height
        visible: root.sheetShown > 0
        opacity: root.sheetShown * root.contentProgress
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            enabled: root.open && root.overlayOpen
            onClicked: root.overlayOpen = false
        }
    }
    Loader {
        id: sheetLoader
        x: root.width - width - MusicStyle.windowPadding - surface.x
        y: MusicStyle.windowPadding - surface.y
        height: Math.max(0, root.height - MusicStyle.windowPadding * 2)
        width: root.single ? Math.max(0, root.width - MusicStyle.windowPadding * 2) : root.panelWidth
        active: root.panelOverlay && (root.sheetWanted || root.sheetProgress > 0)
        visible: root.sheetProgress > 0
        opacity: root.contentProgress
        enabled: root.open && root.overlayOpen
        transform: Translate {
            x: root.sheetMode ? 0 : (1 - root.sheetProgress) * root.sheetTravel
            y: root.sheetMode ? (1 - root.sheetProgress) * root.sheetTravel + root.sheetDrag : 0
        }
        sourceComponent: panel
    }
    } // end surfaceClip

    Keys.onEscapePressed: {
        if (overlayOpen) overlayOpen = false;
        else if (deskOpen && deskCovers) MusicMix.playback.npDeskOpen = false;
        else if (fullPage && MusicStore.nowPlayingTab !== "") MusicStore.nowPlayingTab = "";
        else MusicStore.nowPlayingOpen = false;
    }

    // The live desk is one more tab while the mixer plays. Before that, the same place turns
    // Mix on for whatever is playing.
    readonly property var deskEntry: MusicMix.playback.active
        ? { id: "desk", label: Translation.tr("Desk"), symbol: "instant_mix" }
        : { id: "mix", label: Translation.tr("Mix"), symbol: MusicMix.playback.preparing ? "hourglass_top" : "join_inner" }
    readonly property var deskTab: MusicMix.playback.active || (MusicMix.enabled && MusicPlayer.hasTrack && !MusicPlayer.current?.isEpisode)
        ? [root.deskEntry] : []
    readonly property bool deskOpen: MusicMix.playback.npDeskOpen && MusicMix.playback.active
    // Same animated reveal as the queue side panel so the stage makes room smoothly and
    // switching between Queue/Lyrics/Related and Live Desk cross-slides without snapping.
    // In a small window it overlays on top with a scrim.
    readonly property int deskWidth: 372
    readonly property bool deskCovers: root.width < 900
    readonly property bool deskInline: root.deskOpen && !root.deskCovers && !mixOverlay.showMixQueue && !mixOverlay.showMixLyrics
    property real deskReveal: root.deskInline ? 1 : 0
    Behavior on deskReveal {
        enabled: MusicStyle.animate && root.open && root.progress >= 1 && !root.deskCovers
        NumberAnimation {
            duration: MusicStyle.panelDuration
            easing.type: MusicStyle.motionResize.type
            easing.bezierCurve: MusicStyle.motionResize.bezierCurve
        }
    }
    readonly property real deskSpace: (root.deskWidth + MusicStyle.windowPadding) * root.deskReveal
    function showTab(t) {
        if (t === "mix") { MusicPlayer.toggleQueueMix(); return; }
        if (t === "desk") {
            MusicMix.playback.npDeskOpen = !root.deskOpen;
            if (root.deskOpen) {
                overlayOpen = false;
                MusicStore.nowPlayingTab = "";
            }
            return;
        }
        MusicMix.playback.npDeskOpen = false;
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
    readonly property bool inlinePanel: !root.fullPage && !root.panelOverlay && MusicStore.nowPlayingTab !== ""
    // 0 closed → 1 open. Only the reader's toggles animate, not the player opening on a tab.
    property real panelReveal: inlinePanel ? 1 : 0
    Behavior on panelReveal {
        enabled: MusicStyle.animate && root.open && root.progress >= 1 && !root.fullPage && !root.panelOverlay
        NumberAnimation {
            duration: MusicStyle.panelDuration
            easing.type: MusicStyle.motionResize.type
            easing.bezierCurve: MusicStyle.motionResize.bezierCurve
        }
    }
    // The tab the panel shows: kept while it slides away.
    property string panelTab: "queue"
    onTabChanged: if (tab !== "") panelTab = tab
    readonly property real panelWidth: root.cleanStyle
        ? Math.min(MusicStyle.npCleanPanelWidth, Math.round((root.width - MusicStyle.windowPadding * 2 - MusicStyle.npColumnGap) * 0.42))
        : Math.max(MusicStyle.npPanelMinWidth,
            Math.round((root.width - MusicStyle.windowPadding * 2 - MusicStyle.npColumnGap) * MusicStyle.npPanelRatio))
    // Which panel tab is on screen (inline or overlaid), for the toggles in the actions row.
    readonly property string shownTab: root.fullPage ? MusicStore.nowPlayingTab
        : (root.inlinePanel || (root.panelOverlay && root.overlayOpen)) ? (MusicStore.nowPlayingTab || "queue") : ""

    // Overlaid panel (below npWide), behind a scrim: a column sliding in from the right, or in
    // the phone layout a sheet sliding up from the foot, dragged down by its grabber to close.
    readonly property bool sheetWanted: root.panelOverlay && root.overlayOpen && root.open
    property real sheetProgress: 0
    property real sheetDrag: 0          // px the grabber has pulled the sheet down
    readonly property real sheetTravel: root.sheetMode ? sheetLoader.height + MusicStyle.windowPadding
        : sheetLoader.width + MusicStyle.windowPadding
    readonly property real sheetShown: Math.max(0, root.sheetProgress - root.sheetDrag / Math.max(1, root.sheetTravel))
    onSheetWantedChanged: root.sheetTo(sheetWanted ? 1 : 0)
    function sheetTo(target: real): void {
        sheetAnim.stop();
        const clamped = Math.max(0, Math.min(1, target));
        if (!MusicStyle.animate) {
            root.sheetProgress = clamped;
            return;
        }
        const rem = Math.abs(clamped - root.sheetProgress);
        if (rem <= 0.001) {
            root.sheetProgress = clamped;
            return;
        }
        const motion = clamped > root.sheetProgress ? MusicStyle.motionEnter : MusicStyle.motionExit;
        sheetAnim.from = root.sheetProgress;
        sheetAnim.to = clamped;
        sheetAnim.duration = root._scaledDuration(motion.duration, rem);
        sheetAnim.easing.type = motion.type;
        sheetAnim.easing.bezierCurve = motion.bezierCurve;
        sheetAnim.start();
    }
    // Let go past npSheetDismiss of its height: close from where the hand left it; else spring back.
    function releaseSheetDrag(): void {
        const d = root.sheetDrag;
        if (d <= 0) return;
        if (d > sheetLoader.height * MusicStyle.npSheetDismiss) {
            sheetAnim.stop();
            root.sheetProgress = root.sheetShown;
            root.sheetDrag = 0;
            root.overlayOpen = false;
        } else if (MusicStyle.animate) {
            sheetDragBack.start();
        } else {
            root.sheetDrag = 0;
        }
    }
    NumberAnimation {
        id: sheetAnim
        target: root
        property: "sheetProgress"
    }
    NumberAnimation {
        id: sheetDragBack
        target: root
        property: "sheetDrag"
        to: 0
        duration: MusicStyle.motionSmall.duration
        easing.type: MusicStyle.motionSmall.type
        easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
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
                root.contentProgress; root.width; root.height; root.sheetProgress; root.sheetDrag; root.panelReveal;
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
                    turn: backdrop.turn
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
            readonly property bool cleanLyricsTab: cleanPanelHeader && root.panelTab === "lyrics"
            readonly property bool isSheet: root.sheetMode && root.panelOverlay
            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad
                    : panelRect.isSheet ? 0 : MusicStyle.npPanelPad
                anchors.bottomMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad
                anchors.rightMargin: panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad
                anchors.leftMargin: panelRect.cleanLyricsTab ? MusicStyle.npCleanPanelPadLeft : (panelRect.cleanPanelHeader ? MusicStyle.npCleanPanelPad : MusicStyle.npPanelPad)
                spacing: panelRect.cleanLyricsTab ? MusicStyle.npCleanLyricGap : MusicStyle.gap

                // Phone sheet: the grabber. Drag it down to close; a click closes too.
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: MusicStyle.npSheetGrabber
                    Layout.bottomMargin: -MusicStyle.gap / 2
                    visible: panelRect.isSheet
                    Accessible.role: Accessible.Button
                    Accessible.name: Translation.tr("Close")
                    Rectangle {
                        anchors.centerIn: parent
                        width: 32
                        height: 4
                        radius: 2
                        color: root.coverStyle ? root.npPal.sub : MusicStyle.colOutline
                        opacity: grabDrag.active || grabHover.hovered ? 1 : 0.6
                    }
                    HoverHandler {
                        id: grabHover
                        cursorShape: grabDrag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    }
                    DragHandler {
                        id: grabDrag
                        target: null
                        xAxis.enabled: false
                        onTranslationChanged: {
                            sheetDragBack.stop();
                            root.sheetDrag = Math.max(0, translation.y);
                        }
                        onActiveChanged: if (!active) root.releaseSheetDrag()
                    }
                    TapHandler { onTapped: root.overlayOpen = false }
                }

                // Clean panel header: title + optional Synchronized badge + close button (no duplicate tab chips).
                RowLayout {
                    Layout.fillWidth: true
                    visible: panelRect.cleanPanelHeader
                    spacing: 10
                    MusicText {
                        Layout.fillWidth: true
                        text: root.panelTab === "lyrics" ? Translation.tr("Lyrics")
                            : root.panelTab === "related" ? Translation.tr("Related")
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
                        selectedId: root.panelTab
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
                    sourceComponent: root.panelTab === "lyrics" ? lyricsTab
                        : root.panelTab === "related" ? relatedTab : queueTab
                }
            }
        }
    }
    Component { id: queueTab; NowPlayingQueue {
        scheme: root.panelScheme
        // The stage already has them beside the seek bar; on a phone the sheet covers the stage.
        showModes: root.cleanStyle || root.panelOverlay
    } }
    Component { id: lyricsTab; NowPlayingLyrics { scheme: root.panelScheme; cleanStyle: root.cleanStyle; fadeColor: root.panelOverlay ? MusicStyle.colFloatingSurface : MusicStyle.colLayer1 } }
    Component { id: relatedTab; NowPlayingRelated { scheme: root.panelScheme } }

    // The desk, and the full-page queue and lyrics while the mixer plays.
    readonly property string mixPreset: mixOverlay.presetName
    NowPlayingMixOverlay {
        id: mixOverlay
        anchors.fill: parent
        z: 50
        np: root
    }
}
