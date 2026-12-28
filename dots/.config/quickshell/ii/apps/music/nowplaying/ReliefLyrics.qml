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
    readonly property int current: {
        if (!root.synced) return -1;
        const at = root.clock.ms / 1000 + lyrics.lyricsOffsetSec + 0.05;
        let i = -1;
        while (i + 1 < root.lines.length && root.lines[i + 1].time <= at) i++;
        return i;
    }
    function textAt(i: int): string {
        const text = String(root.lines[i]?.text ?? "").trim();
        return text || (root.synced ? "♪" : " ");
    }

    // Verses that would need a third line are set smaller; past 42 px they get the line.
    property int verseSize: 66
    Text {
        id: probe
        visible: false
        width: root.width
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
            y = row.place + row.implicitHeight + (row.now ? 14 : 0) + 14;
        }
        root.total = y;
        root.followVerse();
        if (!root.placed) firstLook.start();
    }
    // Timers and not Qt.callLater, which would still run after the panel is gone.
    Timer { id: later; interval: 0; onTriggered: root.place() }
    Timer { id: firstLook; interval: 0; onTriggered: root.placed = true }
    function followVerse(): void {
        if (root.browsing || !root.synced) return;
        const to = Math.max(0, (rows.itemAt(root.current)?.place ?? root.verseAt) - root.verseAt);
        if (!root.placed || !MusicStyle.animate) {
            glide.stop();
            view.contentY = to;
        } else if (!glide.running || glide.to !== to) {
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
    // The lyrics of the next song come in softly instead of taking the place of these at once.
    property string shownId: ""
    NumberAnimation {
        id: arrive
        target: view
        property: "opacity"
        from: 0
        to: 1
        duration: 450
        easing.type: Easing.OutCubic
    }
    onLinesChanged: {
        const id = MusicPlayer.current?.videoId ?? "";
        if (root.shownId && root.shownId !== id && MusicStyle.animate) arrive.restart();
        root.shownId = id;
        root.placed = false;
        root.browsing = false;
        view.contentY = 0;
        root.sizeVerse();
        later.restart();
    }

    Flickable {
        id: view
        anchors.fill: parent
        contentHeight: Math.max(height, root.synced ? root.lastTop - root.verseAt + height : root.total)
        boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
        onMovementStarted: root.browse()
        TouchpadScrollHandler {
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
            Item {
                id: line
                required property int index
                readonly property bool now: index === root.current
                readonly property int far: index - root.current
                readonly property int size: !root.synced ? 28 : now ? root.verseSize : far === 1 ? 30 : far === 2 ? 28 : 26
                readonly property string text: root.textAt(index)
                readonly property string translated: now ? lyrics.translations?.[text] ?? "" : ""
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
                y: place
                width: view.width
                height: implicitHeight
                implicitHeight: words.implicitHeight + (other.visible ? other.implicitHeight + 6 : 0)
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
                    width: parent.width
                    text: line.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: line.now && root.verseSize > 42 ? 2 : 4
                    elide: Text.ElideRight
                    color: MusicStyle.reliefInk
                    renderType: Text.QtRendering
                    renderTypeQuality: Text.VeryHighRenderTypeQuality
                    lineHeightMode: Text.FixedHeight
                    lineHeight: line.now ? Math.round(line.size * 68 / 66) : line.size + 8
                    font.family: MusicStyle.fontTitle
                    font.pixelSize: line.size
                    font.letterSpacing: -line.size * 0.02
                    font.variableAxes: line.now ? MusicStyle.axesReliefVerse : MusicStyle.axesReliefText
                    // The type is set at its new size at once and grows into it by scale: no
                    // glyphs are made for the sizes between.
                    transformOrigin: Item.TopLeft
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
                    y: words.implicitHeight + 6
                    width: parent.width
                    visible: line.translated.length > 0
                    text: line.translated
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: MusicStyle.reliefInk
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.synced
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const targetSec = Math.max(0, Number(root.lines[line.index]?.time ?? 0));
                        const seekMs = Math.max(0, (targetSec - lyrics.lyricsOffsetSec) * 1000);
                        root.browsing = false;
                        MusicPlayer.seek(seekMs);
                        root.followVerse();
                    }
                }
            }
        }
    }

    Text {
        width: parent.width
        visible: lyrics.searching || lyrics.instrumental || lyrics.notFound
        text: lyrics.searching ? Translation.tr("Searching for lyrics") : lyrics.instrumental ? Translation.tr("Instrumental") : Translation.tr("Lyrics unavailable for this song")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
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
