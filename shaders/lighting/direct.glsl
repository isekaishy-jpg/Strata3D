// Construct a 128-bit prefix without iterating per fragment or shifting by 32.
uvec4 prefixMask(uint count) {
    uvec4 n = uvec4(clamp(ivec4(count)-ivec4(0,32,64,96),0,32));
    return (uvec4(1u) << (n & 31u))-1u-uvec4(equal(n,uvec4(32u)));
}

uvec4 localMask() {
    if (grid.count == grid.distant) return uvec4(0);
    if ((grid.flags & CLUSTERED) == 0u) {
        return prefixMask(grid.count) & ~prefixMask(grid.distant);
    }
    uvec2 pixel = clamp(uvec2(gl_FragCoord.xy),grid.viewport.xy,grid.viewport.xy+grid.viewport.zw-1u);
    float slice = 2.*log2(cameraDepth/camera.forward.w);
    return grid.masks[address(uvec3((pixel-grid.viewport.xy)/grid.tile,uint(clamp(slice,0.,float(SLICES-1u)))))];
}

#ifdef OPTICAL
uvec4 upperMask() {
    if (grid.count<=128u || grid.count==grid.distant) return uvec4(0);
    if ((grid.flags & CLUSTERED)==0u)
        return prefixMask(grid.count-128u) & ~prefixMask(max(grid.distant,128u)-128u);
    uvec2 p=clamp(uvec2(gl_FragCoord.xy),grid.viewport.xy,grid.viewport.xy+grid.viewport.zw-1u);
    float slice=2.*log2(cameraDepth/camera.forward.w);
    uint index=address(uvec3((p-grid.viewport.xy)/grid.tile,uint(clamp(slice,0.,float(SLICES-1u)))));
    return grid.masks[index+dimensions().x*dimensions().y*SLICES];
}
#endif

vec3 evaluateLight(vec3 L,vec3 energy);

layout(set=0,binding=2) uniform sampler2D shadowAtlas;
// A negative config.z encodes the dynamic layer offset in texels.
// Depth is reversed. Combine decoded values before PCF or blocker search.
vec2 shadowDepth(ivec2 at) {
    vec2 d=texelFetch(shadowAtlas,at,0).rg;
#ifdef SPLIT_DEPTH
    if(grid.shadowConfig.z<0.) {
        vec2 b=texelFetch(shadowAtlas,at-ivec2(0,int(grid.shadowConfig.z)),0).rg;
        if(b.x+b.y>d.x+d.y) return b;
    }
#endif
    return d;
}
// Bias follows the rasterized triangle, even when vertex interpolation,
// bevels or normal maps give the lighting normal a different slope.
vec3 receiverPlane;
void prepareReceiver() {
#ifdef RESOLVE_IDS
    receiverPlane=n;
#else
    vec3 plane=cross(dFdx(view),dFdy(view));
    receiverPlane=dot(plane,plane)>1e-28?plane:n;
#endif
}
float occluderVisibility(int idx,vec3 L) {
#ifdef UNSHADOWED
    return 1.;
#else
    if((grid.flags&32u)==0u) return 1.;
    uint range=grid.shadowRanges[idx>>2][idx&3];
    if(range==0u) return 1.;
    int begin=int(range&255u), count=int(range>>8u);
    if(count==6) {
        // Face order is +X -X +Y -Y +Z -Z. Ties match atlas order.
        vec3 d=camera.eye.xyz-view-grid.projections[begin].eye.xyz;
        vec3 a=abs(d);
        int axis=a.x>=max(a.y,a.z)?0:(a.y>=a.z?1:2);
        begin+=axis*2+(d[axis]<0.?1:0);
        count=1;
    }
    vec3 world=camera.eye.xyz-view;
    float inner=0., blend=0.;
    for(int i=begin;i<begin+count;++i) {
        ShadowView m=grid.projections[i];
        vec3 d=world-m.eye.xyz;
        float z=dot(d,m.forward.xyz);
        if(z<=0.) continue;
        bool sun=m.forward.w<0.;
#ifndef STUDIO
        if(sun && grid.shadowConfig.w>0. && dot(view,view)>=grid.shadowConfig.w*grid.shadowConfig.w) return 1.;
#endif
        vec2 clip=vec2(dot(d,m.right.xyz)*m.right.w,dot(d,m.vertical.xyz)*m.vertical.w)/(sun?1.:z);
        if(any(greaterThan(abs(clip),vec2(1.)))) continue;
        float ref=sun?1.+z*m.forward.w:m.forward.w/z;
        if(ref<=0.||ref>1.) continue;
        // Shift each comparison to the receiver plane at that texel.
        // A single slope bias over a wide PCF kernel causes acne or detachment.
        float resolution=float(grid.shadowTiles[i].z);
        vec3 normal=normalize(receiverPlane);
        vec2 gradient=vec2(dot(normal,m.right.xyz)/m.right.w,dot(normal,m.vertical.xyz)/m.vertical.w);
        float denom=dot(normal,sun?m.forward.xyz:d);
        gradient*=abs(denom)>1e-5 ? (sun ? -m.forward.w : m.forward.w)*2./(resolution*denom) : 0.;
        float bias=grid.shadowConfig.y*(sun?.5:2.*ref/m.right.w)*.16/resolution;
        // On smoothed terrain, adjacent facets can rise above this
        // receiver's extrapolated plane. Grow the tolerance only away
        // from the centre of the kernel, in units of shadow depth.
        float relief=0.;
        if(sun && (features&65536u)!=0u) {
            float bend=length(cross(normal,normalize(n)));
            relief=grid.shadowConfig.y*abs(m.forward.w/m.right.w)*2./resolution
                *clamp((.10+1.8*bend)/max(.22,abs(denom)),.1,1.35);
        }
        // The receiver gradient is a depth change per texel. Limiting it
        // to a multiple of the constant bias leaves every outer PCF tap
        // self-shadowed on sloping planes. Bound grazing extrapolation in
        // projection space independently of the user bias instead.
        float planeLimit=sun?8./resolution:max(12.*bias,8.*ref/(resolution*m.right.w));
        ivec2 tile=ivec2(grid.shadowTiles[i].xy);
        vec2 uv=(clip*.5+.5)*resolution-.5;
        ivec2 at=ivec2(floor(uv));
        vec2 f=fract(uv);
        float vis=0.;
#ifndef STUDIO
        if((grid.flags&8388608u)!=0u) {
            float blocker=0.,hits=0.;
            for(int k=0;k<8;k++) {
                float a=float(k)*2.399963;
                ivec2 tap=ivec2(round(uv+vec2(cos(a),sin(a))*sqrt(float(k)+1.)*1.8));
                vec2 z=shadowDepth(tile+clamp(tap,ivec2(0),ivec2(int(resolution)-1)));
                float plane=clamp(dot(gradient,vec2(clamp(tap,ivec2(0),ivec2(int(resolution)-1)))-uv),-planeLimit,planeLimit);
                if(z.x+z.y>ref+bias+plane+relief*length(vec2(tap)-uv)) {blocker+=z.x+z.y;hits++;}
            }
            float mean=blocker/max(hits,1.);
            float gap=sun?mean-ref:(mean-ref)/max(mean,.00001);
            float penumbra=clamp(gap*resolution*.12,1.,7.);
            for(int k=0;k<16;k++) {
                float a=float(k)*2.399963;
                vec2 o=vec2(cos(a),sin(a))*sqrt((float(k)+.5)/16.)*penumbra;
                ivec2 tap=clamp(ivec2(round(uv+o)),ivec2(0),ivec2(int(resolution)-1));
                vec2 z=shadowDepth(tile+tap);
                float delta=clamp(dot(gradient,vec2(tap)-uv),-planeLimit,planeLimit);
                vis+=step(z.x+z.y,ref+bias+delta+relief*length(vec2(tap)-uv))/16.;
            }
        } else
#endif
        {
        ivec4 columns=tile.x+clamp(at.x+ivec4(-1,0,1,2),ivec4(0),ivec4(int(resolution)-1));
        ivec4 rows=tile.y+clamp(at.y+ivec4(-1,0,1,2),ivec4(0),ivec4(int(resolution)-1));
        // Four-by-four separable tent. Fixed offsets also let the driver
        // issue independent fetches while computing the plane correction.
        vec4 wx=vec4(1.-f.x,1.,1.,f.x);
        vec4 wy=vec4(1.-f.y,1.,1.,f.y);
        vec4 dx=gradient.x*(vec4(columns-tile.x)-uv.x);
        vec4 dy=gradient.y*(vec4(rows-tile.y)-uv.y);
        // L1 bounds the distance without a sqrt per tap.
        dx+=abs(vec4(columns-tile.x)-uv.x)*relief;
        dy+=abs(vec4(rows-tile.y)-uv.y)*relief;
        #define PCF(X,Y) { \
            ivec2 o=ivec2(X,Y); \
            vec2 sampleZ=shadowDepth(ivec2(columns[X+1],rows[Y+1])); \
            float correction=clamp(dx[X+1]+dy[Y+1],-planeLimit,planeLimit); \
            vis+=wx[X+1]*wy[Y+1]*step(sampleZ.x+sampleZ.y,ref+bias+correction); }
        #define ROW(Y) PCF(-1,Y) PCF(0,Y) PCF(1,Y) PCF(2,Y)
#ifdef ADAPTIVE_PCF
        // Optional economy filter. The four central samples have unit
        // weight. Only a mixed result requires the outer twelve taps.
        PCF(0,0) PCF(1,0) PCF(0,1) PCF(1,1)
        if(vis>0. && vis<4.) {
            ROW(-1) PCF(-1,0) PCF(2,0) PCF(-1,1) PCF(2,1) ROW(2)
        } else vis*=2.25;
#else
        ROW(-1) ROW(0) ROW(1) ROW(2)
#endif
        #undef ROW
        #undef PCF
        vis/=9.;
        }
#ifndef STUDIO
        float fade=grid.shadowConfig.w;
        if(sun && fade>0.) vis=mix(vis,1.,smoothstep(.85*fade,fade,length(view)));
#endif
        if(blend>0.) return mix(vis,inner,blend);
        float edge=max(abs(clip.x),abs(clip.y));
        if(sun && edge>.88 && i+1<begin+count) {
            inner=vis; blend=1.-smoothstep(.88,1.,edge); continue;
        }
        return vis;
    }
    return 1.;
#endif
}

// Direct diffuse leaving the surface: the GI source (hybrid this frame, forward the next).
vec3 bounceSource=vec3(0.);
float sunVisibility = 1.;
vec3 solarFilter=vec3(1.);
vec3 directLighting(uvec4 mask,vec3 shadingNormal) {
    vec3 sum = vec3(0);
    mask |= prefixMask(grid.distant);
#ifdef OPTICAL
    int words=min(int((grid.count+31u)>>5u),(grid.optics.y&8u)!=0u ? 8 : 4);
    for(int word=0;word<words;word++) {
        if(word==4) mask=upperMask() | prefixMask(max(grid.distant,128u)-128u);
        uint bits=mask[word&3];
#else
    for(int word=0;word<min(4,int((grid.count+31u)>>5u));word++) {
        uint bits = mask[word];
#endif
        while(bits!=0u) {
            int index = 32*word+findLSB(bits);
            bits &= bits-1u;
            Light light = grid.lights[index];
            vec3 L = light.source.xyz;
            vec3 energy=light.rgb.xyz;
            if(index==0) energy*=solarFilter;
            if(uint(index)>=grid.distant) {
                vec3 delta = light.source.xyz-camera.eye.xyz+view;
                float d2 = dot(delta,delta);
                float r2 = light.source.w*light.source.w;
                if(d2>=r2 || d2<1e-12) continue;
                L = delta*inversesqrt(d2);
                float fade = 1.-(d2/r2)*(d2/r2);
#ifdef OPTICAL
                if(light.axis.w>0.) energy*=projectedIntensity(light,-L);
                if(light.cone.w== -2.) {
                    vec3 dx=light.cone.xyz,dy=light.axis.xyz;
                    if(dot(cross(dx,dy),delta)>=0.) continue;
                    if(dot(shadingNormal,delta)+abs(dot(shadingNormal,dx))+abs(dot(shadingNormal,dy))<=0.
                       && (layerId==0u || layer.coat_normal.w<=0.)) continue;
                    float vis=occluderVisibility(index,L);
                    if(vis>0.) {
                        sum+=evaluateArea(light,delta,energy*(fade*fade*vis));
                        bounceSource+=diffuseTerm;
                    }
                    continue;
                }
#endif
                float attenuation = fade*fade/max(d2,.01);
                if(light.cone.w>=0.) attenuation *= smoothstep(light.cone.w,light.rgb.w,dot(-L,light.cone.xyz));
                energy*=attenuation;
            }
            float cosine=dot(shadingNormal,L);
            if(cosine<=0.) {
                bool leaf=(features&16384u)!=0u;
                if(!leaf && !any(greaterThan(transmittedDiffuse,vec3(0.)))) continue;
                // Thin diffuse sheet. Split the incident diffuse budget
                // across hemispheres using a green-biased transmittance.
                vec3 tint=vec3(.28,.37,.16);
                float through=occluderVisibility(index,L)*(index==0?sunVisibility:1.);
                vec3 transmitted=(leaf ? leafAlbedo*tint : transmittedDiffuse)*energy*(-cosine/PI)*through;
                sum+=transmitted;
                bounceSource+=transmitted;
                continue;
            }
            if((features&16384u)!=0u) energy*=vec3(.72,.63,.84);
            if(index==0 && sunVisibility==0.) continue;
            float visibility=occluderVisibility(index,L);
            if(visibility<=0.) continue;
            visibility*=index==0 ? sunVisibility : 1.;
            sum += evaluateLight(L,energy)*visibility;
            bounceSource+=diffuseTerm*visibility;
        }
    }
    return sum;
}
