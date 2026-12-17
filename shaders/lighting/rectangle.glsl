// Integrate the rectangle clipped against the physical and transformed
// horizons. Keep vertices in registers. Indexing a local array with the
// number of live edges forces a scratch buffer on some GPU backends.
vec3 areaUnit(vec3 d) { return d*inversesqrt(max(1e-32,dot(d,d))); }

// Signed contribution of two unit directions. Fit acos(x)/(2 pi sin(theta))
// for x = |cos(theta)| in [0,1] (sampled error below 1.3e-9 before float rounding).
// Reflect the obtuse case using the actual cross product, which remains
// well conditioned for nearly opposite directions.
float areaEdge(vec3 a, vec3 b) {
    float cosine=dot(a,b), x=abs(cosine);
    float f=(.25+x*(.259258534+x*(.055792231+x*.000706329511))) /
            (1.+x*(1.67365363+x*(.788654788+x*.0924482388)));
    vec3 axis=cross(a,b);
    if(cosine<0.) f=.5*inversesqrt(max(1e-24,dot(axis,axis)))-f;
    return axis.z*f;
}
vec3 areaCut(vec3 a,vec3 b) {
    // Called for opposite signs only. The positive scale cancels on normalization.
    return areaUnit(vec3(abs(b.z)*a.xy+abs(a.z)*b.xy,0.));
}

float clippedEdge(vec3 a,vec3 b,inout vec3 exitPoint,inout vec3 entryPoint) {
    if(a.z>0.) {
        if(b.z>0.) return areaEdge(a,b);
        exitPoint=areaCut(a,b);
        return areaEdge(a,exitPoint);
    }
    if(b.z<=0.) return 0.;
    entryPoint=areaCut(a,b);
    return areaEdge(entryPoint,b);
}

// For a convex polygon the intersection with a half-space adds at most
// one closing edge. Zero end points contribute nothing for a complete
// polygon or when no part of the emitter reaches this lobe.
float areaGloss(vec3 a,vec3 b,vec3 c,vec3 d,vec3 e) {
    // The common uncut quad repeats a as the fifth vertex. Classify
    // its transformed lobe before normalizing or building any cut edges.
    if(max(max(a.z,b.z),max(c.z,max(d.z,e.z)))<=0.) return 0.;
    if(min(min(a.z,b.z),min(c.z,d.z))>0. && all(equal(e,a))) {
        a=areaUnit(a); b=areaUnit(b); c=areaUnit(c); d=areaUnit(d);
        return min(1.,abs(areaEdge(a,b)+areaEdge(b,c)+areaEdge(c,d)+areaEdge(d,a)));
    }
    a=areaUnit(a); b=areaUnit(b); c=areaUnit(c); d=areaUnit(d); e=areaUnit(e);
    vec3 u=vec3(0.), v=vec3(0.);
    float total=clippedEdge(a,b,u,v);
    total+=clippedEdge(b,c,u,v);
    total+=clippedEdge(c,d,u,v);
    total+=clippedEdge(d,e,u,v);
    total+=clippedEdge(e,a,u,v);
    return min(1.,abs(total+areaEdge(u,v)));
}
vec3 areaResponse(Light source,vec3 delta,vec3 normal,vec3 base,float metalness,
                  vec3 reflectance,float r,bool glossyEnabled,bool diffuseOnly,out vec3 diffuse) {
    diffuse=vec3(0.);
    vec3 dx=source.cone.xyz, dy=source.axis.xyz;
    if(dot(cross(dx,dy),delta)>=0.) return vec3(0.);
    float extent=abs(dot(normal,dx))+abs(dot(normal,dy));
    if(dot(normal,delta)+extent<=0.) return vec3(0.);
    vec3 V=normalize(view),X=opbrTangent(normal,V);
    mat3 basis=transpose(mat3(X,cross(normal,X),normal));
    vec3 a=basis*(delta-dx-dy), b=basis*(delta+dx-dy);
    vec3 c=basis*(delta+dx+dy), d=basis*(delta-dx+dy), e=a;
    if(min(min(a.z,b.z),min(c.z,d.z))<=0.) {
        // Rotate to the first visible corner after an invisible one.
        // Surviving corners of a clipped parallelogram are consecutive.
        if(a.z<=0. && b.z>0.) {vec3 tmp=a; a=b; b=c; c=d; d=tmp;}
        else if(b.z<=0. && c.z>0.) {vec3 t=a,u=b; a=c; b=d; c=t; d=u;}
        else if(c.z<=0. && d.z>0.) {vec3 t=d; d=c; c=b; b=a; a=t;}
        if(a.z<=0.) return vec3(0.);
        e=areaCut(d,a);
        if(b.z<=0.) { b=areaCut(a,b); c=e; d=e; }
        else if(c.z<=0.) { c=areaCut(b,c); d=e; }
        else d=areaCut(c,d);
    }
    a=areaUnit(a); b=areaUnit(b); c=areaUnit(c); d=areaUnit(d); e=areaUnit(e);
    float projected=min(1.,abs(areaEdge(a,b)+areaEdge(b,c)+areaEdge(c,d)+areaEdge(d,e)+areaEdge(e,a)));
    diffuse=projected*base*(1.-metalness)*(1.-reflectance);
    if(!glossyEnabled) return diffuse;
    float mu=clamp(dot(normal,V),.0001,1.);
    vec2 uv=ggxCoords(mu,r);
    vec4 p=ggxSample(uv,1024u,mu);
    vec3 energyLut=ggxSample(uv,0u,mu).xyz;
    float sinView=sqrt(max(0.,1.-mu*mu));
    float st=sin(p.z),ct=cos(p.z);
    float s=sinView*ct+mu*st,cosTilt=mu*ct-sinView*st;
    vec3 x=vec3(cosTilt,0.,s)*exp(-p.x);
    mat3 inv=transpose(mat3(x,vec3(0.,exp(-p.y),0.),vec3(-s,0.,cosTilt)+x*p.w));
    if(diffuseOnly) {
        vec3 budget=reflectance*(energyLut.x-energyLut.y)+energyLut.y;
        if(multipleEnabled()) budget+=ggxMissing(reflectance,energyLut);
        diffuse=projected*base*(1.-metalness)*max(1.-budget,vec3(0.));
        return diffuse;
    }
    float glossy=areaGloss(inv*a,inv*b,inv*c,inv*d,inv*e);
    // Normalize the fitted lobe over the *physical* upper hemisphere.
    vec3 plane=vec3(s*exp(p.x)-cosTilt*p.w,0.,cosTilt);
    float fraction=.5+.5*normalize(plane).z;
    glossy=min(1.,glossy/max(.01,fraction));
    vec3 response=reflectance*(energyLut.x-energyLut.y)+energyLut.y;
    vec3 loss=multipleEnabled()?ggxMissing(reflectance,energyLut):vec3(0.);
    vec3 specular=glossy*response+projected*loss;
    vec3 reflected=response+loss;
    diffuse=projected*base*(1.-metalness)*max(1.-reflected,vec3(0.));
    return diffuseOnly ? diffuse : diffuse+specular;
}

// Integrate directional lobes which cannot use the isotropic LTC fit via
// 2x2 Gauss quadrature, including the emitter's solid-angle Jacobian.
// Common layered paint keeps clipped analytical base and coat integrals.
vec3 layeredArea(Light light,vec3 delta,vec3 N,vec3 base,float metal,vec3 f0,
                 float rough,bool extended,bool diffuseOnly,out vec3 diffuse) {
    diffuse=vec3(0.);
    vec3 face=cross(light.cone.xyz,light.axis.xyz);
    vec3 V=normalize(view);
    if(extended && (layer.extra.y!=0. || layer.extra.z>0. || layer.fuzz_color_weight.a>0. || layer.coat_params.y!=0.)) {
        vec3 sum=vec3(0.);
        for(int k=0;k<4;k++) {
            vec3 d=delta+((k&1)==0?-.57735027:.57735027)*light.cone.xyz+
                         ((k&2)==0?-.57735027:.57735027)*light.axis.xyz;
            float inv=inversesqrt(max(.000001,dot(d,d)));
            vec3 L=d*inv;
            vec3 E=vec3(max(0.,-dot(face,L))*inv*inv);
            sum+=opbrEvaluateDirect(N,layerT,layerB,V,L,E,base,metal,rough,
                    weights.y,weights.w,spec.rgb,spec.a,layer,diffuseOnly,weights.x);
#ifdef HYBRID
            diffuse+=diffuseTerm;
#endif
        }
        return sum;
    }
    float cw=extended?layer.coat_color_weight.a:0.;
    float eta=1.;
    if(cw>0.) {
        eta=max(1.0001,layer.coat_params.z);
        float above=1./mix(1.,1./eta,cw);
        float r=(weights.w-above)/max(.001,weights.w+above);
        f0=mix(r*r*spec.rgb*spec.a,base*min(1.,spec.a),metal);
    }
    vec3 response=areaResponse(light,delta,N,base,metal,f0,rough,spec.a>0.,diffuseOnly,diffuse);
    if(cw>0.) {
        vec3 C=layer.coat_normal.w>0.?normalize(layer.coat_normal.xyz):N;
        float nv=max(.0001,dot(C,V)),nl=max(.0001,dot(C,normalize(delta)));
        vec3 tint=opbrCoatTransOneWay(layer.coat_color_weight.rgb,cw,eta,nv)
                 *opbrCoatTransOneWay(layer.coat_color_weight.rgb,cw,eta,nl);
        vec3 pass=tint*(1.-cw*max(opbrFresnelDielectric(nv,1.,eta),opbrFresnelDielectric(nl,1.,eta)));
        vec3 dark=opbrDark(base,layer);
        response=(response+diffuse*(dark-1.))*pass;
        diffuse*=pass*dark;
        if(!diffuseOnly && dot(C,V)>0.) {
            float r=(eta-1.)/(eta+1.);
            vec3 unused;
            response+=cw*areaResponse(light,delta,C,vec3(0.),0.,vec3(r*r),max(.055,layer.coat_params.x),true,false,unused);
        }
    }
    return response;
}
