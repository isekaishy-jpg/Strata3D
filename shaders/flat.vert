#version 450
layout(location=0) in vec4 clipPosition;
layout(location=1) in uint ink;
layout(location=0) flat out vec4 color;
layout(push_constant) uniform Flat { uint linearize; } flatState;
void main() {
    gl_Position = clipPosition;
    // 0xAARRGGBB in both the software and native window paths.
    color = unpackUnorm4x8(ink).bgra;
    if (flatState.linearize != 0u) color.rgb = pow(color.rgb,vec3(2.2));
}
