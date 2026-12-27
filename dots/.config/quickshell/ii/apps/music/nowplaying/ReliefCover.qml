pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The cover of a song for the relief map, as a texture: a new one fades in over the old one.
// `replace()` is for a cover nobody sees: it changes at once.
Item {
    id: covers
    property string coverUrl: ""
    property bool ready: false
    readonly property bool fading: fade.running
    readonly property alias texture: source
    onCoverUrlChanged: if (covers.ready) covers.show(covers.coverUrl)
    Component.onCompleted: {
        first.url = covers.coverUrl;
        covers.ready = true;
    }
    function replace(url: string): void {
        fade.stop();
        covers.ready = false;
        covers.coverUrl = url;
        covers.ready = true;
        const on = covers.current === 0 ? first : second, off = covers.current === 0 ? second : first;
        off.opacity = 0;
        off.url = "";
        on.opacity = 1;
        on.url = url;
    }

    property int current: 0
    function show(url: string): void {
        const below = covers.current === 0 ? first : second, above = covers.current === 0 ? second : first;
        // Changed again before it arrived: the one on screen stays below.
        if (!below.settled && above.settled) { below.url = url; return; }
        fade.stop();
        above.opacity = 0;
        above.z = 1;
        below.z = 0;
        below.opacity = 1;
        above.url = url;
        covers.current = 1 - covers.current;
        covers.reveal();
    }
    function reveal(): void {
        const above = covers.current === 0 ? first : second;
        if (!above.settled || above.opacity === 1) return;
        if (!MusicStyle.animate) { above.opacity = 1; return; }
        fade.target = above;
        fade.restart();
    }
    NumberAnimation {
        id: fade
        property: "opacity"
        to: 1
        duration: 300
        easing.type: Easing.OutCubic
    }
    Item {
        id: pile
        width: 640
        height: 640
        Art { id: first }
        Art { id: second; opacity: 0 }
    }
    ShaderEffectSource {
        id: source
        width: pile.width
        height: pile.height
        sourceItem: pile
        hideSource: true
        visible: false
    }

    component Art: Item {
        id: art
        property string url: ""
        property bool small: true          // the resized address; some servers only have the full one
        readonly property string full: MusicStyle.normalizeImageUrl(art.url)
        readonly property string sized: MusicStyle.thumb(art.url, 720)
        readonly property bool missing: art.full.length === 0 || (image.status === Image.Error && (!art.small || art.sized === art.full))
        readonly property bool settled: art.missing || image.status === Image.Ready
        anchors.fill: parent
        onUrlChanged: art.small = true
        onSettledChanged: covers.reveal()
        Rectangle {
            anchors.fill: parent
            color: MusicStyle.colTertiaryContainer
            MusicIcon {
                anchors.centerIn: parent
                symbol: "music_note"
                size: 260
                color: MusicStyle.colOnTertiaryContainer
            }
        }
        Image {
            id: image
            anchors.fill: parent
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation { duration: 220 }
            }
            source: art.small ? art.sized : art.full
            sourceSize: Qt.size(720, 720)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            onStatusChanged: if (status === Image.Error && art.small && art.sized !== art.full) art.small = false
        }
    }
}
