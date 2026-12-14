#version 450
// kit.text.slug.SLUG_FRAG_GLSL, with the band texture in its own descriptor set.
layout(set=0, binding=0) uniform sampler2D uCurveTex;
layout(set=1, binding=0) uniform usampler2D uBandTex;
layout(location=0) in vec2 vEm;
layout(location=1) in vec4 vColor;
layout(location=2) flat in uvec4 vBandLocMax;
layout(location=3) flat in vec4 vBandXform;
layout(location=0) out vec4 oColor;
const int TEX_W = 4096;
uint calcRootCode(float y1, float y2, float y3) {
  uint i1 = (y1 >= 0.0) ? 1u : 0u; uint i2 = (y2 >= 0.0) ? 2u : 0u; uint i3 = (y3 >= 0.0) ? 4u : 0u;
  return (0x2E74u >> ((i1 + i2 + i3) * 2u)) & 3u;
}
vec2 solvePoly(vec2 a, vec2 b, vec2 p1) {
  // Match the CPU evaluator for nearly linear and degenerate segments.
  float t1, t2;
  if (abs(a.y) < 1e-5) {
    t1 = t2 = abs(b.y) > 1e-12 ? p1.y / (2.0 * b.y) : 0.0;
  } else {
    float ra = 1.0 / a.y;
    float d = sqrt(max(b.y * b.y - a.y * p1.y, 0.0));
    t1 = (b.y - d) * ra;
    t2 = (b.y + d) * ra;
  }
  return vec2((a.x * t1 - 2.0 * b.x) * t1 + p1.x, (a.x * t2 - 2.0 * b.x) * t2 + p1.x);
}
uvec2 fetchBand(int linearIdx) { return texelFetch(uBandTex, ivec2(linearIdx & 4095, linearIdx >> 12), 0).rg; }
void main() {
  vec2 ppm = 1.0 / max(fwidth(vEm), vec2(1e-5));
  int base = int(vBandLocMax.y) * TEX_W + int(vBandLocMax.x);
  ivec2 bi = clamp(ivec2(vEm * vBandXform.xy + vBandXform.zw), ivec2(0), ivec2(vBandLocMax.zw));
  uvec2 hh = fetchBand(base + bi.y);
  float xcov = 0.0, xwgt = 0.0;
  for (uint k = 0u; k < hh.x; ++k) {
    ivec2 cl = ivec2(fetchBand(base + int(hh.y + k)));
    vec4 p12 = texelFetch(uCurveTex, cl, 0) - vec4(vEm, vEm);
    vec2 p3 = texelFetch(uCurveTex, ivec2(cl.x + 1, cl.y), 0).xy - vEm;
    if (max(max(p12.x, p12.z), p3.x) * ppm.x < -0.5) break;
    uint code = calcRootCode(p12.y, p12.w, p3.y);
    if (code != 0u) {
      vec2 r = solvePoly(p12.xy - 2.0 * p12.zw + p3, p12.xy - p12.zw, p12.xy);
      if ((code & 1u) != 0u) { xcov += clamp(r.x * ppm.x + 0.5, 0.0, 1.0); xwgt = max(xwgt, clamp(1.0 - abs(r.x * ppm.x) * 2.0, 0.0, 1.0)); }
      if (code > 1u) { xcov -= clamp(r.y * ppm.x + 0.5, 0.0, 1.0); xwgt = max(xwgt, clamp(1.0 - abs(r.y * ppm.x) * 2.0, 0.0, 1.0)); }
    }
  }
  uvec2 vh = fetchBand(base + int(vBandLocMax.w) + 1 + bi.x);
  float ycov = 0.0, ywgt = 0.0;
  for (uint k = 0u; k < vh.x; ++k) {
    ivec2 cl = ivec2(fetchBand(base + int(vh.y + k)));
    vec4 p12 = texelFetch(uCurveTex, cl, 0) - vec4(vEm, vEm);
    vec2 p3 = texelFetch(uCurveTex, ivec2(cl.x + 1, cl.y), 0).xy - vEm;
    if (max(max(p12.y, p12.w), p3.y) * ppm.y < -0.5) break;
    uint code = calcRootCode(p12.x, p12.z, p3.x);
    if (code != 0u) {
      vec2 r = solvePoly(p12.yx - 2.0 * p12.wz + p3.yx, p12.yx - p12.wz, p12.yx);
      if ((code & 1u) != 0u) { ycov -= clamp(r.x * ppm.y + 0.5, 0.0, 1.0); ywgt = max(ywgt, clamp(1.0 - abs(r.x * ppm.y) * 2.0, 0.0, 1.0)); }
      if (code > 1u) { ycov += clamp(r.y * ppm.y + 0.5, 0.0, 1.0); ywgt = max(ywgt, clamp(1.0 - abs(r.y * ppm.y) * 2.0, 0.0, 1.0)); }
    }
  }
  float cov = clamp(max(abs(xcov * xwgt + ycov * ywgt) / max(xwgt + ywgt, 1.0 / 65536.0), min(abs(xcov), abs(ycov))), 0.0, 1.0);
  oColor = vec4(vColor.rgb, vColor.a * cov);
}
