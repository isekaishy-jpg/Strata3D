#version 450
#extension GL_GOOGLE_include_directive : require
#include "surface.glsl"
// Linear outgoing diffuse radiance and positive camera depth for the visibility pass.
layout(location=0) out vec4 incident;
vec3 N;
vec3 evaluateLight(vec3 L,vec3 energy) { return energy*max(dot(N,L),0.); }
void main() {
    Surface surface = readSurface();
    N = surface.normal;
    vec3 incoming = (features & UNLIT)!=0u ? surface.base :
        directLighting(localMask())*surface.base*(1.-surface.metallic)/PI;
    incident = vec4(incoming+surface.emission,min(65504.,1./gl_FragCoord.w));
}
