#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float seamX;
    float amp;
    float waveLen;
    float phase;
    float side; // 0.0 = left (deck A), 1.0 = right (deck B)
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 px = qt_TexCoord0 * size;
    float wave = seamX + amp * sin(px.y / max(waveLen, 1.0) + phase);
    float dSide = (side < 0.5) ? (px.x - wave) : (wave - px.x);
    float aSide = 1.0 - smoothstep(-0.75, 0.75, dSide);
    vec4 src = texture(source, qt_TexCoord0);
    fragColor = src * (aSide * qt_Opacity);
}
