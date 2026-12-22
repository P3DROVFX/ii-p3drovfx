.pragma library

var SESSION_VERSION = 1;
var MAX_QUEUE_ROWS = 2000;
var MAX_LOGICAL_QUEUE_ROWS = 20000;
var MAX_STRING_LEN = 1024;
var MAX_ID_LEN = 512;
var MAX_URL_LEN = 2048;
var MAX_DURATION_MS = 86400000 * 7;
var SEEK_END_GUARD_MS = 1500;

var SENSITIVE_PARAM_RE = /(^|&)(api_?key|access_?token|token|auth|authorization|sig|signature|expires?|policy|key-?pair-?id|secret|password|pass|session(id)?|cookie|bearer|x-amz-[^=&]*|x-goog-[^=&]*|x-mediabrowser-[^=&]*|x-emby-[^=&]*|x-signature)=/i;
var CONTROL_CHAR_RE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/;
var URL_SCHEME_RE = /^(https?|ftps?|rtsp|data|blob|javascript):/i;

function cleanString(value, maxLen) {
    if (value === null || value === undefined) return "";
    var s = String(value);
    if (CONTROL_CHAR_RE.test(s)) s = s.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "");
    var limit = maxLen > 0 ? maxLen : MAX_STRING_LEN;
    return s.length > limit ? s.slice(0, limit) : s;
}

function cleanNumber(value, maxVal) {
    var n = Number(value);
    if (!isFinite(n) || n < 0) return 0;
    if (maxVal > 0 && n > maxVal) return maxVal;
    return n;
}

function cleanLiked(value) {
    if (value === true || value === "yes") return "yes";
    if (value === false || value === "no") return "no";
    return "unknown";
}

function cleanCoverUrl(raw) {
    if (typeof raw !== "string") return "";
    var s = raw.trim();
    if (!s || s.length > MAX_URL_LEN || CONTROL_CHAR_RE.test(s)) return "";
    var match = s.match(/^([a-z][a-z0-9+.-]*):\/\//i);
    if (!match) return "";
    var scheme = match[1].toLowerCase();
    if (scheme !== "https" && scheme !== "http" && scheme !== "file") return "";
    if (scheme === "http" || scheme === "https") {
        var rest = s.slice(match[0].length);
        var authorityEnd = rest.search(/[/?#]/);
        var authority = authorityEnd >= 0 ? rest.slice(0, authorityEnd) : rest;
        if (authority.indexOf("@") >= 0) return "";
        var qIdx = rest.indexOf("?");
        if (qIdx >= 0) {
            var afterQ = rest.slice(qIdx + 1);
            var hIdx = afterQ.indexOf("#");
            var query = hIdx >= 0 ? afterQ.slice(0, hIdx) : afterQ;
            if (SENSITIVE_PARAM_RE.test(query)) return "";
        }
    }
    return s;
}

function cleanRow(raw) {
    if (!raw || typeof raw !== "object") return null;
    var videoId = cleanString(raw.videoId, MAX_ID_LEN).trim();
    if (!videoId || URL_SCHEME_RE.test(videoId)) return null;
    var row = {
        videoId: videoId,
        title: cleanString(raw.title, MAX_STRING_LEN),
        artistsText: cleanString(raw.artistsText, MAX_STRING_LEN),
        artistNames: cleanString(raw.artistNames, MAX_STRING_LEN * 4),
        artistIds: cleanString(raw.artistIds, MAX_STRING_LEN * 4),
        albumName: cleanString(raw.albumName, MAX_STRING_LEN),
        albumId: cleanString(raw.albumId, MAX_ID_LEN),
        coverUrl: cleanCoverUrl(raw.coverUrl),
        durationMs: cleanNumber(raw.durationMs, MAX_DURATION_MS),
        liked: cleanLiked(raw.liked),
        isUpload: Boolean(raw.isUpload),
        isEpisode: Boolean(raw.isEpisode),
        source: cleanString(raw.source, MAX_ID_LEN),
        sourcePage: cleanString(raw.sourcePage, 64),
        sourceId: cleanString(raw.sourceId, MAX_ID_LEN),
        format: cleanString(raw.format, 64),
        folder: cleanString(raw.folder, MAX_STRING_LEN),
        filename: cleanString(raw.filename, MAX_STRING_LEN),
        genre: cleanString(raw.genre, 128),
        bitDepth: cleanNumber(raw.bitDepth, 256),
        sampleRate: cleanNumber(raw.sampleRate, 1000000),
        bitrate: cleanNumber(raw.bitrate, 1000000),
        transcoded: Boolean(raw.transcoded),
        transcodedBitrate: cleanNumber(raw.transcodedBitrate, 1000000),
        sourceKind: cleanString(raw.sourceKind, 128)
    };
    if (raw.isRecommendation === true) row.isRecommendation = true;
    return row;
}

function clampPositionMs(positionMs, row) {
    var pos = cleanNumber(positionMs, MAX_DURATION_MS);
    if (!row) return 0;
    var dur = cleanNumber(row.durationMs, MAX_DURATION_MS);
    if (dur > 0) {
        var maxPos = Math.max(0, dur - SEEK_END_GUARD_MS);
        if (pos > maxPos) return maxPos;
    }
    return pos;
}

function emptySession() {
    return {
        version: SESSION_VERSION,
        savedAt: 0,
        queueKey: "",
        index: -1,
        positionMs: 0,
        rows: []
    };
}

function emptySessionJson() {
    return JSON.stringify(emptySession());
}

function computeQueueKey(rows) {
    if (!rows || typeof rows.length !== "number" || rows.length <= 0) return "";
    var h = 2166136261;
    for (var i = 0; i < rows.length; i++) {
        var r = rows[i];
        var s = r && r.videoId ? String(r.videoId) : "";
        for (var j = 0; j < s.length; j++) {
            h ^= s.charCodeAt(j);
            h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) >>> 0;
        }
        h ^= 124;
        h = (h + (h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24)) >>> 0;
    }
    return rows.length + ":" + (h >>> 0).toString(16);
}

function sessionContentKey(payload) {
    if (!payload || typeof payload !== "object") return "";
    return JSON.stringify({
        version: payload.version,
        index: payload.index,
        positionMs: payload.positionMs,
        rows: Array.isArray(payload.rows) ? payload.rows : []
    });
}

function listLength(list) {
    if (!list) return 0;
    if (typeof list.count === "number" && typeof list.get === "function") return list.count;
    if (typeof list.length === "number") return list.length;
    return 0;
}

function listAt(list, idx) {
    if (typeof list.count === "number" && typeof list.get === "function") return list.get(idx);
    return list[idx];
}

function resolveLogicalLimit(maxSize) {
    var n = Number(maxSize);
    if (!isFinite(n) || n <= 0) return MAX_LOGICAL_QUEUE_ROWS;
    return Math.max(1, Math.min(MAX_LOGICAL_QUEUE_ROWS, Math.floor(n)));
}

function buildSessionPayload(model, currentIndex, positionMs, maxSize, windowHead, windowTail, recommendationUids) {
    var limit = resolveLogicalLimit(maxSize);
    var headLen = listLength(windowHead);
    var modelLen = listLength(model);
    var tailLen = listLength(windowTail);
    var total = headLen + modelLen + tailLen;
    if (total <= 0) return emptySession();

    var recMap = (recommendationUids && typeof recommendationUids === "object") ? recommendationUids : null;
    var hasRawIndex = typeof currentIndex === "number" && isFinite(currentIndex) && currentIndex >= 0;
    var rawIndex = hasRawIndex ? headLen + Math.floor(currentIndex) : -1;

    var start = 0;
    var end = total;
    if (total > limit) {
        var anchor = rawIndex >= 0 ? Math.min(total - 1, rawIndex) : 0;
        start = Math.max(0, Math.min(total - limit, anchor - Math.floor(limit / 2)));
        end = start + limit;
    }

    var rows = [];
    var mappedIndex = -1;
    var selectedDropped = false;

    for (var i = start; i < end; i++) {
        var src = i < headLen ? listAt(windowHead, i)
            : (i < headLen + modelLen ? listAt(model, i - headLen)
            : listAt(windowTail, i - headLen - modelLen));
        var row = cleanRow(src);
        if (!row) {
            if (i === rawIndex) selectedDropped = true;
            continue;
        }
        if (!row.isRecommendation && recMap && src && src.uid
                && Object.prototype.hasOwnProperty.call(recMap, src.uid)
                && Boolean(recMap[src.uid])) {
            row.isRecommendation = true;
        }
        if (i === rawIndex) mappedIndex = rows.length;
        rows.push(row);
    }

    if (rows.length === 0) return emptySession();

    if (mappedIndex < 0) {
        if (rawIndex >= 0) {
            mappedIndex = Math.max(0, Math.min(rows.length - 1, rawIndex - start));
            selectedDropped = true;
        } else {
            mappedIndex = 0;
            selectedDropped = true;
        }
    }

    var safePos = selectedDropped ? 0 : clampPositionMs(positionMs, rows[mappedIndex]);
    return {
        version: SESSION_VERSION,
        savedAt: Date.now(),
        queueKey: computeQueueKey(rows),
        index: mappedIndex,
        positionMs: safePos,
        rows: rows
    };
}

function validateSession(raw, maxSize) {
    if (!raw || typeof raw !== "object") return null;
    if (raw.version !== SESSION_VERSION) return null;
    if (!raw.rows || typeof raw.rows.length !== "number" || raw.rows.length <= 0) return null;

    var limit = resolveLogicalLimit(maxSize);
    var total = raw.rows.length;
    var rawIndex = typeof raw.index === "number" && isFinite(raw.index) ? Math.floor(raw.index) : -1;

    var start = 0;
    var end = total;
    if (total > limit) {
        var anchor = rawIndex >= 0 ? Math.min(total - 1, rawIndex) : 0;
        start = Math.max(0, Math.min(total - limit, anchor - Math.floor(limit / 2)));
        end = start + limit;
    }

    var rows = [];
    var mappedIndex = -1;
    var selectedDropped = false;

    for (var i = start; i < end; i++) {
        var row = cleanRow(raw.rows[i]);
        if (!row) {
            if (i === rawIndex) selectedDropped = true;
            continue;
        }
        if (i === rawIndex) mappedIndex = rows.length;
        rows.push(row);
    }

    if (rows.length === 0) return null;

    if (mappedIndex < 0) {
        mappedIndex = rawIndex >= 0 ? Math.max(0, Math.min(rows.length - 1, rawIndex - start)) : 0;
        selectedDropped = true;
    }

    var safePos = selectedDropped ? 0 : clampPositionMs(raw.positionMs, rows[mappedIndex]);
    var qk = typeof raw.queueKey === "string" && raw.queueKey ? raw.queueKey : computeQueueKey(rows);
    return {
        version: SESSION_VERSION,
        savedAt: cleanNumber(raw.savedAt, Number.MAX_SAFE_INTEGER),
        queueKey: qk,
        index: mappedIndex,
        positionMs: safePos,
        rows: rows
    };
}

function buildPositionCheckpoint(queueKey, globalIndex, positionMs, durationMs) {
    if (typeof queueKey !== "string" || !queueKey) return null;
    var idx = typeof globalIndex === "number" && isFinite(globalIndex) ? Math.floor(globalIndex) : -1;
    if (idx < 0) return null;
    var pos = cleanNumber(positionMs, MAX_DURATION_MS);
    var dur = cleanNumber(durationMs, MAX_DURATION_MS);
    if (dur > 0) {
        var maxPos = Math.max(0, dur - SEEK_END_GUARD_MS);
        if (pos > maxPos) pos = maxPos;
    }
    return {
        version: SESSION_VERSION,
        savedAt: Date.now(),
        queueKey: queueKey,
        index: idx,
        positionMs: pos
    };
}

function parsePositionCheckpointText(text) {
    if (typeof text !== "string" || !text.trim()) return null;
    try {
        var raw = JSON.parse(text);
        if (!raw || typeof raw !== "object") return null;
        if (raw.version !== SESSION_VERSION) return null;
        if (typeof raw.queueKey !== "string" || !raw.queueKey) return null;
        var idx = typeof raw.index === "number" && isFinite(raw.index) ? Math.floor(raw.index) : -1;
        if (idx < 0) return null;
        return {
            version: SESSION_VERSION,
            savedAt: cleanNumber(raw.savedAt, Number.MAX_SAFE_INTEGER),
            queueKey: raw.queueKey,
            index: idx,
            positionMs: cleanNumber(raw.positionMs, MAX_DURATION_MS)
        };
    } catch (e) {
        return null;
    }
}

function applyPositionCheckpoint(session, checkpoint) {
    if (!session || !Array.isArray(session.rows) || session.rows.length === 0) return session;
    if (!checkpoint || checkpoint.version !== SESSION_VERSION) return session;
    var sessionQueueKey = session.queueKey || computeQueueKey(session.rows);
    if (!sessionQueueKey || checkpoint.queueKey !== sessionQueueKey) return session;
    var cpSaved = cleanNumber(checkpoint.savedAt, Number.MAX_SAFE_INTEGER);
    var sesSaved = cleanNumber(session.savedAt, Number.MAX_SAFE_INTEGER);
    if (cpSaved < sesSaved) return session;
    if (checkpoint.index < 0 || checkpoint.index >= session.rows.length) return session;
    return {
        version: session.version,
        savedAt: cpSaved,
        queueKey: sessionQueueKey,
        index: checkpoint.index,
        positionMs: clampPositionMs(checkpoint.positionMs, session.rows[checkpoint.index]),
        rows: session.rows
    };
}

function parseSessionText(text, maxSize) {
    if (typeof text !== "string" || !text.trim()) return null;
    try {
        var parsed = JSON.parse(text);
        return validateSession(parsed, maxSize);
    } catch (e) {
        return null;
    }
}
