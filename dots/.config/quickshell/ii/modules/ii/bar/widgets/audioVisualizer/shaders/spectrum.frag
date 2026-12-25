#version 440
// qsb --qt6 --qsbversion 64 -o spectrum.frag.qsb spectrum.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float reveal;
    vec2 extent;
    vec4 accent;
    vec4 ink;
    float mode;
    vec4 low;
    vec4 midLow;
    vec4 midHigh;
    vec4 high;
};

float level(float i) {
    vec4 group = i < 8.0 ? (i < 4.0 ? low : midLow) : (i < 12.0 ? midHigh : high);
    return group[int(mod(i, 4.0))] * reveal;
}

void main() {
    float x = qt_TexCoord0.x * 16.0;
    float y = abs(qt_TexCoord0.y - 0.5) * extent.y;
    float pitch = extent.x / 16.0;
    float local = (fract(x) - 0.5) * pitch;
    float radius = min(pitch * 0.32, extent.y * 0.09);
    float amp = level(floor(x));
    float range = extent.y * 0.37 - radius;
    float body;
    float haze;

    if (mode < 0.0) {
        // Plain, single-colour ink for the normal BarGroup.
        float r = min(pitch * 0.24, extent.y * 0.06);
        float d = length(vec2(local, max(0.0, y - (extent.y * 0.33 - r) * amp))) - r;
        float coverage = (1.0 - smoothstep(-0.6, 0.6, d)) * (0.52 + 0.48 * reveal);
        fragColor = accent * coverage * qt_Opacity;
        return;
    }

    if (mode < 0.5) {
        // Rounded stems grow in both directions from the same resting dots.
        float d = length(vec2(local, max(0.0, y - range * amp))) - radius;
        body = 1.0 - smoothstep(-0.6, 0.6, d);
        haze = (1.0 - smoothstep(0.0, 3.8, d)) * 0.18;
    } else if (mode < 1.5) {
        // Interpolate between bin centres. Taper to a point at each end.
        float t = clamp(x - 0.5, 0.0, 15.0);
        amp = mix(level(floor(t)), level(ceil(t)), smoothstep(0.0, 1.0, fract(t)));
        float edge = y - (0.95 + amp * range);
        float aa = clamp(fwidth(edge) * 0.55, 0.55, 1.5);
        body = (1.0 - smoothstep(-aa, aa, edge)) * (0.28 + 0.72 * smoothstep(-4.0, -0.5, edge));
        haze = (1.0 - smoothstep(0.0, 3.0, abs(edge))) * 0.26;
    } else {
        // Keep the grid fixed. A peak opens dots one row at a time.
        float stepY = max(3.2, extent.y / 8.0);
        float row = floor(y / stepY + 0.5);
        float rows = floor(0.5 * extent.y / stepY - 0.5);
        float open = 1.0 - smoothstep(amp * rows, amp * rows + 1.0, row);
        float d = length(vec2(local, y - row * stepY)) - min(radius, stepY * 0.38) * open;
        body = (1.0 - smoothstep(-0.55, 0.55, d)) * open;
        haze = 0.16 * open * (1.0 - smoothstep(0.0, 2.0, d));
    }

    float taper = smoothstep(0.0, 1.7, min(x, 16.0 - x));
    float alpha = (body + haze * amp * (1.0 - body)) * (0.52 + 0.48 * reveal);
    alpha *= mode > 0.5 && mode < 1.5 ? taper : 0.62 + 0.38 * taper;
    vec3 color = mix(accent.rgb, ink.rgb, body * amp * (0.33 + 0.55 * y / extent.y));
    fragColor = vec4(color, 1.0) * alpha * qt_Opacity;
}
