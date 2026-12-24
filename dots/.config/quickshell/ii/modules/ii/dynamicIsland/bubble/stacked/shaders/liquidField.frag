#version 440

// One side's bubbles, and the necks that join them, as one silhouette.
//
// The pile is drawn once: overlapping circles painted one by one would darken where they
// overlap on a see-through island. What sits in each bubble is cut out by liquidClip.frag.
//
// The necks are the shape of Essentials Island's LiquidField.kt (MIT, (c) 2025 Sameera
// Sandakelum): they leave each cap along its tangent, 55 degrees up, and thin to a waist;
// under BREAK they are torn, and each half is a drop healing back into its cap.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;
    vec4 fillColor;
    vec4 mainShape;     // the island's body: centre.xy, size.zw
    float mainRadius;
    float bodyCut;      // how far inside the body's edge the field is cut away; 0 = at it
    vec4 shape0; vec4 shape1; vec4 shape2; vec4 shape3; vec4 shape4; vec4 shape5; vec4 shape6;   // centre.xy, size.zw at rest
    vec4 form0; vec4 form1; vec4 form2; vec4 form3; vec4 form4; vec4 form5; vec4 form6;          // stretch.xy, radius, melt
    vec4 neck0; vec4 neck1; vec4 neck2; vec4 neck3; vec4 neck4;     // left cap centre.x, radius; right cap centre.x, radius
    vec4 bond0; vec4 bond1; vec4 bond2; vec4 bond3; vec4 bond4;     // left cap centre.y, right cap centre.y, strength
} ubuf;

const float ROOT_SIN = 0.819;
const float ROOT_COS = 0.574;
const float BREAK = 0.22;
const float PINCH = 0.9;
const float FAR = 100000.0;

float roundedBox(vec2 pixel, vec4 shape, float radius)
{
    if (min(shape.z, shape.w) <= 0.001)
        return FAR;
    float r = min(radius, min(shape.z, shape.w) * 0.5);
    vec2 edge = abs(pixel - shape.xy) - shape.zw * 0.5 + vec2(r);
    return min(max(edge.x, edge.y), 0.0) + length(max(edge, vec2(0.0))) - r;
}

// The same box stretched about its centre: a circle becomes an ellipse, not a capsule.
float stretchedBox(vec2 pixel, vec4 shape, vec4 form)
{
    if (min(shape.z, shape.w) <= 0.5)
        return FAR;
    vec2 scale = max(form.xy, vec2(0.05));
    vec2 local = (pixel - shape.xy) / scale;
    float r = min(form.z, min(shape.z, shape.w) * 0.5);
    vec2 edge = abs(local) - shape.zw * 0.5 + vec2(r);
    vec2 outside = max(edge, vec2(0.0));
    float reach = length(outside);
    float edgeDistance = min(max(edge.x, edge.y), 0.0) + reach - r;
    vec2 normal = reach > 0.0001 ? outside / reach : (edge.x > edge.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    return edgeDistance / max(length(normal / scale), 0.0001);
}

float smoothMinimum(float first, float second, float radius)
{
    if (radius <= 0.001)
        return min(first, second);
    float influence = max(radius - abs(first - second), 0.0) / radius;
    return min(first, second) - influence * influence * radius * 0.25;
}

// Half the neck's height `along` pixels from its root on a cap of radius `r`, thinning to `waist`.
float joinedHalf(float along, float r, float waist, float room)
{
    float root = r * ROOT_SIN;
    float fall = max(root - waist, 0.0);
    // The longest a monotone cubic can keep the cap's tangent; past it the waist runs level.
    float span = max(min(room, 3.0 * fall * ROOT_SIN / ROOT_COS), 0.001);
    float u = clamp(along / span, 0.0, 1.0);
    float slope = max(-ROOT_COS / ROOT_SIN * span, -3.0 * fall);
    float u2 = u * u;
    float u3 = u2 * u;
    return root * (2.0 * u3 - 3.0 * u2 + 1.0) + slope * (u3 - 2.0 * u2 + u) + waist * (3.0 * u2 - 2.0 * u3);
}

// The same for a torn half: the cap itself at `drop` 0, a drop reaching the tear at 1.
float tornHalf(float along, float r, float room, float drop)
{
    float cap = r * (1.0 - ROOT_COS);
    float span = max(mix(cap, room, drop), 0.001);
    float u = along / span;
    if (u >= 1.0)
        return 0.0;
    float across = r * ROOT_COS + max(u, 0.0) * cap;
    float arc = sqrt(max(r * r - across * across, 0.0));
    return mix(arc, joinedHalf(along, r, 0.0, span), drop);
}

float neck(vec2 pixel, vec4 caps, vec4 bond)
{
    float strength = min(bond.z, 1.0);
    if (strength < 0.005)
        return FAR;
    float from = caps.x + caps.y * ROOT_COS;
    float to = caps.z - caps.w * ROOT_COS;
    if (from >= to || pixel.x < from || pixel.x > to)
        return FAR;
    float middle = clamp(0.5 * (caps.x + caps.y + caps.z - caps.w), from, to);
    bool left = pixel.x <= middle;
    float r = left ? caps.y : caps.w;
    float along = left ? pixel.x - from : to - pixel.x;
    float room = max(left ? middle - from : to - middle, 0.001);
    float height;
    float ahead;
    if (strength >= BREAK) {
        float waist = min(caps.y, caps.w) * ROOT_SIN * PINCH * sqrt((strength - BREAK) / (1.0 - BREAK));
        height = joinedHalf(along, r, waist, room);
        ahead = joinedHalf(along + 0.5, r, waist, room);
    } else {
        float t = strength / BREAK;
        float drop = t * t * (3.0 - 2.0 * t);
        height = tornHalf(along, r, room, drop);
        ahead = tornHalf(along + 0.5, r, room, drop);
        if (height <= 0.0)
            return FAR;
    }
    float slope = (ahead - height) * 2.0;
    float t = clamp((pixel.x - from) / (to - from), 0.0, 1.0);
    float centre = mix(bond.x, bond.y, t * t * (3.0 - 2.0 * t));
    return (abs(pixel.y - centre) - height) / sqrt(1.0 + slope * slope);
}

void main()
{
    vec2 pixel = qt_TexCoord0 * ubuf.resolution;
    // One device pixel. Not fwidth of the field: its creases would show as smears.
    float aa = max(fwidth(pixel.x), 0.001);

    float field = stretchedBox(pixel, ubuf.shape0, ubuf.form0);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape1, ubuf.form1), ubuf.form1.w);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape2, ubuf.form2), ubuf.form2.w);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape3, ubuf.form3), ubuf.form3.w);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape4, ubuf.form4), ubuf.form4.w);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape5, ubuf.form5), ubuf.form5.w);
    field = smoothMinimum(field, stretchedBox(pixel, ubuf.shape6, ubuf.form6), ubuf.form6.w);

    field = min(field, neck(pixel, ubuf.neck0, ubuf.bond0));
    field = min(field, neck(pixel, ubuf.neck1, ubuf.bond1));
    field = min(field, neck(pixel, ubuf.neck2, ubuf.bond2));
    field = min(field, neck(pixel, ubuf.neck3, ubuf.bond3));
    field = min(field, neck(pixel, ubuf.neck4, ubuf.bond4));

    // The island draws its own body. Under an opaque one the field tucks `bodyCut` inside
    // its edge; a see-through one is met exactly, with the coverage it leaves over.
    float body = roundedBox(pixel, ubuf.mainShape, ubuf.mainRadius);
    float alpha;
    if (ubuf.bodyCut > 0.0) {
        alpha = clamp(0.5 - field / aa, 0.0, 1.0) * clamp(0.5 + (body + ubuf.bodyCut) / aa, 0.0, 1.0);
    } else {
        alpha = max(0.0, clamp(0.5 - min(field, body) / aa, 0.0, 1.0) - clamp(0.5 - body / aa, 0.0, 1.0));
    }

    fragColor = ubuf.fillColor * alpha * ubuf.qt_Opacity;
}
