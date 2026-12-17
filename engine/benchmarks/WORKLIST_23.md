# Strata3D 2.3 · Rendering a populated world

[Engineering record and measurements](R23_RESULTS.md) · [Evidence by ID](R23_RESULTS.md#q5--adoption-and-evidence-index) · [Migration guide](MIGRATION_23.md) · [Original failures](PREFLIGHT_23.md)

Checked items have an implementation or an experimental decision with recorded evidence. The 3 ms Study and 16.67 ms Observatory p95 targets remain open. Forward and outdoor effects regressed. See [timing results](R23_RESULTS.md#q2--performance) before choosing settings. Skytrail and audio remain separate.

[2.2 results](R22_RESULTS.md) · [Client guide](ENGINE_22_GUIDE.md) · [Prior worklist](WORKLIST_22.md) · [2.2 raw summaries](r22/)

## What should work together

**Skytrail remains the primary game target.** Use the Coastal Observatory to test interactions across rendering systems while the audio work proceeds separately. Plan one coordinated Skytrail integration pass once rendering, audio and the other game dependencies are ready together. The Observatory can run silently. Its completion alone does not trigger game edits.

Load a coastal district with painted materials, distant buildings, moving machinery and wind-driven vegetation. Fly from a bright shoreline into a dim instrument hall. Close a door, switch on a luminaire, look away from the source, then return outside. Stream geometry and textures throughout. Render the same scene from a second camera and a reflection. Demonstrate that indirect light, shadows, motion, visibility, object identity and budgets survive the trip.

Retain one modular `kit.strata3d` and the immediate reference renderer. Upgrade existing Strata kits for portable contracts and algorithms. Keep renderer policy, authored scenes, GPU objects and shaders in Strata3D. Preserve CPU-only consumers. No Skytrail or other game edits, game migration, new standalone engine kits, automatic publishing or replacement of 2.2 evidence.

| Order | Deliverable | Must pass before expanding |
|---|---|---|
| A | Regressions, source inventory, measurements, Observatory blockout | Four failing cases preserved, reference binaries and inputs recorded |
| B | M1 integration, M2 profiling, M6 settings and diagnostics foundation | A textured scene feeds independent views, accepts pose data and survives failed publication |
| C | R1 visibility and R2 streaming | A moving camera through streamed, shadowed, textured districts with correct occlusion |
| D | R3 animation and R4 vegetation | Moving objects and foliage agree across colour, motion, shadow and capture passes |
| E | M3 materials and lighting, M4 shadow and reflection capacity | Measured direct light and capture inputs for indirect and volumetric work |
| F | R5 world-space diffuse lighting and R6 volumetrics | Off-screen bounce, indoor transitions and atmospheric depth in motion |
| G | M5 temporal reconstruction and M6 final controls | Independent stable histories, usable diagnostics and scalable presets |
| H | Integration, optimization, endurance and decision | Reproducible results and documented adoption per feature |

Start CPU kit fixes, independent references and fixtures as soon as their inputs are specified. Begin temporal and performance tests in B and repeat through H. The phase order describes integration dependencies.

## Ownership across repositories

Paths beginning `kit/` or `tests/` below are relative to the Strata checkout selected by `STRATA_HOME`. Other paths and links are in Strata3D. For each kit change include a public contract, standalone example or test, both-backend regression coverage, compatibility notes and an engine consumer. No graphics handles, engine imports or app lifecycle requirements in CPU kits.

| Existing Strata owner | Reuse and proposed upgrades | Strata3D consumer |
|---|---|---|
| `kit.anim` | Use clip, rig, player, blend, IK, root motion, skin, interchange and bake. Fix glTF defaults and bounds. Add checked deformation inputs and palette export tests | [glTF](../src/assets/gltf.str), assets, play, render and GPU deformation |
| `kit.texture` | Reuse recipes, four-plane bakes, variance mips, BC3, paint and tickets. Add semantic compression, validated per-mip storage and cancellable runtime baking | [Texture assets](../src/assets/texasset.str), [upload bridge](../src/render/texture_upload.str), residency and material stacks |
| `kit.media`, `kit.compress`, `kit.data` | Decode source images and RGBE, use existing lossless codecs and metadata where suitable. Keep GPU format selection outside | Offline cooker and portable scene manifests |
| `kit.procgen`, `kit.random` | Reuse noise, sampling, weighted tables and hierarchical keys. Extend with deterministic bounded cell sampling and periodic volume fields | Terrain ecology, cloud fields and deterministic route seeds |
| `kit.openpbr` | Keep the canonical surface, BSDF, sampling, slab, medium and diffusion references here. Extend independent comparisons and measured energy tables | [Raster adapter](../src/materials/openpbr_adapter.str), shaders, foliage, fog and lighting fixtures |
| `kit.jobs` | Use existing High/Mid/Low runtime, scope, delivery, quotas and cancellation. Extend only for measured missing behavior | Terrain executor, visibility, animation, asset preparation and probe updates |
| `kit.vk` | Check existing generated API, loader and dispatch before adding bindings. BC formats, descriptor indexing, indirect count and memory-budget declarations already exist | [Device dispatch](../src/gpu/vkprocs.str), capability checks, pipelines, submissions and counters |
| `kit.math`, `kit.ds`, `kit.physics`, `kit.nav`, `kit.camera` | Reuse transforms, spatial utilities, contact and clearance queries. Keep animation intent and render interpolation separate | Bounds, character and platform test, showcase navigation and camera routes |
| `kit.ui`, `kit.text`, `kit.vector`, `kit.input`, `kit.window` | Reuse draw lists, virtual rows, labels, glyphs, icons, event routing and host lifecycle. Add missing generic controls only with an independent test | [Engine UI](../src/ui/), profiler, graphics panel and showcase |

### A · Preserve failures and establish the reference

For A1–A4, add tests first. Run A5–A6 before applying the production fixes. Archive captures and logs outside the baseline input tree. Then rerun the affected suites before starting B.

- [x] **A1 · Engine.** Promote the [water-only failure](PREFLIGHT_23.md#a1--retained-water-only-submission) into [Scene Lab](../../tools/src/scene_lab.str). Test every sky/water transition on immediate and retained paths. Bind reserved motion IDs by meaning. Require matching auxiliary buffers and no history inheritance across roles.
- [x] **A2 · Engine.** Preserve the [outer upload cancellation](PREFLIGHT_23.md#a2--cancelled-upload-recorded-as-resident) before fixing publication. Resolve nested success and failure, stale-slot reuse, refusal, eviction and device change. Retry with no world edit must submit the intended geometry exactly once.
- [x] **A3 · Strata.** Add the [missing inverse bind](PREFLIGHT_23.md#a3--missing-gltf-inverse-bind) to `tests/anim_interchange.str`. Fix the decoded file contract, retain authored rest-pose derivation and document any compatibility impact. Repeat through an actual GLB in R3.
- [x] **A4 · Strata.** Add the [sheared morph](PREFLIGHT_23.md#a4--morph-bound-misses-a-sheared-vertex) to `tests/anim_skin.str`. Prove the revised bound encloses sampled deformations. Test singular, mirrored, blended and between-sample motion separately. Disable rejection when no safe bound is available.
- [x] **A5 · Both trees.** Before production edits archive the failing runs, source manifest including untracked dependencies, compiler and shader digests, release binaries, driver, device and launch settings. Rebuild from a clean source-only directory pair with no old caches or generated binaries. Flag missing packaging inputs separately. Keep local work intact.
- [x] **A6 · Baselines.** Re-run [67 workloads](r22/results.json), [eight maturity cases](r22/maturity.json), [packets](r22/packets.csv), [sweep](r22/sweep.csv), [Effects](r22/effects-final.csv) and [transform probes](r22/visits.csv). Include the final 2.2 pose and sky fixes in the actual comparison binary. Preserve existing captures. Add mixed scenes with shadows, GI, probes, layers and water enabled simultaneously.
- [x] **A7 · First scene.** Establish the Observatory world origin, metre scale, named cells, stable object IDs, spawn, light units, fixed seeds, exposure chart, initial asset counts and deterministic route file. Build the blockout in a tool using public APIs. Establish the [bridge test](#first-combined-test) before expanding the site. Save reference views before replacing proxies.

### B · M1 · Make the retained scene the common input

- [x] **M1.1** Define persistent mesh, submesh, LOD chain, material, texture, decal, rig, instance and region identities. Keep transient handles out of scene files. Round-trip old scenes and new optional data. Specify how missing assets, stale generations and overrides resolve.
- [x] **M1.2** Replace the [library's linear lookup and map rejection](../src/render/scene.str) with indexed CPU bindings and a transactional device cache. Resolve stable texture references, OpenPBR stacks, procedural maps, paint, layered overrides, decals, cutouts and transparency. Reorder and evict resources while prior frames are in flight. Require immediate/retained colour, alpha, HDR, depth, motion and rejection parity.
- [x] **M1.3** Extract changed material and geometry pages once per update. Cache compatible draw runs and independent view lists. Reuse [spatial snapshots](../src/assets/spatial.str) for coarse selection and keep offscreen casters. Instrument slot walks, run rebuilds, dirty ranges and bytes copied. An unchanged world must not cause a full asset lookup or repack per view.
- [x] **M1.4** Separate device, view, capture, record, submission, pipeline, retirement and presentation responsibilities behind the existing facade. Split at tested lifetime boundaries. Preserve headless and immediate clients. Extend [layer checks](../../tools/src/layer_checks.str) to cover new ownership and prevent GPU imports in CPU simulation and asset modules.
- [x] **M1.5** Replace the [fixed 19-node graph assumptions](../src/gpu/framegraph.str) before new passes. Support distinct instances of a pass, typed buffer/image subresources, per-view imports, depth convention, validity, access, sample count, dimensions including 3D, transitions and last reader. Reject feedback, cycles, invalid use after alias and incomplete history. Test plans beyond the original mask and array sizes.
- [x] **M1.6** Compile shared geometry work, shadow lists, capture budgets, opaque inputs, indirect lighting, forward surfaces, atmosphere, transparent composition, temporal resolution, metering and HUD in a documented order. Explicitly define where animated water and glass sample opaque radiance and depth. No reads of an attachment being written. Advance histories only on successful submission.

### B · M2 · Attribute cost before changing the renderer

- [x] **M2.1** Record a pass trace for the original study and mixed scene. Inventory available Vulkan timestamps, pipeline statistics and hardware profilers. Capture GPU utilization, bandwidth, register pressure, occupancy, texture/cache behavior and stalls where supported. Mark unavailable counters. Keep instrumented runs separate from native timing.
- [x] **M2.2** Measure attachment bytes, load/store traffic estimates, overdraw, duplicate material evaluation, PCF taps, shader family use, descriptor churn and per-pass resolution. Separate CPU submit, acquisition, fence, present and pacing tails. Reproduce the 2.2 panel and edited-instance outliers with aligned frame IDs.
- [x] **M2.3** Test bounded shader families for unlit, scalar standard, mapped standard, simple coat, advanced, layered and masked surfaces. Keep a general fallback and separate ocean, sky, glass and volume specialists. Share deformation across passes. Measure the current generic fallback forced by outdoor/probe/filter states. Partition only compatible runs, leaving ties and transparent barriers ordered.
- [x] **M2.4** Compare existing Forward+ and hybrid against a compact opaque surface cache or a visibility reconstruction prototype on identical scenes. Price depth, auxiliary writes, resolve, MSAA, layered materials and extra GPU memory. Retain the simplest path that wins at equivalent quality. No architecture switch based on triangle throughput alone.
- [x] **M2.5** Profile [horizon gather](../../shaders/lighting/gather.glsl), depth preparation, bitmask visibility, indirect bounce, denoising and reconstruction independently. Compare raster, compute and tile reuse with the same radius, GI, samples and resolution. Validate against geometry with known visibility and the high-sample route. Use [XeGTAO](https://github.com/GameTechDev/XeGTAO) as a reference for AO experiments. Report quality-changing choices separately.
- [x] **M2.6** Measure shader code growth, startup compilation and first-use hitches. Bound the variant set, prewarm common combinations using the existing job runtime where useful and publish atomically. Record cold, warm, damaged and changed-device caches. Confirm rare variants can fall back without blocking a frame.

### C · R1 · GPU visibility, occlusion and hierarchical LOD

Requires M1 identity, frame resources and M2 counters. CPU extraction and [existing LOD chains](../src/mesh/lod.str) remain the reference.

- [x] **R1.1** Cook bounded mesh clusters with stable parent/child ranges, local bounds, material spans, conservative errors and optional normal cones. Preserve seams, paint indexing, masked coverage and picking. Disable unsafe cone tests for mirrored, two-sided and deforming geometry. Use ordinary indexed draws on GTX 1070.
- [x] **R1.2** Replace the single runtime proxy link with multi-level projected-error selection and hysteresis. Bake group proxies for static districts with child-to-parent mappings and material constraints. Never leave a missing parent and missing children in the same frame. Keep dynamic parts separate.
- [x] **R1.3** Build a conservative occlusion pyramid. [The lighting reduction](../../shaders/reduce.frag) selects nearest positive depth. Occlusion needs proof that the entire footprint is covered and nearer than the candidate. Preserve holes, farthest covered depth and conservative rounding under reverse Z, odd extents, MSAA and near-plane clipping. Test walls with one-pixel holes and thin fences.
- [x] **R1.4** Compare current-frame occluder prepass against a two-stage path that retests uncertain and previously hidden objects with current depth. Treat stale history as a hint. Test camera cuts, fast strafing, disappearing walls, animated occluders, teleports and changed FOV. Require zero false occlusion against a reference with culling disabled at fixed LOD.
- [x] **R1.5** Expand [compute compaction](../../shaders/compact.comp) beyond the single-workgroup-per-run design. Preserve stable ordering with count, prefix and scatter. Test 0, 1, 127, 128 and 129 runs, large runs and counts around 262,144 instances. Detect overflow before writing. Support bounded indirect commands and a portable fallback with no synchronous count read.
- [x] **R1.6** Remove scene-wide [submission exclusions](../src/gpu/vulkan.str) incrementally. First allow ordinary objects beside sky and water, then mapped and masked instances, shadows, GI, probes, skinned meshes and foliage. Give incompatible runs a local fallback. Export eligible, executed and fallback counts by reason for each view and pass.
- [x] **R1.7** Cull cameras, shadow frusta, cube faces and planar views independently. Never reuse main-view occlusion for a different viewpoint. Compare direct, CPU serial, jobs and GPU paths on the visibility matrix below. Include cost of building depth and issuing commands. Choose thresholds using total frame time.

### C · R2 · Streamed geometry, textures and materials

Requires A2 and M1 bindings. Follow the snapshot and two-phase publication model in [terrain execution](../src/terrain/terrain_exec.str).

- [x] **R2.1 · Strata** Extend `kit.texture` with versioned mip and slice tables, semantic metadata, checksums, byte ranges and bounded readers. Test truncation, overlapping spans, overflow, corrupted cache, 1×N, odd sizes and the last 1×1 level. Keep existing recipe, atlas and paint files readable.
- [x] **R2.2 · Strata** Keep BC3 colour support. Implement and independently decode BC4 masks and BC5 normals. Test normal angular error, roughness variance, cutout coverage, seams and linear versus sRGB. A baked normal's alpha carries anisotropy. Preserve this and other packed data through side channels or retain the original format. Evaluate BC7 colour and BC6H HDR cooking against lossless references and format support.
- [x] **R2.3 · Both** Add a deterministic cooker for meshes, LOD groups, material definitions, textures and animation dependencies. Store generator versions, source hashes, dimensions, colour roles and independently readable payloads. Reuse `kit.media` and the existing bakes. Move expensive encoding out of [live edits](../src/gpu/vulkan.str). Provide a raw fallback and checked rebuild on stale data.
- [x] **R2.4 · Both** Extend `kit.texture.stream` beyond pool-only whole-map tickets with runtime delivery, stable request identities, cancellation and aggregate scratch/output limits. Reuse `kit.jobs.runtime` quotas and owner pump. Charge in-flight bytes until release. Test disabled Low, one worker, duplicate requests, urgent promotion, cancellation during decode, late completion and shutdown.
- [x] **R2.5 · Engine** Rank requests by visible footprint, distance, projected error, view importance and motion. Keep a coarse tail and geometry fallback resident. Apply hysteresis and per-frame I/O, upload and publication budgets. Restrict sampling to valid mip ranges. Distinguish fewer bytes uploaded from actual device memory reclaimed and count transient double residency.
- [x] **R2.6 · Engine** Compare portable arrays and descriptor pages against optional indexed descriptors. Query device support and limits before enabling. Track fences for every consuming view, including captures. Test reloading a painted, layered material during eviction and switching devices with pending uploads.
- [x] **R2.7** Run cold flight, immediate reverse, stop, teleport, edit and revisit at several budgets. Record missing pixels, time to intended detail, request latency, redundant bytes, quality oscillation, CPU decode, GPU upload and high-water memory. No holes, stale handles, routine device-wide idle or growth after drain.

### D · R3 · Animation, skinning and deformation

Read Strata `kit/anim/ENGINE_HANDOFF.md` and `CONVENTIONS.md`. Follow the [glTF skin and animation specification](https://github.com/KhronosGroup/glTF/blob/main/specification/2.0/Specification.adoc#skins). Start after A3–A4. Build the CPU path while C proceeds.

- [x] **R3.1 · Strata** Check malformed channel and sampler counts, finite values, duplicate joints, target mapping, palette lengths, zero weights and excess influences. Define strict and explicitly lossy top-four policies. Test short deformation output, target-major stride, reflected tangent sign and near-singular normals. Keep old valid callers and `.sanim` compatibility.
- [x] **R3.2 · Engine** Extend the [static importer](../src/assets/gltf.str) with skins, helper nodes, joint/weight sets, morph position/normal/tangent data, bind matrices, clips, mesh and node weights. Decode validated offset/stride and normalized accessors, including sparse morph deltas. Feed decoded arrays into `kit.anim.interchange`. Preserve static import, reject unsupported forms precisely and avoid baking skinned transforms twice.
- [x] **R3.3** Build one asymmetric articulated fixture as glTF, GLB and cooked assets. Verify shuffled nodes, shared joints, multiple skins, nonidentity mesh transforms, STEP, LINEAR and CUBICSPLINE, morph animation, sockets and sample times. Round-trip clips with `kit.anim.bake` and report positional, angular and morph error.
- [x] **R3.4** Connect existing players, layers, masks, additive clips, blend trees, transitions, events, IK and root deltas to fixed-step simulation. Route requested displacement through the controller and use actual motion for presentation. Test a blocked step, moving platform, foot lock and attached lamp. Deliver events once even with multiple views or skipped rendering.
- [x] **R3.5** Implement palette upload and GPU deformation with morphs before skinning. Compare vertex and compute reuse across depth, colour, shadow, reflection and velocity. Use `kit.anim.skin` as CPU oracle. Validate positions, normal and tangent frames, mirrored handedness, weight quantization and current/previous palettes by readback.
- [x] **R3.6** Separate simulation pose from per-view last rendered pose. Reset on spawn, cuts, incompatible LODs and newly visible instances. Schedule distance-based update rates, pose sharing and palette reuse. Preserve conservative bounds, contacts and time-critical events. Measure 1, 32 and 256 rigs, including offscreen casters.
- [x] **R3.7** Ship a headless animation consumer, an interactive rig inspection fixture and live Observatory machinery. Exercise a rotating dish, flexible cable or sleeve, skeletal locomotion and a morphing component. Require real deformation in the passes used by the scene.

### D · R4 · Vegetation and procedural world detail

Build on [existing scatter](../src/terrain/terrain_world.str), [terrain generation](../src/terrain/terrain_gen.str), R1, R2 and the shared deformation interface from R3. Preserve the original terrain recipe and stable IDs.

- [x] **R4.1 · Strata** Extend `kit.procgen.sample` with bounded cell queries using `kit.random.key` for per-cell candidates and deterministic neighbour conflict resolution. Test negative coordinates, cell order, independent parallel chunks, halo widths, border ties, density changes and replay. Keep existing sequential Poisson sampling available.
- [x] **R4.2 · Engine** Compute biome masks from slope, height, rock, moisture, exposure, water and authored exclusions. Find actual hybrid SDF surfaces. Handle caves, overhangs, roads, foundations and freshly carved ground. Dirty only affected cells and their dependency halo. Preserve gameplay collision and navigation on cosmetic LOD changes.
- [x] **R4.3** Replace [box scatter proxies](../../tools/src/terrain_lab.str) with seeded blade clumps, branch hierarchies, leaf clusters, coastal shrubs, scree and debris. Author near, medium and distant silhouettes with variation in scale, orientation, colour and branching. Preserve a cheap debug proxy mode.
- [x] **R4.4** Drive deformation with weather wind, gust phase, root stiffness and a bounded interaction field for nearby movers. Use matching motion and caster geometry. Expand bounds for gusts. Verify motion under pause, replay, camera cuts, cell reloads and independent update rates.
- [x] **R4.5** Use M3 leaf transmission, two-sided normals, coverage-preserving mips and a measured cutout path. Compare geometry, cards, impostors and density thinning with distance. Check silhouette area, temporal noise, shadow density and overdraw across transitions.
- [x] **R4.6** Exercise streamed stands from ground level, fast road travel and aerial views in Terrain Lab and the Observatory. Test 10K, 100K and 1M candidate placements with actual visible counts, triangles, shadow cost and memory. A candidate count is not a rendered count.

### E · M3 · OpenPBR, emitters and light assignment

- [x] **M3.1 · Strata** Audit `kit/openpbr/COVERAGE.md` against current kit and engine behavior. Build independent reference grids for roughness, grazing, anisotropy, metal, coat, fuzz, film, thin and thick transmission, subsurface and tinted energy. Verify sample/PDF consistency, reciprocity where applicable, furnace response and integration convergence. Keep the full and real-time evaluators distinguishable.
- [x] **M3.2 · Both** Evaluate multiple-scattering compensation against the reference. Derive and version any lookup data with reproducible generation, domain and error reports. Test direct, environment and indirect energy together. No unconditional brightness boost. Carry normal variance through mip generation and measure roughness-aware specular filtering on moving highlights.
- [x] **M3.3 · Engine** Add thin-leaf backlighting, fabric response, thickness-aware transmission and a bounded subsurface approximation. Reuse `eval_slab_transport`, `single_scatter` and `diffusion_disk` references where appropriate. Test foreground rejection, nested overlaps, total internal reflection cases, opacity and layer energy. Document reflection and volume limits. Preserve explicit unsupported cases in the adapter.
- [x] **M3.4** Extend [emitter references](../src/core/emitters.str) to GPU rectangular area lighting with fitted LTC tables. Record table provenance, precision, roughness mapping, horizon clipping and comparison to area quadrature for diffuse and glossy receivers. Exercise near, grazing and partially hidden rectangles.
- [x] **M3.5** Add validated photometric profile import, angular normalization and GPU cookie/profile resources. Define supported IES revisions, units, symmetry and tilt handling. Report unsupported data. Test flux conservation, orientation, edge clipping and fallbacks. Keep parsing and sampling headless. Move generic helpers to a kit only with demonstrated reuse.
- [x] **M3.6** Measure the existing 128-light mask against a paged or compact light list. Track cluster overflow and dropped shadow projections separately. Sweep 1, 3, 16, 128 and over-capacity lights with spot, rectangle, distant, overlapping and noncontributing distributions. Compare with unclustered evaluation. Keep total light power and exposure consistent for visible, emissive and indirect paths.

### E · M4 · Shadows, reflections and ocean

- [x] **M4.1** Replace [eight fixed projections](../src/core/shadow.str) with configurable atlas allocation, persistent owner IDs, priorities, projected importance, multi-resolution tiles, guard bands and complete cube allocation. Replace associated shader packing limits. Test two suns, cascades, spotlights, moving point lights, deletion, starvation and pressure. Expose any unshadowed lights.
- [x] **M4.2** Compare static-depth reuse plus dynamic updates with dirty-tile and full redraws. Invalidate for animated/deformed casters, alpha edits, LOD, removals, changed sun and streaming. Require forced-redraw parity or documented filtered tolerance. Test cascade fit and fade, near precision, bias, contact shadows and softening separately with thin objects and movement.
- [x] **M4.3** Replace the single [live capture pair](../src/render/capture.str) with independently owned and scheduled local cubes and planar views. Test 16/64/128 cube faces and 128/256/512 planar extents, overlapping boxes, influence blending, parallax, exclusions, reflected winding, clipping, skipped faces and device replacement. Keep complete prior captures during changes. Bound refresh age, memory and GPU work.
- [x] **M4.4** Give SSR its own confidence, hit distance, roughness and history validity. Test disocclusion, near edges, thin obstacles, bright offscreen objects, box boundaries, coat response and moving water. Blend with compatible planar and probe radiance. Decouple depth hierarchy availability from the AO switch. Test SSR on with AO and GI off.
- [x] **M4.5** Revisit ocean intersections, analytic normals, horizontal inversion, far shimmer, underwater transition, reflection distortion, ripples, wake lifetime, shoreline foam and glints under moving shadows. Compare the GPU to CPU queries over time, including the camera-centred grid shift. Feed wake events into the existing particle system.
- [x] **M4.6** Revisit live GPU particle integration and compaction only after measuring simulation, spawning, curve evaluation, upload, sorting and overdraw. Compare multi-step lifetime, births, collisions, deaths, overflow and ordered output with the CPU route. Decide whether to adopt on end-to-end data and retain deterministic replay.

### F · R5 · World-space diffuse global illumination

Depends on stable scene revisions, M3 lighting units and M4 capture scheduling. Existing local specular probes and [screen-space gather](../../shaders/lighting/gather.glsl) remain independently selectable.

- [x] **R5.1** Establish fixtures with known albedo, a bright offscreen wall, a sealed dark room, open doorway, emissive strip, moving blocker and outdoor sky. Build a high-sample offline reference. Measure linear diffuse irradiance at fixed points and in images with exposure locked.
- [x] **R5.2** Define volume placement, directional irradiance representation, distance/visibility data, validity, relocation, classification and normal bias. Compare sampling representations for error and storage. Interpolate across cells and volume boundaries. Detect and reject probes inside geometry.
- [x] **R5.3** Ship a reproducible baked path with versioned lighting, geometry and material dependencies. Stream cells and preserve a defined sky or coarse fallback while pages load. Include a CPU query tool and debug views of placement, leakage, distance and age.
- [x] **R5.4** Implement a bounded live update path with raster captures. Compare against software ray queries over the engine BVH and SDF for compatible content. Record coverage, cost of dynamic acceleration updates, capture age, memory and convergence. Use [dynamic diffuse GI](https://morgan3d.github.io/articles/2019-04-01-ddgi/) as a design reference. Label baked, raster-updated and ray-updated paths accurately.
- [x] **R5.5** Add camera-following cascades, world-aligned scrolling, dirty-region prioritization and per-frame update quotas. Retain previous complete data. Address multiple cameras, invalidation on streamed edits, large sun changes, opening doors, teleport and unavailable cells. Prevent recursive recapture and unbounded radiance feedback.
- [x] **R5.6** Define an energy budget for world diffuse, screen-space local corrections, GTAO, specular occlusion, environment and direct lighting. Avoid counting the same bounce twice. Compare off, baked, live, screen-only and combined with constant sky and surface inputs. Plot offscreen persistence, leakage through a wall, transition time, steady noise and irradiance error. Test in the Study and Observatory.

### F · R6 · Volumetric atmosphere and light

Requires M1 3D resources, M3 lights and M4 shadow visibility. Allow independent operation with world GI disabled.

- [x] **R6.1** Define world units and separate scattering, extinction, absorption, emission and phase. Implement an analytic homogeneous-slab oracle. Check zero density, attenuation over distance, monotonic transmittance, anisotropy and the near/far boundaries. Compare compatible local media with the OpenPBR reference.
- [x] **R6.2** Build a camera-aligned 3D grid with controllable tile dimensions, depth distribution and range. Inject global height fog, local shaped volumes, procedural density and weather. Evaluate sun and selected local lights, cookies and shadowing. Integrate front to back. Compare quality and GPU cost across separate grid resolutions.
- [x] **R6.3** Add independent per-view reprojection using camera motion and density advection. Reject changed lights, invalid depth, moved volumes, cuts and outside-grid samples. Measure light trails, ghost duration and radiance error against current-frame high-resolution integration. Preserve the [2.2 rejected reconstruction](../../tools/src/reprojection_lab.str) as a comparison.
- [x] **R6.4** Define the path length for solid, sky, ocean, underwater, glass, billboard and additive contributions. Stop integration at the relevant surface. Prevent double fog with existing aerial perspective. Test sky rotation, sun shafts, flooded interiors, underwater crossings, particles and exposure extremes. Composite HUD after display conversion.
- [x] **R6.5 · Both** Add tileable 3D density and erosion fields to `kit.procgen` where existing noise lacks the required periodicity. Use weather coverage, altitude bands, wind and sun in a real volumetric cloud path. Measure cloud shadow updates, distant transitions, low sun, parallax and history seams. Retain the layered-cloud path for lower budgets.
- [x] **R6.6** Share sky illumination and weather state with probes and water without multiplying capture work by the full volume cost. Export density, integrated scattering, history rejection, shadow contribution and time per stage. Validate in Terrain Lab, Effects Lab and the Observatory.

### G · M5 · Temporal stability and reconstruction

- [x] **M5.1** Publish one motion convention for rigid, skinned, morphing, wind-driven, sky, water and transparent input. Include previous versus current jitter, display versus scene coordinates, depth, sign, validity and view identity. Test a stationary camera, camera-only motion, object-only motion, opposing motion and missed frames. Explicit rejection remains valid where correspondence is ambiguous.
- [x] **M5.2** Revisit motion dilation, variance clipping, high-frequency materials, emissive reactivity and masks for new detail, leaves, glass and particles. Compare stable native TAA with the current default using moving wires, tracked silhouettes, scrolling signs, reflection edges, foliage and grazing highlights.
- [x] **M5.3** Implement a display-resolution temporal reconstruction candidate with correct sample positions, history resampling, disocclusion, bounded sharpening and native-resolution overlays. Compare 50/67/75/100% inputs to native and supersampled references. Measure shimmer, trails, detail loss, convergence, edge overshoot, memory and total cost. Preserve native as a selectable reference.
- [x] **M5.4** Add opt-in dynamic resolution based on completed GPU samples with hysteresis, rate limits, a minimum hold period and a display-size budget. Ignore invalid timings, CPU stalls and hidden windows. Avoid reallocating every size step. Preserve unaffected histories and HUD scale. Test oscillating loads, resize, pause, cuts and alternating views.
- [x] **M5.5** Recheck downstream exposure adaptation, bloom, LUTs, motion blur and depth of field in separate sustained intervals. Avoid burying brief effects in whole-route medians. Verify native labels, text, icon edges and fixed HUD pixel values across all presets.

### G · M6 · Settings, budgets and observability

- [x] **M6.1** Extend [persistent settings](../src/core/settings.str) and [feature negotiation](../src/render/features.str) into one versioned public configuration with per-view overrides. Preserve existing APIs and load older files. Separate user quality, authored state and debug experiments. Report requested, supported, selected and actually executed modes, reason codes and costs. Test cross-feature combinations, unknown fields and unsupported settings.
- [x] **M6.2** Extend [budget accounting](../src/gpu/budget.str) to enforce admission for targets, histories, captures, GI, volume grids, palettes, particles and streaming. Distinguish requested payload, physical reservation, shared backing, active, cached, in-flight, retired and peak. Count shared resources once. Apply hysteresis, explicit trim and documented degradation. Test failure with the smallest working set and no free trim candidates.
- [x] **M6.3** Extend [FrameStats](../src/gpu/timing.str) with stable IDs for parent frame, submission, view and pass. Account for auxiliary capture and async work, worker waits, streaming, newly added passes, histories, fallbacks and bytes. Keep unavailable or pending timestamps distinct from zero. Preserve old CSV readers and export long traces beyond the 180-frame UI ring.
- [x] **M6.4** Add an engine diagnostics overlay with `kit.ui` draw lists and virtual rows, `kit.text` atlas/Slug, `kit.vector` icons and existing window/input routing. Include a timings graph, graph dependencies, residency, shader families, draw and triangle counts, culling, probes, cluster heatmaps, motion and history rejection views. Keep overlay overhead separately measurable. Show it in two clients.
- [x] **M6.5** Support presets, overrides, live preview, cancel/revert and save/load. Test tab focus, keyboard, mouse capture/release, high DPI, resize, device loss and software fallback. The host decides when to grab input. A headless run needs no UI or window initialization.

## H · Coastal Observatory and integration

Build a persistent integration scene using public engine calls. Add each area when it exercises a distinct interaction from the table below. Use compact connected spaces and a repeatable stress route. Expand the footprint only when needed to exercise distance, streaming or visibility. Keep the focused labs for diagnosis. Defer standalone presentation, bespoke menus, scoring, music and sound design.

### First combined test

Start at a painted service bridge over water with a moving lift, a sheltered opening, glass and a sightline to the trees. The same short route must work on foot and at speed. Move beneath the span, turn back into the sun, cross a streaming boundary and cut to a second camera. Keep the lift visible in the reflection when it leaves the main view.

| Phase | Add to this same crossing | Check before expanding |
|---|---|---|
| A–B | Fixed route, textured beams, two cameras, water-only and sky-plus-water views | Stable IDs and matching immediate and retained buffers, including after cancelled uploads |
| C | Occluding walls, repeated spans, material pages and LOD transitions | No missing geometry on reversal. Record actual acceleration path per draw and fallback reason |
| D | Deforming cable, moving lift, wind and leaves | Correct bounds, contact, shadow, reflection and velocity during movement |
| E–G | Glass, side lighting, indirect bounce, fog, spray and temporal reconstruction | Inspect offscreen lighting, disocclusion and history after cuts. Compare individual costs with the combined frame |

Finish one span to the intended close-up quality early. Use that span to set geometry, shading and memory expectations before multiplying it across the scene. Preserve the small route as a repeatable regression even after the rest of the site exists.

### Reuse and quality requirements

- **Keep the source editable.** Preserve versioned recipes, curves, material inputs, seeds and authored overrides. Generate meshes, LODs, atlases, compression and impostors as replaceable outputs. Changing the cook quality must never require rebuilding the scene layout by hand.
- **Keep performance choices separate from authoring.** Treat the GTX 1070 balanced preset as a measurement point. Allow higher tessellation, texture density, shading precision, capture resolution and draw distance independently. Expose effective limits and report fallback. Where hardware cannot run a higher setting in real time, validate the asset or view offline.
- **Separate assemblies from operations.** Keep the bridge, telescope, weather presets and placements in the example. Extend [splines and sweeps](../src/mesh/spline.str), [model assembly](../src/mesh/model.str), [surface extraction](../src/mesh/sdf.str) and existing Strata kits for general operations. Demonstrate a second use with different dimensions, materials and orientation before promoting a helper to a public API. A scene-specific solution can stay local.
- **Make detail replaceable.** Preserve attachment frames, units, pivots, material slots and logical object identities when increasing detail or substituting an authored mesh. Keep collision and navigation independent of visual LOD. For topology changes, remap paint where supported or explicitly invalidate incompatible data. Never silently reuse vertex indices.
- **Test quality above the target preset.** Rebuild the same span at balanced and higher detail from the same source. Compare close, middle and distant views, grazing light, orbit and fast travel. Inspect silhouettes, bevels, joins, scale, tangent seams, texture stretch, aliasing, repeated patterns and LOD pops. Record memory, draw counts and frame cost beside the images. An obvious defect in the high-detail source needs a fix before wider reuse.

### Route coverage

| Route | Composition and action | What to verify |
|---|---|---|
| 01 · Headland | Establish the dish silhouette above a cut cliff, surf below and a distant forest ridge. Orbit the lookout at dawn. | Parallax, weather anchoring, far LOD, sky and water reflections |
| 02 · Service road | Travel through windbreaks, a bridge, a rock cut and tunnel into the campus. Reverse on exit. | Streaming latency, occlusion holes, stable scatter, HLOD, exposure |
| 03 · Instrument hall | Walk past painted steel, worn concrete, glass and calibrated materials. Close a service door and switch on a lamp. | Offscreen bounce, leakage, area light, glass, contact shadows and fog |
| 04 · Antenna drive | Follow an articulated inspection rig across the rotating platform and watch the actuators move the dish. | Deformation, sockets, motion, contact, swept bounds and capture consistency |
| 05 · Harbour | Descend to a service dock, pass a wake and spray burst, cross the waterline and enter a sea cave. | Refraction, foam, particles, transparency, underwater extinction and temporal response |
| 06 · Storm flight | Climb above the site, change wind and cloud cover, cut to a second view, teleport inland, return at night. | View isolation, invalidation, probe age, memory recovery and worst-case pacing |

- [x] **H1 · Art and scale.** Establish a hierarchy of large landmarks, connected paths and fine detail. Give structures functional supports, doors, glazing, drainage, stairs, cables, fasteners and intentional wear. Shape the coast with hybrid SDF arches and ledges. Use a consistent palette, believable geometry thickness, occupation cues and wind response. Avoid coplanar overlays. Review contact sheets at close, middle and far distances.
- [x] **H2 · Control.** Support free flight, ground traversal, pause, step, route replay, time/weather control, graphics panel and overlay. Serialize seed, pose, simulation tick, quality, adaptation state and route events. Log streaming readiness rather than silently waiting in performance routes. Provide a settled deterministic comparison mode separately.
- [x] **H3 · Reuse.** Exercise R1 and R2 in Scene Lab and the district, R3 in a rig tool and the district, R4 in Terrain Lab and the forest, R5 in OpenPBR Study and the hall, R6 in outdoor and interior routes. Verify the requested pass actually ran. Retain the original Study as a fixed workload. Demonstrate the same railing or cable generator on a different structure and swap a detailed replacement into one instance without changing its animation or placement.
- [x] **H4 · Visual review.** Capture matched stills, motion sequences before and after each transition, debug buffers and named problem frames. Include overcast, low sun, clear midday and night. Review landmark readability, scale, motion quality, intersections, wind, contact, reflection continuity and exposure. Save actual renderer output with settings and camera metadata. Include the balanced and higher-detail bridge comparison, a clean recook and a list of any fidelity limits still imposed by the source data or API.

## Performance and acceptance

These are proposed targets and experiments. Record misses. A lower preset cannot satisfy an equivalent-quality target. Baselines below are [2.2 paired study](r22/paired.json), [packet trials](r22/packets.csv) and [instrumented world updates](r22/visits.csv) on the GTX 1070. Use the remeasured A6 run for adoption decisions.

| Fixture | Reference or proposed gate |
|---|---|
| 1080p Study, same full PCF, GI, TAA and sample counts | Pursue 3.0 ms GPU from 3.893. Surface 1.845 → 1.35, horizon 1.239 → 0.85, remaining roughly 0.809 → 0.80 ms |
| Stable 100K independent roots | Keep zero visits and allocations at idle, under 0.05 ms p50. 1% moving under 0.5 ms p50. Report deep and wide separately |
| Settled retained scene | Zero unchanged instance, previous-pose and material bytes after all flight slots settle. Zero routine renderer allocations. Report visible-index and other traffic separately |
| Shuffled 10K | Preserve direct 8.736 and compute 4.235 ms queued as historical context. Beat matched direct submission before enabling an accelerated route. Repeat with full lighting |
| Visibility | 100, 10K, 100K instances. 0/25/75/95% occluded, low/high overdraw, one and two cameras, 1M and 10M source triangles. Test 1M placements separately. Report actual visible and rasterized work |
| Observatory | Proposed balanced goal of 60 Hz at 1920×1080 native on GTX 1070. Aim for queued p95 ≤16.67 ms after warm-up. Include capture frames and streaming. Report cold route, p99 and individual missed deadlines separately. Establish high-mode cost before setting its target |
| Disabled features | No new dedicated large allocations or dispatches. Investigate repeated baseline regressions beyond run-to-run noise, including startup, idle, CPU record and shader growth |
| Streaming pressure | Run below, near and above the measured working set, inject refusal, delayed file and cancellation. Keep a valid coarser scene and recover after the cap is restored |

- [x] **Q1 · Reproducibility.** Extend [renderer-check](../../renderer-check.ps1) engine-only mode, [build measurements](../../engine-build-bench.ps1), [ABI checks](../../renderer-abi.ps1) and the [preflight kit suite](PREFLIGHT_23.md#reusable-kit-baseline). Include every affected kit suite, engine/layer checks and a headless importer, animation and cooking client. Repeat fresh, warm, leaf and shared edits. Report build time, compiler peak, binary size and linked shader payload.
- [x] **Q2 · Timing.** Keep the [67 trials](../../renderer-bench.ps1), eight quality modes, [packet sweeps](../../renderer-packets.ps1), [effects](../../renderer-effects.ps1) and new workloads separately named. For static cases use at least three [interleaved pairs](../../renderer-paired.ps1), 24 warm-up and 120 measured frames. For tails record at least 1,000 measured frames per route and repeat. Match driver, binary identity per run, inputs, settings, viewport, sampling, light and caster counts. Disable readback, intrusive profiling and validation for timing. Retain the same lightweight frame and GPU timestamps on both builds. Check [frame IDs](../../renderer-frames.ps1). Aggregate medians of per-run percentiles and show variability.
- [x] **Q3 · Correctness.** Preserve [buffer comparisons](../../renderer-regress.ps1) and [moving sequences](../../renderer-sequence.ps1). Require exact parity for identity and ordering changes. For intentional numerical differences, set tolerances against the reference before optimization. Report peak, mean, p95, affected area and worst-frame captures for linear HDR, RGBA, depth, normals, velocity and rejection. Compare temporal errors after accounting for motion. Never overwrite a failing reference.
- [x] **Q4 · Reliability.** Run synchronization validation, missing capability masks, cache corruption, missing pages, failed uploads and pipeline creation, pressure, minimize/restore, backend changes and device recreation. Complete two 4,096-frame cycles plus a repeated stream/evict traversal. Require bounded post-drain memory, no leaked jobs or stale handles and no routine global idle. Distinguish physical hardware from simulated fallback tests.
- [x] **Q5 · Adoption.** Publish `R23_RESULTS.md`, compact measurements in `r23/`, matched captures, kit/API migration guide and source manifest. For each ID link implementation, test, cost and remaining limits. Experiments may close with a documented rejection. Required features need working clients and validation. Keep misses open or explicitly deferred. Deliver the renderer migration notes and outstanding compatibility risks for the later Skytrail pass. Record audio and other dependency readiness separately. Leave game integration pending until the combined pass.

### Integration checkpoints

| Integration checkpoint | Minimum work needed | Failure that stops expansion |
|---|---|---|
| Walk under the bridge with a painted, moving lift | A, M1, M2.1–2, M6.1–3, A7 blockout | Material identity, cancelled binding, exposure or motion differs by view |
| Drive past repeating buildings through a blind corner | R1.1–5, R2.1–5, static subset of R1.6 | Invisible holes, stale occluders or unbounded upload latency |
| Replay the route with moving rigs and a forest | R3, R4, dynamic R1.6, R1.7, R2.6–7 | Deformed bounds reject visible objects or shadows and motion disagree |
| Enter the hall and look back toward the storm | M3, M4, R5, R6, M5 and M6 | Light leakage, history contamination or silent fallback hides a missing path |

Measure each new system alone, in the checkpoint scene and with all compatible systems enabled. For each run record requested and actual configuration, fallback reasons, CPU and GPU distributions, peak and steady memory, route seed and visual comparison. If the measured bottleneck moves, keep the original comparison and add a new one before the next optimization.

### Decisions reserved for the evidence

The target platform remains the current Vulkan renderer with a portable CPU path where available. Compare incremental changes before committing to another opaque architecture, hardware ray tracing, a dedicated mesh-shader backend, fully virtualized geometry or textures, or another graphics API. No single benchmark, scene or GPU establishes a universal default.
