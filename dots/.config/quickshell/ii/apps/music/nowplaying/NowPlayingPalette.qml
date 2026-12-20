import QtQuick
import qs.modules.common
import qs.services
import qs.music

// Colours of the cover Now Playing, made from the cover (Tocando agora — capa): the hue of
// its dominant colour at the lightness steps of the prototype's np scheme, light or dark
// with the app. A grey cover takes the theme's hue; until the cover is read, too.
Item {
    id: root
    property string coverUrl: ""
    width: 0
    height: 0
    clip: true

    // The cover's dominant colour, sampled on a small canvas (the app has no cover cache to
    // hand a quantizer): hue bins weighted by saturation and mid lightness; the heaviest
    // bin's mean hue and saturation win.
    property bool sampled: false
    property real sampleHue: 0
    property real sampleSat: 0
    Canvas {
        id: sampler
        width: MusicStyle.npPaletteGrid
        height: MusicStyle.npPaletteGrid
        opacity: 0
        readonly property string src: root.coverUrl ? MusicStyle.thumb(root.coverUrl, MusicStyle.npPaletteSample) : ""
        onSrcChanged: {
            // The last cover's colours hold until the new one is sampled (no theme flash).
            if (!src) root.sampled = false;
            if (src) loadImage(src);
            requestPaint();
        }
        onImageLoaded: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (!src || !isImageLoaded(src)) return;
            ctx.drawImage(src, 0, 0, width, height);
            const d = ctx.getImageData(0, 0, width, height).data;
            const bins = 24, w = new Array(bins).fill(0), sx = new Array(bins).fill(0), sy = new Array(bins).fill(0), ss = new Array(bins).fill(0);
            for (let i = 0; i < d.length; i += 4) {
                const r = d[i] / 255, g = d[i + 1] / 255, b = d[i + 2] / 255;
                const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, c = mx - mn;
                if (c < 0.04) continue;
                const sat = c / (1 - Math.abs(2 * l - 1) || 1);
                let h = mx === r ? ((g - b) / c) % 6 : mx === g ? (b - r) / c + 2 : (r - g) / c + 4;
                h = ((h / 6) % 1 + 1) % 1;
                const weight = sat * (1 - Math.abs(l - 0.5) * 1.4);
                if (weight <= 0) continue;
                const k = Math.min(bins - 1, Math.floor(h * bins));
                w[k] += weight;
                sx[k] += Math.cos(h * 2 * Math.PI) * weight;
                sy[k] += Math.sin(h * 2 * Math.PI) * weight;
                ss[k] += sat * weight;
            }
            let best = -1;
            for (let k = 0; k < bins; k++) if (w[k] > 0 && (best < 0 || w[k] > w[best])) best = k;
            if (best < 0) { root.sampleSat = 0; root.sampled = true; return; }
            root.sampleHue = ((Math.atan2(sy[best], sx[best]) / (2 * Math.PI)) % 1 + 1) % 1;
            root.sampleSat = ss[best] / w[best];
            root.sampled = true;
        }
    }

    readonly property bool dark: Appearance.m3colors.darkmode
    readonly property bool chromatic: sampled && sampleSat > 0.08
    // The shell's colour, never MusicStyle's: that one follows this palette (the app scheme).
    readonly property real targetHue: chromatic ? sampleHue : Math.max(0, Appearance.m3colors.m3primary.hslHue)
    // Chroma follows the cover: a muted cover gives a muted scheme, never a flat grey.
    readonly property real targetK: Math.max(0.2, Math.min(1, (chromatic ? sampleSat : 0.35) * 1.6))
    // A new cover eases the scheme over: hue (the short way round) and chroma animate,
    // every colour follows. (Colour Behaviors on this item crash the QML creator.)
    property real hue: Math.max(0, Appearance.m3colors.m3primary.hslHue)
    property real k: 0.56
    // `to` is set here, not bound: the binding may not have caught up when the handler runs.
    onTargetHueChanged: {
        let from = hue;
        const d = targetHue - from;
        if (d > 0.5) from += 1; else if (d < -0.5) from -= 1;
        hueAnim.stop();
        hueAnim.from = from;
        hueAnim.to = targetHue;
        hueAnim.start();
    }
    onTargetKChanged: {
        kAnim.stop();
        kAnim.from = k;
        kAnim.to = targetK;
        kAnim.start();
    }
    NumberAnimation { id: hueAnim; target: root; property: "hue"; duration: MusicStyle.animate ? MusicStyle.npPaletteFade : 1; easing.type: Easing.InOutQuad }
    NumberAnimation { id: kAnim; target: root; property: "k"; duration: MusicStyle.animate ? MusicStyle.npPaletteFade : 1; easing.type: Easing.InOutQuad }
    function tone(sat: real, light: real): color {
        const h = ((root.hue % 1) + 1) % 1;
        return Qt.hsla(h, Math.min(1, sat * root.k), light, 1);
    }

    property color surface: dark ? tone(0.48, 0.13) : tone(0.70, 0.95)
    property color ink: dark ? tone(1.0, 0.88) : tone(0.55, 0.36)
    property color fg: dark ? tone(0.61, 0.93) : tone(0.47, 0.17)
    property color sub: dark ? tone(0.38, 0.78) : tone(0.25, 0.41)
    property color accent: dark ? tone(1.0, 0.86) : tone(0.43, 0.51)
    property color accentInk: dark ? tone(0.62, 0.25) : Qt.rgba(1, 1, 1, 1)
    property color tonal: dark ? tone(0.44, 0.31) : tone(0.70, 0.90)
    property color tonalInk: dark ? tone(1.0, 0.93) : tone(0.57, 0.31)
    readonly property color glass: Qt.rgba(surface.r, surface.g, surface.b, dark ? 0.55 : 0.6)
    readonly property color track: Qt.rgba(ink.r, ink.g, ink.b, dark ? 0.26 : 0.22)
    readonly property color row: Qt.rgba(tonal.r, tonal.g, tonal.b, dark ? 0.5 : 0.55)


    // The side panel's tint over its blurred backdrop (frosted glass).
    readonly property color panelTint: Qt.rgba(surface.r, surface.g, surface.b, dark ? 0.55 : 0.6)
    readonly property color outline: Qt.rgba(sub.r, sub.g, sub.b, dark ? 0.4 : 0.45)

    // The same colours under MusicStyle's names, for components that take a `scheme`
    // (the Now Playing side panel): MusicStyle.sc(scheme, "colX").
    readonly property QtObject scheme: QtObject {
        readonly property color colLayer1: Qt.rgba(root.surface.r, root.surface.g, root.surface.b, 0.8)
        readonly property color colLayer2: root.row
        readonly property color colLayer2Hover: Qt.rgba(root.tonal.r, root.tonal.g, root.tonal.b, 0.75)
        readonly property color colLayer2Active: Qt.rgba(root.tonal.r, root.tonal.g, root.tonal.b, 0.9)
        readonly property color colLayer2HoverTransparent: Qt.rgba(root.tonal.r, root.tonal.g, root.tonal.b, 0)
        readonly property color colSurfaceHighest: root.tonal
        readonly property color colSurfaceHigh: root.tonal
        readonly property color colPrimaryContainer: root.accent
        readonly property color colOnPrimaryContainer: root.accentInk
        readonly property color colOnSurface: root.fg
        readonly property color colSubtext: root.sub
        readonly property color colOnSurfaceVariant: root.sub
        readonly property color colOutline: root.outline
        readonly property color colPrimary: root.accent
        readonly property color colPrimaryHover: Qt.lighter(root.accent, root.dark ? 1.15 : 1.03)
        readonly property color colPrimaryActive: Qt.lighter(root.accent, root.dark ? 1.3 : 1.06)
        readonly property color colOnPrimary: root.accentInk
        readonly property color colSecondaryContainer: root.tonal
        readonly property color colSecondaryContainerHover: Qt.lighter(root.tonal, root.dark ? 1.15 : 1.03)
        readonly property color colSecondaryContainerActive: Qt.lighter(root.tonal, root.dark ? 1.3 : 1.06)
        readonly property color colOnSecondaryContainer: root.tonalInk
        readonly property color colTertiary: root.accent
        readonly property color colAccent: root.ink
    }

    // ── App scheme ──────────────────────────────────────────────────────────────
    // A Material 3 scheme from the cover, under the m3colors names MusicStyle reads: the
    // whole app takes it while the cover Now Playing style is on. Tones are built in OKLCH
    // (tone T ≈ OKLab L = (T + 16) / 116), so contrast holds whatever the hue; chroma
    // shrinks until the colour fits sRGB. Target values, not the animated ones: a fade
    // would re-evaluate every colour binding in the app per frame.
    readonly property real oklchHue: {
        const c = Qt.hsla(root.targetHue, 0.8, 0.5, 1);
        const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        const r = lin(c.r), g = lin(c.g), b = lin(c.b);
        const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
        const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
        const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
        const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
        const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
        return Math.atan2(B, A);
    }
    readonly property real schemeChroma: Math.max(0.45, Math.min(1, root.targetK))

    function oklch(tone: real, chroma: real, turn: real): color {
        const L = (tone + 16) / 116;
        const h = root.oklchHue + turn * 2 * Math.PI;
        const toLinear = C => {
            const A = C * Math.cos(h), B = C * Math.sin(h);
            const l = Math.pow(L + 0.3963377774 * A + 0.2158037573 * B, 3);
            const m = Math.pow(L - 0.1055613458 * A - 0.0638541728 * B, 3);
            const s = Math.pow(L - 0.0894841775 * A - 1.2914855480 * B, 3);
            return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                    -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s];
        };
        const fits = v => v.every(x => x >= -0.0005 && x <= 1.0005);
        let c = chroma * root.schemeChroma;
        let rgb = toLinear(c);
        if (!fits(rgb)) {
            let lo = 0, hi = c;
            for (let i = 0; i < 10; i++) {
                const mid = (lo + hi) / 2;
                if (fits(toLinear(mid))) lo = mid; else hi = mid;
            }
            rgb = toLinear(lo);
        }
        const enc = x => { x = Math.max(0, Math.min(1, x)); return x <= 0.0031308 ? 12.92 * x : 1.055 * Math.pow(x, 1 / 2.4) - 0.055; };
        return Qt.rgba(enc(rgb[0]), enc(rgb[1]), enc(rgb[2]), 1);
    }
    // Chroma per role (OKLCH): neutrals lightly tinted, containers vivid, tertiary +60°.
    readonly property real cN: 0.016
    readonly property real cNV: 0.026
    readonly property real cP: 0.13
    readonly property real cS: 0.045
    readonly property real cT: 0.09
    readonly property real tT: 1 / 6

    readonly property QtObject m3: QtObject {
        readonly property bool darkmode: root.dark
        readonly property color m3background: root.oklch(root.dark ? 6 : 98, root.cN, 0)
        readonly property color m3onBackground: root.oklch(root.dark ? 90 : 10, root.cN, 0)
        readonly property color m3surfaceContainerLow: root.oklch(root.dark ? 10 : 96, root.cN, 0)
        readonly property color m3surfaceContainer: root.oklch(root.dark ? 12 : 94, root.cN, 0)
        readonly property color m3surfaceContainerHigh: root.oklch(root.dark ? 17 : 92, root.cN, 0)
        readonly property color m3surfaceContainerHighest: root.oklch(root.dark ? 22 : 90, root.cN, 0)
        readonly property color m3onSurface: root.oklch(root.dark ? 90 : 10, root.cN, 0)
        readonly property color m3onSurfaceVariant: root.oklch(root.dark ? 80 : 30, root.cNV, 0)
        readonly property color m3outline: root.oklch(root.dark ? 60 : 50, root.cNV, 0)
        readonly property color m3outlineVariant: root.oklch(root.dark ? 30 : 80, root.cNV, 0)
        readonly property color m3primary: root.oklch(root.dark ? 80 : 40, root.cP, 0)
        readonly property color m3onPrimary: root.oklch(root.dark ? 20 : 100, root.cP, 0)
        readonly property color m3primaryContainer: root.oklch(root.dark ? 30 : 90, root.cP, 0)
        readonly property color m3onPrimaryContainer: root.oklch(root.dark ? 90 : 10, root.cP, 0)
        readonly property color m3secondaryContainer: root.oklch(root.dark ? 30 : 90, root.cS, 0)
        readonly property color m3onSecondaryContainer: root.oklch(root.dark ? 90 : 10, root.cS, 0)
        readonly property color m3tertiary: root.oklch(root.dark ? 80 : 40, root.cT, root.tT)
        readonly property color m3onTertiary: root.oklch(root.dark ? 20 : 100, root.cT, root.tT)
        readonly property color m3tertiaryContainer: root.oklch(root.dark ? 30 : 90, root.cT, root.tT)
        readonly property color m3onTertiaryContainer: root.oklch(root.dark ? 90 : 10, root.cT, root.tT)
        readonly property color m3inverseSurface: root.oklch(root.dark ? 90 : 20, root.cN, 0)
        readonly property color m3inverseOnSurface: root.oklch(root.dark ? 20 : 95, root.cN, 0)
        readonly property color m3inversePrimary: root.oklch(root.dark ? 40 : 80, root.cP, 0)
    }
}
