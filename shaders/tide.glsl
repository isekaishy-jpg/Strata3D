// Coastal environment. Only enabled for a station batch with a baked light map.
// Time in seconds comes from environment.z. The two unlit variants are sky and sea.
float hash21(vec2 p) {
    vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
    a+=dot(a,a.yzx+33.33);
    return fract((a.x+a.y)*a.z);
}
float surfNoise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),
               mix(hash21(i+vec2(0,1)),hash21(i+vec2(1)),f.x),f.y);
}
const vec3 mist=vec3(.88,1.25,1.52);
vec3 daySky(vec3 d,float time) {
    vec3 sky=mix(mist,vec3(.033,.215,.52),1.-exp(-5.9*max(0.,d.y)));
    float sun=max(0.,dot(d,normalize(vec3(-1.25,1.,-.82))));
    sky+=vec3(1.,.77,.46)*(.65*pow(sun,8.)+1.6*pow(sun,80.)+20.*smoothstep(.99955,.9997,sun));
    vec2 p=d.xz*1.55/max(.045,d.y+.035)+vec2(.016*time,0.);
    float f=surfNoise(p)*.49+surfNoise(p*2.7)*.24+surfNoise(p*6.3)*.14+surfNoise(p*15.)*.08+surfNoise(p*35.)*.05;
    float cloud=smoothstep(.536,.72,f)*smoothstep(.012,.16,d.y);
    return mix(sky,vec3(2.1,2.02,1.94)*(.35+f*f),cloud*.86);
}
float sunLight(vec3 p) {
    vec2 texel=(p.xz+p.y*vec2(1.25,.82)+40.)*24.;
    if(any(lessThan(texel,vec2(2)))||any(greaterThan(texel,vec2(2046)))) return 1.;
    vec2 w=fract(texel);
    float lit=0.;
    for(int i=-1;i<=1;i++) for(int j=-1;j<=1;j++) {
        vec2 v=clamp(1.5-abs(vec2(i,j)+.5-w),0.,1.);
        vec2 rg=texelFetch(ormMap,ivec3(ivec2(texel)+ivec2(i,j),0),0).rg;
        float h=dot(rg,vec2(256.,1.))*255./1024.-12.;
        lit+=v.x*v.y*step(h,p.y+.054);
    }
    return lit*.25;
}
vec3 waves(vec3 p,vec3 V,float t,float light) {
    vec2 q=p.xz*vec2(.75,2.4);
    float a=surfNoise(q+vec2(.28,.92)*t);
    float b=surfNoise(q*2.53-vec2(.6,1.1)*t);
    float c=surfNoise(q*.32-vec2(.12,.31)*t);
    vec3 n=normalize(vec3((b-.5)*.22,1.,(a-.5)*.34+(c-.5)*.25));
    float grazing=pow(1.-clamp(dot(n,V),0.,1.),4.);
    vec3 sea=mix(vec3(.005,.093,.13),vec3(.012,.42,.41),c*.75+a*.25);
    float trail=exp(-abs(p.x)*.33)*(1.-smoothstep(0.,12.,p.z))*min(grid.environment.w-1.,1.);
    float foam=smoothstep(.78,.925,a*.48+b*.18+c*.34+trail*.13);
    // A V-shaped wake travels with the pilot launch. Break it up with the same
    // noise field that forms crests so the two kinds of foam meet continuously.
    float voyage=max(grid.environment.w-2.,0.);
    float boat=-6.+3.*(voyage-1.+1./(1.+voyage));
    float aft=boat+6.-p.x;
    float edge=abs(p.z-51.)-1.45-.21*aft;
    float wake=exp(-abs(edge+.8*(a-.5))*.99)*smoothstep(0.,3.,aft)*(1.-smoothstep(7.,29.,aft));
    wake*=smoothstep(0.,1.3,voyage)*(1.-smoothstep(43.,54.,boat));
    foam+=smoothstep(.46,.88,wake*.54+a*.24+b*.21)*wake;
    vec3 col=mix(sea,vec3(.52,.85,1.),grazing*.82)+vec3(.92,1.2,1.22)*foam;
    float glint=max(dot(reflect(-V,n),normalize(vec3(-1.25,1.,-.82))),0.);
    return col*(.36+.64*light)+vec3(4.,3.5,2.)*pow(glint,220.)*light;
}
vec3 haze(vec3 rgb,float d) {
    float f=max(d-9.,0.);
    return mix(rgb,mist,1.-exp(-.00051*d-.000019*f*f-.000003*max(d-43.,0.)*f*f));
}
