#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // Canvas alpha from which a pixel is left transparent so the compositor
    // continues blurring the real wallpaper behind translucent widgets.
    float holeThreshold;
};

// The wallpaper copy (premultiplied) and the widget canvas, both in window space.
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D maskSource;

void main() {
    float maskAlpha = texture(maskSource, qt_TexCoord0).a;
    float keep = 1.0 - step(holeThreshold, maskAlpha);
    fragColor = texture(source, qt_TexCoord0) * keep * qt_Opacity;
}
