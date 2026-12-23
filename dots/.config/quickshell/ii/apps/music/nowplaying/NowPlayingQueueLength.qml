import QtQuick
import qs.services
import qs.music

// How many songs are still to play, and how long they last when every length is known.
QtObject {
    id: root
    readonly property string text: {
        void MusicPlayer.queueVersion;
        const tail = Array.isArray(MusicPlayer.windowTail) ? MusicPlayer.windowTail : [];
        let songs = tail.length, ms = 0, known = true;
        const add = row => {
            const d = Number(row?.durationMs || 0);
            if (d > 0) ms += d; else known = false;
        };
        tail.forEach(add);
        for (let i = MusicPlayer.currentIndex + 1; i < MusicPlayer.queue.count; i++) {
            songs++;
            add(MusicPlayer.queue.get(i));
        }
        if (songs === 0) return "";
        const more = MusicPlayer.queueHasMore;
        const label = songs === 1 && !more ? Translation.tr("1 song") : Translation.tr("%1 songs").arg(songs + (more ? "+" : ""));
        return known && !more ? label + " · " + MusicStyle.longDuration(Math.round(ms / 1000)) : label;
    }
}
