// Bilateral reconstruction also removes the isolated bright sectors which
// would otherwise be amplified by the temporal history. Reject sky and
// surfaces across depth discontinuities instead of leaking their radiance.
// Reconstruct the geometric tangent plane from the nearest depth on
// each axis. Do not mix radiance around an edge just because Z matches.
vec3 surfaceNormalAt(ivec2 p,float depth,ivec2 size) {
    vec2 ndc=(vec2(p)+.5-vec2(grid.viewport.xy))*2./vec2(grid.viewport.zw)-1.;
    if((grid.flags&256u)!=0u) ndc-=grid.jitter.xy;
    vec3 ray=camera.forward.xyz+camera.right.xyz*(ndc.x/camera.right.w)+camera.vertical.xyz*(ndc.y/camera.vertical.w);
    vec3 tangent[2];
    for(int i=0;i<2;i++) {
        ivec2 stepDir=i==0?ivec2(1,0):ivec2(0,1);
        ivec2 lo=ivec2(grid.viewport.xy),hi=min(size,lo+ivec2(grid.viewport.zw))-1;
        float a=texelFetch(incident,max(p-stepDir,lo),0).a;
        float b=texelFetch(incident,min(p+stepDir,hi),0).a;
        float dl=p[i]==lo[i]||a<=0.?1e10:abs(a-depth);
        float dr=p[i]==hi[i]||b<=0.?1e10:abs(b-depth);
        bool left=dl<dr;
        float d=left?a:b;
        if(min(dl,dr)>.05*depth && (max(dl,dr)>=1e10 || abs(depth/a+depth/b-2.)>.004)) d=depth;
        tangent[i]=(i==0?camera.right.xyz:-camera.vertical.xyz)*(d*camera.eye.w)+ray*(d-depth)*(left?-1.:1.);
    }
    vec3 axis=cross(tangent[0],tangent[1]);
    return axis*inversesqrt(max(dot(axis,axis),1e-24));
}
vec4 indirectAtPixel(float depth) {
    float stride=(grid.flags&512u)!=0u?2.:1.;
    ivec2 p=ivec2(gl_FragCoord.xy);
    ivec2 size=min(textureSize(incident,0),ivec2(grid.viewport.xy+grid.viewport.zw));
#ifdef NORMAL_GUIDE
    const bool bilateral=true;
#elif defined(COMPOSITION)
    const bool bilateral=false;
#else
    bool bilateral=(grid.flags&32768u)!=0u;
#endif
    // Aligned half-resolution samples have exactly one nonzero tap.
    // The guide and reference are the same surface, including at edges.
    if(stride>1. && ((p.x|p.y)&1)==0) return texelFetch(horizons,p/2,0);
    vec3 ref=bilateral ? surfaceNormalAt(p,depth,size) : vec3(0.);
    vec2 q=(gl_FragCoord.xy-.5)/stride;
    ivec2 at=ivec2(floor(q));
    vec4 sum=vec4(0.);
    float total=0.;
    int first=stride>1.?0:-1;
    for(int j=first;j<=1;j++) for(int i=first;i<=1;i++) {
        ivec2 k=at+ivec2(i,j);
        ivec2 px=k*int(stride);
        // On the half-size lattice, even coordinates land on a texel.
        // The second tap along that axis has exactly zero weight.
        if(stride>1. && ((i==1 && (p.x&1)==0) || (j==1 && (p.y&1)==0))) continue;
        if(any(lessThan(px,ivec2(grid.viewport.xy))) || any(greaterThanEqual(px,size))) continue;
        float d=texelFetch(incident,px,0).w;
        if(d<=0.) continue;
        vec2 delta=abs(q-vec2(k));
        vec2 w=stride>1.?1.-delta:1.-.55*delta;
        float error=(depth-d)/max(.004,.007*depth);
        float weight=max(0.,w.x*w.y)*exp2(-error*error);
        if(bilateral && weight>0.) {
            float similarity=max(0.,dot(ref,surfaceNormalAt(px,d,size)));
            weight*=smoothstep(.45,.96,similarity);
        }
        sum+=weight*texelFetch(horizons,k,0);
        total+=weight;
    }
    return total>.001 ? sum/total : vec4(0,0,0,1);
}
