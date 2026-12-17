// Shared ABI for the cluster assignment, diffuse prepass and forward pass.
struct ShadowView { vec4 right, vertical, forward, eye; };
struct Light { vec4 source, rgb, cone, axis; };
#ifndef MEDIUM_ALPHA
layout(push_constant) uniform Camera { vec4 right, vertical, forward, eye; } camera;
#define LIGHT_SET 0
#else
#define LIGHT_SET 3
#endif
#ifndef WRITE_MASKS
readonly
#endif
layout(std430,set=LIGHT_SET,binding=1) buffer LightGrid {
    uvec4 viewport;  // origin and extent of the actual (possibly letterboxed) viewport
    uint count, distant, flags, tile;
    vec4 environment;
    uvec4 optics;
    Light lights[256];
    vec4 shadowConfig;
    ShadowView projections[32];
    uvec4 shadowTiles[32];
    uvec4 shadowRanges[64];
    vec4 probeCenter, probeExtent;
    vec4 probeData[2052];
    vec4 jitter; // current and previous offsets in clip space
    ShadowView oldCamera;
    vec4 decals[256*8];
    vec4 secondCenter,secondExtent,secondData[2052];
    vec4 wind[6]; // current and last submitted view, three rows each
    uvec4 masks[];
} grid;
// Independent, growable material table. Each layer occupies 16 vec4s.
layout(std430,set=LIGHT_SET,binding=7) readonly buffer SurfaceRows { vec4 layers[]; } materials;

const uint INDIRECT = 1u, CLUSTERED = 2u, HEATMAP = 4u;
const uint SKY=64u, OCEAN=128u;
const uint UNLIT = 1u, NO_BOUNCE = 2u;
const uint SLICES = 24u;
// Tail layout mirrors core.reflections. 256 DFG, four camera, one offset row.
const int CLIMATE_ROWS=164, REFLECTION_ROWS=CLIMATE_ROWS+261;
uvec2 dimensions() { return (grid.viewport.zw+grid.tile-1u)/grid.tile; }
uint address(uvec3 c) {
    uvec2 dims = dimensions();
    return (c.z*dims.y+c.y)*dims.x+c.x;
}
// Half-octave slices. The final slice continues to infinity for reverse Z.
#ifndef MEDIUM_ALPHA
float slicePlane(uint slice) { return camera.forward.w*exp2(float(slice)*.5); }
#endif
