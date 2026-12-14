#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
layout(location=0) in vec3 n;
layout(location=1) in vec3 view;
layout(location=2) flat in vec4 baseMetal;
layout(location=3) flat in vec4 weights;
layout(location=4) flat in vec4 spec;
layout(location=5) flat in vec4 emit;
layout(location=6) flat in vec2 cutout;
layout(location=7) flat in uint features;
layout(location=8) in vec4 basis;
layout(location=9) in vec2 uv;
layout(set=1,binding=0) uniform sampler2D baseMap;
layout(set=1,binding=1) uniform sampler2D normalMap;
layout(set=1,binding=2) uniform sampler2D ormMap;
layout(set=1,binding=3) uniform sampler2D emissionMap;
const uint BASE_MAP=4u, NORMAL_MAP=8u, ORM_MAP=16u, EMISSION_MAP=32u;

struct Surface {
    vec3 normal, base, emission;
    float occlusion, roughness, metallic;
};

// Shared by both visibility and forward shading. Compute derivatives before
// the alpha test and any material-dependent branches.
Surface readSurface() {
    vec2 dx = dFdx(uv), dy = dFdy(uv);
    vec4 base = vec4(1.);
    if ((features & BASE_MAP)!=0u) base = textureGrad(baseMap,uv,dx,dy);
    if (base.a*cutout.x < cutout.y) discard;
    vec3 orm = vec3(1.);
    if (grid.environment.w==0. && (features & ORM_MAP)!=0u) orm = textureGrad(ormMap,uv,dx,dy).rgb;
    vec3 emission = emit.rgb*emit.a;
    if ((features & EMISSION_MAP)!=0u) emission *= textureGrad(emissionMap,uv,dx,dy).rgb;
    vec3 N = normalize(n);
    if ((features & NORMAL_MAP)!=0u && (features & UNLIT)==0u) {
        vec3 T = basis.xyz-N*dot(N,basis.xyz);
        if (dot(T,T)>1e-12) {
            T = normalize(T);
            vec3 B = cross(N,T)*(basis.w<0. ? -1. : 1.);
            vec3 mapped = textureGrad(normalMap,uv,dx,dy).xyz*2.-1.;
            if (dot(mapped,mapped)>1e-4) N = normalize(mat3(T,B,N)*mapped);
        }
    }
    return Surface(N,max(vec3(0.),base.rgb*baseMetal.rgb*weights.x),emission,orm.r,
                   clamp(weights.z*orm.g,.055,1.),clamp(baseMetal.a*orm.b,0.,1.));
}

const float PI = 3.14159265;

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
    float slice = 2.*log2(1./(gl_FragCoord.w*camera.forward.w));
    return grid.masks[address(uvec3((pixel-grid.viewport.xy)/grid.tile,uint(clamp(slice,0.,float(SLICES-1u)))))];
}

vec3 evaluateLight(vec3 L,vec3 energy);

float sunVisibility = 1.;
vec3 directLighting(uvec4 mask) {
    vec3 sum = vec3(0);
    for(uint i=0u;i<grid.distant;i++) {
        Light light = grid.lights[i];
        sum += evaluateLight(light.source.xyz,light.rgb.xyz)*(i==0u ? sunVisibility : 1.);
    }
    for(int word=0;word<4;word++) {
        uint bits = mask[word];
        while(bits!=0u) {
            int index = 32*word+findLSB(bits);
            bits &= bits-1u;
            Light light = grid.lights[index];
            vec3 delta = light.source.xyz-camera.eye.xyz+view;
            float d2 = dot(delta,delta);
            float r2 = light.source.w*light.source.w;
            if(d2>=r2 || d2<1e-12) continue;
            vec3 L = delta*inversesqrt(d2);
            float fade = 1.-(d2/r2)*(d2/r2);
            float attenuation = fade*fade/max(d2,.01);
            if(light.cone.w>=0.) attenuation *= smoothstep(light.cone.w,light.rgb.w,dot(-L,light.cone.xyz));
            sum += evaluateLight(L,light.rgb.xyz*attenuation);
        }
    }
    return sum;
}
