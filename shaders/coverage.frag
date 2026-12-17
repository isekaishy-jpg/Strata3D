#version 450
#extension GL_GOOGLE_include_directive : require
// Additive coverage before Z rejection. Blue at one layer, purple at
// four, pink at eight. Transparent texels do not count.
layout(location=6) flat in vec2 cutout;
layout(location=7) flat in uint features;
layout(location=9) in vec2 uv;
#include "maps.glsl"
layout(location=0) out vec4 pixel;
void main() {
    float alpha=cutout.x;
    if((features&4u)!=0u) alpha*=texture(baseMap,vec3(uv,0)).a;
    if(alpha<cutout.y) discard;
    pixel=vec4(.17,.042,.62,1.);
}
