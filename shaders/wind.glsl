// Authored local Y=0 is the root plane. Local displacements never
// exceed 0.22 times height on either axis, even with overlapping movers.
const uint FLEX=8192u, WOODY=32768u;
vec2 bend(vec3 p,mat3 model,vec3 root,uint flags,int at) {
    vec4 breeze=grid.wind[at];
    vec2 phase=vec2(dot(root.xz,vec2(.59,.37)),dot(root.xz,vec2(.2,-.16)));
    float t=breeze.z;
    float weight=(flags&WOODY)!=0u?.38:1.;
    float gust=.61+.28*sin(phase.x-t*2.2)+.11*sin(phase.y+t*3.7+p.y*2.);
    vec2 force=breeze.xy*(gust*.15*weight);
    for(int i=1;i<=2;i++) {
        vec4 object=grid.wind[at+i];
        if(object.w<=0.) continue;
        vec3 sep=root-object.xyz;
        float r=clamp(1.-length(sep)/object.w,0.,1.);
        force+=sep.xz*inversesqrt(dot(sep.xz,sep.xz)+.0025)*r*r*.38*weight;
    }
    vec3 x=model[0],z=model[2];
    vec2 local=vec2(dot(x.xz,force),dot(z.xz,force))*inversesqrt(max(vec2(1e-8),vec2(dot(x,x),dot(z,z))));
    return clamp(local,vec2(-.22),vec2(.22));
}
vec3 flexPosition(vec3 p,mat3 model,vec3 root,uint flags,int at) {
    return model*vec3(bend(p,model,root,flags,at)*max(0.,p.y),0.).xzy;
}
