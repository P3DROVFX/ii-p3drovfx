import QtQuick
import qs.music

// One song on the relief map: its cover and the pair of colours made from it.
NowPlayingSong {
    id: root
    readonly property alias cover: art.texture
    readonly property bool fading: art.fading
    readonly property bool tinted: palette.sampled && palette.coverUrl.length > 0
    property color base: root.tinted ? root.solid(palette.m3.m3primaryContainer) : root.solid(MusicStyle.colPrimaryContainer)
    property color ink: root.tinted ? root.solid(palette.m3.m3onPrimaryContainer) : root.solid(MusicStyle.colOnPrimaryContainer)
    Behavior on base { enabled: MusicStyle.animate; ColorAnimation { duration: 400 } }
    Behavior on ink { enabled: MusicStyle.animate; ColorAnimation { duration: 400 } }
    function solid(c: color): color { return Qt.rgba(c.r, c.g, c.b, 1); }

    // `seen`: the old cover is on screen, so the new one fades in over it.
    function load(track: var, seen: bool): void {
        const url = String(track?.coverUrl || track?.thumbnail || "");
        root.track = track;
        const ms = Number(track?.durationMs || Number(track?.duration || 0) * 1000) || 0;
        if (ms > 0) root.durationMs = ms;
        if (url === art.coverUrl) return;
        if (seen) art.coverUrl = url;
        else art.replace(url);
    }
    ReliefCover { id: art }
    NowPlayingPalette { id: palette; coverUrl: art.coverUrl }
}
