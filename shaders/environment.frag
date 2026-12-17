#version 450
#extension GL_GOOGLE_include_directive : require
#include "surface.glsl"
#define MEDIUM_FRAGMENT
#include "climate.glsl"
layout(set=0,binding=0) uniform sampler2D incident;
#include "tide.glsl"
#define OCEAN_SPECIALIST
#include "environment.glsl"
layout(early_fragment_tests) in;
layout(location=0) out vec4 pixel;
void main(){
    prepareReceiver();
    vec3 V=normalize(view);
#ifdef SKY_PASS
    pixel=vec4(visibleSky(-V),1.);
#else
    vec3 sea=waterLight(camera.eye.xyz-view,V); pixel=reflectionResult(sea);
#endif
}
