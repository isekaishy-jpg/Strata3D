#version 450
layout(set=0,binding=0) uniform sampler2D source;
layout(location=0) out vec4 reduced;
void main(){
    ivec2 at=ivec2(gl_FragCoord.xy)*2, hi=textureSize(source,0)-1;
    reduced=vec4(0);
    for(int j=0;j<2;j++) for(int i=0;i<2;i++){
        vec4 p=texelFetch(source,min(hi,at+ivec2(i,j)),0);
        if(p.a>0. && (reduced.a==0. || p.a<reduced.a)) reduced=p;
    }
}
