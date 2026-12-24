#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // Along the band's axis, as a fraction of this item measured from the dock's
    // edge of the screen: soft ambient hold up to bandSolid, fading smoothly to 0
    // at the far end of the item (t = 1.0).
    float bandSolid;
    // Peak shadow alpha (subtle ambient darkness).
    float strength;
    // 1 when the dock runs along x (band along y), 0 when vertical (band along x).
    float alongY;
    // 1 when the dock sits at the far end (bottom/right), 0 for top/left.
    float fromEnd;
};

// Pure analytical ambient shadow: zero texture reads, soft squared-smoothstep
// falloff with zero derivative at both ends so there is no harsh seam or
// directional drop-shadow line.
void main() {
    float t = alongY > 0.5 ? qt_TexCoord0.y : qt_TexCoord0.x;
    if (fromEnd > 0.5)
        t = 1.0 - t;

    float solid = clamp(bandSolid, 0.0, 0.999);
    float ramp = clamp((t - solid) / (1.0 - solid), 0.0, 1.0);
    float fade = 1.0 - smoothstep(0.0, 1.0, ramp);
    float alpha = strength * fade * fade * qt_Opacity;

    // Premultiplied black shadow.
    fragColor = vec4(0.0, 0.0, 0.0, alpha);
}
