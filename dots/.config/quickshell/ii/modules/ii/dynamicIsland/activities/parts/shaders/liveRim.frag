#version 440

// A card's progress as a rim along its own outline: it starts at the top centre, runs
// clockwise with round ends, and carries a pool of light and halftone at its tip.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    vec4 rimColor;
    vec4 trackColor;
    float progress;
    float rimWidth;
    float inset;    // the rim's outer edge, from the card's
    float radius;   // the card's own
    float glow;     // the light at the tip
} ubuf;

const float PI = 3.14159265;

float box(vec2 p, vec2 size, float r)
{
    vec2 edge = abs(p) - size * 0.5 + vec2(r);
    return min(max(edge.x, edge.y), 0.0) + length(max(edge, vec2(0.0))) - r;
}

// Length along the outline to the point of it nearest `p`, clockwise from the top centre.
float around(vec2 p, vec2 h, float r)
{
    float q = PI * r * 0.5;
    vec2 a = abs(p) - h;
    if (a.x > 0.0 && a.y > 0.0) {
        if (p.x > 0.0)
            return p.y < 0.0 ? h.x + atan(a.x, a.y) * r : h.x + q + 2.0 * h.y + atan(a.y, a.x) * r;
        return p.y > 0.0 ? 3.0 * h.x + 2.0 * q + 2.0 * h.y + atan(a.x, a.y) * r
            : 3.0 * h.x + 3.0 * q + 4.0 * h.y + atan(a.y, a.x) * r;
    }
    if (a.y > a.x) {
        if (p.y > 0.0)
            return 2.0 * h.x + 2.0 * q + 2.0 * h.y - p.x;
        return p.x >= 0.0 ? p.x : 4.0 * h.x + 4.0 * h.y + 4.0 * q + p.x;
    }
    return p.x > 0.0 ? h.x + q + h.y + p.y : 3.0 * h.x + 3.0 * q + 3.0 * h.y - p.y;
}

vec2 pointAt(float s, vec2 h, float r)
{
    float q = PI * r * 0.5;
    if (s < h.x) return vec2(s, -h.y - r);
    s -= h.x;
    if (s < q) return vec2(h.x + sin(s / r) * r, -h.y - cos(s / r) * r);
    s -= q;
    if (s < 2.0 * h.y) return vec2(h.x + r, -h.y + s);
    s -= 2.0 * h.y;
    if (s < q) return vec2(h.x + cos(s / r) * r, h.y + sin(s / r) * r);
    s -= q;
    if (s < 2.0 * h.x) return vec2(h.x - s, h.y + r);
    s -= 2.0 * h.x;
    if (s < q) return vec2(-h.x - sin(s / r) * r, h.y + cos(s / r) * r);
    s -= q;
    if (s < 2.0 * h.y) return vec2(-h.x - r, h.y - s);
    s -= 2.0 * h.y;
    if (s < q) return vec2(-h.x - cos(s / r) * r, -h.y - sin(s / r) * r);
    return vec2(-h.x + (s - q), -h.y - r);
}

void main()
{
    vec2 p = (qt_TexCoord0 - vec2(0.5)) * ubuf.resolution;
    float aa = max(fwidth(p.x), 0.001);
    float half_ = ubuf.rimWidth * 0.5;
    float off = ubuf.inset + half_;
    vec2 line = max(ubuf.resolution - vec2(2.0 * off), vec2(2.0));
    float r = clamp(ubuf.radius - off, 1.0, min(line.x, line.y) * 0.5);
    vec2 h = max(line * 0.5 - vec2(r), vec2(0.0));
    float perimeter = 4.0 * (h.x + h.y) + 2.0 * PI * r;
    float done = clamp(ubuf.progress, 0.0, 1.0);
    vec2 tip = pointAt(done * perimeter, h, r);

    float line_ = box(p, line, r);
    float rim = clamp(0.5 - (abs(line_) - half_) / aa, 0.0, 1.0);
    vec4 color = vec4(0.0);

    // The light, inside the card only: a soft pool, and dots that shrink away from the rim.
    if (ubuf.glow > 0.001) {
        float inside = clamp(0.5 - box(p, ubuf.resolution, min(ubuf.radius, min(ubuf.resolution.x, ubuf.resolution.y) * 0.5)) / aa, 0.0, 1.0);
        vec2 d = p - tip;
        float pool = exp(-dot(d, d) / (52.0 * 52.0));
        float inward = 1.0 - smoothstep(1.0, 21.0, -line_ - half_);
        const float pitch = 4.6;
        vec2 cell = p + vec2(1000.0 * pitch);
        cell.x += mod(floor(cell.y / pitch), 2.0) * pitch * 0.5;
        float amount = pool * inward * ubuf.glow;
        float dotRadius = pitch * 0.30 * amount;
        float halftone = (1.0 - smoothstep(dotRadius - 0.55, dotRadius + 0.55, length(mod(cell, pitch) - vec2(0.5 * pitch))))
            * smoothstep(0.05, 0.4, amount);
        float light = max(0.24 * pool * (0.2 + 0.8 * inward) * ubuf.glow, 0.62 * halftone);
        color = ubuf.rimColor * light * inside;
    }

    float edge = around(p, h, r) - done * perimeter;
    float swept = done >= 0.9995 ? 1.0 : (done <= 0.0 ? 0.0 : clamp(0.5 - edge / aa, 0.0, 1.0));
    float ends = min(distance(p, vec2(0.0, -h.y - r)), distance(p, tip)) - half_;
    float ink = done <= 0.0 ? 0.0 : max(swept * rim, clamp(0.5 - ends / aa, 0.0, 1.0));
    vec4 ring = mix(ubuf.trackColor * rim, ubuf.rimColor, ink);
    color = ring + color * (1.0 - ring.a);

    fragColor = color * ubuf.qt_Opacity;
}
