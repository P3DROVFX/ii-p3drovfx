import QtQuick

// Applied after the wallpaper's scale and parallax, in screen coordinates.
Scale {
    id: zoom

    required property real progress
    required property real viewportWidth
    required property real viewportHeight
    required property real planeWidth
    required property real planeHeight
    required property real left
    required property real top

    // Keep a logical pixel of spare coverage where possible. A plane already
    // fitted to the screen has no room to retreat without changing its crop.
    readonly property real shrink: progress <= 0 || planeWidth <= 0 || planeHeight <= 0 ? 0
        : Math.max(0, Math.min(0.025, 1 - (viewportWidth + 2) / planeWidth,
            1 - (viewportHeight + 2) / planeHeight))

    // Shrinking moves the near edge by (pivot - start) * shrink. Limit that
    // travel at both edges, using the final shrink so the pivot stays put
    // throughout the animation even at the extremes of workspace parallax.
    function pivot(start: real, extent: real, viewport: real): real {
        if (shrink <= 0)
            return viewport / 2;
        const end = start + extent;
        const low = end - (end - viewport - 1) / shrink;
        const high = start + (-start - 1) / shrink;
        return Math.max(low, Math.min(viewport / 2, high));
    }

    origin.x: pivot(left, planeWidth, viewportWidth)
    origin.y: pivot(top, planeHeight, viewportHeight)
    xScale: 1 - shrink * Math.max(0, Math.min(progress, 1))
    yScale: xScale
}
