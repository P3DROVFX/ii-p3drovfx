.pragma library

// What the file picker offers; scripts/video/library.py keeps the same lists.
var SUBTITLE_FORMATS = ["srt", "ass", "ssa", "vtt", "sub", "idx", "sup"];
var AUDIO_FORMATS = ["mka", "mp3", "flac", "wav", "ogg", "opus", "m4a", "aac", "ac3", "dts", "eac3"];

var URL_RE = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//;
var SENSITIVE_QUERY_KEYS = /^(token|auth|sig|signature|key|api_key|apikey|access_token|id_token|expires|policy|credential|x-amz-signature|x-amz-security-token|x-amz-credential|x-goog-signature|x-goog-credential|pwd|password|pass|secret|session|sid)$/i;
var VIDEO_EXT_RE = /\.(mp4|mkv|webm|mov|avi|m4v|3gp|ogv|ts|flv|wmv)$/i;

function isUrl(path) {
    var s = String(path || "").trim();
    if (!s)
        return false;
    if (s.indexOf("file://") === 0)
        return false;
    return URL_RE.test(s);
}

function isFileUrl(path) {
    return String(path || "").trim().indexOf("file://") === 0;
}

function decodeFileUrl(raw) {
    var s = String(raw || "").trim();
    if (s.indexOf("file://") !== 0)
        return s;
    var rest = s.slice(7);
    if (rest.indexOf("localhost/") === 0)
        rest = rest.slice(9);
    try {
        return decodeURIComponent(rest);
    } catch (e) {
        return rest;
    }
}

function encodeFileUrl(absPath) {
    var p = String(absPath || "");
    if (!p)
        return "";
    if (isUrl(p))
        return p;
    var parts = p.split("/");
    for (var i = 0; i < parts.length; i++)
        parts[i] = encodeURIComponent(parts[i]);
    return "file://" + parts.join("/");
}

function normalizePath(raw) {
    var s = String(raw || "").trim();
    if (!s)
        return "";
    if (isFileUrl(s))
        return decodeFileUrl(s);
    return s;
}

function hasCredentialsOrTokens(raw) {
    var s = String(raw || "").trim();
    if (!isUrl(s))
        return false;
    var schemeEnd = s.indexOf("://");
    if (schemeEnd < 0)
        return false;
    var rest = s.slice(schemeEnd + 3);
    var hashIdx = rest.indexOf("#");
    if (hashIdx >= 0)
        rest = rest.slice(0, hashIdx);
    var qIdx = rest.indexOf("?");
    var authAndPath = qIdx >= 0 ? rest.slice(0, qIdx) : rest;
    var query = qIdx >= 0 ? rest.slice(qIdx + 1) : "";
    var slashIdx = authAndPath.indexOf("/");
    var authority = slashIdx >= 0 ? authAndPath.slice(0, slashIdx) : authAndPath;
    if (authority.indexOf("@") >= 0)
        return true;
    if (query.length > 0) {
        var pairs = query.split("&");
        for (var i = 0; i < pairs.length; i++) {
            var eq = pairs[i].indexOf("=");
            var k = eq >= 0 ? pairs[i].slice(0, eq) : pairs[i];
            try {
                k = decodeURIComponent(k);
            } catch (e) {}
            if (SENSITIVE_QUERY_KEYS.test(k))
                return true;
        }
    }
    return false;
}

// Strips userinfo (user:pass@), query string, and fragment for display/storage/logs.
function publicUrl(raw) {
    var s = String(raw || "").trim();
    if (!s)
        return "";
    if (!isUrl(s))
        return s;
    var schemeEnd = s.indexOf("://");
    if (schemeEnd < 0)
        return s;
    var scheme = s.slice(0, schemeEnd + 3);
    var rest = s.slice(schemeEnd + 3);
    var hashIdx = rest.indexOf("#");
    if (hashIdx >= 0)
        rest = rest.slice(0, hashIdx);
    var qIdx = rest.indexOf("?");
    if (qIdx >= 0)
        rest = rest.slice(0, qIdx);
    var slashIdx = rest.indexOf("/");
    var authority = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
    var pathPart = slashIdx >= 0 ? rest.slice(slashIdx) : "";
    var atIdx = authority.lastIndexOf("@");
    if (atIdx >= 0)
        authority = authority.slice(atIdx + 1);
    return scheme + authority + pathPart;
}

function titleFromPath(raw) {
    var s = normalizePath(raw);
    if (!s)
        return "";
    if (isUrl(s)) {
        var pub = publicUrl(s);
        var parts = pub.split("/").filter(Boolean);
        var last = parts.length > 1 ? parts[parts.length - 1] : pub;
        try {
            last = decodeURIComponent(last);
        } catch (e) {}
        return last.replace(VIDEO_EXT_RE, "").replace(/[_]+/g, " ").trim() || pub;
    }
    var slash = s.lastIndexOf("/");
    var name = slash >= 0 ? s.slice(slash + 1) : s;
    var dot = name.lastIndexOf(".");
    var stem = dot > 0 ? name.slice(0, dot) : name;
    return titleFromStem(stem) || name;
}

// Release names use dots for spaces ("Show.S01E02.AAC2.0"): spaces read and wrap better, versions keep their dot.
function titleFromStem(stem) {
    var text = String(stem || "").replace(/_/g, " ");
    if (text.trim().indexOf(" ") < 0) {
        if (text.indexOf(".") >= 0)
            text = text.replace(/(\D|^)\./g, "$1 ").replace(/\.(?!\d)/g, " ");
        else
            text = text.replace(/-/g, " ");
    }
    return text.replace(/\s+/g, " ").trim();
}

function folderFromPath(raw) {
    var s = normalizePath(raw);
    if (!s || isUrl(s))
        return "";
    var slash = s.lastIndexOf("/");
    return slash > 0 ? s.slice(0, slash) : (slash === 0 ? "/" : "");
}

function normText(s) {
    var str = String(s || "");
    if (typeof str.normalize === "function")
        str = str.normalize("NFD").replace(/[\u0300-\u036f]/g, "");
    return str.toLowerCase();
}

function _naturalTokens(s) {
    var normed = normText(String(s || ""));
    var re = /(\d+)|(\D+)/g;
    var out = [];
    var m;
    while ((m = re.exec(normed)) !== null) {
        if (m[1] !== undefined)
            out.push({ num: true, val: parseInt(m[1], 10), raw: m[1] });
        else
            out.push({ num: false, val: m[2] });
    }
    return out;
}

function naturalCompare(a, b) {
    var sa = String(a || "");
    var sb = String(b || "");
    var ta = _naturalTokens(sa);
    var tb = _naturalTokens(sb);
    var len = Math.min(ta.length, tb.length);
    for (var i = 0; i < len; i++) {
        var xa = ta[i];
        var xb = tb[i];
        if (xa.num && xb.num) {
            if (xa.val !== xb.val)
                return xa.val - xb.val;
            if (xa.raw.length !== xb.raw.length)
                return xa.raw.length - xb.raw.length;
        } else if (xa.num !== xb.num) {
            return xa.num ? -1 : 1;
        } else if (xa.val !== xb.val) {
            return xa.val < xb.val ? -1 : 1;
        }
    }
    if (ta.length !== tb.length)
        return ta.length - tb.length;
    if (sa === sb)
        return 0;
    return sa < sb ? -1 : 1;
}

function sanitizeKey(name) {
    return String(name || "")
        .replace(/[\/\\\0:*?"<>|]/g, "_")
        .replace(/^\.+/, "")
        .trim();
}

// QML sequences (list<url>, drop.urls) fail Array.isArray; convert anything array-like.
function toArray(x) {
    if (x === null || x === undefined)
        return [];
    if (Array.isArray(x))
        return x;
    if (typeof x === "object" && typeof x.length === "number")
        return Array.from(x);
    return [x];
}

function isSafeOpenRequestPath(filePath, runtimeDir, cacheDir) {
    var f = String(filePath || "").trim();
    if (!f || f.indexOf("\0") >= 0 || f.charAt(0) !== "/")
        return false;
    var slash = f.lastIndexOf("/");
    if (slash < 0)
        return false;
    var dir = slash === 0 ? "/" : f.slice(0, slash);
    var base = f.slice(slash + 1);
    if (base.indexOf("ii-video-open") !== 0 || base.indexOf("..") >= 0)
        return false;
    var allowed = [];
    if (runtimeDir)
        allowed.push(String(runtimeDir).replace(/\/+$/, ""));
    if (cacheDir)
        allowed.push(String(cacheDir).replace(/\/+$/, ""));
    for (var i = 0; i < allowed.length; i++) {
        if (allowed[i] && dir === allowed[i])
            return true;
    }
    return false;
}
