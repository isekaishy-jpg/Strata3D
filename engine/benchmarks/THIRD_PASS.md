# Renderer 2.1 engineering review and proposed acceptance tests

See [Renderer 2.1 results and remaining limits](RENDERER_21.md) for the implementation and measurements. The observations below describe the starting point.

Scope for discussion. The production renderer remains at the [2.0 baseline](FINISH.md). The probes below use the current engine plus a temporary copy of the OpenPBR study. Only the rows explicitly marked experimental change engine code. Treat timings as local evidence on one GTX 1070. The isolated probes have not gone through the full release suite.

**Recommendation** — Keep the hybrid Forward+ renderer and the conventional forward path. First make the actual frame plan authoritative for shading, resources and measurements. Then remove submission-order sensitivity and unnecessary work. Start the next visual features after the correctness, settings, material and measurement contracts below are in place.

## Evidence that changes the priority

### 1. Water can corrupt the lighting on unrelated objects

In [Gpu.prepare_meshes](../src/gpu/vulkan.str#L2918), `bounce` includes water's radiance source. `bounce && g.indirect` enables the shader's `INDIRECT` bit even when neither AO nor GI is requested. [Plan.configure](../src/gpu/framegraph.str#L70) correctly omits HORIZON in this case. A fresh radiance-only target binds radiance in the spare sampler slots. A reused target can retain an old horizon image. [mesh.frag](../../shaders/mesh.frag#L180) still calls `indirectAtPixel`. A valid descriptor can contain the wrong data.

Reproduce using the study's 15-frame camera sweep, TAA off, `occlusion=false` and `ssgi=false`. Compare the same water-tagged sphere with the indirect master off and on. Capture frames 5, 10 and 15. On a separate run, enable AO and GI on frame 1 only.

| Sphere | Stock maximum 8-bit error | Stock mean error across the three captures | Isolated experiment |
|---|---:|---:|---|
| In view | 215 | 10.56–12.40 | All three byte-identical to master off |
| Rejected at x = 10000 | 215 | 12.88–14.30 | All three byte-identical to no water |
| Rejected, prior AO/GI frame | 155 | 0.75–1.00 | All three byte-identical to no water |

**First regression to land.** Set the lighting read bit from a current HORIZON producer, filtered where appropriate. Keep the independent water radiance dependency. Test cold start, hot toggle and returning from another pass configuration. Include visible water so culling alone cannot make the test pass.

### 2. Rejected geometry changes the entire shading path

The hybrid decision currently sees every submitted instance before camera visibility. A single invisible sky or ocean sphere switched the plan from 4071 to 2039. The first audit showed one rejection, 65,920 main triangles in each run and up to one level of color difference. A second run reproduced the slowdown. Times below are GPU medians in ms, 24 warmup and 120 measured frames, 1080p, 1×, existing study settings.

| Workload | Stock run 1 | Stock run 2 | Isolated experiment |
|---|---:|---:|---:|
| Study | 4.339 | 4.352 | 4.444 |
| Extra culled ordinary sphere | 4.458 | 4.358 | — |
| Extra culled sky sphere | 6.205 | 6.012 | 4.412 |
| Extra culled ocean sphere | 5.887 | 5.901 | 4.565 |

The experiment prepared visibility before planning and gated the indirect bit on HORIZON. All six offscreen sky and ocean captures matched its study exactly. For production, accumulate visible requirements during compaction to avoid a second full scan. Preserve independent off-camera caster queries and object IDs. Cover small batches where the normal visibility heuristic skips testing. Visible water, sky, coast and MSAA still need separate engineering.

### 3. Asset order dominates a realistic instancing case

10,000 tiny meshes, 80,000 triangles, one pipeline and two distinct all-white 4×4 linear ORM bindings. Only the length of consecutive runs of the same binding changes. Direct lighting enabled, shadows and TAA disabled.

| Consecutive instances per binding | Draws / map binds | CPU record ms | GPU ms | Queued ms |
|---:|---:|---:|---:|---:|
| 5,000 | 2 | 0.243 | 0.432 | 2.029 |
| 16 | 625 | 0.413 | 0.420 | 2.195 |
| 1 | 10,000 | 2.348 | 1.277 | 5.332 |

[Enqueue](../src/gpu/vulkan.str#L2101) splits at every map change. [Ordering](../src/gpu/vulkan.str#L2544) looks back 16 draws and cannot merge noncontiguous instance ranges. Shader specialization alone cannot remove this cost. Add a compact visible index or instance stream and preserve a mapping to stable source IDs. The identical-white setup isolates binding cost. Repeat with distinct colors and a shuffled reference image to catch mapping errors.

### 4. Resource lifetimes have three measurable problems

* A one-replacement budget with a fresh reloadable 4×4 texture and set each frame held tracked texture payload at 88 bytes including the default. After 1,024 evictions, both tables grew from 2 to 1,026 entries and the renderer CPU heap grew from 84,496 to 411,472 live bytes. Tracked GPU allocations stayed at 43,215,552 bytes in that run. The deliberate stale-number policy protects correctness but accumulates metadata. Scans in [make_set and eviction](../src/gpu/vulkan.str#L1559) get longer. This is a churn case, separate from the reusable streaming slots.
* At 960×540 a direct scene reported 55,850,688 tracked resident bytes. Enabling shadows, TAA, AO and GI raised that to 114,407,104. Returning to the original plan kept the higher value. This demonstrates retention across a settings change. It does not establish an unbounded GPU leak. Distinguish active, cached, retired and reserved bytes and support explicit trimming.
* In a stationary two-cascade scene a red-channel edit to a separate, unused paint set caused both projections to redraw all 524,288 shadow pixels. Repeated twice with zero redraws on intervening frames. [paint_maps](../src/gpu/vulkan.str#L1873) increments the same revision used by all bounds and [atlas signatures](../src/gpu/vulkan.str#L2796). Split geometry, transform, coverage, shading and appearance revisions.

### 5. Most of the study cost scales with pixels

Same camera, sample count, projections, 65,920 main triangles and 17 counted mesh draws. Two runs at each resolution, in opposite order. GPU medians in ms.

| Resolution | Total | Surface source | Horizon |
|---|---:|---:|---:|
| 960×540 | 1.376–1.380 | 0.729–0.730 | 0.349–0.350 |
| 1280×720 | 2.156–2.157 | 1.135–1.136 | 0.593 |
| 1920×1080 | 4.352–4.461 | 2.180–2.202 | 1.367–1.372 |

At 1080p the two passes account for about 81% of total time. Even eliminating the entire horizon pass in the 4.352 ms sample would leave about 2.99 ms. A 3 ms target needs savings in both. In [the existing suite](final.json), disabling shadows changed surface source from 2.224 to 1.435 ms, while recording the shadow maps themselves took only 0.070 ms on the default workload. Investigate receiver filtering and light evaluation separately. These variants change workload and pipeline choice, so the delta is not a pure PCF timer.

## Proposed work, in dependency order

### A. Lock the workload and add failing regressions

* Add the water matrix, offscreen specialists, alternating maps, unused paint edit, churn and resolution sweep to the study and automated checks. Preserve a deterministic reference path, fixed camera sequence and separate timing, validation and statistics runs.
* Extend [renderer-bench.ps1](../../renderer-bench.ps1#L80) past width, height, sample count, statistics and present mode. Record scene content, requested and effective effects, quality constants, lights, shadow projections, draw and triangle counts, plan, GPU, driver, compiler, shader digest and cache state. Reject silently reduced quality or missing cases. Allow intentional plan changes with declared equivalence and image checks.
* Compare paired medians and p95/p99 with absolute noise floors. Report CPU, GPU, pacing and readback separately. Preserve failures and raw samples. Compare moving sequences, HDR values, alpha, motion, depth and disocclusion masks in addition to final study colors.

### B. Make the frame plan authoritative

* Fix the two water and sky issues first. Derive pass inputs, shader flags, descriptor sources and timing names from the same effective plan. Assert every sampled resource was produced this frame, imported as valid history or explicitly initialized as a fallback.
* Split [vulkan.str](../src/gpu/vulkan.str) along existing boundaries as work lands. Separate device/swapchain, resource retirement, uploads, visible packets, pass compilation, pass recording and submission. Keep the current single graphics queue and small render-specific graph. Move pass decisions out of the recorder incrementally.
* Track format, extent, sample count, usage, lifetime, transitions and ownership for each output. Validate temporal imports and scratch aliasing. Retain a plan dump with pass inclusion or rejection reasons. Include the flat world, signs, overlays and final output so captures and timings describe the whole frame.
* Exercise the Cartesian product of AO, GI, water and TAA in plan tests, plus representative GPU cases for 1×/4×, filtered and raw, compute and fragment, viewport offsets, fallback devices and zero visible objects.

### C. Give applications one renderer settings API

* Provide requested settings, device capabilities, effective settings and per-field reasons. Separate persistent user preferences from camera/scene inputs, per-frame debugging and experiments. Include output mode, presentation policy, AA, internal render size, shadows, PCF, AO/GI and quality, temporal filtering, texture budget, anisotropy and LOD. Report HDR working formats separately from monitor output.
* Resolve before [Host.ready](../src/render/host.str#L90) opens Vulkan. It currently sets 4×. The study sets 1× afterwards and selecting an already active backend returns early. Hidden and visible runs can exercise different paths. Display actual sample count, scene extent, logical HUD extent and swapchain extent.
* Classify changes as immediate, history reset, target rebuild, swapchain rebuild or device recreation. Apply at safe frame boundaries, coalesce resize storms and roll back recoverable failures. Expose a versioned config with presets and custom overrides, validation, migration and reset. Keep last-known-good settings for boot failures.
* Add a reusable options model and optional panel using the existing UI kit. Let games own styling and input. Avoid game code reasserting user-controlled flags every draw. Keep explicit benchmark overrides separate. Include a paced and uncapped mode in [Host.frame](../src/render/host.str#L209) and measure actual sleep and fixed-step work.

### D. Publish frame-correlated telemetry

* [Profile](../src/gpu/timing.str#L4) exposes useful counters. [window_stream](../src/gpu/vulkan.str#L3266) collects earlier GPU queries while current CPU counters change. Associate each submission with a frame ID, view, settings revision, plan and resource generation. Publish immutable completed snapshots and an optional bounded history. Represent unsupported, disabled, pending and failed queries explicitly. Never introduce a fence wait solely for the HUD.
* Separate CPU simulation, extraction, visibility, packet building, command recording, uploads, waits, acquire, submit, present, readback and pacing. Distinguish nested timings from additive spans. GPU display currently includes TAA and forward includes UI preparation. Split edits, clusters, atlas, motion, source, hierarchy, horizon, denoise, composition, flat, UI and final map where practical.
* Count all draws, binds, dispatches, uploaded bytes by resource, cache hits, invalidations, pending transfers, heap watermarks and memory classes. Separate per-frame deltas from cumulative totals. Expose latest, percentiles, export and an opt-in overlay through Renderer, including CPU-only software frames. Test alternating expensive and cheap frames with delayed query completion, missing timestamps and skipped presents.

### E. Define the OpenPBR kit and raster contract

* Keep canonical authoring, validation, CPU reference evaluation and sampling in the Strata kit. Add a reusable validated, immutable surface description with static lobe flags, precomputed invariants and a stable semantic key. Keep shading frames, outgoing direction, texture-dependent values, per-hit weights and medium state in point preparation. Keep Vulkan layouts and quality policy in the engine. Preserve the existing reference path for independent comparisons.
* Audit the [adapter](../src/materials/openpbr_adapter.str#L43) field by field. A validated opacity of 0.61 and specular weight of 2 yielded fallback weight 1, `exact_base=true` and zero approximations. Extended binding restores specular weight. Fractional opacity becomes cutout coverage. A validated transmission weight of 0.00005 was accepted as opaque with zero unsupported fields, despite the kit medium threshold of 0.000001. Declare thresholds, clamping and fallback losses consistently. Distinguish invalid input, unsupported feature, lossy conversion, stale resource and capacity failure.
* Align the kit, [shader](../../shaders/openpbr_eval.glsl#L40) and precomputed coat axes for anisotropy and IOR. The earlier aligned-light case at 0.999 anisotropy returned 82.75 against 219.384 expected in linear HDR. The 0.99 control passed. Test roughness floors against an explicit raster approximation as well as the uncapped reference. Cover grazing/back faces, mirrored basis, normal and coat overrides, HDR emission, zero/over-one weights, extreme valid inputs and finite f64 to f32 packing.
* Define the difference between interpolating parameters, mixing complete BSDFs and blending raster finishes. Kit `texture.blend_params` starts from defaults for interior blends and omits explicit vectors. [Stack shading](../../shaders/stack.glsl) weights the extended rows and [surface evaluation](../../shaders/surface.glsl#L97) normalizes any active override. Test opposing and near-zero vectors, dominant-side semantics, zero/negative/non-finite weights, endpoints, rotated UVs, mirrored tangents and normals under nonuniform scale. Require deterministic finite results. Distinguish height stored in stack alpha from cutout coverage.
* Run the kit's OpenPBR tests through both Strata backends alongside renderer checks. Retain the 351-channel GPU comparison and furnace tests, add randomized boundary cases and compare single, coated, advanced, textured and stacked paths in linear space. Move aircraft and coast specimen builders out of the runtime adapter with a migration path for callers.

### F. Persist material data and choose safe variants

* Repeating a default extended bind 1,024 times in one frame succeeded 256 times and occupied 256 rows. A four-finish stack can use four rows. Existing callers can reuse one bound key within a frame. Separate long-lived material definitions from frame-local instance overrides, paint and decals.
* Move rows out of the fixed [light-grid ABI](../../shaders/lights.glsl#L8). Use a growable, versioned table with device/generation checks, deduplication, dirty ranges, fence-safe retirement and a transient compatibility path. Keep per-draw projector ranges separate from immutable material entries. Verify offsets, alignment, array bounds and shader variants against compiled shader layouts. Avoid a single oversized command update.
* Gate with repeated instances, 1,024 distinct materials, more than 64 four-finish stacks, partial edits, recycling and invalid keys. A stable material should incur zero recurring material upload after every in-flight copy is current. Keep a real budget and diagnostic for exhaustion.
* [Classification](../src/gpu/family.str#L13) currently treats any base map as masked. Earlier known-opaque trials reduced 1-map GPU time from 5.616 to 4.545 ms and 4-map from 6.331 to 5.166 ms. The bypass was experimental. Prove opacity across the sampled mip chain, compression, sampler behavior, vertex/instance factors, cutoff and edits. Unknown coverage remains conservative. Use one rule for color, depth, motion, shadow and visibility. Preserve a physically equivalent plain OpenPBR variant before demoting any no-coat material to a simpler shader.

### G. Scale visibility and submission

* Build compatible opaque batches across original submission boundaries. Include mesh, LOD, material resources, pipeline, winding, depth state and pass in the key. Preserve explicit order barriers, depth ties, cutouts, two-sided and mirrored surfaces. Retain source IDs for previous poses, painting and picking. Keep shadow casters separate.
* Compare visible remapping with CPU packing and measure copied bytes, dirty pages, command cost and fragment invocations. Retain the existing inexpensive small-scene and contiguous-batch paths. Evaluate worker thresholds with serial controls. Consider indirect draws only after measuring remaining CPU cost.
* Require the alternating 10K case to collapse to a small bounded draw count on compatible content, with matching colored captures and correct motion through shuffles. Compare 100/10K/100K, moving subsets, mixed maps, heavy overdraw and dense geometry. Include p99 and allocated bytes.

### H. Fix streaming, device lifetime and memory pressure

* [Mesh uploads](../src/gpu/vulkan.str#L1909) wait for queue idle. Slots and revisions can change before a successful flush and queued copies are cleared on failure. Make publication transactional. Use fence-owned staging ranges, bounded upload budgets and retirement of old storage after its final reader. Test staging allocation, command recording and submit failure. Keep a synchronous readback path for tools.
* Use generation-checked reusable texture and descriptor slots with indexed lookup and reverse dependencies. Preserve stale handle rejection, pinned assets, pending edits, priorities and in-flight readers. Test 10,000 replacements under a fixed budget, verify bounded CPU tables and GPU memory after draining, and measure lookup latency over time.
* Account for retained targets and introduce budget-driven trim with hysteresis. Avoid routine global waits on UI page growth, light-target upgrades and streaming. Keep justified teardown waits. Test repeated quality toggles, minimize/restore, resize storms and pressure with live UI.
* Give assets a device generation or recreation callback. [Tidebreak](../../games/tidebreak/src/tide_scene.str#L501) uses a negative mesh ID as its bake sentinel. Exercise Vulkan → software → Vulkan, failed presentation and stale resources across game, terrain, text and texture caches. Explicitly report unsupported software features and provide a usable recovery path.

### I. Harden temporal and shadow correctness

* Track cuts, projection and viewport changes, skipped or empty frames, history validity, tracked/untracked transitions, object creation, actual LOD swaps, animated appearance and deformation. Verify previous-frame state commits on successful submission. Test motion and rejection buffers directly, including alpha edits, dynamic water and changing sky. Test alternating target sizes and TAA enable/disable during play.
* Scope atlas invalidation to changed casters and coverage. Preserve swept old and new bounds. Require zero redraws for the unused paint edit and unchanged static casters. Compare partial and forced rebuilds through remesh, removal, shadow LOD and alpha transitions.
* Expose the [eight-projection budget](../src/core/shadow.str) and actual light assignments. One directional projection plus one point cube consumes seven slots, leaving the study's other point unshadowed. Test overflow, reordering, cascade counts and spot/cube competition. Add stable priorities and dropped-light diagnostics. Preserve the existing reference assignment for comparisons.

### J. Lower pixel cost without silently changing quality

* Instrument direct light traversal, shadow receiver filtering, lobe evaluation, texture reads and hybrid output traffic independently. Reuse view/material terms across lights, prune provably inactive lobes and specialize only measured common paths. Compare full PCF with exact early rejection where provable. Keep economy modes selectable. Include 1, 3, 16 and 128 lights, many noncontributing lights, mixed materials and camera motion.
* Profile the horizon pass independently of hierarchy and upsampling. Test sample locality, empty tiles, valid depth ranges and redundant math. Compare against the high-sample reference with thin occluders, disocclusions, moving lights and large depth discontinuities. Keep analytic GTAO, sector visibility and GI behavior distinct. Retain optional compute/interleaved paths only with measured benefits on their target hardware.
* Evaluate a separate sky/background and water composition stage around opaque hybrid shading. Verify depth, refraction source, fog, highlights, alpha, motion and HUD order. Keep a tested conventional forward fallback. Measure 1× hybrid, 1× forward and 4× forward at equal resolution. Treat mixed-sample or edge-only shading as an experiment pending quality and memory evidence.
* Proposed stretch goal on the same GPU is 3 ms at 1080p for the original study, with 2 ms as later research. Report the actual result even if missed. Preserve full PCF, sample counts, GI, resolution and image acceptance. Never count a preset downgrade toward this target.

### K. Prove the public API in real applications

* Run one shared settings, diagnostics and export workflow in OpenPBR Study, Tidebreak and Terrain Lab. Add a native presented camera route with real host scheduling and HUD. Keep the synchronous [Skytrail](../../games/skytrail/src/render_bench.str) and [Tidebreak](../../games/tidebreak/src/render_bench.str) captures as separate readback tests. Include steady, uncapped, FIFO, resize and focus transitions.
* Skytrail still uses flat world geometry and CPU sun work. Use it to check UI, scheduling and compatibility. A small indexed-world comparison can quantify migration cost. Keep art changes and the full scene conversion outside this pass.
* Re-run the complete previous suite, both soak cycles, new churn/transition cases, reference image comparisons, Vulkan validation with synchronization checks, reduced capabilities, cold/warm cache and stale shader checks. Record physical hardware coverage and untested failure modes separately. The one-driver experiment cannot establish portability.

## Decision to resume feature work

Ship the water fixes and regressions first. Establish settings and trustworthy timing before judging optimization candidates. Require stable material and resource handles, bounded churn, correct history and shadows, working application controls, and regression results on equivalent workloads. Preserve the last good path whenever a performance experiment loses or changes the picture.

Defer a wholesale deferred renderer, mandatory bindless resources, a new queue architecture, a full transmission/volume renderer, a material editor and the Skytrail art rebuild. Revisit each only when the public contracts and measurements identify a concrete need.
