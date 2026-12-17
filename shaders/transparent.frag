#version 450
#ifdef MEDIUM_ALPHA
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
#include "lighting/media.glsl"
vec4 climate(int i) {return uintBitsToFloat(grid.masks[grid.masks.length()-CLIMATE_ROWS+i]);}
#include "lighting/reflection.glsl"
#endif
layout(push_constant) uniform Config {vec4 right,vertical,forward,eye; uvec4 config;vec4 raster;} pc;
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=1,binding=0) uniform sampler2D motion;
layout(set=2,binding=0) uniform sampler2D atlas;
layout(location=0) flat in vec4 colour;
layout(location=1) flat in vec4 settings;
layout(location=2) in vec4 uv;
layout(location=3) in vec3 view;
layout(location=4) flat in vec3 normal;
layout(location=5) flat in vec4 glass;
layout(location=0) out vec4 result;
vec2 rasterAt(vec2 p) {
    return clamp(p*pc.raster.xy+pc.raster.zw,vec2(.5),vec2(textureSize(scene,0))*pc.raster.xy-.5);
}
float linearDepth(ivec2 p) {
    return pc.config.x!=0u?texelFetch(motion,ivec2(rasterAt(vec2(p)+.5)),0).a:0.;
}
void main() {
    ivec2 at=ivec2(gl_FragCoord.xy);
    float z=1./gl_FragCoord.w,opaque=linearDepth(at);
    if(opaque>0. && z>=opaque) discard;
    float alpha=colour.a;
    if(settings.y>0. && opaque>0.) alpha*=smoothstep(0.,settings.y,opaque-z);
    if(settings.z>.5) alpha*=1.-smoothstep(.08,1.,dot(uv.xy,uv.xy));
    vec3 rgb=colour.rgb;
    if(pc.config.y!=0u && settings.w<1.) alpha*=texture(atlas,uv.zw).a;
    if(alpha<.00001) discard;
#ifdef MEDIUM_ALPHA
    MediumPair path=MediumPair(vec3(0.),vec3(1.),0.,0.);
    if(hasMedium()) path=mediumAt(rasterAt(gl_FragCoord.xy),z);
    // The background already includes its path. Only a scattering
    // surface adds foreground radiance. Additive light is attenuated.
    if(settings.x<1.) rgb=rgb*path.t+path.s;
    else if(settings.x==1.) rgb*=path.t;
    else if(settings.x==2.) rgb=mix(vec3(1.),rgb,path.t);
#endif
    if(pc.config.z==1u) {
        float weight=clamp((.01+alpha)*16./(.2+.002*z*z),.03,30.);
        result=vec4(rgb,1.)*alpha*weight;
    } else if(pc.config.z==2u) {
        result=vec4(-log(max(1.-alpha,1e-5)));
    } else if(settings.x>=3.) {
        ivec2 size=textureSize(scene,0);
        vec3 N=dot(view,normal)<0.?-normal:normal;
        float ior=clamp(glass.x,1.,3.),rough=clamp(glass.y,0.,1.);
        float cosine=clamp(dot(N,normalize(view)),settings.x>=5. ? .0001 : .05,1.);
        bool slab=settings.x==5., exiting=settings.x==6.;
        float ratio=exiting ? ior : 1./ior;
        float sin2=ratio*ratio*(1.-cosine*cosine);
        float ct=sqrt(max(1e-8,1.-sin2));
        float thick=max(0.,glass.z)/(slab ? ct : cosine);
        vec2 offset=vec2(dot(N,pc.right.xyz),-dot(N,pc.vertical.xyz))*(1.-ratio);
        if(settings.x==4.) offset=uv.xy;
        offset*=min(.08,thick/max(z,.1))*vec2(size);
        float spread=min(8.,rough*rough*16.);
        int samples=spread>.5?5:1;
        vec3 refracted=vec3(0.);
        for(int i=0;i<samples;i++) {
            vec2 dir=vec2[5](vec2(0),vec2(1,0),vec2(-1,0),vec2(0,1),vec2(0,-1))[i];
            ivec2 tap=clamp(ivec2(gl_FragCoord.xy+offset+dir*spread),ivec2(0),size-1);
            float test=linearDepth(tap);
            if(test>0. && test<=z) tap=at;
            refracted+=texelFetch(scene,tap,0).rgb;
        }
        refracted/=float(samples);
        float f=(ior-1.)/(ior+1.);
        float F=f*f+(1.-f*f)*pow(1.-cosine,5.);
        vec3 ray=reflect(-normalize(view),N);
        vec3 reflected=mix(vec3(.06,.08,.12),vec3(.9,1.,1.15),.5+.5*ray.y);
#ifdef MEDIUM_ALPHA
        if((grid.flags&64u)!=0u) reflected=specProbe(pc.eye.xyz-view,ray,rough);
        else if((grid.flags&16777216u)!=0u && climate(54).w>0.) reflected=outdoorSpecular(ray,rough);
        refracted=max(vec3(0.),refracted-path.s);
        reflected*=path.t;
#endif
        vec3 tr=pow(clamp(rgb,.0001,1.),vec3(thick/max(.0001,glass.w)));
        if(slab || exiting) {
            // Fresnel at the actual transmitted angle. Zero reference
            // distance means a single interface tint, independent of path.
            vec2 denom=vec2(cosine,ratio*cosine)+vec2(ratio*ct,ct);
            vec2 r=(vec2(cosine,ratio*cosine)-vec2(ratio*ct,ct))/denom;
            F=sin2>=1. ? 1. : .5*dot(r,r);
            vec3 tint=clamp(rgb,0.,1.);
            tr=glass.w==0. ? tint : thick==0. ? vec3(1.) : pow(tint,vec3(thick/glass.w));
            if(exiting) {
                rgb=tr*mix(refracted,reflected,F);
            } else {
                vec3 T=(1.-F)*(1.-F)*tr/max(vec3(1e-8),1.-F*F*tr*tr);
                vec3 R=F+T*tr*F;
                rgb=T*refracted+R*reflected;
            }
        } else rgb=settings.x==4.?refracted:mix(refracted*tr,reflected,F);
#ifdef MEDIUM_ALPHA
        rgb+=path.s;
#endif
        result=vec4(rgb*alpha,alpha);
    } else if(settings.x==2.) result=vec4(mix(vec3(1.),rgb,alpha),0.);
    else result=vec4(rgb*alpha,settings.x==1.?0.:alpha);
}
