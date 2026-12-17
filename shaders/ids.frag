#version 450
layout(location=11) flat in uint instance;
layout(location=0) out vec4 ids;
void main() {
    uint t=uint(gl_PrimitiveID);
    ids=vec4(float(instance+1u),float(t&2047u),float(t>>11),1.);
}
