.pragma library

// Cuts the logo out of an ii-icon-pack app icon and paints it in one colour.
//
// Every icon in the pack is a plate with the logo drawn over it. A few logos also paint
// their holes in the plate's colour; those go through a luminance mask so a hole stays a
// hole once the plate is gone. The rest are recoloured directly, which is sharper.

const PLATE = /<(?:path|circle)\b[^>]*(?:class="ii-plate"|\br="88")[^>]*\/>/;
const COLOR = /#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3})\b(?!\))/g;

/** `svg` reduced to its logo in `color` ("#rrggbb"). Empty when it isn't a pack icon. */
function extract(svg, color) {
    const plate = PLATE.exec(svg);
    const plateColor = plate ? /fill="(#[0-9a-fA-F]{3,8})"/.exec(plate[0]) : null;
    const open = svg.indexOf("<svg");
    const end = svg.lastIndexOf("</svg>");
    if (!plateColor || open < 0 || end < 0)
        return "";

    const hole = plateColor[1].toLowerCase();
    let art = svg.slice(svg.indexOf(">", open) + 1, end)
        .replace(plate[0], "")
        // The pack shrinks the logo to fit narrow plates; there is no plate here.
        .replace(/(<g\s+class="ii-glyph")\s+transform="[^"]*"/, "$1");

    if (art.toLowerCase().includes(hole)) {
        art = art.replace(COLOR, match => match.toLowerCase() === hole ? "#000000" : "#ffffff");
        art = `<mask id="iiGlyph" maskUnits="userSpaceOnUse" x="0" y="0" width="192" height="192">${art}</mask>`
            + `<rect width="192" height="192" fill="${color}" mask="url(#iiGlyph)"/>`;
    } else {
        art = art.replace(COLOR, color);
    }

    // The pack keeps logos inside the middle 108 units of its 192 canvas.
    return `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="42 42 108 108" fill="none">${art}</svg>`;
}
