#version 450
#extension GL_GOOGLE_include_directive : require
#include "lights.glsl"
const float PI=3.141592653589793;
#include "visibility.glsl"
layout(location=0) out vec4 outputLight;
#include "lighting/horizon.glsl"
void main() { outputLight=estimate(ivec2(gl_FragCoord.xy)); }
