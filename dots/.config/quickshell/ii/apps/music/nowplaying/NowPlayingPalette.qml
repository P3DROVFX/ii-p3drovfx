import QtQuick
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music
import "PaletteCache.js" as PaletteCache

// Colours of the cover Now Playing, made from the cover (Tocando agora — capa): samples the
// dominant colour on a small canvas and generates an isolated Material 3 scheme via Matugen
// using scheme-fidelity (preserving the cover's true hue and chroma), falling back to an
// in-process OKLCH scheme until Matugen finishes or if it fails.
Item {
    id: root
    property string coverUrl: ""
    property bool paletteGenerationEnabled: true
    width: 0
    height: 0
    clip: true

    // The cover's dominant colour, sampled on a small canvas (the app has no cover cache to
    // hand a quantizer): hue bins weighted by saturation and mid lightness; the heaviest
    // bin's mean hue, saturation and RGB seed win.
    property bool sampled: false
    property real sampleHue: 0
    property real sampleSat: 0
    property string sampleHex: ""
    Canvas {
        id: sampler
        width: MusicStyle.npPaletteGrid
        height: MusicStyle.npPaletteGrid
        opacity: 0
        property bool thumbFailed: false
        readonly property string rawSrc: root.coverUrl ? MusicStyle.normalizeImageUrl(root.coverUrl) : ""
        readonly property string thumbSrc: root.coverUrl ? MusicStyle.thumb(root.coverUrl, MusicStyle.npPaletteSample) : ""
        readonly property string src: (thumbFailed || !thumbSrc) ? rawSrc : thumbSrc
        property string loadedSrc: ""
        property int sampleToken: 0
        Connections {
            target: root
            function onCoverUrlChanged() { sampler.thumbFailed = false; }
        }
        onSrcChanged: {
            const prev = loadedSrc;
            const next = src;
            sampleToken += 1;
            if (prev && prev !== next)
                unloadImage(prev);
            loadedSrc = next;
            if (next) {
                loadImage(next);
                if (isImageError(next)) {
                    if (!thumbFailed && thumbSrc && rawSrc && thumbSrc !== rawSrc) {
                        thumbFailed = true;
                        return;
                    }
                    root.resetSample();
                    root.clearGeneratedPalette();
                    requestPaint();
                } else if (isImageLoaded(next)) {
                    requestPaint();
                }
            } else {
                root.resetSample();
                root.clearGeneratedPalette();
                requestPaint();
            }
        }
        onImageLoaded: {
            if (!src || src !== loadedSrc)
                return;
            if (isImageError(src)) {
                if (!thumbFailed && thumbSrc && rawSrc && thumbSrc !== rawSrc) {
                    thumbFailed = true;
                    return;
                }
                root.resetSample();
                root.clearGeneratedPalette();
                requestPaint();
                return;
            }
            requestPaint();
        }
        Component.onDestruction: {
            if (loadedSrc) {
                unloadImage(loadedSrc);
                loadedSrc = "";
            }
        }
        onPaint: {
            const token = sampleToken;
            const paintSrc = src;
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            if (!paintSrc || paintSrc !== loadedSrc)
                return;
            if (isImageError(paintSrc)) {
                root.resetSample();
                root.clearGeneratedPalette();
                return;
            }
            if (!isImageLoaded(paintSrc))
                return;
            ctx.drawImage(paintSrc, 0, 0, width, height);
            const d = ctx.getImageData(0, 0, width, height).data;
            const bins = 24;
            const w = new Array(bins).fill(0);
            const sx = new Array(bins).fill(0);
            const sy = new Array(bins).fill(0);
            const ss = new Array(bins).fill(0);
            const sr = new Array(bins).fill(0);
            const sg = new Array(bins).fill(0);
            const sb = new Array(bins).fill(0);
            for (let i = 0; i < d.length; i += 4) {
                const r = d[i] / 255, g = d[i + 1] / 255, b = d[i + 2] / 255;
                const mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, c = mx - mn;
                if (c < 0.04) continue;
                const sat = c / (1 - Math.abs(2 * l - 1) || 1);
                let h = mx === r ? ((g - b) / c) % 6 : mx === g ? (b - r) / c + 2 : (r - g) / c + 4;
                h = ((h / 6) % 1 + 1) % 1;
                // Weight by actual RGB chroma * saturation while keeping deep/dark accents
                // (e.g. dark red on black/white covers) alive instead of discarding them.
                const lightWeight = Math.max(0.15, 1 - Math.abs(l - 0.48) * 1.15);
                const weight = c * sat * lightWeight;
                if (weight <= 0) continue;
                const k = Math.min(bins - 1, Math.floor(h * bins));
                w[k] += weight;
                sx[k] += Math.cos(h * 2 * Math.PI) * weight;
                sy[k] += Math.sin(h * 2 * Math.PI) * weight;
                ss[k] += sat * weight;
                sr[k] += d[i] * weight;
                sg[k] += d[i + 1] * weight;
                sb[k] += d[i + 2] * weight;
            }
            if (token !== sampleToken || paintSrc !== src)
                return;
            let best = -1;
            for (let k = 0; k < bins; k++) if (w[k] > 0 && (best < 0 || w[k] > w[best])) best = k;
            if (best < 0) {
                root.sampleSat = 0;
                root.sampleHex = "";
                root.sampled = true;
                return;
            }
            const weight = w[best];
            root.sampleHue = ((Math.atan2(sy[best], sx[best]) / (2 * Math.PI)) % 1 + 1) % 1;
            root.sampleSat = ss[best] / weight;
            root.sampleHex = root.rgbToHex(sr[best] / weight, sg[best] / weight, sb[best] / weight);
            root.sampled = true;
        }
    }

    function rgbToHex(r: real, g: real, b: real): string {
        const ch = v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, "0");
        return "#" + ch(r) + ch(g) + ch(b);
    }

    function colorToHex(c: color): string {
        return root.rgbToHex(c.r * 255, c.g * 255, c.b * 255);
    }

    readonly property var allowedSchemes: [
        "scheme-content",
        "scheme-expressive",
        "scheme-fidelity",
        "scheme-fruit-salad",
        "scheme-intense",
        "scheme-monochrome",
        "scheme-neutral",
        "scheme-rainbow",
        "scheme-tonal-spot",
        "scheme-vibrant"
    ]
    readonly property string rawShellScheme: String(Config.options?.appearance?.palette?.type ?? "").trim().toLowerCase()
    readonly property string chosenScheme: String(MusicStore.artColorScheme || "scheme-fidelity").trim().toLowerCase()
    readonly property string paletteScheme: allowedSchemes.indexOf(chosenScheme) >= 0
        ? chosenScheme
        : (allowedSchemes.indexOf(rawShellScheme) >= 0 ? rawShellScheme : "scheme-fidelity")

    readonly property bool dark: Appearance.m3colors.darkmode
    readonly property bool chromatic: sampled && sampleSat > 0.06
    // The shell's colour, never MusicStyle's: that one follows this palette (the app scheme).
    readonly property real targetHue: chromatic ? sampleHue : Math.max(0, Appearance.m3colors.m3primary.hslHue)
    // Chroma follows the cover: a muted cover gives a muted scheme, never a flat grey.
    readonly property real targetK: Math.max(0.2, Math.min(1, (chromatic ? sampleSat : 0.35) * 1.6))
    readonly property string seedHex: chromatic && sampleHex ? sampleHex : colorToHex(Appearance.m3colors.m3primary)
    readonly property string paletteKey: coverUrl && sampled && seedHex ? (seedHex + "|" + paletteScheme) : ""

    // Isolated Matugen palette cache (stores both dark and light modes per seed+scheme).
    readonly property int maxCacheEntries: 64
    property var failedPaletteKeys: ({})
    property var generatedPalette: null
    property string activePaletteKey: ""
    property string inflightKey: ""
    property string pendingKey: ""
    property string pendingSeed: ""
    property string pendingScheme: ""
    readonly property var activeRoles: (paletteGenerationEnabled && coverUrl && generatedPalette && activePaletteKey)
        ? (generatedPalette[dark ? "dark" : "light"] || null)
        : null
    readonly property string helperScript: Directories.scriptPath ? (Directories.scriptPath + "/colors/music_cover_palette.py") : ""

    function resetSample(): void {
        root.sampled = false;
        root.sampleSat = 0;
        root.sampleHex = "";
    }

    function clearPendingPalette(): void {
        requestTimer.stop();
        root.pendingKey = "";
        root.pendingSeed = "";
        root.pendingScheme = "";
    }

    function clearGeneratedPalette(): void {
        root.activePaletteKey = "";
        root.generatedPalette = null;
    }

    // `blend`: a new palette eases over from the one on screen, in few steps (the whole app
    // follows it).
    property bool blend: false
    // What takes these colours is out of sight (behind a Now Playing with its own): nobody sees the
    // blend, and moving every colour of the app 18 times stalled the page in front. Each step
    // finishes one role instead, so the same change is spread thin.
    property bool unseen: false
    property bool _oneByOne: false
    readonly property int _steps: root._oneByOne ? Math.max(1, Object.keys(root._toRoles || {}).length) : 18
    property var shownRoles: root.activeRoles
    property var _fromRoles: null
    property var _toRoles: null
    property real _blendAt: 1
    property int _blendStep: Math.round(root._blendAt * root._steps)
    function showRoles(): void {
        const next = root.activeRoles;
        blendAnim.stop();
        if (!root.blend || !MusicStyle.animate || !next || !root._toRoles) {
            root._toRoles = next;
            root.shownRoles = next;
            return;
        }
        root._fromRoles = root.shownRoles;
        root._blendAt = 0;
        root._toRoles = next;
        root._oneByOne = root.unseen;
        blendAnim.start();
    }
    function blendRoles(): void {
        const a = root._fromRoles, b = root._toRoles, t = root._blendStep / root._steps;
        if (!a || !b) return;
        if (t >= 1) { root.shownRoles = b; return; }
        const out = {};
        if (root._oneByOne) {
            let i = 0;
            for (const name in b) out[name] = i++ < root._blendStep ? b[name] : a[name] || b[name];
            root.shownRoles = out;
            return;
        }
        for (const name in b) {
            const x = Qt.color(a[name] || b[name]), y = Qt.color(b[name]);
            out[name] = root.rgbToHex((x.r + (y.r - x.r) * t) * 255, (x.g + (y.g - x.g) * t) * 255, (x.b + (y.b - x.b) * t) * 255);
        }
        root.shownRoles = out;
    }
    onActiveRolesChanged: root.showRoles()
    on_BlendStepChanged: if (blendAnim.running || root._blendStep >= root._steps) root.blendRoles()
    Component.onCompleted: root.showRoles()
    NumberAnimation { id: blendAnim; target: root; property: "_blendAt"; to: 1; duration: MusicStyle.npPaletteFade * (root._oneByOne ? 2 : 1); easing.type: root._oneByOne ? Easing.Linear : Easing.InOutQuad }

    function activeRole(name: string): string {
        const roles = root.shownRoles;
        const value = roles ? roles[name] : "";
        return (typeof value === "string" && value.length > 0) ? value : "";
    }

    function roleColor(name: string, fallback: color): color {
        const value = root.activeRole(name);
        return value ? Qt.color(value) : fallback;
    }

    function cachePut(key: string, entry: var): void {
        if (!key || !entry) return;
        PaletteCache.put(key, entry, root.maxCacheEntries);
    }

    function markFailed(key: string): void {
        if (!key) return;
        const keys = Object.keys(root.failedPaletteKeys);
        const nextFailed = keys.length >= root.maxCacheEntries ? ({}) : Object.assign({}, root.failedPaletteKeys);
        nextFailed[key] = true;
        root.failedPaletteKeys = nextFailed;
    }

    function startPaletteProcess(key: string, seed: string, scheme: string): void {
        if (!root.helperScript || !key || !seed) return;
        root.inflightKey = key;
        root.pendingKey = "";
        root.pendingSeed = "";
        root.pendingScheme = "";
        paletteProc.command = ["python3", root.helperScript, "--color", seed, "--scheme", scheme];
        paletteProc.running = true;
    }

    function requestPalette(): void {
        if (!root.paletteGenerationEnabled) {
            root.clearPendingPalette();
            root.clearGeneratedPalette();
            return;
        }
        const key = root.paletteKey;
        if (!key) {
            root.clearPendingPalette();
            root.clearGeneratedPalette();
            return;
        }
        if (key === root.activePaletteKey && root.generatedPalette) {
            root.clearPendingPalette();
            return;
        }
        const cached = PaletteCache.get(key);
        if (cached) {
            root.clearPendingPalette();
            root.activePaletteKey = key;
            root.generatedPalette = cached;
            return;
        }
        if (root.failedPaletteKeys[key] || !root.helperScript) {
            root.clearPendingPalette();
            root.clearGeneratedPalette();
            return;
        }
        if (paletteProc.running && root.inflightKey === key) {
            root.clearPendingPalette();
            return;
        }
        root.pendingKey = key;
        root.pendingSeed = root.seedHex;
        root.pendingScheme = root.paletteScheme;
        requestTimer.restart();
    }

    onPaletteKeyChanged: requestPalette()
    onPaletteGenerationEnabledChanged: requestPalette()
    onHelperScriptChanged: if (helperScript) requestPalette()

    Timer {
        id: requestTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (!root.paletteGenerationEnabled || !root.pendingKey || root.pendingKey !== root.paletteKey || paletteProc.running)
                return;
            root.startPaletteProcess(root.pendingKey, root.pendingSeed, root.pendingScheme);
        }
    }

    Process {
        id: paletteProc
        stdout: StdioCollector { id: paletteStdout }
        stderr: StdioCollector { id: paletteStderr }
        onExited: exitCode => {
            const doneKey = root.inflightKey;
            root.inflightKey = "";
            if (exitCode === 0) {
                try {
                    const parsed = JSON.parse(paletteStdout.text);
                    if (parsed && parsed.dark && parsed.light) {
                        const entry = { dark: parsed.dark, light: parsed.light };
                        root.cachePut(doneKey, entry);
                        if (doneKey === root.paletteKey && root.paletteGenerationEnabled) {
                            root.activePaletteKey = doneKey;
                            root.generatedPalette = entry;
                        }
                    } else {
                        root.markFailed(doneKey);
                        if (doneKey === root.paletteKey)
                            root.clearGeneratedPalette();
                        console.warn("[NowPlayingPalette] Invalid palette JSON for", doneKey);
                    }
                } catch (err) {
                    root.markFailed(doneKey);
                    if (doneKey === root.paletteKey)
                        root.clearGeneratedPalette();
                    console.warn("[NowPlayingPalette] Failed to parse palette JSON:", err);
                }
            } else {
                root.markFailed(doneKey);
                if (doneKey === root.paletteKey)
                    root.clearGeneratedPalette();
                const msg = String(paletteStderr.text || "").trim();
                if (msg) console.warn("[NowPlayingPalette]", msg);
            }

            if (root.paletteGenerationEnabled && root.pendingKey && root.pendingKey !== doneKey && root.pendingKey === root.paletteKey) {
                const cached = PaletteCache.get(root.pendingKey);
                if (cached) {
                    root.activePaletteKey = root.pendingKey;
                    root.generatedPalette = cached;
                    root.clearPendingPalette();
                } else if (root.failedPaletteKeys[root.pendingKey] || !root.helperScript) {
                    root.clearGeneratedPalette();
                    root.clearPendingPalette();
                } else {
                    root.startPaletteProcess(root.pendingKey, root.pendingSeed, root.pendingScheme);
                }
            } else if (root.pendingKey !== root.paletteKey || !root.paletteGenerationEnabled) {
                root.clearPendingPalette();
            }
        }
    }

    // A new cover eases the fallback scheme over: hue (the short way round) and chroma animate,
    // every colour follows. (Colour Behaviors on this item crash the QML creator.)
    property real hue: Math.max(0, Appearance.m3colors.m3primary.hslHue)
    property real k: 0.56
    // `to` is set here, not bound: the binding may not have caught up when the handler runs.
    function syncFallbackHue(): void {
        hueAnim.stop();
        if (root.activeRoles) {
            root.hue = root.targetHue;
            return;
        }
        let from = hue;
        const d = targetHue - from;
        if (d > 0.5) from += 1; else if (d < -0.5) from -= 1;
        hueAnim.from = from;
        hueAnim.to = targetHue;
        hueAnim.start();
    }
    function syncFallbackK(): void {
        kAnim.stop();
        if (root.activeRoles) {
            root.k = root.targetK;
            return;
        }
        kAnim.from = k;
        kAnim.to = targetK;
        kAnim.start();
    }
    onTargetHueChanged: syncFallbackHue()
    onTargetKChanged: syncFallbackK()
    NumberAnimation { id: hueAnim; target: root; property: "hue"; duration: MusicStyle.animate ? MusicStyle.npPaletteFade : 1; easing.type: Easing.InOutQuad }
    NumberAnimation { id: kAnim; target: root; property: "k"; duration: MusicStyle.animate ? MusicStyle.npPaletteFade : 1; easing.type: Easing.InOutQuad }
    function tone(sat: real, light: real): color {
        const h = ((root.hue % 1) + 1) % 1;
        return Qt.hsla(h, Math.min(1, sat * root.k), light, 1);
    }

    property color surface: { const v = root.activeRole("surface_container_low"); return v ? Qt.color(v) : (dark ? tone(0.48, 0.13) : tone(0.70, 0.95)); }
    property color ink: { const v = root.activeRole("primary"); return v ? Qt.color(v) : (dark ? tone(1.0, 0.88) : tone(0.55, 0.36)); }
    property color fg: { const v = root.activeRole("on_surface"); return v ? Qt.color(v) : (dark ? tone(0.61, 0.93) : tone(0.47, 0.17)); }
    property color sub: { const v = root.activeRole("on_surface_variant"); return v ? Qt.color(v) : (dark ? tone(0.38, 0.78) : tone(0.25, 0.41)); }
    property color accent: { const v = root.activeRole("primary"); return v ? Qt.color(v) : (dark ? tone(1.0, 0.86) : tone(0.43, 0.51)); }
    property color accentInk: { const v = root.activeRole("on_primary"); return v ? Qt.color(v) : (dark ? tone(0.62, 0.25) : Qt.rgba(1, 1, 1, 1)); }
    property color tonal: { const v = root.activeRole("secondary_container"); return v ? Qt.color(v) : (dark ? tone(0.44, 0.31) : tone(0.70, 0.90)); }
    property color tonalInk: { const v = root.activeRole("on_secondary_container"); return v ? Qt.color(v) : (dark ? tone(1.0, 0.93) : tone(0.57, 0.31)); }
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
    // whole app takes it while the cover Now Playing style is on. Uses the isolated Matugen
    // output for the user's selected shell scheme when ready; falls back to OKLCH tones
    // (tone T ≈ OKLab L = (T + 16) / 116) while loading or on error.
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
        readonly property color m3background: { const v = root.activeRole("background"); return v ? Qt.color(v) : root.oklch(root.dark ? 6 : 98, root.cN, 0); }
        readonly property color m3onBackground: { const v = root.activeRole("on_background"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 10, root.cN, 0); }
        readonly property color m3surfaceContainerLow: { const v = root.activeRole("surface_container_low"); return v ? Qt.color(v) : root.oklch(root.dark ? 10 : 96, root.cN, 0); }
        readonly property color m3surfaceContainer: { const v = root.activeRole("surface_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 12 : 94, root.cN, 0); }
        readonly property color m3surfaceContainerHigh: { const v = root.activeRole("surface_container_high"); return v ? Qt.color(v) : root.oklch(root.dark ? 17 : 92, root.cN, 0); }
        readonly property color m3surfaceContainerHighest: { const v = root.activeRole("surface_container_highest"); return v ? Qt.color(v) : root.oklch(root.dark ? 22 : 90, root.cN, 0); }
        readonly property color m3onSurface: { const v = root.activeRole("on_surface"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 10, root.cN, 0); }
        readonly property color m3onSurfaceVariant: { const v = root.activeRole("on_surface_variant"); return v ? Qt.color(v) : root.oklch(root.dark ? 80 : 30, root.cNV, 0); }
        readonly property color m3outline: { const v = root.activeRole("outline"); return v ? Qt.color(v) : root.oklch(root.dark ? 60 : 50, root.cNV, 0); }
        readonly property color m3outlineVariant: { const v = root.activeRole("outline_variant"); return v ? Qt.color(v) : root.oklch(root.dark ? 30 : 80, root.cNV, 0); }
        readonly property color m3primary: { const v = root.activeRole("primary"); return v ? Qt.color(v) : root.oklch(root.dark ? 80 : 40, root.cP, 0); }
        readonly property color m3onPrimary: { const v = root.activeRole("on_primary"); return v ? Qt.color(v) : root.oklch(root.dark ? 20 : 100, root.cP, 0); }
        readonly property color m3primaryContainer: { const v = root.activeRole("primary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 30 : 90, root.cP, 0); }
        readonly property color m3onPrimaryContainer: { const v = root.activeRole("on_primary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 10, root.cP, 0); }
        readonly property color m3secondaryContainer: { const v = root.activeRole("secondary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 30 : 90, root.cS, 0); }
        readonly property color m3onSecondaryContainer: { const v = root.activeRole("on_secondary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 10, root.cS, 0); }
        readonly property color m3tertiary: { const v = root.activeRole("tertiary"); return v ? Qt.color(v) : root.oklch(root.dark ? 80 : 40, root.cT, root.tT); }
        readonly property color m3onTertiary: { const v = root.activeRole("on_tertiary"); return v ? Qt.color(v) : root.oklch(root.dark ? 20 : 100, root.cT, root.tT); }
        readonly property color m3tertiaryContainer: { const v = root.activeRole("tertiary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 30 : 90, root.cT, root.tT); }
        readonly property color m3onTertiaryContainer: { const v = root.activeRole("on_tertiary_container"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 10, root.cT, root.tT); }
        readonly property color m3error: { const v = root.activeRole("error"); return v ? Qt.color(v) : Appearance.m3colors.m3error; }
        readonly property color m3onError: { const v = root.activeRole("on_error"); return v ? Qt.color(v) : Appearance.m3colors.m3onError; }
        readonly property color m3errorContainer: { const v = root.activeRole("error_container"); return v ? Qt.color(v) : Appearance.m3colors.m3errorContainer; }
        readonly property color m3onErrorContainer: { const v = root.activeRole("on_error_container"); return v ? Qt.color(v) : Appearance.m3colors.m3onErrorContainer; }
        readonly property color m3inverseSurface: { const v = root.activeRole("inverse_surface"); return v ? Qt.color(v) : root.oklch(root.dark ? 90 : 20, root.cN, 0); }
        readonly property color m3inverseOnSurface: { const v = root.activeRole("inverse_on_surface"); return v ? Qt.color(v) : root.oklch(root.dark ? 20 : 95, root.cN, 0); }
        readonly property color m3inversePrimary: { const v = root.activeRole("inverse_primary"); return v ? Qt.color(v) : root.oklch(root.dark ? 40 : 80, root.cP, 0); }
    }
}
