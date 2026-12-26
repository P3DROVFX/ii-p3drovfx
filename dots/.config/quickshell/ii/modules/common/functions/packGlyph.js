.pragma library

// Cuts the logo out of an ii-icon-pack app icon and repaints it, alone or on a glass plate.
//
// Every icon in the pack is a plate with the logo drawn over it. A few logos also paint
// their holes in the plate's colour; those go through a luminance mask so a hole stays a
// hole once the plate is gone. The rest are recoloured directly, which is sharper.

const PLATE = /<(?:path|circle)\b[^>]*(?:class="ii-plate"|\br="88")[^>]*\/>/;
const COLOR = /#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b(?!\))/g;
const OPEN = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" fill="none" viewBox=';

/** { plate, hole, art }: the plate's element, its colour and everything drawn over it. */
function split(svg) {
    const plate = PLATE.exec(svg);
    const plateColor = plate ? /fill="(#[0-9a-fA-F]{3,8})"/.exec(plate[0]) : null;
    const open = svg.indexOf("<svg");
    const end = svg.lastIndexOf("</svg>");
    if (!plateColor || open < 0 || end < 0)
        return null;
    return {
        plate: plate[0],
        hole: plateColor[1].toLowerCase(),
        art: svg.slice(svg.indexOf(">", open) + 1, end).replace(plate[0], "")
    };
}

function paint(art, hole, color) {
    // A logo's own masks are cut-outs: their black and white is not paint.
    if (!art.toLowerCase().includes(hole))
        return art.split(/(<mask\b[\s\S]*?<\/mask>)/).map(part => part.startsWith("<mask") ? part : part.replace(COLOR, color)).join("");
    const mask = art.replace(COLOR, match => match.toLowerCase() === hole ? "#000000" : "#ffffff");
    return `<mask id="iiGlyph" maskUnits="userSpaceOnUse" x="0" y="0" width="192" height="192">${mask}</mask>`
        + `<rect width="192" height="192" fill="${color}" mask="url(#iiGlyph)"/>`;
}

/** `svg` reduced to its logo in `color` ("#rrggbb"). Empty when it isn't a pack icon. */
function extract(svg, color) {
    const parts = split(svg);
    if (!parts)
        return "";
    // The pack shrinks the logo to fit narrow plates; there is no plate here.
    const art = parts.art.replace(/(<g\s+class="ii-glyph")\s+transform="[^"]*"/, "$1");
    // The pack keeps logos inside the middle 108 units of its 192 canvas.
    return `${OPEN}"42 42 108 108">${paint(art, parts.hole, color)}</svg>`;
}

/**
 * `svg` with its plate turned into a see-through fill and the logo painted in `ink`.
 * Colours are "#rrggbb"; `alpha` goes from 0 to 1. The rim is DockGlassIcon's.
 */
function glass(svg, ink, fill, alpha) {
    const parts = split(svg);
    if (!parts)
        return "";
    const plate = parts.plate.replace(/fill="[^"]*"/, `fill="${fill}" fill-opacity="${alpha.toFixed(3)}"`);
    return `${OPEN}"0 0 192 192">${plate}${paint(parts.art, parts.hole, ink)}</svg>`;
}

/** The plate alone, solid: the shape its lit rim follows. */
function plateOnly(svg) {
    const parts = split(svg);
    return parts ? `${OPEN}"0 0 192 192">${parts.plate}</svg>` : "";
}

// SVG text by file, shared by every icon: a dock item that is rebuilt (reorder, drag ghost,
// folder) paints at once instead of flashing the plated icon while its file is read again.
const files = {};
function remember(key, svg) { files[key] = svg; }
function recall(key) { return files[key] ?? ""; }
