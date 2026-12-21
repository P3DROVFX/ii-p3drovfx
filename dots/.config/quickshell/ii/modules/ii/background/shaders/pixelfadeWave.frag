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

void main() {
    float p = ubuf.progress;
    vec2 uv = qt_TexCoord0;
    float wave_x = (uv.x + uv.y) * 0.5;
    float wave_p = smoothstep(0.0, 1.0, p * 1.6 - wave_x * 0.6);
    float bump = sin(wave_p * 3.14159265);
    float blocks = mix(800.0, 10.0, bump);
    vec2 grid = vec2(blocks * ubuf.aspectRatio.x, blocks);
    vec2 q = clamp(floor(uv * grid) / grid + 0.5 / grid, vec2(0.0), vec2(1.0));
    vec4 a = texture(fromImage, q);
    vec4 b = texture(toImage, q);
    fragColor = mix(a, b, smoothstep(0.0, 1.0, wave_p)) * ubuf.qt_Opacity;
}
