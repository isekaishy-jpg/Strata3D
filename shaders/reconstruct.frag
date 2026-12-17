#version 450
// Each destination sample lies on an unjittered display pixel centre.
// Velocity maps raster coordinates between the jittered source grids.
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=1,binding=0) uniform sampler2D motion;
layout(set=2,binding=0) uniform sampler2D history;
layout(set=3,binding=0) uniform sampler2D priorMotion;
layout(push_constant) uniform Config {uvec4 mode;vec4 jitter;} cfg;
layout(location=0) out vec4 result;
float luma(vec3 v){return dot(v,vec3(.2126,.7152,.0722));}
vec3 clipBox(vec3 v,vec3 lo,vec3 hi) {
    vec3 mid=.5*(hi+lo);
    vec3 d=v-mid, scale=abs(d)/max(.5*(hi-lo),vec3(.0001));
    return mid+d/max(1.,max(scale.x,max(scale.y,scale.z)));
}
void main(){
    vec2 outputSize=vec2(textureSize(history,0));
    ivec2 size=ivec2(cfg.mode.yz),edge=size-1;
    vec2 ratio=vec2(size)/outputSize;
    vec2 jitter=.5*cfg.jitter.xy*vec2(size);
    vec2 oldJitter=.5*cfg.jitter.zw*vec2(size);
    vec2 src=gl_FragCoord.xy*ratio+jitter;
    ivec2 at=clamp(ivec2(floor(src)),ivec2(0),edge);
    vec4 c=texelFetch(scene,at,0);
    vec4 v=texelFetch(motion,at,0);
    vec2 diff=src-vec2(at)-.5;
    vec3 lo=c.rgb,hi=c.rgb,mean=vec3(0.),square=mean;
    vec4 sum=vec4(0.);
    float total=0.;
    bool valid=v.z>0. && v.w>0. && c.a>0.;
    float depth=v.w;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++){
        ivec2 p=clamp(at+ivec2(i,j),ivec2(0),edge);
        vec4 s=texelFetch(scene,p,0);
        vec2 d=vec2(i,j)-diff;
        float r=dot(d,d);
        float k=max(0.,1.-r*.58);
        float weight=k*k;
        sum+=vec4(s.rgb,min(1.,s.a))*weight;
        total+=weight;
        lo=min(lo,s.rgb);hi=max(hi,s.rgb);
        mean+=s.rgb;square+=s.rgb*s.rgb;
        if(r<1.35) {
            vec4 n=texelFetch(motion,p,0);
            if(n.w>0. && n.w<depth*.98) {v=n;depth=n.w;}
        }
    }
    mean/=9.;
    vec3 sigma=sqrt(max(vec3(0.),square/9.-mean*mean));
    vec4 sampleNow=sum/max(.00001,total);
    // Unsharp mask limited by both local range and current energy.
    vec3 bound=.14*max(sampleNow.rgb,vec3(.01));
    vec3 current=clamp(sampleNow.rgb+clamp(.23*(sampleNow.rgb-mean),-bound,bound),lo,hi);
    result=vec4(current,c.a>1.?c.a:sampleNow.a);
    // Keep discrete reflection bins out of the coverage filter.
    vec2 speed=v.xy+jitter-oldJitter;
    vec2 prev=gl_FragCoord.xy+speed/ratio;
    vec2 check=vec2(at)+.5+v.xy;
    bool usable=cfg.mode.x!=0u && valid && v.z>0. &&
        all(greaterThanEqual(prev,vec2(.5))) && all(lessThanEqual(prev,outputSize-.5)) &&
        all(greaterThanEqual(check,vec2(0.))) && all(lessThan(check,vec2(size)));
    float trust=0.;
    if(usable) {
        vec4 oldMotion=texelFetch(priorMotion,ivec2(check),0);
        float error=abs(oldMotion.w-v.z)/max(v.z,.35);
        float was=texelFetch(history,ivec2(prev),0).a;
        bool same=c.a<=1. && was<=1.;
        if(c.a>1. && was==c.a) same=true;
        if(error<.018 && same) {
            vec4 last=textureLod(history,prev/outputSize,0.);
            vec3 prior=clipBox(last.rgb,max(lo,mean-1.45*sigma),min(hi,mean+1.45*sigma));
            float change=abs(luma(current-last.rgb))/(.06+max(luma(current),luma(last.rgb)));
            float reactive=smoothstep(.16,.92,change);
            float confidence=1.-smoothstep(.004,.018,error);
            float speedDiff=length(oldMotion.xy-v.xy);
            confidence*=1.-smoothstep(1.6,7.,speedDiff);
            confidence*=1.-abs(min(was,1.)-min(c.a,1.));
            if(c.a>1.) confidence*=.38;
            trust=confidence*mix(.91,.065,reactive)*exp2(-.052*length(speed));
            result.rgb=mix(current,prior,trust);
        }
    }
    if(cfg.mode.w==1u) result=vec4(1.-trust,trust,0.,1.);
    if(cfg.mode.w==2u) result=vec4(.5+speed*.036,valid?1.:0.,1.);
}
