# Renderer 2.0 stabilization

Measured 15 December 2026 on Windows x64, Strata 1.7.0, GeForce GTX 1070. [First engineering pass](README.md) records the original investigation, rejected visibility-buffer path, kit review and initial cost breakdown. [Renderer API](../RENDERING.md) describes the current controls.

## Reproduce

Run from Strata3D in PowerShell with Strata in a sibling checkout or set `STRATA_HOME`. Shader regeneration needs `glslc`. The shader module is included. The expanded checks use the Khronos Vulkan validation layer, synchronization validation, optional statistics, compute and primitive IDs.

```powershell
./renderer-check.ps1 -RebuildShaders -Experiments -Endurance
./renderer-bench.ps1 -Name base -Suite all
./renderer-apps.ps1 -Name base
./renderer-sequence.ps1 -Name base -Executable build/renderer/base/Study.exe
# Rebuild after edits. Keep validation off during timing.
./renderer-bench.ps1 -Name next -Suite all -Compare build/renderer/base/results.json -FailOnRegression
./renderer-apps.ps1 -Name next -Compare build/renderer/base/apps.json -FailOnRegression
./renderer-sequence.ps1 -Name next -Executable build/renderer/next/Study.exe -Compare build/renderer/base/sequences
./renderer-bench.ps1 -Name counters -Suite single -Case study -Stats
```

For timing-only comparisons with this run, use `-Compare engine/benchmarks/final.json -TimingsOnly`. Keep machine, driver, presentation mode, sampling and resolution fixed. A 15% median increase and at least 5 µs in GPU, queued, preparation or recording time triggers a warning. The same percentage gate checks static instruction growth for corresponding shaders when a local SPIR-V report is available. SPIR-V instructions include declarations. They give no direct measure of GPU cycles. Rebuild shaders before using the gate. Sequence results, raw captures and validation logs stay in ignored build output.

## Engineering changes

| Work | Implementation and checks |
| --- | --- |
| A | Pipeline statistics include per-projection intervals on instrumented frames. Normal trials avoid those extra queries. Separate material, one/four-map, GI, normal-guided, moving-instance and worker trials. The owning-thread allocator counts renderer vectors, excluding driver, application and temporary library allocations. |
| B | [Frame planning](../src/gpu/framegraph.str) rejects missing producers and cycles, derives live outputs and last consumers, selects scratch depth and orders reduction and horizon stages. [Persistent world data](../src/gpu/world.str), visibility, shadow tracking, allocation and cache policy live in separate modules. Vulkan records the fixed graphics-queue stages and barriers. This is a renderer-specific graph. |
| C–D | Dedicated unshadowed, advanced, painted stack, masked fallback, environment, utility and normal-guided variants. Terrain and decal projection share the stack implementation. Coated shading reuses prepared terms across lights and ambient response. The adapter folds coat distribution axes. An isotropic GGX path avoids sharp-peak cancellation. Six CPU white-furnace quadratures at normal incidence measured 0.937–0.946. All 351 linear HDR channel checks passed, worst relative error 0.0944% for expected values ≥0.02. The sample set cannot prove conservation for every material. |
| E | Mesh bounds, grouped visibility, winding-safe culling and explicit projected-error proxies. Instance changes patch 64-row pages, including their normal matrices. Unchanged pages remain in each fenced stream. Proxy use requires an authored deviation bound. The dense headline trials retain their original geometry. The compact direct shader reconstructs normals on very small meshes at high instance counts. A mirrored and sheared fixture compares it against the prepared path to within one channel level. |
| F | A stable light keeps its atlas contents. Swept rectangles clear old and new caster coverage and redraw overlapping geometry, including stationary occluders. Six fixture states compare retained and forced shadows on two cascades plus a cube. Optional cube guard and adaptive PCF are separate trials. A gather-based filter was discarded because its maximum error reached 40 channel levels. |
| G–H | Eligible single-sample GI uses hybrid Forward+. MSAA, water and sky retain conventional forward. Depth-only AO, GI without AO, analytic GTAO, sector visibility, high-sample reference, compute and interleaved blue-noise modes share the hierarchy. Optional indirect history reprojects with full-resolution motion, rejects disocclusions and clips values to nearby surfaces. Normal-guided upsampling has a separate hybrid composite. |
| I | GPU suballocation separates optimal images from linear mesh buffers. Small images share 8 MiB blocks. Discard-only depth passes reuse one attachment. Driver cache blobs are checked for size, integrity, driver identity and UUID. Invalid caches fall back to fresh creation. |
| J | IDs survive reordering and creation. Mesh replacement rejects affected motion. Stable-topology deformation accepts an explicit previous vertex pose. A cut, indirect history mode change or resize resets history. Ocean animation rejects rigid motion. Skytrail’s flat-rendered title and finish orbit matched when replayed in reverse at sixteen poses. This detects stale data and nondeterminism. It cannot rule out every subpixel shimmer. |
| K | Texture admission considers pinned assets, pending edits and current uses. Reloadable assets evict by priority and recency. Admission that cannot fit leaves the cache intact. Retired descriptors and images wait for the last reader. Stale handle numbers remain reserved until device teardown. Use streaming slots for high-churn content. |
| L | The [kit review](README.md#applications-and-kit-review) still applies. Worker busy time and job counts supplement serial/parallel timings. The engine uses existing Vulkan, jobs, window, math, texture and OpenPBR APIs. |
| M–N | Release builds of all seven games and tools, 182 native tests across 29 groups, game and window checks, the complete scripted Tidebreak route, Terrain Lab, OpenPBR, reduced capabilities and the experimental paths. Two independent 4,096-frame tests cycled resolution, indirect settings, geometry, texture edits, LOD and 513-instance TAA. Both ended at 60,304,528 tracked resident bytes and 646 cumulative allocations after repeated resource rebuilds. This checks bounded growth on one driver. Reduced features were simulated on the GTX 1070. |

## Native 1080p results

[All 49 trials](final.json) · [Original](before.json) · [First pass](after.json) · [Application frames](final-apps.json) · [Invocation statistics](final-counters.json) · [Shader sizes](final-spirv.json) · [Sequence comparisons](final-sequences.json) · [Visual and cache checks](final-checks.json)

Same GTX 1070, driver 32.0.15.8157, 144 Hz. Each hidden swapchain runs 24 warmup frames and 120 measured frames at 1920×1080, 1× raster samples, immediate presentation except FIFO. The moving study keeps directional and local lighting, seven shadow projections, full 4×4 receiver-plane filtering, coated materials, 5×7 paired GTAO, visibility-bitmask GI at half resolution, HDR and TAA. Neither proxy geometry nor reduced sampling contributes to the headline gains. Times in the tables are **milliseconds**. The JSON uses microseconds for timing arrays in median, p95, p99 order. Counts, byte sizes and nanoseconds are separate fields.

| Trial | Original GPU | First pass GPU | Final GPU median / p95 / p99 | CPU record | Queued | Target | Median |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| empty | 0.076 | 0.076 | 0.076 / 0.079 / 0.231 | 0.024 | 1.074 | 0.100 | Pass |
| flat | 0.715 | 0.160 | 0.162 / 0.163 / 0.350 | 0.035 | 1.177 | 0.250 | Pass |
| simple | 1.597 | 0.739 | 0.608 / 0.796 / 0.907 | 0.035 | 1.657 | 0.600 | Above |
| simple-sun | 1.458 | 0.694 | 0.694 / 0.885 / 0.952 | 0.045 | 1.761 | 0.800 | Pass |
| simple-multi | 3.638 | 1.419 | 1.407 / 1.695 / 1.830 | 0.096 | 2.536 | 1.500 | Pass |
| study | 11.964 | 4.328 | 4.614 / 5.011 / 5.104 | 0.143 | 5.964 | 3.000 | Above |
| dense-sun | 12.802 | 6.100 | 4.413 / 5.149 / 5.390 | 0.067 | 5.600 | 5.000 | Pass |
| dense-multi | 33.191 | 10.717 | 8.862 / 9.760 / 9.960 | 0.103 | 10.131 | 10.000 | Pass |

The study is 2.59× faster than the original. The remaining costs include 2.224 ms for surface shading, 1.383 ms for horizon lighting and 0.176 ms for TAA. It misses the 3 ms goal and 2 ms stretch goal. The dense directional trial redrew 5,576 texels with 4,378,200 shadow triangles and 10,003,200 main triangles. Both dense trials use moving objects. The per-projection medians on the separate instrumented study were 10, 12, 13, 6, 10, 6, 19 µs. The first interval includes atlas setup.

| Other cases | GPU median / p95 / p99 | CPU record | Queued |
| --- | ---: | ---: | ---: |
| direct | 2.273 / 2.686 / 2.839 | 0.102 | 3.488 |
| ao | 4.186 / 4.629 / 4.806 | 0.144 | 5.523 |
| gi-only | 4.612 / 4.970 / 5.060 | 0.134 | 5.989 |
| sectors | 4.393 / 4.951 / 5.270 | 0.120 | 5.584 |
| denoise | 5.116 / 5.522 / 5.706 | 0.141 | 6.542 |
| denoise-forward | 7.042 / 7.544 / 7.685 | 0.148 | 8.365 |
| reference | 6.855 / 7.214 / 7.431 | 0.141 | 8.172 |
| interleaved | 4.331 / 4.696 / 4.759 | 0.129 | 5.594 |
| compute | 4.646 / 4.994 / 5.157 | 0.141 | 6.102 |
| forward | 6.329 / 6.679 / 6.844 | 0.132 | 7.656 |
| visibility | 5.200 / 5.419 / 5.456 | 0.148 | 6.546 |
| full | 8.340 / 8.849 / 9.078 | 0.142 | 9.731 |
| bare | 4.279 / 4.841 / 4.854 | 0.122 | 5.621 |
| anisotropic | 4.418 / 4.919 / 5.278 | 0.122 | 5.655 |
| advanced | 4.847 / 5.490 / 5.704 | 0.122 | 6.176 |
| texture1 | 5.906 / 6.396 / 6.460 | 0.125 | 7.340 |
| texture4 | 6.474 / 6.972 / 7.312 | 0.140 | 7.907 |
| guarded | 4.440 / 4.966 / 5.081 | 0.120 | 5.688 |
| adaptive | 5.445 / 5.886 / 5.984 | 0.128 | 6.799 |
| lights16 | 4.648 / 5.113 / 5.278 | 0.121 | 5.840 |
| lights128 | 8.094 / 8.788 / 8.934 | 0.140 | 9.432 |
| panel | 5.769 / 6.243 / 6.356 | 0.091 | 7.245 |
| terrain | 6.256 / 6.737 / 6.834 | 0.083 | 7.670 |
| flat10m | 1.918 / 2.112 / 2.222 | 0.043 | 3.039 |
| instances10k | 0.365 / 0.372 / 0.553 | 0.135 | 1.662 |
| instances-jobs | 0.365 / 0.369 / 0.413 | 0.156 | 1.693 |
| instances-edit | 0.365 / 0.369 / 0.374 | 0.270 | 1.982 |
| instances100k | 1.343 / 1.633 / 1.848 | 1.200 | 5.114 |
| instances-taa | 0.706 / 0.901 / 1.007 | 0.282 | 2.184 |

**Memory and CPU.** The study reserves 302,951,152 device bytes, including 258,113,536 bytes attributed to targets. This compares with 431,229,200 and 317,661,488 total device bytes previously. The steady study made 0 tracked CPU allocations and 0 device allocations over 120 measured frames. The texture trials sample 5,592,408 and 22,369,620 resident payload bytes including mips. They measure cost in a rendered workload. They do not isolate physical DRAM bandwidth.

The 10K edit trial staged 64 rows for one changing object across two submitted batches. The stable 100K trial staged 0. Bounds took 101 µs serial and 117 µs using jobs, including 56 µs for parallel dispatch through join. The final jobs frame used 5 threads. Keep the pool optional. Recorded busy time covers the visibility group task body only.

**Cache and pacing.** The isolated cache test read 0 and then 2,367,360 bytes. Pipeline construction took 139.782 and 20.634 ms. The separate first frame times were 44.113 and 55.768 ms. Empty immediate presentation waited 1.013 ms inside present. FIFO waited 6.811 ms at the fence, with 6.939 ms queued. The 144 Hz interval explains the FIFO median. The earlier occasional 14 ms stall remains unconfirmed.

**Quality.** Three study frames versus the original had peak channel difference 1, with mean errors 0.009308, 0.009094, 0.008993 on a 0–255 scale and unchanged alpha. All twelve independently replayed captures were byte-identical within their modes. Against high-sample reference the mean differences for study, denoise and interleaved modes were 0.151, 0.196, 0.148. The optional modes change filtering and sample distribution. The guard trades some projection density for edge coverage. Adaptive PCF has potential thin-edge loss and uses a general material pipeline. Both remain opt-in.

**Applications.** The offscreen samples include synchronous readback. Skytrail still uses flat world geometry. The timed game passes request 4× MSAA at 1920×1080. Terrain Lab uses 1280×720. Its five static views measured 0.320 to 0.590 ms GPU median. The streaming flight committed 330 chunks in 600 frames with 3.200 ms median and 4.360 ms p99 wall time.

| Offscreen game | GPU median / p95 / p99 | Wall median / p95 / p99 |
| --- | ---: | ---: |
| skytrail | 0.253 / 0.263 / 0.271 | 8.843 / 10.267 / 11.550 |
| tidebreak | 5.165 / 5.743 / 6.013 | 11.352 / 12.699 / 13.450 |

## Regression audit

These medians exceeded the 15% plus 5 µs gate against the first pass. Values here are in microseconds. The JSON retains the original observations, including timing outliers.

| Case | Metric | First pass | Final |
| --- | --- | ---: | ---: |
| fifo | Queued frame | 4449 | 5290 |
| fifo | CPU record | 130 | 155 |
| flat | CPU record | 28 | 35 |
| simple | CPU record | 28 | 35 |
| simple-sun | CPU record | 31 | 45 |
| simple-multi | CPU record | 58 | 96 |
| simple-multi | Draw preparation | 14 | 19 |
| direct | CPU record | 68 | 102 |
| no-shadows | CPU record | 52 | 90 |
| ao | CPU record | 79 | 144 |
| ao | Draw preparation | 14 | 21 |
| sun | CPU record | 54 | 98 |
| sun | Draw preparation | 14 | 19 |
| flat100k | CPU record | 35 | 48 |
| flat1m | CPU record | 33 | 51 |
| overdraw | CPU record | 193 | 228 |
| coverage | CPU record | 33 | 42 |
| instances100 | CPU record | 37 | 47 |

### Paired rerun

No comparable GPU median tripped the 15% gate. The FIFO queued time and CPU warnings above warrant attention. The loaded FIFO run had a 16.558 ms p99 queued frame, with 16.260 ms p99 at the fence. Those are separate percentile distributions. This localizes the tail to waiting for frame reuse but does not establish a driver or compositor cause.

[Adjacent reruns of the two executables](final-paired.json) keep the full-suite results above intact. The FIFO queued median moved from 4.903 to 4.850 ms in the paired run. The simple multiple-light CPU recording increase persisted at 64 to 87 µs. The study GPU median rose from 4.346 to 4.381 ms. The study’s largest costs remain material lighting and the horizon gather. Keep those passes separately budgeted for the next feature work.

The first attempt at the prepared normal stream pushed the 100,000-instance GPU time from 1.415 to 1.728 ms. Two repeat tests confirmed the regression. The compact shader restores that case to 1.343 ms in the full run. In the paired rerun, its GPU median changed from 1.458 to 1.394 ms and command recording from 2.682 to 1.315 ms. The 10K case keeps the prepared layout.

The suite used one physical GPU. There were no reported Vulkan validation errors or synchronization hazards. Device loss, other vendors and a multi-hour soak remain unverified. Continue using the default full PCF and hybrid path for comparisons.
