.pragma library

/**
 * Who sits where in the stacked bubbles. Pure functions, so node can test them.
 *
 * Each side of the island is one pile, front first: index 0 is the focused bubble, whole
 * and next to the island, and the rest tuck behind it. What counts something (a track, a
 * recording, a timer, a job) goes right, where the focused one opens into a pill; the
 * glyphs go left.
 */

/** The activities that count something, most urgent first. */
var PILL_IDS = ["phoneCall", "recording", "timer", "event", "progress", "phoneLive", "sports", "media"];
/** The bubble standing for the ones that did not fit. */
var MORE_ID = "__more";

function sideOf(id) {
    return PILL_IDS.indexOf(id) !== -1 ? "right" : "left";
}

function emptyOrder() {
    return { right: [], left: [] };
}

/** Pills by urgency, everything else in the order the island seats bubbles. */
function byPriority(ids, eligible) {
    var rank = function (id) {
        var pill = PILL_IDS.indexOf(id);
        return pill !== -1 ? pill : PILL_IDS.length + eligible.indexOf(id);
    };
    return ids.slice().sort(function (a, b) { return rank(a) - rank(b); });
}

/**
 * The piles after `present` changed.
 *
 * Whoever was there keeps their place. An arrival takes the front, since it is the news,
 * unless the front is one the user chose (`chosen`): then it waits right behind it.
 */
function arrange(previous, present, eligible, chosen) {
    var next = emptyOrder();
    var sides = ["right", "left"];
    for (var s = 0; s < sides.length; s++) {
        var side = sides[s];
        var kept = (previous[side] || []).filter(function (id) { return present.indexOf(id) !== -1; });
        var arrived = byPriority(present.filter(function (id) {
            return sideOf(id) === side && kept.indexOf(id) === -1;
        }), eligible);
        var held = kept.length > 0 && kept[0] === chosen[side] ? 1 : 0;
        next[side] = kept.slice(0, held).concat(arrived, kept.slice(held));
    }
    return next;
}

function sameOrder(a, b) {
    return a.right.join("|") === b.right.join("|") && a.left.join("|") === b.left.join("|");
}

/** `id` moved to `index`, the others closing up behind it. */
function moveTo(list, id, index) {
    if (list.indexOf(id) === -1)
        return list;
    var rest = list.filter(function (other) { return other !== id; });
    rest.splice(Math.max(0, Math.min(rest.length, index)), 0, id);
    return rest;
}

function focus(list, id) {
    return moveTo(list, id, 0);
}

/** One step round the pile: 1 sends the front to the back, -1 brings the back to the front. */
function cycle(list, step) {
    if (list.length < 2)
        return list;
    return step > 0 ? list.slice(1).concat(list[0]) : [list[list.length - 1]].concat(list.slice(0, -1));
}

/** What is drawn: every bubble, or the first ones and a counter for the rest. */
function visible(list, max) {
    var room = Math.max(2, max);
    if (list.length <= room)
        return { ids: list.slice(), hidden: 0 };
    var ids = list.slice(0, room - 1);
    return { ids: ids.concat(MORE_ID), hidden: list.length - ids.length };
}

/**
 * Where each bubble's centre rests, in pixels outwards from the body's edge.
 *
 * `widths` front first. A bubble shows `step` of itself past the one in front of it:
 * `tucked` in the pile, `fanned` with the pointer on it, a gap clear of an open card.
 */
function centres(widths, metrics) {
    var result = [];
    var outer = 0;
    for (var i = 0; i < widths.length; i++) {
        if (i === 0) {
            result.push(metrics.gap + widths[0] / 2);
        } else {
            var step = metrics.tucked + (metrics.fanned - metrics.tucked) * metrics.fan;
            if (metrics.counterLast && i === widths.length - 1)
                step = Math.max(step, metrics.counter);
            if (i === 1 && metrics.cardOpen)
                step = 1 + metrics.gap / metrics.diameter;
            result.push(outer + step * metrics.diameter - widths[i] / 2);
        }
        outer = result[i] + widths[i] / 2;
    }
    return result;
}

/** The place a dragged bubble was dropped on: how many of the others rest nearer the island. */
function dropIndex(centreList, from, position) {
    var index = 0;
    for (var i = 0; i < centreList.length; i++) {
        if (i !== from && centreList[i] < position)
            index++;
    }
    return index;
}
