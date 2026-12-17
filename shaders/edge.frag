#version 450
#extension GL_GOOGLE_include_directive : require
// Post-process edge anti-aliasing (FXAA-style, one pass) on the display-referred image.
// The source holds the tone-mapped scene, premultiplied by its coverage; the result keeps that
// form so the display pass blends it over the canvas background exactly like the tone mapper.
layout(set=0,binding=0) uniform sampler2D source;   // bilinear, clamped
layout(push_constant) uniform Edge { vec2 inverse; float subpixel; float threshold; float grain; float seed; } edge;
#include "grain.glsl"
layout(location=0) out vec4 pixel;

// Contrast below this is never treated as an edge (dark noise).
const float FLOOR = 0.0625;
const int STEPS = 10;
const float STRIDE[STEPS] = float[](1.0,1.0,1.0,1.0,1.5,2.0,2.0,2.0,4.0,8.0);

// The source is display encoded, so its green channel is a perceptual luma (alpha is coverage).
float luma(vec4 c) { return c.g; }

void filtered() {
    vec2 uv = gl_FragCoord.xy*edge.inverse;
    vec4 centre = textureLod(source,uv,0.0);
    // Two gathers on the pixel's corners return the centre and its four neighbours (clamped at
    // the image border by the sampler).
    vec4 up_left = textureGather(source,uv-0.5*edge.inverse,1);    // w, m, n, nw
    vec4 down_right = textureGather(source,uv+0.5*edge.inverse,1); // s, se, e, m
    float m = up_left.y;
    float n = up_left.z, w = up_left.x, s = down_right.x, e = down_right.z;
    float hi = max(max(max(n,s),max(e,w)),m);
    float lo = min(min(min(n,s),min(e,w)),m);
    float range = hi-lo;
    if (range < max(FLOOR,hi*edge.threshold)) { pixel = centre; return; }

    float nw = up_left.w, se = down_right.y;
    float ne = textureLodOffset(source,uv,0.0,ivec2(1,-1)).g, sw = textureLodOffset(source,uv,0.0,ivec2(-1,1)).g;
    // Sub-pixel aliasing: how far the centre stands out from its whole neighbourhood.
    float average = (2.0*(n+s+e+w)+ne+nw+se+sw)/12.0;
    float blend = smoothstep(0.0,1.0,clamp(abs(average-m)/range,0.0,1.0));
    blend = blend*blend*edge.subpixel;

    // Edge orientation from second differences along each axis.
    float across_rows = 2.0*abs(n+s-2.0*m)+abs(ne+se-2.0*e)+abs(nw+sw-2.0*w);
    float across_columns = 2.0*abs(e+w-2.0*m)+abs(ne+nw-2.0*n)+abs(se+sw-2.0*s);
    bool horizontal = across_rows >= across_columns;

    // The edge lies between the centre and its steeper neighbour across it.
    float positive = horizontal ? s : e;
    float negative = horizontal ? n : w;
    float step_length = horizontal ? edge.inverse.y : edge.inverse.x;
    float gradient = abs(positive-m);
    float opposite = positive;
    if (abs(negative-m) > gradient) { gradient = abs(negative-m); opposite = negative; step_length = -step_length; }

    vec2 along = horizontal ? vec2(edge.inverse.x,0.0) : vec2(0.0,edge.inverse.y);
    vec2 middle = uv + (horizontal ? vec2(0.0,0.5*step_length) : vec2(0.5*step_length,0.0));
    float edge_luma = 0.5*(m+opposite);
    float limit = 0.25*gradient;

    // Walk both ways along the edge until the pair of rows stops matching it. Bilinear samples at
    // the edge's middle average the two rows in one fetch.
    vec2 forward = middle+along, backward = middle-along;
    float df = luma(textureLod(source,forward,0.0))-edge_luma;
    float db = luma(textureLod(source,backward,0.0))-edge_luma;
    bool done_f = abs(df) >= limit, done_b = abs(db) >= limit;
    for (int i = 1; i < STEPS && !(done_f && done_b); ++i) {
        if (!done_f) { forward += along*STRIDE[i]; df = luma(textureLod(source,forward,0.0))-edge_luma; done_f = abs(df) >= limit; }
        if (!done_b) { backward -= along*STRIDE[i]; db = luma(textureLod(source,backward,0.0))-edge_luma; done_b = abs(db) >= limit; }
    }
    float to_f = horizontal ? forward.x-uv.x : forward.y-uv.y;
    float to_b = horizontal ? uv.x-backward.x : uv.y-backward.y;
    bool nearer_f = to_f < to_b;
    float distance = min(to_f,to_b);
    float span = to_f+to_b;
    // Only the end the centre belongs to moves it: its luma step must have the opposite sign.
    bool darker = m < edge_luma;
    bool valid = ((nearer_f ? df : db) < 0.0) != darker;
    float shift = max(valid ? 0.5-distance/span : 0.0, blend);
    vec2 at_edge = uv + (horizontal ? vec2(0.0,shift*step_length) : vec2(shift*step_length,0.0));
    pixel = textureLod(source,at_edge,0.0);
}
// Grain after the filter, so it is neither softened nor taken for edges (F7).
void main() {
    filtered();
    if(edge.grain>0.) pixel.rgb=filmGrain(pixel.rgb,gl_FragCoord.xy,edge.grain,edge.seed);
}
