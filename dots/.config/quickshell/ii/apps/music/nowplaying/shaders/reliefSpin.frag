#version 440
// The rim of the relief map while a bright hit turns it (relief.frag, `spin`): smeared
// along circles around the centre of the page, like a spin blur. The middle and the covers stay
// sharp.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float arc;          // radians smeared at the corners
    float peakRadius;
    float peakRadius2;
    vec2 peak;
    vec2 peak2;
    vec2 resolution;
} ubuf;
layout(binding = 1) uniform sampler2D source;

const float TAPS = 36.0;

float clearOf(vec2 px) {
    float d = min(length(px - ubuf.peak) / ubuf.peakRadius, length(px - ubuf.peak2) / ubuf.peakRadius2);
    return smoothstep(1.02, 1.5, d);
}
void main() {
    vec2 px = qt_TexCoord0 * ubuf.resolution;
    vec2 hub = ubuf.resolution * 0.5;
    vec2 from = px - hub;
    float shown = smoothstep(1.12, 1.25, length(from / hub)) * clearOf(px);
    if (shown <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    float arc = ubuf.arc;
    // The taps are apart: each reads the map as coarse as the gap, so they join into a streak.
    float gap = arc * length(from) / TAPS;
    float bias = clamp(log2(max(gap, 1.0)), 0.0, 4.0);
    vec3 sum = vec3(0.0);
    float weight = 0.0001;
    for (float i = 0.0; i < TAPS; i += 1.0) {
        float a = ((i + 0.5) / TAPS - 0.5) * arc;
        float s = sin(a), c = cos(a);
        vec2 at = hub + vec2(c * from.x - s * from.y, s * from.x + c * from.y);
        vec2 uv = at / ubuf.resolution;
        vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
        float w = inside.x * inside.y * clearOf(at);
        sum += texture(source, uv, bias).rgb * w;
        weight += w;
    }
    vec3 streak = sum / weight;
    // Thin lines fade when they are spread out: what is left of them is brought back up.
    vec3 ground = texture(source, qt_TexCoord0, 6.0).rgb;
    streak = clamp(streak + (streak - ground) * 1.5 * smoothstep(12.0, 160.0, arc * length(from)), 0.0, 1.0);
    float alpha = shown * smoothstep(0.01, 0.06, ubuf.arc) * step(0.001, weight) * ubuf.qt_Opacity;
    fragColor = vec4(streak * alpha, alpha);
}
