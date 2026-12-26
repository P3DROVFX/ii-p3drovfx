pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.modules.common.widgets
import qs.services
import qs.music

// Lyrics of the relief Now Playing: the verse being sung is big and sharp, the ones around it
// go out of focus with distance. Scrolling by hand brings every line into focus and stops
// following until the reader asks for the current verse again. A verse plays from it when
// clicked; right click has the lyrics source and the translation.
Item {
    id: root
    required property NowPlayingClock clock
    required property ReliefMap map

    // Providers, translation and the menus are the lyrics tab's own.
    NowPlayingLyrics {
        id: lyrics
        headless: true
        visible: false
        width: 0
        height: 0
    }
    readonly property bool synced: lyrics.showSynced
    readonly property var lines: root.synced
        ? Array.from(lyrics.isSourceTrack ? lyrics.sourceSyncedLines : LyricsService.syncedLines)
        : lyrics.showPlain ? Array.from(lyrics.shownLines).map(t => ({ text: t })) : []
    readonly property real effectiveSec: Math.max(0, root.clock.ms / 1000 + lyrics.lyricsOffsetSec)
    readonly property int current: {
        if (!root.synced || root.lines.length === 0) return -1;
        const at = root.effectiveSec + 0.05;
        let i = -1;
        while (i + 1 < root.lines.length && Number(root.lines[i + 1]?.time ?? 0) <= at) i++;
        return i;
    }
    readonly property string _linesSignature: {
        const ls = root.lines || [];
        if (ls.length === 0) return root.synced ? "s:0" : "p:0";
        const first = ls[0];
        const last = ls[ls.length - 1];
        return (root.synced ? "s:" : "p:") + ls.length + ":"
            + (first?.time ?? "") + ":" + (first?.text ?? "") + ":"
            + (last?.time ?? "") + ":" + (last?.text ?? "");
    }
    property string _lastSignature: ""

    function textAt(i: int): string {
        const text = String(root.lines[i]?.text ?? "").trim();
        return text || (root.synced ? "♪" : " ");
    }

    // Controlled reading width so centered verses and translations stay balanced at any resolution.
    readonly property real contentMaxW: Math.max(120, Math.min(root.width - 28, 560))
    readonly property real contentOffsetX: Math.round((root.width - contentMaxW) * 0.5)

    // Verses that would need a third line are set smaller; past 42 px they get the line.
    property int verseSize: 66
    Text {
        id: probe
        visible: false
        width: root.contentMaxW
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: MusicStyle.fontTitle
        font.letterSpacing: -1.3
        font.variableAxes: MusicStyle.axesReliefVerse
    }
    function sizeVerse(): void {
        if (root.current < 0) return;
        probe.text = root.textAt(root.current);
        for (const size of [66, 58, 50, 42]) {
            root.verseSize = size;
            probe.font.pixelSize = size;
            if (probe.lineCount <= 2) break;
        }
    }

    // Where each line goes. They are placed here, not in a Column, so all of them travel
    // together with the scroll when the verse changes.
    readonly property int verseAt: 106      // top of the current verse in the panel
    property bool browsing: false
    property bool placed: false             // the first layout does not animate
    property real total: 0
    property real lastTop: 0
    function place(): void {
        if (rows.count !== root.lines.length || root.width <= 0) return;
        let y = root.synced ? root.verseAt - 10 : 0;
        for (let i = 0; i < rows.count; i++) {
            const row = rows.itemAt(i);
            if (!row) return;
            row.place = y + (row.now ? 10 : 0);
            root.lastTop = row.place;
            y = row.place + row.implicitHeight + (row.now ? 16 : 14);
        }
        root.total = y;
        root.followVerse();
        if (!root.placed && rows.count > 0) firstLook.start();
    }
    // Timers and not Qt.callLater, which would still run after the panel is gone.
    Timer { id: later; interval: 0; onTriggered: root.place() }
    Timer { id: firstLook; interval: 0; onTriggered: root.placed = true }
    function followVerse(): void {
        if (root.browsing || !root.synced) return;
        if (root.lines.length === 0) return;
        if (root.current < 0) {
            // Never bounce back to contentY = 0 mid-song if past the opening line timestamp!
            const firstTime = Number(root.lines[0]?.time ?? 0);
            if (root.effectiveSec > firstTime + 0.5) return;
            reliefScroll.stop();
            glide.stop();
            view.contentY = 0;
            return;
        }
        const row = rows.itemAt(root.current);
        if (!row) return;
        const maxY = Math.max(0, view.contentHeight - view.height);
        const to = Math.max(0, Math.min(maxY, row.place - root.verseAt));
        reliefScroll.stop();
        if (!root.placed || !MusicStyle.animate) {
            glide.stop();
            view.contentY = to;
        } else if (Math.abs(view.contentY - to) > 0.5 && (!glide.running || Math.abs(glide.to - to) > 0.5)) {
            glide.to = to;
            glide.restart();
        }
    }
    function browse(): void {
        glide.stop();
        if (root.synced) root.browsing = true;
    }
    function resume(): void {
        root.browsing = false;
        reliefScroll.stop();
        root.followVerse();
    }
    onCurrentChanged: {
        root.sizeVerse();
        later.restart();
    }
    onWidthChanged: {
        root.sizeVerse();
        later.restart();
    }
    on_LinesSignatureChanged: {
        if (root._linesSignature === root._lastSignature) return;
        root._lastSignature = root._linesSignature;
        glide.stop();
        reliefScroll.stop();
        root.placed = false;
        root.browsing = false;
        // Only reset to top when empty, unsynced, or genuinely at the start of the song.
        if (!root.synced || root.lines.length === 0 || (root.current < 0 && root.effectiveSec < 1.0)) {
            view.contentY = 0;
        }
        root.sizeVerse();
        later.restart();
    }

    Flickable {
        id: view
        anchors.fill: parent
        contentHeight: Math.max(height, root.synced ? Math.max(root.total, root.lastTop - root.verseAt + height) : root.total)
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        onMovementStarted: if (view.dragging || view.flicking) root.browse()
        TouchpadScrollHandler {
            id: reliefScroll
            flickable: view
            forceEnabled: true
            bounce: MusicStyle.scrollBounce
            onScrolled: root.browse()
        }
        NumberAnimation {
            id: glide
            target: view
            property: "contentY"
            duration: 520
            easing.type: Easing.OutQuint
        }

        Repeater {
            id: rows
            model: root.lines.length
            onCountChanged: later.restart()
            Item {
                id: line
                required property int index
                readonly property bool now: index === root.current
                readonly property int far: index - root.current
                readonly property int size: !root.synced ? 28 : now ? root.verseSize : far === 1 ? 30 : far === 2 ? 28 : 26
                readonly property string text: root.textAt(index)
                readonly property string translated: now ? (lyrics.translations?.[text] ?? "") : ""
                readonly property bool hasTranslation: translated.length > 0
                property real place: 0
                // The next verse is as sharp as this one.
                readonly property real blurTo: !root.synced || root.browsing || now || far === 1 || !MusicStyle.animate ? 0
                    : Math.abs(far) <= (far > 0 ? 2 : 1) ? 0.7 : 1.6
                property real blurred: blurTo
                readonly property real clarity: !root.synced || root.browsing || now || far === 1 ? 1
                    : Math.abs(far) <= (far > 0 ? 2 : 1) ? 0.95 : 0.85
                // Lines leave at the panel's edges by fading, never cut.
                readonly property real seenAt: y - view.contentY
                readonly property real edge: Math.max(0, Math.min(1, 1 + seenAt / 28, 1 + (view.height - seenAt - implicitHeight) / 28))
                readonly property real wordsH: Math.ceil(Math.max(words.implicitHeight, words.paintedHeight))
                readonly property real transGap: hasTranslation ? (now ? 12 : 8) : 0
                readonly property real transH: hasTranslation ? Math.ceil(Math.max(other.implicitHeight, other.paintedHeight)) : 0
                readonly property real bottomPad: now ? (hasTranslation ? 18 : 12) : 6
                y: place
                width: view.width
                height: implicitHeight
                // IMPORTANT: depends on hasTranslation (not other.visible!), so offscreen rows
                // (where line.visible === false) keep their exact true layout height.
                implicitHeight: wordsH + transGap + transH + bottomPad
                opacity: clarity * edge
                visible: edge > 0
                Accessible.role: Accessible.ListItem
                Accessible.name: text
                onImplicitHeightChanged: later.restart()
                Component.onCompleted: later.restart()
                Behavior on y {
                    enabled: MusicStyle.animate && root.placed
                    NumberAnimation { duration: 520; easing.type: Easing.OutQuint }
                }
                Behavior on blurred { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

                Text {
                    id: words
                    x: root.contentOffsetX
                    width: root.contentMaxW
                    text: line.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    maximumLineCount: line.now && root.verseSize > 42 ? 2 : 4
                    elide: Text.ElideRight
                    color: MusicStyle.reliefInk
                    renderType: Text.QtRendering
                    renderTypeQuality: Text.VeryHighRenderTypeQuality
                    lineHeightMode: Text.FixedHeight
                    lineHeight: line.now ? Math.round(line.size * 1.16) : Math.round(line.size * 1.26)
                    font.family: MusicStyle.fontTitle
                    font.pixelSize: line.size
                    font.letterSpacing: -line.size * 0.02
                    font.variableAxes: line.now ? MusicStyle.axesReliefVerse : MusicStyle.axesReliefText
                    onPaintedHeightChanged: later.restart()
                    // The type is set at its new size at once and grows into it by scale from top center.
                    transformOrigin: Item.Top
                    property int was: 0
                    readonly property int size: line.size
                    onSizeChanged: {
                        if (size === was) return;
                        if (was > 0 && root.placed && MusicStyle.animate && line.visible) {
                            grow.from = was / size * scale;
                            grow.restart();
                        }
                        was = size;
                    }
                    NumberAnimation {
                        id: grow
                        target: words
                        property: "scale"
                        to: 1
                        duration: 420
                        easing.type: Easing.OutQuint
                    }
                    layer.enabled: line.blurred > 0.05 && line.visible
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        blurMax: 8
                        blur: line.blurred * 2.4 / 8
                    }
                }
                MusicText {
                    id: other
                    x: root.contentOffsetX
                    y: line.wordsH + line.transGap
                    width: root.contentMaxW
                    visible: line.hasTranslation
                    text: line.translated
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: 1.24
                    color: MusicStyle.reliefInk
                    opacity: 0.86
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                    onPaintedHeightChanged: later.restart()
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.synced
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const targetSec = Math.max(0, Number(root.lines[line.index]?.time ?? 0));
                        const seekMs = Math.max(0, (targetSec - lyrics.lyricsOffsetSec) * 1000);
                        root.browsing = false;
                        reliefScroll.stop();
                        glide.stop();
                        MusicPlayer.seek(seekMs);
                        root.clock.ms = seekMs;
                        if (!lyrics.isSourceTrack) LyricsService.reanchor(targetSec);
                        later.restart();
                    }
                }
            }
        }
    }

    Text {
        x: root.contentOffsetX
        width: root.contentMaxW
        anchors.verticalCenter: parent.verticalCenter
        visible: lyrics.searching || lyrics.instrumental || lyrics.notFound
        text: lyrics.searching ? Translation.tr("Searching for lyrics") : lyrics.instrumental ? Translation.tr("Instrumental") : Translation.tr("Lyrics unavailable for this song")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        color: MusicStyle.reliefInk
        font.family: MusicStyle.fontTitle
        font.pixelSize: 30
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
