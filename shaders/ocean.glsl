#include "froth.glsl"
#ifdef OCEAN_SPECIALIST
layout(set=0,binding=8) uniform sampler2D seaDirect;
layout(set=0,binding=9) uniform sampler2D seaAmbient;
layout(set=0,binding=10) uniform sampler2D seaResponse;
layout(set=0,binding=3) uniform sampler2D seaIndirect;
#endif
// Resolve a single refracted hit in linear space before either medium.
// Forward-only views have no MRTs and retain the diffuse approximation.
vec3 throughSurface(ivec2 hit,vec3 skyFilter) {
#ifdef OCEAN_SPECIALIST
    if(climate(53).z>.5) {
        vec4 gi=vec4(0,0,0,1);
        if((grid.flags&INDIRECT)!=0u) {
            ivec2 k=(grid.flags&512u)!=0u ? hit/2 : hit;
            // Avoid bleeding visibility from the neighbouring surface
            // when a half-size sample straddles an opaque silhouette.
            float z=texelFetch(incident,hit,0).a;
            float anchor=(grid.flags&512u)!=0u?texelFetch(incident,k*2,0).a:z;
            if(abs(anchor-z)<max(.018,.03*z)) gi=texelFetch(seaIndirect,k,0);
        }
        vec3 sky=texelFetch(seaAmbient,hit,0).rgb*gi.a*skyFilter;
        return texelFetch(seaDirect,hit,0).rgb+sky+texelFetch(seaResponse,hit,0).rgb*gi.rgb;
    }
#endif
    return texelFetch(incident,hit,0).rgb;
}

float waterFresnel(float c,float eta) {
    float k=1.-eta*eta*(1.-c*c);
    if(k<=0.) return 1.;
    float ct=sqrt(k);
    vec2 a=vec2(eta*c,c),b=vec2(ct,eta*ct);
    vec2 f=(a-b)/max(vec2(1e-5),a+b);
    return .5*dot(f,f);
}

// A bounded near-shore trace against the current opaque frame. Projection
// follows the ray in view space, including the viewport origin and jitter
// already present in gl_FragCoord. Misses return no weight, never black.
vec4 shoreTrace(vec3 R,float z,float rough) {
    float dz=dot(R,camera.forward.xyz);
    vec2 slope=vec2(dot(R,camera.right.xyz)*camera.right.w,dot(R,camera.vertical.xyz)*camera.vertical.w);
    vec2 size=vec2(grid.viewport.zw),base=vec2(grid.viewport.xy);
    vec2 start=(gl_FragCoord.xy-base)/size;
    vec2 delta=.5*slope-(start-.5)*dz;
    // Clip once. Starting from a visible point, every projection through
    // the clipped end is in bounds. Avoid serial ray-dependent UV checks.
    vec2 rate=delta*size;
    vec2 extent=mix(-start,1.-start,greaterThanEqual(delta,vec2(0.)));
    vec2 exitT=z/max(vec2(1e-6),abs(delta)/max(abs(extent),vec2(1e-6))-dz);
    float limit=min(12.,min(exitT.x,exitT.y));
    if(dz<0.) limit=min(limit,(z-camera.forward.w)/(-dz));
    float t=max(.115,z*.016),lo=0.;
    bool bracket=false;
    vec2 uv=start;
    ivec2 hit=ivec2(0);
    float gap=0.,front=0.;
    for(int i=0;i<8 && t<limit;i++) {
        float rayZ=z+t*dz;
        hit=ivec2(gl_FragCoord.xy+rate*(t/rayZ));
        float scene=texelFetch(incident,hit,0).w;
        gap=rayZ-scene;
        if(scene>0. && gap>=0.) {bracket=true;break;}
        front=scene>0.?-gap/scene:0.;
        lo=t;
        t=t*1.74+.060;
    }
    if(!bracket) return vec4(0.);
    // On a plane rayZ / sampledZ - 1 is linear in world-ray distance.
    // Interpolate its zero inside the bracket to avoid confidence bands
    // on oblique walls. Bisect when the front sample was empty.
    for(int i=0;i<2;i++) {
        float back=gap/max(.0001,z+dz*t-gap);
        float a=front>0.?front/max(.00001,front+back):.5;
        float m=mix(lo,t,clamp(a,.045,.955)),zMid=z+dz*m;
        ivec2 h=ivec2(gl_FragCoord.xy+rate*(m/zMid));
        float s=texelFetch(incident,h,0).w;
        float error=zMid-s;
        if(s>0. && abs(error)<.009+.002*z) {
            t=m;hit=h;gap=abs(error);break;
        }
        if(s>0. && error>=0.) {t=m;hit=h;gap=error;}
        else {lo=m;front=s>0.?-error/s:0.;}
    }
    uv=start+delta*(t/(z+dz*t));
    vec2 edge=min(uv,1.-uv);
    float tol=.046+.018*z+.16*t;
    float w=(1.-smoothstep(.4*tol,tol,gap))*smoothstep(.0,.06,min(edge.x,edge.y));
    w*=smoothstep(.028,.13,t)*(1.-smoothstep(5.,12.,t))*(1.-smoothstep(11.,26.,z));
    return vec4(throughSurface(hit,vec3(1.)),w*(1.-rough*.42));
}

// Project the refracted segment in the actual camera basis. Never pull
// foreground silhouettes across the interface or smear the viewport edge.
bool projectHit(vec3 ray,float z,inout float path,out ivec2 hit,out float trust) {
    trust=0.;
    float dz=dot(ray,camera.forward.xyz);
    if(dz<.06) return false;
    float t=min(path,16.);
    vec3 q=-view+ray*t;
    vec2 uv=.5+.5*vec2(dot(q,camera.right.xyz)*camera.right.w,dot(q,camera.vertical.xyz)*camera.vertical.w)/(z+dz*t);
    if((grid.flags&256u)!=0u) uv+=.5*grid.jitter.xy;
    if(any(lessThan(uv,vec2(0)))||any(greaterThanEqual(uv,vec2(1)))) return false;
    hit=ivec2(grid.viewport.xy)+ivec2(uv*vec2(grid.viewport.zw));
    float segment=(texelFetch(incident,hit,0).w-z)/dz;
    if(segment<.002 || abs(segment-path)>.17+.56*path) return false;
    vec2 edge=min(uv,1.-uv);
    trust=(1.-smoothstep(.12,.98,abs(segment-path)/(.17+.56*path)))*
        smoothstep(0.,.035,min(edge.x,edge.y))*smoothstep(.002,.08,segment);
    path=segment;
    return true;
}

vec3 coastalWater(vec3 p,vec3 V,vec3 N,float compression,vec2 rest,float footprint,float unresolved) {
    float time=grid.environment.z;
    bool wet=belowSea();
    vec2 wind=climate(40).xy;
    float speed=length(wind);
    float chop=smoothstep(0.,13.,speed);
    float groups=1.-smoothstep(.060,.31,footprint);
    float ripple=1.-smoothstep(.011,.062,footprint);
    // Use the continuous water coordinates, independent of the moving foam
    // window. Keep the finest scale out of the foam transport coordinates.
    vec2 slope=vec2(0.);
    if(groups>0. && climate(53).y>0.) {
        int tile=foamBase(2+int(climate(53).w));
        vec2 q=rest+.34*N.xz;
        vec2 longSlope=unpackSlope(foamLinear(tile,q*(256./ripplePeriods.x)-.5).rg);
        slope=groups*longSlope;
        if(ripple>0.) {
            vec2 capillary=unpackSlope(foamLinear(tile,(q+.064*longSlope)*(256./ripplePeriods.y)-.5).ba);
            slope+=ripple*capillary;
        }
    }
    vec2 local=p.xz*cellsPerMeter-foamOrigin(camera.eye.xz)-.5;
    float fade=1.-smoothstep(107.,126.,max(abs(local.x-127.5),abs(local.y-127.5)));
    int bank=foamBase(int(climate(53).w));
    float field=0.;
    if(fade>0. && climate(53).y>0.) {
        vec4 state=foamLinear(bank,local);
        field=fade*state.r;
        N.xz+=fade*(state.gb-vec2(128./255.));
    }
    vec2 foamNormal=N.xz;
    // Continuous roughness absorbs unresolved slope energy at grazing angles.
    N.xz-=slope*sqrt(chop)*(1.-.75*field);
    N=normalize(N);
    if(wet) N=-N;
    if(dot(N,V)<0.) N=normalize(N-2.*dot(N,V)*V);
    float nv=clamp(dot(N,V),0.,1.);
    float ior=max(1.001,climate(37).w);
    float eta=wet?ior:1./ior;
    float F=waterFresnel(nv,eta);
    vec3 R=reflect(-V,N),T=refract(-V,N,eta);
    float z=1./gl_FragCoord.w;
    ivec2 at=ivec2(gl_FragCoord.xy);
    bool depth=(grid.flags&128u)!=0u;
    float opaque=depth?texelFetch(incident,at,0).w:0.;
    bool behind=opaque>0. && opaque>=z*.999;
    float path=behind?max(0.,opaque-z)*length(view)/z:100.;
    float contact=1.-smoothstep(.002,.105,path*max(.45,abs(V.y)));
    float rough=sqrt(.014+chop*(.012+.029*(1.-ripple)+.047*(1.-groups))+2.*unresolved);
    vec3 sun=solarDirection();
    float vis=grid.distant>0u && sun.y>0. && (!wet || F<1. || contact>0. || field>0.)?occluderVisibility(0,sun):0.;
    if(vis>0.) vis*=1.-clamp(climate(41).z,0.,1.)*cloudShadow(p,sun);
    vec3 deep=deepLight()*(wet?.75:.48+.52*vis);
    // The source term weakens with depth as well as distance to the eye.
    // Integrate exp(-sigma*s) * exp(-1.32*sigma*down*s) along the
    // refracted ray. The same limit covers a miss or an infinite bottom.
    float falloff=1.+1.32*clamp(-T.y,0.,1.);
    vec3 column=deep/falloff;
    vec3 transmitted=wet?deep:column;
    bool valid=false;
    if(F<1.) {
        if(wet) transmitted=outdoorSpecular(vec3(T.x,abs(T.y),T.z),rough);
        if(behind && (wet || path<30.)) {
            ivec2 hit;
            float trust,straight=path;
            valid=projectHit(T,z,path,hit,trust);
            // Filter only ambient skylight on the incoming leg. Direct
            // sunlight was already attenuated in prepareSun. Share one
            // receiver depth between the two estimates of the same hit.
            path=mix(straight,path,trust);
            float h=max(0.,climate(42).w-p.y+path*mix(V.y,-T.y,trust));
            vec3 skylight=wet?vec3(1.):exp(-1.32*extinction()*h);
            vec3 c=throughSurface(valid?hit:at,skylight);
            if(valid && trust<1.) c=mix(throughSurface(at,skylight),c,trust);
            if(wet) transmitted=c;
            else {
                vec3 tr=exp(-extinction()*path);
                vec3 scatter=column*(1.-exp(-extinction()*(falloff*path)));
                transmitted=mix(c*tr+scatter,column,smoothstep(23.,30.,straight));
            }
        }
    }
    vec3 reflected=deep;
    float confidence=0.;
    if(!wet) {
        vec4 mirror=vec4(0.);
        if((grid.flags&4194304u)!=0u) {
            vec3 calm=reflect(-V,vec3(0,1,0));
            mirror=planar(p+(R-calm)*min(1.2,.13*length(view)),1.-groups);
        }
        else if(depth && climate(43).y>1.5 && R.y>.005 && z<26. && F>.043) {
            mirror=shoreTrace(R,z,rough);
            mirror.a*=smoothstep(.005,.065,R.y)*smoothstep(.043,.10,F);
        }
        confidence=mirror.a;
        reflected=mirror.rgb;
        if(confidence<1.) {
            vec3 lookup=vec3(R.x,abs(R.y),R.z);
            vec3 env=(grid.flags&64u)!=0u ? specProbe(p,R,rough) : outdoorSpecular(lookup,rough);
            reflected=mix(env,reflected,confidence);
        }
#ifndef HYBRID
        if((grid.flags&2097152u)!=0u) reflected=reflectionTrace(reflected,N,R,rough);
#endif
    } else if(depth && R.y<0.) {
        // The underside reflects the submerged scene at grazing angles.
        // Bracket along the reflected ray, then refine at the hit depth.
        reflected=deep*mix(.33,.9,clamp(1.+R.y,0.,1.));
        float dz=dot(R,camera.forward.xyz);
        float meters=.38;
        for(int i=0;i<6;i++) {
            vec3 q=-view+R*meters;
            float eyeZ=z+meters*dz;
            if(eyeZ<=camera.forward.w) break;
            vec2 uv=.5+.5*vec2(dot(q,camera.right.xyz)*camera.right.w,dot(q,camera.vertical.xyz)*camera.vertical.w)/eyeZ;
            if((grid.flags&256u)!=0u) uv+=.5*grid.jitter.xy;
            if(any(lessThan(uv,vec2(0)))||any(greaterThanEqual(uv,vec2(1)))) break;
            ivec2 hit=ivec2(grid.viewport.xy)+ivec2(uv*vec2(grid.viewport.zw));
            float scene=texelFetch(incident,hit,0).w;
            if(scene>z && eyeZ>=scene && eyeZ-scene<.12+.51*meters) {
                float distanceToHit=(scene-z)/max(.001,dz);
                ivec2 refined;
                float trust;
                if(!projectHit(R,z,distanceToHit,refined,trust)) break;
                hit=refined;
                vec2 edge=min(uv,1.-uv);
                float residual=abs(z+distanceToHit*dz-scene)/max(.1,distanceToHit);
                float fadeHit=smoothstep(.01,.12,min(edge.x,edge.y))*(1.-smoothstep(.02,.25,residual));
                float h=max(0.,climate(42).w-p.y-R.y*distanceToHit);
                vec3 bottom=throughSurface(hit,exp(-1.32*extinction()*h));
                reflected=mix(reflected,waterPath(bottom,distanceToHit,deep),fadeHit*trust);
                break;
            }
            meters=meters*1.84+.09;
        }
    }
    vec3 result=mix(transmitted,reflected,F);
    float nl=dot(N,sun);
    if(!wet && nl>0. && vis>0.) {
        vec3 H=normalize(V+sun);
        float nh=clamp(dot(N,H),0.,1.);
        float a2=rough*rough*rough*rough;
        float d=1.+nh*nh*(a2-1.);
        float smith=.5/max(.00001,nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2));
        result+=grid.lights[0].rgb.xyz*(vis*nl*smith*waterFresnel(max(0.,dot(V,H)),1./ior)*a2/(3.141593*d*d));
    }

    // Preserve sheet coverage when bubbles are subpixel. Modulate the
    // perimeter more than the core and let turbulent gaps open as it drains.
    float amount=max(field,max(contact*.77,compression*.78));
    float foam=0.;
    if(amount>.035) {
        vec2 q=rest+.22*foamNormal-time*wind*.011;
        float eddy=surfNoise(q*3.3);
        q+=.055*vec2(eddy,surfNoise(q*5.2+7.));
        float breakup=mix(eddy,surfNoise(q*11.3),.42);
        breakup=mix(breakup,.5,smoothstep(.035,.18,footprint));
        float cover=smoothstep(.095,.84,amount+.74*(breakup-.5));
        float dense=smoothstep(.55,.98,amount+.41*(breakup-.5));
        // Coverage is a perforated sheet. As froth thins, break it into
        // disconnected flecks. Integrate fine bubbles before the large holes.
        float cells=.53;
        if(climate(53).y>0. && footprint<.12) {
            float pools=foamLinear(bank,q*148.).a;
            float fine=foamLinear(bank,mat2(317.,186.,-186.,317.)*q+.19*time).a;
            fine=mix(fine,.53,smoothstep(.003,.039,footprint));
            float flakes=smoothstep(.12,.87,pools*.74+fine*.52+.33*(breakup-.5));
            cells=mix(flakes,.53,smoothstep(.009,.12,footprint));
        }
        foam=cover*mix(.07+.93*cells,.91,dense*.72);
        vec3 irradiance=outdoorDiffuse(vec3(0,1,0));
        if(grid.distant>0u) irradiance+=grid.lights[0].rgb.xyz*(vis*max(0.,sun.y)*.31831);
        vec3 froth=vec3(.74,.86,.85)*irradiance*(wet?.34:1.)*(.79+.21*cells);
        result=mix(result,froth,foam);
    }
    int debug=int(climate(43).w);
    if(debug==1) return vec3(foam,field,contact);
    if(debug==2) return vec3(path*.06,float(valid),F);
    if(debug==3) return vec3(confidence,rough,float(wet));
    if(debug==4) return transmitted;
    if(debug==5) return reflected;
    vec3 surface=aerial(result,-view);
    if(!wet && length(view.xz)>180.) surface=mix(surface,visibleSky(-V),smoothstep(180.,310.,length(view.xz)));
    return surface;
}
