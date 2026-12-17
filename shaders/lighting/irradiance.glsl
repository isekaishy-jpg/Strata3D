// Incident diffuse E / pi. Layout and normalization mirror
// gpu/indirect_field.str and core/irradiance.str.
vec4 fieldRow(int i) {return uintBitsToFloat(grid.masks[grid.optics.w+uint(i)]);}
int momentBin(vec3 d) {
    vec3 q=abs(d); vec2 uv; int face;
    if(q.x>=q.y && q.x>=q.z) {
        face=d.x>0.?0:1;
        uv=vec2(d.x>0.?-d.z:d.z,-d.y)/max(q.x,1e-9);
    } else if(q.y>=q.z) {
        face=d.y>0.?2:3;
        uv=vec2(d.x,d.y>0.?d.z:-d.z)/q.y;
    } else {
        face=d.z>0.?4:5;
        uv=vec2(d.z>0.?d.x:-d.x,-d.y)/q.z;
    }
    ivec2 b=clamp(ivec2((uv+1.)*2.),ivec2(0),ivec2(3));
    return face*16+4*b.y+b.x;
}
float fieldVisible(int base,vec3 delta,float distanceToProbe,out float clearance) {
    int bin=momentBin(delta);
    vec4 pair=fieldRow(base+1+bin/2);
    vec2 moments=(bin&1)==0?pair.xy:pair.zw;
    clearance=moments.x-distanceToProbe;
    float beyond=max(0.,-clearance);
    float variance=max(1e-6,moments.y-moments.x*moments.x);
    float k=variance/(variance+beyond*beyond);
    return k*k*k;
}
vec3 convolved(int base,vec3 n) {
    vec4 a=fieldRow(base+1),b=fieldRow(base+2),c=fieldRow(base+3);
    vec4 d=fieldRow(base+4),e=fieldRow(base+5),f=fieldRow(base+6);
    vec3 result=a.xyz+n.x*b.xyz+n.y*c.xyz+n.z*d.xyz;
    result+=n.x*n.y*e.xyz+n.x*n.z*f.xyz+n.y*n.z*fieldRow(base+7).xyz;
    result+=(n.x*n.x-n.y*n.y)*vec3(a.w,b.w,c.w)+(3.*n.z*n.z-1.)*vec3(d.w,e.w,f.w);
    return max(result,vec3(0.));
}
vec4 fieldLevel(int level,vec3 p,vec3 n,int debugMode,float tick,int count) {
    vec4 a=fieldRow(2*level);
    ivec4 dims=ivec4(fieldRow(2*level+1));
    if(dims.x==0) return vec4(0.);
    vec3 pos=p+n*(a.w*.075);
    vec3 f=(pos-a.xyz)/a.w;
    vec3 border=min(f,vec3(dims.xyz-1)-f);
    float edge=min(border.x,min(border.y,border.z));
    // Keep the outer probes useful up to the wall, then transition to
    // ordinary ambient over half a pitch. Never extrapolate coefficients.
    if(edge<=-.5) return vec4(0.);
    f=clamp(f,vec3(0.),vec3(dims.xyz-1)-.0001);
    vec3 light=vec3(0.); float sum=0.,coverage=0.,available=0.;
    for(int j=0;j<8;j++) {
        ivec3 bit=ivec3(j,j>>1,j>>2)&ivec3(1);
        ivec3 at=ivec3(f)+bit;
        int id=dims.w+at.x+dims.x*(at.y+dims.y*at.z);
        int base=6+8*id, cold=6+8*count+49*id;
        vec4 origin=fieldRow(base);
        if(origin.w<=0.) continue;
        vec3 k=mix(1.-fract(f),fract(f),vec3(bit));
        float tri=k.x*k.y*k.z;
        if(tri<=0.) continue;
        coverage+=tri;
        vec3 delta=pos-origin.xyz;
        float dist=length(delta);
        float facing=1.-clamp(dot(n,delta)/max(.00001,dist),-1.,1.);
        float clearance;
        float visibility=fieldVisible(cold,delta,dist,clearance);
        tri*=mix(.05+.25*facing*facing,1.,clamp(clearance/a.w,0.,1.));
        float weight=tri*visibility;
        sum+=weight; available+=tri;
        if(debugMode>=2) {
            vec4 meta=fieldRow(cold);
            if(debugMode==2) light+=weight*vec3(meta.z/a.w,1.-smoothstep(.07,.12,length(delta)/a.w),float(level));
            if(debugMode==4) light+=weight*vec3(min(1.,meta.w/(2.*a.w)));
            if(debugMode==5) light+=weight*vec3(clamp((tick-meta.x)/60.,0.,1.));
        } else light+=weight*convolved(base,n);
    }
    light=sum>1e-5?light/sum:vec3(0.);
    if(debugMode==3) light=vec3(1.-sum/max(available,1e-5),sum/max(available,1e-5),0.);
    return vec4(light,sum>1e-5?min(1.,coverage)*smoothstep(-.5,0.,edge):0.);
}
// Automatic field (F2 stage B): both levels in one 3D texture, four texels per probe along z
// (constant term with validity in alpha, then x, y, z terms), premultiplied by validity, so one
// trilinear fetch per term blends the eight probes. L1 only; no moment visibility.
layout(set=0,binding=11) uniform sampler3D fieldVolume;
vec4 volumeLevel(int level,vec3 p,vec3 n) {
    vec4 a=fieldRow(2*level);
    ivec4 dims=ivec4(fieldRow(2*level+1));
    if(dims.x==0) return vec4(0.);
    // A larger normal offset than the precise path's: without per-probe visibility, it moves the
    // lookup towards probes on the surface's own side of a wall (measured on the hall stills).
    vec3 pos=p+n*(a.w*.4);
    vec3 f=(pos-a.xyz)/a.w;
    vec3 border=min(f,vec3(dims.xyz-1)-f);
    float edge=min(border.x,min(border.y,border.z));
    if(edge<=-.5) return vec4(0.);
    f=clamp(f,vec3(0.),vec3(dims.xyz-1));
    vec3 size=vec3(textureSize(fieldVolume,0));
    vec2 uv=(f.xy+.5)/size.xy;
    float z=float(level*4*dims.z)+f.z+.5;
    vec4 c0=texture(fieldVolume,vec3(uv,z/size.z));
    if(c0.a<1e-3) return vec4(0.);
    vec3 cx=texture(fieldVolume,vec3(uv,(z+float(dims.z))/size.z)).rgb;
    vec3 cy=texture(fieldVolume,vec3(uv,(z+float(2*dims.z))/size.z)).rgb;
    vec3 cz=texture(fieldVolume,vec3(uv,(z+float(3*dims.z))/size.z)).rgb;
    vec3 light=max((c0.rgb+n.x*cx+n.y*cy+n.z*cz)/c0.a,vec3(0.));
    return vec4(light,min(1.,c0.a)*smoothstep(-.5,0.,edge));
}
vec4 worldDiffuse(vec3 p,vec3 n,vec4 params) {
    int mode=int(params.z);
    if(fieldRow(5).w>.5 && mode==0) {
        vec4 near=volumeLevel(0,p,n);
        if(near.a>=1.) return near;
        vec4 far=volumeLevel(1,p,n);
        float share=far.a*(1.-near.a);
        float sum=near.a+share;
        return vec4((near.rgb*near.a+far.rgb*share)/max(sum,1e-6),sum);
    }
    vec4 fine=fieldLevel(0,p,n,mode,params.x,int(params.w));
    if(fine.a>=1. || fieldRow(3).x==0.) return fine;
    vec4 coarse=fieldLevel(1,p,n,mode,params.x,int(params.w));
    float weight=coarse.a*(1.-fine.a);
    float total=fine.a+weight;
    return vec4((fine.rgb*fine.a+coarse.rgb*weight)/max(total,1e-6),total);
}
