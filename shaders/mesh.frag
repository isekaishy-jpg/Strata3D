#version 450
// Real-time approximation of the opaque OpenPBR base. Inputs are linear RGB.
#extension GL_GOOGLE_include_directive : require
#if !defined(SINGLE_SURFACE) && !defined(STACK_ONLY) && !defined(ADAPTIVE_PCF) && !defined(RESOLVE_IDS)
#define OPTICAL
#endif
#include "surface.glsl"
#define MEDIUM_FRAGMENT
#define SUN_RECEIVER
#include "climate.glsl"
layout(set=0,binding=0) uniform sampler2D incident;
#ifdef RESOLVE_IDS
#define horizons idBuffer
#else
layout(set=0,binding=3) uniform sampler2D horizons;
#endif
#include "lighting/reconstruct.glsl"
#include "tide.glsl"
#include "environment.glsl"
#ifdef OPAQUE_EARLY
layout(early_fragment_tests) in;
#endif
#ifdef HYBRID
layout(location=1) out vec4 lit;
layout(location=2) out vec4 indirectBase;
layout(location=3) out vec4 giResponse;
#endif
layout(location=0) out vec4 pixel;
// PLAIN: forward programs for frames without contact shadows, screen-space reflections or the
// coast, and for runs without sky or ocean instances (those code paths are otherwise compiled into
// every forward program behind runtime flags).
#ifndef HYBRID
// Diffuse bounce (direct diffuse and emission) and view depth, for the next frame's GI gather.
layout(location=1) out vec4 bounce;
#endif
#if defined(STANDARD)
#define EXTENDED false
#elif defined(COATED) || defined(ADVANCED) || defined(STACK_ONLY)
#define EXTENDED true
#else
#define EXTENDED (layerId!=0u)
#endif
#ifdef OPTICAL
#include "lighting/irradiance.glsl"
#endif
vec3 N,V,albedo,f0;
float metal,rough;

vec3 fresnel(vec3 f0, float c) {
    float grazing=spec.a<=0. ? 0. : mix(1.,min(1.,spec.a),metal);
    return f0 + (grazing-f0)*pow(clamp(1.-c,0.,1.),5.);
}

#ifdef OPTICAL
vec3 evaluateArea(Light light,vec3 delta,vec3 radiance) {
    vec3 diffuse;
    vec3 response=layeredArea(light,delta,N,albedo,metal,f0,rough,EXTENDED,(grid.optics.y&32u)!=0u,diffuse);
    diffuseTerm=radiance*diffuse;
    return radiance*response;
}
#endif
vec3 evaluateLight(vec3 L, vec3 energy) {
#ifdef OPTICAL
    if((grid.optics.y&32u)!=0u) {
        if(EXTENDED) return opbrEvaluateDirect(N,layerT,layerB,V,L,energy,albedo,metal,rough,
            weights.y,weights.w,spec.rgb,spec.a,layer,true,weights.x);
        return energy*max(dot(N,L),0.)*albedo*(1.-metal)/PI;
    }
#endif
    if(EXTENDED) return opbrEvaluateDirect(N,layerT,layerB,V,L,energy,albedo,metal,rough,
        weights.y,weights.w,spec.rgb,spec.a,layer,false,weights.x);
    float nv = max(dot(N,V),0.001);
    float nl = max(dot(N,L),0.);
    vec3 H = (V+L)*inversesqrt(max(dot(V+L,V+L),1e-12));
    float nh = clamp(dot(N,H),0.,1.);
    float vh = clamp(dot(V,H),0.,1.);
    float a2 = pow(rough,4.);
    float denom = nh*nh*(a2-1.)+1.;
    float D = a2 / (PI*denom*denom);
    float vis = 0.5 / max(0.00001, nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
    vec3 F = fresnel(f0,vh);
    // Oren-Nayar rough diffuse approximation.
    float sigma2 = weights.y*weights.y;
    float A = 1.-0.5*sigma2/(sigma2+0.33);
    float B = 0.45*sigma2/(sigma2+0.09);
    float diffuse = A + B*max(0.,dot(V,L)-nv*nl)/max(nv,nl);
    diffuseTerm=energy*nl*(1.-metal)*(1.-F)*albedo*diffuse/PI;
#ifdef OPTICAL
    if(multipleEnabled() && spec.a>0.) return energy*nl*((1.-metal)*(1.-F)*albedo*diffuse/PI+D*vis*F
                                            +ggxMultiple(f0,nv,nl,rough));
#endif
    return energy*nl*((1.-metal)*(1.-F)*albedo*diffuse/PI + D*vis*F);
}

void main() {
#ifdef RESOLVE_IDS
    unpackVisibility();
#endif
    prepareReceiver();
    Surface surface = readSurface();
#if !defined(OPAQUE_EARLY) && !defined(HYBRID) && !defined(SINGLE_SURFACE)
    // The mirrored eye lies on the wrong side of the water. Clip the
    // submerged half-space even on a triangle crossing the plane.
    if((grid.flags&134217728u)!=0u && (features&SKY)==0u) {
        float h=grid.shadowConfig.x;
        if((camera.eye.y-view.y-h)*(camera.eye.y-h)>0.) discard;
    }
#endif
    N = surface.normal; leafAlbedo=surface.base; V = normalize(view);
    albedo = surface.base;
#if (defined(SINGLE_SURFACE) && !defined(COAST_PASS)) || defined(HYBRID) || defined(PLAIN)
    const bool coast=false;
#else
#ifndef COAST_PASS
    if((features&SKY)!=0u) { pixel=vec4(visibleSky(-V),1.); return; }
    if((features&OCEAN)!=0u) { vec3 sea=waterLight(camera.eye.xyz-view,V); pixel=reflectionResult(sea); return; }
#endif
    bool coast=grid.environment.w>=1.;
    if(coast) {
        vec3 p=camera.eye.xyz-view;
        if((features & UNLIT)!=0u) {
            float time=grid.environment.z;
            vec3 color=(features & NO_BOUNCE)!=0u ? haze(waves(p,V,time,sunLight(p)),length(view)) : daySky(-V,time);
            pixel=vec4(color,1.);
            return;
        }
        if((grid.flags&32u)==0u && layerId==0u) sunVisibility=sunLight(p+N*.035);
        vec2 st=p.xz+p.y*vec2(.97,.41);
        float dirt=surfNoise(st*.84)*.12+surfNoise(st*15.)*.055;
        albedo*=.88+dirt;
    }
#endif
    metal = surface.metallic;
    rough = surface.roughness;
    float eta = max(weights.w,1.);
    float f = (eta-1.)/(eta+1.);
    f0 = clamp(mix(f*f*spec.rgb*spec.a,albedo*min(1.,spec.a),metal),0.,1.);
    bool inspectMaterial=outdoors() && climate(43).w>=6.;
    if(inspectMaterial) {
        int debug=int(climate(43).w);
        albedo=debug==6?.5+.5*N:debug==7?vec3(rough,metal,surface.occlusion):surface.base;
        surface.emission=vec3(0.);
    }
    uvec4 mask = localMask();
#if defined(OPTICAL) && !defined(HYBRID)
    if((grid.optics.y&32u)!=0u) {
        vec3 incoming=(features&UNLIT)!=0u?albedo:directLighting(mask,N);
        pixel=vec4((features&NO_BOUNCE)!=0u?vec3(0.):clamp(incoming+surface.emission,0.,65504.),min(65504.,length(view)));
        return;
    }
#endif
    if ((grid.flags & HEATMAP)!=0u) {
        ivec4 bins = bitCount(mask);
#ifdef OPTICAL
        if((grid.optics.y&8u)!=0u) bins+=bitCount(upperMask());
#endif
        float heat = float(bins.x+bins.y+bins.z+bins.w)/12.;
        pixel = vec4(mix(vec3(.045,.14,.35),vec3(1.,.33,.035),min(heat,1.)),1.);
        return;
    }
    vec3 radiance = vec3(0.);
#ifdef HYBRID
    vec3 ambientTerm=vec3(0.), response=vec3(0.);
#endif
    if (inspectMaterial || (features & UNLIT)!=0u) {
        radiance = albedo;
        bounceSource=albedo;
    } else {
#ifdef COATED
        prepareCoated(N,layerT,layerB,V,albedo,rough,weights.w,spec.a,layer,layerId);
#endif
#ifndef STUDIO
        prepareSun(N);
#endif
#if !defined(HYBRID) && !defined(PLAIN)
        if((grid.flags&67108864u)!=0u && grid.distant>0u)
            sunVisibility*=contactVisibility(N,grid.lights[0].source.xyz);
#endif
        radiance = directLighting(mask,N);
        vec3 R = reflect(-V,N);
        vec3 sky=vec3(0.),envDiffuse=vec3(0.);
        float nvSky=max(dot(N,V),0.);
        vec3 envF=fresnel(f0,nvSky)*(1.-rough*.6);
        vec3 diffuseBudget=vec3(1.);
        vec3 ambient=vec3(0.);
        if((grid.flags&64u)!=0u) {
            sky=specProbe(camera.eye.xyz-view,R,rough);
            envF=fresnel(f0,max(dot(N,V),0.))*(1.-rough*.55);
#ifndef STUDIO
            if((grid.flags&1048576u)!=0u && spec.a>0.) envF=splitSum(f0,max(0.,dot(N,V)),rough);
#endif
            envDiffuse=diffuseProbe(N);
            ambient=(1.-metal)*albedo*envDiffuse+sky*envF;
#ifndef STUDIO
        } else if(outdoors() && climate(54).w>0. && !coast) {
            sky=outdoorSpecular(R,rough);
            envDiffuse=outdoorDiffuse(N);
            ambient=(1.-metal)*albedo*envDiffuse+sky*envF;
#endif
        } else {
            // Neutral product-lighting rig for clients without a sky.
            sky=mix(vec3(.025,.033,.06),vec3(.48,.65,.94),smoothstep(-.15,.8,R.y));
            sky+=vec3(2.2,1.8,1.4)*smoothstep(.80,.96-rough*.1,dot(R,normalize(vec3(-.75,.6,-.2))))*(1.-rough);
            sky+=vec3(.95,.52,.21)*smoothstep(.54,.98,R.x)*smoothstep(-.7,.2,-R.y)*(1.-rough);
            envDiffuse=vec3(.105+.09*N.y);
            ambient=(1.-metal)*albedo*envDiffuse+sky*envF;
            if(coast) ambient=albedo*vec3(.168,.236,.31)*(.87+.41*N.y)+sky*fresnel(f0,nvSky)*.36;
        }
#if !defined(HYBRID) && !defined(PLAIN)
        if((grid.flags&2097152u)!=0u && !coast) {
            vec3 hit=reflectionTrace(sky,N,R,rough);
            ambient+=(hit-sky)*envF;
            sky=hit;
        }
#endif
#ifdef OPTICAL
        if(!EXTENDED && multipleEnabled() && spec.a>0.) {
            vec3 irradiance=coast && (grid.flags&64u)==0u ? vec3(.168,.236,.31)*(.87+.41*N.y) : envDiffuse;
            vec3 reflectance=ggxEnvironment(f0,max(dot(N,V),0.),rough);
            diffuseBudget=1.-reflectance;
            envDiffuse=irradiance*diffuseBudget;
            ambient=(1.-metal)*albedo*envDiffuse+sky*reflectance;
        }
#endif
        vec3 diffuseColor=(1.-metal)*albedo;
        if(EXTENDED) {
            float nv=max(dot(N,V),.0001);
            float cw=layer.coat_color_weight.a;
            float ior=max(layer.coat_params.z,1.0001);
            vec3 C=layer.coat_normal.w>0. ? normalize(layer.coat_normal.xyz) : N;
            float cv=max(.0001,dot(C,V));
#ifdef COATED
            bool same=ior>=1.0001 && cw>1e-6;
            float cf=cw*(same ? prepared.coatF : opbrFresnelDielectric(cv,1.,ior));
            vec3 tint=same ? prepared.tint : opbrCoatTransOneWay(layer.coat_color_weight.rgb,cw,ior,cv);
            const float fuzz=0.;
#else
            float cf=cw*opbrFresnelDielectric(cv,1.,ior);
            vec3 tint=opbrCoatTransOneWay(layer.coat_color_weight.rgb,cw,ior,cv);
            float fuzz=layer.fuzz_color_weight.a*opbrFuzzAlbedo(nv,layer.extra.x);
#endif
            vec3 through=tint*tint*(1.-cf)*(1.-fuzz);
            float above=1./mix(1.,1./ior,cw);
            float e=clamp((weights.w-above)/(weights.w+above)*sqrt(spec.a),-.999999,.999999);
            float eta=above*(1.+e)/(1.-e);
#ifdef COATED
            float fd=nv>=.001 && ior>=1.0001 ? prepared.baseF : opbrFresnelDielectric(nv,above,eta);
            diffuseColor*=through*prepared.dark*(1.-fd);
#else
            float fd=opbrFresnelDielectric(nv,above,eta);
            diffuseColor*=through*opbrDark(albedo,layer)*(1.-fd);
#endif
            vec3 dielectric=spec.rgb*fd;
            vec3 conductor=opbrMetal(nv,albedo,spec.rgb);
#ifndef COATED
            if(layer.extra.z>0.) {
                float film=layer.film_and_flags.x;
                vec3 f=vec3(opbrFresnelDielectric(1.,above,eta));
                conductor=mix(conductor,opbrThinFilm(nv,above,film,layer.extra.w,albedo),layer.extra.z);
                dielectric=mix(dielectric,spec.rgb*opbrThinFilm(nv,above,film,layer.extra.w,f),layer.extra.z);
            }
#endif
            vec3 F=mix(spec.a>0. ? dielectric : vec3(0.),conductor*min(1.,spec.a),metal);
            bool probe=(grid.flags&64u)!=0u;
            vec3 diffuse=envDiffuse;
            vec3 coatSky=sky;
            if(cw>0.) {
                vec3 cr=reflect(-V,C);
                if(probe) coatSky=specProbe(camera.eye.xyz-view,cr,layer.coat_params.x);
                else if(outdoors()) coatSky=outdoorSpecular(cr,layer.coat_params.x);
            }
#if !defined(HYBRID) && !defined(PLAIN)
            if((grid.flags&2097152u)!=0u && cw>0.) coatSky=reflectionTrace(coatSky,C,reflect(-V,C),layer.coat_params.x);
#endif
            vec3 baseResponse=F*(1.-rough*.55);
            float coatResponse=cf;
#ifndef STUDIO
            if((grid.flags&1048576u)!=0u) {
                float r=(ior-1.)/(ior+1.);
                coatResponse=cw*splitSum(vec3(r*r),cv,layer.coat_params.x).r;
                // Film and measured conductor edge tint use the directional
                // evaluator. Split-sum assumes a Schlick dielectric.
                if(metal==0. && spec.a>0. && layer.extra.z==0.)
                    baseResponse=spec.rgb*splitSum(vec3(e*e),nv,rough);
            }
#endif
#ifdef OPTICAL
            if(multipleEnabled() && layer.extra.y==0. && layer.extra.z==0. && spec.a>0. &&
               all(equal(spec.rgb,vec3(1.))) && spec.a==1.)
                baseResponse=ggxEnvironment(mix(vec3(e*e),albedo,metal),nv,rough);
#endif
            envDiffuse=diffuse;
            ambient=diffuseColor*diffuse+sky*baseResponse*through
                +coatSky*coatResponse*(1.-fuzz)+diffuse*fuzz*layer.fuzz_color_weight.rgb;
        }
        // Screen AO estimates diffuse visibility. Preserve the narrow
        // specular component near normal incidence, including clear coats.
        vec3 glossy=max(vec3(0.),ambient-envDiffuse*diffuseColor);
        float escape=(1.-rough)*(1.-rough)*nvSky;
        if(EXTENDED) escape=max(escape,layer.coat_color_weight.a*(1.-layer.coat_params.x)*nvSky);
        vec3 preserved=min(max(vec3(0.),ambient),glossy)*escape;
        radiance+=preserved*grid.environment.x*surface.occlusion;
        ambient-=preserved;
#ifdef OPTICAL
        if((grid.optics.y&16u)!=0u && (features&NO_BOUNCE)==0u) {
            vec4 params=fieldRow(4);
            vec4 localField=worldDiffuse(camera.eye.xyz-view,N,params);
            vec3 incidentWorld=localField.rgb;
            // GTAO removes obscured sky directions. Screen radiance
            // fills only these sectors, so an empty screen cannot dim
            // the offscreen field. With AO disabled use a convex mix.
            float share=(grid.flags&INDIRECT)!=0u && (grid.flags&16u)==0u?params.y:0.;
            float openWeight=(grid.flags&16384u)!=0u?1.-share:1.;
            ambient+=localField.a*diffuseColor*(openWeight*diffuseBudget*incidentWorld-envDiffuse);
            diffuseColor*=mix(vec3(1.),share*diffuseBudget,localField.a);
            if(params.z>0.) {
                radiance=incidentWorld;
                ambient=vec3(0.);diffuseColor=vec3(0.);surface.emission=vec3(0.);
            }
        }
#endif
        ambient*=grid.environment.x*surface.occlusion;
#ifdef HYBRID
        if((features&NO_BOUNCE)!=0u) radiance+=ambient;
        else { ambientTerm=ambient; response=diffuseColor*surface.occlusion; }
#else
#ifdef DIRECT_ONLY
        radiance+=ambient;
#else
        if ((grid.flags & INDIRECT)!=0u && (features & NO_BOUNCE)==0u) {
            vec4 gi = indirectAtPixel(1./gl_FragCoord.w);
            radiance += ambient*gi.a+diffuseColor*gi.rgb*surface.occlusion;
        } else { radiance += ambient; }
#endif
#endif
    }
#ifdef HYBRID
    // Three unused FP16 alpha lanes carry all 32 bits of reverse Z. The
    // composite can depth test against flat geometry and world-space text.
    #ifdef RESOLVE_IDS
    uint bits=floatBitsToUint(camera.forward.w/cameraDepth);
#else
    uint bits=floatBitsToUint(gl_FragCoord.z);
#endif
    lit=vec4(clamp(radiance+surface.emission,0.,65504.),float(bits&2047u));
    indirectBase=vec4(clamp(ambientTerm,0.,65504.),float((bits>>11)&2047u));
    giResponse=vec4(response,float(bits>>22));
    vec3 diffuse=(features&NO_BOUNCE)!=0u?vec3(0.):bounceSource+surface.emission;
    pixel=vec4(clamp(diffuse,0.,65504.),min(65504.,cameraDepth));
#else
    bounce=vec4((features&NO_BOUNCE)!=0u?vec3(0.):clamp(bounceSource+surface.emission,0.,65504.),min(65504.,cameraDepth));
    radiance += surface.emission;
    if(coast) radiance=haze(radiance,length(view));
    if(outdoors() || hasMedium()) radiance=aerial(radiance,-view);
    pixel = reflectionResult(clamp(radiance,0.,65504.));
#endif
}
