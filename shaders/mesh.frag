#version 450
// Real-time approximation of the opaque OpenPBR base. Inputs are linear RGB.
#extension GL_GOOGLE_include_directive : require
#include "surface.glsl"
#include "visibility.glsl"
#include "tide.glsl"
layout(location=0) out vec4 pixel;
vec3 N,V,albedo,f0;
float metal,rough;

vec3 fresnel(vec3 f0, float c) {
    return f0 + (1.-f0)*pow(clamp(1.-c,0.,1.),5.);
}

vec3 evaluateLight(vec3 L, vec3 energy) {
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
    return energy*nl*((1.-metal)*(1.-F)*albedo*diffuse/PI + D*vis*F);
}

void main() {
    Surface surface = readSurface();
    N = surface.normal; V = normalize(view);
    albedo = surface.base;
    bool coast=grid.environment.w>=1.;
    if(coast) {
        vec3 p=camera.eye.xyz-view;
        if((features & UNLIT)!=0u) {
            float time=grid.environment.z;
            vec3 color=(features & NO_BOUNCE)!=0u ? haze(waves(p,V,time,sunLight(p)),length(view)) : daySky(-V,time);
            pixel=vec4(color,1.);
            return;
        }
        sunVisibility=sunLight(p+N*.035);
        vec2 st=p.xz+p.y*vec2(.97,.41);
        float dirt=surfNoise(st*.84)*.12+surfNoise(st*15.)*.055;
        albedo*=.88+dirt;
    }
    metal = surface.metallic;
    rough = surface.roughness;
    float eta = max(weights.w,1.);
    float f = (eta-1.)/(eta+1.);
    f0 = clamp(mix(f*f*spec.rgb*spec.a,albedo,metal),0.,1.);
    uvec4 mask = localMask();
    if ((grid.flags & HEATMAP)!=0u) {
        ivec4 bins = bitCount(mask);
        float heat = float(bins.x+bins.y+bins.z+bins.w)/12.;
        pixel = vec4(mix(vec3(.045,.14,.35),vec3(1.,.33,.035),min(heat,1.)),1.);
        return;
    }
    vec3 radiance = vec3(0.);
    if ((features & UNLIT)!=0u) {
        radiance = albedo;
    } else {
        radiance = directLighting(mask);
        vec3 R = reflect(-V,N);
        vec3 sky = mix(vec3(.025,.033,.06),vec3(.48,.65,.94),smoothstep(-.15,.8,R.y));
        sky += vec3(2.2,1.8,1.4)*smoothstep(.80,.96-rough*.1,dot(R,normalize(vec3(-.75,.6,-.2))))*(1.-rough);
        // A warm strip light reflected from the side of the studio.
        sky += vec3(.95,.52,.21)*smoothstep(.54,.98,R.x)*smoothstep(-.7,.2,-R.y)*(1.-rough);
        vec3 ambient = (1.-metal)*albedo*(.105+.09*N.y)+sky*fresnel(f0,max(dot(N,V),0.))*(1.-rough*.6);
        if(coast) ambient=albedo*vec3(.168,.236,.31)*(.87+.41*N.y)+sky*fresnel(f0,max(dot(N,V),0.))*.36;
        ambient *= grid.environment.x*surface.occlusion;
        if ((grid.flags & INDIRECT)!=0u && (features & NO_BOUNCE)==0u) {
            vec4 gi = gatherLight(N,V);
            radiance += ambient*gi.a+(1.-metal)*albedo*gi.rgb*surface.occlusion;
        } else { radiance += ambient; }
    }
    radiance += surface.emission;
    if(coast) radiance=haze(radiance,length(view));
    pixel = vec4(clamp(radiance,0.,65504.),1.);
}
