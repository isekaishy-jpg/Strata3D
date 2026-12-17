#version 450
#extension GL_GOOGLE_include_directive : require
layout(location=6) flat in vec2 cutout;
layout(location=7) flat in uint features;
layout(location=9) in vec2 uv;
#include "maps.glsl"
layout(location=0) out vec4 depth;
void main() {
#ifndef SOLID_CASTER
    if((features&1024u)!=0u) discard;
    float opacity=cutout.x;
    if((features&4u)!=0u) opacity*=texture(baseMap,vec3(uv,0)).a;
    if(opacity<cutout.y) discard;
#endif
    // Store reverse depth in two half-float lanes.
    float hi=floor(gl_FragCoord.z*1024.)/1024.;
    depth=vec4(hi,gl_FragCoord.z-hi,0.,1.);
}
