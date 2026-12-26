.pragma library
.import "VideoUtils.js" as Utils

var URL_RE = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//;

function _decodeFileUri(raw) {
    var s = raw.slice(7);
    if (s.indexOf("localhost/") === 0)
        s = s.slice(9);
    try {
        return decodeURIComponent(s);
    } catch (e) {
        return s;
    }
}

function _isAbsPath(p) {
    return p.indexOf("/") === 0;
}

function _dirname(p) {
    var idx = p.lastIndexOf("/");
    if (idx < 0)
        return "";
    return idx === 0 ? "/" : p.slice(0, idx);
}

function _joinPath(baseDir, rel) {
    if (!baseDir)
        return rel;
    var combined = (baseDir === "/" ? "" : baseDir.replace(/\/+$/, "")) + "/" + rel;
    var parts = combined.split("/");
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var seg = parts[i];
        if (!seg || seg === ".")
            continue;
        if (seg === "..") {
            if (out.length > 0)
                out.pop();
        } else {
            out.push(seg);
        }
    }
    return "/" + out.join("/");
}

function _relativePath(fromDir, toPath) {
    if (!fromDir || !toPath || !_isAbsPath(fromDir) || !_isAbsPath(toPath))
        return toPath;
    var fromParts = fromDir.replace(/\/+$/, "").split("/").filter(Boolean);
    var toParts = toPath.split("/").filter(Boolean);
    var common = 0;
    while (common < fromParts.length && common < toParts.length && fromParts[common] === toParts[common])
        common++;
    if (common === 0)
        return toPath;
    var up = [];
    for (var i = common; i < fromParts.length; i++)
        up.push("..");
    var down = toParts.slice(common);
    var rel = up.concat(down).join("/");
    return rel || ".";
}

function _titleFromEntry(path) {
    var slash = path.lastIndexOf("/");
    var name = slash >= 0 ? path.slice(slash + 1) : path;
    var dot = name.lastIndexOf(".");
    var stem = dot > 0 ? name.slice(0, dot) : name;
    return Utils.titleFromStem(stem) || name;
}

// Parses M3U / M3U8 text into [{path, title, dur}]. Handles UTF-8 BOM, CRLF, #EXTINF, relative paths, file://.
function parseM3u(text, baseDir) {
    if (!text)
        return [];
    var s = String(text);
    if (s.charCodeAt(0) === 0xFEFF)
        s = s.slice(1);
    var lines = s.split(/\r\n|\r|\n/);
    var out = [];
    var pendingTitle = "";
    var pendingDur = -1;
    var dir = baseDir ? String(baseDir).replace(/\/+$/, "") : "";

    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line)
            continue;
        if (line.indexOf("#EXTINF:") === 0) {
            var rest = line.slice(8);
            var comma = rest.indexOf(",");
            var durStr = comma >= 0 ? rest.slice(0, comma) : rest;
            var d = parseFloat(durStr);
            pendingDur = isFinite(d) ? d : -1;
            pendingTitle = comma >= 0 ? rest.slice(comma + 1).trim() : "";
            continue;
        }
        if (line.charAt(0) === "#")
            continue;

        var entryPath = line;
        if (entryPath.indexOf("file://") === 0) {
            entryPath = _decodeFileUri(entryPath);
        } else if (!URL_RE.test(entryPath) && !_isAbsPath(entryPath) && dir) {
            entryPath = _joinPath(dir, entryPath);
        }
        out.push({
            path: entryPath,
            title: pendingTitle || _titleFromEntry(entryPath),
            dur: pendingDur > 0 ? pendingDur : 0
        });
        pendingTitle = "";
        pendingDur = -1;
    }
    return out;
}

function serializeM3u(items, baseDir) {
    var lines = ["#EXTM3U"];
    var arr = Array.isArray(items) ? items : (items && typeof items === "object" && typeof items.length === "number" ? Array.from(items) : []);
    var dir = baseDir ? String(baseDir).replace(/\/+$/, "") : "";
    for (var i = 0; i < arr.length; i++) {
        var it = arr[i];
        if (!it || !it.path)
            continue;
        var dur = (typeof it.dur === "number" && isFinite(it.dur) && it.dur > 0) ? Math.round(it.dur) : -1;
        var title = String(it.title || _titleFromEntry(String(it.path))).replace(/[\r\n]+/g, " ").trim();
        lines.push("#EXTINF:" + dur + "," + title);
        var p = String(it.path);
        if (dir && !URL_RE.test(p) && _isAbsPath(p))
            p = _relativePath(dir, p);
        lines.push(p);
    }
    return lines.join("\n") + "\n";
}

function safePlaylistName(name) {
    return String(name || "")
        .replace(/[\/\\\0:*?"<>|]/g, "_")
        .replace(/^\.+/, "")
        .replace(/\.(m3u8?|M3U8?)$/, "")
        .trim();
}
