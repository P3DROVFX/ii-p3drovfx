.pragma library

// Markdown block parser with exact 0-based line ranges (§5.9).
// Regex constants adapted from services/notes/NotesMarkdown.js.

var FENCE = /^\s*```([A-Za-z0-9_+#.-]*)\s*$/;
var HEADING = /^(#{1,6})\s+(.*)$/;
var DIVIDER = /^\s*(?:-{3,}|_{3,}|\*{3,})\s*$/;
var CHECKBOX = /^(\s*)[-*+]\s+\[([ xX])\]\s?(.*)$/;
var BULLET = /^(\s*)[-*+]\s+(.*)$/;
var NUMBERED = /^(\s*)(\d+)[.)]\s+(.*)$/;
var QUOTE = /^(\s*)>\s?(.*)$/;
var IMAGE = /^\s*!\[([^\]]*)\]\(([^)]*)\)\s*$/;
var TABLE_ROW = /^\s*\|(.*)\|\s*$/;
var TABLE_RULE = /^\s*\|[\s:|-]+\|\s*$/;
var MATH_FENCE = /^\s*\$\$\s*$/;

function splitTableCells(line) {
    var trimmed = String(line).trim();
    if (trimmed.charAt(0) === "|")
        trimmed = trimmed.slice(1);
    if (trimmed.length > 0 && trimmed.charAt(trimmed.length - 1) === "|")
        trimmed = trimmed.slice(0, -1);
    var cells = [];
    var cur = "";
    for (var i = 0; i < trimmed.length; i++) {
        if (trimmed.charAt(i) === "\\" && i + 1 < trimmed.length && trimmed.charAt(i + 1) === "|") {
            cur += "|";
            i++;
        } else if (trimmed.charAt(i) === "|") {
            cells.push(cur.trim());
            cur = "";
        } else {
            cur += trimmed.charAt(i);
        }
    }
    cells.push(cur.trim());
    return cells;
}

function indentLevel(ws) {
    if (!ws)
        return 0;
    var spaces = ws.replace(/\t/g, "  ").length;
    return Math.floor(spaces / 2);
}

/**
 * Parse Markdown text into an array of typed blocks with 0-based inclusive
 * `startLine` and `endLine`. Never throws.
 */
function parseBlocks(text) {
    var s = text === null || text === undefined ? "" : String(text);
    if (s.length === 0)
        return [];
    var lines = s.replace(/\r\n?/g, "\n").split("\n");
    var blocks = [];
    var i = 0;
    var n = lines.length;

    while (i < n) {
        var line = lines[i];

        // Blank line
        if (/^\s*$/.test(line)) {
            i++;
            continue;
        }

        // Fenced code block
        var fenceMatch = FENCE.exec(line);
        if (fenceMatch) {
            var startLine = i;
            var lang = fenceMatch[1] || "";
            var codeLines = [];
            i++;
            while (i < n && !FENCE.test(lines[i])) {
                codeLines.push(lines[i]);
                i++;
            }
            var endLine = i < n ? i : n - 1;
            if (i < n)
                i++;
            blocks.push({
                type: "code",
                startLine: startLine,
                endLine: endLine,
                lang: lang,
                text: codeLines.join("\n")
            });
            continue;
        }

        // Math block $$ ... $$
        if (MATH_FENCE.test(line)) {
            var mStart = i;
            var mathLines = [];
            i++;
            while (i < n && !MATH_FENCE.test(lines[i])) {
                mathLines.push(lines[i]);
                i++;
            }
            var mEnd = i < n ? i : n - 1;
            if (i < n)
                i++;
            blocks.push({
                type: "math",
                startLine: mStart,
                endLine: mEnd,
                lang: "math",
                text: mathLines.join("\n")
            });
            continue;
        }

        // Heading
        var headMatch = HEADING.exec(line);
        if (headMatch) {
            blocks.push({
                type: "heading",
                startLine: i,
                endLine: i,
                level: headMatch[1].length,
                text: headMatch[2].trim()
            });
            i++;
            continue;
        }

        // Divider
        if (DIVIDER.test(line)) {
            blocks.push({
                type: "divider",
                startLine: i,
                endLine: i
            });
            i++;
            continue;
        }

        // Standalone image
        var imgMatch = IMAGE.exec(line);
        if (imgMatch) {
            blocks.push({
                type: "image",
                startLine: i,
                endLine: i,
                alt: imgMatch[1] || "",
                src: (imgMatch[2] || "").trim()
            });
            i++;
            continue;
        }

        // GFM Table (header row + rule row + optional body rows)
        if (TABLE_ROW.test(line) && i + 1 < n && TABLE_RULE.test(lines[i + 1])) {
            var tStart = i;
            var headers = splitTableCells(line);
            var rows = [];
            i += 2;
            while (i < n && TABLE_ROW.test(lines[i])) {
                var rowCells = splitTableCells(lines[i]);
                while (rowCells.length < headers.length)
                    rowCells.push("");
                rows.push(rowCells.slice(0, headers.length));
                i++;
            }
            blocks.push({
                type: "table",
                startLine: tStart,
                endLine: i - 1,
                headers: headers,
                rows: rows
            });
            continue;
        }

        // Blockquote (consecutive > lines)
        var quoteMatch = QUOTE.exec(line);
        if (quoteMatch) {
            var qStart = i;
            var qLines = [];
            while (i < n) {
                var qm = QUOTE.exec(lines[i]);
                if (!qm)
                    break;
                qLines.push(qm[2]);
                i++;
            }
            blocks.push({
                type: "quote",
                startLine: qStart,
                endLine: i - 1,
                text: qLines.join("\n")
            });
            continue;
        }

        // Task list item (individual block so clicking checkbox maps 1:1 to startLine)
        var taskMatch = CHECKBOX.exec(line);
        if (taskMatch) {
            blocks.push({
                type: "task",
                startLine: i,
                endLine: i,
                indent: indentLevel(taskMatch[1]),
                checked: taskMatch[2] === "x" || taskMatch[2] === "X",
                text: taskMatch[3]
            });
            i++;
            continue;
        }

        // Bullet or numbered list (consecutive non-task list items)
        var bulletMatch = BULLET.exec(line);
        var numMatch = !bulletMatch ? NUMBERED.exec(line) : null;
        if (bulletMatch || numMatch) {
            var lStart = i;
            var items = [];
            while (i < n) {
                if (CHECKBOX.test(lines[i]))
                    break;
                var bm = BULLET.exec(lines[i]);
                if (bm) {
                    items.push({
                        ordered: false,
                        number: "",
                        indent: indentLevel(bm[1]),
                        text: bm[2],
                        line: i
                    });
                    i++;
                    continue;
                }
                var nm = NUMBERED.exec(lines[i]);
                if (nm) {
                    items.push({
                        ordered: true,
                        number: nm[2],
                        indent: indentLevel(nm[1]),
                        text: nm[3],
                        line: i
                    });
                    i++;
                    continue;
                }
                break;
            }
            blocks.push({
                type: "list",
                startLine: lStart,
                endLine: i - 1,
                items: items
            });
            continue;
        }

        // Paragraph (accumulate until blank line or block starter)
        var pStart = i;
        var pLines = [line];
        i++;
        while (i < n) {
            var next = lines[i];
            if (/^\s*$/.test(next)
                || FENCE.test(next)
                || MATH_FENCE.test(next)
                || HEADING.test(next)
                || DIVIDER.test(next)
                || IMAGE.test(next)
                || QUOTE.test(next)
                || CHECKBOX.test(next)
                || BULLET.test(next)
                || NUMBERED.test(next)
                || (TABLE_ROW.test(next) && i + 1 < n && TABLE_RULE.test(lines[i + 1]))) {
                break;
            }
            pLines.push(next);
            i++;
        }
        blocks.push({
            type: "paragraph",
            startLine: pStart,
            endLine: i - 1,
            text: pLines.join("\n")
        });
    }

    return blocks;
}

/**
 * Fast outline extraction (headings only, skipping fenced code blocks).
 * Returns [{ level: int, title: string, line: int (0-based) }].
 */
function outline(text) {
    var s = text === null || text === undefined ? "" : String(text);
    if (s.length === 0)
        return [];
    var lines = s.replace(/\r\n?/g, "\n").split("\n");
    var out = [];
    var inFence = false;
    for (var i = 0; i < lines.length; i++) {
        if (FENCE.test(lines[i])) {
            inFence = !inFence;
            continue;
        }
        if (inFence)
            continue;
        var hm = HEADING.exec(lines[i]);
        if (hm) {
            out.push({
                level: hm[1].length,
                title: hm[2].trim(),
                line: i
            });
        }
    }
    return out;
}

/**
 * Return the active heading at or above 0-based `line`, or null.
 */
function activeHeadingForLine(headings, line) {
    if (!headings || headings.length === 0)
        return null;
    var best = null;
    for (var i = 0; i < headings.length; i++) {
        if (headings[i].line <= line)
            best = headings[i];
        else
            break;
    }
    return best;
}

/**
 * Find the block index whose [startLine, endLine] covers 0-based `line` (or nearest before).
 */
function blockIndexForLine(blocks, line) {
    if (!blocks || blocks.length === 0)
        return -1;
    var best = 0;
    for (var i = 0; i < blocks.length; i++) {
        if (blocks[i].startLine <= line)
            best = i;
        else
            break;
    }
    return best;
}
