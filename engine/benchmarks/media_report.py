"""MediaLab --route, --measure, --cloud and the finite-slab run."""
from pathlib import Path
import csv
import sys
import numpy as np
from PIL import Image

src = Path(sys.argv[1])
out = Path(__file__).parent/"r23"/"media"
out.mkdir(parents=True,exist_ok=True)

def records(path, tag):
    return [row[1:] for row in csv.reader((src/path).open()) if row and row[0] == tag]

def write(name, header, data):
    with (out/name).open("w",newline="") as f:
        writer=csv.writer(f,lineterminator="\n")
        writer.writerow(header.split())
        writer.writerows(data)

def images(name, count):
    a = np.fromfile(src/(name+".f16"), np.float16).reshape(count,180,320,4)[...,:3].astype(np.float32)
    assert np.isfinite(a).all() and a.min()>=0
    return a

def save(name, a):
    Image.fromarray(np.uint8(255*np.clip(a,0,1)**(1/2.2)+.5)).save(out/name)

slabs=records("media-lab.csv","slab")
assert len(slabs)==42 and max(float(row[-1]) for row in slabs)<.003
write("slabs.csv","depth mode targetR targetG targetB r g b error",slabs)
ref=images("reference",37)
current=images("current",37)
metrics=[]
timings=[]
bench=records("gridbench.csv","grid")
for i,name in enumerate(["low","balanced","fine","reference","current"]):
    a=images(name,37)
    if name=="balanced":
        save("rooms.png",np.vstack([np.hstack([a[i],a[j]]) for i,j in [(8,17),(32,33),(34,35)]]))
        assert np.max(abs(a[[0,12,16,20,24]]-current[[0,12,16,20,24]]))==0
    if name=="reference":
        continue
    for frame in range(32):
        err=abs(a[frame]-ref[frame])
        diff=abs(a[frame]-current[frame])
        metrics.append([name,frame,err.mean(),np.quantile(err,.95),err.max(),diff.mean(),diff.max()])
    for run in range(3):
        rows=np.array([r[3:7] for r in bench if int(r[0])==run and int(r[1])==i and int(r[2])>=24],float)
        assert len(rows)==120
        timings.append([name,run,*np.median(rows,axis=0),np.quantile(rows[:,0],.95)])
    print(name, "MAE",abs(a[:32]-ref[:32]).mean(), "GPU,inject,march,bytes,p95",np.median(np.array([r[2:] for r in timings[-3:]]),axis=0))
write("route.csv","grid frame mae p95 peak delta_current peak_current",metrics)
write("timings.csv","grid run gpu_us inject_us march_us bytes gpu95_us",timings)
sky=images("cloud",12)
cloud=records("media-cloud.csv","cloud")
assert len(cloud)==12 and np.array_equal(sky[0],sky[4]) and np.array_equal(sky[0],sky[11])
for i,c in enumerate(cloud):
    c.extend([abs(sky[i]-sky[0]).mean(),abs(sky[i]-sky[0]).max()])
save("weather.png",np.vstack([np.hstack([sky[i],sky[j]]) for i,j in [(0,2),(7,8),(9,10)]]))
write("weather.csv","frame view x seconds sun_angle coverage shadow_update inject_us march_us cloud_us mae peak",cloud)
