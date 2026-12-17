"""Read HorizonLab normal and --measure output from a fresh run."""
import csv
from pathlib import Path
import statistics as stat
import sys

src = Path(sys.argv[1])
dest = Path(__file__).parent / "r23/diagnostic"


def rows(name, tag):
    with (src/name).open() as f:
        return [list(map(float, r[1:])) for r in csv.reader(f) if r[0] == tag]


times = rows("horizon-times.csv", "time")
tests = rows("horizon-lab.csv", "ao")
assert len(times) == 3*9*144 and len(tests) == 90
names = "disabled raster compute reference sectors half denoise combined bounce".split()
with (dest/"horizon.csv").open("w", newline="") as f:
    report = csv.writer(f)
    report.writerow(["case", "gpu", "source", "reduce", "gather", "denoise", "world", "mae_wall", "mae_reference"])
    for i, name in enumerate(names):
        runs = [[t for t in times if t[0] == r and t[1] == i and t[2] >= 24] for r in range(3)]
        assert all(len(run) == 120 for run in runs)
        medians = [stat.median(stat.median(t[j] for t in run) for run in runs) for j in range(3, 9)]
        err = [abs(t[5]) for t in tests if t[0] == i]
        compare = [abs(t[4]-tests[30+int(t[1])][4]) for t in tests if t[0] == i]
        report.writerow([name, *medians, round(stat.mean(err), 6), round(stat.mean(compare), 6)])
