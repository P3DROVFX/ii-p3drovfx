#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float reduced;
    vec2 gridSize;
    vec4 waveFrame;
    vec4 tint;
    float waveProgress;
    float blurOpacity;
    float fromBottom;
};
layout(binding = 1) uniform sampler2D source;

// Group the four cubic B-spline weights on each axis into two linear
// samples. The resulting four bilinear reads give a smooth 4x4 footprint.
vec4 reconstruct(vec2 uv) {
    vec2 p = uv * gridSize - 0.5;
    vec2 f = fract(p);
    vec2 g = 1.0 - f;
    vec2 w0 = g * g * g / 6.0;
    vec2 w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
    vec2 w2 = (4.0 - 6.0 * g * g + 3.0 * g * g * g) / 6.0;
    vec2 w3 = f * f * f / 6.0;
    vec2 left = w0 + w1;
    vec2 right = w2 + w3;
    vec2 center = floor(p) + 0.5;
    vec2 lo = (center - w0 / left) / gridSize;
    vec2 hi = (center + 1.0 + w3 / right) / gridSize;
    vec4 top = mix(texture(source, lo), texture(source, vec2(hi.x, lo.y)), right.x);
    vec4 bottom = mix(texture(source, vec2(lo.x, hi.y)), texture(source, hi), right.x);
    return mix(top, bottom, right.y);
}

void main() {
    float coverage = 1.0;
    if (waveProgress < 1.0) {
        vec2 uv = clamp(qt_TexCoord0 * waveFrame.zw + waveFrame.xy, 0.0, 1.0);
        float travel = waveProgress;
        if (fromBottom > 0.5) {
            uv.y = 1.0 - uv.y;
            travel = 1.0 - travel;
        }

        // Each point fades gradually. Both corners start together, with
        // a smooth delay towards the centre and down the screen.
        float middle = 4.0 * uv.x * (1.0 - uv.x);
        float delay = 0.38 * uv.y + 0.18 * middle * middle;
        float amount = smoothstep(delay, delay + 0.44, travel);
        coverage = fromBottom > 0.5 ? 1.0 - amount : amount;
    }

    vec4 color = reduced > 0.5 ? reconstruct(qt_TexCoord0) : texture(source, qt_TexCoord0);
    // Break up quantization contours on the final 8-bit surface. No time
    // uniform: the grain stays still and never schedules another frame.
    float noise = fract(52.982 * fract(dot(gl_FragCoord.xy, vec2(0.06711, 0.00584))));
    color.rgb = clamp(color.rgb + (noise - 0.5) * (1.6 / 255.0) * color.a, 0.0, color.a);
    // Fade the tinted wallpaper as one image so no separate edge is drawn.
    vec4 wash = tint * qt_Opacity;
    fragColor = (wash + color * (blurOpacity * qt_Opacity * (1.0 - wash.a))) * coverage;
}
