#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 leaves the clock whole, 1 puts the wallpaper's subject in front of it.
    float subjectCover;
    vec2 extent;
    vec4 inkHours;
    vec4 inkMinutes;
    // The sheet's pixels to the subject picture's texture coordinates.
    mat4 subjectFromSheet;
};

// The sheet is painted in code, not in colour (LockClockFace.qml): red is the hours' ink (or a
// first lane), green the minutes' (or the second), black cuts what was painted before it. One
// texture carries the cuts, and a change of colour never repaints it.
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D subject;

void main() {
    vec4 sheet = texture(source, qt_TexCoord0);
    vec4 ink = inkHours * sheet.r + inkMinutes * sheet.g;
    if (subjectCover > 0.0) {
        vec2 at = (subjectFromSheet * vec4(qt_TexCoord0 * extent, 0.0, 1.0)).xy;
        vec2 inside = step(vec2(0.0), at) * step(at, vec2(1.0));
        ink *= 1.0 - texture(subject, at).a * inside.x * inside.y * subjectCover;
    }
    fragColor = ink * qt_Opacity;
}
