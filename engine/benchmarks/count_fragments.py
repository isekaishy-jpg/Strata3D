"""Patch an isolated source copy for synchronous, headless, diagnostic runs."""
from pathlib import Path
import sys
root = Path(sys.argv[1]).resolve()
assert root == Path.cwd() and root.parent == Path(__file__).resolve().parents[2]/"build/renderer"
def patch(name,old,new):
    path=root/name
    s=path.read_text(encoding="utf8")
    assert s.count(old)==1,old
    path.write_text(s.replace(old,new),encoding="utf8")

gpu="engine/src/gpu/vulkan.str"
rd="engine/src/gpu/readback.str"
patch(gpu,"features(gpu,&supported)", """features(gpu,&supported)
        assert(supported.fragmentStoresAndAtomics!=0)
        enabled.fragmentStoresAndAtomics=1""")
patch(gpu,"t.materials.charge=budget.PALETTE","capacity+=64")
patch(gpu,"t.materials.size<g.catalog","t.materials.size-64<g.catalog")
patch(gpu,"g.local_buffer(&t.materials,capacity,vk.VK_BUFFER_USAGE_STORAGE_BUFFER_BIT)",
      "g.buffer(&t.materials,capacity,vk.VK_BUFFER_USAGE_STORAGE_BUFFER_BIT|vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT)")
patch(gpu,"    if t.uploaded!=g.catalog.version {","""    var counters=[0 as u32;16]
    g.f.cmdUpdateBuffer(cmd,t.materials.handle,t.materials.size-64,64,&counters[0] as *u8)
    if t.uploaded!=g.catalog.version {""")
patch(rd,"use std.time","use std.time\nuse std.fmt")
patch(rd,"    if g.f.endCommandBuffer(cmd)","""    var counter_ready=vk.VkMemoryBarrier {srcAccessMask:vk.VK_ACCESS_SHADER_WRITE_BIT,dstAccessMask:vk.VK_ACCESS_HOST_READ_BIT}
    g.f.cmdPipelineBarrier(cmd,vk.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,vk.VK_PIPELINE_STAGE_HOST_BIT,0,1,&counter_ready,0,null,0,null)
    if g.f.endCommandBuffer(cmd)""")
patch(rd,"    g.ui_submitted()", """    let storage=g.lighting.materials.mapped
    if storage!=null {
        let c=&storage[g.lighting.materials.size as i64-64] as *u32
        var covered=0
        let mv=g.motion_readback.mapped
        if g.capture_motion && mv!=null {
            loop i in 0..(g.width as i64*g.height as i64) {if (mv as *u16)[i*4+3]!=0 {covered+=1}}
        }
        fmt.println("counter,{},{},{},{},{},{},{},{},{},{},{},{},{}",c[0],c[4],c[8],c[12],c[1],c[5],c[9],c[13],c[2],c[6],covered,g.profile.sets,g.profile.pipelines)
    }
    g.ui_submitted()""")
patch("shaders/lights.glsl","readonly buffer SurfaceRows { vec4 layers[]; } materials;", """readonly buffer SurfaceRows { vec4 layers[]; } materials;
#ifdef INSTRUMENT
layout(std430,set=0,binding=7) buffer Probes { uvec4 data[]; } probes;
#define COUNT(i,k) atomicAdd(probes.data[probes.data.length()-4+i][k],1u)
#endif""")
for file,key in [("mesh",0),("incident",1)]:
    name="shaders/"+file+".frag"
    patch(name,"#version 450","#version 450\n#define INSTRUMENT")
    marker="Surface surface = readSurface();" if key==0 else "surface = readSurface();"
    patch(name,marker,"""#ifdef HYBRID
    COUNT(2,0);
#else
    COUNT(KEY,0);
#endif
    if ((features&2048u)!=0u) COUNT(3,1);
    else if(layerId!=0u) COUNT(2,1);
    else if((features&60u)!=0u) COUNT(1,1);
    else COUNT(0,1);
    if(cutout.y>0. && (features&4u)!=0u) COUNT(0,2);
    if((features&UNLIT)!=0u) COUNT(1,2);
    MARKER""".replace("KEY",str(key)).replace("MARKER",marker))
patch("shaders/lighting/direct.glsl","vec2 shadowDepth(ivec2 at) {","""vec2 shadowDepth(ivec2 at) {
#ifdef INSTRUMENT
    COUNT(3,0);
#endif""")
study="examples/openpbr/src/openpbr_study.str"
patch(study,"    let buffers=sstr.starts_with(trial,", "    gpu.profile.enabled=true\n    let buffers=true || sstr.starts_with(trial,")
