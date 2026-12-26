.pragma library

function columnRadii(i, count, selected, height, outer) {
    var pill = Math.min(height / 2, 23);
    var out = outer === undefined ? 23 : outer;
    var t = (i === selected || (selected >= 0 && i - 1 === selected)) ? pill : (i === 0 ? out : 6);
    var b = (i === selected || (selected >= 0 && i + 1 === selected)) ? pill : (i === count - 1 ? out : 6);
    return [t, t, b, b];
}

function rowRadii(i, count, selected, outer) {
    var out = outer === undefined ? 22 : outer;
    var l = (i === selected || (selected >= 0 && i - 1 === selected) || i === 0) ? out : 6;
    var r = (i === selected || (selected >= 0 && i + 1 === selected) || i === count - 1) ? out : 6;
    return [l, r, r, l];
}

function formatDuration(sec) {
    var s = Number(sec || 0);
    if (!isFinite(s) || s <= 0)
        return "";
    var total = Math.floor(s);
    var h = Math.floor(total / 3600);
    var m = Math.floor((total % 3600) / 60);
    var r = total % 60;
    var rStr = r < 10 ? ("0" + r) : String(r);
    if (h > 0) {
        var mStr = m < 10 ? ("0" + m) : String(m);
        return h + ":" + mStr + ":" + rStr;
    }
    return m + ":" + rStr;
}

function formatRemainingMinutes(sec) {
    var s = Number(sec || 0);
    if (!isFinite(s) || s <= 0)
        return 0;
    return Math.max(1, Math.ceil(s / 60));
}

function formatBytes(bytes) {
    var b = Number(bytes || 0);
    if (!isFinite(b) || b <= 0)
        return "";
    if (b >= 1073741824)
        return (b / 1073741824).toFixed(1) + " GB";
    if (b >= 1048576)
        return Math.round(b / 1048576) + " MB";
    if (b >= 1024)
        return Math.round(b / 1024) + " KB";
    return b + " B";
}

function resolutionLabel(w, h) {
    var width = Number(w || 0);
    var height = Number(h || 0);
    if (height >= 2000 || width >= 3800)
        return "4K";
    if (height >= 1400)
        return "1440p";
    if (height >= 1000)
        return "1080p";
    if (height >= 700)
        return "720p";
    if (height >= 460)
        return "480p";
    if (height > 0)
        return height + "p";
    return "";
}

function folderBaseName(folderPath) {
    var s = String(folderPath || "").replace(/\/+$/, "");
    if (!s)
        return "";
    var idx = s.lastIndexOf("/");
    return idx >= 0 ? s.slice(idx + 1) : s;
}

function fileBaseName(filePath) {
    var s = String(filePath || "").replace(/\/+$/, "");
    if (!s)
        return "";
    var idx = s.lastIndexOf("/");
    return idx >= 0 ? s.slice(idx + 1) : s;
}

function wavyPath(width, midY, amplitude, wavelength) {
    var w = Math.max(0, Number(width || 0));
    if (w <= 1)
        return "";
    var a = Number(amplitude || 2.2);
    var wl = Math.max(8, Number(wavelength || 22));
    var step = 2;
    var parts = [];
    for (var x = 0; x <= w; x += step) {
        var y = midY + Math.sin((x / wl) * Math.PI * 2) * a;
        parts.push((x === 0 ? "M" : "L") + x.toFixed(1) + "," + y.toFixed(1));
    }
    var endY = midY + Math.sin((w / wl) * Math.PI * 2) * a;
    parts.push("L" + w.toFixed(1) + "," + endY.toFixed(1));
    return parts.join(" ");
}

// Decode size for a side of `px` pixels: in steps, so that a page changing width does not reload its pictures.
function decodeSize(px) {
    return Math.max(1, Math.ceil(px / 64) * 64);
}
