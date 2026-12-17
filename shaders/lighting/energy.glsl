// kit.openpbr.energy v1. The first 1024 vec4s are GGX moments, the next
// 1024 are inverse LTC parameters. Both pages are immutable per view.
bool multipleEnabled() {return (grid.optics.y & 1u)!=0u;}
vec4 ggxRow(uint i) {return uintBitsToFloat(grid.masks[grid.optics.x+i]);}
vec2 ggxCoords(float mu,float rough) {
    float angle=acos(clamp(mu,.0001,1.));
    return 31.*vec2(1.-sqrt(max(0.,1.-angle*.63661977237)),clamp((rough-.055)/.945,0.,1.));
}
vec4 ggxSample(vec2 uv,uint offset,float mu) {
    uvec2 cell=min(uvec2(uv),uvec2(30));
    vec2 t=clamp(uv-vec2(cell),0.,1.);
    uint i=offset+cell.x+32u*cell.y;
    vec4 a=ggxRow(i),b=ggxRow(i+1u);
    if(offset==0u) t.x=clamp((a.w-mu)/(a.w-b.w),0.,1.);
    return mix(mix(a,b,t.x),mix(ggxRow(i+32u),ggxRow(i+33u),t.x),t.y);
}
vec3 ggxMoments(float mu,float rough) {return ggxSample(ggxCoords(mu,rough),0u,mu).xyz;}
vec3 ggxMissing(vec3 f0,vec3 row) {
    vec3 f=(1.+20.*clamp(f0,0.,1.))/21.;
    return (1.-row.x)*f*f*row.z/(1.-f*(1.-row.z));
}
vec3 ggxMultiple(vec3 f0,float nv,float nl,float rough) {
    vec3 e=ggxMoments(nv,rough);
    return ggxMissing(f0,e)*(.31830988618*(1.-ggxMoments(nl,rough).x)/max(1e-7,1.-e.z));
}
vec3 ggxEnvironment(vec3 f0,float nv,float rough) {
    vec3 e=ggxMoments(nv,rough);
    return f0*(e.x-e.y)+e.y+ggxMissing(f0,e);
}
