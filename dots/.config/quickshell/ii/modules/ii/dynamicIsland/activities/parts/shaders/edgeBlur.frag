#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The item's size, the reach of the blur from either end and its largest
    // radius, all in logical pixels.
    float itemWidth;
    float itemHeight;
    float band;
    float maxRadius;
    // How much of it each end has, 0 to 1.
    float startAmount;
    float endAmount;
    // Opacity left at the very edge.
    float edgeOpacity;
};

layout(binding = 1) uniform sampler2D source;

const int TAPS = 40;
const float GOLDEN_ANGLE = 2.39996323;

// The background's progressiveBlur at both ends of a strip at once: the radius itself
// grows towards the edge, so nothing ghosts, and the middle costs one tap.
void main() {
    float x = qt_TexCoord0.x * itemWidth;
    float start = startAmount * (1.0 - smoothstep(0.0, band, x));
    float end = endAmount * (1.0 - smoothstep(0.0, band, itemWidth - x));
    float amount = max(start, end);
    float radius = maxRadius * amount;

    vec4 color;
    if (radius < 0.4) {
        color = texture(source, qt_TexCoord0);
    } else {
        vec2 toUv = radius / max(vec2(itemWidth, itemHeight), vec2(1.0));
        vec4 sum = vec4(0.0);
        float weights = 0.0;
        for (int i = 0; i < TAPS; i++) {
            float f = (float(i) + 0.5) / float(TAPS);
            float a = float(i) * GOLDEN_ANGLE;
            float w = exp(-2.5 * f);
            sum += texture(source, qt_TexCoord0 + vec2(cos(a), sin(a)) * sqrt(f) * toUv) * w;
            weights += w;
        }
        color = sum / weights;
    }
    fragColor = color * mix(1.0, edgeOpacity, amount * amount) * qt_Opacity;
}
