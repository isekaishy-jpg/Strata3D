// Film grain on a display-encoded colour (F7). Triangular noise per pixel and frame, strongest in
// the mid-tones as on film, so blacks stay black and highlights clean. `amount` 1 is heavy grain.
uint grainHash(uvec3 v) {
    v=v*1664525u+1013904223u;
    v.x+=v.y*v.z; v.y+=v.z*v.x; v.z+=v.x*v.y;
    v^=v>>16u;
    v.x+=v.y*v.z; v.y+=v.z*v.x; v.z+=v.x*v.y;
    return v.x^v.y^v.z;
}
vec3 filmGrain(vec3 c,vec2 pixel,float amount,float seed) {
    uvec3 p=uvec3(uvec2(pixel),uint(seed));
    float a=float(grainHash(p)&65535u)/65535.,b=float(grainHash(p+uvec3(0u,0u,7919u))&65535u)/65535.;
    float l=clamp(dot(c,vec3(.2126,.7152,.0722)),0.,1.);
    return max(vec3(0.),c+(a+b-1.)*amount*.08*(4.*l*(1.-l)));
}
