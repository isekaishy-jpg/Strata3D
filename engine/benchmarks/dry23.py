"""Measure shader cost when participating media are disabled at runtime.

Measure the indoor Study and outdoor Effects Lab. Private variant has no medium shader path.
Never use its binary as a shipping candidate.
"""
import json
import os
import re
import shutil
import subprocess
import sys
from statistics import median

from pairs23 import BUILD, CHECK, EXTRA, ORDER, dump, load, run, sha


def setup(snapshot, folder):
    src = snapshot / "Strata3D"
    private = folder / "experiment"
    private.mkdir()
    for part in ("shaders", "engine", "examples/openpbr"):
        shutil.copytree(src / part, private / part)
    shader = private / "shaders/lighting/media.glsl"
    original = shader.read_text()
    predicate = "bool hasMedium(){return (grid.optics.y&64u)!=0u;}"
    assert original.count(predicate) == 1
    shader.write_text(original.replace(predicate, "bool hasMedium(){return false;}"))
    lang = snapshot / "strata"
    subprocess.run(["pwsh","-NoProfile","-File", private / "shaders/build.ps1"], check=True)
    exe = folder / "dry.exe"
    subprocess.run([lang / "target/release/strata.exe", "build", "src/openpbr_study.str", "-o",exe],
                   cwd=private / "examples/openpbr",check=True,env=dict(os.environ,STRATA_HOME=str(lang)))
    return exe



def effects(snapshot, folder):
    private = folder / "experiment"
    src = snapshot / "Strata3D"
    lang = snapshot / "strata"
    shutil.copytree(src / "tools", private / "tools")
    shutil.copyfile(src / "strata.toml", private / "strata.toml")
    exe = folder / "dry-effects.exe"
    subprocess.run([lang / "target/release/strata.exe", "build", "tools/src/effects_lab.str", "-o", exe],
                   cwd=private, check=True, env=dict(os.environ, STRATA_HOME=str(lang)))
    clients = {"before": snapshot / "effects_lab.exe", "after": exe}
    ids = {tag: {"effects": sha(binary), "mixed": sha(binary)} for tag, binary in clients.items()}
    assert ids["before"]["effects"] == load(snapshot / "identity.json")["effects"]
    (folder / "effects-inputs.json").write_text(json.dumps(ids, indent=2))
    rows = []
    for trial in ("normal", "high", "mixed"):
        for n in range(3):
            for tag in ORDER if n % 2 == 0 else ORDER[::-1]:
                rows.extend(run(folder, "effects", trial, clients[tag], ids[tag], tag, n))
        dump(folder / "effects.csv", rows)
        for tag in ORDER:
            costs = [r for r in rows if r["version"] == tag and r["phase"] == "all" and r["trial"] == trial]
            print(trial, tag, *[median(r[k+"_us_50"] for r in costs) for k in ("gpu","world","source")], flush=True)


def main():
    assert not any(v for k,v in os.environ.items() if k.startswith(("VK_INSTANCE_LAYERS","STRATA3D_")))
    assert len(sys.argv)==3 and all(re.fullmatch(r"[\w-]+",v) for v in sys.argv[1:])
    snapshot, folder = (BUILD / v for v in sys.argv[1:])
    folder.mkdir()
    clients={"before":snapshot/"openpbr_study.exe", "after":setup(snapshot,folder)}
    ids={tag:{"study":sha(exe)} for tag,exe in clients.items()}
    assert ids["before"]["study"]==load(snapshot/"identity.json")["study"]
    (folder/"inputs.json").write_text(json.dumps(ids,indent=2))
    for trial in ("study","forward","denoise"):
        for tag,exe in clients.items():
            work=folder/(trial+"-"+tag)
            work.mkdir()
            subprocess.run([exe,"--audit",trial],cwd=work,check=True,
                           env=dict(os.environ,STRATA3D_CACHE=str(folder/("cache-"+tag))))
        for name in ("one.raw","two.raw","three.raw"):
            assert sha(folder/(trial+"-before")/name)==sha(folder/(trial+"-after")/name), (trial,name)
    rows=[]
    for trial in ("study","denoise","forward","simple-sun","dense-sun"):
        samples=[]
        for n in range(3):
            for tag in ORDER if n%2==0 else ORDER[::-1]:
                samples.extend(run(folder,"dry",trial,clients[tag],ids[tag],tag,n))
        assert all(len({r[k] for r in samples})==1 for k in CHECK+EXTRA)
        rows.extend(samples)
        dump(folder/"launches.csv",rows)
        for tag in ORDER:
            costs=[r for r in samples if r["version"]==tag]
            print(trial,tag,*[median(r[k+"_us_50"] for r in costs) for k in ("gpu","world","source")],flush=True)

    effects(snapshot, folder)


if __name__=="__main__":
    main()
