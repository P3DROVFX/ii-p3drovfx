.pragma library

var MAX_MATCHES = 10000;

function _escapeRegex(str) {
    return String(str).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function _buildRegex(query, options) {
    var opts = options || {};
    var pattern = opts.regex ? String(query) : _escapeRegex(query);
    if (opts.wholeWord)
        pattern = "\\b(?:" + pattern + ")\\b";
    var flags = opts.caseSensitive ? "gu" : "giu";
    try {
        return { re: new RegExp(pattern, flags), error: "" };
    } catch (e) {
        return { re: null, error: String(e && e.message ? e.message : "Invalid pattern") };
    }
}

/**
 * Find all occurrences of `query` in `text`, up to MAX_MATCHES (10,000).
 *
 * Returns:
 * {
 *   matches: [{ start: int, end: int }],
 *   truncated: bool,
 *   error: string
 * }
 */
function findMatches(text, query, options) {
    var q = String(query || "");
    if (q.length === 0)
        return { matches: [], truncated: false, error: "" };

    var built = _buildRegex(q, options);
    if (!built.re)
        return { matches: [], truncated: false, error: built.error };

    var s = String(text || "");
    var re = built.re;
    var matches = [];
    var truncated = false;
    var m;

    while ((m = re.exec(s)) !== null) {
        if (matches.length >= MAX_MATCHES) {
            truncated = true;
            break;
        }
        var start = m.index;
        var end = start + m[0].length;
        matches.push({ start: start, end: end });
        if (m[0].length === 0) {
            re.lastIndex = start + 1;
            if (re.lastIndex > s.length)
                break;
        }
    }

    return { matches: matches, truncated: truncated, error: "" };
}

/**
 * Compute single-match replacement edit descriptor for `matchIndex`.
 * Supports `$1`, `$2`, `$&` in regex mode.
 */
function replaceMatchEdit(text, query, replacement, options, matchIndex) {
    var res = findMatches(text, query, options);
    if (res.error || matchIndex < 0 || matchIndex >= res.matches.length)
        return null;
    var s = String(text || "");
    var hit = res.matches[matchIndex];
    var rep = String(replacement === null || replacement === undefined ? "" : replacement);
    var opts = options || {};

    var inserted = rep;
    if (opts.regex) {
        var built = _buildRegex(query, opts);
        if (built.re) {
            var slice = s.slice(hit.start, hit.end);
            var singleRe = new RegExp(built.re.source, opts.caseSensitive ? "u" : "iu");
            inserted = slice.replace(singleRe, rep);
        }
    }

    return {
        from: hit.start,
        to: hit.end,
        insert: inserted,
        selStart: hit.start,
        selEnd: hit.start + inserted.length
    };
}

/**
 * Compute replace-all as ONE edit descriptor spanning first match to last match,
 * so "Replace all" is a single undo step (§5.6).
 */
function replaceAllEdit(text, query, replacement, options) {
    var res = findMatches(text, query, options);
    if (res.error || res.matches.length === 0)
        return null;

    var s = String(text || "");
    var first = res.matches[0];
    var last = res.matches[res.matches.length - 1];
    var rep = String(replacement === null || replacement === undefined ? "" : replacement);
    var opts = options || {};

    var built = _buildRegex(query, opts);
    if (!built.re)
        return null;

    var span = s.slice(first.start, last.end);
    var replaced = opts.regex
        ? span.replace(built.re, rep)
        : span.replace(built.re, function() { return rep; });

    return {
        from: first.start,
        to: last.end,
        insert: replaced,
        selStart: first.start,
        selEnd: first.start + replaced.length,
        count: res.matches.length
    };
}

/**
 * Simple case-insensitive subsequence fuzzy match for Go to palette (§8.3).
 * Returns score >= 0 on match (higher = better), or -1 on no match.
 */
function fuzzyScore(query, target) {
    var q = String(query || "").trim().toLowerCase();
    if (q.length === 0)
        return 1;
    var t = String(target || "").toLowerCase();
    if (t.length === 0)
        return -1;

    var qi = 0;
    var score = 0;
    var consecutive = 0;
    for (var ti = 0; ti < t.length && qi < q.length; ti++) {
        if (t.charAt(ti) === q.charAt(qi)) {
            qi++;
            consecutive++;
            score += 10 + consecutive * 5;
            if (ti === 0 || t.charAt(ti - 1) === "/" || t.charAt(ti - 1) === " " || t.charAt(ti - 1) === "-" || t.charAt(ti - 1) === "_")
                score += 15;
        } else {
            consecutive = 0;
        }
    }
    if (qi < q.length)
        return -1;
    return score - Math.min(t.length, 60) * 0.1;
}
