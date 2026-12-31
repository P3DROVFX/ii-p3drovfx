.pragma library

// The bar popup styles, as data. Nothing here runs: PopupMotionMath reads it, so a
// new style is a new entry and a tweak is a number.
//
// Springs are declared by `response` (seconds one undamped swing takes, i.e. how
// quick it feels) and `damping` (1 lands without overshoot, lower bounces more).
// `lead` is the axis pointing away from the bar, `trail` the one along it.

var STYLES = {
    // One surface pouring out of the bar under its widget: it starts gently, runs
    // down and then spreads, and the content unfolds with it. Going to another
    // widget, the edge in front leaves first and the rest of the card follows.
    seamless: {
        overWidget: false,
        handoff: true,
        // Seconds the springs take to be given their target. It rounds off the
        // start, the part that makes a motion feel hard.
        soften: 0.045,
        open: { lead: { response: 0.4, damping: 0.86 }, trail: { response: 0.5, damping: 0.9 } },
        close: { lead: { response: 0.31, damping: 1 }, trail: { response: 0.27, damping: 1 } },
        glide: { front: { response: 0.38, damping: 0.95 }, back: { response: 0.51, damping: 0.95 } },
        seed: { kind: "drop", shift: 10, extent: 22 },
        surfaceFade: [0, 0.1],
        contentFade: [0.12, 0.5],
        stretch: 0.8,
        sections: {
            open: { response: 0.5, damping: 0.88, step: 0.036, maximumDelay: 0.2, after: 0.03 },
            close: { response: 0.26, damping: 1, step: 0.01, maximumDelay: 0.04, after: 0 },
            shift: 0,
            // How far up the card a section starts, as a share of its own place:
            // the ones further down travel more, so the body opens like a fan.
            fold: 0.16,
            fromScale: 0.88
        }
    },

    // The card pops out of a point on its widget and the sections land after it,
    // each on a spring of its own.
    bounce: {
        overWidget: false,
        handoff: true,
        open: { lead: { response: 0.4, damping: 0.68 }, trail: { response: 0.4, damping: 0.68 } },
        close: { lead: { response: 0.25, damping: 1 }, trail: { response: 0.25, damping: 1 } },
        glide: { front: { response: 0.42, damping: 0.74 }, back: { response: 0.42, damping: 0.74 } },
        soften: 0,
        seed: { kind: "point", shift: 8, extent: 0.42 },
        surfaceFade: [0, 0.3],
        contentFade: [0, 0.35],
        stretch: 0,
        sections: {
            open: { response: 0.42, damping: 0.6, step: 0.034, maximumDelay: 0.2, after: 0.02 },
            close: { response: 0.17, damping: 1, step: 0.014, maximumDelay: 0.06, after: 0 },
            shift: 26,
            fold: 0,
            fromScale: 0.84
        }
    },

    // The widget becomes the popup and covers the bar. Same springs, stretch and
    // geometry as DockMorphMotion / DockMorphPopup, so bar and dock open alike.
    morph: {
        overWidget: true,
        handoff: false,
        open: { lead: { response: 0.2565, damping: 0.84 }, trail: { response: 0.3065, damping: 0.86 } },
        close: { lead: { response: 0.2327, damping: 1 }, trail: { response: 0.2094, damping: 1 } },
        glide: { front: { response: 0.3, damping: 1 }, back: { response: 0.3, damping: 1 } },
        soften: 0,
        seed: { kind: "widget", shift: 0, extent: 1 },
        surfaceFade: null,
        contentFade: [0.2, 0.7],
        stretch: 1,
        sections: {
            open: { response: 0.34, damping: 1, step: 0.022, maximumDelay: 0.11, after: 0.05 },
            close: { response: 0.15, damping: 1, step: 0, maximumDelay: 0, after: 0 },
            shift: 10,
            fold: 0,
            fromScale: 1
        }
    }
};

var DEFAULT = "seamless";

function get(name) {
    return STYLES[name] || STYLES[DEFAULT];
}
