#version 450
layout(location=0) in vec4 xyem;
layout(location=1) in uint ink;
layout(location=2) in vec4 xform;
layout(location=3) in uvec2 address;
layout(location=4) in float z;
layout(location=0) out vec2 vEm;
layout(location=1) out vec4 vColor;
layout(location=2) flat out uvec4 vBandLocMax;
layout(location=3) flat out vec4 vBandXform;
layout(push_constant) uniform Camera { vec4 right,vertical,forward,eye; } camera;
void main() {
    vec3 d=vec3(xyem.xy,z)-camera.eye.xyz;
    gl_Position=vec4(dot(d,camera.right.xyz)*camera.right.w,
                     dot(d,camera.vertical.xyz)*camera.vertical.w,
                     camera.forward.w,dot(d,camera.forward.xyz));
    vEm=xyem.zw;
    vColor=unpackUnorm4x8(ink).bgra;
    vColor.rgb=pow(vColor.rgb,vec3(2.2));
    vBandLocMax=uvec4(address.x & 4095u,address.x >> 12,address.y & 65535u,address.y >> 16);
    vBandXform=xform;
}
