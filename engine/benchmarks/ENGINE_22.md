# Renderer 2.2 · Engine development proposal

See the [2.2 engine worklist](WORKLIST_22.md) for implementation order, dependencies and acceptance checks. This document records the design and baseline findings. [Renderer 2.1](RENDERER_21.md) is the comparison point. This wave is independent of game production. Keep game conversion, art, menus and gameplay out of scope. Integrate through engine APIs, the OpenPBR Study, Terrain Lab and reproducible test scenes.

## First milestone · world updates, visibility and rendering

[World](../src/assets/world.str) already owns entities, parent links, cameras, light and mesh components, transform propagation, bounds and prefabs. [Scene I/O](../src/assets/sceneio.str) persists them. [GPU storage](../src/gpu/world.str) caches submitted instance pages. The missing link is a versioned view of changes between these systems. Retain the immediate submission path for small scenes, tools and as a reference.

### Reproduced starting conditions

These are isolated CPU probes from the local release compiler. Each timing is the mean of 40 updates after warm-up, repeated three times. The benchmark used 100,000 independent roots with no meshes or draw calls. Exclude these figures from the GPU study.

| Probe | Current result | Acceptance test |
|---|---|---|
| Spawn A, clear the world, spawn B | A compares equal to B and passes alive | All pre-clear handles are rejected, including previously recycled slots |
| Update a three-node chain, set the middle mesh, move the root to x=8, update | Root and middle reach 8. Leaf stays at 0 | Leaf reaches 8 in either mutation order. Bounds match a full rebuild |
| Hide a mesh after building the spatial index | Bounds-only refit keeps one item. Rebuild returns zero | The scene synchronizer detects membership changes before querying. A bounds refit remains valid for movement alone |
| No changes | 2.410, 2.473, 2.576 ms per update | Zero slot scans, recomputations and allocations after warm-up |
| Move one root each update | 2.422, 2.420, 2.471 ms per update | Work follows affected branches. No full traversal or full render upload |

1. Add regression cases before changing behavior. Compare randomized mutation batches against a simple full recomputation. Include reparenting, subtree destruction, reused slots, edits before first update, nonuniform scales and scene reload.
2. Separate local transform, inherited transform, mesh bounds, membership and appearance changes. A dirty mesh alone cannot imply the entire subtree is dirty. Coalesce dirty roots and process ancestors before children. Track visited nodes independently of recomputed matrices.
3. Publish a bounded change history with independent consumer revisions. Allow a full resync after a missed revision, reload or device replacement. Keep GPU handles out of serialized data. Preserve headless physics and direct asset use.
4. Reuse the [existing 3D BVH](../src/physics/spatial.str) by factoring shared operations into a lower layer compatible with [engine import rules](../../tools/src/layer_checks.str). Keep current physics entry points. Refit changed leaves and parents, rebuild on membership changes at first, measure degradation and compare against brute-force queries. Validate generations for asynchronous results.
5. Extract once per scene update into retained mesh, material, light and bounds records. Build separate visible lists for camera, shadow, reflection and probe views. An offscreen object can still cast a visible shadow. Keep stable entity and part identities independent of draw order, LOD and device-local handles.
6. Add independent view state for current and previous cameras, jitter, exposure, histories, viewport, exclusions and resolution. A probe update cannot advance the main camera history. Cut only the affected view after failure, resize or camera change. Bound memory and prevent recursive captures.

### Performance decision

Benchmark 100, 10K and 100K objects with zero, one, 1%, 10% and all transforms changed. Vary visible fraction, tree depth, insertion order and number of views. Include the alternating-map and moving colored cases from 2.1. Compare direct submission, CPU packing and resident instance buffers addressed through compact visible indices. Prototype indirect draws only where command recording still dominates. Keep CPU preparation, copied bytes, GPU time and queued p50/p95/p99 together. The colored case previously went from 8.848 to 9.698 ms queued despite a GPU gain.

## Shared maturity work

| Area | Engineering work | Required evidence |
|---|---|---|
| Frame plan | Explicit per-view imports, depth and HDR access, scratch lifetime, transparent composition, pass timestamps and memory accounting | Reject missing producers, history aliasing and accidental feedback. Disabled effects allocate no large per-view targets |
| Shadows | Diagnose depth ties separately from shadow acne. Improve cascade fitting, transitions, bias, receiver cost, prioritization and cache reuse | Moving grazing-light sequence, contact and detachment checks, swept caster versus forced redraw, projection budget pressure |
| AA and motion | Better history clipping, reactive masks, sky rotation, water deformation, thin geometry and specular stability | Orbit, pan, object reveal, abrupt cut, scale switch and alternating cameras. Compare velocity, depth, rejection and image sequences |
| Materials and lights | Material overrides, filtered normal variance, layered roughness, probe response, emitter units and cluster pruning | Linear HDR and furnace checks, mirrored and coated specimens, 1/3/16/128 lights, invisible lights and overlapping volumes |
| Throughput | Separate source shader bandwidth, PCF and light evaluation costs. Profile horizon and reconstruction independently. Trace present stalls and frame pacing | Hold the original 1080p study fixed. Pursue 3 ms from 3.897 ms without reducing quality. Revisit outstanding [warnings](r21/warnings.json) |
| Resource lifetime | Bound history, local probe, particle and transient pools. Handle replacements and streaming under pressure | Repeated view creation, resize, trim, failed upload, device restart and endurance runs |

## Six feature tracks

The first column is the order in which to establish working paths. Each feature gets capability negotiation, explicit quality controls, a fallback, independent timings and diagnostic views. Advanced modes require measured benefit before becoming defaults.

| Track | First integrated result | Deeper work and proof |
|---|---|---|
| 1. Atmosphere and weather | Shared sun, sky radiance, height fog, aerial perspective and wind for geometry and probes | Scattering lookup tables, cloud shadow caching, transitions and optional reprojected volumetrics. Verify world anchoring on a full orbit |
| 2. Reflections and IBL | GPU-filtered HDR environments, diffuse irradiance, specular BRDF lookup and budgeted local probes | Hierarchical SSR with confidence and probe fallback, optional planar views, roughness and clearcoat tests. Avoid per-frame CPU readback |
| 3. Ocean and interaction | Shared wave parameters, displaced LOD surface, analytic normals and CPU height queries | Invert horizontal displacement for world-coordinate queries. Test CPU/GPU agreement, shorelines, wakes, foam, absorption and reflection transitions |
| 4. Transparency and transmission | Sorted premultiplied and additive draws with depth testing and opaque scene sampling | Thin OpenPBR glass, Fresnel, tint, thickness, bounded refraction, optional weighted blending. Test overlapping layers, occlusion, foreground leaks and temporal response |
| 5. Particles and ribbons | Seeded CPU reference, bounded emitters, billboards, soft intersections, trails and mesh particles | GPU simulation and compaction, wind and collisions, spawn pressure and graceful LOD. Measure fill rate separately from simulation |
| 6. HDR finishing | Consistent scene-linear colour, fixed exposure reference, histogram adaptation, bloom and grading | Per-view volume blending, LUTs, optional cinematic effects. Validate highlight roll-off, adaptation after cuts and unchanged UI pixels |

Establish scene-linear units, fixed exposure, depth access and composition order early. Reflections and water share the opaque HDR and depth inputs. Transparency and particles share the blending, soft-depth and temporal response paths. Keep the main display transform and HUD independent of secondary views.

## Integration and exit criteria

- **Scene stress test** — controlled static and dynamic populations, nested prefabs, material swaps, deletion, camera switches, independent shadow lists and a second view. Compare extracted results to direct submission.
- **OpenPBR Study** — interior and exterior lighting, moving probes, coated and glass specimens, HDR readbacks and material reference comparisons.
- **Terrain Lab** — horizon-scale movement, air and water, shoreline transitions, weather, streaming and camera-speed stress.
- **Effects test** — isolated transparency, ribbons, extreme overdraw and exposure changes. Include a deterministic combined scene with a native presented route and overlays.
- Preserve the [67-workload baseline](r21/results.json). Keep new feature costs separate from equivalent-quality improvements. Run paired timings outside validation, inspect tails, record real hardware coverage and keep image, depth, velocity and history checks. A faster GPU pass with a slower queued frame is a tradeoff.
- Integration is complete when a second engine client can use a feature through public settings and scene data, with no shader flags or resource lifetime machinery duplicated in application code. Keep specialized expensive paths selectable.
