// Everything here is invariant over the clustered light list. The full
// evaluator remains available for advanced lobes and the reference probe.
struct PreparedCoat {
    vec3 outgoing, tint, dark;
    vec2 alpha, coatAlpha;
    mat3 frame;
    vec3 coatOutgoing;
    float above, eta, baseF, coatF, lambdaV, coatLambdaV;
};
PreparedCoat prepared;
void prepareCoated(vec3 N,vec3 X,vec3 Y,vec3 V,vec3 base,float rough,float ior,float weight,OpenPbrExt ext,uint layerId) {
    float nv=max(dot(N,V),.001);
    prepared.outgoing=vec3(dot(V,X),dot(V,Y),nv);
    float cw=ext.coat_color_weight.a;
    float ci=max(ext.coat_params.z,1.0001);
    prepared.above=1./mix(1.,1./ci,cw);
    float e=clamp((ior-prepared.above)/(ior+prepared.above)*sqrt(max(weight,0.)),-.999999,.999999);
    prepared.eta=prepared.above*(1.+e)/(1.-e);
    prepared.baseF=opbrFresnelDielectric(nv,prepared.above,prepared.eta);
    prepared.alpha=opbrGgxAlpha(rough,ext.extra.y);
    prepared.lambdaV=opbrGgxLambda(prepared.outgoing,prepared.alpha);
    prepared.dark=opbrDark(base,ext);
    if(cw>1e-6) {
#ifdef ISOTROPIC
        prepared.coatOutgoing=vec3(prepared.outgoing.xy,dot(V,N));
#else
        vec3 C=ext.coat_normal.w>0. ? normalize(ext.coat_normal.xyz) : N;
        vec3 T=opbrTangent(C,ext.coat_tangent.w>0. ? ext.coat_tangent.xyz : X);
        prepared.frame=mat3(T,cross(C,T),C);
        prepared.coatOutgoing=V*prepared.frame;
#endif
        float outCos=max(1e-4,prepared.coatOutgoing.z);
        prepared.tint=opbrCoatTransOneWay(ext.coat_color_weight.rgb,cw,ci,outCos);
        prepared.coatF=opbrFresnelDielectric(outCos,1.,ci);
        vec2 axes=materials.layers[((layerId&131071u)-1u)*16u+9u].xy;
        prepared.coatAlpha=all(greaterThan(axes,vec2(0.))) ? axes : opbrGgxAlpha(ext.coat_params.x,ext.coat_params.y);
        prepared.coatLambdaV=opbrGgxLambda(prepared.coatOutgoing,prepared.coatAlpha);
    }
}
