#version 440

// Ported from skwd-paper (MIT License, Copyright 2025-2026 liixini)
layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_alpha;
layout(location = 2) in float v_bright;
layout(location = 3) in float v_mix;

layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float style;
    float dpr;
    vec2 resolution;
    vec2 grid;
} ubuf;

layout(binding = 1) uniform sampler2D fromImage;
layout(binding = 2) uniform sampler2D toImage;

void main() {
    if (v_alpha < 0.004) {
        discard;
    }
    vec2 uv = clamp(v_uv + (gl_PointCoord - 0.5) * (1.15 / max(ubuf.grid, vec2(1.0))), vec2(0.0), vec2(1.0));
    float k = clamp(v_mix, 0.0, 1.0);
    vec3 rgb;
    if (k < 0.001) {
        rgb = texture(fromImage, uv).rgb;
    } else if (k > 0.999) {
        rgb = texture(toImage, uv).rgb;
    } else {
        rgb = mix(texture(fromImage, uv).rgb, texture(toImage, uv).rgb, k);
    }
    float a = clamp(v_alpha, 0.0, 1.0) * ubuf.qt_Opacity;
    fragColor = vec4(rgb * v_bright * a, a);
}
