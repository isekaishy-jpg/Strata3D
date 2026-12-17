"""Generate the Temporal Lab route report from unchanged GPU output."""
from pathlib import Path
import csv
import sys
from scipy.ndimage import shift

import numpy as np
from PIL import Image
names="classic stable half two-thirds three-quarters native reject velocity super".split()

d=Path(sys.argv[1])
out=Path(__file__).parent/"r23"/"temporal"
out.mkdir(exist_ok=True)
def records(file,tag):
    with (d/file).open() as f:
        return np.array([list(map(int,r[1:])) for r in csv.reader(f) if r and r[0]==tag])

def write(name,header,rows):
    with (out/name).open("w",newline="") as f:
        w=csv.writer(f)
        w.writerow(header.split(","))
        w.writerows(rows)

def raw(n):
    x=np.fromfile(d/(n+".raw"),np.uint8).reshape(48,-1,640 if n=='super' else 320,4)[:,:,:,2::-1]
    if n=='super':x=np.mean(x.reshape(48,180,2,320,2,3),(2,4))
    return x.astype(np.float32)

def motion(i):
    eye=max(0,min(i-11,12))*.026-max(0,i-35)*.022
    return (max(0,i-23)*.056-.63-eye)*180/2.75

ref=raw("super")
rows=[]
worst=[]
for n in names[:6]:
    x=raw(n)
    residual=x-ref
    delta=np.abs(residual)
    avg=delta.mean(axis=(1,2,3))
    frame=int(avg.argmax())
    worst.append(np.hstack([x[frame],ref[frame],np.minimum(255.,delta[frame]*4)]))
    # Warp the opaque front face to a fixed display position using the
    # authored translation. Sample its trailing side on rightward motion.
    tracked=np.stack([shift(y,(0,-motion(i),0),order=1) for i,y in enumerate(residual)])
    shimmer=np.abs(np.diff(tracked[24:,56:122,132:188],axis=0)).mean()
    trail=np.abs(tracked[24:,56:122,130:136]).mean()
    edge=x[:12,64:105,147:191]
    detail=np.abs(np.diff(edge,axis=2)).mean()/np.abs(np.diff(ref[:12,64:105,147:191],axis=2)).mean()
    # The supersampled fence is stationary and has no lamp or vegetation.
    fence=ref[:12,64:105,147:191]
    overshoot=np.maximum(0.,edge-fence.max(axis=2,keepdims=True)).max()
    stats=[delta.mean(),np.percentile(delta,95),delta.max(),(delta>8).mean(),frame,
           x[4:12].std(axis=0).mean(),shimmer,trail,detail,overshoot,avg[0],avg[9:12].mean()]
    print(n, [round(float(y),4) for y in stats])
    rows.append([n]+[round(float(y),6) for y in stats])
write("quality.csv","path,mae,p95,peak,frac_over_8,worst,static_sigma,tracked_shimmer,trail_mae,wire_contrast_ratio,overshoot,first_mae,settled_mae",rows)
Image.fromarray(np.vstack(worst).astype(np.uint8)).save(out/"worst.png")
Image.fromarray(np.hstack([raw(n)[32] for n in ["two-thirds","reject","velocity"]]).astype(np.uint8)).save(out/"views.png")
write("adaptive.csv","frame,view,scale,width,height,changes",records("temporal-post.csv","adaptive"))
for tag,file,labels,start,cols in [
    ("resolve","temporal-times.csv",names[:6],5,"gpu,resolve,reserved,atlas,horizon,alpha"),
    ("post","temporal-grade.csv",["grade","auto","bloom","lut","shutter","focus","combined"],3,
     "gpu,lens,meter,bloom,display,overlay,reserved")]:
    measurements=records(file,tag)
    times=[]
    for index,label in enumerate(labels):
        pair=[]
        for run in range(3):
            x=measurements[(measurements[:,0]==run)&(measurements[:,1]==index)&(measurements[:,2]>=24),start:]
            assert len(x)==120
            y=[*np.median(x,axis=0),np.percentile(x[:,0],95)]
            times.append([label,run]+y)
            pair.append(y)
        print(label,*np.median(pair,axis=0))
    write(tag+".csv","path,run,"+cols+",p95_gpu",times)
