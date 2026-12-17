#version 450
// Separate history for ambient visibility and diffuse bounce. Motion is
// full resolution. Horizon texel i represents full resolution texel i*stride.
layout(set=0,binding=0) uniform sampler2D horizon;
layout(set=1,binding=0) uniform sampler2D motion;
layout(set=2,binding=0) uniform sampler2D history;
layout(set=3,binding=0) uniform sampler2D previousMotion;
layout(push_constant) uniform Config { uint mode;uint width;uint height; } config;
layout(location=0) out vec4 result;
void main() {
    ivec2 at=ivec2(gl_FragCoord.xy);
    vec4 c=texelFetch(horizon,at,0);
    result=c;
    if((config.mode&1u)==0u) return;
    int stride=(config.mode&2u)==0u?1:2;
    ivec2 size=ivec2(config.width,config.height),p=at*stride;
    vec4 v=texelFetch(motion,p,0);
    if(v.z<=0. || v.w<=0.) return;
    vec2 prev=vec2(p)+.5+v.xy;
    if(any(lessThan(prev,vec2(.5))) || any(greaterThan(prev,vec2(size)-.5))) return;
    float depth=texelFetch(previousMotion,ivec2(prev),0).w;
    if(abs(depth-v.z)>max(.003,.01*v.z)) return;
    vec2 uv=(vec2(at)+.5+v.xy/float(stride))/vec2(textureSize(history,0));
    vec4 old=texture(history,min(uv,(ceil(vec2(size)/float(stride))-.5)/vec2(textureSize(history,0))));
    vec4 lo=c,hi=c;
    // Limit the temporal range to the same surface at disocclusions.
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++) {
        ivec2 q=at+ivec2(i,j);
        ivec2 k=q*stride;
        if(any(lessThan(k,ivec2(0))) || any(greaterThanEqual(k,size))) continue;
        if(abs(texelFetch(motion,k,0).w-v.w)>max(.005,.015*v.w)) continue;
        vec4 a=texelFetch(horizon,q,0);
        lo=min(lo,a); hi=max(hi,a);
    }
    float weight=.84*exp2(-.09*length(v.xy)-5.*abs(old.a-c.a));
    float shock=length(old.rgb-c.rgb)/(.1+length(c.rgb));
    result=mix(c,clamp(old,lo,hi),weight*vec4(vec3(1.-smoothstep(.3,1.4,shock)),1.));
}
