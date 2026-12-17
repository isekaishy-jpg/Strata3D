"""Count exact shader bytes in each executable, excluding unrelated magic words."""
import csv
import re
import struct
import sys
from pathlib import Path

folder, path = map(Path, sys.argv[1:])
source = (folder / "engine/src/gpu/shaders.str").read_text()
modules = {}
for name, count, body in re.findall(r"up let (\w+): \[(\d+)\]u32 = \[(.*?)\]", source, re.S):
    words = [int(s, 16) for s in re.findall(r"0x([\da-fA-F]{8})", body)]
    modules[name] = struct.pack(f"<{count}I", *words)
assert modules
with path.open(encoding="utf-8-sig") as f:
    rows = list(csv.DictReader(f))
for row in rows:
    exe = Path(row["source"]).stem
    data = (folder / f"{row['stage']}-{exe}.exe").read_bytes()
    linked = set()
    # Match complete modules at aligned or unaligned locations. Identical
    # modules merged by the compiler count once per physical occurrence.
    for blob in set(modules.values()):
        start = 0
        while (at := data.find(blob, start)) >= 0:
            linked.add((at, len(blob)))
            start = at + len(blob)
    row["linkedModules"] = len(linked)
    row["linkedBytes"] = sum(length for _, length in linked)
    if exe in ("minimal", "animation_lab", "scene") and linked:
        raise SystemExit(f"{exe} pulled in GPU programs")
    if exe in ("openpbr_study", "observatory") and not linked:
        raise SystemExit(f"{exe} missing GPU programs")
with path.open("w", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=list(rows[0]))
    writer.writeheader()
    writer.writerows(rows)
