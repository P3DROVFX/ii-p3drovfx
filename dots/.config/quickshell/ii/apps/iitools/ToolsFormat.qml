pragma Singleton

import QtQuick
import Quickshell
import qs.services

/// How the app writes times, sizes and names.
Singleton {
    readonly property string noShell: Translation.tr("The shell is not running, so the phone is out of reach")

    /// "4:12", or "1:04:12" past an hour, since `at` (epoch ms).
    function clock(ms: real): string {
        const s = Math.max(0, Math.floor(ms / 1000)), two = n => String(n).padStart(2, "0");
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60;
        return h ? `${h}:${two(m)}:${two(s % 60)}` : `${m}:${two(s % 60)}`;
    }
    function ago(at: real): string {
        const m = Math.floor((Date.now() - at) / 60000);
        if (!(at > 0))
            return "";
        if (m < 1)
            return Translation.tr("now");
        if (m < 60)
            return Translation.tr("%1 min").arg(m);
        if (m < 24 * 60)
            return Translation.tr("%1 h").arg(Math.floor(m / 60));
        return Translation.tr("%1 d").arg(Math.floor(m / 1440));
    }
    function uptime(ms: real): string {
        const m = Math.floor(ms / 60000), h = Math.floor(m / 60), d = Math.floor(h / 24);
        return d ? Translation.tr("%1 d %2 h").arg(d).arg(h % 24) : h ? Translation.tr("%1 h %2 min").arg(h).arg(m % 60) : Translation.tr("%1 min").arg(m);
    }
    function seconds(s: real): string {
        const m = Math.round(s / 60);
        return m >= 60 ? Translation.tr("%1 h %2").arg(Math.floor(m / 60)).arg(String(m % 60).padStart(2, "0")) : Translation.tr("%1 min").arg(m);
    }
    function number(v: real, digits: int): string {
        return Number(v).toLocaleString(Qt.locale(Translation.languageCode), "f", digits);
    }
    function gigabytes(bytes: real): string {
        const v = bytes / 1073741824;
        return number(v, v >= 100 || Math.abs(v - Math.round(v)) < 0.05 ? 0 : 1);
    }
    function size(bytes: real): string {
        return bytes >= 1073741824 ? `${number(bytes / 1073741824, 1)} GB` : bytes >= 1048576 ? `${number(bytes / 1048576, bytes >= 104857600 ? 0 : 1)} MB` : bytes >= 1024 ? `${Math.round(bytes / 1024)} KB` : `${Math.round(bytes)} B`;
    }
    function rate(bytes: real): string {
        return bytes >= 1048576 ? `${number(bytes / 1048576, 1)} MB/s` : `${Math.round(bytes / 1024)} KB/s`;
    }
    /// Which of the rows from `first` on slot `i` of a pool of `n` shows: always the same one while
    /// it stays in view.
    function wrap(i: int, first: int, n: int): int {
        return n > 0 ? first + ((i - first) % n + n) % n : i;
    }
    function local(path: string): string {
        return !path ? "" : path.includes(":") ? path : "file://" + path;
    }
    function initial(name: string): string {
        return (Array.from(name.trim())[0] ?? "#").toLocaleUpperCase();
    }
}
