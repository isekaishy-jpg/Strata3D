#version 450
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=1,binding=0) uniform sampler2D accum;
layout(set=2,binding=0) uniform sampler2D density;
layout(push_constant) uniform Config {vec4 right,vertical,forward,eye; uvec4 config;} pc;
layout(location=0) out vec4 result;
void main() {
    ivec2 p=ivec2(gl_FragCoord.xy);
    result=texelFetch(scene,p,0);
    // Single-sample temporal reflection metadata occupies opaque alpha.
    result.a=min(1.,result.a);
    if(pc.config.z==3u) {
        vec4 a=texelFetch(accum,p,0);
        float opacity=1.-exp(-texelFetch(density,p,0).r);
        result=mix(result,vec4(a.rgb/max(.00001,a.a),1.),opacity);
    }
}
