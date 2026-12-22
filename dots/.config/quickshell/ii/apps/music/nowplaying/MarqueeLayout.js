.pragma library

// Typesetting for the marquee Now Playing: breaks a text into lines and stretches each one
// (font width axis first, a small horizontal scale for the rest) until it fills its row.
// Widths are measured by the caller at 100 px, once per width step; everything here is arithmetic.

var CAP = 0.729;        // cap height, em
var PITCH = 0.835;      // baseline to baseline, em
var BEARING = 0.04;     // side bearing of the heavy caps, em
var TRACKING = 0.02;    // tracking taken after the last letter, em
var DESCENT = 0.2;
var ACCENT = 0.17;

var CJK = /[\u1100-\u11ff\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]/;

// [{ text, start, glue }]: words, or single characters for scripts written without spaces.
// `start` is the offset in the source text; `glue` = no space before it.
function tokenize(text) {
    var out = [], re = /\S+/g, m;
    while ((m = re.exec(String(text || ""))) !== null) {
        // A lone dash stays with the word before it, never at the start of a line.
        if (out.length && /^[-–—|/&+:]$/.test(m[0])) {
            out[out.length - 1].text += " " + m[0];
            continue;
        }
        if (!CJK.test(m[0])) {
            out.push({ text: m[0], start: m.index, glue: false });
            continue;
        }
        // Latin runs inside a CJK word stay whole.
        var part, partRe = /[\u1100-\u11ff\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]|[^\u1100-\u11ff\u2e80-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]+/g, first = true;
        while ((part = partRe.exec(m[0])) !== null) {
            out.push({ text: part[0], start: m.index + part.index, glue: !first });
            first = false;
        }
    }
    return out;
}

// A long title keeps its name in the big type; "(feat. …)", "[Remastered]", "- Live" go to the caption.
function splitTitle(title) {
    var full = String(title || "").trim();
    var main = full, rest = [], m;
    while (main.length > 18 && (m = main.match(/^(.{2,}?)\s*(?:[(\[]([^)\]]*)[)\]]|\s[-–—]\s+(.*(?:remaster|remix|live|ao vivo|version|versão|edit|mix|acoustic|acústic|demo|mono|stereo).*))\s*$/i)) !== null) {
        main = m[1].trim();
        rest.unshift(String(m[2] || m[3] || "").trim());
    }
    return { main: main, rest: rest.join(" · ") };
}

function breaksFor(n, lines) {
    var out = [];
    (function walk(from, left, acc) {
        if (left === 1) { out.push(acc.concat([n])); return; }
        for (var i = from + 1; i <= n - left + 1; i++) walk(i, left - 1, acc.concat([i]));
    })(0, lines, []);
    return out;
}

// widths[step][token], spaces[step]: advances at 1 px of font size.
// opts: width, height (cap top of the first line to the last baseline), coverRatio (cover width per
// cap height, 0 = none), coverMin, coverMax, coverGap, coverWidth (fixed), maxLines, maxSize, banner.
function fit(tokens, widths, spaces, opts) {
    var n = tokens.length, steps = widths.length;
    if (!n || opts.width <= 0 || opts.height <= 0) return null;
    // Prefix sums per step make every line width O(1).
    var pre = [];
    for (var s = 0; s < steps; s++) {
        var acc = [0];
        for (var i = 0; i < n; i++) acc.push(acc[i] + widths[s][i] + (tokens[i].glue ? 0 : spaces[s]));
        pre.push(acc);
    }
    function lineWidth(step, a, b) {
        return pre[step][b] - pre[step][a] - (tokens[a].glue ? 0 : spaces[step]) - BEARING * 2 + TRACKING;
    }
    function lineText(a, b) {
        var t = "";
        for (var i = a; i < b; i++) t += (i > a && !tokens[i].glue ? " " : "") + tokens[i].text;
        return t;
    }
    function coverFor(size) {
        if (opts.coverWidth) return opts.coverWidth;
        if (!opts.coverRatio) return 0;
        return Math.max(opts.coverMin, Math.min(opts.coverMax, size * CAP * opts.coverRatio));
    }
    var best = null;
    var maxLines = Math.min(opts.maxLines || 3, n);
    // Too many ways to break a long verse: it always wants every line anyway.
    var minLines = n > 14 ? Math.min(3, maxLines) : 1;
    for (var k = minLines; k <= maxLines; k++) {
        var all = breaksFor(n, k);
        for (var c = 0; c < all.length; c++) {
            var ends = all[c];
            var texts = [], from = 0, cjk = false;
            for (var l = 0; l < k; l++) { texts.push(lineText(from, ends[l])); from = ends[l]; }
            cjk = CJK.test(texts.join(""));
            // Descenders above, or accents below, open the leading.
            var pitch = cjk ? 1.08 : PITCH;
            for (l = 0; !cjk && l < k; l++) {
                if (l < k - 1 && /[gjpqyçQ,;()]/.test(texts[l])) pitch = Math.max(pitch, 0.95);
                if (l > 0 && /[À-ÖØ-Ý]/.test(texts[l])) pitch = Math.max(pitch, 0.98);
            }
            var top = cjk ? 0.14 : /[À-ÖØ-Ý]/.test(texts[0]) ? ACCENT : 0;
            var foot = cjk ? 0.12 : /[gjpqyçQ,;()]/.test(texts[k - 1]) ? DESCENT : 0;
            var tall = top + CAP + (k - 1) * pitch + foot;
            var size = Math.min(opts.maxSize || 1e6, opts.height / tall);
            for (var pass = 0; pass < 3; pass++) {
                var cover = coverFor(size);
                from = 0;
                for (l = 0; l < k; l++) {
                    var avail = opts.width - (l === 0 && cover ? cover + opts.coverGap : 0);
                    size = Math.min(size, avail / lineWidth(0, from, ends[l]));
                    from = ends[l];
                }
            }
            cover = coverFor(size);
            var area = 0, fill = 1;
            from = 0;
            for (l = 0; l < k; l++) {
                avail = opts.width - (l === 0 && cover ? cover + opts.coverGap : 0);
                var reach = Math.min(avail, lineWidth(steps - 1, from, ends[l]) * size * 1.06);
                area += reach * size;
                fill = Math.min(fill, reach / avail);
                from = ends[l];
            }
            // Big, but even: a line that cannot reach the edge costs the whole setting.
            area *= Math.sqrt(fill);
            if (!best || area > best.area)
                best = { area: area, size: size, ends: ends, texts: texts, pitch: pitch, top: top, foot: foot, cover: cover, tall: tall };
        }
    }
    var lines = [], start = 0, total = 0;
    for (l = 0; l < best.ends.length; l++) {
        var end = best.ends[l];
        var room = opts.width - (l === 0 && best.cover ? best.cover + opts.coverGap : 0);
        // The step whose natural width is nearest the row, then a slight stretch to the edge.
        var step = 0, gap = Infinity;
        for (s = 0; s < steps; s++) {
            var d = Math.abs(room - lineWidth(s, start, end) * best.size);
            if (d < gap) { gap = d; step = s; }
        }
        var ink = lineWidth(step, start, end) * best.size;
        var stretch = Math.max(0.86, Math.min(1.08, room / ink));
        var words = [];
        for (i = start; i < end; i++) {
            var x = pre[step][i] - pre[step][start] + (tokens[i].glue ? 0 : spaces[step]) - (tokens[start].glue ? 0 : spaces[step]);
            words.push({ text: tokens[i].text, index: i, x: x * best.size * stretch });
        }
        lines.push({
            text: best.texts[l], step: step, stretch: stretch, words: words,
            x: -BEARING * best.size * stretch,
            ink: ink * stretch, from: total,
            baseline: (best.top + CAP + l * best.pitch) * best.size
        });
        total += ink * stretch;
        start = end;
    }
    return {
        size: best.size, cap: CAP * best.size, pitch: best.pitch * best.size, lines: lines,
        total: total, cover: best.cover, height: best.tall * best.size, foot: best.foot * best.size
    };
}

// Reading order: a share of the song → the line it falls on and the x within it.
function locate(layout, ratio) {
    var at = Math.max(0, Math.min(1, ratio)) * layout.total;
    for (var i = 0; i < layout.lines.length; i++) {
        var line = layout.lines[i];
        if (at <= line.from + line.ink || i === layout.lines.length - 1)
            return { line: i, x: Math.min(line.ink, at - line.from) };
    }
    return { line: 0, x: 0 };
}

// … and back, from a point (y measured from the first cap top).
function ratioAt(layout, x, y) {
    var best = 0, dist = Infinity;
    for (var i = 0; i < layout.lines.length; i++) {
        var d = Math.abs(y - (layout.lines[i].baseline - layout.cap / 2));
        if (d < dist) { dist = d; best = i; }
    }
    var line = layout.lines[best];
    return (line.from + Math.max(0, Math.min(line.ink, x))) / layout.total;
}

// When each word of a verse starts (seconds): the source's word timing, else shared out by length.
function wordStarts(tokens, text, line, nextTime) {
    var begin = Number(line && line.time) || 0;
    var words = line && line.words ? Array.from(line.words) : [];
    var out = [], i;
    if (words.length) {
        var segs = [], at = 0;
        for (i = 0; i < words.length; i++) {
            var w = String(words[i].text || "").trim();
            if (!w) continue;
            var idx = text.indexOf(w, at);
            if (idx < 0) continue;
            segs.push({ from: idx, begin: Number(words[i].begin !== undefined ? words[i].begin : words[i].startTime) || begin });
            at = idx + w.length;
        }
        if (segs.length) {
            for (i = 0; i < tokens.length; i++) {
                var t = segs[0].begin;
                for (var j = 0; j < segs.length && segs[j].from <= tokens[i].start; j++) t = segs[j].begin;
                out.push(t);
            }
            return out;
        }
    }
    var chars = tokens.reduce(function(sum, tk) { return sum + tk.text.length + 1; }, 0) || 1;
    var end = Number(line && line.endTime) || 0;
    if (!(end > begin)) end = nextTime > begin ? nextTime : begin + chars * 0.12;
    // A sung verse rarely lasts the whole gap to the next one.
    var span = Math.min((end - begin) * 0.86, Math.max(1.2, chars * 0.16));
    var done = 0;
    for (i = 0; i < tokens.length; i++) {
        out.push(begin + span * done / chars);
        done += tokens[i].text.length + 1;
    }
    return out;
}

// Rows of tiles that fill the width: short names take wider letters first, the rest is shared.
// text[step][tile] = name width; fixed = everything else in a tile. Returns [{ x, width, step }].
function justify(text, captions, fixed, rowWidth, gap) {
    var count = captions.length, steps = text.length, out = [], i;
    var room = rowWidth - gap * (count - 1);
    var step = [];
    function need(i, s) { return fixed + Math.max(text[s][i], captions[i]); }
    function sum() { var t = 0; for (var i = 0; i < count; i++) t += need(i, step[i]); return t; }
    for (i = 0; i < count; i++) step.push(0);
    for (var grown = true; grown;) {
        grown = false;
        var pick = -1;
        for (i = 0; i < count; i++)
            if (step[i] < steps - 1 && (pick < 0 || text[step[i]][i] < text[step[pick]][pick])
                    && sum() - need(i, step[i]) + need(i, step[i] + 1) <= room) pick = i;
        if (pick >= 0) { step[pick]++; grown = true; }
    }
    var total = sum(), x = 0;
    for (i = 0; i < count; i++) {
        var w = total <= room ? need(i, step[i]) + (room - total) / count : need(i, step[i]) * room / total;
        out.push({ x: x, width: w, step: step[i] });
        x += w + gap;
    }
    return out;
}
