"""Isolate numerical changes from changes to storage, scheduling and ordering.

Build only inside a disposable copy. Neither capture tree is writable here.
Forward the original receiver and horizon estimators, retaining the new
descriptor layout and supporting the compute reads in the shared header.
"""
from pathlib import Path
import shutil
import sys

data=Path(__file__).resolve().parents[2]/"build/renderer"
old,new,out=[data/x for x in sys.argv[1:]]
assert not out.exists() and out.resolve().parent==data.resolve()
out.mkdir()
for part in ("examples","engine","shaders"):
    shutil.copytree(new/"Strata3D"/part,out/part)
for kind in ("horizon","gather","reconstruct"):
    file=Path("shaders/lighting")/(kind+".glsl")
    text=(old/"Strata3D"/file).read_text()
    if kind!="reconstruct":
        for key in "lpqr":
            text=text.replace(f"texelFetch(incident,{key},0)",f"INCIDENT_AT({key})")
    (out/file).write_text(text)
file=Path("shaders/lighting/direct.glsl")
a=(old/"Strata3D"/file).read_text()
b=(out/file).read_text()
start,end="float occluderVisibility(","vec3 bounceSource="
legacy=a[a.index(start):a.index(end)]
legacy=legacy.replace("grid.shadowConfig.z","float(grid.shadowTiles[i].z)")
legacy=legacy.replace("ivec2(i%4,i/4)*512","ivec2(grid.shadowTiles[i].xy)")
(out/file).write_text(b[:b.index(start)]+legacy+b[b.index(end):])
# 2.2 left mode bits where camera.right.x belongs. Reproduce their
# float value on the target GPU (denormals flush to zero) exclusively
# for the old bilateral filter. Production always restores the camera.
file=out/"engine/src/gpu/vulkan.str"
s=file.read_text()
anchor="        let set=if g.plan.filter {light.fused_set"
i=s.index(anchor)
j=s.rindex("        g.f.cmdPushConstants",0,i)
file.write_text(s[:j]+"""        var legacy=g.camera
        if g.plan.filter {legacy.right[0]=0.0}
        g.f.cmdPushConstants(cmd,g.light.layout,visibility.STAGES,0,sizeof(material.Camera) as u32,&legacy as *u8)
"""+s[i:])
