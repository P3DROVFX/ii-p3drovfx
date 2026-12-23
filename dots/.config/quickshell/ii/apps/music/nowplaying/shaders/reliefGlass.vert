#version 440
// Finds where this piece of glass is on the page from its place in the render target, so it
// stays right while it moves, scrolls or scales, with nothing to bind.
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;
layout(location = 1) out vec2 pageCoord;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 area;    // the render target on the page: x, y, width, height, 0..1
    vec4 corners; // top left, top right, bottom right, bottom left
    vec4 tint;    // rgb and how much of it covers the map
} ubuf;
out gl_PerVertex { vec4 gl_Position; };

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    gl_Position = ubuf.qt_Matrix * qt_Vertex;
    vec2 at = gl_Position.xy / gl_Position.w * 0.5 + 0.5;
    if (ubuf.qt_Matrix[1][1] < 0.0) at.y = 1.0 - at.y; // y grows upwards in this target
    pageCoord = ubuf.area.xy + at * ubuf.area.zw;
}
