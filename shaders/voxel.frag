#version 450
#extension GL_GOOGLE_include_directive : require
// Voxel scene (F2 stage C). Each fragment of an orthographic axis pass marks the cell at its world
// position with the surface's base colour; alpha is occupancy. Three passes (X, Y, Z) catch
// surfaces that are edge-on to any one axis. The last write to a cell wins.
layout(location=1) in vec3 view;
layout(location=2) flat in vec4 baseMetal;
layout(location=7) flat in uint features;
layout(location=9) in vec2 uv;
#include "maps.glsl"
layout(push_constant) uniform Camera { vec4 right, vertical, forward, eye; } camera;
layout(set=2,binding=0,rgba8) uniform writeonly image3D voxels;
layout(std430,set=2,binding=1) readonly buffer VoxelBox { vec4 originPitch; } box;
void main() {
    vec3 world=camera.eye.xyz-view;
    ivec3 cell=ivec3(floor((world-box.originPitch.xyz)/box.originPitch.w));
    ivec3 size=imageSize(voxels);
    if(any(lessThan(cell,ivec3(0))) || any(greaterThanEqual(cell,size))) return;
    // A base map contributes its average colour (the smallest mip): one value per half-metre cell.
    vec3 albedo=baseMetal.rgb;
    if((features&4u)!=0u) albedo*=textureLod(baseMap,vec3(uv,0.),16.).rgb;
    imageStore(voxels,cell,vec4(clamp(albedo,0.,1.),1.));
}
