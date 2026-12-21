.pragma library

// Pure queue logic helpers for MusicPlayer.qml.
// All functions operate on plain arrays of track objects (each with a unique `uid`
// and `videoId`) so occurrences/duplicates remain distinguishable across shuffle,
// manual play-next, edits, undo, and backend reconciliation.

function mulberry32(seed) {
    let a = (seed >>> 0) || 1;
    return function() {
        a |= 0;
        a = (a + 0x6D2B79F5) | 0;
        let t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}

function shuffledCopy(list, seed) {
    const out = Array.from(list || []);
    const rng = seed !== undefined && seed !== null ? mulberry32(seed) : Math.random;
    for (let i = out.length - 1; i > 0; i--) {
        const j = Math.floor(rng() * (i + 1));
        const tmp = out[i];
        out[i] = out[j];
        out[j] = tmp;
    }
    return out;
}

// Compute a permutation `order` (order[newIndex] = oldIndex) that keeps indices
// 0..currentIndex fixed and shuffles the remaining upcoming items (currentIndex+1..n-1).
function computeShuffleOrder(uids, currentIndex, seed) {
    const n = uids ? uids.length : 0;
    const order = [];
    for (let i = 0; i < n; i++) order.push(i);
    if (n <= 1) return order;
    const start = currentIndex >= 0 && currentIndex < n ? currentIndex + 1 : 0;
    if (n - start <= 1) return order;
    const tail = order.slice(start);
    const shuffledTail = shuffledCopy(tail, seed);
    for (let i = 0; i < shuffledTail.length; i++) order[start + i] = shuffledTail[i];
    return order;
}

// Compute a permutation `order` (order[newIndex] = oldIndex) that keeps indices
// 0..currentIndex fixed and restores the remaining upcoming items according to
// `originalUids`. Any uid not found in `originalUids` stays in its relative order
// at the end.
function computeUnshuffleOrder(currentUids, originalUids, currentIndex) {
    const n = currentUids ? currentUids.length : 0;
    const order = [];
    for (let i = 0; i < n; i++) order.push(i);
    if (n <= 1 || !originalUids || originalUids.length === 0) return order;
    const start = currentIndex >= 0 && currentIndex < n ? currentIndex + 1 : 0;
    if (n - start <= 1) return order;

    const posByUid = {};
    for (let i = 0; i < originalUids.length; i++) {
        posByUid[originalUids[i]] = i;
    }

    const tail = [];
    for (let i = start; i < n; i++) {
        const uid = currentUids[i];
        const origPos = posByUid[uid];
        tail.push({
            oldIndex: i,
            hasOrig: origPos !== undefined,
            origPos: origPos !== undefined ? origPos : i
        });
    }

    tail.sort((a, b) => {
        if (a.hasOrig && b.hasOrig) return a.origPos - b.origPos;
        if (a.hasOrig) return -1;
        if (b.hasOrig) return 1;
        return a.oldIndex - b.oldIndex;
    });

    for (let i = 0; i < tail.length; i++) order[start + i] = tail[i].oldIndex;
    return order;
}

function isIdentityOrder(order) {
    if (!order) return true;
    for (let i = 0; i < order.length; i++) {
        if (order[i] !== i) return false;
    }
    return true;
}

function isValidOrder(order, count) {
    if (!order || order.length !== count) return false;
    const seen = new Array(count);
    for (let i = 0; i < count; i++) {
        const idx = order[i];
        if (typeof idx !== "number" || idx < 0 || idx >= count || Math.floor(idx) !== idx) return false;
        if (seen[idx]) return false;
        seen[idx] = true;
    }
    return true;
}

// Track an insertion in the saved unshuffled `originalUids` list.
function insertUidInOrder(originalUids, newUid, afterUid, atEnd) {
    const out = Array.from(originalUids || []);
    if (!newUid) return out;
    if (atEnd || !afterUid) {
        out.push(newUid);
        return out;
    }
    const idx = out.indexOf(afterUid);
    if (idx >= 0) out.splice(idx + 1, 0, newUid);
    else out.push(newUid);
    return out;
}

function removeUidFromOrder(originalUids, removedUid) {
    if (!originalUids || !removedUid) return [];
    return originalUids.filter(u => u !== removedUid);
}

// Reconcile a local queue row array against backend `ids` by occurrence (FIFO per videoId).
// Returns { rows: [...], unmatchedIds: [...] }.
function reconcileRowsByOccurrence(existingRows, backendIds, fallbackFactory) {
    const buckets = {};
    const rows = Array.from(existingRows || []);
    for (let i = 0; i < rows.length; i++) {
        const row = rows[i];
        const vid = row && row.videoId ? String(row.videoId) : "";
        if (!vid) continue;
        if (!buckets[vid]) buckets[vid] = [];
        buckets[vid].push(row);
    }
    const result = [];
    const unmatched = [];
    const ids = Array.from(backendIds || []);
    for (let i = 0; i < ids.length; i++) {
        const id = String(ids[i] || "");
        if (!id) continue;
        const bucket = buckets[id];
        if (bucket && bucket.length > 0) {
            result.push(bucket.shift());
        } else {
            unmatched.push(id);
            result.push(fallbackFactory ? fallbackFactory(id) : { videoId: id });
        }
    }
    return { rows: result, unmatchedIds: unmatched };
}

function nextRepeatMode(current) {
    if (current === "off") return "all";
    if (current === "all") return "one";
    return "off";
}

function computeNextIndex(currentIndex, count, repeatMode) {
    if (count <= 0 || currentIndex < 0) return -1;
    if (currentIndex + 1 < count) return currentIndex + 1;
    if (repeatMode === "all") return 0;
    return -1;
}

function computePreviousIndex(currentIndex, count, positionMs, repeatMode) {
    if (count <= 0 || currentIndex < 0) return -1;
    if (positionMs > 3000) return currentIndex;
    if (currentIndex > 0) return currentIndex - 1;
    if (repeatMode === "all" && count > 1) return count - 1;
    return currentIndex;
}

// Compute a contiguous window [start, end) of at most maxSize items containing selectedIndex.
function computeWindowBounds(total, selectedIndex, maxSize) {
    if (total <= 0 || maxSize <= 0) return { start: 0, end: 0 };
    if (total <= maxSize) return { start: 0, end: total };
    const clamped = Math.max(0, Math.min(total - 1, selectedIndex || 0));
    const half = Math.floor(maxSize / 2);
    let start = Math.max(0, clamped - half);
    let end = start + maxSize;
    if (end > total) {
        end = total;
        start = Math.max(0, end - maxSize);
    }
    return { start: start, end: end };
}

function shouldSlideDirection(windowCount, headCount, tailCount, currentIndex, threshold) {
    if (windowCount <= 0 || currentIndex < 0 || currentIndex >= windowCount) return "";
    const t = threshold > 0 ? threshold : 25;
    if (tailCount > 0 && windowCount - currentIndex <= t) return "forward";
    if (headCount > 0 && currentIndex <= t) return "backward";
    return "";
}

// Compute atomic window slide counts for a queue window of at most `maxSize` items.
// Returns { dropCount, takeCount, newIndex } or null if no slide is possible.
function computeWindowSlide(direction, headCount, windowCount, tailCount, currentIndex, maxSize, batchLimit) {
    if (windowCount <= 0 || currentIndex < 0 || currentIndex >= windowCount || maxSize <= 0) return null;
    const limit = batchLimit > 0 ? batchLimit : 50;
    if (direction === "forward") {
        if (tailCount <= 0) return null;
        const batchSize = Math.min(limit, tailCount);
        const dropCount = Math.min(
            Math.max(0, windowCount + batchSize - maxSize),
            Math.max(0, currentIndex)
        );
        const room = Math.max(0, maxSize - (windowCount - dropCount));
        const takeCount = Math.min(batchSize, room, tailCount);
        if (takeCount <= 0) return null;
        return {
            dropCount: dropCount,
            takeCount: takeCount,
            newIndex: Math.max(0, currentIndex - dropCount)
        };
    }
    if (direction === "backward") {
        if (headCount <= 0) return null;
        const batchSize = Math.min(limit, headCount);
        const dropCount = Math.min(
            Math.max(0, windowCount + batchSize - maxSize),
            Math.max(0, windowCount - 1 - currentIndex)
        );
        const room = Math.max(0, maxSize - (windowCount - dropCount));
        const takeCount = Math.min(batchSize, room, headCount);
        if (takeCount <= 0) return null;
        return {
            dropCount: dropCount,
            takeCount: takeCount,
            newIndex: currentIndex + takeCount
        };
    }
    return null;
}

// Compute display indices for an appended pager batch so occurrences are recorded
// in original batch order before optional shuffling.
function computeBatchIndices(count, shuffled, seed) {
    const original = [];
    for (let i = 0; i < count; i++) original.push(i);
    const display = (shuffled && count > 1) ? shuffledCopy(original, seed) : original.slice();
    return { original: original, display: display };
}

// Sort an array of row objects (e.g. windowTail) according to originalUids order.
// Rows not present in originalUids keep their relative order at the end.
function sortRowsByOriginalOrder(rows, originalUids) {
    const list = Array.from(rows || []);
    if (list.length <= 1 || !originalUids || originalUids.length === 0) return list;
    const posByUid = {};
    for (let i = 0; i < originalUids.length; i++) posByUid[originalUids[i]] = i;
    const decorated = list.map((row, i) => {
        const uid = row && row.uid ? String(row.uid) : "";
        const origPos = uid ? posByUid[uid] : undefined;
        return { row: row, idx: i, hasOrig: origPos !== undefined, origPos: origPos !== undefined ? origPos : i };
    });
    decorated.sort((a, b) => {
        if (a.hasOrig && b.hasOrig) return a.origPos - b.origPos;
        if (a.hasOrig) return -1;
        if (b.hasOrig) return 1;
        return a.idx - b.idx;
    });
    return decorated.map(d => d.row);
}

function copyRow(row) {
    if (!row) return null;
    return {
        uid: String(row.uid || ""),
        videoId: String(row.videoId || ""),
        title: String(row.title || ""),
        artistsText: String(row.artistsText || ""),
        artistNames: String(row.artistNames || ""),
        artistIds: String(row.artistIds || ""),
        albumName: String(row.albumName || ""),
        albumId: String(row.albumId || ""),
        coverUrl: String(row.coverUrl || ""),
        durationMs: Number(row.durationMs || 0),
        liked: String(row.liked || "unknown"),
        isUpload: Boolean(row.isUpload),
        isEpisode: Boolean(row.isEpisode),
        source: String(row.source || ""),
        sourcePage: String(row.sourcePage || ""),
        sourceId: String(row.sourceId || ""),
        format: String(row.format || ""),
        folder: String(row.folder || ""),
        filename: String(row.filename || ""),
        genre: String(row.genre || ""),
        bitDepth: Number(row.bitDepth || 0),
        sampleRate: Number(row.sampleRate || 0),
        bitrate: Number(row.bitrate || 0),
        transcoded: Boolean(row.transcoded),
        transcodedBitrate: Number(row.transcodedBitrate || 0),
        sourceKind: String(row.sourceKind || "online")
    };
}
