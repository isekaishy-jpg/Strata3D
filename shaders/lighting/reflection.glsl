// HDR cubemap levels match core.environment.Probe.bake.
// Optional local DFG and planar data precede the fixed weather tail.
vec4 reflectedData(int i) {return uintBitsToFloat(grid.masks[grid.masks.length()-REFLECTION_ROWS+i]);}
// The sun's strength relative to the default (F6, climate row 161): sky radiance follows it as the
// outdoor ambient does. 1 without the outdoors system.
float skyStrength() {
    vec4 c=uintBitsToFloat(grid.masks[grid.masks.length()-CLIMATE_ROWS+161]);
    return (grid.flags&16777216u)!=0u && c.w>0. ? c.x : 1.;
}
vec3 splitSum(vec3 f0,float nv,float rough) {
    vec2 p=clamp(vec2(nv,rough)*16.-.5,vec2(0.),vec2(15.));
    ivec2 a=ivec2(p),b=min(a+1,ivec2(15)); vec2 f=fract(p);
    vec2 x=mix(reflectedData(a.y*16+a.x).xy,reflectedData(a.y*16+b.x).xy,f.x);
    vec2 y=mix(reflectedData(b.y*16+a.x).xy,reflectedData(b.y*16+b.x).xy,f.x);
    vec2 dfg=mix(x,y,f.y);
    return f0*dfg.x+dfg.y;
}
// 256 DFG rows, reflected camera, offsets (sharp cubes, planar, side),
// then the 152-row climate table. Offsets count uvec4s from masks[0].
uvec4 captureOffsets() {return grid.masks[grid.masks.length()-CLIMATE_ROWS-1];}
vec3 halfPixel(uint start,int i) {
    uvec4 v=grid.masks[start+uint(i/2)];
    uvec2 h=(i&1)==0?v.xy:v.zw;
    return vec3(unpackHalf2x16(h.x),unpackHalf2x16(h.y).x);
}
vec3 samplePixels(uint base,int n,vec2 uv) {
    vec2 p=clamp(uv*float(n)-.5,vec2(0.),vec2(n-1));
    ivec2 a=ivec2(p),b=min(a+1,ivec2(n-1)); vec2 f=fract(p);
    return mix(mix(halfPixel(base,n*a.y+a.x),halfPixel(base,n*a.y+b.x),f.x),
               mix(halfPixel(base,n*b.y+a.x),halfPixel(base,n*b.y+b.x),f.x),f.y);
}
vec4 planar(vec3 p,float cone) {
    vec4 x=reflectedData(256),y=reflectedData(257),z=reflectedData(258);
    vec3 q=p-reflectedData(259).xyz;
    float depth=dot(q,z.xyz);
    if(depth<=z.w) return vec4(0.);
    vec2 uv=.5+.5*vec2(dot(q,x.xyz)*x.w,dot(q,y.xyz)*y.w)/depth;
    vec2 edge=min(uv,1.-uv);
    if(min(edge.x,edge.y)<=0.) return vec4(0.);
    uvec4 layoutInfo=captureOffsets();
    int side=int(layoutInfo.w);
    vec3 c=samplePixels(layoutInfo.z,side,uv);
    if(cone>.1) {
        // Four symmetric taps over the projected lobe. Retain local geometry
        // at long range instead of fading a valid capture towards open sky.
        ivec2 mid=ivec2(uv*float(side));
        int r=1+int(cone*2.);
        ivec2 lo=max(ivec2(0),mid-r),hi=min(ivec2(side-1),mid+r);
        vec3 box=halfPixel(layoutInfo.z,lo.y*side+lo.x)+halfPixel(layoutInfo.z,hi.y*side+hi.x)
                +halfPixel(layoutInfo.z,lo.y*side+hi.x)+halfPixel(layoutInfo.z,hi.y*side+lo.x);
        c=mix(c,.25*box,.68*cone);
    }
    return vec4(c,smoothstep(.0,.075,min(edge.x,edge.y)));
}
vec3 probeTexel(int index,bool second) {
    return second ? grid.secondData[index].rgb : grid.probeData[index].rgb;
}
vec3 probeSample(vec3 d,int level,bool second) {
    vec3 a=abs(d);
    vec2 uv;
    int face;
    if(a.x>=max(a.y,a.z)) {
        face=d.x>0.?0:1;
        uv=vec2(d.x>0.?-d.z:d.z,-d.y)/a.x;
    } else if(a.y>=a.z) {
        face=d.y>0.?2:3;
        uv=vec2(d.x,d.y>0.?d.z:-d.z)/a.y;
    } else {
        face=d.z>0.?4:5;
        uv=vec2(d.z>0.?d.x:-d.x,-d.y)/a.z;
    }
    if(level<0) {
        int side=int((second?grid.secondExtent:grid.probeExtent).w);
        int full=16<<(-level);
        uint base=second?captureOffsets().y:captureOffsets().x;
        int pixels=8*(side*side-full*full)+face*full*full;
        return samplePixels(base+uint(pixels/2),full,uv*.5+.5);
    }
    int n=16>>level;
    int start=8*(256-n*n)+face*n*n;
    vec2 p=clamp((uv*.5+.5)*float(n)-.5,vec2(0.),vec2(float(n-1)));
    ivec2 x=ivec2(p), y=min(x+1,ivec2(n-1));
    vec2 f=fract(p);
    vec3 u=mix(probeTexel(start+x.y*n+x.x,second),probeTexel(start+x.y*n+y.x,second),f.x);
    vec3 v=mix(probeTexel(start+y.y*n+x.x,second),probeTexel(start+y.y*n+y.x,second),f.x);
    return mix(u,v,f.y);
}

vec3 boxProbe(vec3 point,vec3 ray,float roughness,bool second) {
    vec3 p=point-(second?grid.secondCenter:grid.probeCenter).xyz;
    vec3 b=(second?grid.secondExtent:grid.probeExtent).xyz;
    if(all(lessThan(abs(p),b))) {
        vec3 dist=(b-p*sign(ray))/max(abs(ray),vec3(1e-7));
        vec3 hit=p+ray*min(dist.x,min(dist.y,dist.z));
        vec3 edge=abs(p)/b;
        ray=mix(normalize(hit),ray,smoothstep(.85,1.,max(edge.x,max(edge.y,edge.z))));
    }
    float level=clamp(roughness,0.,1.)*4.;
    int side=int((second?grid.secondExtent:grid.probeExtent).w);
    if((grid.flags&1048576u)!=0u && side>16 && level<1.) {
        // The first quarter of perceptual roughness spans all sharper
        // levels. Preserve the original levels for wider lobes.
        float extra=float(findMSB(side)-4);
        level=level*(1.+extra)-extra;
    }
    int i=int(floor(level));
    return mix(probeSample(ray,i,second),probeSample(ray,min(i+1,4),second),fract(level));
}

vec3 irradiance(vec3 n,bool second) {
    ivec3 k=ivec3(lessThan(n,vec3(0.)));
    return probeTexel(2046+k.x,second)*n.x*n.x+probeTexel(2048+k.y,second)*n.y*n.y+
           probeTexel(2050+k.z,second)*n.z*n.z;
}

float influence(vec3 point,vec3 center,vec3 extent) {
    vec3 d=(point-center)/max(extent,vec3(.001));
    return 1./(.02+dot(d,d));
}
float probeMix(vec3 p) {
    float a=influence(p,grid.probeCenter.xyz,grid.probeExtent.xyz);
    float b=influence(p,grid.secondCenter.xyz,grid.secondExtent.xyz);
    return b/(a+b);
}
vec3 specProbe(vec3 point,vec3 ray,float roughness) {
    vec3 a=boxProbe(point,ray,roughness,false);
    if((grid.flags&1024u)==0u) return a;
    return mix(a,boxProbe(point,ray,roughness,true),probeMix(point));
}
#ifndef MEDIUM_ALPHA
vec3 diffuseProbe(vec3 n) {
    vec3 a=irradiance(n,false);
    if((grid.flags&1024u)==0u) return a;
    return mix(a,irradiance(n,true),probeMix(camera.eye.xyz-view));
}

#endif
vec3 solarDirection() {
    return grid.distant>0u?grid.lights[0].source.xyz:normalize(vec3(.45,.3,.8));
}

// Analytic phase functions over the shared molecular / aerosol column
// integrals. The table spacing is quadratic in elevation sine. Reflecting
// surfaces use the same sky as the dome, with the disk handled by the
// direct lighting BRDF. No secondary sky march per shaded fragment.
vec4 skyIntegrals(int i) {
    return vec4(climate(i*2).zw,climate(i*2+1).zw);
}
vec3 groundSky(float height,float mu,float roughness) {
    float at=sqrt(clamp(height,0.,1.))*15.;
    int i=min(int(at),14);
    vec4 air=mix(skyIntegrals(i),skyIntegrals(i+1),at-float(i));
    float g=.76-.46*roughness*roughness;
    float q=max(.001,1.+g*g-2.*g*mu);
    float phase=(1.-g*g)*.07957747*inversesqrt(q)/q;
    float warm=1.-smoothstep(.01,.3,solarDirection().y);
    vec3 mie=mix(vec3(1.),vec3(1.75,.76,.29),warm);
    return (17.*skyStrength())*(air.rgb*(.059683104*(1.+mu*mu))+mie*(phase*air.w));
}
vec3 outdoorDiffuse(vec3 normal) {
    // SH2 of the sky (irradiance over pi), when the outdoors system provides it (F2 stage A).
    if(climate(152).w>0.) {
        vec3 n=normal;
        vec3 r=climate(152).rgb*.282095+climate(153).rgb*(.488603*n.y)+climate(154).rgb*(.488603*n.z)
            +climate(155).rgb*(.488603*n.x)+climate(156).rgb*(1.092548*n.x*n.y)+climate(157).rgb*(1.092548*n.y*n.z)
            +climate(158).rgb*(.315392*(3.*n.z*n.z-1.))+climate(159).rgb*(1.092548*n.x*n.z)
            +climate(160).rgb*(.546274*(n.x*n.x-n.y*n.y));
        return max(r,vec3(0.));
    }
    vec3 upper=climate(54).rgb;
    vec3 ground=upper*vec3(.2,.19,.17);
    return mix(ground,upper,clamp(.5+.5*normal.y,0.,1.));
}
vec3 outdoorSpecular(vec3 r,float roughness) {
    vec3 upper=climate(54).rgb;
    float blur=roughness*roughness;
    float cosSun=clamp(dot(solarDirection(),r),-1.,1.);
    vec3 sky=groundSky(max(0.,r.y),cosSun,roughness);
    vec4 haze=climate(55);
    vec3 horizon=haze.rgb;
    // Smear the sun lobe into the diffuse sky under thick overcast.
    sky=mix(sky,upper,haze.w);
    float above=smoothstep(-.035-.32*blur,.065+.32*blur,r.y);
    horizon=mix(horizon,upper,roughness*(2.-roughness));
    sky=mix(sky,upper,blur);
    sky=mix(horizon,sky,smoothstep(.0,.15+blur,abs(r.y)));
    vec3 ground=mix(upper*vec3(.18,.16,.13),horizon,.36*(1.-blur)*pow(max(0.,1.-abs(r.y)),6.));
    return mix(ground,sky,above);
}
