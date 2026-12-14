#version 450
layout(location=0) flat in vec4 color;
layout(location=1) in vec2 uv;
layout(location=2) flat in vec4 bounds;
layout(set=0,binding=0) uniform sampler2D source;
layout(push_constant) uniform Paint { uint mode; } paint;
layout(location=0) out vec4 pixel;
// Bilinear within an atlas cell. UVs may already be cropped by the kit,
// so round out to the containing texels before clamping to their centers.
vec4 filteredImage() {
    vec2 size=vec2(textureSize(source,0));
    vec2 lo=(floor(bounds.xy*size+.001)+.5)/size;
    vec2 hi=max(lo,(ceil(bounds.zw*size-.001)-.5)/size);
    vec2 footprint=fwidth(uv);
    // Each bilinear tap covers two texels per axis. Bound the cost at 16
    // taps only for heavy reductions. Magnification uses a single tap.
    ivec2 n=ivec2(clamp(ceil(.5*footprint*size-.001),1.,4.));
    vec4 texel=vec4(0.);
    for (int y=0;y<n.y;y++) for (int x=0;x<n.x;x++) {
        vec2 pos=uv+((vec2(x,y)+.5)/vec2(n)-.5)*footprint;
        texel+=textureLod(source,clamp(pos,lo,hi),0.);
    }
    texel/=float(n.x*n.y);
    // The compositor expects straight alpha. Unassociate once, after filtering.
    return vec4(texel.rgb/max(texel.a,1e-7),texel.a);
}

void main() {
    // The display pass uses straight alpha on a display-referred UNORM target.
    pixel=color;
    if (paint.mode==1u) pixel*=filteredImage();
    if (paint.mode==3u) pixel*=texture(source,uv);
    if (paint.mode==2u) pixel.a*=texture(source,uv).r;
}
