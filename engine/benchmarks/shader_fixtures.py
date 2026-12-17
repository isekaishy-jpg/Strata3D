"""Native-size shader tests. Work on a disposable copy of the client."""
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/renderer/shader24"
METRICS = "gpu_us source_us world_us atlas_us motion_us horizon_us denoise_us cloud_us inject_us march_us taa_us record_us triangles mesh_draws fragments lights".split()


def edit(file, old, new):
    code = file.read_text()
    assert code.count(old) == 1, old
    file.write_text(code.replace(old, new))


def prepare(out, source, stats, no_seed=False, fullscreen=False):
    app = out / "app"
    shutil.copytree(source / "examples/observatory/src", app / "src")
    path = Path(os.path.relpath(source / "engine", app)).as_posix()
    (app / "Strata.toml").write_text(
        '[package]\nname = "observatory"\nversion = "0.1.0"\nentry = "src/observatory.str"\n'
        f'\n[dev-dependencies]\nstrata3d = "{path}"\n')
    program = app / "src/observatory.str"
    tour = app / "src/expedition.str"
    if fullscreen:
        # Same wall-clock trace as the original one-minute visit.
        visit = app / "src/visit.str"
        edit(visit, '    defer h.grab(app,false)', """    var started=before;var checkpoint=before;var chunk=0;var leg=0
    fmt.println("window {} {} vsync={}",r.client_width,r.client_height,r.requested.vsync)
    if !first.timeline.record(14000) {return 83}
    var durations=[0 as i64;14000]
    var positions=[0 as i64;14000]
    defer h.grab(app,false)""")
        edit(visit, '        let elapsed=', """        if i==6 {app.set_fullscreen(h.win,true)}
        if i>=25 && i<14000 {durations[i]=now-before;positions[i]=h.p.tick}
        if i==24 {fmt.println("actual {} {} vsync={}",r.client_width,r.client_height,r.requested.vsync);started=now;checkpoint=now;chunk=i;h.p.tick=0;h.ticks=0.0;a.cut=true}
        if i>24 && now-checkpoint>=10000000000 {
            fmt.println("leg {} frames {} ns {}",leg,i-chunk,now-checkpoint)
            leg+=1;checkpoint=now;chunk=i
            if leg>=6 {fmt.println("total frames {} ns {}",i-24,now-started);break}
        }
        let elapsed=""")
        edit(visit, '    fmt.println("iterations=', """    if !first.timeline.export_csv("frames.csv") {return 84}
    loop j in 25..i {if j<14000 {fmt.println("time {} {} {}",j,positions[j],durations[j])}}
    fmt.println("iterations=""")
    elif "--shader-bench" in program.read_text():
        # Use the built-in native route with the requested packet policy.
        edit(program, 'let benchmark=strings.eq(mode,"--shader-bench")',
             'let benchmark=strings.eq(mode,"--tour") || strings.eq(mode,"--tour-direct")')
        edit(program, "g.profile.statistics=false", "g.profile.statistics=" + str(stats).lower()
             + (";g.seed_opaque=false" if no_seed else ""))
    else:
        edit(program, "if tails {1920} else {1280};r.client_height=if tails {1080} else {720}",
             "2560;r.client_height=1440")
        edit(program, 'if !interactive && !strings.eq(mode,"--no-clusters") {g.cluster_size=128}',
             "g.profile.statistics=" + str(stats).lower() + (";g.seed_opaque=false" if no_seed else ""))
        edit(tour, "!g.timeline.record(600)", "!g.timeline.record(4000)")
        edit(tour, "loop i in 0..tour.COUNT {", """let cases=[6,11,13,14,0,4,16,19,22,24,29,31]
    loop slot in 0..24 {
        let i=cases[if slot<12 {slot} else {23-slot}]
        fmt.println("block {} {}",slot,a.serial)""")
        edit(tour, "loop j in 0..8 {", "loop j in 0..26 {")
        edit(tour, 'if !snapshot.save_renderer_png(r,fmt.format(&arena,"{}.png"',
             'if slot<12 && !snapshot.save_renderer_png(r,fmt.format(&arena,"{}.png"')
    home = Path(os.environ["STRATA_HOME"]).resolve()
    cmd = [home / "target/release/strata.exe", "build", "src/observatory.str", "-o", out / "bench.exe"]
    subprocess.run(cmd, cwd=app, check=True)
    files = [program, tour, app / "src/visit.str", source / "engine/src/gpu/shaders.str", cmd[0], cmd[-1]]
    (out / "inputs.json").write_text(json.dumps(
        {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in files}, indent=2))


def measure(out, mode):
    start = time.monotonic()
    with (out / "log.txt").open("w") as log, subprocess.Popen(
            [out / "bench.exe", mode], cwd=out, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True) as proc:
        for line in proc.stdout:
            if line.startswith("block 0 "):
                print(f"Time to first camera block {time.monotonic() - start:.2f} seconds")
            log.write(line)
        if proc.wait():
            raise RuntimeError(f"Benchmark exited with {proc.returncode}. See {out / 'log.txt'}")
    lines = (out / "log.txt").read_text().splitlines()
    assert not any("VUID-" in l or "SYNC-HAZARD" in l or "Validation Error" in l for l in lines)
    starts = [int(l.split()[-1]) for l in lines if l.startswith("block ")]
    poses = [l.split(",")[0] for l in lines if l.endswith(",true") and l.count(",") == 18]
    frames = list(csv.DictReader((out / "frames.csv").open()))
    assert len(starts) == len(poses) == 24
    assert all(int(f["parent"]) == i+1 for i, f in enumerate(frames))
    assert poses[:12] == poses[12:][::-1]
    starts.append(len(frames))
    with (out / "median.csv").open("w", newline="") as file:
        table = csv.writer(file)
        extra = "foam_us compose_us water_us sky_us capture_us".split()
        metrics = METRICS + [key for key in extra if key in frames[0]]
        table.writerow(["pose", "repeat"] + metrics)
        for i, pose in enumerate(poses):
            group = frames[starts[i+1]-16:starts[i+1]]
            assert starts[i+1]-starts[i] >= 26
            assert all((r["gpu_valid"], r["width"], r["height"]) == ("true", "2560", "1440") for r in group)
            values = [statistics.median(int(r[k]) for r in group) for k in metrics]
            print(pose, *values[:3])
            table.writerow([pose, 1+i//12] + values)


def compare_images(out, reference):
    # The snapshot writer is deterministic and emits RGB without timestamps.
    # Check the complete fixture set so missing images cannot pass the test.
    def digests(folder):
        with (folder / "median.csv").open() as stream:
            names = {row["pose"] for row in csv.DictReader(stream)}
        assert len(names) == 12
        return {name: hashlib.sha256((folder / (name+".png")).read_bytes()).hexdigest()
                for name in sorted(names)}
    left, right = digests(out), digests(reference)
    changed = [name for name in sorted(set(left) | set(right)) if left.get(name) != right.get(name)]
    if changed:
        raise ValueError("Fixture images differ in " + ", ".join(changed))
    print(f"All {len(left)} frames match")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name")
    parser.add_argument("--fullscreen", action="store_true", help="One-minute real window test on the current display")
    parser.add_argument("--stats", action="store_true")
    parser.add_argument("--direct", action="store_true")
    parser.add_argument("--no-seed", action="store_true")
    parser.add_argument("--match", type=Path, help="Require identical PNGs to a previous fixture folder")
    parser.add_argument("--source", type=Path, default=ROOT)
    args = parser.parse_args()
    assert args.name.replace("-", "").replace("_", "").isalnum()
    if args.fullscreen and (args.stats or args.direct or args.no_seed or args.match):
        parser.error("fullscreen uses the unchanged visit renderer settings")
    folder = BUILD / args.name
    folder.mkdir(exist_ok=False, parents=True)
    prepare(folder, args.source.resolve(), args.stats, args.no_seed, args.fullscreen)
    if args.fullscreen:
        with (folder / "run.log").open("w") as log:
            subprocess.run([folder / "bench.exe", "--visit"], cwd=folder, stdout=log,
                           stderr=subprocess.STDOUT, check=True)
        lines = (folder / "run.log").read_text().splitlines()
        print(next(l for l in lines if l.startswith("actual ")))
        total = next(l for l in lines if l.startswith("total frames ")).split()
        print(f"{int(total[2])*1e9/int(total[4]):.2f} FPS")
    else:
        measure(folder, "--tour-direct" if args.direct else "--tour")
        if args.match:
            compare_images(folder, args.match)
