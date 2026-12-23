#version 440

// A dock tile growing into its folder, as one signed distance field: a rounded
// box and its shadow. While it travels, the edge that leads (the one facing
// away from the dock) bows with the speed and the flanks draw in behind it, so
// the card stretches like a body with mass. At rest both terms are zero and it
// is exactly a rounded rectangle.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cornerRadius;
    vec2 resolution;
    vec4 box;           // centre.xy, size.zw
    vec4 fillColor;
    vec4 shadowColor;
    vec2 leadAxis;      // unit vector pointing away from the dock
    float bow;          // px the leading edge bulges by; negative while closing
    float pinch;        // px each flank draws in by
    float shadowBlur;
    float shadowDrop;
} ubuf;

float field(vec2 pixel)
{
    vec2 q = pixel - ubuf.box.xy;
    vec2 halfSize = max(ubuf.box.zw * 0.5, vec2(0.5));
    vec2 crossAxis = vec2(-ubuf.leadAxis.y, ubuf.leadAxis.x);
    float halfAlong = dot(abs(ubuf.leadAxis), halfSize);
    float halfAcross = dot(abs(crossAxis), halfSize);
    float along = dot(q, ubuf.leadAxis);
    float across = dot(q, crossAxis);

    // 0 at the dock's edge, 1 at the leading one.
    float travel = clamp(along / (2.0 * halfAlong) + 0.5, 0.0, 1.0);
    float k = clamp(across / halfAcross, -1.0, 1.0);
    along -= ubuf.bow * (1.0 - k * k) * travel;
    across *= halfAcross / max(halfAcross - ubuf.pinch * sin(travel * 3.14159265), 0.5);

    float r = min(ubuf.cornerRadius, min(halfAlong, halfAcross));
    vec2 edge = abs(vec2(across, along)) - vec2(halfAcross, halfAlong) + vec2(r);
    return length(max(edge, vec2(0.0))) + min(max(edge.x, edge.y), 0.0) - r;
}

void main()
{
    vec2 pixel = qt_TexCoord0 * ubuf.resolution;
    float d = field(pixel);
    float body = clamp(0.5 - d / clamp(fwidth(d), 0.5, 2.0), 0.0, 1.0);

    float s = field(pixel - vec2(0.0, ubuf.shadowDrop));
    float fall = clamp(1.0 - max(s, 0.0) / max(ubuf.shadowBlur, 0.001), 0.0, 1.0);
    float shadow = ubuf.shadowColor.a * fall * fall * (1.0 - body);

    vec4 fill = vec4(ubuf.fillColor.rgb * ubuf.fillColor.a, ubuf.fillColor.a) * body;
    fragColor = (fill + vec4(ubuf.shadowColor.rgb * shadow, shadow)) * ubuf.qt_Opacity;
}
