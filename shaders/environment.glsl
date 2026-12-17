#include "lighting/reflection.glsl"
// Single scattering, km. Integrate optical depth along the view and a
// secondary path to the sun. A spherical Earth occludes the light at dusk.
float atmosphereExit(vec3 p,vec3 d) {
    float b=dot(p,d);
    return -b+sqrt(max(0.,b*b+6471.*6471.-dot(p,p)));
}
vec2 airDensity(vec3 p) { return exp(-max(0.,length(p)-6371.)/vec2(8.,1.2)); }
// Interpolate log depth so thin high-altitude aerosol stays thin.
vec2 columnDepth(vec3 p,vec3 sun) {
    vec2 coord=sqrt(max(vec2(0.),vec2(dot(normalize(p),sun)*49.,(length(p)-6371.)*.125)));
    coord=min(coord,vec2(7.,3.));
    ivec2 cell=min(ivec2(coord),ivec2(6,2));
    int i=cell.x+8*cell.y;
    vec2 f=coord-vec2(cell);
    vec2 a=mix(climate(i).xy,climate(i+1).xy,f.x);
    vec2 b=mix(climate(i+8).xy,climate(i+9).xy,f.x);
    f.y=(coord.y*coord.y-float(cell.y*cell.y))/float(2*cell.y+1);
    return exp2(mix(log2(max(a,vec2(1e-36))),log2(max(b,vec2(1e-36))),f.y));
}
vec3 atmosphere(vec3 origin,vec3 d) {
    vec3 sun=solarDirection();
    vec3 start=vec3(0.,6371.002+max(0.,origin.y)*.001,0.);
    vec3 ray=normalize(vec3(d.x,max(.001,d.y),d.z));
    float stepLen=atmosphereExit(start,ray)/12.;
    const vec3 beta=vec3(.0058,.0135,.0331);
    float aerosol=outdoors()?max(0.,climate(41).w):.004;
    vec2 od=vec2(0.);
    vec3 scatter=vec3(0.);
    float mu=dot(sun,ray), g=.76;
    float pr=3.*(1.+mu*mu)/(16.*PI);
    float pm=(1.-g*g)/(4.*PI*pow(1.+g*g-2.*g*mu,1.5));
    // Reuse the sky integral near sea level. Retain the altitude-aware
    // spherical march in flight and at the solar terminator.
    float cache=outdoors() && climate(54).w>0. ?
        (1.-smoothstep(90.,270.,origin.y))*smoothstep(.015,.095,sun.y) : 0.;
    if(cache<1.) for(int i=0;i<12;i++) {
        vec3 p=start+ray*(float(i)+.5)*stepLen;
        vec2 local=airDensity(p)*stepLen;
        vec2 path=od+.5*local;
        od+=local;
        float closest=min(0.,dot(p,sun));
        if(length(p-sun*closest)<6371.) continue;
        if(outdoors() && closest==0.) path+=columnDepth(p,sun);
        else {
        float ds=atmosphereExit(p,sun)/5.;
        for(int j=0;j<5;++j) path+=airDensity(p+sun*(float(j)+.5)*ds)*ds;
        }
        scatter+=exp(-beta*path.x-aerosol*1.1*path.y)*(pr*beta*local.x+pm*aerosol*local.y);
    }
    if(cache>0.) {
        scatter=mix(scatter,groundSky(ray.y,mu,0.)/17.,cache);
        od=mix(od,vec2(8.,1.2)/max(.038,ray.y),cache);
    }
    vec3 sky=scatter*(17.*skyStrength())+smoothstep(.99991,.99999,mu)*exp(-beta*od.x-aerosol*od.y)*25.;
    if(outdoors() && abs(d.y)>.01
#ifdef MEDIUM_FRAGMENT
       && !(hasMedium() && mediumRow(9u).y>0. && all(equal(origin,camera.eye.xyz)))
#endif
       ) {
        float footprint=.00063*abs(climate(40).z-origin.y)*camera.eye.w/max(.0001,d.y*d.y);
        float cover=clouds(origin,d,footprint,climate(43).x>.5?6:4);
        cover+=upperCloud(origin,d,footprint)*(1.-cover);
        sky=mix(sky,sky*.38+vec3(1.,.94,.84)*(.04+max(0.,sun.y)*1.5)*(.9-cover*.35),cover);
    } else if(!outdoors() && d.y>.01) {
        vec2 pos=(origin.xz+d.xz*((1800.-origin.y)/d.y)+vec2(12.,4.)*grid.environment.z)*.00063;
        float density=0.,amp=.52;
        float footprint=.00063*abs(1800.-origin.y)*camera.eye.w/max(.0001,d.y*d.y);
        for(int i=0;i<5;i++) {
            density+=amp*mix(surfNoise(pos),.5,smoothstep(.25,1.,footprint));
            pos=pos*2.07+5.31; amp*=.5; footprint*=2.07;
        }
        float cover=smoothstep(.49,.69,density)*smoothstep(.01,.12,d.y);
        sky=mix(sky,sky*.38+vec3(1.,.94,.84)*(.18+max(0.,sun.y)*1.5)*(.9-density*.42),cover);
    }
    if(outdoors() && sun.y<.115) {
        float night=1.-smoothstep(-.15,.115,sun.y);
        sky+=night*mix(vec3(.028,.058,.13),vec3(.003,.009,.035),smoothstep(.0,.6,d.y));
    }
    return mix(vec3(.033,.05,.067),sky,smoothstep(-.11,.018,d.y));
}

// Continue the finite wave grid analytically on the sky dome. Intersect
// sea level in world space and share this function across both draws so
// the boundary cannot depend on the grid footprint or camera rotation.
// Detail bands (F8), the same as waves.detail: wave number, deep-water frequency, the fan's
// rotation from the wind (cos, sin) and phase. Keep in step with waves.detail.
const float BAND_K[8]=float[8](5.2359878,3.6500364,2.5444608,1.7737579,1.2364965,0.8619686,0.6008832,0.4188790);
const float BAND_OMEGA[8]=float[8](7.1669408,5.9838831,4.9961145,4.1713984,3.4828194,2.9079052,2.4278929,2.0271170);
const float BAND_COS[8]=float[8](0.3623578,0.9664735,0.8638849,0.8036555,0.9990064,0.8398649,0.9689508,0.9849413);
const float BAND_SIN[8]=float[8](-0.9320391,0.2567662,-0.5036893,0.5950947,-0.0445677,-0.5427955,0.2472535,-0.1728890);
const float BAND_PHASE[8]=float[8](0.0000000,4.7430363,3.2028872,1.6627382,0.1225891,4.8656254,3.3254763,1.7853273);
vec3 distantSea(vec3 d,float height) {
    float t=min(8000.,height/max(.00001,-d.y));
    vec3 r=vec3(d.x,-d.y,d.z);
    float f=.021+.979*pow(clamp(1.+d.y,0.,1.),5.);
    vec3 reflected=atmosphere(camera.eye.xyz+vec3(0.,-height,0.),r);
    vec3 sea=aerial(mix(deepLight()*.49,reflected,f),d*t);
    if(t>3500.) {
        vec3 horizon=skyPath(atmosphere(camera.eye.xyz,d));
        sea=mix(sea,horizon,smoothstep(3500.,8000.,t));
    }
    return sea;
}
vec3 visibleSky(vec3 d) {
    if(outdoors() && climate(43).y>.5) {
        float h=camera.eye.y-climate(42).w;
        // Below the waterline a ray that misses the finite seabed and
        // wave grid has an optically deep water path, never dry sky.
        if(belowSea()) return deepLight();
        if(d.y<0. && h>0. && h> -d.y*140.) return distantSea(d,h);
    }
    return skyPath(atmosphere(camera.eye.xyz,d));
}

// Traverse 4x4 and 2x2 minimum-depth cells. Use only on a forward read
// of a finished radiance image. Confidence declines at edges and at grazing
// intersections, keeping offscreen and excessively rough energy in the probe.
#ifndef HYBRID
#include "lighting/trace.glsl"
// Short first-sun occlusion ray. Never samples the current attachment.
float contactVisibility(vec3 N,vec3 L) {
    if(dot(N,L)<=0.) return 1.;
    float start=max(.006,length(view)*.0015);
    vec3 origin=-view+N*start;
    for(int i=1;i<=8;++i) {
        vec3 pt=origin+L*(float(i)*max(start,.021));
        float z=dot(pt,camera.forward.xyz);
        if(z<=camera.forward.w) break;
        vec2 uv=.5+.5*vec2(dot(pt,camera.right.xyz)*camera.right.w,dot(pt,camera.vertical.xyz)*camera.vertical.w)/z;
        if((grid.flags&256u)!=0u) uv+=.5*grid.jitter.xy;
        if(any(lessThan(uv,vec2(0.)))||any(greaterThanEqual(uv,vec2(1.)))) break;
        ivec2 at=ivec2(grid.viewport.xy)+ivec2(uv*vec2(grid.viewport.zw));
        float depth=texelFetch(incident,at,0).a;
        float gap=z-depth;
        if(depth>0. && gap>start && gap<max(.075,start*3.)) {
            return mix(.35,1.,float(i-1)/8.);
        }
    }
    return 1.;
}
vec4 reflectionResult(vec3 colour) {
    if((grid.flags&536870912u)!=0u) return vec4(reflectionInfo,1.);
    float tag=1.;
    if((grid.flags&268435456u)!=0u && reflectionInfo.x>0.) {
        // 3 bits confidence, 5 log distance, 3 roughness. FP16 stores all
        // these integers exactly. The composite restores coverage before
        // transparency, scaling or grading. Never tag multisample colour.
        uvec3 bins=uvec3(round(clamp(reflectionInfo,0.,1.)*vec3(7.,31.,7.)));
        tag=1.+float(bins.x+8u*bins.y+256u*bins.z);
    }
    return vec4(colour,tag);
}
#endif
#include "ocean.glsl"
// Trace the reflected ray against positive linear view depth. The opaque
// prepass excludes water. Offscreen rays fall back to probe or atmosphere.
vec3 waterLight(vec3 p,vec3 V) {
    float t=grid.environment.z;
    vec2 a=vec2(.83,.56), b=vec2(-.42,.91);
    vec2 slope=.105*a*cos(dot(a,p.xz)*1.1-t*1.8)+.065*b*cos(dot(b,p.xz)*2.84-t*2.9);
    slope+=.027*vec2(sin(p.x*8.+t),cos(p.z*6.+t));
    vec3 N=normalize(vec3(-slope.x,1.,-slope.y));
    float compression=0.;
    if(outdoors()) {
        // Evaluate the same Gerstner train in its rest coordinates. The
        // coarse horizon triangles undersample the shorter waves. Filter
        // each octave across the projected footprint at grazing incidence.
        vec3 dx=vec3(1,0,0),dz=vec3(0,0,1);
        float footprint=length(view)*camera.eye.w/max(.045,abs(V.y));
        vec2 base=uv;
        if(climate(43).x>.5 && footprint<.35) {
            // Refine the interpolated inverse Gerstner map on coarse triangles.
            vec2 displaced=base;
            for(int i=0;i<4;i++) {
                vec4 w=climate(32+i);
                displaced+=w.xy*climate(36+i).y*cos(dot(base,w.xy)*w.z-w.w*t);
            }
            base+=p.xz-displaced;
        }
        // Slope variance of what the footprint filters out, (a k)^2 / 2 per wave (F8): it becomes
        // roughness, so the distant surface keeps its sheen instead of turning into a mirror.
        float unresolved=0.;
        for(int i=0;i<4;i++) {
            vec4 w=climate(32+i);
            vec2 amp=climate(36+i).xy;
            float phase=dot(base,w.xy)*w.z-w.w*t;
            vec3 h=vec3(-w.x*amp.y*sin(phase),amp.x*cos(phase),-w.y*amp.y*sin(phase));
            float keep=1.-smoothstep(.65,3.14,w.z*footprint);
            unresolved+=.5*amp.x*amp.x*w.z*w.z*(1.-keep*keep);
            h*=w.z*keep;
            dx+=h*w.x; dz+=h*w.y;
        }
        // Detail bands (F8): height-only waves between the trains and the near ripples, so the
        // surface does not read as a few repeating stripes; each fades with the footprint.
        // Eight bands from constant tables and one row (wind direction, steepness): one buffer
        // read instead of one per band.
        vec4 fan=climate(162);
        if(fan.z>0.) for(int i=0;i<8;i++) {
            float k=BAND_K[i];
            float keep=1.-smoothstep(.65,3.14,k*footprint);
            unresolved+=.5*fan.z*fan.z*(1.-keep*keep);
            if(keep<=0.) continue;
            vec2 kv=k*vec2(BAND_COS[i]*fan.x-BAND_SIN[i]*fan.y,BAND_SIN[i]*fan.x+BAND_COS[i]*fan.y);
            // Amplitude steepness/k: the slope a k cos is steepness × cos.
            float c=fan.z*keep*cos(dot(base,kv)-BAND_OMEGA[i]*t+BAND_PHASE[i]);
            dx.y+=c*kv.x/k; dz.y+=c*kv.y/k;
        }
        N=normalize(cross(dz,dx));
        compression=crestFoam(dx.x*dz.z-dx.z*dz.x);
        if(climate(52).w>.5) return vec3(.5+.5*N.x,.5+.5*N.z,2.+p.y-climate(42).w);
        return coastalWater(p,V,N,compression,base,footprint,unresolved);
    }
    vec3 R=reflect(-V,N);
    vec4 shore=(grid.flags&128u)!=0u?texelFetch(incident,ivec2(gl_FragCoord.xy),0):vec4(0.);
    // The opaque sample at this pixel already lost the reverse-Z test
    // against water. Its linear depth is FP16, so at the contact it may
    // round toward the eye. Preserve zero thickness instead of cutting
    // single-pixel holes in foam and transmission at the waterline.
    float waterZ=1./gl_FragCoord.w;
    float gap=max(0.,shore.w-waterZ);
    // Allow a full ulp for devices truncating the attachment write.
    bool behind=shore.w>0. && shore.w>=waterZ*(1.-.001);
    float shallow=behind?1.-smoothstep(.02,1.15,gap*max(.05,abs(V.y))):0.;
    vec4 mirror=vec4(0.);
    if((grid.flags&4194304u)!=0u) {
        // The capture lies on the mean plane. Project the world-space
        // reflection perturbation along both screen axes, with a bounded
        // excursion near a silhouette. A horizontal-only offset collapses
        // to a thin line along the horizon at glancing angles.
        vec3 calm=reflect(-V,vec3(0,1,0));
        vec3 warp=(R-calm)*min(.85,.085*length(view));
        mirror=planar(p+warp,0.);
    }
    vec3 reflected=mirror.rgb;
    if(mirror.a<1.) {
        // A below-horizon ray from the dry side hits another wave.
        // Approximate the secondary reflection with the sky above that
        // horizon. Sampling the dark underside creates black crest lines.
        bool top=outdoors() && camera.eye.y>=climate(52).x;
        vec3 lookup=top ? normalize(vec3(R.x,sqrt(R.y*R.y+.0004),R.z)) : R;
        float attenuation=top ? 1.-.24*smoothstep(.0,.25,-R.y) : 1.;
        vec3 fallback=(grid.flags&64u)!=0u ? specProbe(p,R,.11) : attenuation*atmosphere(p,lookup);
        reflected=mix(fallback,reflected,mirror.a);
    }
#ifndef HYBRID
    if((grid.flags&2097152u)!=0u) reflected=reflectionTrace(reflected,N,R,.11);
    else
#endif
    if(!outdoors() && (grid.flags&128u)!=0u) {
        float distance=.12;
        for(int i=0;i<36;++i) {
            vec3 q=-view+N*.035+R*distance;
            float z=dot(q,camera.forward.xyz);
            if(z<camera.forward.w) break;
            vec2 uv=.5+.5*vec2(dot(q,camera.right.xyz)*camera.right.w,dot(q,camera.vertical.xyz)*camera.vertical.w)/z;
            if((grid.flags&256u)!=0u) uv+=.5*grid.jitter.xy;
            if(any(lessThan(uv,vec2(0.)))||any(greaterThanEqual(uv,vec2(1.)))) break;
            vec4 hit=texelFetch(incident,ivec2(grid.viewport.xy)+ivec2(uv*vec2(grid.viewport.zw)),0);
            if(hit.a>0. && z>=hit.a && z-hit.a<.12+.18*distance) {
                vec2 edge=min(uv,1.-uv);
                float confidence=1.-smoothstep(.025,.12+.18*distance,z-hit.a);
                reflected=mix(reflected,hit.rgb,confidence*smoothstep(0.,.075,min(edge.x,edge.y)));
                break;
            }
            distance=distance*1.14+.08;
        }
    }
    float F=.0204+.9796*pow(1.-clamp(dot(N,V),0.,1.),5.);
    vec3 sun=solarDirection();
    float spread=clamp(length(view)*camera.eye.w,0.,1.);
    float exponent=320./(1.+6.*spread*spread);
    float direct=grid.distant>0u?occluderVisibility(0,sun):1.;
    float glint=pow(clamp(dot(R,sun),0.,1.),exponent)*(exponent/320.)*direct;
    if(outdoors() && sun.y>.01) {
        float transmittance=1.-clamp(climate(41).z,0.,1.)*cloudShadow(p,sun);
        glint*=transmittance;
        direct*=transmittance;
    }
    float foam=0.;
    vec3 body=mix(vec3(.006,.104,.136),shore.rgb*vec3(.36,.75,.68),shallow*.64);
    foam=shallow*shallow*smoothstep(.43,.7,surfNoise(p.xz*1.8+t*.17));
    return mix(mix(body,reflected,F),vec3(.66,.79,.8),foam*.68)+vec3(3.4,2.9,2.1)*glint;
}
