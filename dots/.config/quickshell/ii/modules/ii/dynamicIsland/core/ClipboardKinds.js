.pragma library

/**
 * What a copied thing is, for the clipboard bubble: a kind to act on, a glyph, and a line
 * that says it. `type` is `Cliphist.classifyEntry`'s answer; pure, so node can test it.
 */
const KINDS = {
    "hex-color": { kind: "color", symbol: "palette" },
    "url": { kind: "link", symbol: "link" },
    "email": { kind: "email", symbol: "alternate_email" },
    "phone": { kind: "phone", symbol: "call" },
    "filepath": { kind: "file", symbol: "draft" },
    "json": { kind: "text", symbol: "data_object" }
};

/** "#rgba" -> "#aarrggbb", Qt's order; a copied hex is CSS's, with the alpha last. */
function qtColor(hex) {
    let h = String(hex).replace("#", "");
    if (h.length === 3 || h.length === 4)
        h = h.split("").map(c => c + c).join("");
    return h.length === 8 ? "#" + h.slice(6) + h.slice(0, 6) : "#" + h;
}

/** { kind, symbol, text, preview, color, id, extension } */
function describe(entry, type, isImage) {
    const raw = String(entry ?? "");
    const id = (raw.match(/^(\d+)\t/) ?? [])[1] ?? "";
    const text = raw.replace(/^\d+\t/, "").trim();
    const about = { kind: "text", symbol: "notes", text: text, preview: text.replace(/\s+/g, " "), color: "transparent", id: id, extension: "" };
    if (isImage) {
        const size = text.match(/(\w+) (\d+)x(\d+)/);
        about.kind = "image";
        about.symbol = "image";
        about.extension = size ? size[1].toLowerCase() : "png";
        about.preview = size ? size[2] + " × " + size[3] : "";
        return about;
    }
    const known = KINDS[type];
    if (!known)
        return about;
    about.kind = known.kind;
    about.symbol = known.symbol;
    if (about.kind === "link")
        about.preview = hostOf(text);
    else if (about.kind === "file")
        about.preview = text.replace(/\/+$/, "").split("/").pop() || text;
    else if (about.kind === "color")
        about.color = qtColor(text);
    return about;
}

function hostOf(url) {
    const host = (String(url).match(/^https?:\/\/(?:[^\/@?#]*@)?([^\/?#:]+)/i) ?? [])[1] ?? "";
    return host.replace(/^www\./i, "") || String(url);
}

/** The colour in the notations people paste: [{ label, value }]. `r`, `g`, `b`, `a` in 0..1. */
function notations(r, g, b, a) {
    const to255 = v => Math.round(v * 255);
    const alpha = a < 0.999 ? " / " + Math.round(a * 100) + "%" : "";
    const max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min, l = (max + min) / 2;
    let h = 0;
    if (d > 0)
        h = max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
    const s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1));
    // OKLab, by Björn Ottosson.
    const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    const R = lin(r), G = lin(g), B = lin(b);
    const L = Math.cbrt(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
    const M = Math.cbrt(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
    const S = Math.cbrt(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
    const okL = 0.2104542553 * L + 0.7936177850 * M - 0.0040720468 * S;
    const okA = 1.9779984951 * L - 2.4285922050 * M + 0.4505937099 * S;
    const okB = 0.0259040371 * L + 0.7827717662 * M - 0.8086757660 * S;
    const c = Math.sqrt(okA * okA + okB * okB);
    const hue = c < 0.0005 ? 0 : (Math.atan2(okB, okA) * 180 / Math.PI + 360) % 360;
    return [
        { label: "RGB", value: "rgb(" + to255(r) + " " + to255(g) + " " + to255(b) + alpha + ")" },
        { label: "HSL", value: "hsl(" + Math.round(h * 60) + " " + Math.round(s * 100) + "% " + Math.round(l * 100) + "%" + alpha + ")" },
        { label: "OKLCH", value: "oklch(" + (okL * 100).toFixed(1) + "% " + c.toFixed(3) + " " + hue.toFixed(1) + alpha + ")" }
    ];
}
