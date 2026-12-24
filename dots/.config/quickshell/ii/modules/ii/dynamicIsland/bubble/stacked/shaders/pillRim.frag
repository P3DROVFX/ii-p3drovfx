#version 440

// A pill's progress, as a rim that starts at the top centre and runs clockwise with round
// ends, and optionally a picture inside it cut to the same capsule.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    vec4 rimColor;
    vec4 trackColor;
    vec4 veilColor;     // over the picture, so what is written on it can be read
    float progress;     // below zero: no rim at all
    float rimWidth;
    float inset;        // the picture's edge, from the pill's
    float artAspect;
    float artOpacity;
} ubuf;

layout(binding = 1) uniform sampler2D art;

const float PI = 3.14159265;

float capsule(vec2 p, vec2 size)
{
    float r = min(size.x, size.y) * 0.5;
    vec2 edge = abs(p) - size * 0.5 + vec2(r);
    return min(max(edge.x, edge.y), 0.0) + length(max(edge, vec2(0.0))) - r;
}

// How far round the rim's centre line `p` is, 0 to 1 clockwise from the top centre.
float around(vec2 p, float flatHalf, float r, float perimeter)
{
    float cap = PI * r;
    float s;
    if (p.x > flatHalf)
        s = flatHalf + atan(p.x - flatHalf, -p.y) * r;
    else if (p.x < -flatHalf)
        s = 3.0 * flatHalf + cap + (PI - atan(-flatHalf - p.x, -p.y)) * r;
    else if (p.y > 0.0)
        s = flatHalf + cap + (flatHalf - p.x);
    else
        s = p.x >= 0.0 ? p.x : perimeter + p.x;
    return s / perimeter;
}

vec2 pointAt(float s, float flatHalf, float r)
{
    float cap = PI * r;
    if (s < flatHalf)
        return vec2(s, -r);
    s -= flatHalf;
    if (s < cap)
        return vec2(flatHalf + sin(s / r) * r, -cos(s / r) * r);
    s -= cap;
    if (s < 2.0 * flatHalf)
        return vec2(flatHalf - s, r);
    s -= 2.0 * flatHalf;
    if (s < cap)
        return vec2(-flatHalf - sin(s / r) * r, cos(s / r) * r);
    return vec2(-flatHalf + (s - cap), -r);
}

void main()
{
    vec2 p = (qt_TexCoord0 - vec2(0.5)) * ubuf.resolution;
    float aa = max(fwidth(p.x), 0.001);
    vec4 color = vec4(0.0);

    if (ubuf.artOpacity > 0.0) {
        vec2 box = ubuf.resolution - vec2(2.0 * ubuf.inset);
        float inside = clamp(0.5 - capsule(p, box) / aa, 0.0, 1.0);
        // The picture covers the box, cropped along its longer side.
        float boxAspect = box.x / max(box.y, 0.001);
        vec2 uv = p / box;
        uv *= boxAspect > ubuf.artAspect ? vec2(1.0, ubuf.artAspect / boxAspect) : vec2(boxAspect / ubuf.artAspect, 1.0);
        vec4 picture = texture(art, clamp(uv + vec2(0.5), 0.0, 1.0));
        picture = picture * (1.0 - ubuf.veilColor.a) + ubuf.veilColor * picture.a;
        color = picture * inside * ubuf.artOpacity;
    }

    if (ubuf.progress >= 0.0 && ubuf.rimWidth > 0.0) {
        vec2 line = ubuf.resolution - vec2(ubuf.rimWidth);
        float r = min(line.x, line.y) * 0.5;
        float flatHalf = max(line.x * 0.5 - r, 0.0);
        float perimeter = 4.0 * flatHalf + 2.0 * PI * r;
        float half_ = ubuf.rimWidth * 0.5;
        float stroke = abs(capsule(p, line)) - half_;
        float rim = clamp(0.5 - stroke / aa, 0.0, 1.0);
        float done = clamp(ubuf.progress, 0.0, 1.0);
        float edge = (around(p, flatHalf, r, perimeter) - done) * perimeter;
        float swept = done >= 0.999 ? 1.0 : (done <= 0.0 ? 0.0 : clamp(0.5 - edge / aa, 0.0, 1.0));
        // Both ends are round.
        float ends = min(distance(p, pointAt(0.0, flatHalf, r)), distance(p, pointAt(done * perimeter, flatHalf, r))) - half_;
        float ink = done <= 0.0 ? 0.0 : max(swept * rim, clamp(0.5 - ends / aa, 0.0, 1.0));
        vec4 track = ubuf.trackColor * rim;
        vec4 ring = mix(track, ubuf.rimColor, ink);
        color = ring + color * (1.0 - ring.a);
    }

    fragColor = color * ubuf.qt_Opacity;
}
