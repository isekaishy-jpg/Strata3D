#version 450
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#include "wind.glsl"
layout(location=0) in vec3 position;
layout(location=2) in vec4 rowX;
layout(location=3) in vec4 rowY;
layout(location=4) in vec4 rowZ;
layout(location=9) in vec2 opacity;
layout(location=10) in uvec2 instanceWords; // surface flags, material set token
#define instanceFlags instanceWords.x
#define MAP_TABLE_STAGE
#include "maps.glsl"
layout(location=20) flat out uint mapTable;
layout(location=12) in vec2 texcoord;
layout(location=6) flat out vec2 cutout;
layout(location=7) flat out uint features;
layout(location=9) out vec2 uv;
#ifdef VISIBILITY_IDS
layout(location=11) flat out uint instance;
#endif
void main(){
    mapTable=mapTableOf(instanceWords.y);
#ifdef VISIBILITY_IDS
    instance=uint(gl_InstanceIndex);
#endif
    vec4 p=vec4(position,1.);
    vec3 world=vec3(dot(rowX,p),dot(rowY,p),dot(rowZ,p));
    if((instanceFlags&FLEX)!=0u)
        world+=flexPosition(position,transpose(mat3(rowX.xyz,rowY.xyz,rowZ.xyz)),vec3(rowX.w,rowY.w,rowZ.w),instanceFlags,0);
    vec3 d=world-camera.eye.xyz;
    gl_Position=vec4(dot(d,camera.right.xyz)*camera.right.w,dot(d,camera.vertical.xyz)*camera.vertical.w,
                     camera.forward.w,dot(d,camera.forward.xyz));
    if(camera.eye.w<0. && camera.forward.w<0.) {
        gl_Position.z=1.+gl_Position.w*camera.forward.w;
        gl_Position.w=1.;
    }
    if(camera.eye.w>=0. && (grid.flags&256u)!=0u) gl_Position.xy+=grid.jitter.xy*gl_Position.w;
#ifndef SOLID_CASTER
    cutout=opacity; features=instanceFlags; uv=texcoord;
#endif
}
