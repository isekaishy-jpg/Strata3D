// Display transforms (display.AGX, display.NEUTRAL). Input: exposed scene-linear Rec.709, where
// 0.18 is middle grey. Output: display-linear Rec.709 in [0,1], before grading LUTs and encoding.
// CPU references: core/colour.str (agx, neutral).

// AgX: log encoding between -12.47 and +4.03 stops around middle grey, a sigmoid, and an inset /
// outset of the primaries so bright saturated colour moves towards white instead of clipping
// per channel. Polynomial fit and matrices from Benjamin Wrensch's minimal AgX (after Troy
// Sobotka's AgX).
const mat3 AGX_INSET = mat3(
    0.842479062253094, 0.0423282422610123, 0.0423756549057051,
    0.0784335999999992, 0.878468636469772, 0.0784336,
    0.0792237451477643, 0.0791661274605434, 0.879142973793104);
const mat3 AGX_OUTSET = mat3(
    1.19687900512017, -0.0528968517574562, -0.0529716355144438,
    -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
    -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
const float AGX_LOW = -12.47393, AGX_HIGH = 4.026069;
// The curve before its 2.2 display gamma is removed, clamped to [0,1].
vec3 agx_gamma(vec3 colour) {
    vec3 x = AGX_INSET*max(colour,vec3(0.));
    x = (clamp(log2(max(x,vec3(1e-10))),AGX_LOW,AGX_HIGH)-AGX_LOW)/(AGX_HIGH-AGX_LOW);
    vec3 x2 = x*x, x4 = x2*x2;
    x = 15.5*x4*x2-40.14*x4*x+31.96*x4-6.868*x2*x+0.4298*x2+0.1191*x-0.00232;
    return clamp(AGX_OUTSET*x,0.,1.);
}
vec3 agx(vec3 colour) { return pow(agx_gamma(colour),vec3(2.2)); }
// agx followed by encode, sharing one log2 (exact up to rounding). For outputs with no LUT.
vec3 agx_encoded(vec3 colour) {
    vec3 v = agx_gamma(colour);
    vec3 l = log2(max(v,vec3(1e-30)));
    vec3 high = 1.055*exp2(l*(2.2/2.4))-.055;
    vec3 low = 12.92*exp2(l*2.2);
    // Linear 0.0031308 is gamma 0.0031308^(1/2.2).
    return mix(low,high,step(.0727213,v));
}

// Khronos PBR Neutral: identity below 0.76 (after a small black offset), so base colours display
// as authored; highlights compress and desaturate towards white.
vec3 neutral(vec3 colour) {
    const float START = 0.8-0.04, DESATURATION = 0.15;
    vec3 c = max(colour,vec3(0.));
    float x = min(c.r,min(c.g,c.b));
    c -= x < 0.08 ? x-6.25*x*x : 0.04;
    float peak = max(c.r,max(c.g,c.b));
    if (peak < START) return c;
    const float D = 1.-START;
    float compressed = 1.-D*D/(peak+D-START);
    c *= compressed/peak;
    float g = 1.-1./(DESATURATION*(peak-compressed)+1.);
    return mix(c,vec3(compressed),g);
}

// sRGB encoding (IEC 61966-2-1), display-linear to the UNORM target.
vec3 encode(vec3 c) {
    c = clamp(c,0.,1.);
    return mix(12.92*c,1.055*pow(c,vec3(1./2.4))-.055,step(.0031308,c));
}
