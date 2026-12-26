#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float blur;
    float visibleWidth;
    vec2 extent;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    // Close the ends of the strip without remapping any of its pixels.
    float edge = abs(uv.x - 0.5) * extent.x - 0.5 * visibleWidth;
    float feather = 1.0 + 18.0 * blur;
    float mask = 1.0 - smoothstep(-feather, feather, edge);

    // Sample neighbouring mip texels in one pass. The bias is relative to
    // the layer's native resolution, so the blur follows logical pixels.
    float radius = 12.0 * blur;
    float bias = log2(1.0 + radius);
    vec2 stepUV = vec2(radius * 0.68) / max(extent, vec2(1.0));
    vec4 color = texture(source, uv, bias) * 0.32;
    color += texture(source, uv + stepUV, bias) * 0.17;
    color += texture(source, uv - stepUV, bias) * 0.17;
    color += texture(source, uv + vec2(stepUV.x, -stepUV.y), bias) * 0.17;
    color += texture(source, uv + vec2(-stepUV.x, stepUV.y), bias) * 0.17;
    fragColor = color * (mask * qt_Opacity);
}
