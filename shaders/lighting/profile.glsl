// 65 vertical samples per azimuth, periodic around the optical axis.
// 64x64 linear cookies have a hard black border outside the projection.
float profileRead(uint start,uint i) {
    return uintBitsToFloat(grid.masks[start+(i>>2u)][i&3u]);
}
float profileBilinear(uint start,vec2 p,uint width,bool wrap) {
    uvec2 a=uvec2(p), b=min(a+1u,uvec2(width-1u,63u));
    if(wrap) b.y=(a.y+1u)&63u;
    vec2 f=fract(p);
    return mix(mix(profileRead(start,a.y*width+a.x),profileRead(start,a.y*width+b.x),f.x),
               mix(profileRead(start,b.y*width+a.x),profileRead(start,b.y*width+b.x),f.x),f.y);
}
float projectedIntensity(Light light,vec3 ray) {
    uint slot=uint(light.axis.w)-1u;
    if(slot>=grid.optics.z) return .07957747155; // preserve isotropic flux
    uint start=grid.optics.x+2048u+2065u*slot;
    vec3 axis=light.cone.xyz,x=light.axis.xyz;
    vec2 xy=vec2(dot(ray,x),dot(ray,cross(axis,x)));
    float z=clamp(dot(ray,axis),-1.,1.);
    vec3 info=uintBitsToFloat(grid.masks[start]).xyz;
    float t=(acos(z)-info.x)/(info.y-info.x);
    if(t<0. || t>1.) return 0.;
    float h=dot(xy,xy)>1e-12 ? fract(atan(xy.y,xy.x)*.15915494309) : 0.;
    float cd=profileBilinear(start+1u,vec2(t,min(h,.99999994))*64.,65u,true);
    if(info.z>0.) {
        if(z<=0.) return 0.;
        vec2 uv=.5+.5*xy/(info.z*z);
        if(any(lessThan(uv,vec2(0.))) || any(greaterThan(uv,vec2(1.)))) return 0.;
        cd*=profileBilinear(start+1041u,uv*63.,64u,false);
    }
    return cd;
}
