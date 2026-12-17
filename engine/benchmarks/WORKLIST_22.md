# Strata3D 2.2 engine worklist

**Engine pass complete.** [Client guide](ENGINE_22_GUIDE.md) · [Implementation record and measurements](R22_RESULTS.md). The initial three failures have permanent reproductions. [Final checks](r22/verification.txt) · [Paired results](r22/paired.json) · [Capture comparison](R22_RESULTS.md#outdoor-integration-and-capture-comparisons) · [Limits and readiness](R22_RESULTS.md#readiness). The [design notes](ENGINE_22.md) contain the original probes. [Renderer 2.1](RENDERER_21.md) remains the comparison build.

**Scope.** Ship one modular `kit.strata3d`. Build and integrate through engine tools and examples. Skytrail, other game migrations, game art, menus and gameplay are deferred. Keep the existing immediate renderer available as a reference and for small tools.

| Order | Work | What it unlocks |
|---|---|---|
| A–C | Identity, incremental updates and spatial queries | Reliable changes and visibility without a full world walk |
| D–H | Retained rendering, views, submission and resources | Multiple consumers of one scene with measured CPU and GPU cost |
| M1–M5 | Renderer maturity | Shared frame, shadow, temporal, material and lighting behavior |
| R1–R6 | Six feature tracks | Environment, reflections, water, transparency, effects and HDR |
| I1–I4 | Integration fixtures | Reproducible workloads developed alongside each track |
| Q1–Q4 | Modularity, performance and release checks | Evidence for default choices and remaining limits |

A check marks an implemented and tested deliverable or a measured decision on an experiment. The original study missed the 3.0 ms GPU target. [Performance details](R22_RESULTS.md#cost-of-the-existing-renderer) and [release checks](R22_RESULTS.md#final-trials-and-release-checks) record the misses. Expensive modes remain opt-in. Game adoption is a separate decision.

## Architecture and scalability

### A · Entity lifetime and hierarchy correctness

- [x] **A1** Add failing regressions in [engine checks](../../tools/src/checks.str). Spawn, clear and reuse a slot. Change a middle mesh and move its parent before updating a three-node chain. Hide a mesh and compare spatial membership after synchronization with a clean rebuild. Record the unchanged and one-moving-root CPU baselines.
- [x] **A2** Fix [world identity](../src/assets/world.str) across clear, reuse, subtree destruction and reload. Reject stale entities before touching slots. Exercise previously recycled slots and generation exhaustion. Preserve [scene file](../src/assets/sceneio.str) compatibility.
- [x] **A3** Separate mesh-bound dirtiness from inherited transform changes. Verify the leaf reaches x=8 in both edit orders. Compare matrices and bounds with a full recomputation after seeded batches of edits, reparenting, mirrored scales, prefab creation and deletion.
- [x] **A4** Define the spatial synchronization entry point. Rebuild on membership change initially and reserve bounds-only refits for movement. Compare hide, show, deactivate, parent visibility and recycled-slot behavior against brute force.

### B · Incremental changes · after A

- [x] **B1** Queue dirty roots, coalesce overlapping subtrees and resolve parent before child. Track visits separately from matrix and bound updates. An idle update visits zero slots and allocates nothing after warm-up.
- [x] **B2** Publish bounded changes for identity, transform, visibility, mesh, material, camera and light edits. Give each consumer its own revision. Test slow readers, overflow, reload and full resynchronization.
- [x] **B3** Measure flat, deep and wide hierarchies with 100, 10K and 100K entities. Change zero, one, 1%, 10% and 100% per update. Report touched nodes, allocations and p50/p95/p99. Keep a dense fallback if it wins.

### C · Spatial acceleration · after A4 and B

- [x] **C1** Factor shared 3D bounds and query operations from [physics spatial](../src/physics/spatial.str) into an engine layer usable by physics and rendering. Preserve existing imports and headless operation.
- [x] **C2** Refit affected leaves and ancestors. Separate static and dynamic populations where measured. Choose a rebuild policy using query degradation and rebuild cost. Compare ray, frustum, picking and LOD results against brute force.
- [x] **C3** Exercise concurrent queries against stable snapshots. Reject stale generations on result delivery. Test despawn, reparenting, streaming and camera cuts while jobs are outstanding.

### D · Retained scene extraction · after B and C

- [x] **D1** Connect existing world components and prefabs to [GPU storage](../src/gpu/world.str). Extract changed transforms, mesh parts, material overrides, lights, cameras and bounds once per scene update. Keep GPU handles out of serialized assets.
- [x] **D2** Give each renderable a stable entity and part identity across ordering, visibility, LOD and device replacement. Maintain camera, shadow and reflection visibility independently. Verify an off-camera caster can shadow a visible receiver.
- [x] **D3** Compare direct and retained submissions in I1. Require parity in colour, linear HDR, alpha, depth, velocity and rejection. Require zero unchanged instance and material uploads once each in-flight buffer is warm.

### E · Persistent GPU instances · after D

- [x] **E1** Retain instance, normal and previous-pose rows on the GPU. Upload changed ranges under reader fences and pass compact visible indices per view. Preserve source identity, picking, winding, cutouts, depth ties and ordering barriers.
- [x] **E2** Compare direct, CPU-packed and indexed paths on contiguous, alternating-map, moving-subset and shuffled coloured cases. Track copied bytes, CPU preparation, recording, GPU and queued time together. Reproduce the 2.1 coloured-case regression of 8.848 → 9.698 ms queued before choosing a default.

### F · Independent views · after D

- [x] **F1** Assign each view a lifetime, current and previous camera, viewport, jitter, exposure, history, layers, exclusions and resolution. Share immutable scene data. Bound view memory and prevent recursive capture.
- [x] **F2** Alternate two cameras, a probe and a reflected view. Resize, skip, fail and destroy one view. Verify unrelated histories and exposure stay intact and only successful submissions advance state. Export timings by view ID.

### G · GPU-driven submission experiment · after E and F

- [x] **G1** Profile remaining work before prototyping compute culling, visible-index compaction and indirect draws. Compare with serial and jobs-based CPU paths across scene size, visible fraction, overdraw and view count.
- [x] **G2** Check conservative visibility on fast movement and disocclusion, command limits, synchronization and capability fallback. Enable a path by default only where end-to-end timings and output comparisons support it.

### H · Streaming and resource lifetime · alongside D–G

- [x] **H1** Budget mesh, texture, target, history, probe and particle memory separately. Show active, cached, in-flight, retired and peak bytes. Add pressure hysteresis, explicit trim and per-frame upload budgets.
- [x] **H2** Use the existing jobs kit for measured CPU preparation and pipeline warm-up. Keep GPU publication transactional. Test cancellation, failed upload, eviction with live readers, stale handles and device recreation.
- [x] **H3** Cycle views, quality levels, streaming, resize, minimize/restore and backend changes under pressure. Require bounded memory after draining and no routine global idle for streaming.

## Renderer maturity

[Frame, material and lighting evidence](R22_RESULTS.md#frame-order-light-transport-and-stability) · [Quality measurements](r22/maturity.json)

- [x] **M1 · Frame plan and backend.** Separate view state, recording, submission, pipelines and retirement along existing module boundaries. Declare per-view imports, formats, samples, HDR/depth access, transitions, ownership, scratch lifetime and composition order. Reject missing producers and read/write feedback. Profile every new pass. Disabled effects must avoid dedicated large targets.
- [x] **M2 · Shadows and depth.** Isolate coplanar geometry, projection precision, receiver bias and temporal shimmer with separate fixtures. Improve cascade fitting, texel stability, splits, blending, distance fade and slope/normal bias. Compare static/dynamic caching, atlas-area budgets and per-light scheduling. Evaluate PCSS and contact shadows separately. Compare partial and forced redraws under motion and atlas pressure.
- [x] **M3 · Temporal stability.** Add variance clipping, velocity dilation, reactive masks, better disocclusion and specular filtering. Supply sky, water and transparent motion or explicit rejection. Evaluate temporal upsampling and sharpening against native resolution. Capture orbits, cuts, thin wires, scale changes and alternating views.
- [x] **M4 · OpenPBR and materials.** Reuse canonical kit evaluation. Add shared material definitions, inherited instance overrides, detail and layer mapping, packed channels, normal variance and roughness filtering. Review multiple scattering and energy compensation. Extend furnace, grazing, mirrored, layered and linear HDR comparisons. Report raster approximations explicitly.
- [x] **M5 · Lights.** Define radiometric and artistic controls and consistent emissive exposure. Improve cluster pruning. Evaluate rectangular area lights with LTC, cookies, IES profiles and optional light shafts. Measure 1, 3, 16 and 128 lights, including overlapping and noncontributing lights. Verify capability fallbacks.

## Six feature tracks

[Outdoor fixtures](R22_RESULTS.md#outdoor-integration-and-capture-comparisons) · [Effects and GPU comparisons](R22_RESULTS.md#combined-effects) · [Final costs](r22/effects-final.csv)

Keep CPU simulation, authoring and queries usable without a window or Vulkan. Put environment, water, effects and rendering colour functionality inside Strata3D. Keep device resources and shader selection in the renderer. Preserve existing public imports, including [gameplay effects](../src/play/effects.str). Module names below indicate intended ownership.

For each track provide requested and effective settings, fallback reasons, diagnostics, pass timings, memory counters, an off switch and a public example. Use a second client to verify reuse. Keep expensive modes selectable.

### R1 · Atmosphere and weather · depends on M1, M5 lighting units

- [x] **R1a** Build `environment` state for sun, wind, time, weather transitions and artistic overrides. Share sky radiance with lighting and reflection consumers. Implement scattering LUTs, height fog and aerial perspective.
- [x] **R1b** Add world-anchored cloud layers, footprint filtering and cached cloud shadows. Evaluate reduced-resolution volumetrics with reprojection. Test full camera rotation, dawn-to-night transitions, wind changes and shadow update cadence in I3.

### R2 · Reflections and image-based lighting · depends on F2, M1 and R1a

- [x] **R2a** Extend [probe capture](../src/render/capture.str) with GPU HDR filtering, diffuse irradiance, GGX prefiltering and BRDF integration. Add local influence volumes, box projection and time-sliced refresh. Avoid synchronous readback in live capture.
- [x] **R2b** Implement hierarchical screen-space reflection traversal, confidence, roughness, thickness, temporal filtering and probe fallback. Add optional planar views with exclusion masks and update budgets. Verify seams, offscreen hits, coat response and history isolation in I2 and I3.

### R3 · Ocean and interaction · depends on R1a, R2a and shared depth

- [x] **R3a** Implement `water` wave parameters, displacement, analytic normals, continuous surface LOD and CPU height/normal queries. Invert horizontal displacement for world-coordinate sampling. Compare CPU and GPU values at fixed times, crests and LOD seams.
- [x] **R3b** Integrate absorption, depth tint, refraction rejection, reflections, sun glints, shoreline and crest foam, underwater transitions, wakes and ripples. Expose disturbance events and a headless buoyancy example. Check shore intersections, camera crossings and motion history in I3.

### R4 · Transparency and transmission · depends on M1, M3 and M4

- [x] **R4a** Define transparent ordering and depth policy, premultiplied, additive and multiplicative modes, soft intersections and immutable opaque scene inputs. Compare sorted rendering with optional weighted blended OIT on overlapping layers.
- [x] **R4b** Extend the OpenPBR raster adapter with thin glass, Fresnel, IOR, thickness, tint, absorption and bounded rough refraction. Test foreground leaks, nested overlaps, highlights and temporal rejection in I2 and I4. Keep unsupported volumetric cases explicit.

### R5 · Particles and ribbons · depends on R4a and H

- [x] **R5a** Build a seeded CPU reference in `effects` with pooled emitters, burst and continuous spawning, curves, local/world space, wind, forces, collisions, bounds and LOD budgets. Verify deterministic replay and overflow behavior.
- [x] **R5b** Add billboard, flipbook, mesh, ribbon, trail, distortion and soft-particle rendering. Compare GPU simulation and compaction against the CPU reference. Measure simulation, upload and overdraw separately. Test wake and splash events in I3 and stress in I4.

### R6 · HDR finishing and colour · begins with M1, completes after R4a and R5b

- [x] **R6a** Establish scene-linear colour, fixed exposure and a reference display transform early. Add histogram metering, adaptation limits, camera cuts and per-view exposure. Keep CPU colour math in the engine and reuse existing kit operations.
- [x] **R6b** Implement progressive HDR bloom, tone mapping, grading controls, 3D LUTs and blended volumes. Evaluate optional lens effects, motion blur and depth of field separately. Verify highlights, adaptation and unchanged HUD pixels under scale, exposure and bloom changes.

## Integration fixtures

- [x] **I1 · Scene stress test, starting at A.** Grow the CPU probes into retained versus immediate comparisons. Include nested prefabs, deletion, fast visibility changes, two cameras, shadow casters and pressure. Keep seeds and camera routes fixed.
- [x] **I2 · [OpenPBR Study](../../examples/openpbr/src/openpbr_study.str).** Add interior and exterior rigs, moving probes, material variations, coated and glass specimens, lighting and HDR readback. Preserve the original study unchanged as a selectable workload.
- [x] **I3 · [Terrain Lab](../../tools/src/terrain_lab.str).** Exercise streamed terrain, altitude changes, horizon views, shoreline, weather, cloud shadows, water interaction and high-speed travel. Capture transitions and stable views separately.
- [x] **I4 · Effects Lab.** Create an engine example with controlled particle density and overdraw, transparency ordering, ribbons, exposure transitions and native presentation. Include a combined environment, water, glass and effects route with overlays. Drive it through public APIs and shared settings.

## Quality and release checks

### Q1 · Single-kit modularity · start before adding modules

- [x] **Q1a** Extend [layer checks](../../tools/src/layer_checks.str) as each layer lands. Keep simulation and queries independent of GPU, window and UI initialization. Compile and run a headless client for each CPU subsystem. Keep source compatibility checks for existing public entry points.
- [x] **Q1b** Establish cold, warm and one-file incremental build baselines for a minimal import, a headless scene and the full lab. Record compiler version, flags, cache state, elapsed time, peak compiler memory, binary size and linked shader payload. Repeat after changing a leaf module and a shared type. Report any unexpected rebuilds or retention with a minimal reproducer.

### Q2 · Performance targets

Treat these as targets to measure. Report misses, machine details and distributions. Use the same release settings, device and workload for each comparison.

| Workload | Target or decision |
|---|---|
| 100K unchanged roots, warm | <0.05 ms median CPU, zero slot walks |
| 100K roots, 1% moving | <0.5 ms median CPU for transform updates |
| Stable retained scene | Zero unchanged instance and material bytes uploaded after warm-up, zero routine renderer heap allocations |
| Original 1080p study on GTX 1070 | Pursue 3.0 ms GPU from 3.897 ms paired. Aim for 1.35 ms surface, 0.85 ms horizon and 0.80 ms remaining |
| New feature costs | Measure off, normal and high modes separately at fixed resolution. Report incremental GPU, CPU, memory and quality changes |
| Presentation | Record queued p50/p95/p99, acquire, waits, submit, present and pacing separately from readback and validation |

- [x] **Q2a** Profile surface bandwidth, texture reads, lobe evaluation, PCF and lighting, then hierarchy, horizon and reconstruction. Distinguish hardware-counter findings from estimates based on changing workloads. Keep full PCF, GI, sample counts and resolution in the comparison.
- [x] **Q2b** Revisit the [2.1 warnings](r21/warnings.json), especially 10M flat GPU p95, CPU recording, queued tails and shader growth. Measure worker thresholds, preparation stalls and pipeline warm-up. Keep regressions visible even when medians improve.

### Q3 · Verification

- [x] **Q3a** Preserve the [67-workload reference](r21/results.json) and [paired measurements](r21/paired.json). Add new trials separately. Run [paired timings](../../renderer-paired.ps1) apart from validation and [verify frame IDs](../../renderer-frames.ps1). Preserve raw samples locally and publish compact results with device, compiler, settings and shader identity.
- [x] **Q3b** Run engine and layer tests, OpenPBR tests on both compiler backends, [shader ABI checks](../../renderer-abi.ps1), [buffer comparisons](../../renderer-regress.ps1) and [moving sequences](../../renderer-sequence.ps1). Record maximum and mean errors, alpha, depth, velocity, disocclusion and HDR. Explain intended visual changes before adopting new references.
- [x] **Q3c** Run Vulkan synchronization validation, reduced capabilities, failure injection, cold/warm caches and two 4,096-frame soak cycles. Record physical devices separately from simulated fallback coverage. Add an engine-only verification entry point so these checks can run without game changes.

### Q4 · Close the wave

- [x] **Q4a** Confirm each feature works in two clients through public scene data and settings. Keep shader flags, descriptor management and resource retirement in the engine. Document module ownership, headless usage, defaults, capability limits and migration notes.
- [x] **Q4b** Link the final report, measurements and capture comparisons here. List unresolved regressions, unsupported cases and experiments kept off by default. Decide readiness for a later game integration wave separately.
