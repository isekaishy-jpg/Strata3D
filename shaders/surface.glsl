#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#ifdef OPTICAL
#include "lighting/energy.glsl"
#endif
#include "openpbr_eval.glsl"
OpenPbrExt layer;
vec3 layerT, layerB;
#ifdef RESOLVE_IDS
vec3 n,view;
vec4 baseMetal,inWeights,inSpec,weights,spec,emit,basis;
vec2 uv,cutout;
uint layerId,features,mapToken;
float cameraDepth;
#include "passes/resolve.glsl"
#else
#define cameraDepth (1./gl_FragCoord.w)
layout(location=0) in vec3 n;
layout(location=1) in vec3 view;
layout(location=2) flat in vec4 baseMetal;
layout(location=3) flat in vec4 inWeights;
layout(location=4) flat in vec4 inSpec;
vec4 weights,spec;
layout(location=5) flat in vec4 emit;
layout(location=6) flat in vec2 cutout;
layout(location=11) flat in uint layerId;
layout(location=7) flat in uint features;
layout(location=8) in vec4 basis;
layout(location=9) in vec2 uv;
#endif
#include "maps.glsl"
const uint BASE_MAP=4u, NORMAL_MAP=8u, ORM_MAP=16u, EMISSION_MAP=32u, DETAIL_MAP=1048576u;

// Optional single-row diffusion, already premultiplied by scatter weight.
float mipVariance=0.;
float slopeLoss(vec3 h) {return .22*max(0.,.989-dot(h,h));}
vec3 transmittedDiffuse=vec3(0.);
struct Surface {
    vec3 normal, base, emission;
    float occlusion, roughness, metallic;
};

#ifndef SINGLE_SURFACE
#include "stack.glsl"
#endif

// Shared by both visibility and forward shading. Compute derivatives before
// the alpha test and any material-dependent branches.
// Triplanar detail on static receivers. Blend the projected height
// gradients, then remove their component along the geometric normal.
// A neutral tile reproduces N even across a signed axis transition.
vec3 worldDetail(vec3 N,vec3 dx,vec3 dy,inout vec3 color) {
    vec2 rate=64./vec2(textureSize(normalMap,0).xy);
    vec3 q=camera.eye.xyz-view;
    vec3 w=N*N; w*=w; w/=dot(w,vec3(1.));
    vec4 x=textureGrad(normalMap,vec3(q.zy*rate,0.),dx.zy*rate,dy.zy*rate);
    vec4 y=textureGrad(normalMap,vec3(q.xz*rate,0.),dx.xz*rate,dy.xz*rate);
    vec4 z=textureGrad(normalMap,vec3(q.xy*rate,0.),dx.xy*rate,dy.xy*rate);
    mipVariance=dot(w,vec3(slopeLoss(x.xyz*2.-1.),slopeLoss(y.xyz*2.-1.),slopeLoss(z.xyz*2.-1.)));
    vec2 u=(x.xy*2.-1.)/max(.25,x.z*2.-1.);
    vec2 v=(y.xy*2.-1.)/max(.25,y.z*2.-1.);
    vec2 t=(z.xy*2.-1.)/max(.25,z.z*2.-1.);
    vec3 g=vec3(0.,u.y,u.x)*w.x+vec3(v.x,0.,v.y)*w.y+vec3(t,0.)*w.z;
    color*=2.*dot(vec3(x.a,y.a,z.a),w);
    return normalize(N+g-N*dot(g,N));
}
// Only the general programs carry parallax (the lean ones pay ~2 % for the unused loop): flagged
// materials are classified LAYERED, which routes them there (family.covered).
#if !defined(STACK_ONLY) && !defined(SCALAR_ONLY) && !defined(SINGLE_SURFACE) && !defined(PLAIN) && !defined(ADAPTIVE_PCF)
#define PARALLAX_CAPABLE
#endif
#ifdef PARALLAX_CAPABLE
// Parallax occlusion (F4, material PARALLAX): march the normal map's alpha as height (1 at the
// surface) along the tangent-space view ray, then refine between the last two steps.
const float PARALLAX_DEPTH=.04;
vec2 parallax(vec2 at,vec2 dx,vec2 dy) {
    vec3 N=normalize(n);
    vec3 T=basis.xyz-N*dot(N,basis.xyz);
    if(dot(T,T)<=1e-12) return at;
    T=normalize(T);
    vec3 B=cross(N,T)*(basis.w<0.?-1.:1.);
    vec3 V=normalize(view);
    vec3 t=vec3(dot(V,T),dot(V,B),dot(V,N));
    if(t.z<=.02) return at;
    float steps=mix(24.,8.,t.z);
    float layer=1./steps;
    vec2 shift=t.xy/t.z*PARALLAX_DEPTH*layer;
    float depth=0.;
    float h=1.-textureGrad(normalMap,vec3(at,0),dx,dy).a;
    for(int i=0;i<32 && depth<h;i++) {
        at-=shift;depth+=layer;
        h=1.-textureGrad(normalMap,vec3(at,0),dx,dy).a;
    }
    vec2 prior=at+shift;
    float after=h-depth;
    float before=(1.-textureGrad(normalMap,vec3(prior,0),dx,dy).a)-(depth-layer);
    float w=after/min(after-before,-1e-6);
    return mix(at,prior,clamp(w,0.,1.));
}
#endif
Surface readSurface() {
    vec2 dx = dFdx(uv), dy = dFdy(uv);
    vec3 wx=-dFdx(view), wy=-dFdy(view);
    weights=inWeights; spec=inSpec;
    Surface mixed;
#ifdef SINGLE_SURFACE
    const bool stack=false;
#else
#ifdef STACK_ONLY
    const bool stack=true;
#else
    bool stack=(features&2048u)!=0u;
#endif
    if(stack) mixed=readStack(dx,dy);
#endif
#ifdef STACK_ONLY
    vec4 orm=vec4(1.);
    vec3 N=mixed.normal, emission=mixed.emission;
#else
    vec4 base = vec4(1.);
#ifdef SCALAR_ONLY
    vec4 orm=vec4(1.);
    vec3 emission=emit.rgb*emit.a;
    vec3 N=normalize(n);
#else
    vec2 mapUV=uv;
#ifdef PARALLAX_CAPABLE
    if ((features & (524288u|NORMAL_MAP))==(524288u|NORMAL_MAP) && (features & (262144u|131072u))==0u) mapUV=parallax(uv,dx,dy);
#endif
    vec2 paletteUV=mapUV;
    if ((features & (262144u|131072u|NORMAL_MAP))==(262144u|131072u|NORMAL_MAP)) {
        // A separate, rotated world frequency prevents the material
        // boundary from repeating in lockstep with the relief tile.
        vec3 p=camera.eye.xyz-view;
        mat3 axis=mat3(.8,0.,-.6, 0.,1.,0., .6,0.,.8);
        vec3 rate=vec3(0.181,0.239,0.181);
        vec3 q=axis*p*rate,ax=axis*wx*rate,ay=axis*wy*rate;
        vec3 w=axis*normalize(n);w*=w;
        vec3 height=vec3(textureGrad(normalMap,vec3(q.zy,0),ax.zy,ay.zy).a,
                         textureGrad(normalMap,vec3(q.xz,0),ax.xz,ay.xz).a,
                         textureGrad(normalMap,vec3(q.xy,0),ax.xy,ay.xy).a);
        float relief=dot(w,height)-.5;
        paletteUV=clamp(uv+relief*vec2(.73,.51),.035,.965);
    }
    if ((features & BASE_MAP)!=0u) base = textureGrad(baseMap,vec3(paletteUV,0),dx,dy);
#ifdef PARALLAX_CAPABLE
    // UV detail (F4): the paint slot of an ordinary set, eight times the base frequency.
    vec4 detail=vec4(.5,.5,1.,.5);
    if ((features & DETAIL_MAP)!=0u) {
        detail=textureGrad(paintMap,vec3(mapUV*8.,0),dx*8.,dy*8.);
        base.rgb*=2.*detail.a;
    }
#endif
#ifndef OPAQUE_EARLY
    bool rejected=base.a*cutout.x < cutout.y;
    // With no normal texture or layer overrides we already have the
    // complete smooth normal. Preserve derivatives for the surviving quad.
#ifdef STANDARD
    vec3 smoothN=normalize(n);
    vec3 smoothX=dFdx(smoothN),smoothY=dFdy(smoothN);
    if(rejected && (features&(NORMAL_MAP|16384u))==0u) discard;
#endif
#endif
    vec4 orm = vec4(1.);
    if ((grid.environment.w==0. || (layerId)!=0u) && (features & ORM_MAP)!=0u) orm = textureGrad(ormMap,vec3(paletteUV,0),dx,dy);
    vec3 emission = emit.rgb*emit.a;
    if ((features & EMISSION_MAP)!=0u) emission *= textureGrad(emissionMap,vec3(mapUV,0),dx,dy).rgb;
    vec3 N = normalize(n);
    if ((features & NORMAL_MAP)!=0u && (features & UNLIT)==0u) {
        if((features&131072u)!=0u) N=worldDetail(N,wx,wy,base.rgb);
        else {
            vec3 T = basis.xyz-N*dot(N,basis.xyz);
            if (dot(T,T)>1e-12) {
                T = normalize(T);
                vec3 B = cross(N,T)*(basis.w<0. ? -1. : 1.);
                vec3 mapped = textureGrad(normalMap,vec3(mapUV,0),dx,dy).xyz*2.-1.;
                mipVariance=slopeLoss(mapped);
                if (dot(mapped,mapped)>1e-4) N = normalize(mat3(T,B,N)*mapped);
            }
        }
    }
#ifdef PARALLAX_CAPABLE
    // The detail normal tilts the (mapped) normal in the base tangent frame.
    if ((features & DETAIL_MAP)!=0u && (features & UNLIT)==0u) {
        vec3 T=basis.xyz-N*dot(N,basis.xyz);
        if (dot(T,T)>1e-12) {
            T=normalize(T);
            vec3 B=cross(N,T)*(basis.w<0.?-1.:1.);
            vec2 tilt=detail.xy*2.-1.;
            N=normalize(N+T*tilt.x+B*tilt.y);
        }
    }
#endif
#endif
    if(stack) {
        N=mixed.normal;
        emission=mixed.emission;
    }
#endif
#ifdef STANDARD
    const uint row=0u;
#else
    uint row=layerId&131071u;
#endif
    if((features&16384u)!=0u && dot(N,view)<0.) N=-N;
    if(row!=0u) {
        uint i=(row-1u)*16u;
        if(!stack) layer=OpenPbrExt(materials.layers[i],materials.layers[i+1],materials.layers[i+2],materials.layers[i+3],
                          materials.layers[i+4],materials.layers[i+5],materials.layers[i+6],materials.layers[i+7],materials.layers[i+8]);
        if(!stack && layer.film_and_flags.y>0.) layer.coat_color_weight.a*=orm.a;
        if(layer.normal.w>0.) N=normalize(layer.normal.xyz);
#if !defined(STANDARD) && !defined(COATED) && !defined(STACK_ONLY)
        if(!stack && layer.film_and_flags.w<0.) {
            float eta=max(weights.w,1.);
            float loss=opbrFresnelDielectric(dot(N,normalize(view)),1.,eta);
            transmittedDiffuse=materials.layers[i+10].xyz*(1.-loss);
        }
#endif
        if(any(greaterThan(emission,vec3(0.)))) {
            vec3 C=layer.coat_normal.w>0. ? normalize(layer.coat_normal.xyz) : N;
            float c=max(.0001,dot(C,normalize(view)));
            float cw=layer.coat_color_weight.a, eta=max(1.0001,layer.coat_params.z);
            emission*=opbrCoatTransOneWay(layer.coat_color_weight.rgb,cw,eta,c)
                *(1.-cw*opbrFresnelDielectric(c,1.,eta))
                *(1.-layer.fuzz_color_weight.a*opbrFuzzAlbedo(dot(N,normalize(view)),layer.extra.x));
        }
        layerT=opbrTangent(N,layer.tangent.w>0. ? layer.tangent.xyz : basis.xyz);
        layerB=cross(N,layerT)*(basis.w<0. ? -1. : 1.);
    }
#if !defined(OPAQUE_EARLY) && !defined(STACK_ONLY) && !defined(SCALAR_ONLY)
    if(stack && rejected) discard;
#endif
    if(stack) { mixed.normal=N; mixed.emission=emission; return mixed; }
#ifdef STACK_ONLY
    return mixed;
#else
    float rough=clamp(weights.z*orm.g,.055,1.);
#if !defined(STUDIO) && !defined(RESOLVE_IDS)
    if((grid.flags&33554432u)!=0u) {
        vec3 ax=dFdx(N),ay=dFdy(N);
#if defined(STANDARD) && !defined(OPAQUE_EARLY) && !defined(SCALAR_ONLY)
        if((features&(NORMAL_MAP|16384u))==0u) {ax=smoothX;ay=smoothY;}
#endif
        // GGX slope scale is alpha=r^2. Add the unresolved slope
        // variance to alpha squared before returning to perceptual r.
        float variance=min(.18,mipVariance+(dot(ax,ax)+dot(ay,ay))/6.);
        if(row!=0u && layer.coat_normal.w<=0. && layer.coat_color_weight.a>0.) {
            float a=layer.coat_params.x*layer.coat_params.x;
            layer.coat_params.x=min(1.,sqrt(sqrt(a*a+variance)));
        }
        rough=min(1.,sqrt(sqrt(rough*rough*rough*rough+variance)));
    }
#endif
#if !defined(OPAQUE_EARLY) && !defined(SCALAR_ONLY)
    if(rejected) discard;
#endif
    return Surface(N,max(vec3(0.),base.rgb*baseMetal.rgb*weights.x),emission,orm.r,
                   rough,clamp(baseMetal.a*orm.b,0.,1.));
#endif
}

const float PI = 3.14159265;

vec3 leafAlbedo=vec3(0);
#ifdef OPTICAL
#include "lighting/profile.glsl"
#include "lighting/rectangle.glsl"
vec3 evaluateArea(Light light,vec3 delta,vec3 radiance);
#endif
#include "lighting/direct.glsl"
