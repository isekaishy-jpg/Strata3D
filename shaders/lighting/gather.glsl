vec4 GATHER_NAME(vec3 N,vec3 V,ivec2 pos,float z,vec3 view) {
    ivec2 lo=ivec2(grid.viewport.xy), hi=lo+ivec2(grid.viewport.zw);

    const float radius=.85;
    float pixel=z*camera.eye.w;
    float reach=min(radius/pixel,float(grid.viewport.w)*.28);
    if(reach<1.) return vec4(0,0,0,1);
    bool reference=(grid.flags&4096u)!=0u;
    bool interleaved=(grid.flags&8192u)!=0u;
    int slices=GATHER_SLICES;
    int steps=GATHER_STEPS;
    float jitter=interleaved?phaseNoise(pos/2):.125;
    bool aoEnabled=(grid.flags&16384u)==0u;
    bool sectors=(grid.flags&BITMASK_AO)!=0u;
    bool gi=(grid.flags&NO_GI)==0u;
    float invSteps=1./float(steps);
    float accessible=0., full=0., blocked=0.;
    vec3 bounce=vec3(0.);
    for(int i=0;i<slices;++i) {
        float angle=PI*(float(i)+jitter)/float(slices);
        const vec2 axes[5]=vec2[5](vec2(0.9969173337,0.0784590957),vec2(0.7604059656,0.6494480483),vec2(0.2334453639,0.9723699204),vec2(-0.3826834324,0.9238795325),vec2(-0.8526401644,0.5224985647));
        vec2 axis=slices==5 ? axes[i] : vec2(cos(angle),sin(angle));
        vec3 plane=camera.right.xyz*axis.x-camera.vertical.xyz*axis.y;
        vec3 tangent=normalize(plane-V*dot(V,plane));
        vec2 proj=vec2(max(0.,dot(V,N)),dot(tangent,N));
        float magnitude=length(proj);
        if(magnitude<1e-5) continue;
        bool integral=aoEnabled && !sectors;
        float a=integral ? atan(proj.y,proj.x) : 0.;
        for(int side=-1;side<=1;side+=2) {
            float signDir=float(side);
            float limit=a+signDir*PI*.5;
            float low=integral ? -signDir*proj.y/magnitude : 0., horizon=low;
            uint mask=0u;
            for(int j=1;j<=steps;++j) {
                float t=float(j)*invSteps;
                ivec2 offset=ivec2(round(signDir*axis*(1.+(reach-1.)*t*t)));
                ivec2 q=pos+offset;
                if(any(lessThan(q,lo))||any(greaterThanEqual(q,hi))) break;
                float footprint=reach*t*t;
                vec4 s=footprint>36.?texelFetch(quarterDepth,q/4,0):
                       footprint>12.?texelFetch(halfDepth,q/2,0):INCIDENT_AT(q);
                // Reject unrelated foregrounds in a coarse footprint.
                if(footprint>12. && abs(s.a-z)>radius*.7) {s=INCIDENT_AT(q);footprint=0.;}
                if(s.a<=0.) continue;
                vec3 delta=(camera.right.xyz*float(offset.x)-camera.vertical.xyz*float(offset.y))*camera.eye.w*s.a
                           +view*(1.-s.a/z);
                float d2=dot(delta,delta);
                float nDelta=dot(N,delta);
                // A reduced nearest sample can originate anywhere in
                // its footprint. Bound its possible receiver-plane error.
                float uncertainty=footprint>36. ? 3. : (footprint>12. ? 1. : 0.);
                if(d2<1e-8||d2>=radius*radius||nDelta<z*.00045+uncertainty*1.414214*camera.eye.w*s.a) continue;
                float d=sqrt(d2);
                float cosine=nDelta/d;
                // Keep the tangent plane open despite FP16 depth quantization.
                if(cosine<=.015) continue;
                float falloff=1.-smoothstep(radius*.35,radius,d);
                float h=dot(delta,V);
                if(integral) horizon=max(horizon,mix(low,clamp(h/d,-1.,1.),falloff));
                if((!sectors&&!gi) || mask==0xffffffffu) continue;
                float w=sqrt(max(1e-8,d2-h*h));
                int first=sector(h-.12,w);
                int last=sector(h,w);
                uint interval=(0xffffffffu<<first)&(0xffffffffu>>(31-last));
                float weight=float(bitCount(interval&~mask))*cosine*falloff;
                mask|=interval;
                blocked+=weight;
                if(gi) bounce+=weight*min(s.rgb,vec3(16.));
            }
            if(integral) {
                full+=magnitude*arc(limit,a);
                accessible+=magnitude*arc(signDir*acos(clamp(horizon,-1.,1.)),a);
            }
        }
    }
    float scale=1./(32.*float(slices));
    float ao=!aoEnabled ? 1. : sectors ? 1.-blocked*scale : (full>1e-5 ? accessible/full : 1.);
    return vec4(bounce*scale,clamp(ao,0.,1.));
}


#undef GATHER_NAME
#undef GATHER_SLICES
#undef GATHER_STEPS
