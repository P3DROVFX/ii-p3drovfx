#version 440

// What a bubble shows, cut to its own shape and to whatever is drawn over it: the two
// bubbles in front, and the island's body. Coordinates are the field's (liquidField.frag).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 own;           // centre.xy, size.zw
    vec4 ownForm;       // stretch.xy, radius
    vec4 front;
    vec4 frontForm;
    vec4 second;
    vec4 secondForm;
    vec4 mainShape;
    float mainRadius;
} ubuf;

layout(binding = 1) uniform sampler2D source;

float stretchedBox(vec2 pixel, vec4 shape, vec4 form)
{
    if (min(shape.z, shape.w) <= 0.5)
        return 100000.0;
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

void main()
{
    vec2 pixel = ubuf.own.xy + (qt_TexCoord0 - vec2(0.5)) * ubuf.own.zw * ubuf.ownForm.xy;
    float aa = max(fwidth(pixel.x), 0.001);
    float alpha = clamp(0.5 - stretchedBox(pixel, ubuf.own, ubuf.ownForm) / aa, 0.0, 1.0);
    // A line of surface is left round whatever is in front, so two covers never touch.
    alpha *= clamp(0.5 + (stretchedBox(pixel, ubuf.front, ubuf.frontForm) - 2.0) / aa, 0.0, 1.0);
    alpha *= clamp(0.5 + (stretchedBox(pixel, ubuf.second, ubuf.secondForm) - 2.0) / aa, 0.0, 1.0);
    alpha *= clamp(0.5 + stretchedBox(pixel, ubuf.mainShape, vec4(1.0, 1.0, ubuf.mainRadius, 0.0)) / aa, 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * alpha * ubuf.qt_Opacity;
}
