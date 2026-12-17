# Renderer 2.1 engineering results

[Original review](THIRD_PASS.md) · [Application API](../RENDERING.md) · [Full suite](r21/results.json) · [Frame-aligned counters](r21/frames.json) · [Paired runs](r21/paired.json)

**The original study moved from 4.384 to 3.897 ms GPU** (-11.1%) in the alternating comparison. The 3 ms stretch target remains 0.897 ms away. The largest repeatable improvements come from known-opaque maps and avoiding a full path switch when a sky or water draw is culled.

## Equivalent-work comparisons

Windows, GeForce GTX 1070, driver 32.0.15.8157, 144 Hz desktop. Hidden Win32 Vulkan presentation at 1920×1080, immediate mode unless specified. The original study submits 17 instances, 65,920 main triangles, three lights and seven shadow projections. It uses 1× raster with TAA, 512-texel shadows, full 16-tap PCF, five horizon slices with seven samples per side and half-resolution AO plus single-bounce GI. No resolution or quality reduction contributes to the headline result.

GPU columns show **p50 / p95 / p99 in microseconds**. For the paired set each percentile is the median of three launches per build, alternating which binary runs first. Each build starts with an isolated empty engine pipeline cache and reuses it. The driver may retain its own cache. Each launch warms 24 frames and measures 120. The base executable includes the extra study probes required to reproduce the offscreen cases. Its renderer predates these changes. Only the two offscreen cases permit a different frame plan, gated separately on exact replay.

| Trial | Base GPU | 2.1 GPU | GPU median change | Base queued p50 | 2.1 queued p50 |
|---|---:|---:|---:|---:|---:|
| study | 4384 / 4950 / 5139 | 3897 / 4391 / 4565 | -11.1% | 5654 | 5210 |
| texture1 | 5741 / 6431 / 6580 | 4066 / 4658 / 4813 | -29.2% | 7159 | 5384 |
| texture4 | 6461 / 7020 / 7299 | 4576 / 5145 / 5382 | -29.2% | 7927 | 5918 |
| full | 8379 / 8856 / 9116 | 7501 / 7967 / 8211 | -10.5% | 9814 | 8900 |
| far-sky | 6006 / 6768 / 6983 | 3901 / 4364 / 4558 | -35.0% | 7461 | 5211 |
| far-water | 6211 / 6766 / 6918 | 3939 / 4393 / 4583 | -36.6% | 7546 | 5209 |
| simple | 603 / 621 / 865 | 605 / 616 / 868 | +0.3% | 1729 | 1719 |
| instances-edit | 362 / 370 / 638 | 366 / 369 / 382 | +1.1% | 2001 | 1882 |
| instances100k | 1444 / 1778 / 2078 | 1457 / 1780 / 1933 | +0.9% | 5214 | 5242 |

Study medians for surface source went from 2200 to 1843 µs and horizon from 1373 to 1240 µs. Together they still account for roughly 79% of GPU time. CPU recording moved from 118 to 116 µs. The separate single sweep recorded 4446 → 4158 µs. Use the paired result to judge the trend and the sweep to see the spread.

The paired and full-suite comparison columns retain the original sampling loop for consistency across binaries. GPU queries arrive on slot reuse, so the GPU time in that loop can lag the CPU by two submissions. [Frame-aligned data](r21/frames.json) uses the exported per-submission timeline, drains the last queries and selects IDs 25–144. These distributions can differ slightly. Queued time includes host and presentation costs. GPU time alone does not predict interactive FPS. The independent [statistics run](r21/statistics.json) enables pipeline queries and per-projection timings and does not enter speed comparisons.

## Scaling and tradeoffs

| Trial | Mesh draws | GPU µs | CPU record µs | Instance bytes p50 | Queued µs p50 |
|---|---:|---:|---:|---:|---:|
| instances100 | 1 | 214 / 221 / 476 | 31 / 60 / 120 | 0 | 1356 |
| instances10k | 1 | 368 / 371 / 378 | 133 / 177 / 192 | 0 | 1699 |
| instances-jobs | 1 | 367 / 373 / 576 | 148 / 211 / 584 | 0 | 1725 |
| instances-edit | 1 | 366 / 377 / 585 | 273 / 396 / 422 | 11,264 | 1892 |
| instances100k | 1 | 1347 / 1650 / 1748 | 1198 / 1532 / 1860 | 0 | 5089 |
| instances-pair-reference | 10000 | 1154 / 1380 / 1440 | 1489 / 1700 / 1892 | 0 | 4328 |
| instances-pair-1 | 2 | 372 / 375 / 381 | 790 / 1009 / 1097 | 1,760,000 | 2808 |
| instances-pair-color-reference | 20000 | 2608 / 3097 / 3359 | 4127 / 4620 / 5275 | 1,760,000 | 8848 |
| instances-pair-color | 4 | 778 / 815 / 838 | 6938 / 8527 / 9962 | 3,520,000 | 9698 |

The paired-map tests alternate **10,000 instances** between two compatible opaque map sets. Grouping costs a CPU pack and additional stream space. Keep it opt-in for views where order cannot affect depth ties. The colored shuffle changes order, motion and object identity, with 22,462–22,668 disoccluded pixels across three captures. Its reference and grouped captures agree in color, alpha, linear HDR, velocity, depth and rejection. This is a useful counterexample to treating fewer draws as a guarantee of a faster frame.

The resolution sweep measured 1.241 ms at 960×540, 1.919 ms at 1280×720 and 4.158 ms at 1920×1080. At full size, conventional 1× forward cost 6.022 ms and 4× forward 6.551 ms. Separating visible sky changed 5.987 → 4.228 ms and water 6.933 → 4.788 ms.

At 1080p, the sun-only, three-light, 16-light, 128-light and away-light probes measured 2.932, 4.158, 4.101, 7.030 and 4.390 ms. Disabling shadows measured 3.111 ms. These are whole-workload sensitivity checks. The atlas timing alone omits receiver filtering.

**Regression accounting.** Of the 49 legacy workloads, 30 had lower GPU medians. None triggered the GPU median warning threshold. The 10M flat trial regressed at GPU p95 from 2,023 to 2,377 µs. CPU recording and queued tails also produced warnings. In the colored shuffle the queued median rose from 8.848 to 9.698 ms despite a large GPU gain. The fixed horizon loop increased static SPIR-V instructions in the fragment and compute stages by about 47%, and the display stage grew from 123 to 144 instructions. The [warning list](r21/warnings.json) retains every flagged change. The strict regression gate would fail. The suite flags changes over 15% with absolute timing floors at p50/p95/p99 of 75/250/500 µs for GPU and queued time and 20/75/150 µs for CPU.

## Engineering and evidence

The [check summary](r21/checks.json) records the validation stages, selected test output and the separate lookup probe. That probe was added to `--deep` after timing. It changes no renderer or timed workload code.

| Review | Implementation and checks |
|---|---|
| A · Workload | [Suite](../../renderer-bench.ps1) covers the 49 prior trials plus 18 new ones. Schema 2 records requested and effective settings, device, compiler and shader hashes, lights, plan, draw counts and geometry. [Frame validation](../../renderer-frames.ps1) rejected a missing submission and a changed MSAA sample in deliberately damaged exports. A simulated stale source digest was rejected. |
| B · Planning | [Frame graph](../src/gpu/framegraph.str) derives the lighting plan from visible draws, checks prerequisites and describes pass resources, lifetimes, scratch, extents and transitions. Water radiance no longer enables a read of a missing horizon result. The 128-case plan test and [capture matrix](r21/regress.json) cover producer changes, seeded histories and rejected specialists. Resources, transfers, packing, history and material storage have separate modules. Vulkan device lifetime, swapchain, barriers and command recording still meet in [vulkan.str](../src/gpu/vulkan.str). |
| C · Settings | [RenderSettings](../src/render/settings.str) and [Renderer](../src/render/render.str) resolve capabilities, record reductions, preserve preferences and recreate devices on incompatible changes. F8 opens the shared panel. Changes persist after presentation. Internal scale is independent of HUD and display size. |
| D · Profiling | [Timeline](../src/gpu/timing.str) correlates CPU, GPU, presentation, view and memory data. The HUD reads completed data without waiting. F9 toggles it and F10 exports CSV. CPU-only samples stay out of GPU percentiles. Use per-pass timestamps for attribution. CPU phases nest and the counters cover renderer-owned allocations, excluding driver-private storage. |
| E · OpenPBR | The sibling Strata kit compiles validated surface values, keeps point preparation separate, preserves the dominant authored frame during parameter blends and handles extreme finite inputs. The [adapter](../src/materials/openpbr_adapter.str) reports fallback loss and rejects unsupported medium weights above 0.000001. The raster shader matches the aligned 0.999-anisotropy case. All seven OpenPBR files passed on both Strata backends. The 16 × 9 × RGB linear comparison passed all 432 channels with worst relative error 0.0944% (expected ≥0.02) and worst absolute error 0.02103. Six furnace cases passed. |
| F · Materials | The [catalog](../src/materials/registry.str) supports retained and transient keys, generation checks, byte deduplication and bounded dirty uploads. 1,024 identical definitions occupied one row. 1,024 distinct definitions plus a held row used 262,400 bytes. Stable rows upload zero bytes. Separate stack and recycling tests exceed 64 four-finish blocks. The shader ABI check validated 51 embedded modules and 15 material interfaces. Unknown alpha and mutable paint take conservative paths. |
| G · Submission | [Visible packet grouping](../src/gpu/order.str) preserves source IDs and barriers. Small lists and contiguous scalar batches keep direct paths. The serial, jobs, edited, shuffled and dense trials separate copy cost, CPU preparation and GPU work. |
| H · Lifetime | Three fenced upload slots publish after successful submission. Injected staging, recording and submission failures leave published meshes intact. Generation-checked texture and descriptor reuse held at five texture slots, three sets, 340 payload bytes and 62,982,496 tracked bytes through 10,000 evictions. CPU heap stayed at 1,364,736 bytes from checkpoint 2,500 through 10,000. Existing map-set lookups averaged 26–27 ns per hit across five checkpoints of 8,192 lookups each in a separate deep test. Explicit trim and pressure hysteresis release idle storage. Two 4,096-frame runs each ended at 62,401,680 tracked bytes. |
| I · History and shadows | Projection, viewport, pose identity, LOD, coverage and deformation affect history. [Projection selection](../src/core/shadow.str) reserves the sun, prioritizes complete local lights and exposes assignments and drops. The study intentionally leaves one light unshadowed. The two-cascade test drew 524,288 pixels initially, zero for unrelated paint or mesh replacement and 131,664 on active remesh. Partial and forced shadow results matched in the receiver test. |
| J · Pixel work | Specialized common isotropic coats, conservative opaque coverage, shared PCF coordinates and a fixed default [horizon loop](../../shaders/lighting/gather.glsl) reduce work. Adaptive filtering, interleaving and compute remain selectable experiments. Visible sky/water composition is opt-in at compatible 1×. All six split comparisons stayed within one display code with unchanged alpha. Forward remains available for coast, MSAA and incompatible mixes. |
| K · Applications | OpenPBR Study, Tidebreak and Terrain Lab share the settings and diagnostics controls. The hidden native Tidebreak route exercised the real host, HUD, software round trip, device rebake, FIFO switch, resize and synthetic focus events. The final device exported 138 completed frames, including eight at 960×540, with no readback. [Application captures](r21/apps.json) include synchronous Skytrail and Tidebreak tests. Skytrail's art and flat renderer are unchanged. |

All three full-suite study captures matched the original byte for byte. The [sequence comparison](r21/sequences.json) matched all 12 captures exactly on both replay and comparison with the earlier build. Differences from the 8 × 12 high-sample estimator are recorded separately. They quantify estimator error, outside the parity comparison.

Synchronous 1080p captures measured Skytrail at 219 µs GPU and 8265 µs wall median, Tidebreak at 3909 µs GPU and 10109 µs wall. These include a CPU readback in wall time. The native route is a correctness exercise under validation and stays outside the speed comparisons.

## Reproduction

From Strata3D with a sibling Strata checkout and Vulkan SDK tools, use separate output names. The numerical reference can be compared without storing large captures in source control.

```powershell
./renderer-abi.ps1
./renderer-check.ps1 -Experiments -Endurance
./renderer-bench.ps1 -Name local21 -Suite all -Compare engine/benchmarks/r21/results.json -TimingsOnly
./renderer-bench.ps1 -Name counters21 -Suite single -Case study -Stats -TimingsOnly
./renderer-apps.ps1 -Name local21 -Compare engine/benchmarks/r21/apps.json
./renderer-sequence.ps1 -Name local21
```

For a new comparison, keep the first build's executable, results and captures. Omit `-TimingsOnly` when both sides have local raw frames. Pass the previous `sequences` directory to `renderer-sequence.ps1 -Compare`. Use `renderer-paired.ps1 -Base <earlier-exe> -Candidate <new-exe> -Name paired-local` with matching study probes. Run timings outside validation and other GPU work. The [legacy baseline](r21/baseline.json) predates schema 2 and supports fewer identity checks. Raw CSVs, audit buffers and logs stay in `build/renderer`. The full suite automatically runs `renderer-frames.ps1`. Use `-FailOnRegression` on the benchmark to enforce the warnings as failures. The [paired samples](r21/launches.json) retain launch-level values.

## Limits and next decisions

One physical GPU and one driver were measured. The minimal-device override, injected transfer failures and synthetic focus events exercise code paths. Physical device loss, a second vendor, prolonged real-world minimize/restore, and driver-level memory pressure remain unverified. Swapchain recreation and device teardown can still idle the device. Synchronous readback remains a tool path. The plan describes dependencies and scratch reuse while Vulkan owns the actual transitions. The opaque approximation still uses roughness floors, binary coverage and a limited material model. Full transmission and volume rendering remain separate work.

Pass timings and controlled workload changes identify where time goes. They cannot directly time an individual texture read, lobe or PCF tap inside a fragment shader. A hardware counter capture would help separate bandwidth from arithmetic before changing shading architecture. Prioritize those measurements, CPU stream packing and presentation tails before widening the default feature set.
