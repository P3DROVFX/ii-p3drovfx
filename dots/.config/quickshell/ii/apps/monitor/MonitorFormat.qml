pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

/// Numbers and words. Values come in base units: percent, bytes, bytes per second, seconds.
Singleton {
    id: root

    readonly property var locale: Qt.locale(Translation.languageCode)
    readonly property string dash: "–"
    property bool fahrenheit: false

    function f0(v: real): string {
        return Number(Math.round(v)).toLocaleString(root.locale, "f", 0);
    }
    function f1(v: real): string {
        return Number(v).toLocaleString(root.locale, "f", 1);
    }

    /// {n: number, u: unit} of a metric: cpu | gpu | npu | mem | disk | net.
    function parts(metric: string, value: var): var {
        const none = { n: root.dash, u: "" };
        if (value === null || value === undefined || isNaN(value))
            return none;
        const v = Number(value);
        if (metric === "cpu" || metric === "gpu" || metric === "npu")
            return v < 0.05 ? none : { n: v >= 10 ? f0(v) : f1(v), u: "%" };
        if (metric === "mem") {
            const mb = v / 1048576;
            if (mb < 1)
                return none;
            return mb >= 1000 ? { n: f1(mb / 1024), u: "GB" } : { n: f0(mb), u: "MB" };
        }
        const m = v / 1e6;
        if (m < 0.001)
            return none;
        if (m >= 1000)
            return { n: f1(m / 1000), u: "GB/s" };
        return m >= 1 ? { n: m >= 100 ? f0(m) : f1(m), u: "MB/s" } : { n: f0(m * 1000), u: "KB/s" };
    }
    function join(o: var): string {
        return o.n + (o.u === "%" ? "%" : o.u ? " " + o.u : "");
    }
    function text(metric: string, value: var): string {
        return join(parts(metric, value));
    }
    function percent(value: var): string {
        return value === null || value === undefined || isNaN(value) ? root.dash : f0(value) + "%";
    }

    /// Storage sold in powers of ten: disks and traffic.
    function size(bytes: var): string {
        if (bytes === null || bytes === undefined)
            return root.dash;
        const v = Number(bytes);
        if (v >= 1e12)
            return f1(v / 1e12) + " TB";
        if (v >= 1e9)
            return (v >= 1e11 ? f0(v / 1e9) : f1(v / 1e9)) + " GB";
        return v >= 1e6 ? f0(v / 1e6) + " MB" : v >= 1000 ? f0(v / 1000) + " KB" : "0 MB";
    }
    /// Free space: size() without decimals from 10 GB up.
    function space(bytes: real): string {
        return bytes >= 1e10 && bytes < 1e12 ? f0(bytes / 1e9) + " GB" : size(bytes);
    }
    /// The round figure on the box: 1024209543168 is a "1 TB" disk.
    function capacity(bytes: real): string {
        const gb = bytes / 1e9;
        if (gb >= 900) {
            const tb = gb / 1000;
            return (Math.abs(tb - Math.round(tb)) < 0.1 ? f0(tb) : f1(tb)) + " TB";
        }
        for (const s of [8, 16, 32, 64, 128, 256, 512])
            if (gb > s * 0.9 && gb <= s * 1.08)
                return s + " GB";
        return f0(gb) + " GB";
    }
    /// Memory is counted in powers of two.
    function gib(bytes: real): string {
        const v = bytes / 1073741824;
        return (Math.abs(v - Math.round(v)) < 0.05 || v >= 100 ? f0(v) : f1(v)) + " GB";
    }

    function temperature(celsius: var): string {
        if (celsius === null || celsius === undefined)
            return root.dash;
        return root.fahrenheit ? f0(celsius * 1.8 + 32) + "°F" : f0(celsius) + "°C";
    }
    function watts(w: var): string {
        return w === null || w === undefined ? root.dash : (w >= 20 || w < 0.05 ? f0(w) : f1(w)) + " W";
    }
    function hertz(mhz: var): string {
        return mhz === null || mhz === undefined ? root.dash : mhz >= 1000 || mhz === 0 ? f1(mhz / 1000) + " GHz" : f0(mhz) + " MHz";
    }
    function bitrate(mbps: var): string {
        return !mbps ? root.dash : mbps >= 1000 ? (mbps % 1000 ? f1(mbps / 1000) : f0(mbps / 1000)) + " Gb/s" : f0(mbps) + " Mb/s";
    }

    /// "6 h 42 min"
    function duration(seconds: var): string {
        if (seconds === null || seconds === undefined || !isFinite(seconds))
            return root.dash;
        const m = Math.round(seconds / 60);
        if (seconds < 60)
            return Translation.tr("%1 s").arg(Math.max(0, Math.round(seconds)));
        if (m < 60)
            return Translation.tr("%1 min").arg(m);
        if (m < 2880)
            return Translation.tr("%1 h %2 min").arg(Math.floor(m / 60)).arg(String(m % 60).padStart(2, "0"));
        return Translation.tr("%1 days").arg(Math.floor(m / 1440));
    }
    function clock(date: var): string {
        return Qt.formatTime(date, "HH:mm");
    }
}
