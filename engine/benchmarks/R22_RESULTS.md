# Engine 2.2 implementation record

[Checklist](WORKLIST_22.md) · [Starting conditions](ENGINE_22.md)

## Scene updates and extraction

The three new scene checks first failed in isolation alongside 43 passing older checks. After the fixes all 48 tests in [checks](../../tools/src/checks.str) passed. World owner IDs are process-local. Clear or a new load invalidates all existing entities. Slots retire at the generation limit. Change cursors are independent and valid for 16,384 events. Consumers rebuild after a gap or membership change. Apply edits through World methods and synchronize once before reading a stable snapshot.

[Transform baseline](r22/transforms-before.csv) and [updated measurements](r22/transforms.csv) use the same [CPU harness](../../tools/src/scene_bench.str), four warmup and 40 recorded iterations per row. Shape 0 is flat, 1 is wide, 2 is a chain. Trees have at most 64 nodes. Timings include setters. At 100 entities, one edit and 1% are intentionally the same count. At 100K independent roots, p50 in ms was as follows.

| Changes | Before | After |
|---|---:|---:|
| None | 2.7038 | Below timer resolution (p95 0.0001) |
| One | 2.5516 | 0.0003 |
| 1% | 3.1264 | 0.2037 |
| 10% | 4.7469 | 2.4147 |
| All | 20.610 | 18.510 |

An all-sparse implementation cost 26.6564 ms on the last case. A sequential traversal for at least one third dirty kept small updates fast and recovered locality on the dense workload. These are machine-specific timings. They exclude mesh extraction, rendering and physics.

[Spatial queries](../src/assets/spatial.str) are shared below rendering and physics. The old physics module re-exports the public operations. Refit propagates sparse changes up leaf paths, visits nodes bottom-up if dense, and rebuilds when membership changes or total node surface area more than doubles. [Worker tests](../../tools/src/scene_checks.str) give 16 readers independent traversal stacks. Capture before launching jobs and join before mutating a snapshot. Reject results after world edits or slot reuse.

[Scene Lab](../../tools/src/scene_lab.str) compares a direct submission with [retained extraction](../src/assets/retained.str) and a [device-local library](../src/render/scene.str). It matched all 18 frames including linear HDR, output alpha, velocity and both depths. It interleaves a second, differently sized camera, excludes a reflector, cuts secondary history, resizes, retires the view and restarts the device under Vulkan validation. The device keeps at most four simultaneous image sets. Native cameras share the swapchain extent. Separate offscreen extents work on a headless renderer. Stable streams skip unchanged row uploads after warm-up. Switching views can still change stream layout.

## Submission experiment

The original 2.1 shuffled colour test went from 8848 to 9698 µs queued with CPU packing. The [new trials](r22/packets.csv) reproduced the regression direction at a smaller magnitude. See the complete comparison below. Measurements use [renderer-packets.ps1](../../renderer-packets.ps1) with frame IDs aligned between CPU and GPU.

[Audit](../../renderer-regress.ps1) compared direct and indexed HDR, RGBA, motion, depth and rejection at three moving poses. The first run matched all buffers. The indexed path skips the additional 176 bytes per static instance but still sends 40,016 bytes of indices and header for 10K visible instances. It costs an extra 4 MiB of device storage on this case. The moving workload trades GPU time for a much larger CPU reduction. Both grouping and index fetch remain explicit options for order-independent geometry. The index variant covers standard direct-lit draws with up to 262,144 instances, falling back to CPU packing for other materials, indirect lighting and shadows. There are only two visible draw calls on the compatible case, so replacing those calls alone with indirect commands has limited upside.

[Build baseline](r22/builds-before.csv) records the local release compiler, wall time including process startup, sampled peak working set, executable size and SPIR-V header count. [Harness](../../engine-build-bench.ps1) uses a fresh source copy, then a repeated build and timestamp/content edits to a scene-specific and shared file. This does not flush the operating system file cache.

## Views, resources and visibility

[Scene Lab](../../tools/src/scene_lab.str) compares 18 frames on two independent devices. All RGBA, FP16 scene colour and motion channels (including depth and rejection) matched byte for byte. The secondary camera resizes, cuts and skips, filters a part and uses a different exposure. Full view storage and invalid sizes are rejected. The primary phase, exposure and validity survive. The test also cancels nested uploads, refuses a one-byte upload and a one-byte residency budget, retires three views and recreates the device. With shadows off, toggling the offscreen caster leaves the receiver red sum unchanged at 1,008,281. With shadows on, the sum changes from 985,793 to 566,281. Camera culling rejects one instance while caster geometry doubles from 440 to 880 triangles.

Use `Renderer.select_view` before begin, `Gpu.release_view` for a parked ID and `Gpu.trim_captures` for explicit teardown. Four view slots share device meshes and texture handles. Native views share swapchain extent. Headless views have independent render extents. A capture callback runs before the main frame and cannot recursively capture. `Gpu.resources()` samples the [ledger](../src/gpu/budget.str). Flight is a subset, not extra residency. Peaks require sampling. Mesh, upload and quad limits control admission. Targets, probe and history pressure are advisory. Physical pool reservations include allocator slack and driver allocations are outside these counters.

[Packet trials](r22/packets.csv) include three launches per route at 1920×1080 with two maps, 24 warmup and 120 measured frames. Values are medians of per-run p50s in microseconds. The compute experiment groups eligible opaque draws, classifies transformed bounds against five expanded planes, performs an ordered workgroup scan and uses indexed indirect commands without host count reads. Requires compute and indirect first instance. Up to 128 runs, 262,144 instances, one workgroup per run. No occlusion. Shadows, environment and GI stay on existing paths. Reordering requires explicit permission from the caller. Coplanar draws with a deliberate order must stay on the immediate path.

| Shuffled colour | GPU | Recording | Visibility | Queued | Queued p95 |
|---|---:|---:|---:|---:|---:|
| Direct | 2770 | 4002 | 937 | 8736 | 9064 |
| CPU packed | 829 | 6257 | 900 | 8989 | 9646 |
| Indexed | 996 | 2079 | 896 | 4919 | 5256 |
| Compute | 1052 | 1340 | 136 | 4235 | 4768 |

GPU time alone would choose packing, which has the worst queued time in this trial. Static queued medians were 4550, 2906, 2741 and 2568 µs in the same order. No global default changed.

## Combined effects

[Effects Lab](../../tools/src/effects_lab.str) drives a 60 Hz seeded simulation. It exercises solid HDR, glass, additive trails, distortion, multiply, a transparent mesh, a flipbook burst, a reflected view, probes, weather and grading. Reversing input order produced hashes 3212392554 twice with stable depth sorting and 3211738228 twice with weighted blending. The two methods have distinct expected output. 313 births were refused at the 8192 limit. Final living count was 7949. Incompatible blends force sorting. Thin transmission samples immutable opaque HDR with bounded offsets. It cannot refract other transparent layers or model solid volumes. Transparent draws run after temporal resolve to avoid contaminating opaque history.

[Native samples](r22/effects.csv) via [renderer-effects](../../renderer-effects.ps1) on GTX 1070, 960×540, one sample, vsync off, hidden native window, no readback or validation. Three launches, reversing the middle order. First 24 frames omitted, last two unretired timestamps excluded. Wall starts before simulation and ends after presentation. Off still simulates and draws an opaque sphere and HUD. Normal adds weather, ocean, stable TAA, transparent effects, a LUT, grade and bloom. High also increases ocean density, refreshes captures, requests SSR, meters and exercises two brief lens intervals. These are aggregate costs. Capture submissions are outside the main GPU timestamps and included in wall time.

| Mode | GPU p50/p95 µs | Queued p50/p95/p99 µs | Record p50 µs | Reserved bytes p50 |
|---|---:|---:|---:|---:|
| Off | 227 / 232 | 1505 / 1782 / 1928 | 81 | 107846320 |
| Normal | 1892 / 2018 | 4044 / 4615 / 5159 | 216 | 131454224 |
| High | 2197 / 2324 | 4348 / 4885 / 12816 | 236 | 160120384 |

Each column reports the median across runs. High run 1 frame 96 spent 23.155 ms in present with 2.264 ms GPU. Run 3 frame 65 took 24.227 ms wall at the burst transition, with 2.267 ms GPU and 2.188 ms recording. Part of that spike remains unattributed. The original simulation p50 was 860–862 µs. This measurement precedes moving drag exponentiation and identical birth bounds out of per-particle loops.

The [second run](r22/effects-optimized.csv) measured 279/275/281 µs for simulation, 925/3396/3746 µs queued and 228/1901/2210 µs on the GPU. GPU work is effectively unchanged. Queued high p99 reached 19.769 ms. Startup, presentation and transient stalls still matter. The high route now also requests specular filtering. Use the run labels when comparing binaries.

[Compute Lab](../../tools/src/compute_lab.str) compiles its [diagnostic shader](../../tools/compute_lab.comp) separately. Across 32,768 samples of the production ocean vertex function at 0, 2.5, 9.25 and 103 seconds out to ±320 m, CPU and GPU positions differed by at most 0.0000581 m and unit normals by 0.0000141. Maximum sampled crest height was 0.483 m. This grid is continuous with a nonlinear spacing function, so there are no discrete patch boundaries to stitch. The CPU inverse is additionally tested in [waves](../src/water/waves.str). The particle experiment integrates 8192 entries with drag, wind, gravity and bounce. It compacts to ordered per-group prefixes. Alive count matched at 7021 and the worst position or velocity difference was below 0.000001. This is a single-step comparison. The CPU route still owns births, curves, bounds, budget and drawing. No host readback dependency is introduced on live frames.

[HUD test](../../tools/src/effects_lab.str) reads a fixed rectangle after display conversion across four frames at two extents, with scene exposure 0.25 and 3 and bloom on and off. All 1024 samples matched 0x35daca. The scene centre changed. This verifies the overlay path independently of OS compositor scaling.

## CPU, pressure and scaling follow-up

[Spatial cost](r22/spatial.csv) measures a 100×100 grid, permuting positions and comparing the same 128 vertical picking rays after a forced refit and a full rebuild. Eight recorded runs follow an unrecorded warm-up. With 10 changes, summed node area reached 1.76× initial, refit took 7 µs and the ray packet took 205 µs versus 116 µs after rebuilding for 5653 µs. With 100 changes, area reached 5.37× and traversal took 527 versus 101 µs. With 5000 changes (37.17×), traversal alone took 4295 versus 112 µs. The default 2× area trigger favors many reads per edit. For short-lived snapshots, set `Bvh.rebuild_ratio` higher or disable the area trigger with zero. No permanent mobility split was justified for this grid. The [checks](../../tools/src/scene_checks.str) compare 512 LOD distances, including a translated local bound that previously counted the offset twice. A negative or zero effective scale falls back to the unscaled bound. Scene Lab also cycles nested prefabs, visibility, destruction and a rejected submission on a secondary camera.

[Submission sweep](r22/sweep.csv) adds 45 native launches via `renderer-packets.ps1 -Sweep`. Two views alternate on a shared swapchain. Each column is median queued µs of three runs. The 100-object case is below the CPU job dispatch threshold of 512. For the sparse trial 80% are translated out of view.

| Case | Serial indexed | Jobs indexed | Compute |
|---|---:|---:|---:|
| 100 instances | 1356 | 1315 | 1340 |
| Sparse 10K | 2661 | 2275 | 2213 |
| Overdraw 10K | 2600 | 2642 | 2534 |
| Alternating views 10K | 2809 | 2814 | 2579 |
| 100K | 14765 | 14669 | 13545 |

The 100K case is still CPU-heavy. CPU packing, indexed and compute routes are explicit. The same four-worker pool can be passed in `Renderer.workers` before device selection. [Variant creation](../src/gpu/variants.str) then fans out independent shader pairs and joins before publishing the device. Workers borrow immutable layouts with separate shader stage arrays. The last validation run took 151847 µs parallel and 143544 µs serial for the entire pipeline initialization. Validation timings are a correctness diagnostic only.

[Study pressure mode](../../examples/openpbr/src/openpbr_study.str) draws through a real hidden swapchain, applying 75% and 100% scale, real window resizes and injected host minimize/restore events. The test does not force a window onto the desktop. Each frame publishes a new 4×4 reloadable texture with a one-texture budget, validates stale tokens, alternates views and changes grading. Three drains each reported 50333344 resident bytes, zero parked views and 23/47/71 cumulative evictions. The same host then switches to software and reopens Vulkan. Explicit swapchain rebuilds still wait for the device. Ordinary mesh and texture replacement uses reader fences.


## Frame order, light transport and stability

[The frame plan](../src/gpu/framegraph.str) checks single writers, imports, cycles, feedback, live resources, last readers, sample counts and attachment ownership. Vulkan render passes and barriers implement the transitions on one graphics queue. [Storage](../src/gpu/storage.str), [transfers](../src/gpu/transfers.str), [variants](../src/gpu/variants.str) and [resources](../src/gpu/resources.str) are separate modules. [Vulkan](../src/gpu/vulkan.str) still coordinates recording and submission. The plan describes attachment lifetimes, without promising physical aliasing of every compatible pair. Features that share a draw share its timestamps. Capture wall time is included in the native frame, outside the main view GPU interval.

[Optics Lab](../../tools/src/optics_lab.str) distinguishes equal-depth order dependence from precision loss. Swapping exactly coincident colours changes the winner. With 1 cm separation at 4 km both orders agree. Reverse Z cannot assign intent to coincident faces. The three-cascade test caps the atlas request at 3 × 256² pixels. All 32 moving poses matched forced redraw with 45 partial tiles versus 6,291,456 forced pixels. This exercises moving casters, thin geometry, a cut and [shadow policy](../src/core/shadow.str). Stable fitting, transition, fade and bias controls cannot repair overlapping geometry. Keep the close shadows and optional contact pass separately selectable.

[Optional quality cases](r22/maturity.json) at 1080p, p50 / p95 GPU µs. These are separate launches. The contact comparison uses forward lighting. The resolution experiment changes quality.

| Study | GPU µs | Decision |
|---|---:|---|
| Standard | 3891 / 4125 | Preserve |
| Cascade | 5272 / 5745 | Select for longer coverage |
| Penumbra | 6370 / 6839 | PCSS stays optional |
| Stable | 3956 / 4202 | Optional history changes |
| Filtered | 5735 / 6205 | Derivative roughness filtering stays optional |
| Forward | 6039 / 6490 | Required by some effects |
| Forward with contact | 7071 / 7435 | Enable on demand |
| 75% scene scale | 2362 / 2505 | Lower scene resolution |

[Temporal resolution](../../shaders/temporal.frag) can use variance clipping, dilated motion and reactive rejection. Sky and animated water reject history. Transparency composites afterwards. [Reprojection Lab](../../tools/src/reprojection_lab.str) separately tests two CPU reconstruction proposals against 64-wide native samples with camera cuts. At 48-wide, wire mean absolute error in ppm went from 68,350 spatial to 75,926 with history and 70,477 after sharpening. At 32-wide, 24-step cloud and light shaft integration with wind, angular profile and projected cookie went from 55,220 to 64,038 and 56,579. Peak errors were 644,080 and 495,892 ppm. Reject both prototypes. The shipped path resolves at scene scale. Display sharpening remains optional.

[OpenPBR](../src/materials/openpbr_adapter.str) inherits explicit parameters from a shared definition and validates against the canonical kit. Four-layer stacks, selector swaps, detail maps, vertex and texture edits, mirrored and sheared bases and an intentional ORM swap were exercised. Keep ORM and normal data linear. Normal mips renormalize and the optional specular filter widens roughness using normal variation. Six furnace integrals measured 0.9370–0.9464. The [grazing test](../../tools/src/grazing_checks.str) at view cosine 0.21 spans dielectric, metal, coat inheritance and anisotropy. Response was 0.7457–0.8600 with zero mirrored difference. This does not prove energy closure. Preserve canonical lobe weights and coat attenuation. A uniform multiple-scattering boost risks excess energy on layered surfaces. There is no general multibounce raster solver.

The Study reported linear HDR error 0.000450 and model error zero. Its image comparison had mean 0.001320 and worst interior / edge values 0.08084 / 0.37242. The separate 16-case linear probe reached 0.02103 absolute and 0.000944 relative above the 0.02 floor. [Thin glass](../../shaders/transparent.frag) uses Schlick Fresnel, analytic environment tint, attenuation with path length, a bounded one- or five-tap opaque lookup and foreground-depth rejection. Glass behind a receiver preserved its centre pixel exactly. Adding front glass changed it. This approximation excludes nested refraction, solid media, subsurface transport and traced glossy reflections in the glass.

[Emitter references](../src/core/emitters.str) convert radiant power, cone angles and exposure stops and test clipped LTC rectangle integration against a 128² quadrature within 0.00005. The reference supports a supplied inverse transform, a rotationally symmetric angular profile and linear cookie weights. [Clusters](../../shaders/cluster.comp) tighten finite spotlight bounds. Retain point, directional and spot lights on GPU. Full fitted specular LTC tables, IES file parsing, a projector atlas and volumetric shafts have no production GPU path. The slab test above only evaluates the sampling and reconstruction tradeoff.

## Outdoor integration and capture comparisons

* [Study before](r22/sea-before.png) and [after](r22/sea.png) show the same rig. The repeated dark bands underneath the three spheres were screen-space ray steps. Perspective-correct cell traversal now uses coarse and fine minimum depth, a bounded step count, thickness and roughness confidence. Reflections can still break at silhouettes and screen edges. Use local box projection or planar fallback for missing radiance. Opaque hits use the regular temporal pass. Water does not reuse opaque history. There is no independent reflection history.
* [Capture](../src/render/capture.str) schedules a GPU HDR cube face or a planar view, with exclusion in the callback. The previous cube remains available during replacement. [Probe filtering](../../shaders/probe.comp) supplies diffuse, GGX and integrated BRDF data. The Study ran 36 capture steps. A cube is 16² per face and the planar view is 128². A moving scene may diverge across faces and the small targets visibly limit detail. One live pair per device. The offline bake and tests use readback. Live capture stays on the device.
* [Terrain waves](r22/waves.png) and [streamed flight](r22/flight.png) exercise 54 fixed-position rotation frames and 72 flying frames with 214 published chunks. [Weather](../src/environment/weather.str) supplies scattering columns, sun and wind. Two world-space cloud layers share a cached density field, filtered footprints and a projected shadow tile. Coverage changes invalidate the shadow cache and wind changes lookup coordinates. The CPU and GPU share ocean parameters, including horizontal displacement. [Terrain Lab](../../tools/src/terrain_lab.str) and [Effects Lab](../../tools/src/effects_lab.str) both use weather and disturbances.
* [Effects capture](r22/coast.png) combines a particle burst route, glass, trails and ocean with the same [feature controls](../src/render/features.str). The sequential switch test initially reported sky on for a water-only request. All four combinations now agree with requested visibility. Water retains the climate inputs for lighting even with the dome off. These are technical fixtures, with deliberately strong colours and small render targets.

## Cost of the existing renderer

[Device](r22/display.json) is a GTX 1070, Windows driver 32.0.15.8157, 144 Hz. Strata 1.7.0 release. [67 workloads](r22/results.json) include compiler, shader and executable hashes, presentation settings and percentiles. [Three interleaved pairs](r22/paired.json) compare the archived 2.1 binary against 2.2 on the same device without readback, validation or pipeline statistics. Full PCF, GI, sample count, history and native scene scale are retained. GPU and queued times overlap. Do not add them together.

| Original study, µs | 2.1 p50 / p95 / p99 | 2.2 p50 / p95 / p99 |
|---|---:|---:|
| GPU | 3891 / 4152 / 4215 | 3893 / 4150 / 4257 |
| Queued | 5167 / 5522 / 5685 | 5142 / 5527 / 5750 |
| Surface | 1843 / 1991 / 2013 | 1845 / 1980 / 2078 |
| Horizon AO + GI | 1241 / 1444 / 1482 | 1239 / 1436 / 1491 |
| CPU record | 110 / 143 / 190 | 101 / 138 / 212 |

**Missed the 3000 µs goal by 893 µs.** The surface and horizon miss their 1350 and 850 µs goals by 495 and 389 µs. Subtracting the two medians leaves roughly 809 µs against 800. No material GPU speedup on this workload. Four hardware gathers for PCF [regressed the study](r22/pcf.json) from 3902 to 4700 µs. Restored the original filter. One and four texture cases measured 4065 → 4061 and 4579 → 4574 µs paired. Full quality measured 7394 → 7407. Simple went 606 → 633, edited instances 366 → 386, and 100K instances 1343 → 1422 with queued 4952 → 5157. Keep these regressions visible.

Single-run attribution uses workload differences and timestamps. There are no hardware bandwidth, occupancy or texture-cache counters here. The standard run spent 1848 µs on surface, 58 on depth hierarchy, 1318 on horizon and 176 on TAA. Surface medians were 1756 bare, 1959 with one texture, 2300 with four, 2403 anisotropic, 2655 advanced and 1165 with shadows disabled. One sun, three lights, 16, 128 and 128 away from the scene measured 2939, 4015, 4134, 7074 and 4608 µs total. The last two spent 4312 and 1852 µs in surface shading. The reference and full horizon variants took 3326 and 4439 µs in that pass. Interleaving reduced it to 1071 with a changed reconstruction. These probes do not isolate every interaction.

[Warnings](r22/warnings.txt) include 16 shader size and 18 timing flags. Mesh fragment SPIR-V grew from 10,668 to 13,930 instructions. Flat 10M improved from 2058 / 2377 to 1919 / 2081 µs GPU p50 / p95 and 57 to 38 µs CPU record p50. Study queued p99 rose from 6905 to 18007 in the single run, with 17694 in present. Panel p99 rose from 7959 to 28991. Edited-instance recording rose from 273 to 382 µs in the sweep. The paired data has much smaller tails. No claim that intermittent stalls are fixed.

The full sweep precedes the final previous-pose upload optimization. [Four follow-up pairs of workloads](r22/pose.json) compare that change to the sweep binary, three launches each. Unchanged versions and matching identities, mesh, material, order and LOD can reuse the fenced pose stream. Scene Lab measured zero idle instance, pose and material uploads and zero routine allocation calls. TAA instance recording improved from 357 to 252 µs and queued from 2280 to 2178. Shuffled indexed and compute queued rose from 4963 to 5057 and 4334 to 4414. The later study measured 3915 → 3907 µs GPU. The independent sky switch fix affects only a water-only request outside the study.

## Final trials and release checks

[Instrumented transform rerun](r22/visits.csv) records mean slots visited, mean transforms changed and total allocator calls across 40 measured updates after four warmups. The allocator counts growth as well as allocation for the world vectors. Idle was zero visits and zero allocation in all nine sizes and shapes. 100K independent roots with 1% changes visited 1000, with zero allocation and 0.2054 / 0.2339 / 0.2873 ms p50 / p95 / p99. A 64-deep hierarchy with the same number of edits affected 24,438 transforms and took 3.9575 ms median. Small, edited worlds can still grow their event log.

[Final native Effects Lab runs](r22/effects-final.csv) use the same 960×540 route as the first measurement. The CSV includes simulation, alpha sorting, staged bytes, the alpha pass, metering, lens, bloom, display and presentation counters, plus the glass and burst intervals. Capture frames remain in wall time. Short lens intervals are diluted by the many frames with no lens work. Medians of three runs follow.

| Preset | GPU p50 / p95 µs | Queued p50 / p95 / p99 µs | Record p50 µs | Reserved bytes p50 |
|---|---:|---:|---:|---:|
| Off | 228 / 233 | 900 / 1014 / 1198 | 53 | 107846320 |
| Normal | 1382 / 1512 | 2897 / 3379 / 3887 | 180 | 131454224 |
| High | 2350 / 2490 | 3923 / 4439 / 4967 | 227 | 160120384 |

Normal adds 1154 µs GPU and 23,607,904 reserved bytes over off. High adds a further 968 µs GPU and 28,666,160 bytes. Larger targets can remain cached when turning features off during a session. The high run had a 293 µs simulation median. In the glass interval there are fewer particles and before the large burst the material mix differs. The split measures aggregate overdraw cost. The [compute experiment](r22/verification.txt) includes synchronization while the live CPU profiler counts one tick. Neither result establishes a GPU simulation speedup.

[Builds](r22/builds.csv) after the new passes, release compiler, fresh source tree, ordinary process and file caches. Times are wall ms including startup. The [build harness](../../engine-build-bench.ps1) also serves as the small rebuild reproducer.

| Client | Fresh / repeat / leaf / shared | Fresh peak bytes | Executable bytes | SPIR-V headers |
|---|---:|---:|---:|---:|
| Minimal | 81 / 76 / 75 / 77 | 5455872 | 3584 | 0 |
| Headless scene | 299 / 299 / 292 / 319 | 26431488 | 38400 | 0 |
| Study | 3493 / 3213 / 3204 / 3164 | 577470464 | 3835904 | 61 |

The [earlier Study](r22/builds-before.csv) took 3113 ms, peaked at 501,989,376 bytes and contained 51 shader headers in 3,259,392 bytes. No shader retention in either CPU-only program. Leaf and shared edits cost roughly a warm build. [GPU pipeline cache](r22/cache.json) is separate. The candidate started with an empty private directory, taking 201,709 µs in pipeline creation. The next two launches read 3,110,890 bytes and took 29,987 and 43,945 µs. Driver caches were not purged. Truncated, damaged and foreign blobs are tested separately.

* [Verification log](r22/verification.txt) includes hashes and results for the engine-only run, all seven canonical OpenPBR test files on both compiler backends, shader ABI (61 modules and 15 interfaces), synchronization validation, device recreation, upload failure, simulated fallback and endurance. The package suite can use cached tests. The 48 engine checks, two layer checks, grazing and pipeline cache checks were also run uncached on both backends. One physical GPU was tested. The fallback mask does not establish support on a second device. Two 4096-frame cycles each ended at 62,401,680 bytes, one sampler and 841 allocations.
* [Frame verification](r22/frames.json) and [quality verification](r22/maturity-frames.json) check 67 + 8 timelines with IDs 25–144 after warm-up. The original benchmark samples completed GPU work when a flight slot is reused. The aligned study GPU p50 was 4011 µs versus the legacy window's 4015. [Raw frame verifier](../../renderer-frames.ps1) checks dimensions, settings, device, view and completion. Raw CSV, caches and validation builds stay under local `build/renderer`.
* [Capture comparisons](r22/regress.json) record colour and buffer hashes for immediate, packed, indexed and compute paths. Three shuffled poses agreed including velocity, depth, rejection, HDR and alpha. The split sky and water routes differed by at most one code value with mean below 0.00782 and zero alpha error. [Moving sequences](r22/sequence.json) cover six modes and three poses each. All replays matched exactly. Against available 2.1 poses, peak difference was one code with mean at most 0.000000242. Optional stable and roughness filtering changed peaks by up to 74 codes and mean by up to 0.04272 relative to standard. No 2.1 reference was replaced.

## Readiness

Proceed with a limited opt-in game pilot in a later wave. Keep the immediate renderer, current study defaults and 2.1 reference intact. The [client guide](ENGINE_22_GUIDE.md) covers ownership and fallback. The engine fixtures exercise weather and waves in Terrain and Effects, particles in both, reflections and glass in Study and Effects, and grading in both. No game migration is included.

Before widening adoption, profile surface and horizon bandwidth on hardware, investigate queued stalls and shader growth, and retest shuffled submission and visibility across more devices. The retained library currently binds simple mesh surfaces. Keep textured material stacks on the immediate route. Probes are small and device-scoped, SSR has visibility gaps, thin glass is approximate and simulation remains CPU-owned. Budget pressure for targets and histories is advisory. Experimental features and quality changes remain explicit choices.
