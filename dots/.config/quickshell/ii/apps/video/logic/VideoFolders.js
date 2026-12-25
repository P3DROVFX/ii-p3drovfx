.pragma library

var _natRe = /(\d+)|(\D+)/g;

function normalizeDir(p) {
    var s = String(p || "").trim();
    if (!s)
        return "";
    if (s === "/")
        return "/";
    return s.replace(/\/+$/, "") || "/";
}

function baseName(p) {
    var s = normalizeDir(p);
    if (!s)
        return "";
    if (s === "/")
        return "/";
    var idx = s.lastIndexOf("/");
    return idx >= 0 ? s.slice(idx + 1) : s;
}

function isInside(dir, root) {
    var d = normalizeDir(dir);
    var r = normalizeDir(root);
    if (!d || !r)
        return false;
    if (d === r)
        return true;
    var prefix = (r === "/") ? "/" : (r + "/");
    return d.indexOf(prefix) === 0;
}

function _normText(s) {
    var raw = String(s || "");
    if (typeof raw.normalize === "function")
        return raw.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    return raw.toLowerCase();
}

function _natCompare(a, b) {
    var sa = _normText(a);
    var sb = _normText(b);
    if (sa === sb)
        return 0;
    var ia = 0;
    var ib = 0;
    var reA = new RegExp(_natRe.source, "g");
    var reB = new RegExp(_natRe.source, "g");
    while (true) {
        var ma = reA.exec(sa);
        var mb = reB.exec(sb);
        if (!ma && !mb)
            return 0;
        if (!ma)
            return -1;
        if (!mb)
            return 1;
        if (ma[1] !== undefined && mb[1] !== undefined) {
            var na = parseInt(ma[1], 10);
            var nb = parseInt(mb[1], 10);
            if (na !== nb)
                return na - nb;
            if (ma[1].length !== mb[1].length)
                return ma[1].length - mb[1].length;
        } else if (ma[0] !== mb[0]) {
            return ma[0] < mb[0] ? -1 : 1;
        }
        ia++;
        ib++;
    }
}

function outermostRoot(folder, roots) {
    var f = normalizeDir(folder);
    if (!f || !roots || !roots.length)
        return "";
    var best = "";
    for (var i = 0; i < roots.length; i++) {
        var r = normalizeDir(roots[i]);
        if (!r || !isInside(f, r))
            continue;
        if (!best || r.length < best.length)
            best = r;
    }
    return best;
}

function parentFolder(folder, roots) {
    var f = normalizeDir(folder);
    if (!f || f === "/")
        return "";
    var root = outermostRoot(f, roots);
    if (root && f === root)
        return "";
    var idx = f.lastIndexOf("/");
    if (idx < 0)
        return "";
    var parent = (idx === 0) ? "/" : f.slice(0, idx);
    if (root && !isInside(parent, root))
        return "";
    return parent;
}

function breadcrumbs(folder, roots) {
    var f = normalizeDir(folder);
    if (!f)
        return [];
    var root = outermostRoot(f, roots);
    var out = [];
    if (!root) {
        out.push({ path: f, label: baseName(f) });
        return out;
    }
    out.push({ path: root, label: baseName(root) });
    if (f === root)
        return out;
    var prefix = (root === "/") ? "/" : (root + "/");
    var rel = f.slice(prefix.length);
    var parts = rel.split("/");
    var cur = root;
    for (var i = 0; i < parts.length; i++) {
        if (!parts[i])
            continue;
        cur = (cur === "/") ? ("/" + parts[i]) : (cur + "/" + parts[i]);
        out.push({ path: cur, label: parts[i] });
    }
    return out;
}

function browseFolder(items, currentFolder, opts) {
    var options = opts || {};
    var cur = normalizeDir(currentFolder);
    if (!cur || !items || !items.length)
        return { subfolders: [], videos: [], totalMatches: 0 };

    var curPrefix = (cur === "/") ? "/" : (cur + "/");
    var q = _normText(String(options.query || "").trim());
    var words = q ? q.split(/\s+/).filter(Boolean) : [];
    var sortKey = String(options.sort || "recent");

    var subMap = Object.create(null);
    var subList = [];
    var videos = [];
    var totalMatches = 0;

    for (var i = 0; i < items.length; i++) {
        var it = items[i];
        var rawFolder = it.folder || "";
        var f = rawFolder;
        if (f.length > 1 && f.charCodeAt(f.length - 1) === 47)
            f = normalizeDir(f);

        var isDirect = (f === cur);
        if (!isDirect && f.indexOf(curPrefix) !== 0)
            continue;

        if (words.length > 0) {
            var hay = _normText((it.title || "") + " " + f);
            var ok = true;
            for (var w = 0; w < words.length; w++) {
                if (hay.indexOf(words[w]) < 0) {
                    ok = false;
                    break;
                }
            }
            if (!ok)
                continue;
        }

        totalMatches++;
        if (isDirect) {
            videos.push(it);
        } else {
            var rel = f.slice(curPrefix.length);
            var slash = rel.indexOf("/");
            var subName = slash >= 0 ? rel.slice(0, slash) : rel;
            if (!subName) {
                videos.push(it);
                continue;
            }
            var entry = subMap[subName];
            if (!entry) {
                entry = {
                    name: subName,
                    path: curPrefix + subName,
                    count: 0,
                    covers: [] // videos whose thumbnails stand for the folder
                };
                subMap[subName] = entry;
                subList.push(entry);
            }
            entry.count++;
            if (entry.covers.length < 4)
                entry.covers.push(it.path);
        }
    }

    subList.sort(function (a, b) {
        return _natCompare(a.name, b.name);
    });

    videos.sort(function (a, b) {
        if (sortKey === "name")
            return _natCompare(a.title, b.title);
        if (sortKey === "duration")
            return (b.dur || 0) - (a.dur || 0) || _natCompare(a.title, b.title);
        if (sortKey === "size")
            return (b.size || 0) - (a.size || 0) || _natCompare(a.title, b.title);
        if (sortKey === "folder")
            return _natCompare(a.folder, b.folder) || _natCompare(a.title, b.title);
        return (b.mtime || 0) - (a.mtime || 0);
    });

    return {
        subfolders: subList,
        videos: videos,
        totalMatches: totalMatches
    };
}
