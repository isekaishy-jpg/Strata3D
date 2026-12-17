"""Matched renderer trials. Resume completed launches from the isolated run directory."""
import csv
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import statistics
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/renderer"
CAPTURE = ROOT / "engine/benchmarks/r23/before"
ORDER = ("before", "after")
METRICS = "visibility_us denoise_us motion_us hierarchy_us taa_us mesh_draws fence_us acquire_us submit_us present_us alpha_us alpha_sort_us meter_us bloom_us lens_us display_us gpu_us queued_us record_us source_us horizon_us world_us atlas_us upload_us reserved_bytes instance_bytes material_bytes remap_bytes pose_bytes".split()
CHECK = "vendor device driver anisotropy lodPixels scene lights sunLights shadowSize cascades scale requestSamples requestVsync displayW displayH presentMode samples width height filter history".split()
EXTRA = "submitted rejected assigned dropped triangles shadowTriangles shadowViews effects actualFlags plan".split()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def dump(file, rows):
    with file.open("w", newline="") as f:
        out = csv.DictWriter(f, fieldnames=list(rows[0]))
        out.writeheader()
        out.writerows(rows)


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def cases():
    for suite, file in [("fixed", "results"), ("quality", "maturity")]:
        for row in load(CAPTURE / (file + ".json")):
            yield suite, row["trial"]
    for suite in ("packets", "sweep"):
        with (CAPTURE / (suite + ".csv")).open(encoding="utf-8-sig") as f:
            for path in dict.fromkeys(row["path"] for row in csv.DictReader(f)):
                yield suite, "instances-pair-" + path
    for mode in ("off", "normal", "high", "mixed"):
        yield "effects", mode


def stats(values):
    q = sorted(values)
    return [q[math.ceil(p * len(q) / 100)-1] for p in (50, 95, 99)]


def run(folder, suite, trial, binary, identity, tag, pair):
    effects = suite == "effects"
    client = "mixed" if trial=="mixed" and tag=="before" else "effects" if effects else "study"
    assert sha(binary) == identity[client], f"Binary changed {binary}"
    path = folder / f"{suite}-{trial}-{tag}-{pair}"
    path.mkdir(exist_ok=True)
    log = path / "run.log"
    result = path / (f"build/effects/{trial}.csv" if effects else "frames.csv")
    if not (path / "passed").exists():
        env = {**os.environ, "STRATA3D_CACHE": str(folder / ("cache-"+tag))}
        with log.open("w") as f:
            subprocess.run([binary, "--present" if effects else "--measure", trial],
                           cwd=path, env=env, stdout=f, stderr=subprocess.STDOUT, check=True)
    else:
        assert (path / "passed").read_text() == identity[client]
    lines = log.read_text().splitlines()
    counters = {key: int(val) for line in lines if line.startswith("COUNTERS ")
                for key, val in re.findall(r"(\w+)=(\d+)", line)}
    with result.open() as f:
        frames = list(csv.DictReader(f))
    assert len(frames) == 144, path
    for i, frame in enumerate(frames, 1):
        assert int(frame["frame"]) == i and frame["gpu_valid"] == frame["presented"] == "true", (path, i)
        assert int(frame["readback_us"]) == 0, path
        if i>24 and not effects:
            expected_view = str((i-1)%2) if "-views-" in trial else frames[24]["view"]
            assert frame["view"] == expected_view, (path,i,frame["view"])
            for key in ("settings", "device", "samples", "width", "height", "display_w", "display_h"):
                assert frame[key] == frames[24][key], (path, i, key)
    used = frames[24:]
    if effects:
        if trial=="mixed":
            assert any(line.startswith("MIXED ") and line.endswith("frames=128") for line in lines), path
        queued = {int(s): int(v) for s, v in re.findall(r"^wall (\d+) (\d+)$", "\n".join(lines), re.M)}
        assert len(queued)==146 and set(queued)==set(range(1,147)), path
        for row in used:
            row["queued_us"] = queued[int(row["frame"])]
        for key in ("width", "height", "samples"):
            counters[key] = int(used[0][key])
    else:
        assert all(k in counters for k in CHECK), path
        line = next(x for x in lines if x.startswith("Queued frame us"))
        queued = list(map(int, re.findall(r"p\d+=(\d+)", line)))
        assert len(queued)==3, path
        if suite in ("packets", "sweep") and trial.endswith("index"):
            assert int(used[-1]["remap_bytes"]) > 0, path
    rows = []
    for phase, ff in ([("all",used),("glass",used[:40]),("burst",used[40:])] if effects else [("all", used)]):
        row = dict(suite=suite, trial=trial, phase=phase, version=tag, pair=pair)
        for key in METRICS:
            numbers = queued if key=="queued_us" and not effects else stats(int(x[key]) for x in ff)
            for pct, value in zip((50,95,99), numbers):
                row[f"{key}_{pct}"] = value
        row["cold_us"] = next((int(x.split("=")[1]) for x in lines if x.startswith("Cold frame us=")), 0)
        row.update((k, counters.get(k,"")) for k in CHECK+EXTRA)
        row.update((k, counters.get(k,"")) for k in ("cpuAllocations","cpuBytes","cpuPeak","allocations","shadowPixels","cacheRead","pipelineUs","reduced","reasons","workers"))
        rows.append(row)
    (path / "passed").write_text(identity[client])
    return rows


def mixed_client(before, after, folder, rebuild=False):
    # Legacy Effects maps any unrecognized label to "normal". Rebuild
    # the extra A6 client alongside the isolated input trees if needed.
    saved = BUILD / "r23/MixedBefore.exe"
    if saved.exists() and not rebuild:
        return saved
    project = folder / "mixed-client"
    exe = project / "MixedBefore.exe"
    if not exe.exists():
        engine = before / "Strata3D/engine"
        src = after / "Strata3D/tools/src/effects_lab.str"
        guarded = ("let volume=", "if volume ", "g.profile.statistics=", "g.general_hybrid=",
                   "if g.profile.statistics ")
        lines = [line for line in src.read_text().splitlines() if not line.strip().startswith(guarded)]
        (project / "src").mkdir(exist_ok=True, parents=True)
        (project / "src/effects_lab.str").write_text("\n".join(lines)+"\n")
        cfg = (before / "Strata3D/tools/strata.toml").read_text()
        rel = Path(os.path.relpath(engine,project)).as_posix()
        cfg = cfg.replace("src/terrain_lab.str","src/effects_lab.str")
        (project / "strata.toml").write_text(cfg + f'\n[dev-dependencies]\nstrata3d = "{rel}"\n')
        lang = before / "strata"
        subprocess.run([lang / "target/release/strata.exe","build","src/effects_lab.str","-o",exe],
                       cwd=project,env=dict(os.environ,STRATA_HOME=str(lang)),check=True)
    return exe


def main():
    _, baseline, candidate, name = sys.argv
    assert all(re.fullmatch(r"[\w-]+", n) for n in sys.argv[1:])
    assert all(not value for key, value in os.environ.items() if key.startswith(("VK_INSTANCE_LAYERS","STRATA3D_"))), "Run with a clean renderer environment"
    folder = BUILD / name
    folder.mkdir(exist_ok=True)
    sources = {"before":BUILD / baseline, "after":BUILD / candidate}
    ids = {k:load(v / "identity.json") for k,v in sources.items()}
    # The original Effects executable treats an unknown mode as "normal".
    # This was the separate, pre-change combined workload captured in A6.
    mixed=mixed_client(sources["before"],sources["after"],folder)
    ids["before"]["mixed"]=sha(mixed)
    assert ids["before"]["display"] == ids["after"]["display"]
    manifest = folder / "inputs.json"
    if manifest.exists():
        assert load(manifest)==ids
    else:
        manifest.write_text(json.dumps(ids, indent=2))
    cases_list = list(cases())
    assert len(cases_list)==102, len(cases_list)
    rows, report = [], []
    for suite,trial in cases_list:
        group = []
        for n in range(3):
            for tag in (ORDER if n%2==0 else ORDER[::-1]):
                binary = sources[tag] / ("effects_lab.exe" if suite=="effects" else "openpbr_study.exe")
                if trial=="mixed" and tag=="before":
                    binary=mixed
                group.extend(run(folder, suite, trial, binary, ids[tag], tag, n))
        rows.extend(group)
        for phase in dict.fromkeys(row["phase"] for row in group):
            block = [row for row in group if row["phase"]==phase]
            different = [k for k in CHECK+EXTRA if len({row[k] for row in block})>1]
            result = dict(suite=suite,trial=trial,phase=phase,changed=" ".join(different))
            for tag in ORDER:
                samples = [row for row in block if row["version"]==tag]
                for key in METRICS:
                    for p in (50,95,99):
                        values = [row[f"{key}_{p}"] for row in samples]
                        result[f"{tag}_{key}_{p}"] = statistics.median(values)
                        if key in ("gpu_us","queued_us","record_us"):
                            result[f"{tag}_{key}_{p}_spread"] = max(values)-min(values)
            report.append(result)
        print(suite,trial,result["before_gpu_us_50"],result["after_gpu_us_50"],result["changed"],flush=True)
        dump(folder / "launches.csv", rows)
        dump(folder / "median.csv", report)


if __name__=="__main__":
    main()
