"""Summarize LightLab and ClusterLab captures and independent reference grids."""
from pathlib import Path
from collections import defaultdict
import sys
import csv
import numpy as np
from fit_rect import ggx


def glints(samples):
    # Analytic unit sphere hit in the centre 33**2 pixels, projected GGX.
    q = (np.arange(33*samples)+.5-16.5*samples)/(samples*129*.9)
    x, y = np.meshgrid(q, q)
    ray = np.array([x,y,np.ones_like(x)])
    ray /= np.linalg.norm(ray,axis=0)
    t = 3*ray[2]-np.sqrt((3*ray[2])**2-8)
    N = t*ray
    N[2] -= 3.
    nv = (-N*ray).sum(axis=0)
    a2 = .065**4
    gv = np.sqrt(nv*nv*(1-a2)+a2)
    values = []
    for i in range(48):
        L = np.array([i*.004,.01,-1.])[:,None,None]
        L /= np.linalg.norm(L)
        H = L-ray
        H /= np.linalg.norm(H,axis=0)
        nl, nh = (L*N).sum(axis=0), (H*N).sum(axis=0)
        gl = np.sqrt(nl*nl*(1-a2)+a2)
        D = a2/(np.pi*(nh*nh*(a2-1)+1)**2)
        values.append((nl*D*.5/(nl*gv+nv*gl)).sum()/samples**2)
    return np.mean(values),np.std(values)/np.mean(values)


def error_grid():
    # Mid-cells, fresh scramble, independent of the runtime BSDF.
    samples = ggx.disk(15,91)
    rows = np.loadtxt(Path(ggx.__file__).with_name('ggx_table.str'),
                      delimiter=',',usecols=range(4),skiprows=2,max_rows=1024).reshape(32,32,4)
    errors = []
    for i in range(31):
        for j in range(31):
            r = np.mean(ggx.R[i:i+2])
            mu = np.mean(ggx.MU[j:j+2])
            reference = ggx.integrate(mu,r*r,samples)
            actual = rows[i:i+2,j:j+2,:2].mean(axis=(0,1))
            errors.append(np.abs(actual-reference))
    return np.asarray(errors)


def clusters(source, dest):
    runs=defaultdict(list)
    with source.open() as f:
        for row in csv.DictReader(f):
            key=tuple(int(row[k]) for k in ('kind','requested','route','repeat'))
            runs[key].append([int(row[k]) for k in ('gpu_us','cluster_us','world_us','record_us','reserved')])
    assert len(runs)==288
    with dest.open('w', newline='') as f:
        w=csv.writer(f)
        w.writerow('kind requested route repeat gpu50 gpu95 cluster50 world50 record50 reserved'.split())
        for key, values in sorted(runs.items()):
            assert len(values)==120
            result=np.percentile(values,[50,95],axis=0,method='inverted_cdf')
            w.writerow([*key,result[0,0],result[1,0],*result[0,1:]])


if __name__=='__main__':
    out=Path(__file__).resolve().parent/'r23/materials'
    data=Path(sys.argv[1])
    clusters(data/'cluster-long.csv',out/'clusters.csv')
    e=error_grid()
    print('E and Schlick moment abs errors',e.mean(axis=0),np.percentile(e,95,axis=0),e.max(axis=0))
    for samples in (8,16):
        print('glints reference',samples,glints(samples))
