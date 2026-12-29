#version 440
// One bar of the curtain Now Playing: a slice of the cover hanging from the top, with a round
// foot. `len` is where it ends; `faded` greys the slices still to come under `tint`;
// `solid` turns the bar into the plain current one. Between two songs the slice of the next
// cover (`next`) comes down the bar: `fall` 0 none of it … 1 all.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float len;
    float radius;
    float faded;
    float solid;
    float hasArt;
    float px;
    float fall;
    float hasNext;
    vec2 size;
    vec4 art;
    vec4 nextArt;
    vec4 tint;
    vec4 accent;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D next;

void main() {
    vec2 p = qt_TexCoord0 * size;
    float r = min(radius, size.x * 0.5);
    vec2 q = vec2(abs(p.x - size.x * 0.5) - (size.x * 0.5 - r), p.y - (len - r));
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
    float a = clamp(0.5 - d / px, 0.0, 1.0);
    vec3 cover = texture(source, art.xy + qt_TexCoord0 * art.zw).rgb;
    // The slice hangs from its lower edge and slides in with it.
    float edge = fall * (size.y + 40.0) - 20.0;
    float over = clamp(0.5 - (p.y - edge) / 24.0, 0.0, 1.0);
    vec2 uv = vec2(qt_TexCoord0.x, qt_TexCoord0.y + (1.0 - fall) * 0.25);
    vec3 coming = texture(next, clamp(nextArt.xy + uv * nextArt.zw, 0.0, 1.0)).rgb;
    float has = mix(hasArt, hasNext, over);
    cover = mix(cover, coming, over);
    float grey = (dot(cover, vec3(0.2126, 0.7152, 0.0722)) - 0.5) * 0.9 + 0.5;
    vec3 rest = mix(tint.rgb, vec3(grey), 0.14 * has);
    vec3 c = mix(mix(accent.rgb, cover, has), rest, faded);
    c = mix(c, accent.rgb, solid);
    fragColor = vec4(c, 1.0) * a * qt_Opacity;
}
