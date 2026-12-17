// OpenPBR Surface v1.1.2 — Real-Time Forward+ Opaque Extension Include (`shaders/openpbr_eval.glsl`).
//
// Designed to plug into `shaders/mesh.frag` without changing the existing 80-byte
// `material.Surface` or legacy draw path. Extended parameters live in an optional
// light-grid table (`OpenPbrExt`) indexed per draw/instance.
//
// Evaluated opaque lobes:
// - Base rough diffuse (Fujii/Oren-Nayar) + anisotropic GGX dielectric/conductor
// - Bounded Airy thin-film interference iridescence (RGB)
// - Energy-aware tinted clear coat (independent coat roughness/normal + in/out transmittance)
// - Topmost Charlie/Zeltner fuzz sheen with albedo-scaling energy conservation

#ifndef OPENPBR_EVAL_GLSL
#define OPENPBR_EVAL_GLSL

const float OPBR_PI = 3.14159265359;
const float OPBR_INV_PI = 0.31830988618;

struct OpenPbrExt {
    vec4 coat_color_weight;      // rgb = coat_color, a = coat_weight
    vec4 coat_params;            // x = coat_roughness, y = coat_aniso, z = coat_ior, w = coat_darkening
    vec4 fuzz_color_weight;      // rgb = fuzz_color, a = fuzz_weight
    vec4 extra;                  // x = fuzz_roughness, y = spec_aniso, z = thin_film_weight, w = thin_film_thickness_um
    vec4 film_and_flags;         // x = thin_film_ior, y = ORM alpha stores coat mask
    vec4 normal, tangent, coat_normal, coat_tangent;
};

float opbrFresnelDielectric(float cosI, float etaI, float etaT) {
    if(abs(etaI-etaT)<1e-7) return 0.;
    float c = clamp(abs(cosI), 0.0, 1.0);
    float ratio = etaI / max(etaT, 1e-4);
    float sin2T = ratio * ratio * max(0.0, 1.0 - c * c);
    if (sin2T >= 1.0) return 1.0;
    float cosT = sqrt(max(0.0, 1.0 - sin2T));
    float rPar = (etaT * c - etaI * cosT) / max(etaT * c + etaI * cosT, 1e-6);
    float rPerp = (etaI * c - etaT * cosT) / max(etaI * c + etaT * cosT, 1e-6);
    return 0.5 * (rPar * rPar + rPerp * rPerp);
}

vec2 opbrGgxAlpha(float rough, float aniso) {
#ifdef ISOTROPIC
    aniso=0.;
#endif
    float r = clamp(rough, 0.045, 1.0);
    float a = clamp(aniso, 0.0, 0.999);
    float oma = 1.0 - a;
    if(a==0.) return vec2(r*r);
    float ax = (r * r) * sqrt(2.0 / (1.0 + oma * oma));
    return vec2(ax, oma * ax);
}

float opbrGgxDAniso(vec3 h, vec2 a) {
#ifdef ISOTROPIC
    a.y=a.x;
#endif
    if (h.z <= 0.0) return 0.0;
    if(a.x==a.y) {
        float a2=a.x*a.x, d=dot(h.xy,h.xy)+a2*h.z*h.z;
        return a2/max(OPBR_PI*d*d,a2*1e-12);
    }
    float tx = h.x / a.x;
    float ty = h.y / a.y;
    float e = tx * tx + ty * ty + h.z * h.z;
    return 1.0 / max(OPBR_PI * a.x * a.y * e * e, 1e-12);
}

float opbrGgxLambda(vec3 w, vec2 a) {
    float az = max(abs(w.z), 1e-4);
    float t2 = (a.x * w.x) * (a.x * w.x) + (a.y * w.y) * (a.y * w.y);
    return 0.5 * (sqrt(1.0 + t2 / (az * az)) - 1.0);
}

vec3 opbrThinFilm(float cosI, float etaInc, float etaFilm, float thickUm, vec3 f0Base) {
    float ci = clamp(abs(cosI), 0.0, 1.0);
    vec3 fBare = clamp(f0Base + (1.0 - f0Base) * pow(1.0 - ci, 5.0), 0.0, 1.0);
    if (thickUm <= 1e-6) return fBare;
    float ratio = etaInc / max(etaFilm, 1e-4);
    float sin2T = ratio * ratio * max(0.0, 1.0 - ci * ci);
    if (sin2T >= 1.0) return vec3(1.0);
    float cosT = sqrt(max(0.0, 1.0 - sin2T));
    float r12 = opbrFresnelDielectric(ci, etaInc, etaFilm);
    float sr12 = sqrt(clamp(r12, 0.0, 1.0));
    float opd = 2.0 * etaFilm * thickUm * cosT;
    float r12Shift = (etaFilm > etaInc) ? OPBR_PI : 0.0;
    float r23Shift = (max(f0Base.r, max(f0Base.g, f0Base.b)) > r12) ? OPBR_PI : 0.0;
    float shift = r12Shift - r23Shift;
    vec3 lambdas = vec3(0.650, 0.540, 0.450);
    vec3 r23 = clamp(f0Base + (1.0 - f0Base) * pow(1.0 - cosT, 5.0), 0.0, 1.0);
    vec3 sr23 = sqrt(r23);
    vec3 phi = (2.0 * OPBR_PI * opd) / lambdas + vec3(shift);
    vec3 crossTerm = 2.0 * sr12 * sr23 * cos(phi);
    vec3 airy = clamp((vec3(r12) + r23 + crossTerm) / max(vec3(1.0) + r12 * r23 + crossTerm, vec3(1e-5)), 0.0, 1.0);
    return mix(fBare, airy, clamp(thickUm / 0.02, 0.0, 1.0));
}

float opbrFuzzAlbedo(float cosTheta, float rough) {
    float r = clamp(rough, 0.05, 1.0);
    float g = 1.0 - clamp(cosTheta, 0.0, 1.0);
    float base = 0.08 + 0.32 * r;
    return clamp(base + (0.78 - base) * pow(g, 2.2 + 1.5 * r), 0.0, 0.96);
}

vec3 opbrCoatTransOneWay(vec3 coatColor, float coatWeight, float coatIor, float cosExt) {
    float c = clamp(abs(cosExt), 0.01, 1.0);
    float sin2T = (1.0 / (coatIor * coatIor)) * max(0.0, 1.0 - c * c);
    float cosT = sqrt(max(0.01, 1.0 - sin2T));
    float invCos = clamp(1.0 / cosT, 1.0, 8.0);
#ifdef ISOTROPIC
    return vec3(1.);
#endif
    return mix(vec3(1.0), pow(max(coatColor, vec3(0)), vec3(invCos)), coatWeight);
}

vec3 opbrTangent(vec3 N, vec3 seed) {
    vec3 T=seed-N*dot(N,seed);
    if(dot(T,T)<1e-10) T=cross(abs(N.y)<.95 ? vec3(0,1,0) : vec3(1,0,0),N);
    return normalize(T);
}

// F82 tint normalized at cos(theta)=1/7, independent of dielectric weight.
vec3 opbrMetal(float c, vec3 base, vec3 tint) {
#ifdef ISOTROPIC
    tint=vec3(1.);
#endif
    float u=1.-c, k=6./7.;
    vec3 edge=mix(base,vec3(1.),pow(k,5.));
    return clamp(mix(base,vec3(1.),pow(u,5.))-edge*(1.-tint)*7.*c*pow(u/k,6.),0.,1.);
}

vec3 opbrDark(vec3 base, OpenPbrExt ext) {
    float eta=max(ext.coat_params.z,1.0001);
    float kr=1.-(1.-opbrFresnelDielectric(1.,1.,eta))/(eta*eta);
    return mix(vec3(1.),(1.-kr)/max(vec3(1e-6),1.-kr*min(base,vec3(1.))),
               ext.coat_color_weight.a*ext.coat_params.w);
}

// EON directional albedo fit, Portsmouth et al. 2024.
float eonLoss(float mu,float rough,float a) {
    float x=1.-clamp(mu,0.,1.);
    float g=x*(.0571085289+x*(.491881867+x*(-.332181442+x*.0714429953)));
    return max(0.,1.-a*(1.+rough*g));
}

vec3 eon(vec3 rho,float r,vec3 wo,vec3 wi) {
#ifdef ISOTROPIC
    return rho*OPBR_INV_PI;
#endif
    if(r<1e-5) return rho*OPBR_INV_PI;
    float a=1./(1.+r*(.5-2.*OPBR_INV_PI/3.));
    float avg=a*(1.+r*(2./3.-28.*OPBR_INV_PI/15.));
    float s=dot(wo.xy,wi.xy);
    float single=a*(1.+r*(s>0. ? s/max(wo.z,wi.z) : s));
    float multi=avg*eonLoss(wo.z,r,a)*eonLoss(wi.z,r,a)/(1.-avg);
    return rho*OPBR_INV_PI*(single+multi*rho/max(vec3(1e-8),1.-rho*(1.-avg)));
}

// Both paths carry the diffuse term out of this same evaluation (the GI source).
// Neither specular nor sheen are allowed to feed the diffuse GI buffer.
vec3 diffuseTerm;
#ifdef COATED
#include "materials/prepared.glsl"
#endif
vec3 opbrEvaluateDirect(
    vec3 N, vec3 T, vec3 B, vec3 V, vec3 L, vec3 lightEnergy,
    vec3 albedo, float metal, float rough, float diffRough, float ior, vec3 specTint, float specWeight,
    OpenPbrExt ext, bool diffuseOnly, float baseWeight
) {
    float nv = max(dot(N, V), 0.001);
    float nl = max(dot(N, L), 0.0);
    diffuseTerm=vec3(0.);
    if (nl <= 0.0) return vec3(0.0);

#ifdef COATED
    vec3 wo=prepared.outgoing;
#else
    vec3 wo = vec3(dot(V, T), dot(V, B), nv);
#endif
    vec3 wi = vec3(dot(L, T), dot(L, B), nl);
    vec3 hv = wo + wi;
    float hl2 = dot(hv, hv);
    if (hl2 < 1e-12) return vec3(0.0);
    vec3 H = hv * inversesqrt(hl2);
    float vh = clamp(dot(wo, H), 0.0, 1.0);

    float coatW = ext.coat_color_weight.a;
    float coatIor = max(ext.coat_params.z, 1.0001);
#ifdef COATED
    float etaAbove=prepared.above, eta=prepared.eta;
#else
    float etaAbove=1./mix(1.,1./coatIor,coatW);
    float e=clamp((ior-etaAbove)/(ior+etaAbove)*sqrt(max(specWeight,0.)),-.999999,.999999);
    float eta=etaAbove*(1.+e)/(1.-e);
#endif
    vec3 conductor=opbrMetal(vh,albedo,specTint);
    vec3 dielectric=specTint*opbrFresnelDielectric(vh,etaAbove,eta);
#ifndef COATED
    if (ext.extra.z>0.) {
        float film=max(ext.film_and_flags.x,1.0001);
        vec3 fd=vec3(opbrFresnelDielectric(1.,etaAbove,eta));
        conductor=mix(conductor,opbrThinFilm(vh,etaAbove,film,ext.extra.w,albedo),ext.extra.z);
        dielectric=mix(dielectric,specTint*opbrThinFilm(vh,etaAbove,film,ext.extra.w,fd),ext.extra.z);
    }
#endif
    vec3 F=mix(specWeight>0. ? dielectric : vec3(0.),conductor*min(1.,specWeight),metal);
#ifdef COATED
    float trans=1.-max(prepared.baseF,opbrFresnelDielectric(nl,etaAbove,eta));
    vec2 ba=prepared.alpha;
    float D=opbrGgxDAniso(H,ba);
    float G2=1./(1.+prepared.lambdaV+opbrGgxLambda(wi,ba));
#else
    float trans=1.-max(opbrFresnelDielectric(nv,etaAbove,eta),opbrFresnelDielectric(nl,etaAbove,eta));
    vec2 ba = opbrGgxAlpha(rough, ext.extra.y);
    float D = opbrGgxDAniso(H, ba);
    float G2 = 1.0 / (1.0 + opbrGgxLambda(wo, ba) + opbrGgxLambda(wi, ba));

#endif
    vec3 diffuse=eon(albedo/max(baseWeight,1e-8),diffRough,wo,wi)*baseWeight;
#ifdef COATED
    vec3 baseL=(1.-metal)*trans*diffuse*prepared.dark;
#else
    vec3 baseL=(1.-metal)*trans*diffuse*opbrDark(albedo,ext);
#endif
    diffuseTerm=lightEnergy*nl*baseL;
    if(!diffuseOnly) baseL += F*(D*G2/max(4.*nv*nl,1e-8));
#ifdef OPTICAL
    if(!diffuseOnly && multipleEnabled() && ext.extra.y==0. && ext.extra.z==0. &&
       all(equal(specTint,vec3(1.))) && specWeight==1.)
        baseL+=ggxMultiple(mix(vec3(opbrFresnelDielectric(1.,etaAbove,eta)),albedo,metal),nv,nl,rough);
#endif
    if(coatW>1e-6) {
#ifdef COATED
#ifdef ISOTROPIC
        vec3 co=prepared.coatOutgoing, ci=wi;
#else
        vec3 co=prepared.coatOutgoing, ci=L*prepared.frame;
#endif
        vec3 att=prepared.tint;
        float loss=prepared.coatF;
#else
        vec3 C=ext.coat_normal.w>0. ? normalize(ext.coat_normal.xyz) : N;
        vec3 X=opbrTangent(C,ext.coat_tangent.w>0. ? ext.coat_tangent.xyz : T);
        mat3 frame=mat3(X,cross(C,X),C);
        vec3 co=V*frame, ci=L*frame;
        float outCos=max(1e-4,co.z);
        vec3 att=opbrCoatTransOneWay(ext.coat_color_weight.rgb,coatW,coatIor,outCos);
        float loss=opbrFresnelDielectric(outCos,1.,coatIor);
#endif
        if(ci.z>1e-7) {
            att*=opbrCoatTransOneWay(ext.coat_color_weight.rgb,coatW,coatIor,ci.z);
            loss=max(loss,opbrFresnelDielectric(ci.z,1.,coatIor));
        }
        baseL*=att*(1.-coatW*loss);
        diffuseTerm*=att*(1.-coatW*loss);
        if(!diffuseOnly && co.z>0. && ci.z>0.) {
#ifdef COATED
            vec2 ca=prepared.coatAlpha;
            float cd=opbrGgxDAniso(normalize(co+ci),ca);
            float cg=1./(1.+prepared.coatLambdaV+opbrGgxLambda(ci,ca));
#else
            vec2 ca=opbrGgxAlpha(ext.coat_params.x,ext.coat_params.y);
            float cd=opbrGgxDAniso(normalize(co+ci),ca);
            float cg=1./(1.+opbrGgxLambda(co,ca)+opbrGgxLambda(ci,ca));
#endif
            baseL+=vec3(coatW*opbrFresnelDielectric(vh,1.,coatIor)*cd*cg/max(4.*co.z*ci.z,1e-8));
        }
    }

#ifndef COATED
    // Topmost Charlie fuzz sheen
    float fzW = ext.fuzz_color_weight.a;
    if (fzW > 1e-4) {
        float fzR = clamp(ext.extra.x, 0.05, 1.0);
        float invR = 1.0 / (fzR * fzR);
        float sin2H = max(0.0, 1.0 - H.z * H.z);
        float dCh = (2.0 + invR) * pow(sin2H, 0.5 * invR) * (0.5 * OPBR_INV_PI);
        float vis = 1.0 / max(4.0 * (nv + nl - nv * nl), 1e-5);
        float fzAtten = 1.0 - fzW * max(opbrFuzzAlbedo(nv, fzR), opbrFuzzAlbedo(nl, fzR));
        baseL *= fzAtten;
        diffuseTerm*=fzAtten;
        if(!diffuseOnly) baseL += ext.fuzz_color_weight.rgb * (fzW * dCh * vis);
    }

#endif
    return lightEnergy * nl * baseL;
}

#endif
