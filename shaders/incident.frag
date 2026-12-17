#version 450
#extension GL_GOOGLE_include_directive : require
#if !defined(DEPTH_ONLY) && !defined(SINGLE_SURFACE)
#define OPTICAL
#endif
#include "surface.glsl"
#define SUN_RECEIVER
#include "climate.glsl"
// Linear outgoing diffuse radiance and positive camera depth for the visibility pass.
layout(location=0) out vec4 incident;
Surface surface;
vec3 N;
#ifdef OPTICAL
vec3 evaluateArea(Light light,vec3 delta,vec3 radiance) {
    vec3 diffuse;
    float eta=max(weights.w,1.);
    float f=(eta-1.)/(eta+1.);
    vec3 f0=clamp(mix(f*f*spec.rgb*spec.a,surface.base*min(1.,spec.a),surface.metallic),0.,1.);
    return radiance*layeredArea(light,delta,N,surface.base,surface.metallic,f0,surface.roughness,layerId!=0u,true,diffuse);
}
#endif
vec3 evaluateLight(vec3 L,vec3 energy) {
    if((layerId)!=0u) return opbrEvaluateDirect(N,layerT,layerB,normalize(view),L,energy,
        surface.base,surface.metallic,surface.roughness,weights.y,weights.w,spec.rgb,spec.a,layer,true,weights.x);
    return energy*max(dot(N,L),0.)*surface.base*(1.-surface.metallic)/PI;
}
void main() {
    prepareReceiver();
    if((features&(SKY|OCEAN))!=0u) discard;
#ifdef DEPTH_ONLY
    float opacity=cutout.x;
    // Match readSurface at every mip transition, including anisotropic samples.
    vec2 dx=dFdx(uv),dy=dFdy(uv);
    if((features&BASE_MAP)!=0u) opacity*=textureGrad(baseMap,vec3(uv,0),dx,dy).a;
    if(opacity<cutout.y) discard;
    incident=vec4(0,0,0,min(65504.,1./gl_FragCoord.w));
    return;
#endif
    surface = readSurface();
    N = surface.normal; leafAlbedo=surface.base;
    prepareSun(N);
    vec3 incoming = (features & UNLIT)!=0u ? surface.base :
        directLighting(localMask(),N);
    incident = vec4((features & NO_BOUNCE)!=0u ? vec3(0.) : incoming+surface.emission,min(65504.,1./gl_FragCoord.w));
}
