.pragma library
// Schemes already made from a cover, shared by every NowPlayingPalette.
var entries = {};
var order = [];

function get(key) {
    return entries[key] || null;
}
function put(key, entry, most) {
    order = order.filter(k => k !== key);
    order.push(key);
    entries[key] = entry;
    while (order.length > most) delete entries[order.shift()];
}
