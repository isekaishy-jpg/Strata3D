#version 450
#extension GL_GOOGLE_include_directive : require
#include "deform.glsl"
layout(std430,binding=1) readonly buffer Posed {float dst[];};
#ifdef REUSE
vec3 load3(uint i) {return vec3(dst[i],dst[i+1],dst[i+2]);}
#endif
// Rasterization disabled. All values needed by the selected pass
// contribute to gl_Position to keep the vertex arithmetic observable.
void main(){
    uint id=gl_VertexIndex;
    uint i=id*12;
    vec3 p,n,old;vec4 t,ot;vec3 on;
#ifdef REUSE
    p=load3(i);
    n=load3(i+3);t=vec4(load3(i+6),dst[i+9]);
    old=load3(a.prior+i);
#else
    deform(id,0,p,n,t);
    deform(id,1,old,on,ot);
#endif
#ifdef DEPTH
    gl_Position=vec4(p,1.);
#elif defined(MOTION)
    gl_Position=vec4(p+old*.5,1.);
#else
    gl_Position=vec4(p+n*.5+t.xyz*.1,t.w);
#endif
}
