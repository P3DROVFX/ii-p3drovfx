.pragma library

// What a file held over the dock is on. The icon under it is always the answer, so nothing
// has to move for a file to be opened; only the seam between two items, and only for who
// rests there, is a place to pin.

/// `items`: [{ start, end, opens }] along the dock, in order. `slot`: an icon's extent.
/// Returns { over, seam }: the item that would take the file, and the index it would be
/// pinned at; -1 where there is none.
function at(main, items, slot) {
    let seam = items.length;
    for (let i = 0; i < items.length; i++) {
        const item = items[i];
        if (!item)
            continue;
        const extent = item.end - item.start;
        const edge = Math.min(extent * 0.16, slot * 0.2);
        if (main < item.start + edge)
            return { over: main >= item.start && item.opens ? i : -1, seam: i };
        if (main <= item.end - edge)
            return { over: item.opens ? i : -1, seam: -1 };
        if (main <= item.end) {
            return { over: item.opens ? i : -1, seam: i + 1 };
        }
    }
    return { over: -1, seam: seam };
}
