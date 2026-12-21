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
    float intensity = sin(p * 3.14159265);
    vec2 c = uv - vec2(0.5);
    vec2 dir = c * intensity * 0.15;
    vec2 uvPlus = clamp(uv + dir, vec2(0.0), vec2(1.0));
    vec2 uvMinus = clamp(uv - dir, vec2(0.0), vec2(1.0));
    vec3 oldc = vec3(
        texture(fromImage, uvPlus).r,
        texture(fromImage, uv).g,
        texture(fromImage, uvMinus).b
    );
    vec3 newc = vec3(
        texture(toImage, uvPlus).r,
        texture(toImage, uv).g,
        texture(toImage, uvMinus).b
    );
    vec3 mixed = mix(oldc, newc, smoothstep(0.4, 0.6, p));
    vec3 bloom = vec3(0.0);
    for (int i = 1; i <= 4; i++) {
        float r = float(i) * 0.01 * intensity;
        bloom += texture(toImage, clamp(uv + vec2(r, 0.0), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(toImage, clamp(uv - vec2(r, 0.0), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(toImage, clamp(uv + vec2(0.0, r), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(toImage, clamp(uv - vec2(0.0, r), vec2(0.0), vec2(1.0))).rgb;
    }
    bloom /= 16.0;
    mixed = mix(mixed, mixed + bloom * 0.5, intensity);
    fragColor = vec4(mixed, 1.0) * ubuf.qt_Opacity;
}
