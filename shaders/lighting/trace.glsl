// Screen-space reflection trace (shared with the hybrid reflection pass, F3). Expects incident
// (binding 0, diffuse radiance with linear depth in alpha), the global view vector (eye minus point)
// and the camera and grid blocks.
layout(set=0,binding=4) uniform sampler2D ssHalf;
layout(set=0,binding=5) uniform sampler2D ssQuarter;
// A coat and base may both trace. Keep the most reliable visible path.
// A miss carries zero confidence so it cannot inherit a prior on-screen hit.
vec3 reflectionInfo=vec3(0.);
// Perspective-correct screen DDA. Test the depth interval spanning each
// visited cell against its closest sample. A possible crossing descends
// without advancing. Evaluate the final hit *within* its pixel interval,
// avoiding the periodic overshoot of a fixed-length world-space march.
vec3 reflectionTrace(vec3 fallback,vec3 N,vec3 R,float roughness) {
    if(roughness>=.65) return fallback;
    vec3 origin=-view+N*max(.007,.001*length(view));
    float z0=dot(origin,camera.forward.xyz),dz=dot(R,camera.forward.xyz);
    float nearZ=max(camera.forward.w,.001);
    if(z0<=nearZ) return fallback;
    float span=dz<0.?min(60.,(nearZ-z0)/dz):60.;
    vec3 end=origin+R*span;
    float z1=max(nearZ,z0+span*dz);
    vec2 halfSize=.5*vec2(grid.viewport.zw);
    vec2 centre=vec2(grid.viewport.xy)+halfSize;
    if((grid.flags&256u)!=0u) centre+=halfSize*grid.jitter.xy;
    vec2 scale=halfSize*vec2(camera.right.w,camera.vertical.w);
    vec2 start=centre+scale*vec2(dot(origin,camera.right.xyz),dot(origin,camera.vertical.xyz))/z0;
    vec2 stop=centre+scale*vec2(dot(end,camera.right.xyz),dot(end,camera.vertical.xyz))/z1;
    vec2 width=stop-start;
    float len=max(abs(width.x),abs(width.y));
    if(len<1.) return fallback;
    vec2 stepDir=width/len;
    vec2 inv=1./max(abs(stepDir),vec2(.000001));
    float t=1.01;
    int level=2;
    for(int i=0;i<72 && t<len;i++) {
        vec2 point=start+t*stepDir;
        vec2 uv=(point-vec2(grid.viewport.xy))/vec2(grid.viewport.zw);
        if(any(lessThan(uv,vec2(0.)))||any(greaterThanEqual(uv,vec2(1.)))) break;
        int stride=1<<level;
        ivec2 cell=ivec2(point)/stride;
        vec2 boundary=(vec2(cell)+step(vec2(0.),stepDir))*float(stride);
        vec2 travel=abs(boundary-point)*inv;
        float next=min(len,t+min(travel.x,travel.y)+.001);
        float a=1./mix(1./z0,1./z1,t/len);
        float b=1./mix(1./z0,1./z1,next/len);
        vec4 c=level==2?texelFetch(ssQuarter,cell,0):level==1?texelFetch(ssHalf,cell,0):texelFetch(incident,cell,0);
        if(c.a>0. && max(a,b)>=c.a) {
            if(level>0) {level--;continue;}
            float gap=max(0.,min(a,b)-c.a);
            float dist=span*(t/len)*a/z1;
            float thickness=min(.6,.018+.009*a+.02*dist);
            if(gap<thickness && dist>.045) {
                vec2 edge=min(uv,1.-uv);
                float confidence=(1.-smoothstep(.25,.65,roughness))*smoothstep(0.,.08,min(edge.x,edge.y))*
                    (1.-smoothstep(.3*thickness,thickness,gap))*smoothstep(.045,.14,dist);
                // Incident stores diffuse radiance only. A metal or a
                // non-bouncing surface has no specular data here. Retain
                // the filtered probe or planar sample in that case.
                float signal=max(c.r,max(c.g,c.b));
                confidence*=smoothstep(.0005,.025,signal);
                if(confidence>reflectionInfo.x)
                    reflectionInfo=vec3(confidence,log2(1.+dist)/6.,roughness);
                return mix(fallback,c.rgb,confidence);
            }
        }
        t=next;
        level=min(2,level+1);
    }
    return fallback;
}
