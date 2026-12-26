#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    vec2 extent;
    vec2 origin;
    vec4 accent;
};
layout(binding = 1) uniform sampler2D source;

// Stable per-cell jitter and brightness. Only the wave moves through the grain.
vec3 grain(vec2 cell) {
    vec3 p = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 delta = (uv - origin) * extent;
    float d = length(delta);
    float reach = length(max(origin, 1.0 - origin) * extent);
    float travel = progress * (2.0 - progress);
    float radius = reach * travel;
    float breadth = clamp(min(extent.x, extent.y) * 0.105, 76.0, 156.0);
    float band = min(breadth, 16.0 + radius * 0.24);
    float x = (d - radius) / band;
    float strength = smoothstep(0.0, 0.045, progress)
                   * (1.0 - smoothstep(0.48, 1.0, progress));

    // The leading edge pushes the image and the trough draws it gently back.
    // Displacement stays below two logical pixels, even on a HiDPI output.
    float wave = exp(-2.4 * x * x) * sin(5.0 * x);
    vec2 offset = delta / max(d, 32.0) * (1.85 * wave * strength);
    vec4 paper = texture(source, clamp(uv + offset / extent, 0.0, 1.0));
    float aa = 0.5 * fwidth(delta.x);

    if (x < -2.6 || x > 1.1) {
        fragColor = paper * qt_Opacity;
        return;
    }

    // Rounded pinpricks follow a wider, softer wake behind the bright rim.
    vec2 grid = (delta + offset) / 5.0;
    vec3 seed = grain(floor(grid));
    vec2 local = (fract(grid) - 0.5) * 5.0 + (seed.xy - 0.5) * 1.85;
    float size = mix(0.48, 1.12, seed.z);
    float speck = 1.0 - smoothstep(size - aa, size + aa, length(local));
    float phase = x + 0.45 * seed.x;
    float dust = speck * (0.12 + 0.44 * seed.z)
               * exp(-2.1 * phase * phase);
    float rim = exp(-13.0 * x * x);
    float wake = exp(-1.15 * (x + 0.55) * (x + 0.55));
    float light = strength * (0.083 * rim + 0.048 * wake + dust);
    vec3 tint = mix(accent.rgb, vec3(1.0), 0.62 + 0.30 * speck);
    fragColor = mix(paper, vec4(tint, 1.0), light) * qt_Opacity;
}
