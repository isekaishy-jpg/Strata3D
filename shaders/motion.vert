#version 450
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#include "wind.glsl"
#include "climate.glsl"
layout(location=0) in vec3 position;
layout(location=1) in vec3 priorPosition;
#ifndef REMAP
layout(location=2) in vec4 rowX;
layout(location=3) in vec4 rowY;
layout(location=4) in vec4 rowZ;
layout(location=5) in vec4 oldX;
layout(location=6) in vec4 oldY;
layout(location=7) in vec4 oldZ;
layout(location=9) in vec2 opacity;
layout(location=10) in uvec2 instanceWords; // surface flags, material set token
#define instanceFlags instanceWords.x
#endif
#define MAP_TABLE_STAGE
#include "maps.glsl"
layout(location=20) flat out uint mapTable;
layout(location=12) in vec2 texcoord;
layout(location=6) flat out vec2 cutout;
layout(location=7) flat out uint features;
layout(location=9) out vec2 uv;
layout(location=10) out vec4 previous;
void main(){
#ifdef REMAP
    // The final uvec4 gives offsets in 16-byte words past the cluster masks.
    uvec4 offsets=grid.masks[grid.masks.length()-REFLECTION_ROWS-1];
    uint index=grid.masks[offsets.w+uint(gl_InstanceIndex)/4u][gl_InstanceIndex&3];
    uint row=offsets.x+index*8u;
    vec4 rowX=uintBitsToFloat(grid.masks[row]),rowY=uintBitsToFloat(grid.masks[row+1u]),rowZ=uintBitsToFloat(grid.masks[row+2u]);
    vec2 opacity=uintBitsToFloat(grid.masks[row+7u].xy);
    uint instanceFlags=grid.masks[row+7u].z;
    mapTable=mapTableOf(grid.masks[row+7u].w);
    uint prior=offsets.z+index*3u;
    vec4 oldX=uintBitsToFloat(grid.masks[prior]),oldY=uintBitsToFloat(grid.masks[prior+1u]),oldZ=uintBitsToFloat(grid.masks[prior+2u]);
#else
    mapTable=mapTableOf(instanceWords.y);
#endif
    vec4 p=vec4(position,1.);
    vec3 world=vec3(dot(rowX,p),dot(rowY,p),dot(rowZ,p));
    if((instanceFlags&FLEX)!=0u)
        world+=flexPosition(position,transpose(mat3(rowX.xyz,rowY.xyz,rowZ.xyz)),vec3(rowX.w,rowY.w,rowZ.w),instanceFlags,0);
    vec3 rest=world;
    bool sea=(instanceFlags&OCEAN)!=0u && outdoors();
    if(sea) {
        vec3 N;
        oceanVertex(world,N);
    }
    vec3 d=world-camera.eye.xyz;
    gl_Position=vec4(dot(d,camera.right.xyz)*camera.right.w,dot(d,camera.vertical.xyz)*camera.vertical.w,
                     camera.forward.w,dot(d,camera.forward.xyz));
    gl_Position.xy+=grid.jitter.xy*gl_Position.w;
    p=vec4(priorPosition,1.);
    vec3 old=vec3(dot(oldX,p),dot(oldY,p),dot(oldZ,p));
    if((instanceFlags&FLEX)!=0u)
        old+=flexPosition(priorPosition,transpose(mat3(oldX.xyz,oldY.xyz,oldZ.xyz)),vec3(oldX.w,oldY.w,oldZ.w),instanceFlags,3);
    // Follow the same rest-space point through the wave train. The grid
    // follows the camera and is not itself the moving water surface.
    if(sea) {
        old=rest;
        old.y=oldY.w;
        vec3 N;
        displaceOcean(old,N,climate(52).y,camera.eye.xz);
    }
    ShadowView c=grid.oldCamera;
    vec3 delta=old-c.eye.xyz;
    float z=dot(delta,c.forward.xyz);
    previous=vec4(vec2(dot(delta,c.right.xyz)*c.right.w,dot(delta,c.vertical.xyz)*c.vertical.w)+grid.jitter.zw*z,0.,z);
    if(((instanceFlags&OCEAN)!=0u && (!sea || climate(52).z<.5)) || (outdoors() && (instanceFlags&64u)!=0u) || all(equal(oldX,vec4(0)))&&all(equal(oldY,vec4(0)))&&all(equal(oldZ,vec4(0)))) previous=vec4(0.);
    cutout=opacity; features=instanceFlags; uv=texcoord;
}
