// GTAO (Jimenez et al. 2016) with paired horizons, and finite-thickness
// sector visibility (Therrien et al. 2023). Both use the same depth taps.
// Only one estimator supplies visibility. GI counts newly covered sectors.
layout(set=0,binding=0) uniform sampler2D incident;
#ifndef INCIDENT_AT
#define INCIDENT_AT(q) texelFetch(incident,q,0)
#endif
const uint BITMASK_AO=8u, NO_GI=16u;

// Integral of cos(theta-n) * |sin(theta)| from the view to one horizon.
float arc(float h,float a) {
    return .25*(cos(a)+2.*h*sin(a)-cos(2.*h-a));
}

layout(set=0,binding=4) uniform sampler2D halfDepth;
layout(set=0,binding=5) uniform sampler2D quarterDepth;
// Toroidal void-and-cluster blue noise, 8x8, Gaussian sigma 1.4.
// A rank permutation keeps each phase uniform, including at tile edges.
float phaseNoise(ivec2 p) {
    const uint ranks[16]=uint[16](0x30052a38u,0x07260334u,0x1c16230cu,0x2f182b0au,0x273a0135u,0x1f3d0e36u,0x06112d1au,0x12042414u,0x333e2108u,0x293b311eu,0x280d1737u,0x220b1900u,0x09252e02u,0x320f2c39u,0x1b3c101du,0x153f2013u);
    uint rank=(ranks[(p.y&7)*2+((p.x&7)>>2)]>>uint((p.x&3)*8))&63u;
    return fract((float(rank)+.5)/64.+float((grid.flags>>16)&7u)*.375);
}
// Quantize the elevation in signed sectors. The ratio is in [0,1]
// after folding across the diagonal. Re-evaluate near sector boundaries.
int sector(float h,float w) {
    float v=abs(h);
    float x=min(v,w)/max(v,w);
    float q=x*x;
    float a=x*(.999866+q*(-.3302995+q*(.180141+q*(-.085133+q*.0208351))));
    a=v>w?PI*.5-a:a;
    float z=16.+sign(h)*(32./PI)*a;
    if(abs(z-round(z))<.0003) z=32.*(.5+atan(h,w)/PI);
    return int(clamp(z,0.,31.));
}
// Compile a constant-trip-count loop for the standard quality tier.
#define GATHER_NAME gatherDefault
#define GATHER_SLICES 5
#define GATHER_STEPS 7
#include "lighting/gather.glsl"
#define GATHER_NAME gatherVariable
#define GATHER_SLICES (reference?8:3)
#define GATHER_STEPS (reference?12:(reach<24.?5:7))
#include "lighting/gather.glsl"
vec4 gatherLight(vec3 N,vec3 V,ivec2 pos,float z,vec3 view) {
    if ((grid.flags&12288u)==0u) return gatherDefault(N,V,pos,z,view);
    return gatherVariable(N,V,pos,z,view);
}
