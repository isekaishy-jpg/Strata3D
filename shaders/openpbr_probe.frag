#version 450
#extension GL_GOOGLE_include_directive : require
#include "openpbr_eval.glsl"

layout(location=0) in vec3 inN;
layout(location=1) in vec3 inT;
layout(location=2) in vec3 inV;
layout(location=0) out vec4 outColor;

layout(set=0, binding=0) readonly buffer OpenPbrTable {
    OpenPbrExt entries[];
} opbr;

void main() {
    vec3 N = normalize(inN);
    vec3 T = normalize(inT - N * dot(N, inT));
    vec3 B = cross(N, T);
    vec3 V = normalize(inV);
    vec3 L = normalize(vec3(-0.64, 0.62, 0.45));
    vec3 rad = opbrEvaluateDirect(
        N, T, B, V, L, vec3(2.8, 2.65, 2.45),
        vec3(0.72, 0.09, 0.07), 0.25, 0.28, 0.0, 1.5, vec3(1.0), 1.0,
        opbr.entries[0], false, 1.0
    );
    outColor = vec4(rad, 1.0);
}
