.pragma library

/**
 * Pure programmatic text edits (§5.6).
 *
 * Every function receives `(text, selStart, selEnd)` (or line index) and returns
 * an edit descriptor `{ from, to, insert, selStart, selEnd }` (or `null` for no-op)
 * so TeSourceEditor can apply it in a single undo step via `remove(from, to)` + `insert(from, insert)`.
 */

function _normRange(text, selStart, selEnd) {
    var len = text.length;
    var a = Math.max(0, Math.min(len, Number(selStart) || 0));
    var b = Math.max(0, Math.min(len, Number(selEnd) || 0));
    return a <= b ? { start: a, end: b } : { start: b, end: a };
}

function _lineBounds(text, pos) {
    var start = text.lastIndexOf("\n", Math.max(0, pos - 1));
    start = start === -1 ? 0 : start + 1;
    var end = text.indexOf("\n", pos);
    end = end === -1 ? text.length : end;
    return { start: start, end: end };
}

/**
 * Toggle inline wrapper (e.g. **, *, ~~, `).
 * If selection is already wrapped (inside or immediately outside), unwraps it.
 */
function toggleWrap(text, selStart, selEnd, marker, placeholder) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var m = String(marker || "");
    var ml = m.length;
    var selected = s.slice(r.start, r.end);

    // Case 1: markers are immediately outside the selection
    if (r.start >= ml && s.slice(r.start - ml, r.start) === m && s.slice(r.end, r.end + ml) === m) {
        return {
            from: r.start - ml,
            to: r.end + ml,
            insert: selected,
            selStart: r.start - ml,
            selEnd: r.end - ml
        };
    }

    // Case 2: markers are inside the selection
    if (selected.length >= ml * 2 && selected.slice(0, ml) === m && selected.slice(selected.length - ml) === m) {
        var inner = selected.slice(ml, selected.length - ml);
        return {
            from: r.start,
            to: r.end,
            insert: inner,
            selStart: r.start,
            selEnd: r.start + inner.length
        };
    }

    // Case 3: wrap selection (or placeholder if empty)
    var content = selected.length > 0 ? selected : (placeholder || "");
    var wrapped = m + content + m;
    return {
        from: r.start,
        to: r.end,
        insert: wrapped,
        selStart: r.start + ml,
        selEnd: r.start + ml + content.length
    };
}

function toggleBold(text, selStart, selEnd) {
    return toggleWrap(text, selStart, selEnd, "**", "bold");
}

function toggleItalic(text, selStart, selEnd) {
    return toggleWrap(text, selStart, selEnd, "*", "italic");
}

function toggleStrike(text, selStart, selEnd) {
    return toggleWrap(text, selStart, selEnd, "~~", "strikethrough");
}

function toggleCode(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var selected = s.slice(r.start, r.end);
    if (selected.indexOf("\n") >= 0) {
        var fenced = "```\n" + selected + "\n```";
        return {
            from: r.start,
            to: r.end,
            insert: fenced,
            selStart: r.start + 4,
            selEnd: r.start + 4 + selected.length
        };
    }
    return toggleWrap(s, r.start, r.end, "`", "code");
}

function insertLink(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var selected = s.slice(r.start, r.end);
    var label = selected.length > 0 ? selected : "link text";
    var url = "https://";
    var out = "[" + label + "](" + url + ")";
    var urlStart = r.start + label.length + 3;
    return {
        from: r.start,
        to: r.end,
        insert: out,
        selStart: urlStart,
        selEnd: urlStart + url.length
    };
}

/**
 * Cycle heading on current line: none -> # -> ## -> ### -> none.
 */
function cycleHeading(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var b = _lineBounds(s, r.start);
    var line = s.slice(b.start, b.end);
    var m = /^(#{1,6})\s+(.*)$/.exec(line);
    var nextLine;
    var delta;
    if (!m) {
        nextLine = "# " + line;
        delta = 2;
    } else if (m[1].length < 3) {
        nextLine = m[1] + "# " + m[2];
        delta = 1;
    } else {
        nextLine = m[2];
        delta = -(m[1].length + 1);
    }
    return {
        from: b.start,
        to: b.end,
        insert: nextLine,
        selStart: Math.max(b.start, r.start + delta),
        selEnd: Math.max(b.start, r.end + delta)
    };
}

/**
 * Toggle a line prefix (e.g. "- ", "- [ ] ", "> ") across all lines touched by selection.
 */
function toggleLinePrefix(text, selStart, selEnd, prefix) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var first = _lineBounds(s, r.start);
    var last = _lineBounds(s, r.end);
    var block = s.slice(first.start, last.end);
    var lines = block.split("\n");

    var allHave = true;
    for (var i = 0; i < lines.length; i++) {
        if (lines[i].indexOf(prefix) !== 0) {
            allHave = false;
            break;
        }
    }

    var outLines = [];
    for (var j = 0; j < lines.length; j++) {
        if (allHave)
            outLines.push(lines[j].slice(prefix.length));
        else
            outLines.push(prefix + lines[j]);
    }
    var replaced = outLines.join("\n");
    var delta = replaced.length - block.length;
    return {
        from: first.start,
        to: last.end,
        insert: replaced,
        selStart: r.start === r.end ? Math.max(first.start, r.start + (allHave ? -prefix.length : prefix.length)) : first.start,
        selEnd: r.start === r.end ? Math.max(first.start, r.end + (allHave ? -prefix.length : prefix.length)) : last.end + delta
    };
}

function toggleBulletList(text, selStart, selEnd) {
    return toggleLinePrefix(text, selStart, selEnd, "- ");
}

function toggleChecklist(text, selStart, selEnd) {
    return toggleLinePrefix(text, selStart, selEnd, "- [ ] ");
}

function toggleQuote(text, selStart, selEnd) {
    return toggleLinePrefix(text, selStart, selEnd, "> ");
}

function insertDivider(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var before = r.start > 0 && s.charAt(r.start - 1) !== "\n" ? "\n\n" : "";
    var ins = before + "---\n";
    return {
        from: r.start,
        to: r.end,
        insert: ins,
        selStart: r.start + ins.length,
        selEnd: r.start + ins.length
    };
}

function insertTable(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var before = r.start > 0 && s.charAt(r.start - 1) !== "\n" ? "\n\n" : "";
    var tbl = before + "| Column 1 | Column 2 |\n| --- | --- |\n| Cell 1 | Cell 2 |\n";
    return {
        from: r.start,
        to: r.end,
        insert: tbl,
        selStart: r.start + before.length + 2,
        selEnd: r.start + before.length + 10
    };
}

function insertImage(text, selStart, selEnd, path, alt) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var p = path || "assets/image.png";
    var a = alt || "";
    var ins = "![" + a + "](" + p + ")";
    return {
        from: r.start,
        to: r.end,
        insert: ins,
        selStart: r.start + 2,
        selEnd: r.start + 2 + a.length
    };
}

function insertMath(text, selStart, selEnd) {
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var selected = s.slice(r.start, r.end);
    var body = selected.length > 0 ? selected : "x^2 + y^2 = z^2";
    var ins = "$$\n" + body + "\n$$";
    return {
        from: r.start,
        to: r.end,
        insert: ins,
        selStart: r.start + 3,
        selEnd: r.start + 3 + body.length
    };
}

/**
 * Toggle a GFM checklist checkbox at 0-based `lineIndex`.
 */
function toggleTaskAtLine(text, lineIndex) {
    var s = String(text || "");
    var lines = s.split("\n");
    if (lineIndex < 0 || lineIndex >= lines.length)
        return null;
    var line = lines[lineIndex];
    var m = /^(\s*[-*+]\s+\[)([ xX])(\])/.exec(line);
    if (!m)
        return null;

    var lineStart = 0;
    for (var i = 0; i < lineIndex; i++)
        lineStart += lines[i].length + 1;

    var markPos = lineStart + m[1].length;
    var nextChar = (m[2] === "x" || m[2] === "X") ? " " : "x";
    return {
        from: markPos,
        to: markPos + 1,
        insert: nextChar,
        selStart: markPos + 1,
        selEnd: markPos + 1
    };
}

/**
 * Continue bullet / checklist / numbered list on Enter.
 * Returns edit descriptor or null if current line is not a list item.
 */
function continueListOnEnter(text, cursorPos) {
    var s = String(text || "");
    var pos = Math.max(0, Math.min(s.length, Number(cursorPos) || 0));
    var b = _lineBounds(s, pos);
    var beforeCursor = s.slice(b.start, pos);
    var fullLine = s.slice(b.start, b.end);

    var cm = /^(\s*)([-*+])\s+\[([ xX])\]\s?(.*)$/.exec(fullLine);
    if (cm) {
        if (cm[4].trim().length === 0 && beforeCursor.length === fullLine.length) {
            return { from: b.start, to: b.end, insert: "", selStart: b.start, selEnd: b.start };
        }
        var insTask = "\n" + cm[1] + cm[2] + " [ ] ";
        return { from: pos, to: pos, insert: insTask, selStart: pos + insTask.length, selEnd: pos + insTask.length };
    }

    var bm = /^(\s*)([-*+])\s+(.*)$/.exec(fullLine);
    if (bm) {
        if (bm[3].trim().length === 0 && beforeCursor.length === fullLine.length) {
            return { from: b.start, to: b.end, insert: "", selStart: b.start, selEnd: b.start };
        }
        var insBullet = "\n" + bm[1] + bm[2] + " ";
        return { from: pos, to: pos, insert: insBullet, selStart: pos + insBullet.length, selEnd: pos + insBullet.length };
    }

    var nm = /^(\s*)(\d+)([.)])\s+(.*)$/.exec(fullLine);
    if (nm) {
        if (nm[4].trim().length === 0 && beforeCursor.length === fullLine.length) {
            return { from: b.start, to: b.end, insert: "", selStart: b.start, selEnd: b.start };
        }
        var nextNum = parseInt(nm[2], 10) + 1;
        var insNum = "\n" + nm[1] + nextNum + nm[3] + " ";
        return { from: pos, to: pos, insert: insNum, selStart: pos + insNum.length, selEnd: pos + insNum.length };
    }

    return null;
}

/**
 * Indent or outdent list item on Tab / Shift+Tab.
 */
function indentListLine(text, cursorPos, outdent) {
    var s = String(text || "");
    var pos = Math.max(0, Math.min(s.length, Number(cursorPos) || 0));
    var b = _lineBounds(s, pos);
    var line = s.slice(b.start, b.end);
    if (!/^\s*(?:[-*+]|\d+[.)])\s+/.test(line))
        return null;

    if (outdent) {
        if (line.indexOf("  ") === 0) {
            return {
                from: b.start,
                to: b.start + 2,
                insert: "",
                selStart: Math.max(b.start, pos - 2),
                selEnd: Math.max(b.start, pos - 2)
            };
        }
        if (line.charAt(0) === "\t" || line.charAt(0) === " ") {
            return {
                from: b.start,
                to: b.start + 1,
                insert: "",
                selStart: Math.max(b.start, pos - 1),
                selEnd: Math.max(b.start, pos - 1)
            };
        }
        return null;
    }

    return {
        from: b.start,
        to: b.start,
        insert: "  ",
        selStart: pos + 2,
        selEnd: pos + 2
    };
}

var AUTO_PAIRS = {
    "(": ")",
    "[": "]",
    "{": "}",
    "\"": "\"",
    "`": "`",
    "*": "*"
};

/**
 * Auto-pair opening delimiter around selection or at cursor.
 */
function autoPairEdit(text, selStart, selEnd, ch) {
    var close = AUTO_PAIRS[ch];
    if (!close)
        return null;
    var s = String(text || "");
    var r = _normRange(s, selStart, selEnd);
    var selected = s.slice(r.start, r.end);
    if (selected.length > 0) {
        return {
            from: r.start,
            to: r.end,
            insert: ch + selected + close,
            selStart: r.start + 1,
            selEnd: r.start + 1 + selected.length
        };
    }
    return {
        from: r.start,
        to: r.end,
        insert: ch + close,
        selStart: r.start + 1,
        selEnd: r.start + 1
    };
}
