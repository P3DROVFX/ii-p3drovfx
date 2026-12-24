#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    vec2 pointer;
    vec4 accent;
    float radius;
    float aspect;
    float heat;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * extent;
    // Center-crop the texture without rendering an intermediate image.
    float ratio = extent.x / extent.y / aspect;
    vec2 crop = min(vec2(ratio, 1.0 / ratio), vec2(1.0));
    vec4 art = texture(source, (uv - 0.5) * crop + 0.5);

    float r = min(radius, 0.5 * extent.y);
    vec2 d = abs(p - 0.5 * extent) - 0.5 * extent + r;
    float edge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
    float aa = max(fwidth(edge), 0.001);
    float mask = 1.0 - smoothstep(-0.5 * aa, 0.5 * aa, edge);
    // Leave some of the card's dotted wash visible at the lower right.
    vec2 corner = (extent - p) / vec2(106.0, 90.0);
    float fade = smoothstep(0.12, 0.74, uv.x) * (1.0 - 0.72 * exp(-dot(corner, corner)));

    // Continue the NeuralCard pointer light across the opaque cover.
    vec2 delta = (p - pointer) / (extent.y * 0.44);
    float glow = heat * exp(-dot(delta, delta));
    art.rgb += (art.a - art.rgb) * accent.rgb * glow * 0.48;
    fragColor = art * (mask * fade * qt_Opacity);
}
