#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    vec2 texelStep;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    vec4 sum = texture(source, uv);
    float total = 1.0;
    float sigma = max(0.15, 0.3 * (radius + 0.5));
    float falloff = -0.5 / (sigma * sigma);

    // A linear fetch at the weighted centroid integrates two adjacent texels.
    // Walk both sides symmetrically, including the last unpaired tap.
    float limit = ceil(radius);
    for (int i = 1; i <= 25; i += 2) {
        float a = float(i);
        if (a > limit)
            break;
        float b = a + 1.0;
        float wa = exp(a * a * falloff);
        float wb = b <= limit ? exp(b * b * falloff) : 0.0;
        float weight = wa + wb;
        vec2 offset = texelStep * (a + wb / weight);
        sum += (texture(source, uv - offset) + texture(source, uv + offset)) * weight;
        total += 2.0 * weight;
    }
    fragColor = sum * (qt_Opacity / total);
}
