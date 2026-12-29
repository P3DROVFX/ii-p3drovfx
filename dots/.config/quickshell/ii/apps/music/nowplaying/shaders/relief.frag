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
} ubuf;
layout(binding = 1) uniform sampler2D cover; // square
layout(binding = 2) uniform sampler2D cover2;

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
float summit(vec2 px) { return length((px - ubuf.peak) * vec2(0.92, 1.06)) / ubuf.peakRadius; }
float summit2(vec2 px) { return length((px - ubuf.peak2) * vec2(0.92, 1.06)) / ubuf.peakRadius2; }
float rough;           // what the land adds to the edge of the ink, left here by field()
float second;          // > 0 where the second summit is the higher one
float waveCrest;       // 0..1 circular bass wave amplitude at this fragment
float field(vec2 px) {
    float d = summit(px);
    float near = exp(-d * d * 0.55) * ubuf.rise, hill = 13.5 * exp(-d * d * 0.95) * ubuf.rise, radius = ubuf.peakRadius;
    second = -1.0;
    d /= max(ubuf.rise, 0.05);
    if (ubuf.rise2 > 0.0) {
        float e = summit2(px);
        float near2 = exp(-e * e * 0.55) * ubuf.rise2, hill2 = 13.5 * exp(-e * e * 0.95) * ubuf.rise2;
        second = hill2 - hill;
        radius = mix(radius, ubuf.peakRadius2, near2 / max(near + near2, 1e-4));
        near = max(near, near2);
        hill = max(hill, hill2);
        d = min(d, e / max(ubuf.rise2, 0.05));
    }
    float fine = 1.0 - near * 0.96;
    float land = smoothstep(0.88, 1.45, d);     // bass waves push the land outward, not the cover coast

    // Circular bass waves radiating from the album art centre: displace the field radially
    // outward so contour lines visibly spread away from the cover on every bass hit.
    vec2 fromPeak = px - ubuf.peak;
    float distPeak = length(fromPeak);
    vec2 radDir = fromPeak / max(distPeak, 1e-3);
    float rc = distPeak / max(ubuf.peakRadius, 1.0);
    vec2 ring = (vec2(rc) - ubuf.swells.xz) / 0.38;
    float wave = dot(exp(-ring * ring), ubuf.swells.yw);
    waveCrest = clamp(wave, 0.0, 1.4) * land;
    float radialPush = (wave * 44.0 + (ubuf.pulse * 14.0 + ubuf.beat * 20.0) * exp(-max(0.0, rc - 0.9) * 0.45))
        * ubuf.grain * land;

    vec2 p = (px - radDir * radialPush) / (190.0 * ubuf.grain);
    float strength = 1.9 + 0.7 * ubuf.pulse + 0.24 * ubuf.beat * land;
    vec2 warp = vec2(fbm(vec3(p * 0.9, ubuf.time * 0.6), fine),
                     fbm(vec3(p * 0.9 + 7.3, ubuf.time * 0.6 + 3.1), fine));
    float h = fbm(vec3(p + strength * warp, ubuf.time * 0.35), fine);
    rough = clamp((warp.x - 0.5) * 0.5 + (h - 0.5) * 0.24, -0.2, 0.2);
    float v = ((h - 0.5) * (3.2 + 0.5 * ubuf.pulse + 1.6 * ubuf.beat * land) + 0.5) * 12.0 - 6.0;
    v = 4.6 * v / sqrt(4.6 * 4.6 + v * v); // only the summit rises above the cover's line
    // Circular bass ridge traveling outward across the topography.
    v += wave * 2.3 * land;
    return 6.0 + v * mix(1.0, 0.0026 * radius / ubuf.grain, near) + hill;
}
void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    float unit = max(fwidth(px.x), 1e-3);       // logical pixels in one rendered pixel
    float v = field(px), g = max(fwidth(v), 1e-4), slopePx = g / unit;
    float other = second;
    float crest = waveCrest;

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
    // Away from the summit nothing is tall enough to cast it: skip the second field there.
    vec2 from = px - vec2(14.0, 19.0);
    if ((ubuf.rise > 0.0 && summit(from) < 2.0) || (ubuf.rise2 > 0.0 && summit2(from) < 2.0))
        c = mix(c, base * 0.34, 0.62 * smoothstep(top - 2.4, top + 1.4, field(from)));
    float close = length(px - ubuf.peak) / (ubuf.peakRadius * 1.7), close2 = length(px - ubuf.peak2) / (ubuf.peakRadius2 * 1.7);
    c = mix(c, ink, line * mix(0.42, 0.58, max(ubuf.rise * exp(-close * close), ubuf.rise2 * exp(-close2 * close2))) * (1.0 + (0.4 * ubuf.beat + 0.55 * crest) * (1.0 - quiet * 0.65)));

    // The cover, and the light edge that sets it apart from any background.
    vec2 uv = clamp((px - ubuf.peak) / (ubuf.peakRadius * 2.5) + 0.5, 0.0, 1.0);
    vec2 uv2 = clamp((px - ubuf.peak2) / (ubuf.peakRadius2 * 2.5) + 0.5, 0.0, 1.0);
    vec3 art = mix(texture(cover, uv).rgb, texture(cover2, uv2).rgb, smoothstep(-0.5, 0.5, other / max(fwidth(other), 1e-4)));
    art = mix(art, art * 0.78, max(-lit, 0.0) * (1.0 - smoothstep(0.0, 2.4, v - top)));
    c = mix(c, art, smoothstep(-0.5, 0.5, (v - top) / g));
    c = mix(c, ink, 1.0 - smoothstep(1.4, 2.6, abs(v - top) / slopePx));
    fragColor = vec4(c, 1.0) * ubuf.qt_Opacity;
}
