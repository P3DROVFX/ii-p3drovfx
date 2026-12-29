#version 440
// The page of the cover Now Playing going from one cover to the next: a soft, slightly wavy
// front crosses the page from one side, and both pictures drift with it. Page coordinates, so
// the pieces behind the header, the player and the panel are one picture.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float front;        // 0 only the first … 1 only the second
    float way;          // 1 the new one comes from the right, -1 from the left
    float soft;         // px
    float drift;        // px
    float hasA;
    float hasB;
    vec2 size;
    vec2 at;            // of this piece on the page
    vec2 page;
    vec4 artA;          // x, y, width, height of the picture on the page
    vec4 artB;
};
layout(binding = 1) uniform sampler2D first;
layout(binding = 2) uniform sampler2D second;

vec2 inside(vec2 uv) { return 1.0 - abs(1.0 - mod(uv, 2.0)); }     // mirrored past its edges

void main() {
    vec2 p = at + qt_TexCoord0 * size;
    float wave = (sin(p.y / 58.0 + front * 5.0) * 11.0 + sin(p.y / 143.0 - front * 3.0) * 17.0) * smoothstep(0.0, 0.12, front) * (1.0 - smoothstep(0.88, 1.0, front));
    float x = way > 0.0 ? page.x - p.x : p.x;
    float edge = -soft + front * (page.x + 2.0 * soft);
    float m = 1.0 - smoothstep(edge - soft, edge + soft, x + wave);
    vec4 a = vec4(texture(first, inside((p + vec2(way * drift * front, 0.0) - artA.xy) / artA.zw)).rgb, 1.0) * hasA;
    vec4 b = vec4(texture(second, inside((p - vec2(way * drift * (1.0 - front), 0.0) - artB.xy) / artB.zw)).rgb, 1.0) * hasB;
    fragColor = mix(a, b, m) * qt_Opacity;
}
