vec3 eyeRay(ivec2 at){
    vec2 ndc=(vec2(at)+.5-vec2(grid.viewport.xy))*2./vec2(grid.viewport.zw)-1.;
    if((grid.flags&256u)!=0u) ndc-=grid.jitter.xy;
    return camera.forward.xyz+camera.right.xyz*(ndc.x/camera.right.w)+camera.vertical.xyz*(ndc.y/camera.vertical.w);
}
vec3 edge(ivec2 p,ivec2 axis,float z,vec3 center){
    ivec2 lo=ivec2(grid.viewport.xy),hi=lo+ivec2(grid.viewport.zw)-1;
    ivec2 l=clamp(p-axis,lo,hi),r=clamp(p+axis,lo,hi);
    float a=INCIDENT_AT(l).a,b=INCIDENT_AT(r).a;
    float dl=l==p||a<=0.?1e10:abs(a-z),dr=r==p||b<=0.?1e10:abs(b-z);
    // A grazing plane can change much more than 5% in a pixel.
    // Reciprocal depth is affine across a projected triangle. Only
    // fall back to a flat edge if the samples disagree with that plane.
    if(min(dl,dr)>z*.05 && (max(dl,dr)>=1e10 || abs(z/a+z/b-2.)>.004))
        return eyeRay(p+axis)*z-center;
    return dl<dr?center-eyeRay(l)*a:eyeRay(r)*b-center;
}
vec4 estimate(ivec2 at){
    ivec2 p=at*((grid.flags&512u)!=0u?2:1);
    ivec2 lo=ivec2(grid.viewport.xy),hi=lo+ivec2(grid.viewport.zw);
    vec4 empty=vec4(0,0,0,1);
    if(any(lessThan(p,lo))||any(greaterThanEqual(p,hi))) return empty;
    float z=INCIDENT_AT(p).a;
    if(z<=0.) return empty;
    vec3 center=eyeRay(p)*z;
    vec3 a=edge(p,ivec2(1,0),z,center), b=edge(p,ivec2(0,1),z,center);
    vec3 axis=cross(a,b), V=-normalize(center);
    vec3 N=dot(axis,axis)>1e-24 ? normalize(axis) : V;
    if(dot(N,V)<0.) N=-N;
    return gatherLight(N,V,p,z,-center);
}
