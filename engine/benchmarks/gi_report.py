"""Collect deterministic probe diagnostics. Run after gi_reference, gi_image and gi_lab."""
from pathlib import Path
import sys
import csv
import shutil
import numpy as np
from PIL import Image

src = Path(sys.argv[1])
dest = Path(__file__).parent / "r23" / "gi"
dest.mkdir(exist_ok=True, parents=True)
rows = list(csv.reader((src / "gi-lab.csv").open()))
for name, cols in {
    "sense": "scene,mode,debug,tick,r,g,b,last_field_upload,options,flags",
    "cost": "scene,bake_ns,stream_ns,raster_ns,probes,aborted,faces,latency,staging",
    "route": "tick,phase,away,target,station,near,outer,camera,updates,ns,bytes,age",
}.items():
    records = [row[1:] for row in rows if row[0] == name]
    (dest / (name + ".csv")).write_text(cols + "\n" + "".join(",".join(row) + "\n" for row in records))
shutil.copyfile(src / "reference.csv", dest / "reference.csv")
ref = np.loadtxt(src / "gi-image.csv", delimiter=",", skiprows=1)[:, 5:].reshape(6, 1024, 3)
data = np.array([row[1:] for row in rows if row[0] == "pixel"], dtype=float).reshape(6, 2, 1024, 10)
assert data[..., -1].max() < .002
gpu = data[..., 6:9]
assert np.max(gpu[1]) == 0
names = ["Wall", "Sealed", "Open", "Strip", "Moving", "Sky"]
sheet = []
results = ["scene,mode,reference_red,receiver_red,rms_rgb,p95,peak,gpu_cpu_peak"]
for i, name in enumerate(names):
    band = [ref[i], *gpu[i]]
    for j, method in enumerate(["bake", "raster"]):
        err = np.linalg.norm(gpu[i,j] - ref[i], axis=-1)
        metrics = [ref[i,:,0].mean(), gpu[i,j,:,0].mean(), np.sqrt((err**2).mean()),
                   np.quantile(err, .95), err.max(), data[i,j,:,-1].max()]
        results.append(name + "," + method + "," + ",".join(f"{x:.7f}" for x in metrics))
        band.append(np.stack([err*4, err*.9, err*.3], axis=-1))
    sheet.append(np.vstack([a.reshape(32,32,3) for a in band]))
pixels = np.clip(np.hstack(sheet), 0, 1)**(1/2.2)
Image.fromarray(np.uint8(pixels*255+.5)).resize((768,640), Image.Resampling.NEAREST).save(dest / "irradiance.png")
(dest / "error.csv").write_text("\n".join(results) + "\n")
route = np.loadtxt(dest / "route.csv", delimiter=",", skiprows=1, usecols=[0,3,4,6,7,8,9,10,11])
assert len(route)==120 and route[:,5].max()<=8
parts = ["""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 800 295">
<rect width="800" height="295" fill="#111d2c"/>
<rect x="292" y="55" width="216" height="185" fill="#1b3442"/>
<g font-family="sans-serif" font-size="13" fill="#edf5fc">
<text x="46" y="27" font-weight="bold">Red irradiance / π</text>
<text x="334" y="79">Sensor offscreen</text>"""]
for k in range(4):
    y = 240 - 60*k
    parts.append(f'<path d="M46 {y}H766" stroke="#526577"/><text x="13" y="{y+5}">{.2*k:.1f}</text>')
for t,label in [(1,"Tick 1"),(24,"Open"),(42,"Turn"),(78,"Return"),(80,"Close"),(120,"120")]:
    x=40+t*6
    y=282 if t==80 else 262
    parts.append(f'<text x="{x}" y="{y}" text-anchor="middle">{label}</text>')
for i,label,color in [(1,"Reference","#f6cb83"),(2,"Station","#68ded7"),(3,"Coarse","#af99ea"),(4,"Onscreen","#f09696")]:
    x = 114 + i*126
    parts.append(f'<text x="{x}" y="27" fill="{color}">{label}</text>')
    points=[]
    for row in route:
        t=row[0]
        if i==4 and 42<=t<78:
            continue
        move = not points or (t==78 and i==4)
        points.append(("M" if move else "L")+f"{40+t*6:.0f},{240-row[i]*300:.2f}")
    parts.append(f'<path fill="none" stroke-width="2" stroke="{color}" d="{" ".join(points)}"/>')
parts.append("</g></svg>")
(dest / "door.svg").write_text("\n".join(parts), encoding="utf8")
print(*results, sep="\n")
print(route[[23,24,41,77,79,80,81,82],:])
