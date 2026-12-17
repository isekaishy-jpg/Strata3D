#version 450
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
layout(location=6) flat in vec2 cutout;
layout(location=7) flat in uint features;
layout(location=9) in vec2 uv;
layout(location=10) in vec4 previous;
#include "maps.glsl"
layout(location=0) out vec4 velocity;
void main() {
    float alpha=cutout.x;
    if((features&4u)!=0u) alpha*=texture(baseMap,vec3(uv,0)).a;
    if(alpha<cutout.y) discard;
    vec2 prev=vec2(grid.viewport.xy)+(.5+.5*previous.xy/max(previous.w,.001))*vec2(grid.viewport.zw);
    velocity=clamp(vec4(prev-gl_FragCoord.xy,previous.w,1./gl_FragCoord.w),-65504.,65504.);
}
