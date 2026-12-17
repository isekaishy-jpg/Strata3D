#version 450
layout(push_constant) uniform Config {vec4 right,vertical,forward,eye; uvec4 config;} pc;
layout(location=0) in vec4 a;
layout(location=1) in vec4 b;
layout(location=2) in vec4 c;
layout(location=3) in vec4 d;
layout(location=4) in vec4 ink;
layout(location=5) in vec4 params;
layout(location=6) in vec4 atlas;
layout(location=0) flat out vec4 colour;
layout(location=1) flat out vec4 settings;
layout(location=2) out vec4 uv;
layout(location=3) out vec3 view;
layout(location=4) flat out vec3 normal;
layout(location=5) flat out vec4 glass;
void main() {
    int index=int[6](0,1,2,0,2,3)[gl_VertexIndex];
    vec3 world=index==0?a.xyz:index==1?b.xyz:index==2?c.xyz:d.xyz;
    vec2 st=vec2(index==1||index==2,index>=2);
    vec3 p=world-pc.eye.xyz;
    gl_Position=vec4(dot(p,pc.right.xyz)*pc.right.w,dot(p,pc.vertical.xyz)*pc.vertical.w,
                     pc.forward.w,dot(p,pc.forward.xyz));
    colour=ink;
    uv=vec4(st*2.-1.,st*atlas.zw+atlas.xy);
    settings=vec4(a.w,b.w,c.w,atlas.z);
    view=-p;
    normal=normalize(cross(b.xyz-a.xyz,c.xyz-a.xyz));
    glass=params;
}
