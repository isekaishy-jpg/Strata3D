// LightGrid storage. High 24 bits of optics.y point at a 64-row
// header, 32^3 RG8 tile, two source banks and integrated RGB S,T.
bool hasMedium(){return (grid.optics.y&64u)!=0u;}
uint mediumBase(){return grid.optics.y>>8u;}
vec4 mediumRow(uint i){return uintBitsToFloat(grid.masks[mediumBase()+i]);}
uint volumeStart(){return mediumBase()+4160u;}
uint volumeIndex(uvec3 p,uvec3 size){return p.x+size.x*(p.y+size.y*p.z);}
float boundary(float u,vec3 range){
    return range.x+(range.y-range.x)*pow(clamp(u,0.,1.),range.z);
}
float layerCoord(float depth,vec3 range) {
    return pow(clamp((depth-range.x)/(range.y-range.x),0.,1.),1./range.z);
}
struct MediumPair {vec3 s,t;float diagnostic,shadow;};
MediumPair decodeMedium(uint at){
    uvec4 words=grid.masks[at];
    vec2 a=unpackHalf2x16(words.x),b=unpackHalf2x16(words.y);
    vec2 c=unpackHalf2x16(words.z),d=unpackHalf2x16(words.w);
    return MediumPair(vec3(a,b.x),vec3(b.y,c),d.x,d.y);
}
MediumPair blendMedium(MediumPair a,MediumPair b,float w) {
    return MediumPair(mix(a.s,b.s,w),mix(a.t,b.t,w),mix(a.diagnostic,b.diagnostic,w),mix(a.shadow,b.shadow,w));
}
MediumPair bilinearMedium(uint base,ivec2 p,vec2 f,uvec2 size) {
    uvec2 lo=uvec2(clamp(p,ivec2(0),ivec2(size)-1));
    uvec2 hi=uvec2(clamp(p+1,ivec2(0),ivec2(size)-1));
    uint a=base+lo.y*size.x,b=base+hi.y*size.x;
    return blendMedium(blendMedium(decodeMedium(a+lo.x),decodeMedium(a+hi.x),f.x),
                       blendMedium(decodeMedium(b+lo.x),decodeMedium(b+hi.x),f.x),f.y);
}
#ifdef WRITE_MASKS
void storeMedium(uint at,MediumPair m) {
    vec3 s=clamp(m.s,0.,65504.),t=clamp(m.t,0.,65504.);
    grid.masks[at]=uvec4(packHalf2x16(s.xy),packHalf2x16(vec2(s.z,t.x)),
        packHalf2x16(t.yz),packHalf2x16(vec2(m.diagnostic,m.shadow)));
}
#else
// Endpoints represent the cumulative path through each cell. Use
// Beer-Lambert inside a slice so the surface never sees the far face.
MediumPair fogAt(vec2 pixel,float z) {
    vec3 range=mediumRow(1u).xyz;
    MediumPair clear=MediumPair(vec3(0.),vec3(1.),0.,0.);
    if(z<=range.x) return clear;
    uvec4 gridSize=uvec4(mediumRow(0u));
    vec2 xy=(pixel-vec2(grid.viewport.xy))/vec2(grid.viewport.zw)*vec2(gridSize.xy)-.5;
    ivec2 at=ivec2(floor(xy));
    float layers=float(gridSize.z);
    uint k=min(uint(layerCoord(z,range)*layers),gridSize.z-1u);
    uint stride=gridSize.x*gridSize.y;
    uint end=volumeStart()+2u*gridSize.w+stride*k;
    MediumPair b=bilinearMedium(end,at,fract(xy),gridSize.xy);
    if(z>=range.y) return b;
    MediumPair a=clear;
    if(k>0u) a=bilinearMedium(end-stride,at,fract(xy),gridSize.xy);
    float x=boundary(float(k)/layers,range),y=boundary(float(k+1u)/layers,range);
    float w=clamp((z-x)/max(1e-7,y-x),0.,1.);
    vec3 tr=clamp(b.t/max(a.t,vec3(1e-7)),1e-7,1.);
    vec3 partial=pow(tr,vec3(w));
    vec3 f=mix((1.-partial)/max(1.-tr,vec3(1e-7)),vec3(w),greaterThan(tr,vec3(.9999)));
    return MediumPair(mix(a.s,b.s,f),a.t*partial,b.diagnostic,b.shadow);
}
// Weight ray endpoints by opacity. A clear neighbour has no endpoints.
MediumPair cloudRay(uint at) {
    MediumPair c=decodeMedium(at);
    c.diagnostic*=1.-c.t.x;
    c.shadow*=1.-c.t.x;
    return c;
}
// The distant altitude band has a much smaller angular footprint than
// ground fog. Keep its higher-resolution march independent of fog tiles.
MediumPair mediumAt(vec2 pixel,float z) {
    MediumPair fog=fogAt(pixel,z);
    if(mediumRow(9u).y==0.) return fog;
#ifndef MEDIUM_ALPHA
    // Bound all four cloud rays by the farthest frustum corner.
    // No sky-layer fetches for surfaces nearer than the slab.
    vec4 wind=mediumRow(6u);
    vec2 band=mediumRow(8u).xy;
    float height=camera.eye.y-wind.y*wind.w;
    float gap=max(band.x-height,height-band.x-band.y);
    vec2 edge=1./vec2(camera.right.w,camera.vertical.w);
    if(gap>0. && z*z*(1.+dot(edge,edge))<gap*gap*.995) return fog;
#endif
    uvec2 size=uvec2(mediumRow(15u).xy);
    vec2 p=(pixel-vec2(grid.viewport.xy))/vec2(grid.viewport.zw)*vec2(size)-.5;
    uint base=volumeStart()+3u*uint(mediumRow(0u).w);
    ivec2 at=ivec2(floor(p));
    uvec2 lo=uvec2(clamp(at,ivec2(0),ivec2(size)-1));
    uvec2 hi=uvec2(clamp(at+1,ivec2(0),ivec2(size)-1));
    uint x=base+lo.y*size.x,y=base+hi.y*size.x;
    vec2 f=fract(p);
    MediumPair cloud=blendMedium(blendMedium(cloudRay(x+lo.x),cloudRay(x+hi.x),f.x),
                                blendMedium(cloudRay(y+lo.x),cloudRay(y+hi.x),f.x),f.y);
    if(cloud.t.x>=1.) return fog;
    cloud.diagnostic/=1.-cloud.t.x;
    cloud.shadow/=1.-cloud.t.x;
    if(z<=cloud.diagnostic) return fog;
    float w=clamp((z-cloud.diagnostic)/max(.001,cloud.shadow-cloud.diagnostic),0.,1.);
    float tr=pow(max(cloud.t.x,.00001),w);
    fog.s+=fog.t*cloud.s*((1.-tr)/max(.00001,1.-cloud.t.x));
    fog.t*=tr;
    return fog;
}
vec3 applyMedium(vec3 c,vec2 pixel,float z){
    MediumPair m=mediumAt(pixel,z);
    uint mode=uint(mediumRow(9u).z);
    if(mode==1u) return 1.-m.t;
    if(mode==2u) return m.s;
    if(mode==3u) return vec3(m.diagnostic,1.-m.diagnostic,0.);
    if(mode==4u) return vec3(m.shadow);
    if(mode==5u) return m.t;
    return m.s+m.t*c;
}
#endif
