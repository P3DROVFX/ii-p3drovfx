pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.music

// Inline Relief lyrics over the topography:
// - Shows strictly 3 focused paragraphs (previous, current, next) with large hero typography
//   and smooth depth blur.
// - Verse transitions use the same staggered chain ripple + soft overshoot bounce as
//   MediaModeLyrics (fixed row slots + accumulated chainOffset so rapid changes never cancel
//   or snap back).
// - Gently sways with the topography drift and bass rhythm (clamped inside safe margins),
//   while reliefLyricsWave.frag refracts and reflects each circular bass wave from the cover.
Item {
    id: root
    required property NowPlayingClock clock
    required property ReliefMap map
    property point pageOrigin: Qt.point(0, 0)
    // In a mix the lyrics go to the new song while they are hidden, and not when the engine is done
    // with the old one: they are back before that.
    property var coming: null
    readonly property real ms: root.coming ? comingClock.ms : root.clock.ms
    NowPlayingClock {
        id: comingClock
        active: root.coming !== null
        source: MusicMix.playback.incomingPositionMs
        limit: 0
    }

    // Providers, translation and the menus are the lyrics tab's own.
    NowPlayingLyrics {
        id: lyrics
        headless: true
        coming: root.coming
        comingMs: MusicMix.playback.incomingPositionMs
        visible: false
        width: 0
        height: 0
    }
    readonly property bool synced: lyrics.showSynced
    readonly property var lines: root.synced
        ? Array.from(lyrics.isSourceTrack ? lyrics.sourceSyncedLines : LyricsService.syncedLines)
        : lyrics.showPlain ? Array.from(lyrics.shownLines).map(t => ({ text: t })) : []
    readonly property int current: {
        if (!root.synced) return -1;
        const at = root.ms / 1000 + lyrics.lyricsOffsetSec + 0.05;
        let i = -1;
        while (i + 1 < root.lines.length && root.lines[i + 1].time <= at) i++;
        return i;
    }
    function textAt(i: int): string {
        const text = String(root.lines[i]?.text ?? "").trim();
        return text || (root.synced ? "♪" : " ");
    }

    // 3-paragraph layout geometry: fixed row height eliminates layout-reflow fights during
    // verse transitions, matching MediaModeLyrics.
    readonly property real heroFontSize: root.width < 420 ? 44 : Math.max(54, Math.min(72, Math.round(root.width * 0.105)))
    readonly property real rowHeight: Math.max(110, Math.min(188, Math.round(root.height / 3.05)))
    readonly property real viewportEdgePadding: Math.max(0, (root.height - root.rowHeight) / 2)
    readonly property real sideScale: 0.56
    readonly property int maxBlur: 12

    // Song cadence for adaptive chain duration (same formula as MediaModeLyrics).
    readonly property real songPaceMs: {
        const ls = root.lines;
        if (!ls || ls.length < 3 || !root.synced) return 0;
        const gaps = [];
        for (let i = 1; i < ls.length; i++) {
            const g = (Number(ls[i].time) - Number(ls[i - 1].time)) * 1000;
            if (isFinite(g) && g > 120 && g < 20000) gaps.push(g);
        }
        if (gaps.length === 0) return 0;
        gaps.sort((a, b) => a - b);
        return gaps[Math.floor(gaps.length / 2)];
    }
    function chainDurationFor(index: int): int {
        const ls = root.lines;
        const line = ls[index];
        const nextLine = ls[index + 1];
        let paceMs = root.songPaceMs > 0 ? root.songPaceMs : 1100;
        if (line && nextLine && root.synced) {
            const d = (Number(nextLine.time) - Number(line.time)) * 1000;
            if (isFinite(d) && d > 0) paceMs = root.songPaceMs > 0 ? Math.min(d, root.songPaceMs * 1.35) : d;
        }
        const raw = Math.max(520, Math.min(1150, paceMs * 0.72));
        return Math.round(raw * (Appearance.animMultiplier > 0 ? Appearance.animMultiplier : 1));
    }

    // Smootherstep for crisp center focus transitions.
    function focusEasing(linearFocus: real): real {
        const t = Math.max(0, Math.min(1, linearFocus));
        return t * t * t * (t * (t * 6 - 15) + 10);
    }

    // Staggered chain ripple state shared with delegates (identical to MediaModeLyrics).
    property bool browsing: false
    property real chainDelta: 0
    property int chainDirection: 1
    property bool chainActive: false
    property double chainStartMs: 0
    property int chainDuration: 760
    readonly property int chainStaggerMs: 75
    readonly property int chainMaxRank: 4
    readonly property real bounceLevel: 1.08
    signal chainStarted()
    signal chainCancelled()

    Timer {
        id: chainSettleTimer
        repeat: false
        onTriggered: root.chainActive = false
    }

    function targetContentY(index: int): real {
        if (root.lines.length === 0) return lyricsList.originY;
        const clamped = Math.max(0, Math.min(root.lines.length - 1, index));
        return lyricsList.originY + clamped * root.rowHeight;
    }

    function startRowChain(deltaY: real): void {
        const limit = root.rowHeight * 2.2;
        root.chainDelta = Math.max(-limit, Math.min(limit, deltaY));
        root.chainDirection = deltaY >= 0 ? 1 : -1;
        root.chainDuration = root.chainDurationFor(Math.max(0, root.current));
        root.chainStartMs = Date.now();
        root.chainActive = true;
        chainSettleTimer.interval = root.chainDuration
            + root.chainMaxRank * root.chainStaggerMs + 80;
        chainSettleTimer.restart();
        root.chainStarted();
    }

    function settleRows(): void {
        chainSettleTimer.stop();
        root.chainActive = false;
        root.chainCancelled();
    }

    function centerCurrentLine(animated: bool): void {
        if (!root.synced || root.browsing || root.rowHeight <= 0) return;
        const idx = root.current >= 0 ? root.current : 0;
        const targetY = root.targetContentY(idx);
        const deltaY = targetY - lyricsList.contentY;
        lyricsList.contentY = targetY;

        if (!animated || !MusicStyle.animate || root.current < 0) {
            root.settleRows();
            return;
        }
        if (Math.abs(deltaY) > 0.5) root.startRowChain(deltaY);
    }

    function browse(): void {
        if (!root.synced) return;
        if (!root.browsing) {
            root.browsing = true;
            root.settleRows();
        }
    }

    function resume(): void {
        root.browsing = false;
        root.centerCurrentLine(true);
    }

    property string shownId: ""
    NumberAnimation {
        id: arrive
        target: swayHost
        property: "opacity"
        from: 0
        to: 1
        duration: 420
        easing.type: Easing.OutCubic
    }

    onCurrentChanged: {
        if (!root.browsing) root.centerCurrentLine(true);
    }
    onRowHeightChanged: {
        root.settleRows();
        Qt.callLater(() => root.centerCurrentLine(false));
    }
    onLinesChanged: {
        const id = lyrics.videoId;
        if (root.shownId && root.shownId !== id && MusicStyle.animate) arrive.restart();
        root.shownId = id;
        root.browsing = false;
        root.settleRows();
        Qt.callLater(() => root.centerCurrentLine(false));
    }
    Component.onCompleted: Qt.callLater(() => root.centerCurrentLine(false))

    // Gentle low-frequency sway synchronized with the topography's drift & bass rhythm.
    // Bounded strictly within ±7 px / ±0.45° so text stays easy to read and never clips.
    readonly property real swayEnergy: (MusicStyle.animate && root.map && (root.map.playing || root.map.pulse > 0.01))
        ? Math.min(1, 0.25 + root.map.pulse * 0.75 + root.map.beat * 0.35)
        : 0
    readonly property real swayTime: root.map ? root.map.time : 0
    readonly property real swayX: Math.sin(root.swayTime * 1.4) * 5.0 * root.swayEnergy
    readonly property real swayY: (Math.cos(root.swayTime * 1.1) * 4.0 + (root.map ? root.map.beat * 2.5 : 0)) * root.swayEnergy
    readonly property real swayAngle: Math.sin(root.swayTime * 0.85) * 0.45 * root.swayEnergy

    Item {
        id: swayHost
        anchors.fill: parent
        transform: [
            Translate {
                x: root.swayX
                y: root.swayY
            },
            Rotation {
                origin.x: swayHost.width * 0.35
                origin.y: swayHost.height * 0.5
                angle: root.swayAngle
            }
        ]

        ListView {
            id: lyricsList
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            clip: true
            boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
            model: root.lines.length
            currentIndex: -1
            reuseItems: false
            onDraggingChanged: if (dragging) root.browse()
            onFlickingChanged: if (flicking) root.browse()

            TouchpadScrollHandler {
                flickable: lyricsList
                forceEnabled: true
                bounce: MusicStyle.scrollBounce
                onScrolled: root.browse()
            }

            header: Item {
                width: lyricsList.width
                height: root.synced ? root.viewportEdgePadding : 24
            }
            footer: Item {
                width: lyricsList.width
                height: root.synced ? root.viewportEdgePadding : 48
            }

            delegate: Item {
                id: lyricRow
                required property int index

                property real chainOffset: 0
                readonly property string text: root.textAt(index)
                readonly property bool isCurrent: index === root.current
                readonly property string translated: isCurrent ? (lyrics.translations?.[text] ?? "") : ""

                // Continuous viewport-relative position (drives smooth focus, scale, blur, and 3-row window).
                readonly property real centerYInViewport: y - lyricsList.contentY + height * 0.5 + chainOffset
                readonly property real signedDistRows: root.rowHeight > 0
                    ? (centerYInViewport - lyricsList.height * 0.5) / root.rowHeight
                    : 0
                readonly property real distRows: Math.abs(signedDistRows)
                readonly property real focusFactor: root.synced && !root.browsing
                    ? root.focusEasing(1 - Math.min(1, distRows))
                    : 1.0

                // Strictly 3 paragraphs visible while following (prev ≈ -1, current ≈ 0, next ≈ +1);
                // rows beyond ±1.15 dissolve smoothly to 0 so no 4th paragraph peeks in.
                readonly property real windowFade: !root.synced || root.browsing
                    ? 1.0
                    : Math.max(0, Math.min(1, 1 - (distRows - 1.02) / 0.32))
                readonly property real targetOpacity: !root.synced || root.browsing
                    ? 0.92
                    : (signedDistRows < -0.15
                        ? (0.38 + 0.62 * focusFactor)
                        : (0.56 + 0.44 * focusFactor)) * windowFade
                readonly property real targetBlur: !root.synced || root.browsing || !MusicStyle.animate
                    ? 0
                    : (signedDistRows < -0.15
                        ? (1 - focusFactor) * 7.2
                        : (1 - focusFactor) * 5.2)
                readonly property real rowScale: !root.synced || root.browsing
                    ? 0.52
                    : (root.sideScale + (1.0 - root.sideScale) * focusFactor)

                width: lyricsList.width
                height: root.synced ? root.rowHeight : Math.max(48, wordsCol.implicitHeight + 16)

                function beginChain(): void {
                    chainAnimation.stop();
                    const limit = root.rowHeight * 2.2;
                    lyricRow.chainOffset = Math.max(-limit, Math.min(limit,
                        lyricRow.chainOffset + root.chainDelta));

                    const lead = root.chainDirection > 0
                        ? root.current - 1 : root.current + 1;
                    const rank = Math.min(root.chainMaxRank, Math.max(0,
                        root.chainDirection > 0 ? lyricRow.index - lead : lead - lyricRow.index));
                    const elapsed = Date.now() - root.chainStartMs;
                    chainAnimation.startDelay = Math.max(0, Math.round(
                        rank * root.chainStaggerMs - elapsed));
                    chainAnimation.restart();
                }

                function settle(): void {
                    chainAnimation.stop();
                    lyricRow.chainOffset = 0;
                }

                Component.onCompleted: {
                    if (root.chainActive) beginChain();
                }

                Connections {
                    target: root
                    function onChainStarted() { lyricRow.beginChain(); }
                    function onChainCancelled() { lyricRow.settle(); }
                }

                SequentialAnimation {
                    id: chainAnimation
                    property int startDelay: 0
                    PauseAnimation { duration: chainAnimation.startDelay }
                    NumberAnimation {
                        target: lyricRow
                        property: "chainOffset"
                        to: 0
                        duration: root.chainDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: [0.45, 0.12, 0.45, root.bounceLevel, 1, 1]
                    }
                }

                Item {
                    id: rowVisual
                    anchors.fill: parent
                    opacity: lyricRow.targetOpacity
                    visible: opacity > 0.005
                    transform: Translate { y: lyricRow.chainOffset }

                    Column {
                        id: wordsCol
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        spacing: 6
                        transformOrigin: Item.Left
                        scale: lyricRow.rowScale

                        Text {
                            id: words
                            width: parent.width
                            text: lyricRow.text
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: MusicStyle.reliefInk
                            renderType: Text.QtRendering
                            renderTypeQuality: Text.VeryHighRenderTypeQuality
                            lineHeightMode: Text.FixedHeight
                            lineHeight: Math.round(root.heroFontSize * 1.06)
                            font.family: MusicStyle.fontTitle
                            font.pixelSize: root.heroFontSize
                            font.letterSpacing: -root.heroFontSize * 0.022
                            font.variableAxes: MusicStyle.axesReliefVerse
                        }

                        MusicText {
                            visible: lyricRow.translated.length > 0
                            width: parent.width
                            text: lyricRow.translated
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: MusicStyle.reliefInk
                            opacity: 0.85
                            font.pixelSize: Math.round(root.heroFontSize * 0.34)
                            font.weight: Font.DemiBold
                        }
                    }

                    layer.enabled: lyricRow.targetBlur > 0.15 && rowVisual.visible
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        blurMax: root.maxBlur
                        blur: Math.min(1.0, lyricRow.targetBlur / root.maxBlur)
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.synced && lyricRow.windowFade > 0.05
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const targetSec = Math.max(0, Number(root.lines[lyricRow.index]?.time ?? 0));
                        const seekMs = Math.max(0, (targetSec - lyrics.lyricsOffsetSec) * 1000);
                        root.browsing = false;
                        MusicPlayer.seek(seekMs);
                        root.centerCurrentLine(true);
                    }
                }
            }
        }
    }

    // Optical bass-wave lens & topography wave reflection over the lyrics text.
    ShaderEffectSource {
        id: viewSource
        anchors.fill: swayHost
        sourceItem: swayHost
        hideSource: MusicStyle.animate
        visible: false
        smooth: true
    }
    ShaderEffect {
        anchors.fill: swayHost
        visible: MusicStyle.animate
        property var source: viewSource
        property vector2d size: Qt.vector2d(width, height)
        property vector2d origin: Qt.vector2d(root.pageOrigin.x, root.pageOrigin.y)
        property vector2d peak: root.map ? root.map.peak : Qt.vector2d(0, 0)
        property real peakRadius: root.map ? Math.max(1, root.map.peakRadius) : 1
        property real grain: root.map ? root.map.grain : 1
        property real pulse: root.map ? root.map.pulse : 0
        property real beat: root.map ? root.map.beat : 0
        property vector4d swells: root.map ? root.map.swells : Qt.vector4d(0, 0, 0, 0)
        property color inkColor: MusicStyle.reliefInk
        fragmentShader: Qt.resolvedUrl("shaders/reliefLyricsWave.frag.qsb")
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        visible: lyrics.searching || lyrics.instrumental || lyrics.notFound
        text: lyrics.searching ? Translation.tr("Searching for lyrics") : lyrics.instrumental ? Translation.tr("Instrumental") : Translation.tr("Lyrics unavailable for this song")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: MusicStyle.reliefInk
        font.family: MusicStyle.fontTitle
        font.pixelSize: 32
        font.letterSpacing: -0.6
        font.variableAxes: MusicStyle.axesReliefText
    }

    ReliefButton {
        map: root.map
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        opacity: root.browsing ? 1 : 0
        visible: opacity > 0
        symbol: "my_location"
        iconPx: 20
        pad: 18
        text: Translation.tr("Back to the current line")
        onClicked: root.resume()
    }

    // The two menus of the lyrics tab.
    Item { id: menuAt; width: 1; height: 1 }
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: point => {
            menuAt.x = point.position.x;
            menuAt.y = point.position.y;
            MusicStore.openActions([[
                { icon: "lyrics", label: Translation.tr("Lyrics source"), run: () => Qt.callLater(() => lyrics.isSourceTrack ? lyrics.openCustomMenu(menuAt) : lyrics.openSources(menuAt)) },
                { icon: "translate", label: Translation.tr("Translate lyrics"), run: () => Qt.callLater(() => lyrics.openTranslation(menuAt)) }
            ]], menuAt);
        }
    }
}
