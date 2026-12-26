#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float reduced;
    vec2 gridSize;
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
    vec4 color = reduced > 0.5 ? reconstruct(qt_TexCoord0) : texture(source, qt_TexCoord0);
    // Break up quantization contours on the final 8-bit surface. No time
    // uniform: the grain stays still and never schedules another frame.
    float noise = fract(52.982 * fract(dot(gl_FragCoord.xy, vec2(0.06711, 0.00584))));
    color.rgb = clamp(color.rgb + (noise - 0.5) * (1.6 / 255.0) * color.a, 0.0, color.a);
    fragColor = color * qt_Opacity;
}
