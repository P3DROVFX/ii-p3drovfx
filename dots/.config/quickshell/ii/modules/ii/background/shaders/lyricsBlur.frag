#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // Fraction of half-height around vertical center kept completely sharp (0..1).
    float sharpZone;
    // Maximum blur radius at the top/bottom edges, in logical pixels.
    float maxRadius;
    // Item size in logical pixels to convert radius into UV space.
    float itemWidth;
    float itemHeight;
    // Fraction of height at top and bottom that dissolves to transparent.
    float edgeFadeFraction;
    // 0..1 focus reveal: 1 keeps the center sharp, 0 blurs the entire column.
    float focusReveal;
    // Upper alpha bound for blurred pixels so they stay strictly below
    // Hyprland's layer-shell ignore_alpha when desktop widget blur is active
    // (1.0 disables capping).
    float maxBlurredAlpha;
};

layout(binding = 1) uniform sampler2D source;

const int TAPS = 48;
const float GOLDEN_ANGLE = 2.39996323;

// Single-pass variable-radius Gaussian disc blur symmetric around the vertical
// center, combined with top/bottom edge fade. Avoids nested FBOs and ghosting
// artifacts on transparent text layers.
void main() {
    float dist = abs(qt_TexCoord0.y - 0.5) * 2.0;
    float focusedAmount = sharpZone < 0.999 ? smoothstep(sharpZone, 1.0, dist) : 0.0;
    float amount = mix(1.0, focusedAmount, clamp(focusReveal, 0.0, 1.0));
    float radius = maxRadius * amount;

    vec4 color;
    if (radius < 0.35) {
        color = texture(source, qt_TexCoord0);
    } else {
        vec2 toUv = vec2(radius / max(itemWidth, 1.0), radius / max(itemHeight, 1.0));
        vec4 sum = vec4(0.0);
        float weightSum = 0.0;
        for (int i = 0; i < TAPS; i++) {
            float f = (float(i) + 0.5) / float(TAPS);
            float r = sqrt(f);
            float a = float(i) * GOLDEN_ANGLE;
            float w = exp(-2.5 * f);
            vec2 uv = qt_TexCoord0 + vec2(cos(a), sin(a)) * r * toUv;
            vec4 sampleColor = (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0)
                ? texture(source, uv)
                : vec4(0.0);
            sum += sampleColor * w;
            weightSum += w;
        }
        color = sum / weightSum;
    }

    float fade = edgeFadeFraction > 0.001
        ? smoothstep(0.0, edgeFadeFraction, qt_TexCoord0.y)
          * smoothstep(0.0, edgeFadeFraction, 1.0 - qt_TexCoord0.y)
        : 1.0;

    vec4 outColor = color * fade * qt_Opacity;

    if (amount > 0.001 && maxBlurredAlpha < 0.999 && outColor.a > 0.0001) {
        float blurMask = smoothstep(0.0, 0.08, amount);
        float cap = mix(1.0, max(maxBlurredAlpha, 0.0), blurMask);
        if (cap <= 0.001) {
            outColor = vec4(0.0);
        } else {
            // Smooth tanh compression (written with exp for GLSL 100 es compat):
            // preserves faint blur tails 1:1 while staying strictly below cap.
            float x = outColor.a / cap;
            float e2 = exp(-2.0 * x);
            float targetAlpha = cap * ((1.0 - e2) / (1.0 + e2));
            outColor *= (targetAlpha / outColor.a);
        }
    }

    fragColor = outColor;
}
