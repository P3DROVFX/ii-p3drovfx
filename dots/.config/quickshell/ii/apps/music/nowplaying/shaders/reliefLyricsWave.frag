#version 440
// Circular bass-wave optical lens & reflection for Relief inline lyrics.
// Mirrors the exact swells radiating from the album art in relief.frag so the letters
// physically refract, bulge and catch a subtle highlight as each bass wave sweeps across them.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;         // lyrics item size in logical pixels
    vec2 origin;       // lyrics item top-left in ReliefMap page pixels
    vec2 peak;         // album art centre in page pixels
    float peakRadius;
    float grain;
    float pulse;
    float beat;
    vec4 swells;       // (r1, amp1, r2, amp2) in cover radii
    vec4 inkColor;
} ubuf;

layout(binding = 1) uniform sampler2D source;

vec4 sampleClamped(vec2 uv) {
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)
        return vec4(0.0);
    return texture(source, uv);
}

void main() {
    vec2 px = ubuf.origin + qt_TexCoord0 * ubuf.size;
    vec2 fromPeak = px - ubuf.peak;
    float distPeak = length(fromPeak);
    vec2 radDir = fromPeak / max(distPeak, 1e-3);
    float rc = distPeak / max(ubuf.peakRadius, 1.0);

    // Same circular wave profile as relief.frag
    vec2 ring = (vec2(rc) - ubuf.swells.xz) / 0.38;
    vec2 env = exp(-ring * ring) * ubuf.swells.yw;
    float wave = clamp(env.x + env.y, 0.0, 1.5);
    // Radial slope of the Gaussian ring acts as a cylindrical/spherical lens refraction term
    float slope = dot(env, -2.0 * ring / 0.38);

    // Outward push + lens bulge along the radial direction from the album art
    float pushPx = (wave * 11.0 + ubuf.beat * 5.0 * exp(-max(0.0, rc - 0.9) * 0.45)) * ubuf.grain;
    float lensPx = clamp(slope, -2.2, 2.2) * 7.5 * ubuf.grain;
    vec2 offsetUv = (radDir * (pushPx + lensPx)) / max(ubuf.size, vec2(1.0));
    vec2 uv = qt_TexCoord0 - offsetUv;

    // Subtle radial dispersion across the lens crest so the wave feels glassy and alive
    vec2 chroma = (radDir * (wave * 2.2 + abs(slope) * 1.1) * ubuf.grain) / max(ubuf.size, vec2(1.0));
    vec4 cBase = sampleClamped(uv);
    float rCh = sampleClamped(uv - chroma).r;
    float bCh = sampleClamped(uv + chroma).b;
    vec4 col = vec4(mix(cBase.r, rCh, 0.45 * min(1.0, wave)),
                    cBase.g,
                    mix(cBase.b, bCh, 0.45 * min(1.0, wave)),
                    cBase.a);

    // Specular wave reflection: brighten the glyphs slightly as the bass wave crest sweeps over
    float sheen = clamp(wave * 0.34 + max(0.0, -slope) * 0.08, 0.0, 0.45);
    vec3 lit = mix(col.rgb, vec3(col.a), sheen * 0.55);
    fragColor = vec4(lit, col.a) * ubuf.qt_Opacity;
}
