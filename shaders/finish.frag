#version 450
#extension GL_GOOGLE_include_directive : require
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=1,binding=0) uniform sampler2D extra;
layout(set=2,binding=0) uniform sampler2D meter;
layout(set=3,binding=0) uniform sampler2D strip;
layout(push_constant) uniform Settings {
    vec4 grade,lens,limits,focus,outputSize;
    uvec4 flags;
} pc;
layout(location=0) out vec4 result;
vec3 tap(vec2 uv) {return textureLod(scene,uv,0.).rgb;}
#ifdef FINISH
#include "tone.glsl"
#include "grain.glsl"
// Packed N x N x N linear LUT with N blue slices across the strip.
// Hardware bilinear within each slice, explicit interpolation in blue.
vec3 gradeLut(vec3 p) {
    float n=float(textureSize(strip,0).y);
    vec3 q=clamp(p,0.,1.)*(n-1.);
    vec2 uv=(q.xy+.5)/n;
    uv.x=(uv.x+floor(q.z))/n;
    vec2 next=uv+vec2(step(q.z,n-1.00001)/n,0.);
    return mix(textureLod(strip,uv,0.).rgb,textureLod(strip,next,0.).rgb,fract(q.z));
}
void main() {
    vec2 uv=gl_FragCoord.xy*pc.outputSize.xy;
    vec4 value=textureLod(scene,uv,0.);
    if(value.a<=0.) {result=vec4(0.);return;}
    vec3 c=value.rgb/value.a;
    if(pc.lens.z>0.) {
        vec2 d=1./vec2(textureSize(scene,0));
        vec3 avg=.25*(tap(uv+d*vec2(1,0))+tap(uv-d*vec2(1,0))+tap(uv+d*vec2(0,1))+tap(uv-d*vec2(0,1)));
        c+=clamp(c-avg,-.25*c,.25*c)*pc.lens.z;
    }
    if(pc.lens.x>0.) c+=pc.lens.x*textureLod(extra,uv,0.).rgb;
    c*=max(0.,pc.outputSize.z);
    if((pc.flags.y&1u)!=0u) c*=texelFetch(meter,ivec2(0),0).x;
    vec2 d=uv*2.-1.;
    c*=max(0.,1.-pc.grade.w*dot(d,d)*.5);
    c*=vec3(1.+pc.grade.z,1.,1.-pc.grade.z);
    c=mix(vec3(dot(c,vec3(.2126,.7152,.0722))),c,pc.grade.x);
    c=max(vec3(0.),(c-.18)*pc.grade.y+.18);
    if(pc.flags.z==2u) {
        c=min(c,vec3(64.));
        c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    } else if(pc.flags.z==1u) c=c/(1.+c);
    bool lut=(pc.flags.y&2u)!=0u;
    if(pc.flags.z==3u && !lut) {
        c=agx_encoded(c);
        if(pc.lens.w>0.) c=filmGrain(c,gl_FragCoord.xy,pc.lens.w,pc.outputSize.w);
        result=vec4(c,value.a);return;
    }
    if(pc.flags.z>=3u) c=pc.flags.z==3u?agx(c):neutral(c);
    if(lut) c=gradeLut(c);
    if(pc.flags.z>=3u) c=encode(c);
    else if(pc.flags.z!=0u) c=pow(c,vec3(1./2.2));
    if(pc.lens.w>0.) c=filmGrain(c,gl_FragCoord.xy,pc.lens.w,pc.outputSize.w);
    result=vec4(c,value.a);
}
#else
// A bounded stratified log-luminance histogram. One invocation per view.
// Previous exposure is sampled on-device, never read back for adaptation.
float exposure() {
    float sums[32]; int bins[32]; for(int i=0;i<32;i++) {bins[i]=0;sums[i]=0.;}
    int n=0;
    for(int y=0;y<16;y++) for(int x=0;x<16;x++) {
        vec2 uv=(vec2(x,y)+.5)/16.;
        vec4 c=textureLod(scene,uv,0.);
        if(c.a<=.001) continue;
        float l=dot(c.rgb/c.a,vec3(.2126,.7152,.0722));
        int k=int(clamp(16.+log2(max(1e-5,l))*2.,0.,31.));
        sums[k]+=log2(max(1e-5,l)); bins[k]++; n++;
    }
    float sum=0.; int prefix=0;
    for(int i=0;i<32;i++) {
        int a=max(prefix,n/10);prefix+=bins[i];
        int b=min(prefix,n-n/10);
        if(b>a) sum+=float(b-a)*sums[i]/float(bins[i]);
    }
    float target=n>0?clamp(pc.limits.z/exp2(sum/float(n-2*(n/10))),pc.limits.x,pc.limits.y):1.;
    return pc.flags.w==0u?target:mix(texelFetch(extra,ivec2(0),0).x,target,pc.limits.w);
}
void main() {
    if(pc.flags.x==1u) {result=vec4(exposure());return;}
    vec2 uv=gl_FragCoord.xy*pc.outputSize.xy;
    vec2 d=1./vec2(textureSize(scene,0));
    // Lens (F7). focus: x focus distance (m), y blur radius at infinity, w its cap (full-resolution
    // pixels; y 0 is no depth of field), z shutter. Depth is the motion buffer's alpha (view metres).
    vec2 ratio=pc.grade.xy;
    if(pc.flags.x==6u) {
        // Prefilter at half resolution: four scene texels, weighted against fireflies, and the
        // signed blur (negative nearer than focus) with the larger magnitude of the four.
        vec3 sum=vec3(0.);float weight=0.,near=0.,far=0.;
        for(int k=0;k<4;k++) {
            vec3 c=tap(uv+d*(vec2(k&1,k>>1)-.5));
            float w=1./(1.+max(c.r,max(c.g,c.b)));
            sum+=c*w;weight+=w;
        }
        // The four depths in one gather of the motion buffer's alpha.
        vec4 z=textureGather(extra,clamp(uv*ratio+pc.grade.zw*d,d,ratio-d),3);
        for(int k=0;k<4;k++) {
            float coc=z[k]>0.?clamp(pc.focus.y*(1.-pc.focus.x/z[k]),-pc.focus.w,pc.focus.w):pc.focus.w;
            near=min(near,coc);far=max(far,coc);
        }
        result=vec4(sum/max(weight,1e-6),-near>far?near:far);return;
    }
    if(pc.flags.x==7u) {
        // Disk gather at half resolution over the largest blur, rings about two texels apart (up to
        // three rings, 49 taps; 8 per ring per ring index). A tap
        // counts for the background when both it and the centre are blurred that far, for the
        // foreground when its own blur reaches the centre, so near blur spreads over sharp pixels.
        vec4 centre=textureLod(scene,uv,0.);
        float radius=.5*pc.focus.w,own=.5*centre.a;
        int rings=int(clamp(ceil(radius*.5),1.,3.));
        float margin=max(1.,radius/float(rings));
        vec4 back=vec4(0.),front=vec4(0.);
        for(int ring=0;ring<=rings;ring++) {
            int n=ring==0?1:8*ring;
            float dist=radius*float(ring)/float(rings);
            for(int j=0;j<n;j++) {
                float a=(float(j)+.5*float(ring&1))*6.2831853/float(n);
                vec4 s=ring==0?centre:textureLod(scene,uv+d*dist*vec2(cos(a),sin(a)),0.);
                float blur=.5*s.a;
                float bw=clamp((max(min(own,blur),0.)-dist+margin)/margin,0.,1.);
                // Only taps blurred by more than about a pixel are foreground; sharp ones stay sharp.
                float fw=clamp((-blur-dist+margin)/margin,0.,1.)*smoothstep(.5,1.5,-blur);
                back+=vec4(s.rgb,1.)*bw;front+=vec4(s.rgb,1.)*fw;
            }
        }
        float alpha=clamp(front.a*3.14159265/float(1+4*rings*(rings+1)),0.,1.);
        vec3 b=back.a>0.?back.rgb/back.a:centre.rgb;
        vec3 f=front.a>0.?front.rgb/front.a:b;
        result=vec4(mix(b,f,alpha),alpha);return;
    }
    if(pc.flags.x==5u) {
        vec2 tapAt=clamp(uv*ratio+pc.grade.zw*d,.5*d,ratio-.5*d);
        vec4 mv=textureLod(extra,tapAt,0.);
        mv.xy=(mv.xy+pc.outputSize.zw)/ratio;
        vec4 colour=textureLod(scene,uv,0.);
        if(pc.focus.y>0.) {
            // Composite: the pixel's own blur (sharp below a pixel) joined with the foreground's
            // coverage, from the half-resolution result: one bilinear tap where the pixel stays sharp,
            // a tent of four where it blurs (smoothing the gather's rings).
            // (The first tap is issued with the depth read; fetching only after the test is slower.)
            vec4 blurred=textureLod(meter,uv,0.);
            float coc=mv.a>0.?clamp(pc.focus.y*(1.-pc.focus.x/mv.a),-pc.focus.w,pc.focus.w):pc.focus.w;
            float own=smoothstep(1.,3.,abs(coc));
            if(own>0. || blurred.a>0.) {
                vec2 q=.5/vec2(textureSize(meter,0));
                blurred=.25*(textureLod(meter,uv+q,0.)+textureLod(meter,uv-q,0.)+textureLod(meter,uv+vec2(q.x,-q.y),0.)+textureLod(meter,uv+vec2(-q.x,q.y),0.));
            }
            colour.rgb=mix(colour.rgb,blurred.rgb,own+blurred.a-own*blurred.a);
        }
        result=colour;return;
    }
    // Motion blur (F7), after McGuire et al. 2012. Velocities are half the displacement over the
    // exposure (shutter × the frame's motion), in output pixels, at most one 16-pixel tile.
    if(pc.flags.x==8u) {
        // Tile maximum: the largest half-velocity among the tile's 16×16 pixels, three gathers per
        // 2×2 block of the motion buffer. Its z is the prior depth: zero means no history (the
        // velocity is then meaningless), so those pixels count as still.
        vec2 full=vec2(textureSize(extra,0)),texel=1./full;
        vec2 base=floor(gl_FragCoord.xy)*16.;
        vec2 best=vec2(0.);float most=0.,least=1e9;
        for(int y=0;y<8;y++) for(int x=0;x<8;x++) {
            vec2 at=(base+vec2(2*x+1,2*y+1))*texel*ratio;
            vec4 vx=textureGather(extra,at,0),vy=textureGather(extra,at,1),vz=textureGather(extra,at,2);
            for(int k=0;k<4;k++) {
                vec2 v=vz[k]>0.?vec2(vx[k],vy[k]):vec2(0.);float l=dot(v,v);
                if(l>most) {most=l;best=v;}
                least=min(least,l);
            }
        }
        best=best/ratio*(.5*pc.focus.z);
        float len=length(best);
        if(len>16.) best*=16./len;
        // w: the tile's smallest half-speed (for the uniform-motion fast path).
        result=vec4(best,min(len,16.),min(sqrt(least)/ratio.x*(.5*pc.focus.z),16.));return;
    }
    if(pc.flags.x==9u) {
        // Neighbourhood maximum over the tile and its eight neighbours, and their smallest speed.
        ivec2 at=ivec2(gl_FragCoord.xy),size=textureSize(scene,0);
        vec4 best=vec4(0.);float least=1e9;
        for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
            vec4 t=texelFetch(scene,clamp(at+ivec2(x,y),ivec2(0),size-1),0);
            if(t.z>best.z) best.xyz=t.xyz;
            least=min(least,t.w);
        }
        result=vec4(best.xyz,least);return;
    }
    if(pc.flags.x==10u) {
        // Reconstruction: static neighbourhoods pass through; otherwise jittered taps along the
        // neighbourhood's velocity, weighted so a nearer tap smears over the pixel within its own
        // blur, a farther one shows only within the pixel's blur, and two moving together blend. The
        // tap count follows the streak's length (about one per 2.7 px, 2 to 10), uniform per tile.
        vec4 colour=textureLod(scene,uv,0.);
        vec4 nb=texelFetch(meter,ivec2(gl_FragCoord.xy)/16,0);
        if(nb.z<.5) {result=colour;return;}
        vec2 tapAt=clamp(uv*ratio+pc.grade.zw*d,.5*d,ratio-.5*d);
        vec4 mv=textureLod(extra,tapAt,0.);
        vec2 vc=mv.z>0.?(mv.xy+pc.outputSize.zw)/ratio*(.5*pc.focus.z):vec2(0.);
        float lc=min(length(vc),16.),zc=mv.a>0.?mv.a:1e6;
        float jitter=fract(52.9829189*fract(dot(gl_FragCoord.xy,vec2(.06711056,.00583715))))-.5;
        float own=1./max(lc,.5);
        vec4 sum=vec4(colour.rgb*own,own);
        int taps=int(clamp(ceil(.75*nb.z),2.,10.));
        if(nb.z-nb.w<1.) {
            // Uniform motion over the neighbourhood: depth order cannot change the result, so the
            // taps are a plain average along the velocity, without reading motion at each.
            vec3 sum=colour.rgb;
            for(int i=0;i<taps;i++) sum+=textureLod(scene,uv+d*nb.xy*mix(-1.,1.,(float(i)+jitter+1.)/float(taps+1)),0.).rgb;
            result=vec4(sum/float(taps+1),colour.a);return;
        }
        for(int i=0;i<taps;i++) {
            float t=mix(-1.,1.,(float(i)+jitter+1.)/float(taps+1));
            vec2 p=uv+d*nb.xy*t;
            float dist=abs(t)*nb.z;
            vec4 m=textureLod(extra,clamp(p*ratio+pc.grade.zw*d,.5*d,ratio-.5*d),0.);
            float ly=m.z>0.?min(length(m.xy/ratio*(.5*pc.focus.z)),16.):0.,zy=m.a>0.?m.a:1e6;
            float front=clamp(1.-(zy-zc)/(.02*min(zc,zy)+.01),0.,1.);
            float back=clamp(1.-(zc-zy)/(.02*min(zc,zy)+.01),0.,1.);
            float w=front*clamp(1.-dist/max(ly,.5),0.,1.)+back*clamp(1.-dist/max(lc,.5),0.,1.)+
                2.*(1.-smoothstep(.95*ly,1.05*ly,dist))*(1.-smoothstep(.95*lc,1.05*lc,dist));
            sum+=vec4(textureLod(scene,p,0.).rgb*w,w);
        }
        result=vec4(sum.rgb/sum.a,colour.a);return;
    }
    vec2 h=pc.flags.x==4u?d*.8:d*.5;
    vec3 colour=(tap(uv+h)+tap(uv-h)+tap(uv+vec2(-h.x,h.y))+tap(uv+vec2(h.x,-h.y)))*.25;
    if(pc.flags.x==2u) {
        float peak=max(colour.r,max(colour.g,colour.b));
        colour*=max(0.,peak-pc.lens.y)/max(.0001,peak);
    }
    if(pc.flags.x==4u) colour=mix(textureLod(extra,uv,0.).rgb,colour,.57);
    result=vec4(colour,1.);
}
#endif
