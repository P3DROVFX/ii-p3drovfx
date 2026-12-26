#version 440
// Relief Now Playing: the field of topography.frag with a summit under the cover, colour
// steps, light, shadow and depth of field. The cover shows above a certain altitude, so its
// outline is a contour line. Lengths are logical pixels at any render scale.
// Supports dual facing organic covers during Mixer transitions while remaining bit-exact
// to the single-cover look when coverBAlpha <= 0.001 and coverAAlpha >= 0.999.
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
    vec2 peak;         // centre of cover A
    float grain;       // size of the land forms: 1 at 1280x800, more on a bigger page
    vec4 swells;       // radius (in cover radii) and height of two swells going out
    vec4 calm;         // x, y, radius x, radius y of the quiet area behind text A
    vec4 baseColor;
    vec4 inkColor;
    vec2 peakB;        // centre of incoming cover B during mix transition
    float peakRadiusB; // radius of cover B
    float coverAAlpha; // 1.0 normally; fades to 0.0 near t -> 1.0
    float coverBAlpha; // 0.0 normally; fades in smoothly from 0.0 -> 1.0
    vec4 calmB;        // x, y, radius x, radius y of the quiet area behind text B
} ubuf;
layout(binding = 1) uniform sampler2D cover;  // square cover A
layout(binding = 2) uniform sampler2D coverB; // square cover B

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
float fbm(vec3 p, float fine) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * (i < 2 ? noise(p) : mix(0.5, noise(p), fine));
        p = p * 2.03 + vec3(11.7, 3.1, 5.3);
        a *= 0.5;
    }
    return s;
}
float summitA(vec2 px) { return length((px - ubuf.peak) * vec2(0.92, 1.06)) / max(ubuf.peakRadius, 1.0); }
float summitB(vec2 px) { return length((px - ubuf.peakB) * vec2(0.92, 1.06)) / max(ubuf.peakRadiusB, 1.0); }

float baseNoise(vec2 px, float dRef, float near, float land) {
    float fine = 1.0 - near * 0.96;
    vec2 p = px / (190.0 * ubuf.grain);
    float strength = 1.9 + 0.7 * ubuf.pulse + 0.24 * ubuf.beat * land;
    vec2 warp = vec2(fbm(vec3(p * 0.9, ubuf.time * 0.6), fine),
                     fbm(vec3(p * 0.9 + 7.3, ubuf.time * 0.6 + 3.1), fine));
    float h = fbm(vec3(p + strength * warp, ubuf.time * 0.35), fine);
    float v = ((h - 0.5) * (3.2 + 0.5 * ubuf.pulse + 1.6 * ubuf.beat * land) + 0.5) * 12.0 - 6.0;
    v = 4.6 * v / sqrt(4.6 * 4.6 + v * v); // only the summit rises above the cover's line
    // A hit goes over the land: the lines spread out from the cover as it passes.
    vec2 ring = (vec2(dRef) - ubuf.swells.xz) / 0.34;
    v += dot(exp(-ring * ring), ubuf.swells.yw) * 1.8 * land;
    return v;
}

float smax(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return max(a, b) + h * h * k * 0.25;
}

void evalFields(vec2 px, bool hasB, float aAlpha, float bAlpha, out float vMap, out float vA, out float vB) {
    float dA = summitA(px);
    float nearRawA = exp(-dA * dA * 0.55);
    float nearA = nearRawA * aAlpha;
    float landA = mix(1.0, smoothstep(0.95, 1.7, dA), aAlpha);

    float dB = hasB ? summitB(px) : 1e6;
    float nearRawB = hasB ? exp(-dB * dB * 0.55) : 0.0;
    float nearB = nearRawB * bAlpha;
    float landB = hasB ? mix(1.0, smoothstep(0.95, 1.7, dB), bAlpha) : 1.0;

    // Smooth C1 combination between the two summits so contour lines form a natural
    // topographic saddle instead of a sharp centerline crease.
    float near = hasB ? clamp(nearA + nearB - nearA * nearB, 0.0, 1.0) : clamp(nearA, 0.0, 1.0);
    float land = hasB ? (landA * landB) : landA;
    float wB = hasB ? (nearB / max(nearA + nearB, 1e-4)) : 0.0;
    float dRef = hasB ? mix(dA, dB, wB) : dA;

    float v = baseNoise(px, dRef, near, land);

    float hA = 13.5 * exp(-dA * dA * 0.95);
    vA = 6.0 + v * mix(1.0, 0.0026 * ubuf.peakRadius / ubuf.grain, nearRawA) + hA;

    float hB = hasB ? (13.5 * exp(-dB * dB * 0.95)) : 0.0;
    vB = hasB ? (6.0 + v * mix(1.0, 0.0026 * ubuf.peakRadiusB / ubuf.grain, nearRawB) + hB) : 0.0;

    float moundA = hA * smoothstep(0.0, 0.55, aAlpha);
    float moundB = hasB ? (hB * smoothstep(0.0, 0.55, bAlpha)) : 0.0;
    float mapRadius = hasB ? mix(ubuf.peakRadius, ubuf.peakRadiusB, wB) : ubuf.peakRadius;
    float mound = hasB ? smax(moundA, moundB, 2.2) : moundA;
    vMap = 6.0 + v * mix(1.0, 0.0026 * mapRadius / ubuf.grain, near) + mound;
}

void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    vec3 base = ubuf.baseColor.rgb, ink = ubuf.inkColor.rgb;
    float unit = max(fwidth(px.x), 1e-3);       // logical pixels in one rendered pixel

    float aAlpha = clamp(ubuf.coverAAlpha, 0.0, 1.0);
    float bAlpha = clamp(ubuf.coverBAlpha, 0.0, 1.0);
    bool hasB = (bAlpha > 0.001 && ubuf.peakRadiusB > 1.0);

    float v, vA, vB;
    evalFields(px, hasB, aAlpha, bAlpha, v, vA, vB);
    float g = max(fwidth(v), 1e-4), slopePx = g / unit;
    float gA = max(fwidth(vA), 1e-4), slopePxA = gA / unit;
    float gB = hasB ? max(fwidth(vB), 1e-4) : 1.0;
    float slopePxB = gB / unit;

    // Focus: sharp near the cover(s), blurred far away, behind the text and under the controls.
    float textA = 1.0 - smoothstep(0.45, 1.25, length((px - ubuf.calm.xy) / max(ubuf.calm.zw, vec2(1.0))));
    float textB = (ubuf.calmB.z > 1.0 && ubuf.calmB.w > 1.0)
        ? (1.0 - smoothstep(0.45, 1.25, length((px - ubuf.calmB.xy) / ubuf.calmB.zw))) * bAlpha
        : 0.0;
    float text = max(textA, textB);
    float foot = smoothstep(ubuf.footStart, ubuf.footStart + 130.0, px.y);

    float farA = smoothstep(ubuf.focusRadius, ubuf.focusRadius * 2.3, length(px - ubuf.peak));
    float focusB = max(ubuf.focusRadius * (ubuf.peakRadiusB / max(ubuf.peakRadius, 1.0)), 1.0);
    float farB = hasB ? smoothstep(focusB, focusB * 2.3, length(px - ubuf.peakB)) : 1.0;
    float farCover = min(mix(1.0, farA, aAlpha), mix(1.0, farB, bAlpha));
    float far = max(farCover, max(0.9 * text, foot));
    float quiet = max(text, foot * 1.35);

    // Contour lines; one in five is thicker.
    float k = v * 1.45, n = floor(k + 0.5), dist = abs(k - n) / (slopePx * 1.45);
    bool index = mod(n, 5.0) < 0.5;
    float w = (index ? 2.0 : 1.0) + 0.7 * ubuf.beat * (1.0 - far);
    float line = (1.0 - smoothstep(w * 0.5 - 0.5, w * 0.5 + 0.5 + 4.5 * far, dist))
        * (index ? mix(1.0, 0.8, far) : 0.8 * (1.0 - 0.72 * far));

    float top = 13.2 - 0.4 * ubuf.pulse - 0.45 * ubuf.beat;        // above this altitude, the cover

    // Colour steps, light from the top left, shadow to the bottom right.
    vec2 grad = vec2(dFdx(v), dFdy(v) * sign(dFdy(px.y))) / unit;
    float lit = clamp(dot(grad / (length(grad) + 0.06), normalize(vec2(1.0))), -1.0, 1.0);
    float steps = smoothstep(-0.5, 0.5, (v - (top - 2.0)) / g) * 0.13
                + smoothstep(-0.5, 0.5, (v - (top - 4.2)) / g) * 0.09
                + smoothstep(-0.5, 0.5, (v - (top - 6.4)) / g) * 0.06;
    float slope = smoothstep(5.0, 11.0, v) * (1.0 - far);
    vec3 c = mix(mix(base, base * 0.80, quiet * 0.55), ink, steps);
    c = mix(c, base * 0.62, max(-lit, 0.0) * 0.30 * slope);
    c = mix(c, ink, max(lit, 0.0) * 0.07 * slope);

    // Away from the summit(s) nothing is tall enough to cast shadow: skip the second field there.
    vec2 from = px - vec2(14.0, 19.0);
    bool nearShadowA = (aAlpha > 0.001 && summitA(from) < 2.0);
    bool nearShadowB = (hasB && summitB(from) < 2.0);
    if (nearShadowA || nearShadowB) {
        float fm, fA, fB;
        evalFields(from, hasB, aAlpha, bAlpha, fm, fA, fB);
        float shA = nearShadowA ? smoothstep(top - 2.4, top + 1.4, fA) * aAlpha : 0.0;
        float shB = nearShadowB ? smoothstep(top - 2.4, top + 1.4, fB) * bAlpha : 0.0;
        c = mix(c, base * 0.34, 0.62 * max(shA, shB));
    }

    float closeA = length(px - ubuf.peak) / (max(ubuf.peakRadius, 1.0) * 1.7);
    float closeGlow = exp(-closeA * closeA) * aAlpha;
    if (hasB) {
        float closeB = length(px - ubuf.peakB) / (max(ubuf.peakRadiusB, 1.0) * 1.7);
        closeGlow = max(closeGlow, exp(-closeB * closeB) * bAlpha);
    }
    c = mix(c, ink, line * mix(0.42, 0.58, closeGlow) * (1.0 + 0.4 * ubuf.beat * (1.0 - quiet * 0.7)));

    // Cover A, and the light edge that sets it apart from any background.
    if (aAlpha > 0.001) {
        vec2 uvA = clamp((px - ubuf.peak) / (max(ubuf.peakRadius, 1.0) * 2.5) + 0.5, 0.0, 1.0);
        vec3 artA = texture(cover, uvA).rgb;
        artA = mix(artA, artA * 0.78, max(-lit, 0.0) * (1.0 - smoothstep(0.0, 2.4, vA - top)));
        float maskA = smoothstep(-0.5, 0.5, (vA - top) / gA) * aAlpha;
        float rimA = (1.0 - smoothstep(1.4, 2.6, abs(vA - top) / slopePxA)) * aAlpha;
        c = mix(c, artA, maskA);
        c = mix(c, ink, rimA);
    }

    // Incoming Cover B during Mixer transition: matching organic contour cutout & soft rim.
    if (hasB) {
        vec2 uvB = clamp((px - ubuf.peakB) / (max(ubuf.peakRadiusB, 1.0) * 2.5) + 0.5, 0.0, 1.0);
        vec3 artB = texture(coverB, uvB).rgb;
        artB = mix(artB, artB * 0.78, max(-lit, 0.0) * (1.0 - smoothstep(0.0, 2.4, vB - top)));
        float maskB = smoothstep(-0.5, 0.5, (vB - top) / gB) * bAlpha;
        float rimB = (1.0 - smoothstep(1.4, 2.6, abs(vB - top) / slopePxB)) * bAlpha;
        c = mix(c, artB, maskB);
        c = mix(c, ink, rimB);
    }

    fragColor = vec4(c, 1.0) * ubuf.qt_Opacity;
}
