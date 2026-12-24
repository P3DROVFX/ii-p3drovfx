#version 440
layout(location = 0) in vec3 vCoords;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 matrix;
    mat4 yuvToRgb;
    vec4 sigma;    // strong and medium blur, in texture coordinates (xy, zw)
    float opacity;
    float solid;   // share of the band that keeps the full blur
};
layout(binding = 1) uniform sampler2D lumaTexture;
layout(binding = 2) uniform sampler2D chromaTexture;

// The profile of the bar's blur over a still wallpaper
// (modules/ii/background/shaders/barBlur.frag); change them together.
void main() {
    float ramp = clamp((vCoords.z - solid) / (1.0 - solid), 0.0, 1.0);
    float strongWeight = 1.0 - smoothstep(0.0, 0.55, ramp);
    float coverage = 1.0 - smoothstep(0.0, 1.0, ramp);
    coverage *= coverage;

    // A 7x7 Gaussian over the mipmap whose texels are about one step apart.
    vec2 spread = mix(sigma.zw, sigma.xy, strongWeight) * 0.75;
    float lumaLod = max(0.0, log2(spread.y * float(textureSize(lumaTexture, 0).y)));
    float chromaLod = max(0.0, lumaLod - 1.0);
    vec3 yuv = vec3(0.0);
    float total = 0.0;
    for (int y = -3; y <= 3; ++y) {
        for (int x = -3; x <= 3; ++x) {
            vec2 at = vCoords.xy + vec2(x, y) * spread;
            float weight = exp(-0.28125 * float(x * x + y * y)); // (0.75 step)^2 / 2
            yuv += weight * vec3(textureLod(lumaTexture, at, lumaLod).r, textureLod(chromaTexture, at, chromaLod).rg);
            total += weight;
        }
    }
    vec3 rgb = clamp((yuvToRgb * vec4(yuv / total, 1.0)).rgb, 0.0, 1.0);
    fragColor = vec4(rgb, 1.0) * (coverage * opacity);
}
