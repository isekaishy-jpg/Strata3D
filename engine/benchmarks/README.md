# Renderer 2 engineering report

The [water and surface shading report](WATER_AND_SURFACES.md) includes the latest native GPU measurements, inspection commands and limitations.

See the [2.3 rendering worklist](WORKLIST_23.md) for planned experiments, [2.2 results](R22_RESULTS.md) for current measurements, [2.1 results](RENDERER_21.md) for the earlier baseline and [the stabilization report](FINISH.md) for the second pass. This page records the first engineering pass for comparison.

Windows x64, Strata 1.7.0, GTX 1070, driver 32.0.15.8157, 144 Hz. Measured 15 December 2026. The comparison uses the same instrumented fixtures before and after the renderer changes. Earlier isolated microbenchmarks used different scenes. In particular, `simple` evaluates the standard lit material, and `flat` uses unlit indexed geometry.

The moving OpenPBR study fell from **11.964 to 4.328 ms GPU**. The queued frame fell from 13.411 to 5.574 ms. The largest remaining costs are surface evaluation at 2.184 ms and horizon lighting at 1.327 ms. The full study is above the 3 ms target and the 2 ms stretch goal. These measurements support adding features incrementally with per-pass budgets.

## Reproduce

Use PowerShell in the repository root with a built sibling Strata checkout or set `STRATA_HOME`. Shader regeneration needs `glslc`. The normal build uses the included shader module.

```powershell
./renderer-check.ps1 -RebuildShaders -Experiments
./renderer-bench.ps1 -Name base -Suite all
./renderer-apps.ps1 -Name base
# After changing the renderer, rebuild shaders if necessary.
./renderer-bench.ps1 -Name next -Suite all -Compare build/renderer/base/results.json -FailOnRegression
./renderer-apps.ps1 -Name next -Compare build/renderer/base/apps.json -FailOnRegression
./renderer-bench.ps1 -Name invocation -Suite single -Case study -Stats
```

Use distinct names. Logs, timing arrays, three raw captures and difference metrics live under `build/renderer/<name>`. Validation runs separately. Install the Khronos validation layer for those checks. `-SkipValidation` leaves the caller's layer settings alone. `-Experiments` requires compute, storage-image and primitive-ID support. The quick timing suite skips hardware-specific experiments.

Timing references for this run are [before](before.json), [after](after.json), [games and terrain](apps.json), [invocation counters](counters.json) and [SPIR-V sizes](spirv.json). For a numeric comparison with this machine use `-Compare engine/benchmarks/after.json -TimingsOnly`. Capture a local base for visual comparison. The binary reference frames remain in ignored build output. Timings in JSON are microseconds, arrays in p50, p95, p99 order. Storage sizes are bytes.

The gate warns on median increases above 15% with a 5 µs floor and can fail the process. It checks GPU, queued frame, command recording and draw preparation independently. Application comparisons check matching median fields. Keep the same GPU, resolution, driver, power settings and presentation mode. Recheck small CPU differences across several runs. The harness records installed adapters, which do not uniquely identify the active adapter on multi-GPU machines.

## Measurements

Native 1920×1080, 1× raster samples, immediate presentation except FIFO trials. Each hidden swapchain runs 24 warmup frames and 120 measurement frames. The study has a moving camera, sphere and point source, a directional source and two point lights, 16 material spheres and a floor. Seven shadow projections, TAA and half-resolution GTAO with sector GI are enabled. `full` changes indirect lighting to full resolution. Per-pass medians need not sum to the total median.

| Trial | Before p50 | After p50 | After p95 | After p99 | Speedup | Target |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| empty | 0.076 | 0.076 | 0.077 | 0.079 | 1.00× | 0.10 |
| flat | 0.715 | 0.160 | 0.162 | 0.167 | 4.47× | 0.25 |
| simple | 1.597 | 0.739 | 0.742 | 0.743 | 2.16× | 0.60 |
| simple-sun | 1.458 | 0.694 | 0.699 | 0.700 | 2.10× | 0.80 |
| simple-multi | 3.638 | 1.419 | 1.432 | 1.435 | 2.56× | 1.50 |
| study | 11.964 | 4.328 | 4.712 | 5.100 | 2.76× | 3.00 |
| dense-sun | 12.802 | 6.100 | 6.672 | 6.801 | 2.10× | 5.00 |
| dense-multi | 33.191 | 10.717 | 11.650 | 11.849 | 3.10× | 10.00 |
| flat100k | 0.785 | 0.165 | 0.171 | 0.178 | 4.76× | — |
| flat1m | 1.997 | 0.335 | 0.340 | 0.631 | 5.96× | — |
| flat10m | 7.257 | 1.901 | 2.260 | 2.274 | 3.82× | — |
| ao | 11.484 | 3.830 | 3.848 | 3.854 | 3.00× | — |
| full | 16.077 | 8.351 | 8.731 | 8.976 | 1.93× | — |
| overdraw | 19.962 | 5.472 | 6.091 | 6.164 | 3.65× | — |
| lights16 | 12.870 | 4.573 | 5.295 | 5.498 | 2.81× | — |
| lights128 | 33.829 | 8.048 | 8.801 | 9.003 | 4.20× | — |
| instances100 | 0.506 | 0.239 | 0.241 | 0.248 | 2.12× | — |
| instances10k | 1.022 | 0.439 | 0.444 | 0.648 | 2.33× | — |
| instances100k | 3.680 | 1.415 | 1.821 | 1.966 | 2.60× | — |
| instances-taa | 1.146 | 0.778 | 0.801 | 1.145 | 1.47× | — |
| panel | 6.559 | 6.586 | 7.278 | 7.439 | 1.00× | — |
| terrain | 8.804 | 6.903 | 7.708 | 7.896 | 1.28× | — |

All table times are GPU milliseconds. `instances-taa` now actually resolves history at 10,000 instances. The former 512 cutoff disabled it in the original trial. `panel` and `terrain` made 120 paint updates apiece, staging 1,255,832 and 706,716 region bytes respectively. Panel time was essentially unchanged. No comparable GPU or queued median crossed the 15% regression threshold.

CPU costs did regress in small scenes. Study command recording rose from 104 to 142 µs, with extra attachments and independent shadow pass recording. Overdraw rose from 115 to 193 µs for recording. No CPU warnings have been suppressed.

| Trial | Metric | Before µs | After µs |
| --- | --- | ---: | ---: |
| study | CPU record | 104 | 142 |
| fifo | CPU record | 105 | 130 |
| flat100k | CPU record | 26 | 35 |
| dense-multi | CPU record | 77 | 110 |
| lights16 | CPU record | 63 | 125 |
| lights16 | Draw preparation | 14 | 19 |
| lights128 | CPU record | 112 | 138 |
| overdraw | CPU record | 115 | 193 |
| full | CPU record | 119 | 142 |
| panel | CPU record | 56 | 83 |
| terrain | CPU record | 48 | 86 |

## What changed the frame

**Frame planning and shader selection.** [The frame plan](../src/gpu/framegraph.str) caches producer selection by configuration. It uses one graphics queue and a fixed order. The Vulkan backend still owns concrete barriers, recording and allocation. [Classification](../src/gpu/family.str) chooses standard, coated, advanced, unlit, masked and general layered paths. Terrain, projected decals and painting share the stack evaluator. Sky, water, coast, velocity, depth, solid and masked shadows, UI and text have specialist paths. Heterogeneous submissions preserve instance indices. SPIR-V contains 2,282 instructions for standard, 4,111 for coated, 4,781 for advanced, 55 for unlit and 10,330 for the general mesh fragment module. These are static counts, including declarations. They do not predict execution time or register pressure.

**Material evaluation.** The adapter packs CPU material values and layer rows. The coated shader prepares the outgoing frame, optical interface, tint, Fresnel and GGX terms before the light loop. Advanced lobes retain the shared reference equations. The fused path evaluates the direct contribution and diffuse bounce source together. The study dropped from a 3.171 ms incident pass plus 6.875 ms forward pass to a 2.184 ms material pass plus 0.306 ms composition. Reverse Z is split across three spare half-float channels before depth-tested composition. AO alone takes its depth from a 0.085 ms depth and opacity pass. It used to spend 3.173 ms on the source.

| Architecture or quality trial | GPU p50 ms | Decision |
| --- | ---: | --- |
| Optimized conventional Forward+ | 6.208 | Keep for MSAA and environment paths that consume radiance |
| Hybrid Forward+ | 4.328 | Default for eligible single-sample GI scenes |
| Visibility buffer | 5.090 | Experiment only. Reconstructed edges exceeded the image tolerance |
| Compute horizon | 4.285 | Close to fragment time with a higher p95. Leave optional |
| Interleaved horizon | 4.030 | Changes sample distribution and count. Leave optional |
| Reference horizon | 6.715 | Keep for quality evaluation |

The visibility trial uses primitive and instance IDs, a geometry packet and a fullscreen reconstruction. It needs primitive-ID capability, the full viewport, untextured rigid opaque geometry, at most 400 instances and 16 MiB of packet space. It is a comparison fixture. The shipping path has none of those trial-specific limits.

**Visibility and shadows.** Closed meshes opt into culling. Mirrored or heterogeneous cases fall back conservatively. The visible draw list uses bounded front-to-back ordering and a compatible state key, leaving intersecting depth ranges in submission order. Shadow casters use independent frusta for each projection. The 10M multi-light run submitted 23,769,200 shadow triangles, down from 70,022,400. The optional error-bounded proxy submitted 4,894,168 at 5.841 ms with the same camera geometry. That trial changes caster geometry and is excluded from target comparisons.

Each light indexes a range of projections. Each dirty atlas tile clears independently and uses the same 16 receiver-plane-adjusted comparisons as before. A single-channel packed depth experiment moved some output channels by 17 units and was discarded. The final atlas uses RG16F when supported with the original split precision, falling back to RGBA16F. Slot capacity remains eight. A cube that cannot fit receives no partial allocation. Static geometry in a dirty tile still redraws.

**Temporal behavior and memory.** The previous transform stream is protected by each frame fence. ID lookup is open-addressed. Adding, removing or reordering tracked objects leaves unrelated histories available. Newly introduced objects have an invalid previous projection. Camera cuts, nontracked layout changes, mesh revisions and resizing reset history. Current limitations include rigid transforms only and depth-weighted reconstruction at half resolution. Full material normals are unavailable in that reconstruction pass.

The study's live attachment allocation fell from 386,629,632 to 279,740,416 bytes. Transient lighting targets are shared in graphics queue order. Presentation images and frame streams keep their own ownership. All 37 trials recorded zero new Vulkan memory allocations after warmup. This counter excludes CPU heap activity and driver-internal allocations. The pipeline cache is device-local and lasts for the device lifetime. Pipeline creation took 132.591 ms in the recorded study. The first frame took 150.380 ms. These are separate observations and driver cache warmth affects both. The statistics run counted 300,008 input primitives, 333,696 vertex invocations and 13,178,934 fragment invocations over the measured frame.

**Presentation.** An empty immediate frame spent 0.076 ms on the GPU, 0.002 ms at the fence and 0.991 ms in present, for 1.048 ms queued. FIFO spent 0.077 ms on GPU and 6.792 ms at the fence, for 6.956 ms queued. That matches one refresh interval at 144 Hz. The old occasional 14 ms pause is consistent with two refresh intervals. Its exact cause was not reproduced. Report queue time separately from device execution. Neither an inverse GPU time nor a hidden window measures end-to-end interactive FPS.

## Applications and kit review

| Offscreen scene | Resolution | GPU p50 / p95 / p99 ms | Wall p50 / p95 / p99 ms |
| --- | --- | --- | --- |
| Skytrail flight with HUD | 1920×1080 | 0.251 / 0.259 / 0.287 | 8.890 / 10.180 / 10.825 |
| Tidebreak movement with HUD | 1920×1080 | 4.965 / 5.884 / 5.945 | 11.694 / 12.678 / 12.991 |

These are 12 warmup and 120 measured frames, with a 4× sample request. Wall time includes simulation, draw submission and synchronous readback. The CPU now prefers host-cached coherent buffers for readback. GPU presentation has no such copy. Skytrail still builds flat world triangles and has its own projected sun shadows. Its timing is not evidence of indexed OpenPBR performance. This pass did not rebuild the title screen or certify every angle of the finale.

Terrain Lab at 1280×720 measured 0.40–0.74 ms median GPU across five views. The 280 m flight committed 330 chunks in 600 frames at 3.37 ms wall median and 4.54 ms p99. Earlier reports read a synchronous preload counter even when the async executor was active. The new check counts committed chunks and fails if the flight publishes none.

- **Vulkan and window.** Existing bindings expose timestamp, pipeline statistics, storage images, sampler limits and cache APIs. The engine selects capabilities and owns frame scheduling, resize and resource lifetimes. Window tests cover fullscreen, minimize/restore events, VSync and backend switching.
- **Jobs, math and geometry.** Four workers on 313 visibility groups took 103 µs for bounds versus 95 µs serial on the retained 10K case. Keep the pool optional. The 100K case reduced bounds from 6.624 to 1.096 ms and queued time from 15.478 to 6.425 ms using exact batch comparison, per-stream retention and view-dependent group tests. No compiler change is indicated by this run.
- **OpenPBR, images and terrain.** The CPU reference remains in the kit. Device caches, sampler identity, upload budgets, typed normal mips and mesh LOD policy stay in the engine. BC3 colour is opt-in. The texture budget is an admission limit with slot replacement, without automatic LRU eviction.
- **UI, text and standard library.** Existing clip, atlas, world text and slug tests run through the renderer checks. The standard heap, vectors and clocks were sufficient for this pass. Timing includes CPU bounds work and job group counts. These counters do not measure per-worker occupancy or individual CPU allocations. No changes to the sibling Strata checkout are required.

## Regression evidence and next steps

- Release builds passed for the tools and all seven games. The native runner passed 176 tests in 26 groups. GPU and window checks, the scripted Tidebreak route, Terrain Lab, OpenPBR and eight optional diagnostic trials completed with the Khronos validation layer and synchronization checks enabled. No VUIDs or synchronization hazards were reported.
- The shadow fixture checks receiver darkening for directional, spot and point lights. Five states with a thin caster, moving light, mirrored geometry and a resolution change compare partial updates and cache hits against a forced redraw of two cascades and six cube faces. All pixels matched. Moving only the point source refreshed precisely six tiles.
- Negative controls confirmed that an injected timing regression trips the failure switch and the visual gate rejects a frame from a different camera.
- Three moving-camera frames at sequence indices 4, 9 and 14 stayed within one channel unit of the original, mean absolute errors 0.00931, 0.00909 and 0.00899 on the 0–255 scale, with unchanged alpha. The gate requires peak ≤1 and mean ≤0.02.
- The linear HDR test checked 351 RGB channels over 13 material cases. Worst absolute error was 0.003286, with worst relative error 0.000944 for expected values ≥0.02. Per-channel tolerance is 0.0005 + 0.003 × expected.
- Two device lifetimes of 256 frames each exercised resizing, texture replacement, budget rollback, sampler reuse, a changing visible set, LOD and 513-instance TAA. Both finished at 54,704,256 tracked resident bytes with 94 allocations. This is a bounded stability check on one adapter. Long-duration testing and physical fallback adapters remain unverified.
- Further optimization should address the direct material loop and horizon gather first, then shadow geometry cost for the dense cases. Keep comparable trials for any change to normal transforms, shadow filtering or sample distribution. Vertex shaders still calculate inverse-transpose normals. The renderer retains explicit fixed-order passes and device-lifetime caches. Full resource aliasing, global eviction, per-worker telemetry and a cross-driver cache are outside the measured implementation.
