#version 440
// The relief map blurred once, small, for every piece of glass over it. The source has
// mipmaps, so 49 taps 8 px apart cover a 16 px Gaussian without missing the thin lines.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 tap; // 8 px in texture coordinates
} ubuf;
layout(binding = 1) uniform sampler2D source;

void main() {
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int y = -3; y <= 3; y++) {
        for (int x = -3; x <= 3; x++) {
            vec2 at = vec2(float(x), float(y));
            float weight = exp(-dot(at, at) * 0.125);
            sum += texture(source, clamp(qt_TexCoord0 + at * ubuf.tap, 0.0, 1.0)).rgb * weight;
            total += weight;
        }
    }
    fragColor = vec4(sum / total, 1.0) * ubuf.qt_Opacity;
}
