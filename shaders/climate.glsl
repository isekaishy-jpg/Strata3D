// Optional fixed tail of the light buffer. Allocated for outdoor views only.
bool outdoors() {return (grid.flags&16777216u)!=0u;}
vec4 climate(int i) {return uintBitsToFloat(grid.masks[grid.masks.length()-CLIMATE_ROWS+i]);}
// The water grid's vertex spacing at a rest point (F8): the grid (radius, side in row 163) is
// centred on `centre` with spacing growing as a(0.055 + 0.945a^4) toward its edge; two Newton
// steps invert that per axis. 0 without the row.
float oceanSpacing(vec2 rest,vec2 centre) {
    vec4 g=climate(163);
    if(g.y<=0.) return 0.;
    vec2 q=min(abs(rest-centre)/g.x,vec2(1.));
    vec2 a=min(q/.055,pow(q/.945,vec2(.2)));
    for(int i=0;i<2;i++) {
        vec2 a4=a*a*a*a;
        a-=(a*(.055+.945*a4)-q)/(.055+4.725*a4);
    }
    vec2 a4=a*a*a*a;
    return 2.*g.x/g.y*(.055+4.725*max(a4.x,a4.y));
}
void displaceOcean(inout vec3 world,out vec3 normal,float seconds,vec2 centre) {
    vec3 dx=vec3(1,0,0),dz=vec3(0,0,1),origin=world;
    float spacing=oceanSpacing(origin.xz,centre);
    for(int i=0;i<4;i++) {
        vec4 w=climate(32+i);
        // Trains shorter than about four grid spacings would alias in the geometry: their
        // displacement fades out there (their slope stays in the per-pixel normal).
        vec2 amp=climate(36+i).xy*(spacing>0.?smoothstep(2.,4.,6.2831853/(w.z*spacing)):1.);
        float phase=dot(origin.xz,w.xy)*w.z-w.w*seconds;
        float s=sin(phase),c=cos(phase);
        vec3 dir=vec3(w.x,0,w.y);
        vec3 h=-dir*amp.y*s+vec3(0,amp.x*c,0);
        dx+=h*(w.z*w.x); dz+=h*(w.z*w.y);
        world+=dir*(amp.y*c)+vec3(0,amp.x*s,0);
    }
    normal=normalize(cross(dz,dx));
}
void oceanVertex(inout vec3 world,out vec3 normal) {
    displaceOcean(world,normal,grid.environment.z,camera.eye.xz);
}
float cloudCell(ivec2 p) {
    return climate(72+4*(p.y&15)+((p.x&15)>>2))[p.x&3];
}
float cloudTile(vec2 uv) {
    ivec2 p=ivec2(floor(uv));
    vec2 f=smoothstep(0.,1.,fract(uv));
    return mix(mix(cloudCell(p),cloudCell(p+ivec2(1,0)),f.x),
               mix(cloudCell(p+ivec2(0,1)),cloudCell(p+ivec2(1,1)),f.x),f.y);
}
float shadowCell(ivec2 p) {
    uvec4 bits=grid.masks[grid.masks.length()-80+(p.y&15)];
    return float((bits[(p.x&15)>>2]>>(8*(p.x&3)))&255u)/255.;
}
float cloudShadow(vec3 world,vec3 sun) {
    vec4 info=climate(40);
    float dist=(info.z-world.y)/max(.01,sun.y);
    if(dist<=0.) return 0.;
    float scale=climate(53).x;
    vec2 uv=(world.xz+dist*sun.xz-info.xy*grid.environment.z)*(scale>0.?scale:.00063);
    ivec2 p=ivec2(floor(uv));
    vec2 f=smoothstep(0.,1.,fract(uv));
    return mix(mix(shadowCell(p),shadowCell(p+ivec2(1,0)),f.x),
               mix(shadowCell(p+ivec2(0,1)),shadowCell(p+1),f.x),f.y)*smoothstep(.01,.12,sun.y);
}
float upperCloud(vec3 world,vec3 ray,float footprint) {
    vec4 info=climate(40);
    float dist=(info.z*2.9-world.y)/ray.y;
    if(dist<=0.) return 0.;
    vec2 uv=(world.xz+dist*ray.xz-info.xy*(grid.environment.z*1.75))*vec2(.00043,.0019);
    return smoothstep(.35,.84,cloudTile(uv))*clamp(climate(43).z,0.,1.)*
        (1.-smoothstep(.2,1.,footprint*8.))*smoothstep(.01,.12,abs(ray.y));
}
float clouds(vec3 p,vec3 ray,float footprint,int steps) {
    vec4 info=climate(40);
    float dist=(info.z-p.y)/ray.y;
    if(dist<=0.) return 0.;
    vec2 pos=(p.xz+dist*ray.xz-info.xy*grid.environment.z)*.00063;
    float density=0.,amp=.5;
    for(int j=0;j<steps;j++) {
        float fade=smoothstep(.25,1.,footprint);
        if(fade>=1.) break;
        density+=amp*(cloudTile(pos)-.5)*(1.-fade);
        pos=mat2(1.65,1.25,-1.25,1.65)*pos+5.31;
        amp*=.5; footprint*=2.07;
    }
    return smoothstep(.48,.68,density+info.w)*smoothstep(.01,.12,abs(ray.y));
}
#ifdef MEDIUM_FRAGMENT
#include "lighting/media.glsl"
vec3 skyPath(vec3 sky){
    return hasMedium()?applyMedium(sky,gl_FragCoord.xy,mediumRow(1u).y):sky;
}
#endif
// A single medium definition on both sides of the displaced interface.
vec3 extinction() {return max(vec3(.001),vec3(climate(38).zw,climate(39).z));}
vec3 deepLight() {
    uint rgb=floatBitsToUint(climate(39).w);
    float sun=grid.distant>0u?grid.lights[0].source.y:.5;
    return vec3((uvec3(rgb)>>uvec3(0,10,20))&1023u)/1023.*mix(.055,1.,smoothstep(-.15,.115,sun));
}
bool belowSea() {
    return outdoors() && climate(43).y>.5 && (grid.flags&134217728u)==0u && camera.eye.y<climate(52).x;
}
vec3 waterPath(vec3 colour,float meters,vec3 source) {
    return mix(source,colour,exp(-extinction()*max(0.,meters)));
}
// Receivers visible under the interface terminate the eye segment. For
// exiting rays the ocean fragment provides the displaced intersection.
vec3 aerial(vec3 colour,vec3 delta) {
    if(belowSea()) {
        float d=length(delta);
        float h=max(0.,climate(52).x-camera.eye.y-.5*delta.y);
        vec3 scatter=deepLight()*(.34+.66*exp(-.31*h));
        // Project a pair of drifting wave bands along the light. Integrate
        // at the segment midpoint and suppress near-eye modulation.
        vec3 mid=camera.eye.xyz+.5*delta;
        if(grid.distant>0u && grid.lights[0].source.y>.02) {
            vec3 sun=grid.lights[0].source.xyz;
            vec2 beam=mid.xz+h*sun.xz/max(.35,sun.y);
            float t=grid.environment.z;
            float shafts=sin(dot(beam,vec2(1.3,.72))+t+sin(beam.y*1.75-.41*t));
            scatter*=1.+.19*shafts*exp(-.25*h)*smoothstep(.05,.46,sun.y);
        }
        // Suspended matter forward scattering in the first few metres.
        if(grid.distant>0u && d>.001) {
            float mu=max(0.,dot(delta/d,grid.lights[0].source.xyz));
            scatter+=vec3(.06,.105,.112)*pow(mu,12.)*exp(-h*.35)*smoothstep(.0,.3,grid.lights[0].source.y);
        }
        return waterPath(colour,d,scatter);
    }
#ifdef MEDIUM_FRAGMENT
    if(hasMedium()) return applyMedium(colour,gl_FragCoord.xy,dot(delta,camera.forward.xyz));
#endif
    vec4 a=climate(41),b=climate(42);
    float h=max(0.,a.y);
    float dy=clamp(delta.y*h,-16.,16.);
    float density=max(a.x,0.)*exp(clamp(-camera.eye.y*h,-16.,16.));
    float optical=density*length(delta)*(abs(dy)<.0001?1.:(1.-exp(-dy))/dy);
    vec3 tr=exp(-optical*vec3(.85,1.,1.25));
    vec3 fog=b.rgb*(.04+max(0.,grid.lights[0].source.y));
    return mix(fog,colour,tr);
}

#ifdef SUN_RECEIVER
void prepareSun(vec3 N) {
        if(outdoors() && grid.distant>0u && grid.lights[0].source.y>.01 && (dot(N,grid.lights[0].source.xyz)>0. || (features&16384u)!=0u || any(greaterThan(transmittedDiffuse,vec3(0.))))) {
            vec3 sun=grid.lights[0].source.xyz,p=camera.eye.xyz-view;
            sunVisibility*=1.-clamp(climate(41).z,0.,1.)*cloudShadow(p,sun);
            float h=climate(42).w-p.y;
            // Only transmitted sunlight focuses. Local lamps keep their spectrum.
            if(h>0. && climate(43).y>.5) {
                vec2 q=p.xz+h*sun.xz/max(.35,sun.y);
                float t=grid.environment.z;
                vec2 bend=sin(q.yx*3.-t*.82)+.52*sin(q*7.3+t*.57);
                vec2 c=sin(q*vec2(5.,6.)+t+bend);
                float ridge=1.-smoothstep(.01,.19,abs(c.x+c.y));
                float focus=(ridge-.1)*smoothstep(.05,.58,h)*exp(-.21*h)*sun.y;
                solarFilter=exp(-extinction()*h/max(.55,sun.y))*(1.+focus);
            }
        }
}
#endif
