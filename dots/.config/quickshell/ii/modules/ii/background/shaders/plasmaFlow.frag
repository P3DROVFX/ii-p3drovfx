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

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main() {
    float p = ubuf.progress;
    vec2 uv = qt_TexCoord0;
    vec2 flow = vec2(
        noise(uv * 5.0 + vec2(p * 2.0, 0.0)),
        noise(uv * 5.0 + vec2(0.0, p * 2.0))
    ) - 0.5;
    float intensity = sin(p * 3.14159265) * 0.18;
    vec2 distorted = clamp(uv + flow * intensity, vec2(0.0), vec2(1.0));
    vec4 a = texture(fromImage, distorted);
    vec4 b = texture(toImage, distorted);
    fragColor = mix(a, b, smoothstep(0.2, 0.8, p)) * ubuf.qt_Opacity;
}
