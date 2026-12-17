vec2 field(ivec3 p) {
    uvec3 q=uvec3(p)&31u;
    uint index=q.x+32u*(q.y+32u*q.z);
    uint word=grid.masks[mediumBase()+64u+(index>>3u)][(index>>1u)&3u];
    uint pair=word>>(16u*(index&1u));
    return vec2(pair&255u,(pair>>8u)&255u)/255.;
}
vec2 fieldPlane(ivec3 p,vec2 f){
    return mix(mix(field(p),field(p+ivec3(1,0,0)),f.x),
               mix(field(p+ivec3(0,1,0)),field(p+ivec3(1,1,0)),f.x),f.y);
}
vec2 density(vec3 uv){
    vec3 q=fract(uv)*32.-.5;
    ivec3 p=ivec3(floor(q));
    return mix(fieldPlane(p,fract(q.xy)),fieldPlane(p+ivec3(0,0,1),fract(q.xy)),fract(q.z));
}
float mass(vec3 p,vec4 cloud,float period) {
    float h=(p.y-cloud.x)/cloud.y;
    if(h<=0. || h>=1. || cloud.z<=0.) return 0.;
    vec2 a=density(p/period);
    float band=smoothstep(0.,.15,h)*(1.-smoothstep(.42,1.,h));
    float d=clamp((a.x+cloud.z-1.)*2.8,0.,1.)*band;
    if(d<=0.) return 0.;
    float erosion=density(p*(2.75/period)).y;
    return cloud.w*max(0.,d-.28*erosion*(1.-d));
}
float phase(float g,float mu){
    float q=max(1e-5,1.+g*g-2.*g*clamp(mu,-1.,1.));
    return (1.-g*g)/ (12.56637061436*q*sqrt(q));
}
