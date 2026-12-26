#version 440

// The rim of a glass plate of any shape, read from the plate's own alpha: light only.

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

layout(binding = 1) uniform sampler2D plate;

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

const float REACH = 8.0;

float inside(vec2 p)
{
    vec2 uv = p / ubuf.resolution;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return 0.0;
    return texture(plate, uv).a;
}

void main()
{
    vec2 p = qt_TexCoord0 * ubuf.resolution;
    float aa = max(fwidth(p.x), 0.05);
    if (inside(p) < 0.004) {
        fragColor = vec4(0.0);
        return;
    }

    // The way out is where the empty samples around this one are.
    vec2 way = vec2(0.0);
    for (int i = 0; i < 16; i++) {
        float angle = 0.3926991 * float(i);
        vec2 dir = vec2(cos(angle), sin(angle));
        for (int k = 1; k <= 4; k++)
            way += dir * (1.0 - inside(p + dir * REACH * 0.25 * float(k)));
    }
    if (length(way) < 0.01) {
        fragColor = vec4(0.0);
        return;
    }
    vec2 n = normalize(way);

    // Walk it to the outline, from a pixel inside so the outline's own pixels find it too.
    float d = -REACH;
    float last = inside(p - n);
    for (int i = 1; i <= 18; i++) {
        float t = -1.0 + 0.5 * float(i);
        float here = inside(p + n * t);
        if (here < 0.5) {
            d = -(t - 0.5 + 0.5 * clamp((last - 0.5) / max(last - here, 0.001), 0.0, 1.0));
            break;
        }
        last = here;
    }
    fragColor = rim(d, n, aa, min(ubuf.resolution.x, ubuf.resolution.y) * 0.5);
}
