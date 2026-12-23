#version 440
// Dark glass over the relief map: the shared blurred map, tinted, cut to four corner radii.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 1) in vec2 pageCoord;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 area;
    vec4 corners;
    vec4 tint;
} ubuf;
layout(binding = 1) uniform sampler2D behind;

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * ubuf.size;
    vec2 side = p.x < 0.0 ? ubuf.corners.xw : ubuf.corners.yz;
    float r = p.y < 0.0 ? side.x : side.y;
    vec2 q = abs(p) - ubuf.size * 0.5 + r;
    float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    float shown = clamp(0.5 - d / max(fwidth(p.x), 1e-3), 0.0, 1.0);
    vec3 map = texture(behind, clamp(pageCoord, 0.0, 1.0)).rgb;
    fragColor = vec4(mix(map, ubuf.tint.rgb, ubuf.tint.a), 1.0) * shown * ubuf.qt_Opacity;
}
