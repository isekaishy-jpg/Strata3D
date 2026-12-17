// Shared packed data contract for compute and the vertex benchmark.
layout(push_constant) uniform Shape {uint count, stride, targets, prior;} a;
layout(std430,binding=0) readonly buffer Source {float src[];};
vec3 read3(uint i) {return vec3(src[i],src[i+1],src[i+2]);}
vec4 read4(uint i) {return vec4(read3(i),src[i+3]);}
vec3 unit(vec3 v,vec3 fallback){return dot(v,v)>1e-20?normalize(v):fallback;}
void deform(uint id,uint pose,out vec3 pos,out vec3 normal,out vec4 tangent) {
    uint data=2*a.stride, i=data+16*id;
    uvec2 j=floatBitsToUint(vec2(src[i+12],src[i+13]));
    uvec4 joints=uvec4(j.x&65535u,j.x>>16,j.y&65535u,j.y>>16);
    vec4 w=vec4(unpackUnorm2x16(floatBitsToUint(src[i+14])),
                unpackUnorm2x16(floatBitsToUint(src[i+15])));
    w/=dot(w,vec4(1));
    uint base=pose*a.stride;
    vec3 p=read3(i),n=read3(i+3),t=read3(i+6);
    for(uint k=0;k<a.targets;k++){
        float weight=src[base+a.stride-a.targets+k];
        uint d=data+16*a.count+9*(k*a.count+id);
        p+=weight*read3(d);n+=weight*read3(d+3);t+=weight*read3(d+6);
    }
    mat3x4 rows=mat3x4(0);
    for(int k=0;k<4;k++){
        if(w[k]==0) continue;
        uint r=base+12*joints[k];
        rows+=w[k]*mat3x4(read4(r),read4(r+4),read4(r+8));
    }
    pos=vec4(p,1)*rows;
    mat3 m=transpose(mat3(rows));
    mat3 cof=mat3(cross(m[1],m[2]),cross(m[2],m[0]),cross(m[0],m[1]));
    float parity=dot(cof[0],m[0])<0?-1:1;
    n=unit(parity*cof*n,unit(n,vec3(0,1,0)));
    t=m*t;
    t=unit(t-dot(t,n)*n,cross(n,abs(n.y)<.9?vec3(0,1,0):vec3(0,0,1)));
    normal=n;
    tangent=vec4(normalize(t),parity*src[i+9]);
}
