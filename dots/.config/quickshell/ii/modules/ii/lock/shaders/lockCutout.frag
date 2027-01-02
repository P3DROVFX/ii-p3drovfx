#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    vec2 center;
    // The outline, in polar form: radius, lobes, how deep they are, and how much of a pointed
    // star it is. `morph` blends the two outlines angle by angle; `open` grows the result
    // until it covers the screen.
    vec4 fromShape;
    vec4 toShape;
    float morph;
    float open;
    float cover;
    // How far above the centre the subject may leave the shape, 0 when there is none.
    float popHeight;
    float dim;
    float pixel;
    vec4 backdrop;
    // Screen pixels to the wallpaper's texture coordinates, and those to the subject's.
    mat4 pictureFromScreen;
    mat4 subjectFromPicture;
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D subject;

const float TAU = 6.28318530718;
const float POP_ANGLE = 0.165 * TAU;

float outline(vec4 shape, float angle) {
    float lobes = shape.x / (1.0 + shape.z) * (1.0 + shape.z * cos(shape.y * angle));
    float wave = 1.0 - 4.0 * abs(fract(angle * 14.0 / TAU) - 0.5);
    return mix(lobes, shape.x * (0.90 - 0.115 * wave), shape.w);
}

float radiusAt(float angle) {
    return mix(mix(outline(fromShape, angle), outline(toShape, angle), morph), cover, open);
}

void main() {
    vec2 at = qt_TexCoord0 * extent;
    vec2 d = at - center;
    float reach = length(d);
    // Zero at the top, clockwise: the outline is symmetrical about the vertical.
    float angle = atan(d.x, -d.y);
    // The distance to a polar outline is shorter than the radial gap where the lobes slope.
    float r = radiusAt(angle);
    float slope = (radiusAt(angle + 0.01) - r) / (0.01 * max(r, 1.0));
    float inside = clamp((r - reach) / sqrt(1.0 + slope * slope) / pixel + 0.5, 0.0, 1.0);

    vec2 uv = (pictureFromScreen * vec4(at, 0.0, 1.0)).xy;
    vec2 on = step(vec2(0.0), uv) * step(uv, vec2(1.0));
    vec4 color = mix(backdrop, texture(source, uv), on.x * on.y) * inside;

    if (popHeight > 0.0 && d.y < 0.0) {
        float side = radiusAt(POP_ANGLE) * sin(POP_ANGLE);
        float above = clamp((side - abs(d.x)) / pixel + 0.5, 0.0, 1.0) * step(-popHeight, d.y);
        vec2 sub = (subjectFromPicture * vec4(uv, 0.0, 1.0)).xy;
        vec2 onSubject = step(vec2(0.0), sub) * step(sub, vec2(1.0));
        color += texture(subject, sub) * onSubject.x * onSubject.y * above * (1.0 - inside) * (1.0 - open);
    }
    fragColor = color * dim * qt_Opacity;
}
