.pragma library

var LARGE_FILE_BYTES = 2 * 1024 * 1024;   // 2 MB
var MAX_FILE_BYTES = 20 * 1024 * 1024;    // 20 MB
var BINARY_SNIFF_CHARS = 8192;            // 8 KB

/**
 * Inspect raw text loaded from disk according to §5.1 file policy.
 *
 * Returns:
 * {
 *   ok: bool,
 *   errorCode: "" | "binary" | "too_large",
 *   readOnly: bool,
 *   warningCode: "" | "not_utf8" | "large_file",
 *   largeFile: bool,
 *   bom: bool,
 *   eol: "lf" | "crlf",
 *   text: string // normalized to LF, BOM stripped
 * }
 */
function inspectLoadedContent(rawText, byteSize, defaultEol) {
    var raw = rawText === null || rawText === undefined ? "" : String(rawText);
    var size = typeof byteSize === "number" && byteSize >= 0 ? byteSize : raw.length;
    var fallbackEol = defaultEol === "crlf" ? "crlf" : "lf";

    if (size > MAX_FILE_BYTES) {
        return {
            ok: false,
            errorCode: "too_large",
            readOnly: true,
            warningCode: "",
            largeFile: true,
            bom: false,
            eol: fallbackEol,
            text: ""
        };
    }

    var sniffLen = Math.min(raw.length, BINARY_SNIFF_CHARS);
    for (var i = 0; i < sniffLen; i++) {
        if (raw.charCodeAt(i) === 0) {
            return {
                ok: false,
                errorCode: "binary",
                readOnly: true,
                warningCode: "",
                largeFile: size > LARGE_FILE_BYTES,
                bom: false,
                eol: fallbackEol,
                text: ""
            };
        }
    }

    var hasReplacement = raw.indexOf("\uFFFD") >= 0;
    var largeFile = size > LARGE_FILE_BYTES;
    var bom = raw.length > 0 && raw.charCodeAt(0) === 0xFEFF;
    var body = bom ? raw.slice(1) : raw;
    var eol = detectEol(body, fallbackEol);
    var normalized = body.replace(/\r\n/g, "\n").replace(/\r/g, "\n");

    return {
        ok: true,
        errorCode: "",
        readOnly: hasReplacement,
        warningCode: hasReplacement ? "not_utf8" : (largeFile ? "large_file" : ""),
        largeFile: largeFile,
        bom: bom,
        eol: eol,
        text: normalized
    };
}

/**
 * Detect dominant EOL ("crlf" vs "lf") in a raw string.
 * Empty or single-line text falls back to defaultEol.
 */
function detectEol(rawText, defaultEol) {
    var fallback = defaultEol === "crlf" ? "crlf" : "lf";
    if (!rawText || rawText.length === 0)
        return fallback;
    var crlf = 0;
    var lf = 0;
    var len = rawText.length;
    for (var i = 0; i < len; i++) {
        var ch = rawText.charCodeAt(i);
        if (ch === 10) { // \n
            if (i > 0 && rawText.charCodeAt(i - 1) === 13)
                crlf++;
            else
                lf++;
        }
    }
    if (crlf === 0 && lf === 0)
        return fallback;
    return crlf > lf ? "crlf" : "lf";
}

/**
 * Prepare normalized LF buffer for saving back to disk, restoring EOL and BOM.
 */
function encodeForSave(lfText, eol, bom) {
    var s = lfText === null || lfText === undefined ? "" : String(lfText);
    var normalized = s.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    var body = eol === "crlf" ? normalized.replace(/\n/g, "\r\n") : normalized;
    return bom ? ("\uFEFF" + body) : body;
}

/**
 * Count words in a Unicode-friendly way without allocating a full split array on huge text.
 */
function countWords(text) {
    if (!text)
        return 0;
    var s = String(text);
    var count = 0;
    var inWord = false;
    var len = s.length;
    for (var i = 0; i < len; i++) {
        var c = s.charCodeAt(i);
        var ws = c === 32 || c === 9 || c === 10 || c === 13 || c === 12 || c === 11 || c === 0x00A0;
        if (ws) {
            inWord = false;
        } else if (!inWord) {
            inWord = true;
            count++;
        }
    }
    return count;
}

/**
 * Build array of character offsets where each 0-based line starts.
 */
function buildLineIndex(text) {
    var s = text === null || text === undefined ? "" : String(text);
    var starts = [0];
    var idx = s.indexOf("\n");
    while (idx !== -1) {
        starts.push(idx + 1);
        idx = s.indexOf("\n", idx + 1);
    }
    return starts;
}

/**
 * Binary search in lineStarts to get 1-based { line, column } for a character offset.
 */
function lineColForOffset(lineStarts, offset) {
    if (!lineStarts || lineStarts.length === 0)
        return { line: 1, column: 1 };
    var pos = Math.max(0, Number(offset) || 0);
    var lo = 0;
    var hi = lineStarts.length - 1;
    while (lo < hi) {
        var mid = (lo + hi + 1) >> 1;
        if (lineStarts[mid] <= pos)
            lo = mid;
        else
            hi = mid - 1;
    }
    return {
        line: lo + 1,
        column: (pos - lineStarts[lo]) + 1
    };
}

/**
 * Return the character offset for a 1-based line number (clamped).
 */
function offsetForLine(lineStarts, lineNumber) {
    if (!lineStarts || lineStarts.length === 0)
        return 0;
    var idx = Math.max(0, Math.min(lineStarts.length - 1, (Number(lineNumber) || 1) - 1));
    return lineStarts[idx];
}

/**
 * Format label from file path extension.
 */
function formatLabelForPath(path) {
    var p = String(path || "").toLowerCase();
    if (!p || p.endsWith(".md") || p.endsWith(".markdown") || p.endsWith(".mdx"))
        return "Markdown";
    if (p.endsWith(".txt"))
        return "Plain text";
    if (p.endsWith(".json"))
        return "JSON";
    if (p.endsWith(".yaml") || p.endsWith(".yml"))
        return "YAML";
    if (p.endsWith(".toml"))
        return "TOML";
    if (p.endsWith(".html") || p.endsWith(".htm"))
        return "HTML";
    if (p.endsWith(".js") || p.endsWith(".mjs") || p.endsWith(".cjs"))
        return "JavaScript";
    if (p.endsWith(".ts") || p.endsWith(".tsx"))
        return "TypeScript";
    if (p.endsWith(".py"))
        return "Python";
    if (p.endsWith(".qml"))
        return "QML";
    if (p.endsWith(".sh") || p.endsWith(".bash") || p.endsWith(".zsh"))
        return "Shell";
    return "Plain text";
}

function isMarkdownPath(path) {
    var p = String(path || "").toLowerCase();
    return !p || p.endsWith(".md") || p.endsWith(".markdown") || p.endsWith(".mdx");
}

function baseName(path) {
    var s = String(path || "");
    if (!s)
        return "";
    var clean = s.replace(/\/+$/, "");
    var idx = clean.lastIndexOf("/");
    return idx >= 0 ? clean.slice(idx + 1) : clean;
}

function dirName(path) {
    var s = String(path || "");
    if (!s)
        return "";
    var clean = s.replace(/\/+$/, "");
    var idx = clean.lastIndexOf("/");
    if (idx < 0)
        return "";
    return idx === 0 ? "/" : clean.slice(0, idx);
}

function displayFolder(path, homeDir) {
    var d = dirName(path);
    if (!d)
        return "";
    var h = String(homeDir || "").replace(/\/+$/, "");
    if (h && d === h)
        return "~";
    if (h && d.indexOf(h + "/") === 0)
        return "~" + d.slice(h.length);
    return d;
}
