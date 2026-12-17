"""Instrument private copies of both Study clients. Never edit either snapshot."""
from pathlib import Path
import csv
import json
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image

BASE = Path(__file__).resolve().parents[2] / "build/renderer"
W, H = 1920, 1080
INSTRUMENT = """
        if buffers {
            let frame_mv=gpu.motion_pixels();let frame_hdr=gpu.linear_pixels();let frame_rgba=gpu.output_pixels()
            if frame_mv==null || frame_hdr==null || frame_rgba==null {return 97}
            var scratch=mem.Arena.new(&mem.heap);defer scratch.destroy()
            let nm=fmt.format(&scratch,"{}.mv",k);let nh=fmt.format(&scratch,"{}.hdr",k)
            let nr=fmt.format(&scratch,"{}.rgba",k)
            let vm=fs.write_file(nm,(frame_mv as *u8)[0..16588800]) catch {return 98}
            let vh=fs.write_file(nh,(frame_hdr as *u8)[0..16588800]) catch {return 98}
            let vr=fs.write_file(nr,(frame_rgba as *u8)[0..8294400]) catch {return 98}
            if vm!=16588800 || vh!=16588800 || vr!=8294400 {return 99}
            fmt.println("jitter {} {} {}",k,gpu.history.offset[0],gpu.history.offset[1])
        }
"""


def prepare(snapshot, dest):
    root = BASE / snapshot
    src = root / "Strata3D"
    dest.mkdir(parents=True)
    project = dest / "study"
    shutil.copytree(src / "examples/openpbr/src", project / "src")
    cfg = (src / "examples/openpbr/strata.toml").read_text()
    (project / "strata.toml").write_text(cfg.replace("../../engine", Path(os.path.relpath(src / "engine",project)).as_posix()))
    main = project / "src/openpbr_study.str"
    s = main.read_text()
    pos = s.index("        if k%5==4", s.index("fn audit_frames("))
    main.write_text(s[:pos]+INSTRUMENT+s[pos:])
    env = dict(os.environ, STRATA_HOME=str(root / "strata"), VK_INSTANCE_LAYERS="VK_LAYER_KHRONOS_validation",
               VK_LAYER_VALIDATE_SYNC="1", STRATA3D_CACHE=str(dest / "cache"))
    exe = dest / "instrumented.exe"
    subprocess.run([root / "strata/target/release/strata.exe","build","src/openpbr_study.str","-o",exe],
                   cwd=project,env=env,check=True)
    with (dest / "run.log").open("w") as log:
        subprocess.run([exe,"--audit","buffers"],env=env,cwd=dest,check=True,stdout=log,stderr=log)
    lines=(dest / "run.log").read_text()
    assert not any(word in lines for word in ("VUID-", "SYNC-HAZARD", "Validation Error")), dest


def normal(z,jitter):
    # The hybrid path reconstructs normals from nearest-depth edges.
    # Compare this signal at native resolution using the same estimator
    # on both motion depth images. There is no stored normal attachment.
    y,x = np.indices(z.shape,dtype=np.float32)
    ray = np.stack(((x+.5-W*(.5+.5*jitter[0]))/(1.66*H),
                    -(y+.5-H*(.5+.5*jitter[1]))/(1.66*H), np.ones_like(z)), axis=2)
    p = ray*z[...,None]
    def edge(i):
        a,b = np.roll(z,1,i),np.roll(z,-1,i)
        if i==1:
            a[:,0]=0
            b[:,-1]=0
        else:
            a[0]=0
            b[-1]=0
        dl,dr = np.where(a>0,abs(a-z),1e10),np.where(b>0,abs(b-z),1e10)
        flat = (np.minimum(dl,dr)>z*.05)&((np.maximum(dl,dr)>=1e10)|
                (abs(z/np.maximum(a,1e-9)+z/np.maximum(b,1e-9)-2)>.004))
        out = np.where((dl<dr)[...,None],p-np.roll(p,1,i),np.roll(p,-1,i)-p)
        out[flat]=0
        out[...,1-i][flat]=z[flat]*(1 if i else -1)/(1.66*H)
        return out
    result=np.cross(edge(1),edge(0))
    result*=np.where((result*p).sum(axis=2)>0,-1,1)[...,None]
    return result/np.maximum(np.linalg.norm(result,axis=2,keepdims=True),1e-12)


def load(dest,i):
    def read(suffix):
        a=np.fromfile(dest/f"{i}.{suffix}",np.uint8 if suffix=="rgba" else np.float16).reshape(H,W,4)
        assert np.isfinite(a).all()
        return a.astype(np.float32) if suffix!="rgba" else a
    mv=read("mv")
    jitter=next([float(x) for x in l.split()[2:]] for l in (dest/"run.log").read_text().splitlines()
                if l.startswith(f"jitter {i} "))
    return dict(rgba=read("rgba"),linear=read("hdr")[...,:3],velocity=mv[...,:2],previous_depth=mv[...,2],
                depth=mv[...,3],reconstructed_normal=normal(mv[...,3],jitter))


def temporal(a,old):
    y,x=np.indices((H,W),dtype=np.float32)
    x+=a["velocity"][...,0]
    y+=a["velocity"][...,1]
    z=a["previous_depth"]
    inside=(z>0)&(x>=0)&(x<=W-1)&(y>=0)&(y<=H-1)
    ix=np.clip((x+.5).astype(int),0,W-1)
    iy=np.clip((y+.5).astype(int),0,H-1)
    accept=inside&(abs(old["depth"][iy,ix]-z)<=np.maximum(.006,.018*z))
    a["rejection"]=(~accept)&(a["depth"]>0)
    # Linear HDR residual after reprojecting into the preceding frame.
    x=np.clip(x,0,W-1)
    y=np.clip(y,0,H-1)
    u,v=x.astype(int),y.astype(int)
    ux,vy=np.minimum(W-1,u+1),np.minimum(H-1,v+1)
    tx,ty=(x-u)[...,None].astype(np.float32),(y-v)[...,None].astype(np.float32)
    c=old["linear"]
    prior=(c[v,u]*(1-tx)+c[v,ux]*tx)*(1-ty)+(c[vy,u]*(1-tx)+c[vy,ux]*tx)*ty
    a["warped_residual"]=np.where(accept[...,None],a["linear"]-prior,0.0)


def report(folder):
    rows=[]
    prev=None
    for i in range(15):
        pair=[load(folder/name,i) for name in ("before","after")]
        if prev:
            for a,b in zip(pair,prev):
                temporal(a,b)
        left,right=pair
        for k in left:
            diff=np.abs(left[k].astype(np.float32)-right[k].astype(np.float32))
            peak=diff.max(axis=2) if diff.ndim==3 else diff
            rows.append(dict(frame=i,signal=k,peak=float(peak.max()),mean=float(diff.mean()),
                             p95=float(np.percentile(peak,95)),pixels=int(np.count_nonzero(peak)),area=float((peak>0).mean())))
        prev=pair
    with (folder/"difference.csv").open("w",newline="") as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    for key in dict.fromkeys(r["signal"] for r in rows):
        worst=max((r for r in rows if r["signal"]==key),key=lambda r:(r["peak"],r["mean"]))
        print(key,worst)
        for name in ("before","after"):
            frame=worst["frame"]
            raw=np.fromfile(folder/name/f"{frame}.rgba",np.uint8).reshape(H,W,4)
            Image.fromarray(raw[...,2::-1]).save(folder / f"{name}-{frame}.png")


if __name__=="__main__":
    dest=BASE/sys.argv[1]
    if len(sys.argv)==4:
        for name,snap in zip(("before","after"),sys.argv[2:]):
            prepare(snap,dest/name)
    report(dest)
