#version 450
// Screen-space reflections for hybrid frames (F3): a full-screen draw in the scene pass right after
// compose, adding the half-resolution trace (reflect.comp: F × (traced − fallback), so the trace
// replaces the fallback already in the image) upsampled by depth similarity, times the
// environment scale. No AO: the AO compose reads lives in per-frame history sets this set cannot
// follow, so reflections carry no specular occlusion (noted in the worklist).
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#define MEDIUM_FRAGMENT
#include "climate.glsl"
layout(set=0,binding=0) uniform sampler2D incident;
layout(set=0,binding=9) uniform sampler2D traced;
layout(location=0) out vec4 pixel;
void main() {
    ivec2 p=ivec2(gl_FragCoord.xy);
    float depth=texelFetch(incident,p,0).a;
    if(depth<=0. || grid.environment.w>=1.) discard;
    // The 2×2 half-resolution samples around this pixel, weighted by bilinear position and depth.
    ivec2 q=p-ivec2(grid.viewport.xy);
    vec2 f=(vec2(q)+.5)/2.-.5;
    ivec2 base=ivec2(floor(f));
    vec2 t=f-vec2(base);
    ivec2 limit=textureSize(traced,0)-1;
    vec3 sum=vec3(0.);float total=0.;
    for(int j=0;j<4;j++) {
        ivec2 o=ivec2(j&1,j>>1);
        vec4 s=texelFetch(traced,clamp(base+o,ivec2(0),limit),0);
        float w=(o.x==1?t.x:1.-t.x)*(o.y==1?t.y:1.-t.y)+.001;
        w*=1./(.0001+abs(s.a-depth)/max(depth,.001)*40.);
        sum+=s.rgb*w;total+=w;
    }
    pixel=vec4(sum/max(total,1e-6)*grid.environment.x,0.);
}
