# Using Strata3D 2.2

Strata3D remains one engine package. The [implementation report](R22_RESULTS.md) has timings and limitations. The [worklist](WORKLIST_22.md) records the scope.

## Choosing a client

| Client | Responsibility | Runnable reference |
|---|---|---|
| Simulation or server | `assets.world`, `assets.spatial`, `assets.retained`, `water.waves`, `environment.weather`, `effects.particles`, `core.colour` and `core.emitters` work without opening a window or device | [Scene tests](../../tools/src/scene_checks.str), [compute reference](../../tools/src/reprojection_lab.str) |
| Retained renderer | Apply edits through World, call `Scene.sync` once, bind source geometry in `render.scene.Library`, submit the scene once for each camera | [Scene Lab](../../tools/src/scene_lab.str) |
| Immediate renderer | Continue to use `Renderer.begin`, mesh enqueue or indexed geometry and `Renderer.finish`. Native windows additionally call `present`. The basic software path remains available | [Optics Lab](../../tools/src/optics_lab.str) |
| Outdoor renderer | Use `render.features.Options` and a persistent `render.outdoors.System`. Set time, sun, wind, quality and wakes on the CPU. Sample the same ocean from physics | [Terrain Lab](../../tools/src/terrain_lab.str), [Effects Lab](../../tools/src/effects_lab.str) |
| Materials | Keep OpenPBR authoring data and sparse overrides on CPU. Use the canonical validation and conversion in `materials.openpbr_adapter`. Bound layer tokens belong to their device | [OpenPBR Study](../../examples/openpbr/src/openpbr_study.str) |

## Frame order

1. Keep the CPU mesh alive for as long as its Library binding can be submitted or rebuilt. `World` handles include owner and generation. Never persist these or GPU keys. The on-disk scene format stays unchanged. Retained motion IDs survive hiding, sorting, LOD selection and device replacement. A new part or a replacement entity receives a new ID. Retained Library currently accepts untextured base surfaces. Use immediate bound materials for textured stacks.
2. Advance simulation at fixed steps. Apply transforms, parent and mesh changes through World methods. `Scene.sync` consumes revisions, updates bounds and refreshes affected parts. New consumers, membership changes and cursor gaps rebuild. Direct writes to public slot storage bypass this mechanism. Physics spatial imports continue to work. A spatial snapshot can serve concurrent readers with a stack per job. Join before mutating or freeing the snapshot. Validate the snapshot epoch, world revision, handle and view epoch on delivery.
3. Select the camera with `Renderer.select_view` between frames. View zero is the initial camera. Select an unused nonzero ID for another persistent view. Release parked views explicitly. Native extents share the swapchain. Use separate headless renderers for unrelated devices. Resize and swapchain changes can reset dependent native targets. `Gpu.cut_history` marks a teleport, edit discontinuity or exposure cut. Only successfully submitted frames make their temporal output available to the next frame. A recording failure invalidates history on that view.
4. Schedule at most one `render.capture.step` before begin. The opaque submission callback excludes the capturing surface. Treat Busy as a skipped update. Preserve the last complete probe between six-face cycles. One 16×16-per-face live cube and one 128×128 planar target are available per device. A second prefiltered CPU probe may be supplied separately. The cube centre and extent are frozen at face zero. Moving geometry and weather can differ across faces. Use `trim_captures` to give back those allocations.
5. Begin the view and apply [feature options](../src/render/features.str). Weather supplies the first sun. Append local lights afterwards. `Scene.directional` takes linear irradiance and `Scene.point` and `Scene.spot` take linear radiant intensity with a finite range in metres. `core.emitters.Power` provides signed stops and optional conversion from radiant flux. Its rectangle and angular profile integrators are CPU references. There is no GPU LTC table, IES file loader, projected light atlas or volumetric shaft pass in this release.
6. Submit potential shadow casters even when they are off camera. Use view layers or explicit part exclusions to remove objects entirely. A retained submission may follow the sky and ocean prefix. For immediate tracked geometry, provide all motion IDs after all opaque enqueues. IDs must be unique and nonzero. Keep exact depth ties in authored order. The `batch_opaque`, `indexed_packets` and `compute_packets` options are cumulative and opt-in. They target reorderable opaque draws. Complex surfaces and incompatible views fall back. The renderer makes no occlusion claim for the compute route.
7. Add transparent geometry and particles to the camera-local batch. Use linear, unassociated RGB. Draw order is far-to-near with stable ties. Additive, multiplicative, distortion and glass select sorting. Weighted OIT is limited to standard over layers. A soft distance of zero disables fading. The opaque motion texture supplies positive view depth, including when TAA is off. A transparent mesh expands to triangles. Use this path for bounded effects, not entire dense assets.
8. Set the grade and optional volume before finish. Contact shadows require a completed radiance attachment. Opaque screen-space reflection requires the forward radiance path. Water can consume the split hybrid source. A previous-pose rejection invalidates temporal history at a disocclusion. Outdoor sky and animated waves deliberately reject history. Transparent layers composite after temporal resolution. Motion blur and depth of field therefore have only opaque depth and velocity. Exposure uses a clipped 32-bin histogram over 256 samples, followed by bloom and display grading. The optional LUT uses a linear N²×N strip of blue slices. HUD drawing follows display conversion.
9. Query `features.status` after finish or native present. Requested and effective controls and reason bits distinguish missing capabilities, capture warm-up and exhaustion. Set `RenderSettings.profile` for a rolling 180-frame timeline. Export CSV after submission. `Gpu.complete_stats` drains outstanding statistics for offline tools. Disabled or unsupported timestamps do not count as completed zero-cost work. Query `Gpu.resources` for six budget categories. Use `Renderer.trim` only when deliberately discarding cached views, history and staging. Streaming and capture publication are separate from swapchain rebuilds.

## Reproduction

Run from the repository root with `STRATA_HOME` pointing at the matching Strata checkout and its release compiler built. Shader regeneration needs glslc. The verification experiments also compile the standalone compute shader. Native timing runs need validation layers disabled. Use fresh output names to retain previous samples.

```powershell
./renderer-abi.ps1
$compiler = Join-Path $env:STRATA_HOME 'target/release/strata.exe'
& $compiler run tools/src/scene_bench.str
& $compiler test tools/src/checks.str --both --no-cache
& $compiler test tools/src/layer_checks.str --both --no-cache
& $compiler test engine/src/gpu/pipeline_cache.str --both --no-cache
./renderer-check.ps1 -EngineOnly -Experiments -Endurance
./renderer-bench.ps1 -Name trial22 -Suite all -Compare engine/benchmarks/r21/results.json -TimingsOnly
./renderer-bench.ps1 -Name quality22 -Suite maturity -Executable build/renderer/trial22/Study.exe -TimingsOnly
./renderer-frames.ps1 -Directory build/renderer/quality22
./renderer-packets.ps1 -Name grouping22 -Executable build/renderer/trial22/Study.exe
./renderer-packets.ps1 -Name sweep22-local -Executable build/renderer/trial22/Study.exe -Sweep
./renderer-sequence.ps1 -Name moving22 -Executable build/renderer/trial22/Study.exe -Extended
./renderer-effects.ps1 -Name presentation22 -Executable build/renderer/validation/effects_lab.exe
./engine-build-bench.ps1 -Name imports22
```

For a paired run pass the locally archived 2.1 Study executable as `-Base` and the candidate executable as `-Candidate` to `renderer-paired.ps1`. Use a local results directory with its original captures to compare pixels. The checked-in JSON contains distributions, not executable binaries, caches or raw frame dumps. No game changes are needed.
