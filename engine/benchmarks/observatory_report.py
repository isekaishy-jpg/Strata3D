"""Join the presentation, simulation and submission logs by ID, never by file position."""
from pathlib import Path
from statistics import median
from math import ceil
import csv
import hashlib
import json
import sys

ROOT=Path(__file__).resolve().parent
DATA=ROOT.parents[1]/"build/renderer/r23"
OUT=ROOT/"r23/observatory"
OUT.mkdir(exist_ok=True)
COSTS="elapsed_us gpu_us record_us source_us horizon_us atlas_us motion_us cloud_us inject_us march_us world_us alpha_us meter_us lens_us display_us stream_us capture_us".split()


def read(folder,file):
    with (folder/file).open(encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def save(name, rows):
    with (OUT/name).open("w",newline="") as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def log(folder,key):
    with (folder/"obs.log").open(encoding="utf-8-sig") as f:
        lines=list(f)
    start=next(i for i,line in enumerate(lines) if line.startswith(key+","))
    return list(csv.DictReader(lines[start:]))


def trial(prefix,preset,repeat):
    folder=DATA/f"{prefix}-{preset}-{repeat}"
    rows=read(folder,"frames.csv")
    control=log(folder,"serial")
    assert len(rows)==7224 and len(control)==7226, (folder,len(rows),len(control))
    assert len({row["device"] for row in rows})==1
    missed=[]
    previous=0
    for seq,row in enumerate(rows,1):
        assert int(row["frame"])==seq==int(row["parent"]), (folder,seq)
        assert int(row["submission"])>previous
        previous=int(row["submission"])
        assert row["presented"]==row["gpu_valid"]=="true"
        assert row["readback_us"]=="0" and row["samples"]=="1" and row["invocations"]=="false"
        assert [int(row[k]) for k in ("width","height","display_w","display_h")]==[1920,1080,1920,1080]
        c=control[seq-1]
        assert int(c["serial"])==seq and c["view"]==row["view"] and c["settings"]==row["settings"]
        assert c["stream_us"]==row["stream_us"]
        for key in ("tick","route","ready","uploaded","elapsed_us","observed","plane_tick"):
            row[key]=c[key]
        if seq>24 and int(c["elapsed_us"])>16667:
            missed.append([seq,int(c["tick"]),int(c["elapsed_us"])])
    stats=[]
    for leg in range(7):
        use=[r for r in rows[24:] if leg==0 or int(r["route"])==leg]
        assert len(use)==(1200 if leg else 7200)
        peak=max(use,key=lambda r:int(r["elapsed_us"]))
        result=dict(quality=preset,repeat=repeat,leg=leg,n=len(use),cold=int(rows[0]["elapsed_us"]),
                    over=sum(int(r["elapsed_us"])>16667 for r in use),
                    worst_tick=int(peak["tick"]),worst=int(peak["elapsed_us"]),
                    not_ready=sum(r["ready"]=="false" for r in use),uploaded=sum(int(r["uploaded"]) for r in use),
                    refresh=sum(bool(int(r["observed"])&1) for r in use),
                    samples=sum(int(r["capture_us"])>0 for r in use))
        for key in COSTS:
            v=sorted(int(r[key]) for r in use if key!="capture_us" or int(r[key])>0)
            for p in (50,95,99):
                result[f"{key}_{p}"]=v[ceil(p*len(v)/100)-1] if v else 0
        for key in ("reserved_bytes","retired_bytes","parked_bytes","heap_peak","mesh_bytes","textures","volume_bytes","mesh_draws","triangles","shadow_triangles"):
            result[f"{key}_max"]=max(int(r[key]) for r in use)
            result[f"{key}_end"]=int(use[-1][key])
        stats.append(result)
    return stats,missed


def timings(prefix,name):
    all_runs=[]
    deadlines={}
    for quality in ("balanced","high"):
        for rep in ("a","b"):
            data,late=trial(prefix,quality,rep)
            all_runs.extend(data)
            deadlines[quality+"-"+rep]=late
    save(name+"-runs.csv",all_runs)
    # Keep each missed deadline addressable by submission and tick.
    with (OUT/(name+"-misses.csv")).open("w") as f:
        f.write("quality_repeat,frame,tick,queued_us\n")
        for label,triples in deadlines.items():
            for seq,tick,dt in triples:
                f.write(f"{label},{seq},{tick},{dt}\n")
    summary=[]
    for quality in ("balanced","high"):
        for leg in range(7):
            runs=[r for r in all_runs if r["quality"]==quality and r["leg"]==leg]
            result=dict(quality=quality,leg=leg)
            for k in ("elapsed_us_50","elapsed_us_95","elapsed_us_99","gpu_us_50","gpu_us_95","record_us_50","source_us_50","over"):
                sample=[r[k] for r in runs]
                result[k]=median(sample)
                result[k+"_range"]=max(sample)-min(sample)
            summary.append(result)
            print(*result.values())
    save(name+"-median.csv",summary)


def hall(prefix, name):
    """Compare stable poses inside the two complete laps. No extra GPU captures."""
    samples=[]
    groups=[("off",1392,1410),("on",1422,1440),("closed",1650,1660),("open",1731,1740)]
    for quality in ("balanced","high"):
        for rep in ("a","b"):
            folder=DATA/f"{prefix}-{quality}-{rep}"
            frames=read(folder,"frames.csv")
            controls=log(folder,"serial")
            for lap in range(2):
                poses=[]
                for state,lo,hi in groups:
                    start=24+lap*3600+lo
                    selected=frames[start:start+hi-lo]
                    joined=controls[start:start+hi-lo]
                    assert len(selected)==hi-lo
                    assert all(s["serial"]==f["parent"] and int(s["tick"])==lo+i
                               for i,(s,f) in enumerate(zip(joined,selected)))
                    coords={tuple(float(s[field]) for field in ("eye_x","eye_y","eye_z","aim_x","aim_y","aim_z"))
                            for s in joined}
                    assert len(coords)==1
                    poses.append(coords.pop())
                    row=dict(quality=quality,repeat=rep,lap=lap,state=state,first_tick=lo,last_tick=hi-1)
                    for k in ("source_us","gpu_us","horizon_us","world_us","atlas_us","lights","triangles","mesh_draws"):
                        row[k]=median(int(f[k]) for f in selected)
                    samples.append(row)
                assert poses[0]==poses[1] and poses[2]==poses[3]
    save(name+"-hall.csv",samples)


def shots(prefix):
    from PIL import Image, ImageDraw
    import numpy as np
    base=DATA/prefix
    metadata=[]
    for preset,folder in [("balanced",base),("high",DATA/(prefix+"-high"))]:
        cameras=log(folder,"shot")
        frames=read(folder,"frames.csv")
        assert len(cameras)==32
        last=0
        for k in cameras:
            pic=k["shot"]
            last+=8+int(k["settle_frames"])
            f=frames[last-1]
            assert k["ready"]=="true" and f["view"]==k["view"] and f["settings"]==k["settings"]
            path=folder/(pic+".png")
            row=dict(k,preset=preset,renderer_png_sha256=hashlib.sha256(path.read_bytes()).hexdigest())
            row.update((key,f[key]) for key in "width height samples draws triangles shadow_triangles mesh_bytes textures reserved_bytes parked_bytes gpu_us record_us source_us capture_us volume_bytes skin_runs".split())
            settled=frames[last-8-int(k["settle_frames"]):last]
            for key in ("shadow_triangles","skin_runs","skin_vertices","inject_us","march_us","cloud_us","remap_bytes"):
                row[key+"_peak"]=max(int(r[key]) for r in settled)
            metadata.append(row)
            if pic in ("dawn","crossing","headland","servo","climb","night","sealed","door","dive","cavern","spray","lamp","unlit","actuator","ridge","arch","tunnel","inland"):
                Image.open(path).save(OUT/(preset+"-"+pic+".png"),compress_level=7)
            if preset=="balanced":
                for ext in ("hdr16","mv16"):
                    data=np.fromfile(folder/(pic+"."+ext),dtype=np.float16)
                    assert data.size==1280*720*4 and np.isfinite(data).all()
        assert last==len(frames)
    save("poses.csv",metadata)
    for suffix,expected in [("",32),("-motion",268)]:
        folder=DATA/(prefix+suffix)
        direct=DATA/(prefix+suffix+"-direct")
        images=list(folder.glob("*.png"))
        assert len(images)==len(list(direct.glob("*.png")))==expected
        for path in images:
            assert path.read_bytes()==(direct/path.name).read_bytes(), path
        print("direct parity",expected)
    save("motion.csv",log(DATA/(prefix+"-motion"),"serial"))
    # Every marked event has a nine-tick inspection window. Save a contact
    # sheet of each triplet and a checksum for all original frames.
    folder=DATA/(prefix+"-motion")
    frames={int(path.stem.split("-")[-1]):path for path in folder.glob("*.png")}
    save("motion-images.csv",[dict(tick=t,file=p.name,sha256=hashlib.sha256(p.read_bytes()).hexdigest())
                              for t,p in sorted(frames.items())])
    events=[600,913,1200,1324,1384,1410,1660,1730,1800,2400,2514,2630,2750,3000,3240,3312,3432,3552]
    for n in range(3):
        sheet=Image.new("RGB",(3*448,6*276))
        draw=ImageDraw.Draw(sheet)
        for j,tick in enumerate(events[n*6:n*6+6]):
            assert all(t in frames for t in range(tick-4,tick+5))
            for c,dt in enumerate((-4,0,4)):
                path=frames[tick+dt]
                with Image.open(path) as im:
                    sheet.paste(im.resize((448,252),Image.Resampling.LANCZOS),(c*448,j*276))
                draw.text((c*448+8,j*276+256),path.stem,fill="white")
        sheet.save(OUT/f"transitions-{n+1}.png")


if __name__=="__main__":
    if sys.argv[1]=="shots":
        shots(sys.argv[2])
    else:
        timings(sys.argv[1],sys.argv[2])
        hall(sys.argv[1],sys.argv[2])
