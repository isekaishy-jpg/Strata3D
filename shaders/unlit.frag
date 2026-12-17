#version 450
layout(early_fragment_tests) in;
layout(location=2) flat in vec4 baseMetal;
layout(location=3) flat in vec4 weights;
layout(location=5) flat in vec4 emit;
layout(location=0) out vec4 pixel;
void main() {
    pixel=vec4(clamp(max(vec3(0.),baseMetal.rgb*weights.x)+emit.rgb*emit.a,0.,65504.),1.);
}
