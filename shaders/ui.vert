#version 450
// Ordered UI vertices carry the bounds of the sprite or nine-slice region.
layout(location=0) in vec4 xyuv;
layout(location=1) in uint ink;
layout(location=2) in vec4 region;
layout(location=2) flat out vec4 bounds;
layout(location=0) flat out vec4 color;
layout(location=1) out vec2 uv;
void main() {
    gl_Position=vec4(xyuv.xy,0.,1.);
    color=unpackUnorm4x8(ink).bgra;
    uv=xyuv.zw;
    bounds=region;
}
