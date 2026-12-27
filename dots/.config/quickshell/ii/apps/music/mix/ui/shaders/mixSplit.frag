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
    float cornerRadius;
    vec4 deckAColor;
    vec4 deckBColor;
};

float roundedRectSdf(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    float wave = seamX + amp * sin(px.y / max(waveLen, 1.0) + phase);
    float tB = smoothstep(-0.75, 0.75, px.x - wave);

    float dBox = roundedRectSdf(px - 0.5 * size, 0.5 * size, min(cornerRadius, 0.5 * min(size.x, size.y)));
    float aBox = 1.0 - smoothstep(-0.75, 0.75, dBox);

    vec4 col = mix(deckAColor, deckBColor, tB);
    fragColor = col * (aBox * qt_Opacity);
}
