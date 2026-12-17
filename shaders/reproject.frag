#version 450
// GI source from the previous frame (C4 stage 2): the diffuse bounce forward shading left last
// frame, moved to this frame's pixels. Writes what the source pass would have written: outgoing
// diffuse radiance and positive view depth of the nearest surface that leaves a bounce (sky and
// water do not: water reads this depth to find the bed below it), zero where there is none.
layout(set=0,binding=0) uniform sampler2D motion;   // offset to the previous pixel, expected previous depth, depth
layout(set=1,binding=0) uniform sampler2D previous; // last frame's bounce: diffuse radiance, view depth
layout(push_constant) uniform Settings {
    vec4 grade,lens,limits,focus,outputSize;
    uvec4 flags;
} pc;
layout(location=0) out vec4 radiance;

void main() {
    vec4 mv = texelFetch(motion,ivec2(gl_FragCoord.xy),0);
    // Points that entered the view take the nearest edge of last frame's image: a neighbouring
    // surface's bounce is a better estimate for the gather than none.
    vec2 size = vec2(textureSize(previous,0));
    vec2 at = clamp(gl_FragCoord.xy+(mv.w > 0. ? mv.xy : vec2(0.)),vec2(.5),size-.5);
    vec4 prior = texelFetch(previous,ivec2(at),0);
    // Nothing left a bounce there last frame (sky, open water).
    if (prior.a <= 0.) { radiance = vec4(0.); return; }
    if (mv.w <= 0.) { radiance = prior; return; }
    // The same surface, or one behind the visible surface that leaves no bounce (water over its
    // bed, close to the waterline too): keep its own depth, moved with the surface in front.
    if (prior.a >= mv.z*.98) { radiance = vec4(prior.rgb,max(prior.a+mv.w-mv.z,mv.w)); return; }
    // Hidden last frame: its neighbour's bounce stands in, at this frame's depth.
    radiance = vec4(prior.rgb,mv.w);
}
