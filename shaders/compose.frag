#version 450
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#define MEDIUM_FRAGMENT
#include "climate.glsl"
layout(set=0,binding=0) uniform sampler2D incident;
layout(set=0,binding=2) uniform sampler2D directImage;
layout(set=0,binding=3) uniform sampler2D horizons;
layout(set=0,binding=4) uniform sampler2D ambientImage;
layout(set=0,binding=5) uniform sampler2D responseImage;
#define COMPOSITION
#include "lighting/reconstruct.glsl"
layout(location=0) out vec4 pixel;
void main() {
    ivec2 p=ivec2(gl_FragCoord.xy);
    float depth=texelFetch(incident,p,0).w;
    if(depth<=0.) discard;
    vec4 d=texelFetch(directImage,p,0);
    vec4 a=texelFetch(ambientImage,p,0);
    vec4 r=texelFetch(responseImage,p,0);
    gl_FragDepth=uintBitsToFloat(uint(d.w)|(uint(a.w)<<11)|(uint(r.w)<<22));
    vec4 gi=(grid.flags&INDIRECT)!=0u ? indirectAtPixel(depth) : vec4(0.,0.,0.,1.);
    vec3 result=d.rgb+a.rgb*gi.a+r.rgb*gi.rgb;
    if(outdoors() || hasMedium()) {
        vec2 ndc=(gl_FragCoord.xy-vec2(grid.viewport.xy))*2./vec2(grid.viewport.zw)-1.;
        if((grid.flags&256u)!=0u) ndc-=grid.jitter.xy;
        vec3 ray=camera.forward.xyz+camera.right.xyz*(ndc.x/camera.right.w)+camera.vertical.xyz*(ndc.y/camera.vertical.w);
        result=aerial(result,depth*ray);
    }
    pixel=vec4(clamp(result,0.,65504.),1.);
}
