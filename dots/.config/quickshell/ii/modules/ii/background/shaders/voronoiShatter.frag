#version 440

// Ported from skwd-paper (MIT License, Copyright 2025-2026 liixini)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    vec2 aspectRatio;
    vec2 origin;
} ubuf;

layout(binding = 1) uniform sampler2D fromImage;
layout(binding = 2) uniform sampler2D toImage;

vec2 hash2(vec2 p) {
    return fract(sin(vec2(dot(p, vec2(127.1, 311.7)),
                          dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float scale = 14.0;
    vec2 p = vec2(uv.x * ubuf.aspectRatio.x, uv.y) * scale;
    vec2 g = floor(p);
    vec2 f = fract(p);
    float min_d = 100.0;
    vec2 cell = g;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 nb = vec2(float(x), float(y));
            vec2 q = nb + hash2(g + nb) - f;
            float d = dot(q, q);
            if (d < min_d) {
                min_d = d;
                cell = g + nb;
            }
        }
    }
    vec2 h = hash2(cell);
    vec2 dir = normalize(h - 0.5 + vec2(0.0001));
    float seed = h.x;
    float shard_p = smoothstep(seed * 0.5, seed * 0.5 + 0.5, ubuf.progress);
    vec2 displaced = clamp(uv - vec2(dir.x / max(ubuf.aspectRatio.x, 0.001), dir.y) * shard_p * 1.5, vec2(0.0), vec2(1.0));
    vec4 a = texture(fromImage, displaced);
    vec4 b = texture(toImage, uv);
    fragColor = mix(a, b, smoothstep(0.0, 0.5, shard_p)) * ubuf.qt_Opacity;
}
