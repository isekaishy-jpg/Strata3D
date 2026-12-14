#version 450
// One oversized triangle, clipped to the active viewport.
void main() {
    vec2 p = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(2.*p-1.,0.,1.);
}
