// Diagnostic visibility-buffer path. Untextured, opaque instanced meshes.
// Record: base/index addresses and layer selector followed by 8 vec4s.
// Reconstruct perspective-correct attributes at the camera ray intersection.
layout(set=0,binding=3) uniform sampler2D idBuffer;
vec4 word(uint i) { return uintBitsToFloat(grid.masks[i]); }
void unpackVisibility() {
    vec4 id=texelFetch(idBuffer,ivec2(gl_FragCoord.xy),0);
    if(id.x==0.) discard;
    uint i=dimensions().x*dimensions().y*SLICES+9u*(uint(id.x)-1u);
    uvec4 entry=grid.masks[i];
    uint t=uint(id.y)+(uint(id.z)<<11);
    layerId=entry.z;
    vec4 x=word(i+1), y=word(i+2), z=word(i+3);
    mat3 model=transpose(mat3(x.xyz,y.xyz,z.xyz));
    mat3 normalMatrix=transpose(inverse(model));
    vec3 translation=vec3(x.w,y.w,z.w)-camera.eye.xyz;
    baseMetal=word(i+4); inWeights=word(i+5); inSpec=word(i+6);
    emit=word(i+7); features=grid.masks[i+8].z; mapToken=grid.masks[i+8].w;
    vec3 p[3],normals[3],tangents[3];
    for(uint k=0;k<3;k++) {
        uint at=entry.y+3u*t+k;
        uint vertex=entry.x+3u*grid.masks[at>>2][at&3u];
        vec4 a=word(vertex),b=word(vertex+1u),c=word(vertex+2u);
        p[k]=model*a.xyz+translation;
        normals[k]=normalize(normalMatrix*vec3(a.w,b.xy));
        tangents[k]=model*vec3(b.zw,c.x);
    }
    vec2 ndc=(gl_FragCoord.xy-vec2(grid.viewport.xy))*2./vec2(grid.viewport.zw)-1.;
    if((grid.flags&256u)!=0u) ndc-=grid.jitter.xy;
    vec3 ray=camera.forward.xyz+camera.right.xyz*(ndc.x/camera.right.w)+camera.vertical.xyz*(ndc.y/camera.vertical.w);
    vec3 a=p[1]-p[0],b=p[2]-p[0];
    vec3 q=cross(ray,b), r=cross(-p[0],a);
    float inv=1./dot(a,q);
    float u=dot(-p[0],q)*inv,v=dot(ray,r)*inv;
    cameraDepth=dot(b,r)*inv;
    view=-ray*cameraDepth;
    n=normals[0]*(1.-u-v)+normals[1]*u+normals[2]*v;
    basis=vec4(tangents[0]*(1.-u-v)+tangents[1]*u+tangents[2]*v,1.);
    uv=vec2(0.); cutout=vec2(1.,0.);
}
