#version 440
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 matrix;
    mat4 yuvToRgb;
    float opacity;
};
layout(binding = 1) uniform sampler2D lumaTexture;
layout(binding = 2) uniform sampler2D chromaTexture;
void main() {
    vec4 yuv = vec4(texture(lumaTexture, uv).r, texture(chromaTexture, uv).rg, 1.0);
    fragColor = vec4(clamp((yuvToRgb * yuv).rgb, 0.0, 1.0), 1.0) * opacity;
}
