#version 440
// The played part of the relief seek bar: a travelling sine with round ends. Each pixel looks
// for the nearest point of the curve between its two ends, so nothing is clipped and moving
// the phase rebuilds no geometry.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float startX;
    float endX;
    float amplitude;
    float phase;      // in wavelengths
    float wavelength;
    float thickness;
    vec2 size;
    vec4 inkColor;
} ubuf;

void main() {
    vec2 px = qt_TexCoord0 * ubuf.size;
    float mid = ubuf.size.y * 0.5, k = 6.28318531 / ubuf.wavelength;
    float x = clamp(px.x, ubuf.startX, ubuf.endX);
    for (int i = 0; i < 4; i++) {
        float a = x * k - ubuf.phase * 6.28318531;
        float y = mid + ubuf.amplitude * sin(a) - px.y, dy = ubuf.amplitude * k * cos(a);
        x = clamp(x - (x - px.x + y * dy) / (1.0 + dy * dy), ubuf.startX, ubuf.endX);
    }
    float d = distance(px, vec2(x, mid + ubuf.amplitude * sin(x * k - ubuf.phase * 6.28318531)));
    float unit = max(fwidth(px.x), 1e-3);
    float shown = clamp(0.5 - (d - ubuf.thickness * 0.5) / unit, 0.0, 1.0);
    fragColor = vec4(ubuf.inkColor.rgb, 1.0) * shown * ubuf.qt_Opacity;
}
