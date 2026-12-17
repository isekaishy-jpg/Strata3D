#version 450
// Static shadow cache (F1): copies the static casters' depth back into a shadow tile region and
// restores the depth buffer from it, so moving casters drawn next are depth tested against them.
layout(set=0,binding=0) uniform sampler2D cache;    // same layout as the atlas
layout(location=0) out vec4 depth;
void main() {
    vec4 c = texelFetch(cache,ivec2(gl_FragCoord.xy),0);
    depth = c;
    // Reverse depth stored in two half-float lanes (shadow.frag).
    gl_FragDepth = c.x+c.y;
}
