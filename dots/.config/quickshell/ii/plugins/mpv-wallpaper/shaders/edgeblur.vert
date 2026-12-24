#version 440
layout(location = 0) in vec4 position;
// Texture coordinates, then the distance from the blurred edge (0..1).
layout(location = 1) in vec4 coords;
layout(location = 0) out vec3 vCoords;
layout(std140, binding = 0) uniform buf {
    mat4 matrix;
    mat4 yuvToRgb;
    vec4 sigma;
    float opacity;
    float solid;
};
void main() {
    vCoords = coords.xyz;
    gl_Position = matrix * position;
}
