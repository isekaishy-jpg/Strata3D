#version 450
#extension GL_GOOGLE_include_directive : require
#include "tone.glsl"
layout(set=0,binding=0) uniform sampler2D scene;
layout(push_constant) uniform Display { float exposure; uint curve; vec2 inverse; } display;
layout(location=0) out vec4 pixel;

vec3 filmic(vec3 x) {
    // Narkowicz's fitted filmic curve. Bound the input before the quadratic.
    x = min(x,vec3(64.));
    return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
}

void main() {
    vec4 resolved = display.inverse.x>0. ? textureLod(scene,gl_FragCoord.xy*display.inverse,0.) : texelFetch(scene,ivec2(gl_FragCoord.xy),0);
    // MSAA averages covered samples with transparent black. Recover the
    // covered radiance before the nonlinear transform, then blend once.
    if (resolved.a <= 0.) { pixel = vec4(0.); return; }
    vec3 rgb = max(resolved.rgb/resolved.a,vec3(0.));
    if (display.curve >= 3u) {
        rgb *= max(display.exposure,0.);
        rgb = display.curve == 3u ? agx_encoded(rgb) : encode(neutral(rgb));
    } else if (display.curve != 0u) {
        rgb *= max(display.exposure,0.);
        rgb = display.curve == 2u ? filmic(rgb) : rgb/(1.+rgb);
        rgb = pow(rgb,vec3(1./2.2));
    }
    pixel = vec4(rgb,resolved.a);
}
