#version 450
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=1,binding=0) uniform sampler2D motion;
layout(set=2,binding=0) uniform sampler2D history;
layout(set=3,binding=0) uniform sampler2D priorMotion;
layout(push_constant) uniform Config { uint valid; uint width; uint height; uint reserved; vec4 jitter; } config;
layout(location=0) out vec4 result;
vec3 reflectionBins(float a) {
    uint t=uint(max(a-1.,0.));
    return vec3(t&7u,(t>>3u)&31u,(t>>8u)&7u);
}
void main() {
    ivec2 at=ivec2(gl_FragCoord.xy), size=textureSize(scene,0);
    vec4 c=texelFetch(scene,at,0);
    result=c;
    if((config.valid&1u)==0u||c.a<=0.) return;
    vec4 v=texelFetch(motion,at,0);
#ifdef STABLE
    const bool stable=true;
#else
    const bool stable=false;
#endif
    vec2 delta=stable?.5*(config.jitter.xy-config.jitter.zw)*vec2(size):vec2(0.);
    if(stable && v.z>0.) {
        // Dilate foreground motion, keeping explicit rejections intact.
        for(int i=0;i<4;i++) {
            ivec2 stepDir=ivec2[4](ivec2(1,0),ivec2(0,1),ivec2(-1,0),ivec2(0,-1))[i];
            vec4 nearV=texelFetch(motion,clamp(at+stepDir,ivec2(0),size-1),0);
            if(nearV.w>0. && nearV.w<v.w*.98) {
                // Never import a moving foreground into newly exposed background.
                if(nearV.z<=0. || length(nearV.xy-v.xy)>1.25) return;
                v=nearV;
            }
        }
    }
    vec2 prev=gl_FragCoord.xy+v.xy;
    if(v.z<=0. || any(lessThan(prev,vec2(.5))) || any(greaterThan(prev,vec2(size)-.5))) return;
    vec4 prevMotion=texelFetch(priorMotion,ivec2(prev),0);
    float z=prevMotion.a;
    if(abs(z-v.z)>max(.006,.018*v.z)) return;
    vec4 last=textureLod(history,prev/vec2(size),0.);
    // A valid nearest depth can still be next to a disocclusion. Avoid
    // filtering foreground history into the newly exposed background.
    if(stable) {
        vec4 depths=textureGather(priorMotion,prev/vec2(size),3);
        if(any(greaterThan(abs(depths-v.z),vec4(max(.006,.018*v.z)))))
            last=texelFetch(history,ivec2(prev),0);
    }
    vec3 lo=c.rgb,hi=c.rgb;
    vec3 moment=vec3(0.),second=vec3(0.);
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
        vec3 p=texelFetch(scene,clamp(at+ivec2(i,j),ivec2(0),size-1),0).rgb;
        lo=min(lo,p); if(stable) {moment+=p; second+=p*p;}
        hi=max(hi,p);
    }
    if(stable) {
        vec3 mean=moment/9.;
        vec3 sigma=sqrt(max(second/9.-mean*mean,vec3(0.)));
        lo=max(lo,mean-1.35*sigma); hi=min(hi,mean+1.35*sigma);
    }
    // React to changing emissive surfaces, disocclusions and paint edits.
    vec3 luma=vec3(.2126,.7152,.0722);
    float change=abs(dot(last.rgb-c.rgb,luma))/(.08+max(dot(c.rgb,luma),dot(last.rgb,luma)));
    float reactive=smoothstep(.08,.65,change);
    if(stable) {
        reactive=max(reactive,smoothstep(1.5,8.,length(prevMotion.xy-v.xy)));
        reactive=max(reactive,smoothstep(.005,.018,abs(z-v.z)/max(v.z,.01)));
    }
    float stability=1.-abs(min(c.a,1.)-min(last.a,1.));
    // Metadata is discrete. Never interpolate it across a silhouette.
    float was=texelFetch(history,ivec2(prev),0).a;
    if(c.a>1. || was>1.) {
        if(c.a<=1. || was<=1.) return;
        vec3 now=reflectionBins(c.a),old=reflectionBins(was);
        vec3 delta=abs(now-old);
        if(delta.y>1. || delta.z>1. || delta.x>2.) return;
        // Surface motion is not the velocity of a reflected object.
        stability*=mix(.22,.88,min(now.x,old.x)/7.)*exp(-.38*delta.y-.28*delta.x);
    }
    float trust=mix(.87,.04,reactive)*exp(-.07*length(v.xy+delta))*stability;
    result.rgb=mix(c.rgb,clamp(last.rgb,lo,hi),trust);
}
