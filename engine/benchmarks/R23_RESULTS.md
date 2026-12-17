# Renderer 2.3 engineering record

[Worklist](WORKLIST_23.md) · [Evidence by ID](#q5--adoption-and-evidence-index)
· [Migration guide](MIGRATION_23.md) · [Run the Observatory](../../examples/observatory/README.md)

Run `./observatory.ps1 visit` from Strata3D for the balanced route. Use
`visit-high` for the higher-detail source. Press F8 for graphics and F9
for timings. Skytrail and audio integration remain separate.

**Adoption decision.** Keep the tested correction paths, conditional
submission optimizations and standard optical specialization. Retain the
general material path and existing low-cost alternatives. Test the specific
combination before raising a client preset. The balanced 1080p district
improved from 17.49 to 13.11 ms median queued time, but its 24.03 ms p95
missed 16.67 ms. Study missed 3 ms. Shadow-heavy scenes improved while
forward and outdoor effects got slower. See [timings](#q2--performance)
for the different comparisons and [image validation](#q3--image-validation)
for expected differences from the older renderer. These are measurements
on a single GTX 1070. The remaining risks include interior lighting cost,
shader growth, cold startup and single-layer underwater silhouettes.

## A · Reproducibility

[Identity](r23/before/identity.json) records both source roots (1,274 inputs), compiler,
display driver, shader and executable digests. Run `./renderer-snapshot.ps1 -Name <fresh-name> -Measure`
before changing production code. Keep the isolated input trees, manifest, binaries and
per-frame files together under `build/renderer/<fresh-name>`. The original is `base23`.
The supplemental `-MixedOnly` run is `mixedBefore23`. No clean/reset of the development
trees is needed. The original Study binary also matches the final 2.2 SHA-256.

| Fixture | Baseline evidence | Observation |
|---|---|---|
| [Study](r23/before/results.json) | 67 timelines, validation off | 3.894 ms GPU, 1.849 surface, 1.238 horizon |
| [Maturity](r23/before/maturity.json) and [movement](r23/before/sequence.json) | Same release inputs | Preserve as comparison references |
| [Packets](r23/before/packets.csv), [sweep](r23/before/sweep.csv), [updates](r23/before/transforms.csv) | Independent launches | Idle 100K has zero visits. Edited tails need investigation |
| [Effects](r23/before/effects.csv), [combined](r23/before/mixed.csv) | Three mixed launches | GPU 2.861 / 2.708 / 2.735 ms. Queued 5.309 / 4.929 / 8.459 ms |

[Preserved failures](r23/before/regressions.txt) preceded the production fixes.
[Scene Lab](../../tools/src/scene_lab.str) compares immediate and retained buffers.
Outdoor transitions exposed a second bug. Hybrid composition already consumed filtered GI,
but its sky and ocean draws bound an unallocated forward-only descriptor. Selecting the
ordinary incident descriptor removed 28 Vulkan validation errors. The library now defers
new meshes while inside an external upload transaction. Closed scopes, admission failure,
slot reuse, device changes and previously committed data are covered.

Strata `tests/anim_interchange.str` and `tests/anim_skin.str` passed on both backends.
Omitted glTF inverse binds now mean identity. Authored rigs can still derive rest inverses.
Morph envelopes transform each displacement through the blended linear transform. These
bounds apply at the sampled pose only. Do not use an endpoint union to cull motion between samples.

## A7 · Reference crossing

[Route](../../examples/observatory/src/route.str) uses 60 Hz integer ticks, seed 142228769,
sea level Y=0 at the centre of the span, X along the service road, metres. The spawn
is (-11, 9.6, -1.8). [Source](../../examples/observatory/src/crossing.str) assigns
assembly IDs 101/102 crossing and hoist, 201/202 headland and receiver, 301 shelter,
401 windbreak. Instance = assembly × 256 + slot. The three shelter cards have linear
reflectances 0.035, 0.18 and 0.82. Exposure is 1, sun in scene irradiance units,
lamp in scene luminance units. No absolute photometric calibration is implied.

The [seven initial views](r23/blockout/) are renderer outputs with 17 meshes,
38,940 triangles, 1280×720, 1 sample, TAA over eight settled submissions per cut,
GI and shadows. Span omits the dome. Road uses an independent view. These are proxy
geometry references. The first visual review removed trees and an intersecting support
from the receiver face and separated rock tops from the road. Shadow striping on the
deck, water near the horizon and coarse rock silhouettes need later review.

## B · Retained scene and device

- M1.1. `world.References` extends the mesh component. Zero inherits the library
  default. Nonzero finish, texture group, projector set and generation must match
  a registered definition. A scalar override preserves resolved maps, with a
  different finish ID selecting a different stack. Runtime entity and motion
  tokens remain distinct from persistent instance IDs. [Scene tests](../../tools/src/scene_checks.str)
  verify both scene versions. Version 1 remains the writer default when no new fields are set.
- M1.2–3. [Library](../src/render/scene.str) borrows CPU meshes and a [palette](../src/render/palette.str)
  until destruction. Define material inputs before preparing the first view.
  Reuse a single Scene.sync across views. A failed prepare requires a retry.
  [Scene Lab](../../tools/src/scene_lab.str) verifies eight frames of exact immediate versus
  retained painted OpenPBR, projected decals, cutout coverage and thin glass.
  Runtime palette handles never belong in authoring fields.
- M1.4. [Device](../src/gpu/vulkan.str) keeps ownership and the public facade.
  [Views](../src/gpu/views.str), [mirrors](../src/gpu/mirrors.str), [recording](../src/gpu/recording.str),
  [pipelines](../src/gpu/pipelines.str), [readback](../src/gpu/readback.str),
  [retirement](../src/gpu/retirement.str) and [presentation](../src/gpu/presentation.str)
  split at submission and resource boundaries. Low-level device operations exposed to
  these modules are implementation hooks. Clients should continue using the facade.
- M1.5–6. [Dependency compiler](../src/gpu/dependencies.str) validates typed
  resource versions. [Execution](../src/gpu/framegraph.str) caches the primary-view plan.
  The legacy mask remains a feature selector. Shared geometry and prior completed
  captures precede cluster assignment, atlas and velocity. The opaque incident pass
  feeds indirect gather and the ocean. Hybrid composition reads separate terms and
  restores depth before the environment pass. Glass reads resolved scene radiance
  and motion depth after TAA, before lens, metering, bloom, display and HUD.
  Submission failure invalidates history and rolls back the ping-pong selectors.
  The single graphics queue still uses explicit Vulkan barriers. Array layers for
  grouped attachments and unit ranges for external buffers represent logical resources.

### Visual corrections at the crossing

[Before](r23/blockout/road.png) · [Road](r23/diagnostic/road.png) · [Return](r23/diagnostic/return.png) ·
[Lift](r23/diagnostic/lift.png) · [Approach](r23/diagnostic/approach.png) · [Under-span](r23/diagnostic/span.png) ·
[Intentional water-only test](r23/diagnostic/water-only.png).

The diagnostic switches `--no-shadows`, `--no-planar`, `--no-indirect`,
`--no-taa` and `--no-layers` isolate regressions. A flat deck patch
[560,670) × [550,630) was red 133–140 with the old constant clamp. With
the corrected [PCF receiver plane](../../shaders/lighting/direct.glsl)
it is 138–140, matching the unshadowed control. Derivatives of rasterized
geometry avoid bias striping from smoothed normals on faceted cliffs.
The [mirror](../src/render/capture.str) preserves the source aspect and adds
distortion margin. [Waves](../../shaders/environment.glsl) now filter each
train in rest space and skip atmosphere evaluation inside the full mirror.
Still visible at this checkpoint are regular wave trains, coarse proxy
silhouettes, subpixel specular edges and soft 128-square reflections.

### Instrumentation and architecture

Run [renderer-profile](../../renderer-profile.ps1) separately from native timing.
The [first instrumented pass](r23/diagnostic/summary.csv) on [these binaries](r23/diagnostic/binaries.txt)
preceded the above shader corrections. [Study trace](r23/diagnostic/study-trace.txt) and
[mixed trace](r23/diagnostic/mixed-trace.txt) use 24 warm-up and 120 recorded frames.
The [device](r23/diagnostic/caps.txt) exposes 1 ns timestamps and pipeline statistics.
Across 142 concurrent NVIDIA SMI samples the GPU was 82.5% busy at median, memory
interface 10% busy, graphics clock 1835 MHz, power 93.45 W. These are system-wide
telemetry, not bandwidth measurements. Nsight Compute was present for CUDA.
No graphics occupancy, register, cache, stall or bus-bandwidth measurements were
obtained. Hardware support for pipeline executable properties is separate from a
usable graphics profiler.

- M2.1–2. Study 6.32 fragment invocations per output pixel across all passes. Mixed
  11.69. Includes helper, depth and fullscreen work. The read/write columns are
  nominal attachment footprints at eight bytes per intermediate texel, four for
  display. They exclude compression, caches, depth traffic and physical bandwidth.
  Panel frame 96 took 7,727 µs in present versus 114 in recording and 2 in overlay.
  Edited frame 101 took 1,738 µs in present, 543 recording, 178 visibility. The old
  extreme spikes did not repeat in this short run.
- M2.4. Retain hybrid for the original single-sample Study. GPU medians in this
  instrumented run were 4.015 ms hybrid, 6.169 forward, 5.019 visibility reconstruction.
  Reconstruction raised source cost from 1.854 to 2.954 ms and invocations to 7.51
  per pixel. MSAA and ineligible materials retain existing fallbacks. No broader
  architecture conclusion follows without more clients.
- M2.3. After the visual fixes, [three alternating mixed pairs](r23/diagnostic/family.csv)
  yielded 310 µs source versus 364 general, 2.545 ms whole GPU versus 2.580.
  All eight 1280×720 RGB outputs were identical versus `--general`. The bounded
  path adds one exterior fragment module, two winding variants. Studio-only
  optimizations stay gated. `Gpu.general_hybrid` restores the previous routing.
- M6.3. [Timeline](../src/gpu/timing.str) accepts `record(n)` before a long trace.
  The UI ring stays bounded to 180. Overflow is counted and export refuses a
  truncated long trace. Passes retain stable named columns. Set `parent` when
  multiple submissions share a logical frame. Capture kind 1–6 identifies a cube
  face, 7 a mirror. Capture timing uses Availability, 3 means ready. Successful
  mixed validation recorded 48 ready capture intervals across 144 primary rows.

### Submission and resource use

- M1.2–3. [Scene Lab](../../tools/src/scene_lab.str) evicts the grid while
  a mirror still owns a reader. Immutable images key history by decoded
  asset identity. Physical handles carry generation bits. Queue retirement
  follows the last submitted reader, including frames after a capture.
  Immediate and retained buffers matched through refusal, reload and painting.
  `Library.spatial_bounds` opts into coarse AABB selection for validated
  authored bounds. Leave it off for unknown bounds. Shadowed views preserve
  the caster superset. The four view lists and capture cache use private
  traversal scratch. `walks`, `queries`, `hits`, `runs_built`, `dirty_ranges`
  and `copied` count cumulative work. `prepared` counts rows on the last call.
  All eight Observatory RGB outputs matched `--all-bounds` exactly.
- M1.5–6. [Dependency validation](../src/gpu/dependencies.str) handles 97
  repeated passes and typed versions. [Execution](../src/gpu/framegraph.str)
  lowers feature requests, expanding MSAA resolve and five bloom stages.
  The feature projection remains for diagnostics. Capture and its prior
  geometry upload submit on the graphics queue before the primary view.
  Prepare visibility, clusters, shadow lists and motion, then immutable
  incident depth/radiance, reductions, horizon and optional denoising.
  Hybrid composition restores opaque depth. Sky and ocean read separate
  incident inputs. World signs precede temporal resolve. Glass reads the
  resolved opaque scene and motion depth, writing separate alpha targets.
  Lens, meter, bloom, display and HUD follow. Initial history transitions
  are transactional. Injected target, palette, capture and history caps now
  fail cleanly and recover under synchronization validation.
- M2.5. [Alternating native trials](r23/diagnostic/tile.json) and
  [output deltas](r23/diagnostic/tile.csv) via [renderer-tile](../../renderer-tile.ps1).
  The [XeGTAO reference](https://github.com/GameTechDev/XeGTAO) separates
  depth preparation, horizon estimation and denoising. We time them separately,
  retaining finite-thickness GI. At fixed samples the Study took 1,237 µs
  raster, 1,177 compute, 1,733 tiled compute for the gather. Reject the 24×24
  shared tile. It matched all three moving frames and auxiliary digests.
  No runtime pipeline or payload added. The 8×12 route is a quality reference,
  still subject to single-layer screen-space limitations.

- Shadow performance. [Separable correction](r23/diagnostic/pcf.json) 2,140
  to 1,960 µs source, 4,172 to 3,994 µs GPU. [Relative clamp](r23/diagnostic/relative.json)
  saved 24 µs in the source pass and was rejected. Separable retained 16
  comparisons and tile clamping. Three rotating 1080p frames matched RGBA,
  velocity, depth and rejection. HDR frames 4 and 9 exact, frame 14 one
  pixel changed by 1/65536, mean absolute channel delta 1.84e-12, p95 zero.
  This still costs more than the A6 shader with incorrect slope handling.
- M2.6. [Startup runs](r23/diagnostic/startup.csv) from [renderer-startup](../../renderer-startup.ps1).
  First cold app cache after regeneration took 15.486 s. Later cold caches
  241 and 210 ms. Warm median 29.57 ms. Truncation and simulated foreign
  vendor with a valid digest both forced rebuilding in all three runs.
  First record 26–48 ms includes uploads. Device initialization prebuilds
  supported families, joins any parallel variant jobs and publishes only
  after all required pipelines succeed. No per-frame compilation.

## C · Visibility and streaming checkpoints

[Scene Lab](../../tools/src/scene_lab.str) against a second Vulkan renderer with
synchronization validation. [Wall frames](r23/visibility/wall.csv) include
pipeline statistics, occasional shadow cache misses and capture overhead.
These 481 × 271 diagnostics guide further testing only.

- R1.1–2. [Mesh hierarchy](../src/mesh/clusters.str) preserves index order,
  vertex paint and triangle identities. No cone rejection. Direct singleton
  runs only. The initial Observatory crossing skipped 1,655,474 triangle
  submissions over 64 frames and auxiliary passes with 128-triangle leaves.
  All eight outputs byte identical to the same build without clusters.
  Scene Lab tests three projected-error meshes and replacement invalidation.
- R1.3–4. [Occluders](../src/gpu/occlusion.str) write a separate same-view
  depth image. [Reduction](../../shaders/occlusion.comp) requires complete
  coverage and records the farthest positive depth, independently from
  lighting. Uncertain projections stay visible. MSAA bypasses rejection.
  The hint path restricts the early draw list by the previous view frustum,
  then retests every candidate against current depth. No prior depth reuse.
  The moving wall, thin fence, slit, removal, near-plane crossing, FOV
  change and cuts matched color, linear HDR, motion and depth in all 48
  frames. Median GPU including all passes, excluding tick 0 in each group,
  was 397 µs current, 392 µs hinted and 338 µs frustum only. Leave off.
- R1.5–6. [Compaction](../../shaders/compact.comp) counts survivors per
  512-input block, scans per run and scatters stably. No CPU readback.
  Scene Lab and OpenPBR Study paired lit and unlit, dense and sparse
  buffers match the direct path. This includes camera motion and shadows.
  Casters still have their own CPU visibility pass.
- R2.1–5. Strata `kit.texture.pages` version 1, BC4 masks and BC5 XY
  normals, cancellable recipe queue. [Stack cooker](../src/assets/cook.str)
  retains packed anisotropy and coat bytes. Cook receipts borrow immutable
  source bytes. [Demand](../src/assets/residency.str) combines the projected
  size of a repeat, camera importance, motion and error. Publish after
  begin and before any enqueues. Keep the previous tail through refusal.
  Scene Lab forced eight swaps on a layered, painted, decal-bearing stack,
  validating generation rejection, stable paint and bounded image count.
- [First texture traversal](r23/visibility/tails.csv) with the 38,940
  triangle blockout, 256 square two-slice stack, 64 main frames. The
  4 MB, 230 kB and 60 kB caps moved 6,641,408 / 174,848 / 43,776 aligned
  bytes respectively. Peak logical texture payload was 2,927,268 /
  305,828 / 174,756 bytes. Smaller images release device reservations
  after the last reader. Heap block release is separate. Absolute RGB8
  channel means over eight shots vs full detail 0.00559 / 0.02329 /
  0.03338. Peak 6 / 90 / 90. Limited paths remained at mip 2 or 3
  through close shots. These are memory-backed page reads. The cold
  bootstrap and paint allocation are separate from promotion budgets.
### Waterline visual regression

[Before](r23/visibility/lift-full.png) · [without the water](r23/visibility/lift-no-water.png) · [fixed](r23/visibility/lift-contact2.png).
The cut across the lower third traced to the underwater ends of the
headland and pier. Extended both below a sloping bed. A second dotted
line at the foam came from comparing FP16 linear depth against full
precision water depth. Allow one FP16 ULP at the contact for the
opaque sample behind the water. A thinner flange bevel and a positive
bearing under the deck reduced bright pinpoints below the upper chord.
### Scale, order and asset checks

- [Visibility Lab](../../tools/src/visibility_lab.str) / [matrix](r23/visibility/matrix.csv).
  4,680 headless frames at 640 × 360. Four timing frames per case,
  one pipeline statistics frame. Direct reference, CPU frustum serial,
  four-worker jobs, stable compute, depth and hinted depth. Wall is the
  nominal width of the object distribution covered in view zero. The
  second camera translates 0.64 m. Primitive and shader counts cover all
  passes and include the wall and final screen draw. Timings include
  retrieval, exclude hashing. All RGBA hashes matched after fixing a
  100K high-overlap failure from reordering near-equal depths. Hash
  regrouping now requires separate `reorder_opaque` consent. Stable
  packets coalesce only adjacent runs. The shuffled Study opts in.
- At 10K objects / 10M source triangles / high overdraw / 95% wall,
  one view, median GPU 4,070 µs direct, 2,734 compute and 376 depth.
  Frame medians 5,960 / 4,517 / 2,251 µs. Without a wall the depth
  route adds work (2,728 vs 2,687 µs compute). Prefer current depth for
  dense, heavily occluded districts with explicit large opaque blockers.
  The hint path can save a depth prepass on disocclusion but CPU bounds
  often outweigh the benefit. 1M placements bypass indirect compaction
  above 262,144 per view. Direct high-overlap median 94 ms including
  staging and synchronous readback, GPU 30 ms. This is a scaling limit.
- [Static groups](../src/assets/district.str) cook full and proxy ranges
  in one slot. The crossing uses 44 gussets with separate child identity
  and a 35 mm deviation allowance. The [pack](../src/assets/bundle.str)
  stores this .s3d and four STP1 arrays as independent checksummed ranges.
  Run Observatory `--cook` to write `crossing.s3pk`. Use `--stream`,
  `--medium` or `--tight` for shared geometry and texture limits.
  Mirrored cameras now carry the water height so submerged geometry
  cannot occlude the opposite half-space in planar captures.
- [Offline block tests](block_probe.py) / [data](r23/visibility/codec.csv).
  GTX 1070 advertised sampled, linear-filterable optimal BC6H and BC7.
  Independent decoding of the crossing's RGBA8 base-height page gave
  BC7 basic mean absolute byte error 0.396, p95 1, peak 25. 27 alpha
  samples crossed 128. The unsigned half-float light fixture gave BC6H
  basic MAE 0.00109, peak 1.875 at 6× compression. No new runtime
  codec dependency. Keep packed data exact and preserve high dynamic
  range sources for lighting. Timings here overlap a GPU sweep.

### D · Animation contract

[glTF 2.0](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html#skins)
and the Strata anim handoff define the boundary. `skin.influences`
validates all sets before reduction. Strict rejects excess weights,
TopFour returns discarded weight. `import_scene_clip` validates per-node
target counts. Seven skin and six interchange tests passed in both
modes, including mirrored and singular tangent frames and preflight of
short output and palette slices. The .sanim encoding has not changed.

[CPU client](../../tools/src/animation_lab.str) constructs the same asymmetric
fixture as embedded glTF and GLB, then packs the GLB and baked clip as
separately checked pages. 241 samples gave zero position and morph error
and peak angular error 4.22e-8 rad. The two rigs share authored joints.
The importer keeps node animation in authored index space, applies the
inverse mesh transform when computing a palette, and leaves positions in
mesh space. Five glTF checks passed in both modes. Supported geometry is
triangles in one embedded buffer. External geometry, multiple buffers,
unsupported required extensions and more than eight joint sets fail.
The existing static flatten/export path does not export animated scenes.

[Locomotion](../src/play/locomotion.str) drives the existing controller
from the clip and measures travel relative to support. The walk state and
gameplay markers run on simulation time. The camera never advances them.
[Stride tests](../../examples/observatory/src/stride_test.str) passed in both
modes. The wall stopped a 1 m/s requested stride at 2.28999 m. Four events
survived skipped and repeated draws. A foot lock tracked the translating
platform at 0.35 m/s. The example targets flat, translating supports.
Run [rig_view](../../examples/observatory/src/rig_view.str) for interactive
orbit, zoom, pause and single step. The 72-frame window smoke and
[offscreen stride](r23/animation/stride.png) and [opposite plant](r23/animation/plant.png)
passed sync validation. The same inspector, socket light, rotating receiver
and powered lift run at the crossing.

[Compute deformation](../src/gpu/deformation.str) stores two affine palettes
and signed target weights before the immutable rest data. Four u16 weights
renormalize on device. Both morph poses precede their respective skinning.
The shader writes current and previous streams, preserving indices. Shared
draws, shadows, motion and captures use those same vertices. A submitted
capture may complete the compute work but cannot advance the camera track.
An explicit cut, frame gap, slot/device change or return from invisibility
starts with current as prior. Supply a per-view serial and commit only on
success. Slots live to device teardown and cannot be replaced by static
uploads. GPU allocation uses the existing transfer batch, block heap and mesh
budget. Rebind animation after recreating a device. CPU clients can still
use `kit.anim.skin` and `Gpu.deform`. No automatic CPU substitution.

[Rig Lab](../../tools/src/rig_lab.str) compares both streams to CPU over
33 frames, then switches two views for nine submissions. Mirrored tangent
signs matched, max frame/position difference 2.89e-5 under 5e-5, no validation
errors. Moving immutable input from host-coherent to local memory dropped the
10,642-vertex viewer median from 127.5 to 35 us over the last 48 frames.
The stride PNG hash matched. A vertex-stage implementation remains unmeasured.

[Formation](../../examples/observatory/src/formation.str) at 640×360,
24 warmups + 120 samples, synchronized offscreen, one exploratory run per
case. [Medians, p95, work counts and hashes](r23/animation/formation.csv).
One agent took 89 us GPU. On 256 agents with 2,010,112 shadow triangles,
unique direct took 5.684 ms, compute packets 7.521 ms. Eight shared local
poses brought direct to 2.270 ms, with 133 us deformation. Independent
controllers emitted 1,184 markers in each. Direct, shared and packed
final images matched exactly at both 32 and 256. Keep direct for short
runs. Distance throttling alone reduced compute packet time to 6.622 ms,
but changed the image, so it stays optional. Time-critical simulation
still runs every tick. These are GPU timings, not queued rates.

## Vegetation and mixed passes · D

[Garden](../src/terrain/ecology.str) uses `kit.procgen.sample.Cells`
and the hybrid field at the selected floor. Standalone Strata tests
`procgen_cells` and `texture_cutout` and [ecology checks](../../tools/src/ecology_checks.str)
passed on both compiler backends. [Terrain Lab](../../tools/src/terrain_lab.str)
uses the same edit/undo halo and keeps the L overlay as the box reference.
Nine Vulkan validation shots held 271 mesh slots through carve and undo.
Cosmetics have no collision or navigation ownership. The vertical search
samples every 12.5 cm within 128 m. Thinner surfaces can escape it.

[Botany](../src/mesh/botany.str) uses metre-scale branch geometry, foliage
clusters and a far crown. [Wind](../../shaders/wind.glsl) takes the
submitted clock, world-space weather and two local movers. Shadow, motion
and colour use the same world displacement before camera subtraction.
Flexible surfaces opt out of rigid clusters and static occluder selection.
Use `upload_cutout` with a matching alpha cutoff for coverage mips.
Use `palette.Definition.cutout` for the retained 0.5 threshold.
[Forest bench](../../tools/src/forest_bench.str) ran the sync validation
smoke, then `--full` without validation for 2,160 measured and settling
frames. [Motion](r23/forest/motion.csv) checks repeat hashes, pauses,
movement, a second view and cuts. Near, medium and distant silhouettes
covered 7,360 / 7,218 / 7,258 pixels at the reference orientation.
[Ground shadow](r23/forest/shadow.csv) compares the same scene toggling
casting and counting green losses over four codes outside the trunk
strip. The distant version lost 38% of the footprint and 31% integrated
contrast. Keep it away from focal objects. Texel coverage cannot preserve
all subpixel detail or the last 1×1 level.

[Placement and frame results](r23/forest/stands.csv) include 10K, 100K
and 1M lattice candidates, separate 100-cell scratch tiles and a fixed
74 m working radius. The full million-cell scan took 390 ms on one CPU
thread, for offline generation only. 577,487 candidates passed spacing,
733 trees were resident. In the 640×360 ground view, full geometry
(mode 0) submitted 1,466 trunk and crown instances. 424 survived frustum
selection, 308,512 colour and 889,836 shadow triangles. GPU median was
2.690 ms. Medium cards (1) took 1.430 ms. Distant panels (2) drew only
7,332 colour triangles but invoked 5.40M fragments across passes.
Distance bands (3) took 1.070 ms, 45,108 colour and 125,408 shadow
triangles, 3.35M invocations. Thinning distant trees (4) took 0.959 ms
and changed density. Frame zero collected statistics. Medians use the
last 40 of 48 frames per camera including the moving road segment.
These are synchronized exploratory timings. The fixed stand isolates
draw cost. Terrain Lab moves a ring of terrain cells. The Observatory
keeps a distant canopy as described below.

[Observatory](../../examples/observatory/src/windbreak.str) now plants
150 pines with six branch layouts on the exact triangulated ridge.
The [initial capture](r23/forest/before-ridge.png) caught an invalid
borrow after growing the part list. Building the ridge while the part
pointer is valid restores the ground in [balanced](r23/forest/balanced.png)
and [high](r23/forest/high.png). The GPU generic fragment changed two
water pixels by one code in the lift view. Single sky and ocean draws
now retain their specialist shaders and original rows. All [eight image
hashes](r23/forest/comparison.csv) match between direct and compute.
Validation also passed high, stream, tight and medium runs.

`Library.occluder` opts static geometry in before publication.
`Timeline.export_routes` records [direct](r23/forest/direct.csv) and
[packet](r23/forest/packets.csv) paths by parent frame, view, submission,
pass and capture face. Indirect means submitted candidates before GPU
rejection. Shadow counts sum the independent frusta. Frame one used six
occluder draws, a 1,229,008-byte pyramid, 325 indirect source and motion
instances, two specialists, 714 direct caster instances and 273 indirect
mirror instances. The mirror builds its own list without the main depth.
Keep direct as default based on the earlier visibility matrix and the
cost of losing cluster selection on mixed scenes.

## District delivery and binding measurements · C

The [cook](../../examples/observatory/src/dockyard.str) records mesh
generator, recipe bytes, material revision, resolution and source
dependencies. `--cook` publishes via sibling file and rename.
`--stream` opens [pinned directories](../src/assets/storage.str), validates
the coarse fallback and rebuilds missing or stale files. It reads 1,718,299
of 4,511,771 bytes including both geometry levels. Geometry is CPU
resident and GPU streamed. Strata `kit.texture.pages.tail`
read each requested slice contiguously with per-mip verification.
[Transfer](../src/assets/transfer.str) retains a task-owned arena under
a shared limit until owner release. No GPU pointers cross threads.
Late, changed-device and damaged results cannot replace a valid level.
A corrupted high-detail range keeps the coarse level until recooked.
Use `--cook` to repair such a file. The single-owner loader does not
coordinate multiple processes writing the same cache path.

[District samples](r23/residency/district.csv) include 60 KB, 230 KB
and 4 MB limits. Two [pressure runs](r23/residency/revisit.csv) of
[Transfer Lab](../../examples/observatory/src/transfer_lab.str) used
a single shared worker, 320×180, device recreation during a request,
a deliberately damaged file, repeated near and far travel, reversals,
paint edits, a second view, a zero budget interval and upload refusal.
Zero holes inside the conservative plate region. Every return to the
same near view and mip matched its hash. Full detail on all 512 final
window ticks per run. Both ended at 2,804,388 texture bytes, no retired
descriptors, no outstanding leases. The I/O column charges aligned
staging sizes, not physical disk traffic. The corruption case accounts
for one intentional failure per run. Timing includes readback and
excludes pipeline validation, with a separate sync-validated smoke.

[Binding Lab](../../tools/src/binding_lab.str) uses an opt-in Vulkan 1.2
device after querying loader version, physical version, limits and
nonuniform sampled indexing. Production used Vulkan 1.0 for these measurements. The test
[shader](../../tools/src/binding.comp) samples four RGBA layers eight
times over 512², including divergent indices. [Three runs](r23/residency/binding.csv)
of 24 warmup and 120 samples each produced identical 1 MiB readbacks.
Median of run medians was 383 µs for a portable array, 1,016 µs for
four dispatches with separate descriptors and barriers and 349 µs for
nonuniform indexing. The last advantage is smaller than inter-run spread.
Keep portable arrays with immutable descriptor replacement and shared
paint. `STRATA3D_MINIMAL_DEVICE=1` did not request indexing. This is
an isolated texture access test, not an estimate of full-frame speedup.

### Deformation reuse experiment · R3.5

[Reuse Lab](../../tools/src/reuse_lab.str) uses the [same GLSL](../../shaders/deform.glsl)
as the compute pass. Four influences, one morph, fixed indexed meshes,
one, three or seven vertex visits. The last includes colour, velocity,
depth, three shadow cascades and a mirror. Vertex and compute paths
both consume the attributes needed for each pass. Raster discard isolates
vertex work. Both paths use storage fetches and exclude shared palette
transfer. [Three interleaved runs](r23/animation/reuse.csv), 24+120 pairs
per configuration. On 33,153 vertices a single visit took 38 µs in the
vertex shader versus 112 µs with compute. Seven visits took 186 versus
170 µs. At 561 vertices even seven visits favoured vertex deformation
(9 versus 13 µs). Keep compute as the shared multipass path with dirty
pose reuse. This does not establish a win for tiny independently posed
meshes. The vertex alternative is an experiment only. The GPU rig test
retains a CPU oracle including mirrored frames and rejects double values
that would overflow GPU storage before changing the palette.

## M3 · Measured material and light response

### M3.1–2 · Reference, compensation and filtering

[Light Lab](../../tools/src/light_lab.str) samples linear FP16 before display.
The [CPU regression](r23/materials/before.log) showed up to 0.197 probability
mass discrepancy. `kit.openpbr.bsdf` admitted thick refraction through the
back of a microfacet that its sampler could never choose. The correction
also preserves transmissive proposals beyond the smooth critical angle and
fixes the conditional PDF. Re-render offline transmission references.
The [60-case independent solid-angle grid](r23/materials/sampler.log) now
differs from sampling by at most 0.00378 energy and 0.00595 density integral.
Doubling from 8,192 to 16,384 directions changed energy by at most 0.000655.
All eight OpenPBR suites passed both modes. The kit coverage matrix now
separates the full evaluator, footprint approximation and raster routes.

Regenerate the FP32 table in Strata with `python kit/openpbr/generate_energy.py`.
The grid uses [GGX visible-normal sampling](https://jcgt.org/published/0007/04/01/)
and the optional [separable multiple-scattering model](https://google.github.io/filament/Filament.md.html#materialsystem/improvingthebrdfs/energylossinspecularreflectance).
Run [material_report.py](material_report.py) with the directory containing
ClusterLab's `cluster-long.csv`. Independent mid-cell integrations with
32,768 samples had absolute directional energy errors 0.000463 mean,
0.00115 p95 and 0.0250 peak. The Schlick edge moment gave 0.000323,
0.00107 and 0.0177. Keep `Gpu.multiscatter` opt-in per view. It targets
isotropic Schlick lobes. Layered film, anisotropy, weighted or tinted
specular keep the original evaluator. Indirect diffuse excludes the
specular compensation. Direct plus constant environment on tinted metal
with screen GI enabled exposed [false darkening at grazing](r23/materials/grazing-before.csv).
The fixed 5% fallback rejected a planar slope. Test affine reciprocal depth
and account for reduced-depth footprint uncertainty. Peak combined HDR
error fell from 0.471 to 0.000855 in the [repeat](r23/materials/light.csv).

The normal variance mip path remains in `kit.texture.bake`. At runtime,
`specular_filter` now integrates variance in squared GGX slope scale.
In a moving 48-frame highlight the [earlier filter](r23/materials/initial-light.csv)
gave a coefficient of variation 0.566 against 0.574 off. The new result
is 0.148. Mean flux 550.2 compares with 538.93 from 16×16 pixel integration,
538.79 at 8×8. Residual variation remains visible. No supersampling claim.

### M3.3–5 · Material and emitter limits

The [adapter](../src/materials/openpbr_adapter.str) keeps opaque rejection.
Use `slab` for parallel interfaces with exact dielectric Fresnel, Beer
attenuation, internal reflections and a single inside exit with TIR.
Refraction uses the opaque background, foreground tap rejection and
depth-sorted alpha. Reflection uses an analytic sky. Overlapping sheets
cannot trace one another. `bind_diffusion` splits energy with the kit
diffusion disk or the thin-sheet anisotropy rule. This local approximation
has no cross-pixel transport. Backlighting handles distant and punctual
sources. Use the existing CPU medium contract for participating media.
[Light Lab](r23/materials/light.csv) found 0.000475 peak slab error and
0.000055 for direct fabric and thin scatter, including a black intervening
layer, opacity, TIR, foreground rejection and thickness changes.

[Rectangle lighting](../../shaders/lighting/rectangle.glsl) follows
[transformed cosines](https://eheitzresearch.wordpress.com/415-2/).
[fit_rect.py](fit_rect.py) produces original FP32 inverse transforms by
Hellinger fitting with a sphere and visible-normal mixture. Set STRATA_HOME
and install NumPy and SciPy for the offline scripts only. Both tables use
32×32 entries, perceptual roughness 0.055–1 and grazing-concentrated angles.
Together they occupy 32 KiB per participating view, uploaded on first use.
Clip both the physical and transformed horizons. Against 256² area
quadrature on 60 near, distant, grazing, partly clipped and reversed cases,
diffuse peak was 0.000114. Glossy mean was 0.00703 and peak 0.05633.
Rectangle response uses isotropic base parameters and centre visibility.
It approximates extended lobes and does not integrate spatial occlusion.
`LightComponent.Rectangle` stores radiance and full dimensions in metres.
`emitters.rectangle` accepts flux and half axes.

[Photometry](../src/core/photometry.str) supports this [LM-63-2002 layout](https://docs.agi32.com/PhotometricToolbox/Content/Open_Tool/iesna_lm-63_format.htm),
Type C, TILT=NONE, dimensions in feet or metres. Only 0-origin horizontal
tables spanning 0°, 90°, 180° or 360° are supported. Integrate piecewise
linear candela times sine analytically. Normalize the 65×64 GPU table to
unit flux and reject resampling loss above 5%. `Rig.photometric` takes
RGB flux. Up to 16 slots cost 33,040 bytes each including the 64² projected
linear mask. Missing slots use isotropic flux and increment a counter.
[Test fixtures](../../tools/src/photometry_checks.str) cover units, symmetry,
malformed files and excluded revisions. The GPU orientation ratios were
2.27857 and 0.82218 versus 2.27842 and 0.82224. Both black and out-of-range
cookie samples measured zero.

### M3.6 · Light assignment

`lighting.Scene` and `Light` retain the old 128-source CPU layouts.
`Renderer.lights()` and the retained scene now expose `lighting.Rig` with
256 `Emitter` slots. Typed clients can load older packets with `Rig.load`.
Regenerate the shader pack and recompile consumers together.
The [96 validation cases](r23/materials/cluster-audit.csv) matched linear
HDR byte for byte. Requests for 260 accepted 256 and reported four
rejections, separate from unshadowed sources. No per-cluster truncation.

[Cluster Lab](../../tools/src/cluster_lab.str) with `--bench` disables host
readback. The synchronous offscreen path now waits for its own fence.
[Three interleaved repeats](r23/materials/clusters.csv), each with 24
warm and 120 measured frames at 192×108, isolate assignment overhead.
Kind 0 overlapping points, 1 spot, 2 panels, 3 distant, 4 out of range,
5 mixed. Routes 0 explicit, 1 single mask, 2 paged. At 128 overlapping
points the medians were 201, 334 and 468 µs. With 256 panels including
eight local ones, paged cost 439 versus 564 µs explicit. With all outside
range it cost 193 versus 305 µs. Keep the one-page path through 128
and add a second only for overflow. These small-target timings include
pipeline differences and do not establish a universal crossover.

### M4.1–2 · Shadow placement and reuse

[Selection](../src/core/shadow.str) still starts at one sun, eight projections,
2048×1024. Set `g.shadow_order` before submission. `stable` is a unique nonzero
light ID or zero for source order. The [allocator](../src/core/shadow_layout.str)
uses physical 128–1024 tiles. Budgets include the inset guard. Set `adaptive`
to rank local sources by radius/distance within priority and allow resolution
demotion. `g.shadow_assignments` is indexed by submitted light and zero means
unshadowed. `g.shadow_slots` counts projections. `unshadowed` in the frame log
includes disabled and denied sources when the atlas runs. Placement persists
per view. The dirty cache checks physical coordinates, lens and caster revisions
on every reuse and discards speculative entries on failure.

[CPU tests](../../tools/src/atlas_checks.str) passed both modes. [Optics Lab](../../tools/src/optics_lab.str)
matched 32 forced frames, including 45 partial projection updates.
[Atlas Lab](../../tools/src/atlas_lab.str) compared linear RGBA16F hashes on 144
frames per mode under synchronization validation. One or eight moving balls,
a thin panel, opacity change, removal, camera fit, distance fade, bias, PCSS,
contact, proxy threshold, changed sun and 1 mm near clip. The pressure route
uses two suns, three moving cubes and six spots through index 132, then
disables a cube and fills with more spots. All 32 projections run. Full and
swept redraws agreed exactly. See also the skinned, wind and streamed trials.

Rejected separate static depth for production. `shaders/build.ps1 -SplitDepth`
enables the extra sampler reads and the experimental `shadow_static_count`
prefix. Rebuild Atlas Lab afterward and restore the regular shader pack when
finished. This doubles the atlas height and takes the larger reverse depth
before filtering. The split cache matched a forced split redraw exactly.
Moving the dynamic viewport down 1024 rows changes raster rounding on
[4 of 144 frames](r23/shadows/split-errors.csv), worst peak 0.02149,
worst mean absolute max-channel error 0.00000457. No identity waiver.
[No-readback runs](r23/shadows/routes.csv) with `--time`, 320×180, four
cascades, 24 warm and 120 measured frames × three rotated repeats. Pooled
median GPU µs for one mover were 141 full, 124 dirty, 177 split. Eight movers
cost 144, 130, 182. The split route saved caster triangles at the cost of
16 MiB and more receiver work. The ordinary pack omits the extra sample.

### M4.3–5 · Captures, reflections and water

[Local ownership](../src/core/reflections.str) supports eight independent
slots. A [schedule](../src/render/capture.str) allows one face per tick,
with pixel and storage quotas, deadlines and lateness counters. Missed ticks
or excess demand can exceed the requested age. Assign stable owners, freeze
the box across six submissions and revise on discontinuities. Release or
switch to another slot to change resolution. Shared fenced scratch grows to
the largest view. Consumers select two overlapping parallax-corrected boxes
and one planar camera per view. The legacy `step` uses slots 0 and 1.
[Filtering](../../shaders/probe.comp) now keeps sharp HDR levels at native
resolution down to 32 before the common weighted 16-to-1 rough levels.
The CPU bake format remains 16. [Reflection Lab](../../tools/src/reflection_lab.str)
tested all six sizes, pressure, invalidated partial refresh, failed callbacks,
exclusion, mirror clipping, skipped frames, overlap, unrelated-slot stability,
trim and device replacement. [Submission trace](r23/optics/reflections.csv)
includes filtering on the final face. A 128 cube uses 1,855,584 bytes and
a 512 plane 2,097,216 before scratch and per-view copies. The original
36-submission Study rig also passed.

[SSR](../../shaders/environment.glsl) requests incident radiance and two depth
reductions independently. It selects forward when the opaque surface needs
the prepass. There is no AO gather on the trace-only route. The debug channels
are confidence, log hit distance and roughness. Single-sample TAA stores
3/5/3 bits for the strongest hit in opaque history alpha. A changed hit
reduces or rejects [history](../../shaders/temporal.frag) after depth and
velocity checks. The alpha pass restores coverage before transparency or
grading. This costs a composite on a frame without transparency. MSAA and
world signs keep conventional coverage and skip tagging. The temporal colour
is shared, so a bad hit also rejects the underlying colour history.
[Trace Lab](../../tools/src/trace_lab.str) at 321×181 checked thin emitters,
disappearance, high roughness, a glossy coat, cuts and enabling GI after an
SSR-only frame. [Modes](r23/optics/trace.csv) 0 off, 1 debug, 2 trace, 3 coat
debug, 4 temporal, 5 temporal plus AO/GI. Inspect the fixed receiver rows.
A bright column raised red energy from 6095 to 7745. Offscreen it returned
to 6095. The expected offscreen solution comes from the planar or probe
sample. SSR sees only opaque diffuse radiance and emission.

[Ocean Lab](../../tools/src/ocean_lab.str) uses the real fragment surface
and a separate CPU inverse query. [96 optical-axis samples](r23/optics/ocean.csv)
in both grid densities stayed within 1.94 mm height and 0.00112 unit-normal
distance. The 0.2 mm camera crossings had zero quantized height step. The
separate compute check sampled 32,768 vertices out to 320 m, with maximum
58.1 µm position and 0.0000141 normal error. Motion now follows rest positions
through the prior submitted wave time. Waterline blending uses the displaced
surface at the eye. The eight wake slots previously overwrote four packed
cloud-shadow rows. The regression fills every slot, checks each packed word,
spawns 192 deterministic spray particles, checks expiry against a dry
reference and traverses the surface with finite HDR and motion output.

In the under-bridge view the fallback sampled dark sky below the horizon.
[Before](r23/optics/fallback-before.png) and [after](r23/optics/fallback-after.png)
show the secondary-reflection approximation. In x 300–609, y 416–500 the
count of pixels darker by >35 luma codes than both vertical neighbours fell
from 332 to 3. The [planar view](r23/optics/approach.png) now distorts
along both screen axes. Observatory uses 256 or 512 planar pixels per side.
The eight direct and packet views matched exactly.

### M4.6 · Particle decision

[Particle Lab](../../tools/src/particle_lab.str) first measured CPU steps,
birth, curves plus construction, stable merge, packing into the upload range,
draw cost and two coverage levels. The pre-trial 8192 capacity run took
294 µs to step, 503 to construct, 635 to sort and 44 to pack at small radius.
`alpha_sort_us` now isolates the sort. `alpha_pack_ns` times the ordered
write. At capacity most burst attempts are rejected.

The [device experiment](../../tools/src/particle_device.str) dispatches
[simulation, stable scan, seeded birth, sorted merge and expansion](../../tools/particle_trial.comp)
directly into a Vulkan indirect command and 112-byte sprite stream.
`--verify` copies device state for each of 576 frames and checks floor
collisions, rejected births, expiry, random sequence, survivor order, depth
order and all 28 quad fields. [2,094,456 quads](r23/optics/particle-check.csv)
had maximum scalar error 0.00000459 against the double CPU reference.
2,558 ranks differed at near ties within the 0.00002 depth threshold.

[Paired 640×360 runs](r23/optics/particles.csv) use 24 warm and 120 measured
frames, three repeats, no readback. Path 0 is CPU, 1 is live GPU, −1 marks
unread device counters. At 512 small particles wall median fell from 496 to
443 µs. At 8192 it fell from 2008 to 504 µs and with wide coverage 2034 to
579 µs. GPU time increased from 103 to 126 µs and 126 to 198 µs respectively.
This supports a dedicated GPU path for dense effects. Keep this specialized
single-emitter, fixed-camera experiment in tools. General mixed materials,
arbitrary curves and exact replay still use the CPU pool. No diagnostic
compute module is embedded.
## F · R5 · Camera-independent diffuse lighting

### R5.1–2 · Reference and query

Run [gi_reference](../../tools/src/gi_reference.str), [gi_image](../../tools/src/gi_image.str)
and [gi_lab](../../tools/src/gi_lab.str) into `reference.csv`, `gi-image.csv` and
`gi-lab.csv`, then `python engine/benchmarks/gi_report.py build/renderer/r23`.
The [fixtures](../../tools/src/gi_scene.str) use metres, linear source radiance
and a fixed exposure, with an off-camera emissive wall. A spherical spiral
evaluates 65,536 directions per [point](r23/gi/reference.csv) and 8,192
per image pixel. Sensor output is E/π before albedo. The ordinary receiver
multiplies it by 0.8. No tone mapping participates in the metrics.

[SH2 and moments](../src/core/irradiance.str) use the approach of
[Majercik et al.](https://jcgt.org/published/0008/02/01/) with
[distance-aware interpolation](https://morgan3d.github.io/articles/2019-04-01-ddgi/algorithm.html).
The engine stores cosine-convolved coefficients. Nine
padded RGB rows take 144 bytes versus 96 for an ambient cube. Over the 90
probes SH2 RMS RGB norm was 0.03001 versus 0.03478 at equal 16² face sampling.
Each cell adds 96 directional moment pairs and two metadata rows, 944 bytes
in total. The shader and CPU use the same bin orientation, 0.075-cell
normal bias and trilinear query. [Clearance-aware weighting](../../shaders/lighting/irradiance.glsl)
reduced the wall RMS from 0.06624 to 0.03532 baked and 0.05328 to 0.02964
live [versus unconditional facing weights](r23/gi/error-bias.csv).
The outer quarter-cell fades to the next level. The original half-cell
fade leaked 15% sky into a sealed two-cell-wide grid. Both final paths give
exact zero at all 1,024 sealed-room pixels. A missing page intentionally
admits coarse or sky light. Provide coarse coverage before entering a room.

![Wall, sealed room, door, strip, blocker and sky](r23/gi/irradiance.png)

Rows show reference, baked, raster, then the two RGB error norms in false
colour. Display gamma 2.2. [Linear errors](r23/gi/error.csv) include
worst-case shader versus matching CPU query under 0.0005. The larger
reference errors include angular truncation, sampling and spatial bias.
Small bright strips remain a difficult case.

### R5.3–5 · Sources, lifetime and scheduling

* [S3GI v1](../src/assets/lightmap.str) has a 128-byte header and checked
  960-byte cell pages. Supply independent material, lighting and geometry
  revisions. `gi_query room.s3gi -1.75 1.5 0 1 0 0` reads the eight neighbours
  on CPU. [Tests](../../tools/src/gi_checks.str) cover stale dependencies,
  corrupted pages, embedded and relocated probes, alternate views, boundary
  interpolation, scrolling, large light changes, quota and teleport.
* [Software tracing](../src/assets/transport.str) uses the spatial BVH
  or signed box distance for compatible scenes. The BVH rebuild median was
  3.5 µs for the small moving fixture. Six 16² faces took 1.007 ms BVH and
  2.475 ms SDF median on CPU with identical sampled colours. There is no
  general mesh ray backend here. Use raster for arbitrary visible meshes.
* [Raster](../src/render/diffuse.str) submits at most one 16² face per job
  per tick. Supply opaque, non-recursive geometry. It records direct diffuse
  and emission plus radial depth, with constant incident sky for misses.
  It deliberately omits secondary transport, shadow-map generation and
  captured specular. Thin and animated occluders can differ between faces.
  Mark discontinuities. The previous cell remains available until the fence
  and all six faces complete. Each [run](r23/gi/cost.csv) interrupted face
  three, discarded one partial job and completed 98 probes in 591 submissions.
  With validation and explicit waits this took 219–253 ms per grid, with
  12,288 bytes of staging and six ticks per uninterrupted publication.
  The 64² CPU bake took 0.56–1.42 s, the page save and reload 1.35–1.46 ms.
  `settle` waits explicitly for deterministic stills only.
* [Cascades](../src/assets/volume.str) share a hard per-view ray update
  quota. The outer level gets every fourth opportunity. Dirty regions
  prioritise nearby receivers. Explicit sun or geometry edits bypass history.
  [Field.bind](../src/gpu/indirect_field.str) copies changed probes into a
  view-owned snapshot. Supply a fresh nonzero owner for a replacement field.
  An edit uploads 1,040 bytes, no edits 96, scrolling republishes the moved
  lattice. The GPU cursor advances only on submission. Keep this opt-in.

### R5.6 · Energy and transitions

[Modes](r23/gi/sense.csv) are off, baked, raster, screen-only and combined
(0–4). The world field replaces the environment diffuse term. GTAO attenuates
the open contribution. The screen share scales bounce in obscured sectors.
Without AO the share instead selects a convex mix. Specular, coat, direct
and emission keep their own responses. Debug 1–5 displays E/π, placement,
visibility rejection, minimum distance and age. For the offscreen wall,
screen-only and off both see 0.084 red from the default studio. Combining
with an empty screen preserves the baked result. Studio and Observatory
`--diffuse` run 45 and 48 real raster probes per view respectively, with
the original workloads still selectable. The shelter run is a static
lighting snapshot and must be invalidated for large weather or geometry edits.

![Opening and closing the door](r23/gi/door.svg)

The [120-tick route](r23/gi/route.csv) allows eight 8² software updates
per tick. At tick 24 opening the door produces 0.501 red at the station.
It holds 0.5064 with zero steady variation through the offscreen interval
42–77 versus reference 0.4839. On closing at 80 it falls to 0.0053 then
zero at 81. The neighbouring display pixel clears at 83. The coarse
fallback clears at 84. Eight edits cost 7,648 bytes in a stationary lattice.

### Image review

`Observatory --buffers` exports linear RGBA16F and motion XY plus prior
and current depth for each PNG. The light line on the west wall at (870,
232) in `boundary` has depth 34.22 m and RGB (3.94, 1.97, 0.79), matching
the strip lamp in front of the 37.84 m wall. Disabling TAA, indirect or
clusters preserves it. All eight PNGs match the unclustered and general
shader reruns exactly. Soft pier shadows and subpixel cables remain useful
quality targets. View switches and failed readbacks now invalidate all
three readback accessors.

## R6 · Participating media and weather

[Medium and slab oracle](../src/core/media.str) use metres,
linear incident radiance and inverse-metre coefficients. Independent
[OpenPBR comparisons](../../tools/src/media_checks.str) cover forward,
isotropic and backward scattering, thin paths and segmentation.
[42 GPU cases](r23/media/slabs.csv) including additive, over, distorted,
occluded and weighted layers stay within 0.00056 linear RGB distance.
The [per-view grid](../src/gpu/atmosphere.str) reserves 66,560 bytes plus
48 per voxel for two source banks and integrated transfer, 16 per cloud
ray. A power curve places slice boundaries. [Injection](../../shaders/inject.comp)
accumulates height fog, eight optional shapes, emission, density, sun and
up to 32 lights with atlas and cookie sampling. Rectangle emitters
currently contribute only to surfaces. [Integration](../../shaders/march.comp)
and [partial paths](../../shaders/lighting/media.glsl) terminate at the
visible surface, sky limit or transparent fragment. Additives receive only
attenuation. Refraction removes the foreground contribution before
reapplying it. Water uses a finite submerged path approximation. The
native HUD follows the display transform.

[Media Lab](../../tools/src/media_lab.str) compares 37 frames per setting
at 320×180 against 4px × 128 current-frame slices. [Timing](r23/media/timings.csv)
uses three interleaved runs at 960×540 with 24 warm and 120 measured frames,
without readback or validation. Columns give median microseconds and
[mean absolute linear error](r23/media/route.csv).

| Tile × slices | GPU | Inject | March | MB | Error |
|---|---:|---:|---:|---:|---:|
| 20 × 24 | 1782 | 48 | 12 | 1.56 | .003784 |
| 12 × 40 | 1920 | 162 | 30 | 6.98 | .001937 |
| 8 × 64 | 2346 | 525 | 84 | 25.13 | .001475 |
| 12 × 40 current | 1882 | 123 | 31 | 6.98 | .001762 |

Advected source reuse rejects world, camera, time, light, depth, shadow
and density changes. Lamp off/on, volume relocation and the cut at frames
12/20, 16 and 24 give zero difference from current at equal grid size on
each change. Steady motion error increased with reuse, so marine disables
it. The independent 2.2 reprojection experiment is preserved.
[Room diagnostics](r23/media/rooms.png) include opacity, inscatter,
rejection and shadow. Debug 5 exposes transmission.

The [sky march](../../shaders/cloud.comp) uses periodic kit.procgen
density and erosion with a sun march and its own ¼ or ⅓ linear resolution.
[Coarse-grid artifacts](r23/media/coarse.png) motivated the separate
[coastal path](r23/media/coast.png). Weather shares a 16² approximate
solar projection, advected between light and weather changes. Main-view
clouds use a single interval for partial intersections. Mirrors and probe
captures keep the layered sky. [Parallax, wind and low sun](r23/media/weather.png)
exercise [12 frames](r23/media/weather.csv), six shadow rebuilds, 139–148 µs
daylight cloud passes under validation and identical returns at 0/4/11.
Run `--media` in Terrain Lab, Effects Lab and Observatory for the validated
clients. [Report generator](media_report.py) reads the raw linear captures.

### R4.6 · Reversing through live stands

Run `--forest` on [Terrain Lab](../../tools/src/terrain_lab.str) and
[Observatory](../../examples/observatory/src/heath.str). Each route
covers a walk, a fast crossing and a flight followed by a reverse replay.
The 96 paired stations matched their placement ID digests. The 7×7 ring
in [Terrain Lab](r23/forest/terrain.csv) built 273 tiles and selected
431–853 plants, debris and rocks from 1,599–2,126 local records.
[Observatory](r23/forest/grove.csv) streamed 2,259 low plants and debris
into the retained world, retired 1,814 and returned to the initial 445.
139 skyline pines remain resident around the cleared [footpath](r23/forest/ridge-walk.png).
Total reservations stayed at 123,476,224 and 152,042,336 bytes respectively.
These CSVs include validation overhead, clock ramp, cameras and the rest of
each scene. Use the controlled forest trials above for foliage costs.

Image review found a [straight water cutoff](r23/forest/edge-before.png).
[Both sky paths](../../shaders/environment.glsl) now meet the analytic
sea-level intersection beyond the [last wave rings](r23/forest/ridge-flight.png).
Another [overhead capture](r23/forest/acne.png) showed false dark lines
which persisted with indirect disabled and disappeared without shadows.
[RELIEF](../../shaders/lighting/direct.glsl) bounds extrapolation on curved
terrain by local normal deviation and distance from the kernel centre.
Pixels with a mean channel loss over two codes versus no shadows fell
from 836 to 418 in (250,245,72,60) and 202 to 95 in (500,350,55,57).
[Some seams remain](r23/forest/relief.png) on sharp folds. Flat hard
surfaces retain the original plane correction. Trail markers now sample
the actual shoulder when the recipe changes.

## M5 · Temporal reconstruction and post processing

### Motion contract

[Vertex](../../shaders/motion.vert) and [pixel](../../shaders/motion.frag)
output RGBA16F. XY adds to the current pixel centre in upper-left raster
coordinates to give the last submitted raster position in the same view.
Right and down are positive. Includes both jitters. Z is previous positive
linear camera depth in metres and W is current. Require view history and
both positive depths. Zero previous depth rejects correspondence, zero
current depth means no surface. Never infer history validity from a zero
vector. First frames can carry a current pose in the previous slot. Use
`FrameStats.history`. A cut, resize, scale or projection change invalidates
the resolve. After a failed frame clear validity. Decode signed channels
with `capture.signed_half`.

Subtract old minus current jitter in input pixels from XY before dividing
by input/display scale. Each jitter in pixels is half the active extent
times its clip offset. The prior raster lookup for depth keeps jitter.
Rigid transforms use tracked IDs and asset generations. Morph and skin
use the previous successful deformation, leaves reuse submitted weather
and bends. Water follows the same world-space rest point through both
wave evaluations. Invalid sea clocks and outdoor sky reject. Transparent
glass and billboards depth-test against the opaque raster and composite
after accumulation. Their own colours never enter history. World signs
remain reactive through luminance changes. HUD text and icons are native.

### Tests and adoption

[Temporal Lab](../../tools/src/temporal_lab.str) checks projected movement
on a 2.75 m face, including camera-only, object-only, opposing motion,
stationary jitter and two ID discontinuities. [Reconstruction](../../shaders/reconstruct.frag)
uses jittered current samples, nearby foreground depth, unjittered display
history, moment and box clipping, reflection metadata rejection, velocity
and luminance reactivity and range-limited sharpening. [Diagnostic views](r23/temporal/views.png)
show 67%, trust and motion. [Worst frames](r23/temporal/worst.png) show
result, 2× per-axis box reference and 4× absolute difference in table order.
The [report](temporal_report.py) uses 48-frame 320×180 RGB sequences,
stationary standard deviation and motion-compensated residuals in the
moving face strip. The wire metric measures retained horizontal contrast.
[Full errors](r23/temporal/quality.csv) include trail, settling and local
overshoot. [Independent timing](r23/temporal/resolve.csv) uses 960×540,
three rotations of 24 warm and 120 measured frames without readback.

| Path | GPU µs | Resolve µs | Mean absolute codes | Static σ | Wire ratio |
|---|---:|---:|---:|---:|---:|
| Original | 1378 | 62 | 2.494 | 2.15 | 1.09 |
| Stable | 1415 | 99 | 2.357 | 2.16 | 1.10 |
| 50% | 607 | 132 | 3.766 | 2.52 | .45 |
| 67% | 836 | 134 | 2.874 | 1.68 | .55 |
| 75% | 966 | 136 | 2.602 | 1.57 | .61 |
| 100% | 1442 | 125 | 2.080 | 1.10 | .74 |

Keep the original default. The candidate softens thin silhouettes even
at native. 50% loses too much detail for a general preset. `g.raster`
opts in per view. Use full-size backing and set `feedback.scale` in
50–100. No extra history images. All six paths reserve 120,406,736 bytes.
The physical allocation stays fixed and the active raster, reduction and
gather extents change. A non-native backing, letterboxed scene, missing
pipeline or absent TAA producer falls back. The current conservative Hi-Z
path requires a full-size source. Native alpha, lens, metering, bloom,
grading and overlay follow the resolve.

[Controller](../src/gpu/resolution.str) uses only completed GPU samples,
a smoothed target, deadband, four directional samples, hold and bounded
steps. Enable profiling and `raster.automatic`. [Tests](../../tools/src/resolution_checks.str)
include stalled hosts, pending, hidden, oscillating loads and clamps.
[Two alternating views](r23/temporal/adaptive.csv) changed in opposite
directions through cuts and resize. Exposure is independent of raster
scale, and auxiliary captures no longer invalidate the main fog history.

[Separate sustained intervals](r23/temporal/post.csv) at 67% give 846 µs
grade only, 911 auto exposure, 881 bloom, 853 identity LUT, 906 shutter,
907 focus, 1017 combined. Pass medians for the combined interval are 62 µs
lens, 67 meter, 37 bloom and 34 display. `--post` checks identical hashes
for a native 144×32 kit.text label and icon across seven configurations
and 112 frames under synchronization validation. Run the default for
quality and `--measure` and `--grade` separately for timing.

### Finishing the lighting measurements

- M2.2. [Atomic-counter build](../../renderer-count.ps1) and [15-frame runs](r23/diagnostic/fragments.csv).
  Median 1,255,688 covered motion pixels in Study, 1,255,771 fused surface
  evaluations, 37,035,808 shadow comparisons. Forward added 1,771,475
  incident evaluations and reached 78,869,776 comparisons. 23 vs 24 set
  binds, both 15 pipeline binds. The separate instance workload shows the
  cost of many short runs. A cutout count includes opaque samples with an
  alpha test. The instrumented build measures work only. See the earlier
  panel and edited-instance analysis for queue stalls.
- M2.3. [Scalar trial](r23/diagnostic/scalar.json) on direct unmapped studio
  materials saved 111 µs source and 112 µs GPU on Study. Three 1080p images,
  HDR, depth, velocity, alpha and rejection hashes matched. Keep the split.
  Mapped and packed packets retain their shared shader. Two-sided and
  backface-culled variants preserve run order. Hybrid fog integration occurs
  in composition, so fog alone no longer requires the optical material.
- M2.5. [Horizon Lab](../../tools/src/horizon_lab.str), [wall samples](r23/diagnostic/visibility.csv)
  and [three-run medians](r23/diagnostic/horizon.csv) via [report](horizon_report.py).
  Compare the centre of a 257-square receiver against cosine visibility at
  ten offsets. The closed form assumes infinite range and a solid wall.
  Finite radius, distance fade, thickness and pixel coverage remain sources
  of bias. Mean absolute error 0.03435 raster and compute, 0.02411 high
  sample, 0.07891 sectors. Keep GTAO for solid occlusion. Disabled and
  bounce-only intentionally have no darkening. At 960×540 on this wall,
  14–15 µs reduction, 1,304 raster vs 1,360 compute, 3,442 high sample,
  352 half and 121 additional denoise. The world column includes forward
  shading and reconstruction. The wall fills the screen. Timings varied
  with external load. Retain both gather paths. Unlike the earlier Study,
  this case favoured raster. Fixed the receiver-plane uncertainty after
  fetching an exact sample, and initialized the half-resolution guard texels
  read by the quarter reduction at odd dynamic viewport sizes.
- M2.6. [Final startup series](r23/diagnostic/startup-final.csv). Embedded
  SPIR-V grew from 61 modules / 2,761,476 bytes to 70 / 5,245,092.
  First cold pipeline build 48.44 s, first GPU frame 21.43 ms. Subsequent
  cold app caches ~595 ms. Warm median 77.8 ms, zero cache bytes accepted
  from all six invalid inputs. Driver caches were not reset. Cold startup
  remains expensive. `STRATA3D_GENERAL_ONLY=1` masks optional hybrid
  variants during pipeline creation. Both windings require general and
  mapped standard. The rest fall back at bind time without recompilation,
  setting `timing.GENERAL_PIPELINE`. Compared with regular `--audit buffers`
  under synchronization validation, velocity/depth/alpha/rejection exact.
  One green code changed in one pixel in the last frame, HDR peak 0.00390625,
  mean ≤6.61e-10 and p95 zero, at most 11 pixels per frame (0.00054%).
  The general shader has different arithmetic from the specialized coat.

## G · Public settings and inspector

- M6.1. [Version four preferences](../src/core/settings.str), [per-view negotiation](../src/render/features.str)
  and [exerciser](../../tools/src/settings_lab.str). Three migration tests
  pass in both builds. Versions 1–3 retain existing choices and allow new
  authored effects. Reject bad sizes, fields, future versions, flag bits
  and checksums. `RenderSettings.scale` still controls window allocation.
  `mode` selects native, fixed reconstruction or adaptive feedback.
  `percent` starts the controller. `target_us` sets its goal. Without a
  timestamp source, automatic resolves to fixed. A missing resolve pass,
  disabled TAA or a reduced backing selects native. After selecting the
  view, use `features.apply` with `Options.overrides`, then inspect
  `features.status` after submission. Check `authored/allowed/supported/executed`,
  `quality/resolved`, `mode/percent` and reasons. Cost refers to the latest
  completed sample only if its revision and view match. Fullscreen and
  window placement remain host choices.
- M6.2. [Admission results](r23/settings/settings-lab.csv). A one-byte
  staging limit refused the initial mesh before publication. Repeated
  field and volume denial (bits 1024 and 2048) removed those imports and
  passes without altering author state. At 331×189 the successful view
  shared 17,088 field and 710,912 atmosphere bytes inside the light buffer.
  Both were deducted from the target charge. The cloud override removed only
  the cloud pass. Nine complete quads fit the 1 KiB shared-stream payload
  cap. The tenth was refused. Particles use frame-stream storage and have
  no additional dedicated reservation. Empty caches give no free credit.
  `stream_mb` caps dedicated transfer-source buffers. `upload_mb` controls
  per-frame transfers. Mesh and texture caps apply to logical resident data.
  Their physical totals include shared block storage or image intervals,
  padding and retirement, sampled on `Gpu.resources()`. In-flight is a
  subset. The global backing counter remains `FrameStats.reserved`.
  No summation with suballocations. Lower limits govern new admissions.
  Cached capacity persists until trim. Explicit `trim` waits for readers,
  drains staging and drops secondary views, grids and history. Captures
  have separate retirement via `trim_captures`. Pressure clears at 80%.
  [Scene Lab](../../tools/src/scene_lab.str) exercises failed target,
  history, palette and capture allocation with a valid 128px planar slot.
- M6.4–5. [Panel](../src/ui/options.str), [inspector](../src/ui/diagnostics.str),
  [input](../src/render/render.str), [Inspector Lab](../../tools/src/inspector_lab.str)
  and [Terrain Lab](../../tools/src/terrain_lab.str). F8 opens graphics,
  Tab cycles three pages, arrows adjust, R resets, Escape restores, Enter
  saves after a successful present. Click either half of a row to step.
  Device changes wait for confirmation. F9 cycles [frame](r23/settings/inspector-timing.png),
  [DAG](r23/settings/inspector-passes.png), [memory](r23/settings/inspector-usage.png),
  [draws](r23/settings/inspector-draws.png) and off. F10 exports. F6 cycles
  [clusters](r23/settings/inspector-clusters.png), [velocity](r23/settings/inspector-motion.png),
  [rejection](r23/settings/inspector-trust.png) and final. Motion inspections
  require TAA and a 100% backing. A separate diagnostic resolve preserves
  the original history. [150% scale](r23/settings/inspector-settings.png)
  with injected input, capture loss, cancel, recreation and software fallback.
  Terrain window smoke 30 frames, 120 simulation ticks, resize, edit and
  focus passed with synchronization validation. Device loss was simulated.
  [Diagnostic samples](r23/settings/inspector-lab.csv) show 8–16 µs
  overlay at 720×504. Validation was active. The timing ring and view
  graph are read independently and can be different submitted frames.

## H · Coastal Observatory

[Start and controls](../../examples/observatory/README.md) ·
[Source](../../examples/observatory/src/observatory.str) ·
[Poses and resource counts](r23/observatory/poses.csv) ·
[Comparisons](r23/observatory/checks.csv)

H1. Seed 142228769. The [original bridge](../../examples/observatory/src/crossing.str)
connects two [sculpted banks](../../examples/observatory/src/coast.str) with an
open road tunnel and a flooded gallery. The dish, dock, lift, workbench
and [hall](../../examples/observatory/src/hall.str) share a metre scale.
[Works](../../examples/observatory/src/works.str) reuses the rail generator
on the landing and stairs. The [actuator](../../examples/observatory/src/actuator.str)
replaces one moving cylinder with its detailed counterpart, checking the
logical instance and attachment transform. Flight and walking retain the
same site. Collision follows authored walkable surfaces. It does not
implement arbitrary dynamic collision or navigation.

H2. [Pilot](../../examples/observatory/src/pilot.str),
[native host](../../examples/observatory/src/visit.str),
[bookmarks](../../examples/observatory/src/logbook.str).
A repeatable 60 Hz route, walking, flight, manual time and weather, door
and lamp controls, graphics and overlays run on the same world. F5 reads
the active meter after completion. F7 restores camera, settings, adaptation,
simulation time and the event log, then starts a fresh image history.
The automated visit exercised actual window resize, minimize/restore,
a graphics rebind, save and restore in 22 iterations. This exercises the
command path. It does not assess how a human experiences the controls.

H3. See [per-frame submission](../../examples/observatory/src/station.str) and
[playback](../../examples/observatory/src/expedition.str). Over 446 moving
submissions, 411,610 indirect instance visits across passes, 246 submissions
with deformation, 331 with timed mirror work. Indirect visits fell to zero
in the direct control. Media injection, integration and cloud dispatches
were timed on all 446. Hall observations carry the field bit (4) with
the same field interface as Study `--diffuse`. A cached shadow or pose
can legitimately record zero work after convergence. The pose table
therefore reports both final-frame and settling-window peaks. R4 uses
the independent forest and Terrain Lab comparisons above. The high site
keeps full detail resident, while the balanced route exercises district
delivery. Independent fresh balanced cooks produced the same 4,511,771-byte
bundle, SHA-256 `c646a89f26cddd279b768565f5a95406172e58092da4c9908c19f0e4e7dce9a1`.
The initial range reads cover 1,718,299 bytes. Bootstrap is outside the
timed laps.

H4. Settled native 1280 × 720, 1 sample, eight accumulation submissions
after readiness and a new camera cut at each pose. Each cell opens a
lossless renderer image. Original renderer PNG hashes are in
the pose file. The checked-in PNGs use lossless recompression.

| Area | Balanced | Higher detail | Review |
|---|---|---|---|
| Dish and ridge | [Dawn](r23/observatory/balanced-dawn.png) | [Dawn](r23/observatory/high-dawn.png) | Dish silhouette, supports, weather anchoring |
| Bridge | [Crossing](r23/observatory/balanced-crossing.png) | [Crossing](r23/observatory/high-crossing.png) | Handrails, repetition, material seams and thin shadows |
| Hall | [Lamp off](r23/observatory/balanced-unlit.png), [on](r23/observatory/balanced-lamp.png) | [Open](r23/observatory/high-door.png), [closed](r23/observatory/high-sealed.png) | Contact, leakage, exposure, off-screen sources |
| Inspection rig | [Servo](r23/observatory/balanced-servo.png) | [Actuator](r23/observatory/high-actuator.png) | Joint clearance and platform edge |
| Water | [Spray](r23/observatory/balanced-spray.png), [dive](r23/observatory/balanced-dive.png) | [Arch](r23/observatory/high-arch.png), [inside](r23/observatory/high-cavern.png) | Foam, submerged rays and reflection |
| Storm | [Climb](r23/observatory/balanced-climb.png) | [Return](r23/observatory/high-night.png) | Second camera, mast silhouettes, night illumination |

[Transition sheets 1](r23/observatory/transitions-1.png),
[2](r23/observatory/transitions-2.png) and [3](r23/observatory/transitions-3.png)
sample -4, 0 and +4 simulation ticks around 18 marked events. Full
[moving image inventory](r23/observatory/motion-images.csv) and
[route samples](r23/observatory/motion.csv). Outside event windows playback
samples every twelfth tick. All 32 stills and 268 moving PNGs matched
direct submission bit for bit. The general shader control matched all
32 stills. Both FP16 buffers at every balanced pose were finite.
[Reproduce](observatory_report.py) using a common prefix for `--tour-buffers`
and suffixes `-high`, `-direct`, `-motion` and `-motion-direct`.

Review found supports hanging above the flooded opening, a platform edge
outside the foundation, [a route through rock](r23/observatory/tour1-dive.png),
[a dry-sky gap below the surface](r23/observatory/tour2-dive.png) and
[daylit water at night](r23/observatory/tour1-night.png). The remedies were
a transfer beam and rebased posts, a wider bearing and stairs, a clear
dive path, water extinction beyond the finite seafloor, and daylight
attenuation on the water and sky. The mirror now includes local lighting.
The wake ring reconstructs its full lifetime on seeks. The remaining
straight contrast edge below the [rock in the gallery](r23/observatory/balanced-cavern.png)
has continuous water depth across it. Screen-space transmission can
show the silhouette of submerged geometry too sharply. There is no
second layer behind that sample. Other limits include faceted distant
rock, repeating pines, thin rail shimmer, simplified foot contact and
the 512-pixel sun projection setting on both routes. The higher source
increases the initial tree mesh count from 42,028 to 126,178 triangles
and the initial site from 410,936 to 675,050 triangles. The live work
counts include instances and can exceed these source counts.

## Q1 · Reproduction

[Before inputs](r23/before/sources.csv) · [After inputs](r23/after/sources.csv)
· [Executable and driver identity](r23/after/identity.json) ·
[Suite counts](r23/after/suites.csv) · [Build data](r23/after/builds.csv)

Use PowerShell 7 with STRATA_HOME pointing at the matching source tree,
a release compiler, the Vulkan SDK, Python, NumPy and Pillow. Use fresh
names where snapshots already exist. The original build needs its A6
capture made before switching sources. Run from the engine root.

```powershell
./renderer-check.ps1 -EngineOnly -Endurance
./engine-build-bench.ps1 -Name release-builds
./renderer-snapshot.ps1 -Name release23
./build/renderer/release23/scene_bench.exe | Set-Content build/renderer/release23/transforms.csv
python engine/benchmarks/buffers23.py release-buffers base23 release23
python engine/benchmarks/control23.py base23 release23 replay-control
./build/renderer/replay-control/shaders/build.ps1
```

Build the control Study from the copied `examples/openpbr` using the
release snapshot compiler and kits. Run [renderer-sequence](../../renderer-sequence.ps1)
against that executable with `-Compare build/renderer/base23/Strata3D/build/renderer/reference/sequences`.
Run `-Extended` on the production executable without replacing any saved
reference. The control deliberately restores the old numerical models.
It is for comparison only.

The two snapshots both identify as Strata 1.8.0. Compiler hashes differ.
Use the recorded SHA-256, compiler and input tree together. Comparisons
span those complete builds. The included source manifests describe the
compiled snapshots. Subsequent report and harness changes include the
paired mixed-client selector, old numerical control and handling a
successful non-identical comparison exit code. No engine or kit binary
is inferred from a Git revision. The [final harness hashes](r23/after/harness.csv)
cover the scripts added or changed after the production snapshot.

| Client | Fresh / repeat / leaf / shared (ms) | Fresh peak bytes | EXE bytes | SPIR-V bytes |
|---|---|---:|---:|---:|
| Scene | 338 / 347 / 329 / 368 | 29,175,808 | 40,448 | 0 |
| Import, animate and cook | 1094 / 1184 / 1085 / 1217 | 90,341,376 | 238,592 | 0 |
| Study | 5002 / 5107 / 5141 / 5495 | 1,052,033,024 | 7,499,264 | 6,162,756 |
| Observatory | 5535 / 5503 / 5952 / 7734 | 1,079,721,984 | 7,821,312 | 6,171,256 |

[Build harness](../../engine-build-bench.ps1) and [linked program scan](linked_spirv.py).
Working set is sampled, build times are single runs with other validation
activity on the host. Edits append comments to private copies. The
headless clients contain no linked shader payload. [ABI check](../../renderer-abi.ps1)
validated 71 embedded modules and 15 surface interfaces. The 70-module
startup experiment above predates final shader specialization and water
fixes. The shipped 71-program payload is substantially larger. Budget
for compilation and cold creation when adding variants.

The layer check caught eight import violations. The CPU medium, probe and
sampling contracts now live in core. Transport, volumes and page storage
are in assets. The GPU copies an input lattice through a generic method
without a dependency on the spatial index or asset reader. The original
layer restrictions remain in force. The importer compared 241 samples,
peak angular error 4.22e-8 radians with exact positions and morphs.
33 Strata suites ran 122 tests per backend. The native workspace ran 229
tests. Another 120 checks ran per backend in explicit engine, client
and tool modules. These counts overlap. Native permits cached successes,
explicit suites use `--both --no-cache`.

## Q2 · Performance

### Fixed workloads

[Paired runner](pairs23.py) · [Input identities](r23/after/inputs.json) ·
[Individual launches](r23/after/launches.csv) · [Medians and ranges](r23/after/median.csv)
· [Transform updates](r23/after/transforms.csv)

`python engine/benchmarks/pairs23.py base23 release23 pairs23` runs each
case in the order AB, BA, AB. Each process warms up for 24 frames and
measures 120. Before each launch the runner checks the executable
digest. It records the snapshot identities and checks display identity,
ordered timestamp IDs 1–144, valid GPU samples, presentation and zero
readback, including alternating view IDs on the two-view sweeps.
Study reports wall percentiles for submissions 25–144. GPU and CPU
distributions are recomputed from those same numbered rows. Effects
reports wall durations individually and drains two more submissions.
The legacy Effects binary silently handles an unknown mode as normal.
The fourth effects case therefore uses the supplemental A6 mixed
client and verifies 128 actual combined submissions on both builds.
Timing runs exclude validation, pipeline statistics and capture
readback. Profile timestamps remain enabled. Times below are medians
of per-run percentiles. Ranges are maximum minus minimum across repeats.

| Suite and case | GPU median before → after (ms) | GPU p95 / p99 after (ms) | Median range after (ms) |
|---|---:|---:|---:|
| Fixed Study | 3.920 → 4.051 | 4.071 / 4.079 | 0.013 |
| Fixed denoise | 4.402 → 4.577 | 4.607 / 4.614 | 0.023 |
| Fixed conventional forward | 6.061 → 6.970 | 7.016 / 7.032 | 0.006 |
| Fixed visible water, hybrid | 4.775 → 5.164 | 5.217 / 5.228 | 0.003 |
| Fixed visible water, forward | 6.940 → 8.162 | 8.234 / 8.253 | 0.012 |
| Quality cascades | 5.230 → 4.677 | 4.706 / 4.716 | 0.003 |
| Quality penumbra | 6.318 → 5.926 | 5.972 / 5.989 | 0.003 |
| Quality filtered | 5.687 → 5.159 | 5.192 / 5.204 | 0.004 |

The 3.0 ms Study target remains open. The paired source pass moved from
1.865 to 1.922 ms and composition from 0.305 to 0.369 ms. Horizon remained
near 1.25 ms. None reached the proposed stage budgets. Idle CPU renderer
allocations stayed at zero in the steady Study. The light table and
metadata reserve another 12,912 bytes on this workload. Conventional
forward's source and world passes both regressed. A run with shadows
off still showed a 0.119 ms GPU delta. The effect exceeds repeat spread
and cannot be attributed entirely to shadow sampling.

Shuffled 10K wall medians in the packet suite were 2.261 ms direct,
1.125 ms indexed CPU and 0.891 ms compute. With the colour workload,
5.228 direct, 2.900 indexed and 2.477 compute. The copying route took
6.786 ms on that case, slower than direct. Keep a size threshold.
The tiny sweep favours CPU submission. Use [the separate matrix](r23/visibility/matrix.csv)
for actual occluders and changing cameras. On 100K independent roots,
idle had no visits or allocations and p50 below timer resolution.
At 1% edits, p50 was 0.295 ms for roots and 0.459 ms for shallow groups.
The same edit count on 64-deep chains visited 24,438 entries and cost
4.376 ms. Batch hierarchical edits where possible.

### Outdoor effects and disabled code

The comparison includes 102 cases and 612 launches. The CSV has 110
summary rows because four Effects cases each include glass and burst
breakdowns. No available workload counter differed across a case.
Effects reports fewer counters than Study. The [client](../../tools/src/effects_lab.str)
fixes the camera, seed and requested options. A clean reconstruction of
the supplemental older mixed client reproduced its executable SHA-256.

| Effects at 960 × 540 | GPU median before → after (ms) | GPU p95 / p99 after (ms) | Median range after (ms) | World before → after (ms) |
|---|---:|---:|---:|---:|
| Off | 0.267 → 0.269 | 0.275 / 0.276 | 0.000 | 0.038 → 0.038 |
| Normal | 1.420 → 1.751 | 1.853 / 1.891 | 0.017 | 0.874 → 1.186 |
| High | 2.356 → 3.672 | 3.732 / 3.757 | 0.021 | 1.697 → 2.704 |
| Mixed | 2.731 → 4.752 | 4.834 / 4.853 | 0.019 | 1.672 → 3.467 |

The mixed increase recurs during glass and the particle burst. Median
alpha cost changed by 0.008 ms. The world pass accounts for 1.795 ms
of the 2.021 ms total increase, with another 0.167 ms in the source
pass. Medians need not add. High and mixed enable probes, planar
reflection, filtered specular and traces. Mixed adds a layered stack
and shadows. The aggregate world timer does not isolate ray cost
from water shading or material selection.

A separate [compile-time experiment](dry23.py) runs with
`python -B engine/benchmarks/dry23.py release23 dry23`. Here **before**
is production 2.3 and **after** compiles `hasMedium()` to false in a
private build. Volumes were already switched off at runtime. Three
paired repeats per case gave the following results.

- [Study trials](r23/after/dry.csv) and [identities](r23/after/dry-inputs.json).
  Nine audited images across Study, forward and denoise were byte exact.
  Study composition fell from 0.367 to 0.303 ms. Forward changed from
  3.283 to 3.281 ms. Denoise fell from 0.713 to 0.682 ms. This explains
  the scale of the disabled-path penalty on Study, with little effect
  on conventional forward.
- [Effects trials](r23/after/dry-effects.csv) and [identities](r23/after/dry-effects-inputs.json).
  The world pass fell from 1.192 to 1.093 ms at normal, 2.703 to 2.370 ms
  at high and 3.452 to 3.056 ms in mixed. These are timing controls only.
  They explain a fraction of the outdoor regression. The next comparison
  should separate ocean and trace costs at fixed coverage before spending
  more pipeline memory on variants. The stripped build cannot draw volumes
  and is excluded from adoption.

### Observatory at 1920 × 1080

[Initial repeats](r23/observatory/initial-runs.csv) ·
[Release repeats](r23/observatory/final-runs.csv) ·
[Per-route medians and ranges](r23/observatory/final-median.csv) ·
[Late frames](r23/observatory/final-misses.csv) ·
[Matched poses](r23/observatory/final-hall.csv)

| Preset | Build | Wall median / p95 / p99 (ms) | GPU median (ms) | >16.667 ms (per 7,200) |
|---|---|---|---:|---|
| Balanced | Initial | 17.494 / 31.860 / 39.531 | 17.051 | 4,543 and 4,593 |
| Balanced | Release | 13.112 / 24.035 / 30.521 | 12.670 | 1,202 and 1,145 |
| High | Initial | 21.866 / 36.758 / 43.673 | 21.415 | 7,013 and 6,963 |
| High | Release | 16.956 / 28.270 / 34.887 | 16.222 | 3,827 and 3,777 |

Balanced median improved 25.0% and p95 improved 24.6%. The 60 Hz
p95 target remains open. Stationary and moving sections are weighted
equally by authored tick count. The road, drive and harbour legs met
16.67 ms at p95. Headland, hall and storm did not. The repeat range
was 0.038 ms median and 0.187 ms p95 on balanced, 0.068 and 0.158 ms on
high. First draws took 176–201 ms balanced, 255–304 ms high. Peak
tracked reservation reached 1,001,098,064 bytes balanced and 1,233,482,256
high, including up to 438,568,960 parked bytes. Each balanced run uploaded
35,200,320 bytes and recorded 71 frames below requested detail. High was
fully resident. Mirror updates depend on readiness and vary by launch.
The end-of-trace row precedes teardown. It is not a post-drain measurement.

[Report](observatory_report.py) joins parent frame IDs to simulation
serials, checks timestamp order and keeps every presented frame,
including captures and streaming. Each of two launches per preset uses
24 warm frames, two complete laps of 3,600 frames and two iterations to
retire outstanding timestamps. Six routes of 1,200 measured frames per
launch. No readback, validation, statistics queries or blocking waits
for fine detail. The executable creates its world and device first.
The cold column measures the first draw. It excludes process startup,
cooking and initial pipeline creation. One preset uses higher source
densities, shadows, reflection and volume resolution. Neither preset
uses adaptive raster scaling. Time spent submitting and presenting
does not measure input-to-photon latency.

The initial full district used Study's general optical material whenever
local emitter tables or irradiance were needed. An initial specialization
only affected direct draws. The packed remap pass silently chose the
general shader again. [Pipeline creation](../src/gpu/pipelines.str) now
provides both face modes for a single-surface optical fragment program,
including [remapped submissions](../src/gpu/vulkan.str). Masked, mixed,
layered, advanced and unavailable cases retain their general route.
The final 720p controlled image runs recorded a median 5.595 ms source
pass with `--tour-general` and 3.217 ms specialized. Those runs had
validation enabled. The full 1080p before/after runs include the camera
correction as well, so use them for whole-build comparisons.

The fixed lamp pose is informative. Over both balanced repeats the
source pass takes about 4.52 ms at ticks 1392–1409 and 8.68 ms at
1422–1439. The camera is identical, the shutter is closed, a rectangle
and visible lamp come on and indirect illumination changes. The next
fixed pose faces the door. At 1650–1659 the pass costs about 16.85 ms,
rising to 23.8 ms at 1731–1739. Triangle counts remain at 475,928 for
both door states. The shadow pass stays below 0.5 ms at the median.
The likely next experiments are a depth-only interior prepass to reduce
shaded fragments and measuring clipped rectangle integration separately
from probe interpolation. This observation does not isolate the two
shaders or justify disabling the lamp.

## Q3 · Image validation

[Regression hashes](r23/after/regress.json) · [Moving sequences](r23/after/sequences.json)
· [Legacy arithmetic control](r23/after/numerical-control.json) ·
[Per-frame differences](r23/after/difference.csv)

- Direct replay is exact on all 18 sampled frames across six modes.
  The previous release is a separate numerical comparison. A direct
  cross-version `-Compare` failed on the first reference frame (peak 34,
  710,512 changed channel values). The saved inputs were left intact.
  Reinstating the previous receiver-plane model, horizon sampling,
  normal reconstruction and the old camera overwrite in the
  [private control](control23.py) leaves six differing channels total
  over 12 frames, each by one display code. This is within the existing
  `--diff` gate. Changes to submission order are held to exact equality
  in the visibility, Scene Lab and Observatory tests.
- The denoiser previously pushed its mode over the first float of the
  camera right vector. Adding viewport dimensions overwrote the rest of
  that vector. This damaged the bilateral reconstruction on moving views.
  Restoring the camera immediately before [hybrid composition](../src/gpu/vulkan.str)
  brought high-sample mean absolute error from 0.665 / 0.655 / 0.707 codes
  to 0.172 / 0.184 / 0.192. The previous build was 0.202 / 0.195 / 0.193.
  A new 0.30-code regression limit, set before the corrected sequence run,
  checks all three. It is a guard for this fixture only. High-sample
  output uses a different estimator. A difference from it is not an
  ordering comparison.
- [Private instrumentation](buffers23.py) on the standard `buffers` route
  saved 15 consecutive full-resolution images per build and 14 adjacent
  transitions. The standard route has no bilateral denoising. Raw
  motion carries XY velocity, projected prior depth and current depth.
  Normals are reconstructed in camera space from motion depth with the
  common nearest-edge estimator. Rejection is the bounds and previous
  depth gate, evaluated offline. Neither signal is an independent stored
  G-buffer channel. Residuals use bilinear sampling of the previous
  linear image at current pixel plus motion, with rejected samples zeroed.
  Rows give maximum component error, component mean, pixel p95 and
  fraction of pixels with any change on the peak frame.

| Signal | Frame | Peak | Mean | p95 | Area | Images |
|---|---:|---:|---:|---:|---:|---|
| Display RGBA (codes) | 3 | 51 | 0.22435 | 2 | 18.668% | [Before](r23/after/before-3.png) · [After](r23/after/after-3.png) |
| Linear RGB | 5 | 0.31201 | 0.000770 | 0.00507 | 44.239% | [Before](r23/after/before-5.png) · [After](r23/after/after-5.png) |
| Warped residual | 5 | 0.30529 | 0.000349 | 0.00189 | 52.901% | Same frame as linear peak |
| Both depths, velocity, reconstructed normal | 0–14 | 0 | 0 | 0 | 0% | [Before](r23/after/before-0.png) · [After](r23/after/after-0.png) |
| Rejection | 1–14 | 0 | 0 | 0 | 0% | [Before](r23/after/before-1.png) · [After](r23/after/after-1.png) |

The changed light signal concentrates around sphere terminators and
floor shadows. These differences include the corrected shadow receiver
and horizon sampling. No retrospective HDR tolerance was applied to
pass them. The independent analytic and forced-redraw tests above
are the acceptance checks for those numerical changes.

## Q4 · Reliability

[Validation excerpts](r23/after/checks.txt) · [Upload and eviction](r23/residency/revisit.csv)
· [Admission and fallback](r23/settings/settings-lab.csv) · [Startup](r23/diagnostic/startup-final.csv)

The physical test host was a Windows GTX 1070 running driver 32.0.15.8157.
The release checks used Khronos synchronization validation. Scene Lab,
the district, inspector, terrain, weather, Study, effects, shadow and
visibility comparisons ran on the Vulkan device. `--endurance` creates
two independent devices in sequence. Both finished 4,096 frames at
62,414,592 tracked bytes and one sampler, with 841 allocations across
each cycle. Pressure finished each of three drains at 50,333,344 bytes
and zero secondary views. At 2,500, 5,000, 7,500 and 10,000 replacements
the deep test kept five textures and three sets. Churn compares live
payload and heap separately. Transfer Lab ended both traversals with no
leases or outstanding retired descriptors. The two full device waits in
[Vulkan](../src/gpu/vulkan.str) cover teardown and swapchain replacement.
Staging pressure may wait for the affected reader fences.

Windowed presentation, backend changes, device recreation, file
corruption, retry after a refused upload and an actual missing
pack are exercised locally. The minimal-device switch, optional shader
creation mask, tiny memory budgets, injected missing pages, stale vendor
header and forced failure paths are controlled tests. They do not prove
recovery on a second physical adapter or after a real driver reset.
The Study smoke test was updated to navigate the new preset row before
editing samples and scale. The sequence runner returns success only
after every gate has been checked, even when the last diagnostic
`--diff` reported an expected numerical difference.
## Q5 · Adoption and evidence index

Use the [migration guide](MIGRATION_23.md) before adopting individual
features. Rows group worklist IDs that share a test or acceptance case.
For correctness-only checks the evidence reports counts or error instead
of assigning a misleading standalone frame cost. The detailed sections
above cover alternatives, settings and numerical limits.

| IDs | Implementation | Test or client | Record | Decision or limit |
|---|---|---|---|---|
| A1, A2 | [scene](../src/render/scene.str) | [scene_lab](../../tools/src/scene_lab.str) | [Evidence](r23/before/regressions.txt) | Immediate and retained submissions must agree even on the first retry. No support for arbitrary nested device publication. |
| A3, A4 | [gltf_motion](../src/assets/gltf_motion.str) | [animation_lab](../../tools/src/animation_lab.str) | [Evidence](r23/after/suites.csv) | Strata anim.interchange and anim.skin. Bounds enclose an evaluated pose only. |
| A5, A6 | [renderer-snapshot](../../renderer-snapshot.ps1) | [renderer-check](../../renderer-check.ps1) | [Evidence](r23/before/identity.json) | Compiler hashes and source manifests matter. Multiple local files fall outside Git. |
| A7 | [crossing](../../examples/observatory/src/crossing.str) | [route](../../examples/observatory/src/route.str) | [Evidence](r23/blockout/road.png) | Keep the low-detail fixture for regression. |
| M1.1 | [world](../src/assets/world.str) | [scene_checks](../../tools/src/scene_checks.str) | [Evidence](r23/after/transforms.csv) | Changed subtrees dominate cost on chains. |
| M1.2, M1.3 | [palette](../src/render/palette.str) | [scene_lab](../../tools/src/scene_lab.str) | [Evidence](r23/residency/revisit.csv) | Pinned CPU source data must outlive borrowing. Retry cancelled device uploads. |
| M1.4 | [views](../src/gpu/views.str) | [scene_lab](../../tools/src/scene_lab.str) | [Evidence](r23/settings/settings-lab.csv) | Parked views retain capacity until trim. |
| M1.5, M1.6 | [dependencies](../src/gpu/dependencies.str) | [framegraph](../src/gpu/framegraph.str) | [Evidence](r23/diagnostic/summary.csv) | The graph validates dependencies. Queue execution still follows explicit Vulkan code. |
| M2.1, M2.2 | [timing](../src/gpu/timing.str) | [renderer-count](../../renderer-count.ps1) | [Evidence](r23/diagnostic/fragments.csv) | Pass traffic is estimated. Diagnostic counters perturb throughput. |
| M2.3 | [pipelines](../src/gpu/pipelines.str) | [expedition](../../examples/observatory/src/expedition.str) | [Evidence](r23/observatory/checks.csv) | Standard opaque optical route only. Retain general shaders for complex surfaces. |
| M2.4 | [visibility](../src/gpu/visibility.str) | [renderer-profile](../../renderer-profile.ps1) | [Evidence](r23/diagnostic/summary.csv) | Keep the hybrid path. Reconstruction lost the Study timing comparison. |
| M2.5 | [gather](../../shaders/lighting/gather.glsl) | [horizon_lab](../../tools/src/horizon_lab.str) | [Evidence](r23/diagnostic/horizon.csv) | Screen-space inputs have finite reach. Keep the high-sample route for checks. |
| M2.6 | [pipeline_cache](../src/gpu/pipeline_cache.str) | [renderer-startup](../../renderer-startup.ps1) | [Evidence](r23/diagnostic/startup-final.csv) | Cold pipeline creation and code size remain costs. |
| R1.1, R1.2 | [clusters](../src/mesh/clusters.str) | [visibility_lab](../../tools/src/visibility_lab.str) | [Evidence](r23/visibility/matrix.csv) | Bounds and ordering must remain conservative. Hierarchy is optional. |
| R1.3, R1.4 | [occlusion](../src/gpu/occlusion.str) | [scene_lab](../../tools/src/scene_lab.str) | [Evidence](r23/visibility/wall.csv) | Current opaque blockers only. Poor occlusion can cost extra time. |
| R1.5, R1.6, R1.7 | [compact](../../shaders/compact.comp) | [visibility_lab](../../tools/src/visibility_lab.str) | [Evidence](r23/visibility/tails.csv) | 262,144 item compaction cap. Reordering is opt-in. |
| R2.1, R2.2 | [bundle](../src/assets/bundle.str) | [block_probe](block_probe.py) | [Evidence](r23/visibility/codec.csv) | Strata texture.pages and texture.blocks. BC6H and BC7 remain offline experiments. |
| R2.3, R2.4 | [transfer](../src/assets/transfer.str) | [transfer_lab](../../examples/observatory/src/transfer_lab.str) | [Evidence](r23/residency/revisit.csv) | One owner per cache file. Geometry is CPU resident in the current sample. |
| R2.5, R2.7 | [residency](../src/assets/residency.str) | [dockyard](../../examples/observatory/src/dockyard.str) | [Evidence](r23/residency/district.csv) | Coarse fallback survives pressure. Finer pages need spare budget. |
| R2.6 | [palette](../src/render/palette.str) | [binding_lab](../../tools/src/binding_lab.str) | [Evidence](r23/residency/binding.csv) | Use portable arrays. The indexing gain did not clear noise. |
| R3.1, R3.2, R3.3 | [gltf_motion](../src/assets/gltf_motion.str) | [animation_lab](../../tools/src/animation_lab.str) | [Evidence](r23/after/checks.txt) | Strict interchange subset. Malformed and unsupported channels fail import. |
| R3.4 | [locomotion](../src/play/locomotion.str) | [stride_test](../../examples/observatory/src/stride_test.str) | [Evidence](r23/animation/stride.png) | Authored foot contacts require valid ground. |
| R3.5 | [deformation](../src/gpu/deformation.str) | [reuse_lab](../../tools/src/reuse_lab.str) | [Evidence](r23/animation/reuse.csv) | Compute cost amortizes with repeated visits to larger meshes. |
| R3.6, R3.7 | [machine](../../examples/observatory/src/machine.str) | [rig_lab](../../tools/src/rig_lab.str) | [Evidence](r23/animation/formation.csv) | Keep last rendered palettes per view. Invalidate on topology changes. |
| R4.1, R4.2 | [ecology](../src/terrain/ecology.str) | [ecology_checks](../../tools/src/ecology_checks.str) | [Evidence](r23/forest/terrain.csv) | Cell seeds and stable keys require unchanged recipe coordinates. |
| R4.3 | [botany](../src/mesh/botany.str) | [terrain_lab](../../tools/src/terrain_lab.str) | [Evidence](r23/forest/comparison.csv) | Retain geometry near the camera. Distant representations lose parallax. |
| R4.4, R4.5 | [wind](../../shaders/wind.glsl) | [forest_bench](../../tools/src/forest_bench.str) | [Evidence](r23/forest/shadow.csv) | Wind and alpha need matching phase and cutouts on every pass. |
| R4.6 | [windbreak](../../examples/observatory/src/windbreak.str) | [forest_bench](../../tools/src/forest_bench.str) | [Evidence](r23/forest/stands.csv) | Cost scales with density, shadows and screen coverage. |
| M3.1, M3.2 | [energy](../../shaders/lighting/energy.glsl) | [light_lab](../../tools/src/light_lab.str) | [Evidence](r23/materials/light.csv) | Strata openpbr.energy. Multiple scattering and variance filtering are bounded approximations. |
| M3.3 | [openpbr_adapter](../src/materials/openpbr_adapter.str) | [light_lab](../../tools/src/light_lab.str) | [Evidence](r23/materials/light.csv) | Thin surfaces and bounded slabs. No general nested media solver. |
| M3.4 | [rectangle](../../shaders/lighting/rectangle.glsl) | [light_lab](../../tools/src/light_lab.str) | [Evidence](r23/materials/light.csv) | Isotropic base response with centre visibility. |
| M3.5 | [photometry](../src/core/photometry.str) | [photometry_checks](../../tools/src/photometry_checks.str) | [Evidence](r23/materials/cluster-audit.csv) | Restricted Type C profiles and angular resampling. |
| M3.6 | [lighting](../src/core/lighting.str) | [cluster_lab](../../tools/src/cluster_lab.str) | [Evidence](r23/materials/clusters.csv) | Paged mask overhead depends on light density. |
| M4.1, M4.2 | [shadow_layout](../src/core/shadow_layout.str) | [atlas_lab](../../tools/src/atlas_lab.str) | [Evidence](r23/shadows/routes.csv) | Single-atlas dirty reuse. Split static depth rejected. |
| M4.3 | [capture](../src/render/capture.str) | [reflection_lab](../../tools/src/reflection_lab.str) | [Evidence](r23/optics/reflections.csv) | One scheduled face per tick. Avoid recursive captures. |
| M4.4 | [environment](../../shaders/environment.glsl) | [trace_lab](../../tools/src/trace_lab.str) | [Evidence](r23/optics/trace.csv) | Off-screen rays fall back. Reflected motion remains approximate. |
| M4.5 | [waves](../src/water/waves.str) | [ocean_lab](../../tools/src/ocean_lab.str) | [Evidence](r23/optics/ocean.csv) | Single-layer transmission limits underwater silhouettes. |
| M4.6 | [particles](../src/effects/particles.str) | [particle_lab](../../tools/src/particle_lab.str) | [Evidence](r23/optics/particles.csv) | Dense GPU trial stays in tools. General pool remains CPU based. |
| R5.1, R5.2 | [irradiance](../src/core/irradiance.str) | [gi_reference](../../tools/src/gi_reference.str) | [Evidence](r23/gi/error.csv) | Low-order angular representation and spatial bias. |
| R5.3 | [lightmap](../src/assets/lightmap.str) | [gi_checks](../../tools/src/gi_checks.str) | [Evidence](r23/gi/reference.csv) | Rebake on geometry, material or lighting changes. |
| R5.4 | [diffuse](../src/render/diffuse.str) | [gi_lab](../../tools/src/gi_lab.str) | [Evidence](r23/gi/cost.csv) | Budget faces and delayed publication. |
| R5.5, R5.6 | [volume](../src/assets/volume.str) | [gi_image](../../tools/src/gi_image.str) | [Evidence](r23/gi/route.csv) | Update lag and spatial leakage remain possible at thin walls. |
| R6.1, R6.2 | [media](../src/core/media.str) | [media_checks](../../tools/src/media_checks.str) | [Evidence](r23/media/slabs.csv) | Use metre units. The froxel grid has finite depth resolution. |
| R6.3, R6.4 | [atmosphere](../src/gpu/atmosphere.str) | [media_lab](../../tools/src/media_lab.str) | [Evidence](r23/media/timings.csv) | History is per view. Transparent depth is approximate. |
| R6.5, R6.6 | [weather](../src/environment/weather.str) | [media_lab](../../tools/src/media_lab.str) | [Evidence](r23/media/weather.csv) | Strata procgen.noise. Cloud phase, view and refresh age affect reuse. |
| M5.1, M5.2 | [temporal](../../shaders/temporal.frag) | [temporal_lab](../../tools/src/temporal_lab.str) | [Evidence](r23/temporal/quality.csv) | Reject uncertain motion. Thin geometry still shimmers. |
| M5.3 | [reconstruct](../../shaders/reconstruct.frag) | [temporal_lab](../../tools/src/temporal_lab.str) | [Evidence](r23/temporal/resolve.csv) | Optional. A fixed full-size backing limits memory savings. |
| M5.4 | [resolution](../src/gpu/resolution.str) | [resolution_checks](../../tools/src/resolution_checks.str) | [Evidence](r23/temporal/adaptive.csv) | Completed timestamps only. Active raster and Hi-Z combinations are limited. |
| M5.5 | [finish](../../shaders/finish.frag) | [temporal_lab](../../tools/src/temporal_lab.str) | [Evidence](r23/temporal/post.csv) | Post and UI remain at display resolution. |
| M6.1, M6.2 | [features](../src/render/features.str) | [settings_lab](../../tools/src/settings_lab.str) | [Evidence](r23/settings/settings-lab.csv) | Admission constrains new work. Use explicit trim for retained budgets. |
| M6.3 | [timing](../src/gpu/timing.str) | [expedition](../../examples/observatory/src/expedition.str) | [Evidence](r23/observatory/final-runs.csv) | Join delayed timestamps by ID. Auxiliary work has its own submission. |
| M6.4, M6.5 | [options](../src/ui/options.str) | [inspector_lab](../../tools/src/inspector_lab.str) | [Evidence](r23/settings/inspector-lab.csv) | Device changes occur on confirmation. Debug overlays add work. |
| H1, H2 | [station](../../examples/observatory/src/station.str) | [visit](../../examples/observatory/src/visit.str) | [Evidence](r23/observatory/poses.csv) | Authored walking surfaces and real window input. No general physics. |
| H3, H4 | [actuator](../../examples/observatory/src/actuator.str) | [expedition](../../examples/observatory/src/expedition.str) | [Evidence](r23/observatory/checks.csv) | High detail is a resident comparison. See visual review above. |
| Q1 | [engine-build-bench](../../engine-build-bench.ps1) | [renderer-abi](../../renderer-abi.ps1) | [Evidence](r23/after/builds.csv) | Host-specific build and shader inventory. |
| Q2 | [pairs23](pairs23.py) | [observatory_report](observatory_report.py) | [Evidence](r23/after/median.csv) | Interleaved runs and two long repeats. One GPU. |
| Q3 | [buffers23](buffers23.py) | [renderer-sequence](../../renderer-sequence.ps1) | [Evidence](r23/after/difference.csv) | Normals and rejection are reconstructed offline. |
| Q4 | [renderer-check](../../renderer-check.ps1) | [transfer_lab](../../examples/observatory/src/transfer_lab.str) | [Evidence](r23/after/checks.txt) | Physical and injected failures are distinguished in Q4. |
| Q5 | [MIGRATION_23](MIGRATION_23.md) | [WORKLIST_23](WORKLIST_23.md) | [Evidence](r23/after/sources.csv) | Game, packaging and audio verification remain separate. |

