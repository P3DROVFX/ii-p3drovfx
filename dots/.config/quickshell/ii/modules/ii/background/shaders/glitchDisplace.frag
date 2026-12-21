#version 440

// Ported from skwd-wall (MIT License, Copyright 2025-2026 liixini)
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

float hash2(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
    float p = clamp(ubuf.progress, 0.0, 1.0);
    vec2 uv = qt_TexCoord0;
    float row = floor(uv.y * 36.0);
    float jitter = (hash2(vec2(row, floor(p * 14.0))) - 0.5) * 2.0;
    float strength = sin(p * 3.14159265);
    float shift = jitter * 0.08 * strength;
    vec2 uv_s = vec2(clamp(uv.x + shift, 0.0, 1.0), uv.y);
    float split = 0.012 * strength;
    float src_mix = step(hash2(vec2(row, 7.0)), p);
    vec4 col;
    if (src_mix > 0.5) {
        col = vec4(
            texture(toImage, vec2(clamp(uv_s.x + split, 0.0, 1.0), uv_s.y)).r,
            texture(toImage, uv_s).g,
            texture(toImage, vec2(clamp(uv_s.x - split, 0.0, 1.0), uv_s.y)).b,
            texture(toImage, uv_s).a
        );
    } else {
        col = vec4(
            texture(fromImage, vec2(clamp(uv_s.x + split, 0.0, 1.0), uv_s.y)).r,
            texture(fromImage, uv_s).g,
            texture(fromImage, vec2(clamp(uv_s.x - split, 0.0, 1.0), uv_s.y)).b,
            texture(fromImage, uv_s).a
        );
    }
    fragColor = col * ubuf.qt_Opacity;
}
