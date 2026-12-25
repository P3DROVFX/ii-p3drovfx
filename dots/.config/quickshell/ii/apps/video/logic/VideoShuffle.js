.pragma library

// Deterministic Mulberry32 PRNG so shuffle order is reproducible and stable for a session.
function _mulberry32(seed) {
    var a = seed >>> 0;
    return function () {
        a |= 0;
        a = (a + 0x6D2B79F5) | 0;
        var t = Math.imul(a ^ (a >>> 15), 1 | a);
        t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
}

// Builds a shuffled permutation of [0..length-1] with anchorIndex first.
function buildOrder(length, anchorIndex, seed) {
    var n = Math.max(0, Math.floor(Number(length) || 0));
    if (n === 0)
        return [];
    var anchor = Math.max(0, Math.min(n - 1, Math.floor(Number(anchorIndex) || 0)));
    var rest = [];
    for (var i = 0; i < n; i++) {
        if (i !== anchor)
            rest.push(i);
    }
    var rng = _mulberry32(seed !== undefined ? seed : 123456789);
    for (var j = rest.length - 1; j > 0; j--) {
        var k = Math.floor(rng() * (j + 1));
        var tmp = rest[j];
        rest[j] = rest[k];
        rest[k] = tmp;
    }
    return [anchor].concat(rest);
}

function nextIndex(state, length, currentIndex, loopQueue) {
    var n = Math.max(0, Math.floor(Number(length) || 0));
    if (n === 0)
        return { index: -1, pos: -1, order: [] };
    var order = (state && Array.isArray(state.order) && state.order.length === n)
        ? state.order
        : buildOrder(n, currentIndex >= 0 ? currentIndex : 0, state ? state.seed : 1);
    var pos = order.indexOf(currentIndex);
    if (pos < 0)
        pos = 0;
    if (pos + 1 < order.length) {
        var nextPos = pos + 1;
        return { index: order[nextPos], pos: nextPos, order: order };
    }
    if (loopQueue)
        return { index: order[0], pos: 0, order: order };
    return { index: -1, pos: pos, order: order };
}

function prevIndex(historyStack) {
    if (!Array.isArray(historyStack) || historyStack.length === 0)
        return -1;
    return historyStack[historyStack.length - 1];
}
