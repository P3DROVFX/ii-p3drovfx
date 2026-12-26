#version 440

// The rim of a glass tile, a rounded rectangle: light only, drawn over its fill.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cornerRadius;
    vec2 resolution;
    float edgeLight;    // "Refracted light border"
    float splay;        // how far the lit arcs reach around the outline
} ubuf;

// The light of the Liquid Glass panels: the formulas and constants of the "ii" Hyprglass
// patch (integrations/hyprglass/patches, edgeLightGlow and the outline line) and of
// panels.lua's ii_liquid_base, with one change. The plugin leaves the sides across the light
// with no line and darkens them, which on something this small eats half the shape: here they
// keep a faint line (FAINT) and are hardly darkened.
const vec2 LIGHT = vec2(-0.7880, 0.6157); // bevel_angle 232, clockwise from the top: bottom left
const float BEVEL_SIZE = 1.15;
const float BRIGHT = 0.50;
const float FAINT = 0.17;
const float BACKDROP = 0.45; // stands for the screen, which a shader here cannot read

// d: signed distance to the outline in logical px, negative inside. n: outward direction.
// aa: one screen pixel in logical px. depth: how deep the glass is at its middle.
vec4 rim(float d, vec2 n, float aa, float depth)
{
    float facing = dot(n, LIGHT);
    float splay = clamp(ubuf.splay, 0.0, 1.0);

    float self = clamp(0.5 - d / aa, 0.0, 1.0);
    float out1 = clamp(0.5 - (d + 0.95 * BEVEL_SIZE) / aa, 0.0, 1.0);
    float out2 = clamp(0.5 - (d + 1.75 * BEVEL_SIZE) / aa, 0.0, 1.0);
    float line = clamp(0.78 * self * (1.0 - out1) + 0.28 * self * (1.0 - out2), 0.0, 1.0);
    float directional = clamp(pow(max(facing, 0.0), mix(7.5, 1.8, splay))
        + 0.78 * pow(max(-facing, 0.0), mix(9.0, 2.4, splay)), 0.0, 1.0);
    float lineA = line * mix(FAINT, BRIGHT, directional);

    float fold = clamp(depth / 18.28, 3.0, 9.0);
    float band = 1.0 - smoothstep(0.0, 2.2 * fold, max(-d, 0.0));
    float glow = max(facing, 0.0) + 0.78 * max(-facing, 0.0);
    float gain = ubuf.edgeLight * band * (1.1 * glow - 0.25);
    float added = 0.5 * self * (BACKDROP * max(gain, 0.0) + 0.10 * ubuf.edgeLight * band * band * glow);
    float dimmed = 0.15 * self * max(-gain, 0.0);

    // Premultiplied: the glow adds light, its far side takes a little, the line covers both.
    vec4 color = vec4(vec3(added), dimmed);
    color = color * (1.0 - lineA) + vec4(vec3(1.0, 0.99, 0.97) * lineA, lineA);
    return color * ubuf.qt_Opacity;
}

void main()
{
    vec2 halfSize = max(ubuf.resolution * 0.5, vec2(0.5));
    vec2 p = qt_TexCoord0 * ubuf.resolution - halfSize;
    float r = min(ubuf.cornerRadius, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - halfSize + vec2(r);
    vec2 outer = max(q, vec2(0.0));
    float d = length(outer) + min(max(q.x, q.y), 0.0) - r;

    // Outward direction of the nearest edge.
    vec2 n = length(outer) > 0.001 ? normalize(outer) : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    n *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    fragColor = rim(d, n, max(fwidth(p.x), 0.05), min(halfSize.x, halfSize.y));
}
