// Resolve the opaque mixture once per fragment, before the Forward+ light loop.
// The paint array is linear RGBA8. Black weights leave procedural rules active.
layout(location=12) in vec3 localPoint;
layout(location=13) flat in mat3 normalMatrix;
layout(location=16) in vec4 vertexMix;
layout(location=17) in vec4 vertexTint;
layout(location=18) in vec4 vertexEffects;
layout(location=19) in vec4 bakedMasks;

struct FinishSample { vec4 color, orm, normal; vec3 light; };
float stackHash(vec2 cell) {
    vec3 p=fract(cell.xyx*vec3(.1031,.103,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
// Analytic value-noise gradient before wrapping, valid inside divergent
// triplanar/layer branches where implicit derivatives are undefined.
vec3 warpNoise(vec2 p) {
    vec2 i=floor(p), t=fract(p), f=t*t*(3.-2.*t);
    float a=stackHash(i), b=stackHash(i+vec2(1,0));
    float c=stackHash(i+vec2(0,1)), d=stackHash(i+1.);
    vec2 grad=6.*t*(1.-t)*vec2(mix(b-a,d-c,f.y),mix(c-a,d-b,f.x));
    return vec3(mix(mix(a,b,f.x),mix(c,d,f.x),f.y)-.5,grad);
}
float stackNoise(vec2 p) {
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(stackHash(i),stackHash(i+vec2(1,0)),f.x),
               mix(stackHash(i+vec2(0,1)),stackHash(i+1.),f.x),f.y);
}
vec3 unitOr(vec3 p,vec3 fallback) { return dot(p,p)>1e-10 ? normalize(p) : fallback; }

FinishSample projected(vec2 st, vec2 dx, vec2 dy, vec4 cfg, vec4 rect, int index,
                       vec3 axisU, vec3 axisV, vec3 N) {
    float c=cos(cfg.z), s=sin(cfg.z);
    mat2 rot=mat2(c,s,-s,c);
    vec2 q=rot*st*cfg.y;
    float macro=0.;
    vec2 d1=rot*dx*cfg.y,d2=rot*dy*cfg.y;
    if(cfg.w>0.) {
        vec3 x=warpNoise(q*.32), y=warpNoise(q*.29+8.);
        mat2 jac=transpose(mat2(x.yz*.32,y.yz*.29));
        macro=x.x;
        q+=vec2(x.x,y.x)*cfg.w;
        d1+=cfg.w*(jac*d1); d2+=cfg.w*(jac*d2);
    }
    d1*=rect.zw; d2*=rect.zw;
    if(any(lessThan(rect.zw,vec2(1.)))) {
        vec2 border=min(.499*rect.zw,.5/vec2(textureSize(baseMap,0).xy)+max(abs(d1),abs(d2)));
        q=rect.xy+clamp(fract(q)*rect.zw,border,rect.zw-border);
    }
    vec3 tc=vec3(q,float(index));
    vec4 a=textureGrad(baseMap,tc,d1,d2);
    vec4 o=textureGrad(ormMap,tc,d1,d2);
    vec4 b=textureGrad(normalMap,tc,d1,d2);
    vec3 e=textureGrad(emissionMap,tc,d1,d2).rgb;
    a.rgb*=1.+macro*.32*cfg.w;
    vec3 h=b.xyz*2.-1.;
    vec2 slope=transpose(rot)*h.xy/max(.15,h.z);
    vec3 bump=axisU*slope.x+axisV*slope.y;
    // Reproject slopes, not encoded normal colours. Flat maps reproduce N
    // even at the equal-weight diagonals of a negative-facing projection.
    vec3 perturbed=normalize(N+(bump-N*dot(N,bump))*(1.-smoothstep(25.,120.,length(view))));
    // Vector length carries within-layer variance through projections.
    return FinishSample(a,o,vec4(perturbed*min(1.,length(h)),b.w),e);
}

FinishSample sampleFinish(uint row,int index,vec3 N,vec3 world,vec2 dx,vec2 dy,
                          vec3 wx,vec3 wy,vec3 ox,vec3 oy) {
    vec4 cfg=materials.layers[row+9u], rect=materials.layers[row+10u];
    int mode=int(cfg.x);
    vec3 T=opbrTangent(N,basis.xyz),B=cross(N,T)*sign(basis.w);
    if(mode==0) return projected(uv,dx,dy,cfg,rect,index,T,B,N);
    bool local=mode!=2;
    vec3 p=local?localPoint:world;
    vec3 px=local?ox:wx,py=local?oy:wy;
    mat3 frame=local?normalMatrix:mat3(1);
    vec3 normal=normalize(inverse(frame)*N);
    if(mode>=4) {
        float r=max(.0001,length(p.xz)), len=max(length(p),.0001);
        vec3 u=vec3(-p.z,0,p.x)/r;
        vec3 v=mode==4 ? vec3(0,1,0) : cross(u,p/len);
        vec2 q=vec2(atan(p.z,p.x)*.15915494+.5,mode==4?p.y:asin(clamp(p.y/len,-1.,1.))*.31830989+.5);
        vec3 du=u*(.15915494/r),dv=v*(mode==4?1.:.31830989/len);
        return projected(q,vec2(dot(px,du),dot(px,dv)),vec2(dot(py,du),dot(py,dv)),cfg,rect,index,
                         unitOr(frame*u,T),unitOr(frame*v,B),N);
    }
    vec3 a=abs(normal); a*=a; a*=a;
    if(mode==3) a=a.x>=max(a.y,a.z)?vec3(1,0,0):a.y>=a.z?vec3(0,1,0):vec3(0,0,1);
    a*=step(vec3(.0005),a); a/=dot(a,vec3(1));
    FinishSample result=FinishSample(vec4(0),vec4(0),vec4(0),vec3(0));
    for(int j=0;j<3;j++) {
        if(a[j]==0.) continue;
        vec3 U=vec3(0),V=vec3(0);
        U[(j+1)%3]=normal[j]<0.?-1.:1.; V[(j+2)%3]=1.;
        FinishSample f=projected(vec2(dot(p,U),dot(p,V)),vec2(dot(px,U),dot(px,V)),
           vec2(dot(py,U),dot(py,V)),cfg,rect,index,normalize(frame*U),normalize(frame*V),N);
        result.color+=a[j]*f.color; result.orm+=a[j]*f.orm;
        result.normal+=a[j]*f.normal; result.light+=a[j]*f.light;
    }
    return result;
}

// Evaluate the projector in receiver space before lighting. Projector
// depth and angle reject adjacent/back faces. All ramps use pixel footprints.
void markings(inout Surface f,uint packedList,vec3 world,vec3 wx,vec3 wy,vec3 ox,vec3 oy) {
    float dist=length(view);
    for(uint i=0u;i<(packedList&31u);i++) {
        uint j=((packedList>>5u)+i)*8u;
        vec4 anim=grid.decals[j+7u];
        float age=grid.environment.z-anim.y;
        if(dist>=anim.w || age<0. || (anim.z>0. && age>=anim.z)) continue;
        vec4 center=grid.decals[j],U=grid.decals[j+1u],V=grid.decals[j+2u],F=grid.decals[j+3u];
        vec4 color=grid.decals[j+4u],style=grid.decals[j+5u];
        bool attach=center.w>0.;
        mat3 frame=attach?normalMatrix:mat3(1.);
        vec3 p=(attach?localPoint:world)-center.xyz;
        float angle=dot(normalize(n),normalize(frame*F.xyz));
        if(abs(dot(F.xyz,p))>F.w || angle<=style.w) continue;
        vec3 u=U.xyz/U.w,v=V.xyz/V.w;
        vec2 q=vec2(dot(p,u),dot(p,v));
        if(any(greaterThan(abs(q),vec2(1)))) continue;
        vec3 x=attach?ox:wx,y=attach?oy:wy;
        vec2 dx=vec2(dot(x,u),dot(x,v)),dy=vec2(dot(y,u),dot(y,v));
        vec2 fw=max(vec2(.0001),abs(dx)+abs(dy));
        vec2 edge=(1.-abs(q))/fw;
        float mask=clamp(min(edge.x,edge.y),0.,1.);
        if(anim.x==1.) {
            float s=abs(fract(4.*q.x+q.y)-.5);
            float a=min(.25,4.*fw.x+fw.y);
            mask*=1.-smoothstep(.25-a,.25+a,s);
        } else if(anim.x==2.) {
            vec4 rect=grid.decals[j+6u];
            vec2 tc=rect.xy+(.5+.5*q)*rect.zw;
            color*=textureGrad(paintMap,vec3(tc,6),dx*.5*rect.zw,dy*.5*rect.zw);
        } else if(anim.x==3.) {
            mask*=1.-smoothstep(1.-length(fw),1.,length(q));
        }
        mask*=color.a*smoothstep(style.w,min(1.,style.w+.12),angle)*(1.-smoothstep(anim.w*.8,anim.w,dist));
        if(anim.z>0.) mask*=1.-smoothstep(.7,1.,age/anim.z);
        f.base=mix(f.base,color.rgb,mask);
        f.roughness=mix(f.roughness,clamp(style.x,.055,1.),mask);
        f.metallic*=1.-mask;
        f.emission+=color.rgb*(style.z*mask);
        vec2 slope=q*(1.-smoothstep(vec2(.0),vec2(2.),edge));
        vec3 bump=frame*(U.xyz*slope.x+V.xyz*slope.y);
        f.normal=unitOr(f.normal+bump*style.y*mask,f.normal);
    }
}

Surface readStack(vec2 dx,vec2 dy) {
    uint first=((layerId&131071u)-1u)*16u;
    int count=int(materials.layers[first+4u].z);
    vec3 world=camera.eye.xyz-view,N=normalize(n);
    vec3 wx=dFdx(world),wy=dFdy(world),ox=dFdx(localPoint),oy=dFdy(localPoint);
    vec4 texel=textureGrad(paintMap,vec3(uv,0),dx,dy);
    vec4 tint=textureGrad(paintMap,vec3(uv,1),dx,dy);
    vec4 effects=textureGrad(paintMap,vec3(uv,2),dx,dy);
    effects=max(effects,vertexEffects);
    vec4 w=vec4(0);
    for(int i=0;i<count;i++) {
        vec4 rule=materials.layers[first+uint(i)*16u+11u];
        int m=int(rule.x);
        float x=m==1?N.y:m==2?world.y:m==3?stackNoise(world.xz+world.y*.74):
                m==4?bakedMasks.r:m==5?effects.g:m==6?length(localPoint):m==7?effects.b:
                m==8?bakedMasks.g:m==9?bakedMasks.b:m==10?bakedMasks.a:vertexEffects.a;
        float t=rule.y==rule.z?step(rule.y,x):clamp((x-rule.y)/(rule.z-rule.y),0.,1.);
        w[i]=rule.w*(m==0?1.:t*t*(3.-2.*t));
    }
    vec4 enable=step(vec4(1,2,3,4),vec4(count));
    vec4 a=vertexMix*enable,b=texel*enable;
    float procedural=dot(w,vec4(1));
    w=procedural>0.?w/procedural:vec4(1,0,0,0);
    w=w*(1.-clamp(dot(a,vec4(1)),0.,1.))+a;
    w=w*(1.-clamp(dot(b,vec4(1)),0.,1.))+b;
    if(dot(w,vec4(1))<.0001) w.x=1.;
    // Consume each sampled layer immediately. Delaying normalization
    // avoids dynamically indexed per-fragment storage of four finishes.
    float contrast=materials.layers[first+4u].w;
    float mass=0.;
    Surface f=Surface(vec3(0),vec3(0),vec3(0),0.,0.,0.);
    vec4 ext[9]; for(int i=0;i<9;i++) ext[i]=vec4(0);
    spec=weights=vec4(0);
    for(int i=0;i<count;i++) {
        if(w[i]<=0.) continue;
        uint j=first+uint(i)*16u;
        FinishSample d=sampleFinish(j,i,N,world,dx,dy,wx,wy,ox,oy);
        float weight=w[i]*exp2((d.color.a-.5)*contrast);
        mass+=weight;
        vec4 base=materials.layers[j+12u],p=materials.layers[j+13u],e=materials.layers[j+15u];
        weights+=p*weight; spec+=materials.layers[j+14u]*weight;
        f.normal+=d.normal.xyz*weight;
        f.base+=d.color.rgb*base.rgb*(p.x*weight);
        f.emission+=d.light*e.rgb*e.w*weight;
        f.metallic+=base.a*d.orm.b*weight;
        f.roughness+=p.z*d.orm.g*weight;
        f.occlusion+=d.orm.r*weight;
        vec4 coat=materials.layers[j]; coat.a*=d.orm.a;
        ext[0]+=coat*weight;
        for(int k=1;k<9;k++) ext[k]+=materials.layers[j+uint(k)]*weight;
        ext[3].y+=d.normal.a*(1.-materials.layers[j+3u].y)*weight;
    }
    float invMass=1./max(mass,1e-30);
    f.base*=invMass; f.normal*=invMass; f.emission*=invMass;
    f.occlusion*=invMass; f.roughness*=invMass; f.metallic*=invMass;
    spec*=invMass; weights*=invMass;
    for(int k=0;k<9;k++) ext[k]*=invMass;
    float unresolved=slopeLoss(f.normal);
    f.normal=unitOr(f.normal,N);
    f.occlusion*=1.-bakedMasks.b;
    f.base*=mix(vec3(1),vertexTint.rgb,vertexTint.a)*mix(vec3(1),tint.rgb,tint.a);
    f.base*=1.-effects.g*.32;
    f.roughness=mix(mix(f.roughness,.96,effects.r),.09,effects.g);
    markings(f,layerId>>17u,world,wx,wy,ox,oy);
    vec3 nx=dFdx(f.normal),ny=dFdy(f.normal);
    float variance=min(.18,unresolved+.15*(dot(nx,nx)+dot(ny,ny)));
    if((grid.flags&33554432u)!=0u) {
        float a=f.roughness*f.roughness;
        float coat=ext[1].x*ext[1].x;
        if(ext[7].w<=0.) ext[1].x=min(1.,sqrt(sqrt(coat*coat+variance)));
        f.roughness=clamp(sqrt(sqrt(a*a+variance)),.055,1.);
    } else f.roughness=clamp(f.roughness,.055,1.);
    ext[0].a*=1.-effects.b;
    // Antiparallel authored overrides can cancel. Resolve degenerate
    // weighted vectors through the geometric frame instead of normalize(0).
    for(int k=5;k<9;k++) if(dot(ext[k].xyz,ext[k].xyz)<1e-12) ext[k]=vec4(0);
    layer=OpenPbrExt(ext[0],ext[1],ext[2],ext[3],ext[4],ext[5],ext[6],ext[7],ext[8]);
    return f;
}
