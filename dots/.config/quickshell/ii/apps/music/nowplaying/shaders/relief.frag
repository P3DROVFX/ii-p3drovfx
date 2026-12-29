#version 440
// Relief Now Playing: the field of topography.frag with a summit under the cover, colour
// steps, light, shadow and depth of field. The cover shows above a certain altitude, so its
// outline is a contour line. Lengths are logical pixels at any render scale.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float pulse;       // 0..1, weight of the bass, slow
    float beat;        // 0..1, the last hit, quick
    float peakRadius;
    float focusRadius; // sharp up to here
    float footStart;   // y where the map starts to blur under the controls
    vec2 resolution;
    vec2 peak;         // centre of the cover
    float grain;       // size of the land forms: 1 at 1280x800, more on a bigger page
    vec4 swells;       // radius (in cover radii) and height of two swells going out
    vec4 calm;         // x, y, radius x, radius y of the quiet area behind the text
    vec4 baseColor;
    vec4 inkColor;
    // The next song, while it takes over: a second summit and its colours.
    vec4 baseColor2;
    vec4 inkColor2;
    vec2 peak2;
    vec2 origin;       // the corner its ink comes from
    float peakRadius2;
    float focusRadius2;
    float rise;        // height of each summit, 0..1
    float rise2;
    float spread;      // 0..1, how far the ink got
    float hiTime;      // monotonic high-frequency noise time (never wraps)
    float drive;       // 0..1, adaptive musical pace/intensity (low for slow ballads, high for energetic tracks)
    // Extra shockwave slots (2 & 3) and sustained heavy sub-bass state.
    vec4 swells2;      // radius, height; radius, height (slots 2 and 3 for rapid double/triple kicks)
    vec2 bassSustain;  // x: sustained heavy sub-bass hold (0..1), y: slow outward pressure phase (0..2*PI)
    float bassFlow;    // 0..5 continuous outward contour-line flow phase (wraps mod 5 seamlessly)
    float radialFlow;  // monotonic outward pattern travel (never wraps or snaps back; spawns new patterns from cover)
    // Multi-band frequency choreography (from 32-band cava spectrum).
    vec4 bandsEnergy;  // x: lowMid, y: mid, z: high, w: spectral centroid
    vec4 bandsHit;     // x: lowMidHit, y: midHit, z: highHit, w: spectral flux
    vec4 phases;       // x: groovePhase, y: melodyPhase, z: shimmerPhase, w: driftAngle
    vec4 specA;        // 4 smoothed frequency zones: sub-bass, bass, lower-mid, upper-low-mid
    vec4 specB;        // 4 smoothed frequency zones: mid, upper-mid, presence, air/brilliance
    vec4 swellForce;   // 0..1, how hard the hit behind each swell was (slots 0..3)
    float spin;        // radians the four corners are turned
} ubuf;
layout(binding = 1) uniform sampler2D cover; // square
layout(binding = 2) uniform sampler2D cover2;

vec2 rot2(vec2 v, float a) {
    float s = sin(a), c = cos(a);
    return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// Value noise on whole numbers below 2^24, exact in a float: both sides of a cell get the same
// corner whatever order the compiler picks (a fract-of-a-product hash tears the coast).
vec4 wrap(vec4 x) { return x - floor((x + 0.5) / 289.0) * 289.0; }
vec4 permute(vec4 x) { x = wrap(x); return wrap((x * 34.0 + 10.0) * x); }
float noise(vec3 x) {
    vec3 i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    vec4 column = permute(permute(i.x + vec4(0.0, 1.0, 0.0, 1.0)) + i.y + vec4(0.0, 0.0, 1.0, 1.0));
    vec4 c = mix(permute(column + i.z), permute(column + i.z + 1.0), f.z) / 289.0;
    vec2 e = mix(c.xz, c.yw, f.x);
    return mix(e.x, e.y, f.y);
}
// fine = 0 silences the two fine octaves: the coast of the cover is smooth.
// hiPhase & hiBoost animate the fine octaves independently with high-frequency energy.
float fbm(vec3 p, float fine, float hiPhase, float hiBoost) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) {
        if (i < 2) {
            s += a * noise(p);
        } else {
            vec3 hp = p + vec3(0.0, 0.0, hiPhase * (i == 2 ? 0.55 : 0.95));
            float n = noise(hp);
            s += a * mix(0.5, 0.5 + (n - 0.5) * (1.0 + hiBoost), fine);
        }
        p = p * 2.03 + vec3(11.7, 3.1, 5.3);
        a *= 0.5;
    }
    return s;
}
float summit(vec2 px) { return length((px - ubuf.peak) * vec2(0.92, 1.06)) / ubuf.peakRadius; }
float summit2(vec2 px) { return length((px - ubuf.peak2) * vec2(0.92, 1.06)) / ubuf.peakRadius2; }
float rough;           // what the land adds to the edge of the ink, left here by field()
float second;          // > 0 where the second summit is the higher one
float waveCrest;       // 0..1 circular bass wave amplitude at this fragment
float shimmerCrest;    // 0..1 melodic & high-frequency shimmer energy at this fragment
float apron;           // the slope that carries the lines on, from the foot of the summit to the edges of the page
float hillHeight;      // summit elevation contribution at this fragment (for contour spacing & colour plateaus)
float minD;            // closest rise-weighted summit distance (symmetric across peak and peak2)
// The land at a place of the page, 0..1, and what warps it (yz): the cylinder around the album art
// that travels outwards with the music. How the music bends it here is the same wherever it is
// looked at from, so the rim of the page can show it turned.
struct Swing { float push, glide, hiAngle, fine, hiPhase, hiBoost, strength, twist, coast; };
vec3 ground(vec2 px, vec2 center, Swing s) {
    vec2 from = px - center;
    float far = length(from) / max(244.0 * ubuf.grain, 1.0);
    // The land forms keep about the same size all the way out: a plain log of the distance made
    // them small and slow around the cover, where the lines piled up.
    float radialCoord = log(max(far, 0.22) + 2.0) * 5.0 - ubuf.radialFlow - s.push;
    float ang = atan(from.y, from.x) + s.glide + s.hiAngle;
    float beyond = max(0.0, far - 1.8);
    // Taper girth to zero at the origin so a moving polar centre never exposes a starburst pinch.
    float girth = (2.95 + 0.3 * beyond * beyond / (beyond + 0.6)) * smoothstep(0.0, 0.35, far);
    vec3 pRad = vec3(cos(ang) * girth, sin(ang) * girth, radialCoord);
    // The land also changes by itself all the time, bass or not: the cylinder slides through the
    // noise, each of the three layers its own way, so it goes nowhere as a whole.
    float t = ubuf.time;
    vec2 warp = vec2(fbm(pRad * 0.88 + vec3(1.3, 2.7, 0.0) + t * vec3(0.62, 0.46, 0.0), s.fine, s.hiPhase, s.hiBoost * 0.5),
                     fbm(pRad * 0.88 + vec3(7.3, 3.1, 4.9) + t * vec3(-0.46, 0.62, 0.0), s.fine, s.hiPhase, s.hiBoost * 0.5));
    warp = rot2(warp - 0.5, s.twist) + 0.5;
    float warpAng = (warp.x - 0.5) * s.strength * 0.40 * s.coast;
    float warpRad = (warp.y - 0.5) * s.strength * 1.08 * s.coast;
    vec3 pWarped = vec3(rot2(pRad.xy, warpAng), pRad.z + warpRad);
    return vec3(fbm(pWarped + t * vec3(-0.27, -0.36, 0.0), s.fine, s.hiPhase, s.hiBoost), warp);
}
float field(vec2 px) {
    float riseSum = max(ubuf.rise + ubuf.rise2, 1e-4);
    float w2 = ubuf.rise2 / riseSum;
    vec2 activePeak = mix(ubuf.peak, ubuf.peak2, w2);
    float activeRadius = mix(ubuf.peakRadius, ubuf.peakRadius2, w2);

    float d1raw = summit(px);
    float d1 = ubuf.rise > 1e-4 ? d1raw / ubuf.rise : 1e4;
    float near = exp(-d1raw * d1raw * 0.55) * ubuf.rise, hill = 13.5 * exp(-d1raw * d1raw * 0.95) * ubuf.rise, radius = ubuf.peakRadius, reach = d1raw;
    float d = d1;
    second = -1.0;
    if (ubuf.rise2 > 0.0) {
        float d2raw = summit2(px);
        float d2 = ubuf.rise2 > 1e-4 ? d2raw / ubuf.rise2 : 1e4;
        float near2 = exp(-d2raw * d2raw * 0.55) * ubuf.rise2, hill2 = 13.5 * exp(-d2raw * d2raw * 0.95) * ubuf.rise2;
        second = hill2 - hill;
        reach = mix(d1raw, d2raw, w2);
        radius = mix(radius, ubuf.peakRadius2, near2 / max(near + near2, 1e-4));
        near = max(near, near2);
        hill = max(hill, hill2);
        d = min(d1, d2);
    }
    minD = d;
    apron = 26.0 * exp(-reach * 0.32);
    float fine = 1.0 - near * 0.96;
    float land = smoothstep(0.88, 1.45, d);     // waves push the land outward, not the cover coast
    float shockLand = smoothstep(0.72, 1.15, d); // shockwaves visibly detach right off the cover outline
    float coast = smoothstep(0.68, 1.22, d) * (1.0 - smoothstep(1.45, 2.55, d));
    hillHeight = hill;

    float lowMid    = ubuf.bandsEnergy.x;
    float mid       = ubuf.bandsEnergy.y;
    float high      = ubuf.bandsEnergy.z;
    float lowMidHit = ubuf.bandsHit.x;
    float midHit    = ubuf.bandsHit.y;
    float highHit   = ubuf.bandsHit.z;
    float flux      = ubuf.bandsHit.w;
    float drive     = ubuf.drive;
    float kinetic   = 0.28 + 0.72 * drive;     // scales oscillatory motion down for slow, calm songs

    // The rim of the page (its four corners, mostly) turns as one piece around the centre, now one
    // way, now the other: the same land seen from a turned place. It is blended with the still
    // middle, not twisted into it, so nothing stretches. Crisp highs only add fine detail.
    vec2 uvN = clamp(px / max(ubuf.resolution, vec2(1.0)), 0.0, 1.0);
    vec2 cornerUv = step(vec2(0.5), uvN);
    vec2 cornerPx = cornerUv * ubuf.resolution;
    vec2 fromCorner = px - cornerPx;
    float cornerRadius = min(ubuf.resolution.x, ubuf.resolution.y) * 0.44;
    float cornerDist = length(fromCorner) / max(cornerRadius, 1.0);
    float cornerMask = pow(smoothstep(1.02, 0.0, cornerDist), 1.65) * land;
    float ultraHigh = clamp(ubuf.specB.w * 0.90 + ubuf.specB.z * 0.35, 0.0, 1.0);
    float cornerGate = smoothstep(0.18, 0.58, ultraHigh * 0.60 + highHit * 0.95) * (0.22 + 0.78 * drive);
    vec2 hub = ubuf.resolution * 0.5;
    float rim = abs(ubuf.spin) > 0.0005 ? smoothstep(1.12, 1.25, length((px - hub) / hub)) * land : 0.0;
    vec2 turnedPx = hub + rot2(px - hub, -ubuf.spin);
    if (rim > 0.0) {
        float turnedReach = length((turnedPx - activePeak) * vec2(0.92, 1.06)) / max(activeRadius, 1.0);
        apron = mix(apron, 26.0 * exp(-0.32 * turnedReach), rim);
    }

    // Polar geometry around the active album art centre (symmetric across song transitions).
    vec2 fromPeak = px - activePeak;
    float distPeak = length(fromPeak);
    float rc = distPeak / max(activeRadius, 1.0);
    float rcFlow = distPeak / max(244.0 * ubuf.grain, 1.0);
    float angle = atan(fromPeak.y, fromPeak.x);

    // 4 concurrent shockwaves radiating from the album art (swells = slots 0,1; swells2 = slots 2,3)
    // so rapid double/triple kicks launch distinct concentric rings without cancelling each other.
    vec4 sr = vec4(ubuf.swells.x, ubuf.swells.z, ubuf.swells2.x, ubuf.swells2.z);
    vec4 sa = vec4(ubuf.swells.y, ubuf.swells.w, ubuf.swells2.y, ubuf.swells2.w);
    vec4 dr = vec4(rc) - sr;
    // A soft hit is a thin line going out, a hard one a wide front with a wake behind it.
    vec4 frontWidth = mix(vec4(0.52), vec4(0.19), step(vec4(0.0), dr)) * (0.45 + 0.75 * ubuf.swellForce);
    vec4 shockEnv = exp(-(dr * dr) / (frontWidth * frontWidth)) * sa;
    float shockFront = shockEnv.x + shockEnv.y + shockEnv.z + shockEnv.w;
    vec4 wakeMask = smoothstep(vec4(0.20), vec4(-0.18), dr) * exp(-max(vec4(0.0), -dr) * 1.75) * sa * (0.3 + 0.7 * ubuf.swellForce);
    float shockWake = dot(sin(dr * 8.5), wakeMask) * 0.42;
    float wakeSum = wakeMask.x + wakeMask.y + wakeMask.z + wakeMask.w;

    // Sustained heavy sub-bass (e.g. long multi-second 808s): broad slow pressure wave.
    float bassHold = ubuf.bassSustain.x;
    float subPhase = ubuf.bassSustain.y;
    float subEnv = exp(-max(0.0, rc - 0.85) * 0.28);
    float subRoll = 0.5 + 0.5 * sin(rc * 2.1 - subPhase);
    float subWave = bassHold * subRoll * subEnv;

    waveCrest = clamp(shockFront * 1.15 + max(0.0, shockWake) * 0.55 + subWave * 0.85, 0.0, 1.65) * shockLand;

    // Outward-blooming cylindrical coordinate space centred on the album art:
    // As `ubuf.radialFlow` advances monotonically with bass & music, EVERY island, valley,
    // elevation step, and contour line is born inside the album art and travels permanently
    // outward to the edges of the screen — never snapping back!
    float shockRadialPush = (shockFront * 0.30 + wakeSum * 0.12 + shockWake * 0.07
        + (ubuf.pulse * 0.05 + ubuf.beat * 0.10) * exp(-max(0.0, rc - 0.85) * 0.45)) * land;
    // Subtle tangential glide from mids/low-mids (scaled by kinetic so slow songs stay serene).
    float swirlAngle = (
        sin(rcFlow * 1.35 - ubuf.phases.y) * (0.022 * mid + 0.015 * midHit)
        + cos(rcFlow * 0.85 + ubuf.phases.x) * (0.028 * lowMid + 0.018 * lowMidHit)
    ) * kinetic * land;
    float hiAngle = sin(rcFlow * 4.0 - ubuf.phases.z * 2.0 + angle * 4.0) * (0.007 * high + 0.010 * highHit) * drive * land;

    // Living domain warp in cylindrical space: smooth right at the cover outline (d < 1.3)
    // so the album art edge stays crisp, while full-strength islands travel outward across the page.
    float hiPhase = ubuf.hiTime * 0.55;
    float hiBoost = ((0.14 * high + 0.18 * highHit) * kinetic + (0.34 * ultraHigh + 0.38 * highHit) * cornerGate * cornerMask) * land;
    float strength = 1.9 + 0.52 * ubuf.pulse + 0.24 * ubuf.beat * land + 0.35 * shockFront * land
        + 0.34 * bassHold * subEnv * land
        + (0.26 * lowMid + 0.24 * mid + 0.12 * midHit * kinetic + 0.10 * flux * drive) * land;
    float warpTwist = ((mid - lowMid) * (0.08 + 0.16 * drive) + sin(ubuf.phases.y) * (0.04 + 0.10 * drive) * mid
        + (midHit - lowMidHit) * 0.12 * drive) * land;
    Swing swing = Swing(shockRadialPush, swirlAngle, hiAngle, fine, hiPhase, hiBoost, strength, warpTwist, smoothstep(0.70, 1.38, d));
    vec3 land3 = vec3(0.5);
    if (rim < 1.0) land3 += (ground(px, activePeak, swing) - 0.5) * (1.0 - rim);
    if (rim > 0.0) land3 += (ground(turnedPx, activePeak, swing) - 0.5) * rim;
    // Two lands averaged are flatter than either.
    land3 = (land3 - 0.5) / sqrt(rim * rim + (1.0 - rim) * (1.0 - rim)) + 0.5;
    float h = land3.x;
    vec2 warp = land3.yz;
    rough = clamp((warp.x - 0.5) * 0.5 + (h - 0.5) * 0.24, -0.2, 0.2);

    // 8-zone spatial frequency resonance (gentle breathing in calm songs, fuller when drive rises).
    float a0 = angle + ubuf.phases.w;
    float a1 = angle - ubuf.phases.w;
    vec4 lowModes = vec4(
        cos(rc * 1.35 - ubuf.phases.x),
        cos(a0 * 2.0 + rc * 0.9 - ubuf.phases.x),
        sin(a0 * 2.0 - rc * 1.1 + ubuf.phases.x),
        cos(a0 * 3.0 + rc * 1.35 - ubuf.phases.y)
    );
    vec4 highModes = vec4(
        sin(a1 * 3.0 - rc * 1.7 + ubuf.phases.y),
        cos(a1 * 4.0 + rc * 2.1 - ubuf.phases.y),
        sin(a1 * 5.0 - rc * 2.7 + ubuf.phases.z * 2.0),
        cos(a1 * 6.0 + rc * 3.4 - ubuf.phases.z * 3.0)
    );
    float lowDance = dot(lowModes, ubuf.specA) * (0.16 + 0.18 * drive);
    float highDance = dot(highModes, ubuf.specB) * ((0.06 + 0.10 * drive) + 0.24 * cornerGate * cornerMask);
    float coastDance = (
        cos(angle * 3.0 + ubuf.phases.y) * (ubuf.specA.z * 0.08 + ubuf.specB.x * 0.10)
        + sin(angle * 5.0 - ubuf.phases.z) * (ubuf.specB.z * 0.05 + ubuf.specB.w * 0.07) * drive
    ) * coast * (0.28 + 0.22 * drive);

    shimmerCrest = clamp(
        ((ultraHigh * 0.45 + highHit * 0.65) * cornerGate * cornerMask)
        + max(0.0, highDance) * (0.18 + 0.26 * high * drive),
        0.0, 1.25
    ) * land;

    float contrast = 3.2 + 0.46 * ubuf.pulse + 1.40 * ubuf.beat * land + 0.44 * bassHold * subEnv * land
        + (0.30 * lowMid + 0.26 * mid + 0.22 * midHit * kinetic + 0.12 * high * drive) * land;
    float v = ((h - 0.5) * contrast + 0.5) * 12.0 - 6.0;
    v += (lowDance + highDance) * (0.88 + 0.22 * flux * drive) * land + coastDance;
    // Soft-clamp terrain height strictly below the cover threshold so no detached cover holes appear.
    v = 4.45 * v / sqrt(4.45 * 4.45 + v * v);
    float outerLand = smoothstep(1.12, 1.65, d);
    v += (shockFront * 2.10 + shockWake * 1.00 + (subRoll - 0.35) * 1.60 * bassHold * subEnv) * outerLand;
    v = 5.15 * v / sqrt(5.15 * 5.15 + v * v);
    // Gentler land at the foot of the summit, so what leaves the cover passes through.
    float foot = smoothstep(1.0, 1.5, d) * (1.0 - smoothstep(1.9, 3.2, d));
    return 6.0 + v * mix(1.0, 0.0020 * radius / ubuf.grain, near) * (1.0 - 0.45 * foot) + hill;
}
void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float unit = max(fwidth(px.x), 1e-3);       // logical pixels in one rendered pixel
    float v = field(px), g = max(fwidth(v), 1e-4), slopePx = g / unit;
    float other = second;
    float crest = waveCrest;
    float shimmer = shimmerCrest;
    float hillV = hillHeight, apronV = apron, coverD = minD;

    // The colours: a wash of the second pair, its edge torn by the land, thin ahead of itself
    // and darker where the pigment gathers.
    vec3 base = ubuf.baseColor.rgb, ink = ubuf.inkColor.rgb;
    if (ubuf.spread > 0.0) {
        float way = length(px - ubuf.origin) / length(ubuf.resolution);
        float edge = ubuf.spread * 1.8 - 0.4 - way - rough;
        float wash = 0.34 * smoothstep(-0.18, 0.0, edge) + 0.66 * smoothstep(-0.015, 0.05, edge);
        base = mix(base, ubuf.baseColor2.rgb, wash);
        ink = mix(ink, ubuf.inkColor2.rgb, wash);
        // Two pigments halfway are not mud: keep the wet edge vivid.
        base = clamp(mix(vec3(dot(base, vec3(0.299, 0.587, 0.114))), base, 1.0 + 2.4 * wash * (1.0 - wash)), 0.0, 1.0);
        float rim = (edge - 0.012) / (edge > 0.012 ? 0.06 : 0.012);
        base *= 1.0 - 0.2 * exp(-rim * rim);
    }

    // Focus: sharp near the cover, blurred far away, behind the text and under the controls.
    float text = 1.0 - smoothstep(0.45, 1.25, length((px - ubuf.calm.xy) / ubuf.calm.zw));
    float foot = smoothstep(ubuf.footStart, ubuf.footStart + 130.0, px.y);
    float away = max(smoothstep(ubuf.focusRadius, ubuf.focusRadius * 2.3, length(px - ubuf.peak)), 1.0 - ubuf.rise);
    if (ubuf.rise2 > 0.0)
        away = min(away, max(smoothstep(ubuf.focusRadius2, ubuf.focusRadius2 * 2.3, length(px - ubuf.peak2)), 1.0 - ubuf.rise2));
    float far = max(away, max(0.9 * text, foot));
    float quiet = max(text, foot * 1.35);

    // Contour lines; one in five is thicker.
    // The lines follow `apron` instead of the summit: its steep side crowded them around the
    // album art and left them on the flat right after it, with nowhere to go. On this long slope
    // `ubuf.bassFlow` (wrapping mod 5) carries them to the edges of the page.
    float k = (v - hillV) * 1.45 + apronV + ubuf.bassFlow + crest * 0.55;
    float n = floor(k + 0.5);
    float gk = max(fwidth(k), 1e-4) / unit;
    float dist = abs(k - n) / gk;
    bool index = mod(n, 5.0) < 0.5;
    float w = (index ? 2.0 : 1.0)
        + (0.72 * ubuf.beat + 0.45 * crest + 0.32 * ubuf.bassSustain.x + 0.16 * ubuf.bandsHit.y + (index ? 0.18 * ubuf.bandsHit.z : 0.08 * ubuf.bandsEnergy.z)) * (1.0 - far);
    float line = (1.0 - smoothstep(w * 0.5 - 0.5, w * 0.5 + 0.5 + 4.5 * far, dist))
        * (index ? mix(1.0, 0.8, far) : 0.8 * (1.0 - 0.72 * far));

    float top = 13.2 - 0.28 * ubuf.pulse - 0.34 * ubuf.beat - 0.24 * ubuf.bassSustain.x - 0.08 * ubuf.bandsEnergy.x; // above this altitude, the cover

    // Colour steps: evaluate on `landV` (without the summit's steep hill boost) so distinct
    // coloured island regions form out in the landscape (around the title & left side) rather
    // than forming a solid bright halo prematurely right around the album art.
    vec2 grad = vec2(dFdx(v), dFdy(v) * sign(dFdy(px.y))) / unit;
    float energySum = min(1.0, (ubuf.bandsEnergy.x + ubuf.bandsEnergy.y + ubuf.bandsEnergy.z) * 1.5);
    float lightAngle = 0.785398 + (ubuf.bandsEnergy.w - 0.5) * 0.32 * energySum + sin(ubuf.phases.y) * 0.10 * ubuf.bandsEnergy.y;
    vec2 lightDir = vec2(cos(lightAngle), sin(lightAngle));
    float lit = clamp(dot(grad / (length(grad) + 0.06), lightDir), -1.0, 1.0);
    float landV = v - hillV * 0.88;
    float gl = max(fwidth(landV), 1e-4);
    float farBloom = smoothstep(1.35, 2.20, coverD);
    float steps = (smoothstep(-0.5, 0.5, (landV - 9.4) / gl) * 0.13
                + smoothstep(-0.5, 0.5, (landV - 7.8) / gl) * 0.09
                + smoothstep(-0.5, 0.5, (landV - 6.2) / gl) * 0.06) * farBloom;
    float slope = smoothstep(5.0, 11.0, v) * (1.0 - far);
    vec3 c = mix(mix(base, base * 0.80, quiet * 0.55), ink, steps);
    c = mix(c, base * 0.62, max(-lit, 0.0) * 0.30 * slope);
    c = mix(c, ink, max(lit, 0.0) * (0.07 + 0.03 * ubuf.bandsEnergy.y + 0.04 * ubuf.bandsHit.z) * slope);
    // Away from the summit nothing is tall enough to cast it: skip the second field there.
    vec2 from = px - vec2(14.0, 19.0);
    if ((ubuf.rise > 0.0 && summit(from) < 2.0) || (ubuf.rise2 > 0.0 && summit2(from) < 2.0))
        c = mix(c, base * 0.34, 0.62 * smoothstep(top - 2.4, top + 1.4, field(from)));
    float close = length(px - ubuf.peak) / (ubuf.peakRadius * 1.7), close2 = length(px - ubuf.peak2) / (ubuf.peakRadius2 * 1.7);
    float lineBoost = (0.42 * ubuf.beat + 0.68 * crest + 0.24 * shimmer + 0.12 * ubuf.bandsHit.y) * (1.0 - quiet * 0.65);
    float lineAlpha = clamp(line * mix(0.42, 0.58, max(ubuf.rise * exp(-close * close), ubuf.rise2 * exp(-close2 * close2))) * (1.0 + lineBoost), 0.0, 0.96);
    c = mix(c, ink, lineAlpha);

    // The cover, and the light edge that sets it apart from any background.
    vec2 uv = clamp((px - ubuf.peak) / (ubuf.peakRadius * 2.5) + 0.5, 0.0, 1.0);
    vec2 uv2 = clamp((px - ubuf.peak2) / (ubuf.peakRadius2 * 2.5) + 0.5, 0.0, 1.0);
    vec3 art = mix(texture(cover, uv).rgb, texture(cover2, uv2).rgb, smoothstep(-0.5, 0.5, other / max(fwidth(other), 1e-4)));
    art = mix(art, art * 0.78, max(-lit, 0.0) * (1.0 - smoothstep(0.0, 2.4, v - top)));
    c = mix(c, art, smoothstep(-0.5, 0.5, (v - top) / g));
    c = mix(c, ink, 1.0 - smoothstep(1.4, 2.6, abs(v - top) / slopePx));
    fragColor = vec4(c, 1.0) * ubuf.qt_Opacity;
}
