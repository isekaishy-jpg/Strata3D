#version 450
// Material pass for screen-space reflections (F3 A1): only views with SSR draw it. The same surface
// read and specular colour as mesh.frag, written as (specular colour, roughness).
#extension GL_GOOGLE_include_directive : require
#include "surface.glsl"
// No depth writes here: test before shading so hidden fragments never read the surface.
layout(early_fragment_tests) in;
layout(location=0) out vec4 material;
void main() {
    Surface surface=readSurface();
    float eta=max(weights.w,1.);
    float f=(eta-1.)/(eta+1.);
    vec3 f0=clamp(mix(f*f*spec.rgb*spec.a,surface.base*min(1.,spec.a),surface.metallic),0.,1.);
    material=vec4(f0,clamp(surface.roughness,0.,1.));
}
