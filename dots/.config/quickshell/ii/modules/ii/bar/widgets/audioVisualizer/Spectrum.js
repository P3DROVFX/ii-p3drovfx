// CavaService delivers 32 mono bins, 0..1000. Keep the stronger bin in each
// pair so a narrow peak never falls between columns. Update the same buffer
// in place; a settled frame (especially silence) needs no scene graph update.
function sample(points, bands, gain, immediate) {
    let changed = false;
    for (let i = 0; i < 16; ++i) {
        const peak = Math.max(points[2 * i] || 0, points[2 * i + 1] || 0, 0);
        const target = Math.sqrt(Math.min(1, peak * gain / 1000));
        const previous = bands[i];
        const delta = target - previous;
        // Fast attack, softer release at the producer's 30 Hz. Snap the tail
        // to its target once it moves less than a fraction of a logical pixel.
        const next = immediate || Math.abs(delta) < 0.006
            ? target : previous + delta * (delta > 0 ? 0.82 : 0.32);
        if (next !== previous) {
            bands[i] = next;
            changed = true;
        }
    }
    return changed;
}
