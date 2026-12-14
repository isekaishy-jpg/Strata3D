#version 450
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec4 rowX;
layout(location=3) in vec4 rowY;
layout(location=4) in vec4 rowZ;
layout(location=5) in vec4 base;
layout(location=6) in vec4 params;
layout(location=7) in vec4 specular;
layout(location=8) in vec4 emission;
layout(location=9) in vec2 opacity;
layout(location=10) in uint instanceFlags;
layout(location=11) in vec4 tangent;
layout(location=12) in vec2 texcoord;
layout(location=7) flat out uint features;
layout(location=8) out vec4 basis;
layout(location=9) out vec2 uv;
layout(push_constant) uniform Camera { vec4 right, vertical, forward, eye; } camera;
layout(location=0) out vec3 n;
layout(location=1) out vec3 view;
layout(location=2) flat out vec4 baseMetal;
layout(location=3) flat out vec4 weights;
layout(location=4) flat out vec4 spec;
layout(location=5) flat out vec4 emit;
layout(location=6) flat out vec2 cutout;

void main() {
    vec4 p = vec4(position, 1);
    vec3 world = vec3(dot(rowX,p), dot(rowY,p), dot(rowZ,p));
    vec3 d = world - camera.eye.xyz;
    gl_Position = vec4(dot(d,camera.right.xyz)*camera.right.w,
                       dot(d,camera.vertical.xyz)*camera.vertical.w,
                       camera.forward.w, dot(d,camera.forward.xyz));
    mat3 model = transpose(mat3(rowX.xyz,rowY.xyz,rowZ.xyz));
    n = normalize(transpose(inverse(model)) * normal);
    basis = vec4(model*tangent.xyz,tangent.w*sign(determinant(model)));
    uv = texcoord;
    view = -d;
    baseMetal = base;
    weights = params;
    spec = specular;
    emit = emission;
    features = instanceFlags;
    cutout = opacity.xy;
}
