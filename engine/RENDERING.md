# Indexed rendering and OpenPBR

Run from Strata3D with a sibling Strata checkout or pass `-StrataHome` to the study. The generated shader module ships with the engine. Rebuild it with `./shaders/build.ps1` after changing GLSL.

```powershell

./openpbr.ps1 -Mode lab

./openpbr.ps1 -Mode all

./openpbr.ps1 -Mode profile

./openpbr.ps1 -Mode full

./openpbr.ps1 -Mode stroke
./openpbr.ps1 -Mode soak
./renderer-check.ps1 -Experiments
./renderer-bench.ps1 -Name local -Suite all
./renderer-apps.ps1 -Name local

./build.ps1 test

./build.ps1 test -DebugBuild

./build.ps1 gpu

```

For Vulkan synchronization checks, set `VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation` and `VK_LAYER_VALIDATE_SYNC=1` with the SDK installed. The study writes local PNGs and its executable to `build/openpbr`. The test window is hidden. The interactive window starts on the racing skin. Tab cycles through the coast, the two original paint comparisons, the material ball, the roughness sweep and back to the skin. The sweep uses moving lights and a moving metal sphere.

| Input | Action |
| --- | --- |
| Left drag | Paint the racing skin or coast |
| V, C, Q/E | Toggle vertex or texture space, cycle target, select material, colour or response |
| M | Cycle replace, add, erase, smooth and flood |
| J/K, N, I | Adjust radius, strength and hardness |
| Z/Y, S/L | Undo or redo, save or load the current specimen |
| U, D, X | Cycle projection, toggle markings or bake a new finish on a background worker |
| O | Toggle terrain LOD, with the high-resolution paint as the source |
| Space, R, H | Toggle orbit, reset view, toggle controls |
| G, F, A, B, T | Grazing light, coat, indirect lighting, sector AO and TAA |
| P | Preset wear stroke in the original comparison views |

## Settings, controls and frame data

Start with [settings.preset](src/render/settings.str) and pass preferences to `host.play_options(game, config, path, defaults)` with a nonempty settings path. This loads them before Vulkan opens. For a custom loop use `Renderer.preferences` before selecting the backend, `Renderer.graphics_input` for the optional panel and `Renderer.apply` between frames. Inspect `requested`, `capabilities()` and `effective.value` together. `effective.reasons` is a mask of capability reductions. The plan can make further scene-specific decisions. HDR working buffers still feed an SDR display.

OpenPBR Study, Tidebreak and Terrain Lab use separate `.graphics` files. F8 edits settings, arrows change the selection or value, R restores app defaults in the draft, Esc cancels and Enter applies. Saving follows a successful presentation. The versioned format reads v1 and v2. Invalid configurations fall back to app defaults. Device recreation can invalidate handles even when the backend name stays the same. `Renderer.recover` allows one retry using a known good configuration.

Use `fps=0` to disable host sleep and `vsync=false` to request uncapped presentation. `scale` is a percentage of the output extent, from 50 to 100. The final display pass scales the scene while keeping the HUD separate. Sample count and anisotropy changes open a replacement device. Change the settings through the renderer so the same choices survive resize and recovery.

F9 toggles frame diagnostics. F10 exports `renderer-frames.csv` in the working directory. For headless profiling set `profile=true`. Read `Renderer.latest()`, `Renderer.gpu_percentile(95)` and `Renderer.export_csv(path)`. [FrameStats](src/gpu/timing.str) carries device, settings revision, frame, view and plan. Set `g.timeline.view` when multiplexing camera views. The ring holds 180 completed frames. GPU results may arrive later than their CPU frame. Only ready samples enter GPU percentiles. Software frames have CPU data. CSV times use microseconds and `gpu_valid` marks usable samples. CPU preparation and GPU pass spans can overlap or nest. Avoid summing all columns. Tools may call `Gpu.complete_stats()` to wait for trailing samples after a run. The overlay never does this.

Read [the 2.1 measurements and limitations](benchmarks/RENDERER_21.md) for hardware, comparison settings and replay instructions.

## Submission

Use `Renderer.indexed` with a retained CPU mesh, a device upload ID and an instance slice. On Vulkan it queues the resident geometry. The software path transforms the same indices and draws solid unlit or faceted colors. It rejects texture sets. Flat projected triangles remain available for Skytrail and canvas content.

For a persistent opaque surface, call `openpbr_adapter.create(g,&surface,painted)`, or compile once with `kit.openpbr.bsdf.compile_surface` and call `openpbr_adapter.register`. Check `registration.status` before copying `registration.bound.surface` to an instance. Assign any map set, then call `Gpu.enqueue_bound` or `Gpu.enqueue_layers` with the key. Release the key with `Gpu.release_material` when done. Keep authoring data so it can be registered again if `Gpu.device_key` changes.

`bind_opaque` and `bind_stack` return frame keys after `Renderer.begin`. Use `Gpu.retain_material` to pin a compatible definition across frames. Per-frame projector lists stay with the draw. A zero key selects the legacy shader. The catalog compares packed bytes, shares identical rows and uploads dirty ranges to binding 7 in chunks up to 64 KiB. The budget defaults to 8,192 rows with an upper bound of 65,536. Rows are 256 bytes. Vertex, surface and instance sizes remain 48, 80 and 128 bytes. Serialized assets carry no GPU handles.

`to_engine_surface` describes loss in the fallback representation. Extended binding restores fields including specular weight. Fractional opacity uses binary coverage. Medium weights above 0.000001 are outside the opaque path. For the study's aircraft and coast builders see [specimens](../examples/openpbr/src/specimens.str).

| Feature | CPU | Forward+ direct | Environment and bounce |
| --- | --- | --- | --- |
| Diffuse and specular | EON, Fresnel, F82, anisotropic GGX and delta events | Same opaque terms with roughness floors of 0.055 and 0.045 for base and coat | Probe convolution uses isotropic roughness. GI carries diffuse radiance and emission. |
| Coat | Independent frame, two passes through tint for reflection | Independent frame and GGX lobe, tint and darkening | Separate reflected direction and roughness for probes. Diffuse attenuation on bounce. |
| Fuzz and film | Charlie sheen and three-wavelength Airy model | Same approximations | Directional sheen attenuation and film on reflected probe light. No glossy GI. |
| Geometry and emission | Authored frames, outgoing attenuation | World-space overrides, normal maps, alpha cutout and HDR emission | Cutout and emission shared by the incident pass. |
| Transmission and subsurface | Local lobes, finite slab, single-scattering and diffusion helpers | Rejected by the opaque binding | No volumetric integration. |

## Four-finish materials

See [the workshop](../examples/openpbr/src/workshop.str) for a complete submission. The two older comparison views still bake interpolated weights to a single base, normal and ORM set. Repeat edits to those fixed-size planes now share the frame upload stream.

1. Generate up to four equal-sized mip chains with Strata's `kit.texture.bake`. Use `Gpu.stack_maps` once to create four Vulkan image arrays and a separate linear paint array. The last argument is the paint texture side. Its square is also the vertex capacity. Use `Gpu.stream_finish` to replace one finish and all its mips asynchronously on the graphics queue.

2. Create one `openpbr_adapter.Finish` per slice. Base colour, metallic and roughness multiply the maps. Set them to one for pure texture values. Set coat weight and emission luminance explicitly. `bind_stack` takes a height contrast in [0,32]. Zero disables height bias. All materials must be opaque. Each finish contributes one row to the packed block. Stack alpha carries height, separate from cutout coverage. A single resolved surface, including coat, film, sheen and anisotropy, enters the light loop. The CPU kit also has a separate weighted BSDF evaluator.

3. Mapping IDs 0 through 5 select UV, object triplanar, world triplanar, box, cylinder and sphere. Scale, rotation in radians, stochastic variation and atlas rectangle are independent. Triplanar normals use signed projection axes and slopes projected into the surface tangent plane. Use `meshopt.generate_tangents` before allocating vertex data because it splits mirrored corners.

4. Configure source masks and amounts in `Finish`. Sources 0 through 11 are constant, up-facing slope, world elevation, noise, convexity, wetness, radial distance, wear, cavity, occlusion, thickness and custom vertex field. Reverse the two threshold edges to invert. Paint overrides rules by coverage. The height map biases only contributing layers.

5. Optionally attach ordered `material.Decal` projectors with `openpbr_adapter.attach` before enqueueing. Lists are per receiver, up to 16 projectors per binding and 256 per frame. The last composited mark takes precedence. This bounds the work for sparse markings without a second cluster table. Use unit projector axes with half extents in w, a world or object center, depth, facing threshold, maximum range, linear colour, roughness, normal slope and emission. Shapes 0 through 3 are solid, stripe, atlas and disc. Set scene seconds for lifetime fading.

6. Submit with `Gpu.enqueue_bound` or `Gpu.enqueue_layers`. The opaque variant uses early depth tests. Alpha-cutout draws retain late tests. Both are built from the same forward shader.

### Paint and masks

Use `Gpu.paint_region` with RGBA8 bytes and a byte stride. Slices 0-2 are texture weights, tint and response. Slices 3-5 contain the corresponding vertex data addressed by vertex index. Response channels are roughness, wetness, wear and a custom field. Slice 6 holds the decal atlas. Slice 7 holds convexity, cavity, occlusion and thickness from `mesh.masks.encode`. Null paint defaults to procedural rules. The GPU stages only dirty rectangles and keeps the descriptor and images alive. The frame fence protects staging reuse.

`mesh.brush.hit` finds the nearest triangle and interpolates UV and normal. `mesh.brush.reproject` supports regenerated meshes with a distance and normal threshold. Copy texture paint across revisions only when UV charts correspond. `mesh.masks.volume` samples SDF curvature, visibility and thickness. `mesh.masks.bake` accepts a jobs pool and a ray count. Zero rays requests curvature only, as used by the lab. Mesh ray baking uses direct triangle tests and is intended for offline work.

### Resources and frame preparation

- `Gpu.compress_color` opts into BC3 colour arrays on capable devices. Normal, ORM and paint data remain uncompressed. `texture_limit` defaults to 512 MiB of material payload. `texture_bytes` counts resident payload, excluding driver padding, render targets and staging. Reloadable assets use priority then least-recently-used eviction across frames. The GPU upload bridge opts in. Direct uploads, editable stacks, pending uploads and current-frame uses stay pinned. `g.reloadable(id,priority)` opts in a handle you can recreate. Higher priorities stay resident longer. Reacquire through the asset cache each frame or use `touch_texture` to test and pin a texture before admitting other assets. Evicted map sets fail submission. Destruction waits for the last reader. Texture and descriptor slots carry a generation and are recycled. Use `stream_finish` for in-place changes. Keep handles scoped to their device. Refresh mesh IDs, map sets, text and UI resources on device replacement. `Renderer.trim` releases cached scratch and staging after readers finish.

- `GpuTextureCache` separates devices, asset IDs, external roots and fallback semantics. IDs include sampler and colour space. Clear the cache after replacing external content at the same path.

- `Gpu.scene_pool` borrows a jobs pool for 512 or more instances. Groups of 32 use aggregate bounds before individual tests. Surviving contiguous instances with matching mesh and maps batch together. Camera culling leaves the shadow list intact. The render world compares pages of 64 instances and layer selectors across batches, prepares inverse-transpose bases once per changed page and uploads the ranges missed by each fenced stream. `g.store.copied` counts rows staged this frame. Instance order still matters for retention.

- `g.batch_opaque=true` allows cross-draw grouping on views that permit reordering. Use it only when opaque depth ties cannot change the image. Masked and environment draws form boundaries. The packer keeps source indices for pose lookup, leaves shadow submission independent and bypasses lists below 64 visible draws. The default preserves submission semantics.
- Mesh batches use three fenced staging slots. IDs returned inside `begin_uploads` are provisional until `end_uploads` succeeds. Discard provisional IDs on failure. Replacement leaves the old mesh published until submission succeeds.

- Mark a consistently wound exterior mesh with `mesh.closed=true` to permit backface rejection. Use `material.TWO_SIDED` to opt out. Mixed batches containing mirrored, singular or two-sided objects use the conservative path.
- `g.set_lod(mesh,proxy,deviation)` attaches a lower triangle count mesh in the same local frame. Supply an upper bound on geometric deviation in object units and preserve UVs and cutout coverage. The camera error budget defaults to zero. The shadow budget defaults to half a texel. Negative proxy IDs detach the link. Vertex paint requires the original topology.
- Use `g.upload_normal` for linear tangent normals. Its mip chain filters vectors and renormalizes them, including odd edges. Scalar texture uploads retain colour filtering. Both paths share compatible samplers.
- A single unchanged scalar batch of at least 512 instances can skip page comparison as well. The renderer checks the bytes and mesh revision, updates visibility each frame and keeps distinct copies per fenced stream. Treat internal vectors as read-only after submission. Tiny, standard direct-lit draws of at most 64 triangles and at least `g.compact_min` instances (16,384 by default) reconstruct their normal transform from the affine rows in vertex registers. This avoids the extra 48-byte vertex fetch per instance. Other lit draws use the prepared basis.

## Optional indexed effects

- Set `g.shadows`, `g.shadow_center` and `g.shadow_radius` for an eight-tile 2048×1024 atlas. The first directional light uses one to four nested, texel-snapped orthographic projections around the specified center. Set `g.shadow_cascades` to choose the count. A shared atlas keeps each unchanged projection independently. The cache key includes caster geometry, transforms, coverage, resolution and projection. Use `g.shadow_resolution` for 128, 256 or 512 active texels per side within each slot. The default is 512. A spot uses one tile, a point or very wide spot uses six. Lights that do not fit are unshadowed. Set `g.shadow_order.priority` and `stable` per light before recording. Higher priority and then lower stable IDs win after sun reservation. Check `g.shadow_assignments`, `g.shadow_slots` and `g.dropped_shadows` for the outcome. Use `material.NO_SHADOW` to exclude casters. Sky and sea are automatically excluded. Stable projections refresh only swept caster rectangles by default. `g.partial_shadows=false` forces a fresh atlas. `g.guard_cube=true` widens each point projection by a two-texel border to cover the full 4×4 filter across face edges. This trades a little density for seam protection. `g.adaptive_pcf=true` requests an economy shader on supported mesh passes. It uses four central taps when they agree and all sixteen at detected edges. It may miss thin occluders, so the default and reference runs use all sixteen.

- `g.indirect` enables the depth hierarchy and horizon pass. AO without GI uses depth and alpha tests alone for its source unless a separate consumer needs radiance, such as water. With GI and 1× sampling, compatible indexed scenes use hybrid Forward+ by default. Direct light, diffuse source, ambient and bounce response are evaluated together. `g.hybrid=false` selects conventional Forward+. MSAA and visible environment specialists normally use that path. Culled specialists have no effect. Set `g.split_environment=true` to request separate sky and water composition on compatible single-sample views. Coast and unsupported mixes still use forward. Water can request radiance without enabling GI. GTAO integrates signed horizon arcs on five projected slices with seven samples per side. `g.bitmask_ao` selects finite-thickness sector visibility instead. `g.ssgi` controls single-bounce sector gathering independently of the AO estimator. A dedicated fullscreen pass samples full, half and quarter-resolution linear depth and radiance. Half-resolution evaluation is the default. Disable `g.half_indirect` for full resolution. Depth-aware reconstruction filters neighbors before lighting and TAA handles temporal accumulation. `g.occlusion=false` with `g.ssgi=true` keeps only bounced light. `g.normal_aware` adds a geometric-normal guide. `g.temporal_indirect` with TAA enables separate motion-reprojected history for visibility and diffuse bounce. `g.interleaved_ao` uses a rotating blue-noise pattern and three slices after history is established. `g.reference_ao` uses eight slices with twelve samples per side. These four options default off. See [XeGTAO](https://github.com/GameTechDev/XeGTAO) and [visibility bitmasks](https://arxiv.org/abs/2301.11376).

- Supply a linear HDR cubemap to `g.probe.bake` in +X, −X, +Y, −Y, +Z, −Z face order, 16×16 texels per face. Optional box projection uses the probe origin and half extents. The CPU prefilters the specular levels and six diffuse directions. Use `render.capture.refresh` for a six-face HDR scene capture with a dedicated headless renderer. With `g.secondary` populated, the shader blends two box-projected probes by spatial influence. Refresh on scene changes outside the render loop.

- `g.taa` jitters indexed draws, records camera and rigid-instance motion, rejects depth mismatches and clamps HDR history to a 3×3 neighborhood. History is resolved before tone mapping and UI. Large camera changes, untracked draw layout changes, indirect mode changes and resizes invalidate history. Call `g.track` with nonzero unique application IDs after submission to preserve motion across reordering. Without IDs keep stable draw order. Call `g.cut_history()` for explicit cuts. Previous transforms use a fence-protected instance stream with no 512-row limit. Newly tracked IDs reject history for that object. `g.store_mesh` rejects prior motion on replaced geometry. For a stable index list and vertex correspondence, use `g.deform(slot,&current,&lastRendered)` to upload a previous vertex pose alongside the new mesh. The caller owns both poses and must provide the same topology and vertex order as the last rendered frame. A remeshed chunk should use `store_mesh`. The previous stream is consumed on the first submitted frame. Animated ocean surfaces reject rigid history.

- Use `material.SKY` for the atmospheric dome and `material.OCEAN` on a horizontal plane. For displaced water, call `render.outdoors.System.apply_layers` with water enabled. Set `time` in seconds, `level` in metres, RGB `extinction` in inverse metres, `scatter` in linear RGB and `ior` for the water interface. The CPU wave query and mesh displacement share four directional trains. Filtered smaller waves and wake slopes affect shading only.
- With split hybrid rendering, the ocean resolves the direct, ambient and diffuse response attachments at the projected hit before applying the water path. The indirect term uses one depth-checked GI tap. Conventional forward views retain a diffuse transmission approximation. The planar camera is still on the mean surface. Planar filtering uses a bounded footprint, with a probe or sky outside the capture. A short screen-space trace supplies underwater reflection, with deep water outside the viewport.
- Outdoor compute views reserve a 1 MiB pair of 256 by 256 fields in the light buffer. The active square spans 32 metres. Wave compression, depth contact and impact events feed advection, drainage and wake slopes. The fourth channel caches a periodic cellular texture. An explicit history cut, reverse time, a wave change or a step of at least 250 ms resets the field. Geometry contact requires an opaque depth sample and can disappear outside the view. Without compute, crest and depth foam remain available.
- `System.inspection` selects water coverage (1), transmission distance and validity (2), reflection source (3), transmitted light (4), reflected light (5), surface normals (6), roughness, metallic and occlusion (7), or albedo (8). Zero restores ordinary lighting. Inspection views still use the display transform. See the [Observatory shader tests](../examples/observatory/README.md).
- GPU frame statistics include `foam_us`, `compose_us`, `water_us` and `sky_us` inside `world_us`. In a combined forward pass `compose_us` includes all visible mesh shading and the separate water and sky markers are empty. The planar capture is timed independently as `capture_us` and can belong to a separate submission.

## Planning and caches

The [frame graph](src/gpu/framegraph.str) resolves producer dependencies from display back to the requested world passes and caches the schedule. Discard-only depth passes share one depth attachment. The Vulkan recorder owns render-pass transitions, explicit barriers and queue submission. See [world snapshots](src/gpu/world.str), [shadow tracking](src/gpu/shadow_cache.str), [range allocation](src/gpu/storage.str) and [pipeline caching](src/gpu/pipeline_cache.str).

The optional driver cache uses `%LOCALAPPDATA%/Strata3D` by default. Set `STRATA3D_CACHE` to a directory for an isolated cold launch. Cache rejection leaves a fresh pipeline cache. `STRATA3D_MINIMAL_DEVICE=1` is a test override that disables optional statistics, primitive IDs, BC, anisotropy and compute.

## Diagnostics

See [Renderer 2 measurements and test protocol](benchmarks/README.md). `g.coverage` draws accumulated indexed coverage before depth rejection. `g.heatmap` shows light occupancy. `g.reference_ao` selects eight slices and twelve steps per side. `g.interleaved_ao` varies the sample pattern over valid TAA history and reduces the sample count. `g.compute_horizon` uses the compute implementation on supported devices. The last two remain opt-in.

## Verification

The study uses a real swapchain and a headless target. It checks mixed instance selectors, stale keys, upload counts, negative ORM controls, shadow receiver footprints, separate AO modes, moving camera and object, history resets, and resize. It writes `environment.png` and the gallery locally. The 16-case linear test reads raw RGB half floats before the display pass and requires each of 432 channels to be within 0.0005 + 0.003 × expected. Relative error is reported for channels at least 0.02. The tessellated sphere is compared with an analytic sphere, separating silhouette errors and interior HDR error. The CPU raster comparison shares the reference equations with finite roughness floors, so the independent analytic tests matter.

## Presented benchmark

The [renderer measurements](benchmarks/FINISH.md) include before and after results. The three profiling modes use a hidden Win32 swapchain, Vulkan timestamps and no framebuffer readback. For timing, turn validation off. Keep it on for the separate smoke, compare and GPU tests.

