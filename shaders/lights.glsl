// Shared ABI for the cluster assignment, diffuse prepass and forward pass.
struct Light { vec4 source, rgb, cone; };
layout(push_constant) uniform Camera { vec4 right, vertical, forward, eye; } camera;
#ifndef WRITE_MASKS
readonly
#endif
layout(std430,set=0,binding=1) buffer LightGrid {
    uvec4 viewport;  // origin and extent of the actual (possibly letterboxed) viewport
    uint count, distant, flags, tile;
    vec4 environment;
    Light lights[128];
    uvec4 masks[];
} grid;

const uint INDIRECT = 1u, CLUSTERED = 2u, HEATMAP = 4u;
const uint UNLIT = 1u, NO_BOUNCE = 2u;
const uint SLICES = 24u;
uvec2 dimensions() { return (grid.viewport.zw+grid.tile-1u)/grid.tile; }
uint address(uvec3 c) {
    uvec2 dims = dimensions();
    return (c.z*dims.y+c.y)*dims.x+c.x;
}
// Half-octave slices. The final slice continues to infinity for reverse Z.
float slicePlane(uint slice) { return camera.forward.w*exp2(float(slice)*.5); }
