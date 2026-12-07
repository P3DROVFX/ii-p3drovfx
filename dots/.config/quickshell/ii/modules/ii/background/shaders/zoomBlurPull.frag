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

const float PI = 3.14159265358979;
const float strength_v = 0.4;

float Linear_ease(float begin, float change, float duration, float time) {
    return change * time / duration + begin;
}

float Exponential_easeInOut(float begin, float change, float duration, float time) {
    if (time <= 0.0) return begin;
    if (time >= duration) return begin + change;
    time = time / (duration / 2.0);
    if (time < 1.0) return change / 2.0 * pow(2.0, 10.0 * (time - 1.0)) + begin;
    return change / 2.0 * (-pow(2.0, -10.0 * (time - 1.0)) + 2.0) + begin;
}

float Sinusoidal_easeInOut(float begin, float change, float duration, float time) {
    return -change / 2.0 * (cos(PI * time / duration) - 1.0) + begin;
}

float rand(vec2 co) {
    return fract(sin(dot(co.xy, vec2(12.9898, 78.233))) * 43758.5453);
}

vec4 crossFade(vec2 uv, float dissolve) {
    vec2 cuv = clamp(uv, vec2(0.0), vec2(1.0));
    return mix(texture(fromImage, cuv), texture(toImage, cuv), dissolve);
}

void main() {
    vec2 texCoord = qt_TexCoord0;
    float p = ubuf.progress;
    vec2 center = vec2(Linear_ease(0.25, 0.5, 1.0, p), 0.5);
    float dissolve = Exponential_easeInOut(0.0, 1.0, 1.0, p);
    float strength = Sinusoidal_easeInOut(0.0, strength_v, 0.5, p);
    if (strength < 0.005) {
        fragColor = crossFade(texCoord, dissolve) * ubuf.qt_Opacity;
        return;
    }
    vec4 color = vec4(0.0);
    float total = 0.0;
    vec2 toCenter = center - texCoord;
    float offset = rand(texCoord);
    for (int i = 0; i <= 12; i++) {
        float percent = (float(i) + offset) / 12.0;
        float weight = 4.0 * (percent - percent * percent);
        color += crossFade(texCoord + toCenter * percent * strength, dissolve) * weight;
        total += weight;
    }
    fragColor = (color / max(total, 0.0001)) * ubuf.qt_Opacity;
}
