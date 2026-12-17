// The local water grid is world aligned. Four packed RGBA cells per uvec4.
// R is surface coverage, GB wake slope, A periodic froth coverage.
const int foamSize=256;
// RG and BA encode two independent slope fields in the same texel.
// Their periods in metres differ so their repeats rarely coincide.
const vec2 ripplePeriods=vec2(10.0,1.87);
const float slopeScale=.52;
vec2 unpackSlope(vec2 s) {return (s-128./255.)*slopeScale;}
// 16 m around the camera. The analytic crest term continues past the tile.
const float cellsPerMeter=16.;
float crestFoam(float jacobian) {
    return 1.-smoothstep(.815,.915,jacobian);
}
vec2 foamOrigin(vec2 eye) {return floor(eye*cellsPerMeter)-128.;}
int foamBase(int bank) {return int(climate(53).y)+bank*16384;}
vec4 foamCell(int start,ivec2 i) {
    int offset=(i.y&255)*256+(i.x&255);
    return unpackUnorm4x8(grid.masks[start+(offset>>2)][offset&3]);
}
vec4 foamLinear(int start,vec2 uv) {
    ivec2 a=ivec2(floor(uv));vec2 f=fract(uv);
    return mix(mix(foamCell(start,a),foamCell(start,a+ivec2(1,0)),f.x),
               mix(foamCell(start,a+ivec2(0,1)),foamCell(start,a+1),f.x),f.y);
}
