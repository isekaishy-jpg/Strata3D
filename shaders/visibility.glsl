// Finite-thickness screen-space visibility, inspired by Therrien et al.
// One mask per half-slice. Visit near samples first so each angular sector
// contributes at most once. camera.eye.w holds world units per pixel at z=1.
layout(set=0,binding=0) uniform sampler2D incident;

vec4 gatherLight(vec3 N, vec3 V) {
    ivec2 size = textureSize(incident,0);
    ivec2 pos = ivec2(gl_FragCoord.xy);
    float z = 1./gl_FragCoord.w;
    float radius = 0.85;
    float reach = min(radius/(z*camera.eye.w),float(size.y)*.28);
    float blocked = 0.;
    vec3 bounce = vec3(0.);
    const int rays = 8;
    const int steps = 7;
    for (int i=0; i<rays; ++i) {
        float angle = 2.*PI*(float(i)+.125)/float(rays);
        vec2 axis = vec2(cos(angle),sin(angle));
        uint mask = 0u;
        for (int j=1; j<=steps; ++j) {
            float t = float(j)/float(steps);
            ivec2 offset = ivec2(round(axis*(1.5+reach*t*t)));
            ivec2 q = pos+offset;
            if (any(lessThan(q,ivec2(0))) || any(greaterThanEqual(q,size))) break;
            vec4 s = texelFetch(incident,q,0);
            if (s.a <= 0.) continue;
            vec3 delta = (camera.right.xyz*float(offset.x)-camera.vertical.xyz*float(offset.y))*camera.eye.w*s.a
                       + view*(1.-s.a/z);
            float d = length(delta);
            if (d < .002 || d > radius) continue;
            float cosine = dot(N,delta)/d;
            if (cosine < .055) continue;
            // Project the front and back of a thin slab onto the view slice.
            float h = dot(delta,V);
            float w = sqrt(max(1e-8,d*d-h*h));
            int lo = int(clamp(32.*(.5+atan(h-.12,w)/PI),0.,31.));
            int hi = int(clamp(32.*(.5+atan(h,w)/PI),0.,31.));
            uint interval = (0xffffffffu << lo) & (0xffffffffu >> (31-hi));
            float weight = float(bitCount(interval & ~mask))*cosine*(1.-smoothstep(.35*radius,radius,d));
            mask |= interval;
            blocked += weight;
            bounce += weight*s.rgb;
        }
    }
    float scale = 2./(32.*float(rays));
    return vec4(bounce*scale,clamp(1.-blocked*scale,.08,1.));
}
