#version 450
#extension GL_GOOGLE_include_directive : require
#extension GL_ARB_shader_draw_parameters : require
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
#ifndef REMAP
layout(location=2) in vec4 rowX;
layout(location=3) in vec4 rowY;
layout(location=4) in vec4 rowZ;
layout(location=5) in vec4 base;
layout(location=6) in vec4 params;
layout(location=7) in vec4 specular;
layout(location=8) in vec4 emission;
layout(location=9) in vec2 opacity;
layout(location=10) in uvec2 instanceWords; // surface flags, material set token
#define instanceFlags instanceWords.x
#endif
layout(location=11) in vec4 tangent;
layout(location=12) in vec2 texcoord;
#if !defined(COMPACT_INSTANCE) && !defined(REMAP)
layout(location=13) in vec4 normalX;
layout(location=14) in vec4 normalY;
layout(location=15) in vec4 normalZ;
#endif
layout(location=11) flat out uint layerId;
layout(location=7) flat out uint features;
layout(location=8) out vec4 basis;
layout(location=9) out vec2 uv;
#include "lights.glsl"
#include "wind.glsl"
#include "climate.glsl"
layout(location=0) out vec3 n;
layout(location=1) out vec3 view;
layout(location=2) flat out vec4 baseMetal;
layout(location=3) flat out vec4 weights;
layout(location=4) flat out vec4 spec;
layout(location=5) flat out vec4 emit;
layout(location=6) flat out vec2 cutout;

#ifndef COMPACT_INSTANCE
layout(location=12) out vec3 localPoint;
layout(location=13) flat out mat3 normalMatrix;
layout(location=16) out vec4 vertexMix;
layout(location=17) out vec4 vertexTint;
layout(location=18) out vec4 vertexEffects;
layout(location=19) out vec4 bakedMasks;

#endif
#define MAP_TABLE_STAGE
#include "maps.glsl"
layout(location=20) flat out uint mapTable;
void main() {
#ifdef REMAP
    // The last word before the reserved reflection and weather tail
    // gives offsets in 16-byte units relative to the first cluster mask.
    uvec4 offsets=grid.masks[grid.masks.length()-REFLECTION_ROWS-1];
    uint index=grid.masks[offsets.w+uint(gl_InstanceIndex)/4u][gl_InstanceIndex&3];
    uint row=offsets.x+index*8u;
    vec4 rowX=uintBitsToFloat(grid.masks[row]),rowY=uintBitsToFloat(grid.masks[row+1u]),rowZ=uintBitsToFloat(grid.masks[row+2u]);
    vec2 opacity=uintBitsToFloat(grid.masks[row+7u].xy);
    uint instanceFlags=grid.masks[row+7u].z;
    uint instanceMaps=grid.masks[row+7u].w;
    vec4 base=uintBitsToFloat(grid.masks[row+3u]),params=uintBitsToFloat(grid.masks[row+4u]);
    vec4 specular=uintBitsToFloat(grid.masks[row+5u]),emission=uintBitsToFloat(grid.masks[row+6u]);
    uint basisRow=offsets.y+index*3u;
    vec4 normalX=uintBitsToFloat(grid.masks[basisRow]),normalY=uintBitsToFloat(grid.masks[basisRow+1u]),normalZ=uintBitsToFloat(grid.masks[basisRow+2u]);
#else
    mapTableValue=mapTableOf(instanceWords.y);
#endif
#ifdef REMAP
    mapTableValue=mapTableOf(instanceMaps);
#endif
    mapTable=mapTableValue;
    vec4 p = vec4(position, 1);
    vec3 world = vec3(dot(rowX,p), dot(rowY,p), dot(rowZ,p));
    mat3 model = transpose(mat3(rowX.xyz,rowY.xyz,rowZ.xyz));
    vec3 vertexNormal=normal,vertexTangent=tangent.xyz;
    if((instanceFlags&FLEX)!=0u){
        vec2 shear=bend(position,model,vec3(rowX.w,rowY.w,rowZ.w),instanceFlags,0);
        world+=model*vec3(shear*max(0.,position.y),0.).xzy;
        vertexNormal.y-=dot(shear,normal.xz);
        vertexTangent.xz+=shear*tangent.y;
    }
    vec3 seaNormal;
    bool sea=(instanceFlags&OCEAN)!=0u && camera.eye.w>=0. && outdoors();
    vec2 restXZ=world.xz;
    if(sea) oceanVertex(world,seaNormal);
    vec3 d = world - camera.eye.xyz;
    gl_Position = vec4(dot(d,camera.right.xyz)*camera.right.w,
                       dot(d,camera.vertical.xyz)*camera.vertical.w,
                       camera.forward.w, dot(d,camera.forward.xyz));
    if(camera.eye.w<0. && camera.forward.w<0.) {
        gl_Position.z=1.+gl_Position.w*camera.forward.w;
        gl_Position.w=1.;
    }
    if(camera.eye.w>=0. && (grid.flags&256u)!=0u) gl_Position.xy+=grid.jitter.xy*gl_Position.w;
#ifdef COMPACT_INSTANCE
    // Tiny unlayered draws are fetch-bound. Recreate the normal basis
    // from affine rows already in registers instead of fetching 48 bytes
    // per object. Keep mirrored handedness and the singular fallback.
    vec3 a=cross(rowY.xyz,rowZ.xyz), b=cross(rowZ.xyz,rowX.xyz), c=cross(rowX.xyz,rowY.xyz);
    float determinant=dot(rowX.xyz,a);
    bool valid=abs(determinant)>1e-30;
    mat3 normalBasis=valid ? transpose(mat3(a,b,c))*(1./determinant) : mat3(1.);
    n=normalize(normalBasis*vertexNormal);
    basis=vec4(model*vertexTangent,tangent.w*(valid && determinant<0. ? -1. : 1.));
    layerId=0u;
#else
    normalMatrix=transpose(mat3(normalX.xyz,normalY.xyz,normalZ.xyz));
    n=normalize(normalMatrix*vertexNormal);
    localPoint=position;
    vertexMix=vertexTint=vertexEffects=bakedMasks=vec4(0.);
    if((instanceFlags&2048u)!=0u && camera.eye.w>=0.) {
        ivec2 size=textureSize(paintMap,0).xy;
        // The mesh's own vertex number: arena draws offset the index by the mesh's first vertex.
        int vertexId=gl_VertexIndex-gl_BaseVertexARB;
        ivec2 at=ivec2(vertexId%size.x,vertexId/size.x);
        if(at.y<size.y) {
            vertexMix=texelFetch(paintMap,ivec3(at,3),0);
            vertexTint=texelFetch(paintMap,ivec3(at,4),0);
            bakedMasks=texelFetch(paintMap,ivec3(at,7),0);
            vertexEffects=texelFetch(paintMap,ivec3(at,5),0);
        }
    }
    basis = vec4(model*vertexTangent,tangent.w*normalY.w);
    layerId = uint(normalX.w) | (uint(normalZ.w)<<17u);
#endif
    if(sea) n=seaNormal;
    uv = sea ? restXZ : texcoord;
    view = -d;
    baseMetal = base;
    weights = params;
    spec = specular;
    emit = emission;
    features = instanceFlags;
    cutout = opacity.xy;
}
