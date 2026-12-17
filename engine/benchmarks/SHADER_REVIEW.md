# Observatory shader review

The measured target is a native 2560 × 1440 frame on the GTX 1070. The
300 FPS investigation budget is **3.33 ms per frame**. All twelve fixed
views improved. The fastest one still takes 12.52 ms on the GPU.

## Fullscreen visit

The original interactive timing harness switched to fullscreen, reset
the route after 24 startup frames and timed six consecutive ten-second
intervals. The rerun used the same instrumented visit loop, archived
compiler, display and VSync setting. Telemetry confirms 2560 × 1440 in
both the render and display fields after startup. The clock trace ends
one sample before the reported total, so the last duration is recovered
from the total. The last two GPU queries are still in flight at exit.

| Live measurement | Original | Updated |
|---|---:|---:|
| Frames | 2455 | 3373 |
| Seconds | 60.059 | 60.158 |
| Wall-clock FPS | 40.88 | 56.07 |
| Median frame, ms | 22.66 | 17.00 |
| 95th percentile, ms | 36.99 | 24.26 |
| 99th percentile, ms | 56.08 | 29.93 |
| Worst frame, ms | 222.45 | 127.86 |
| Frames over 33.33 ms | 8.02% | 0.18% |
| Median GPU, ms | 21.84 | 16.21 |
| Median source, ms | 10.34 | 5.73 |

[Fullscreen counters](shaders24/fullscreen.csv) and [intervals](shaders24/intervals.csv)
include simulation, presentation and pacing in the elapsed time. This is
one moving traversal each. It is sensitive to background load, and the
live source tree also received unrelated changes during the work. The
fixed poses below give stronger evidence for the shader gains.

The [six longest intervals per run](shaders24/slow_frames.csv) show a
repeatable stall around the move from the hall to the antenna at tick
1800. The updated frame took 127.86 ms. The corresponding row records
98.58 ms inside `g.record` and 25.93 ms waiting for a fence, with 16.48 ms
of GPU work on the submitted frame. These intervals overlap in a pipelined
renderer. The command recording interval includes any driver waits.
The measurements identify where to instrument next, without isolating
a specific command or driver cause.

## Fixed cameras

The metric here is GPU elapsed time in milliseconds. It excludes launch,
readback and file encoding, and does not measure presentation throughput.
The source column covers the hybrid pass including the new depth work.
World includes composition and visible environment work. Columns are
measured independently and are not an exhaustive sum.

| Camera | GPU before | GPU after | Source before | Source after | Horizon after | World after |
|---|---:|---:|---:|---:|---:|---:|
| crossing | 15.43 | 12.52 | 6.39 | 4.34 | 1.92 | 2.72 |
| lamp | 24.76 | 17.43 | 14.57 | 8.07 | 2.82 | 2.69 |
| sealed | 40.03 | 24.21 | 29.42 | 14.14 | 3.42 | 2.46 |
| door | 51.11 | 27.05 | 40.38 | 16.87 | 3.39 | 2.49 |
| dawn | 18.58 | 14.55 | 7.79 | 4.87 | 2.10 | 4.07 |
| tunnel | 19.90 | 14.56 | 10.31 | 5.37 | 2.97 | 2.42 |
| servo | 18.95 | 14.41 | 9.12 | 5.11 | 2.98 | 2.50 |
| dock | 25.19 | 16.78 | 13.88 | 6.07 | 2.67 | 4.30 |
| dive | 21.26 | 15.30 | 8.47 | 3.81 | 2.90 | 4.61 |
| cavern | 20.12 | 15.83 | 7.19 | 4.14 | 3.27 | 4.79 |
| inland | 33.43 | 20.19 | 21.00 | 9.27 | 2.63 | 4.36 |
| night | 18.30 | 13.44 | 10.03 | 5.36 | 1.99 | 2.77 |
| Mean | 25.59 | 17.19 | 14.88 | 7.28 | 2.75 | 3.35 |

For each camera, wait for residency, cut history again, draw 26 frames and
take the median of the last 16 valid GPU timestamps. Repeat in reverse
order. Use the mean of the two medians for each camera, then equal weights
across the twelve cameras. Both runs used the same archived compiler and
kits, 475,928 reported scene triangles, the balanced tour, the interactive
cluster configuration, native dimensions and the same poses and ticks.
Scene lighting and materials intentionally changed. No scaling, fewer
lights or reduced AO settings account for the improvement. The physical
depth draws do add work. Mesh draw counts rose from 424 to 613 in the
crossing while logical triangles remained unchanged.

The [control](shaders24/control.csv) and [candidate](shaders24/candidate.csv)
are the matched pair. Their widest forward/reverse GPU spread was 1.1%
and 7.2% respectively, rounded up. These measurements are local to this
machine and driver. CPU work was also running during some offscreen tests.
A second comparison with the active compiler yielded 26.47 to 17.57 ms.
Both builds produced identical images for their respective revisions.
[Input hashes](shaders24/inputs.json) identify the binaries used.

## What cost time

The remapped draw path sent ordinary outdoor surfaces through the general
material shader. Enabling an area emitter or irradiance field also forced
expensive paths for otherwise simple materials. The original projected
area-light integration dynamically indexed per-fragment polygon buffers.
Dense alpha-tested leaves and painted surfaces contributed much more
than their visible area suggested. A low scene triangle count did little
to limit this work.

The intermediate runs below use the original art. Each is cumulative.
The numbers are mean source milliseconds across the same twelve views.

| Build | Mean | Open door | Inland |
|---|---:|---:|---:|
| [Original](shaders24/before.csv) | 15.41 | 41.59 | 21.40 |
| [Exterior routing and opaque depth](shaders24/seed.csv) | 11.18 | 34.87 | 16.26 |
| [Area integration](shaders24/ltc.csv) | 9.20 | 27.24 | 14.71 |
| [Stack and cutout routes](shaders24/families2.csv) | 7.02 | 16.67 | 10.75 |
| [Final art and shaders](shaders24/final.csv) | 7.40 | 17.27 | 9.38 |

* Remapped and direct paths select compatible optical, exterior, painted
  and single-surface cutout shaders. Mixed materials retain general
  evaluation. Optional pipelines can fail independently.
* Where a rectangular emitter or world GI makes shading expensive, a
  depth-only draw inside the same pass rejects hidden surfaces. The
  reverse-Z bias leaves room for the original strict greater test. This
  retains first-writer ordering for ties. Depth-only cutouts must use
  the same explicit gradients and opacity comparison as the color pass.
  An implicit-LOD experiment produced holes in the foliage. It was removed.
* The rectangle integral clips the four corners against both horizons
  with bounded storage. The rational edge fit handles obtuse arcs through
  the cross product. The independent double-precision comparison covers
  24,000 projected integrals and all 14 realizable corner sign patterns.
  Worst absolute error was 2.85e-9. This is a numerical check of the
  formula. The GPU comparison against the previous shader differed by at
  most one RGB code value.
* Lighting walks the occupied light-word range. Cloud visibility now
  attenuates bounced sunlight too. Reconstruction skips zero-weight taps.
  Nearby surfaces outside the cloud slab avoid its four reads. Clear
  cloud neighbours no longer pull the visible layer toward the eye.
* A single-pass stack accumulator and sparse probe-basis branches were
  trialled and dropped after they failed to improve the indoor runs.
* The previous per-driver pipeline cache had reached 66,763,297 bytes
  against a 64 MiB payload limit. The new v2 checksum includes the shader
  generation and depth mode. A changed generation starts clean while
  retaining a bounded file per driver. Device, UUID and integrity checks
  still apply. The new warm cache measured about 6.6 MB. The first
  camera PNG appeared after 43.8 s in the archived control and 3.3 s
  with the warmed candidate, measured from fixture input-file creation.
  This includes startup and settling. A fresh driver or generation still
  pays the initial pipeline compilation cost.

## What changed visually

The original outdoor fallback reflected a fixed studio rig. The dome,
rough reflections and diffuse fill now use the same atmospheric integrals.
The CPU caches sixteen elevation samples in the spare lanes of the column
table, keyed by solar elevation and aerosol. Directional phase functions
remain in the shaders. The dome blends back to the spherical integration
at altitude and near the terminator.

Outdoor water converts depth deltas to distance along the ray. It limits
distortion across silhouettes, breaks up narrow contact foam and shades
it with visibility. The CPU wave train still drives geometry and the
inspection output. Smaller wavelets affect only the lighting normal.
The distant water tends toward rough sky reflection as the footprint grows.

The example bakes repeating sRGB base color and linear roughness and
normal maps for concrete, sheet metal and timber. Block UVs use model
units. Static rock uses the existing mineral and vegetation ramp with
triplanar detail, so the ramp and small-scale normal have independent
coordinates. The common shader only projects a single-surface normal
when `material.WORLD_DETAIL` is present. The tile uses 64 texels per world
unit and its linear alpha modulates the color around 0.5. The texture
is stationary in world space. Leave this flag off moving objects.
The tour uses raking sunlight, a lower dawn sun, filmic display mapping
and an exposure range shared with bookmark validation.

[Side-by-side preview](shaders24/comparison.png) with the original on
the left and the update on the right. The individual files below are full size.

| Native capture | Original | Updated |
|---|---|---|
| Dawn | [Before](shaders24/dawn-control.png) | [After](shaders24/dawn-candidate.png) |
| Crossing | [Before](shaders24/crossing-control.png) | [After](shaders24/crossing-candidate.png) |
| Lamp | [Before](shaders24/lamp-control.png) | [After](shaders24/lamp-candidate.png) |
| Night | [Before](shaders24/night-control.png) | [After](shaders24/night-candidate.png) |
| Cavern | [Before](shaders24/cavern-control.png) | [After](shaders24/cavern-candidate.png) |

The original night frame had 55.45% of display pixels below luma code 4.
The new frame has less than 0.01% there. In the tunnel frame, 0.69% now
exceed code 250, mostly near the bright opening. These are display-space
luma checks, with weights 0.2126, 0.7152, 0.0722. They describe the
range and do not constitute a perceptual quality score. Remaining visible
limits include low-detail tree silhouettes, simplified underwater shading,
soft clouds, bright exits and some repetition in the wave train.

## Verification

[Capture hashes](shaders24/captures.csv) refer to original renderer PNG
streams. The linked PNGs use lossless recompression of the identical
scanline bytes. The [direct run](shaders24/paired.csv) bypasses indexed
routing and depth seeds. All twelve output PNGs matched the normal path
byte for byte. The generator and validator check 72 SPIR-V modules and
15 material interfaces. Cutout and depth modules must retain late
discard and explicit gradients. The opaque stack requires early tests.

The engine-only endurance run passed 99 steps including debug and
release tests, Vulkan synchronization validation, scene and lighting labs,
OpenPBR, terrain and weather, window restore, queued presentation, image
regression, extended sequences, reduced-device fallback and the 4096-frame
soak. Balanced and high tours each produced 32 views. A final device-state
adjustment reapplies filmic mapping after a settings-driven device rebuild.
The balanced tour and window test were repeated after that change.

The launcher now forwards a one-element argument array. Previously,
PowerShell expanded a single option into its individual characters and
silently ran the small crossing test. The tour wrapper checks for exported
telemetry. The bookmark reader now validates the actual exposure limits,
allowing for half-precision storage.

Run from the repository root with `STRATA_HOME` pointing to the compiler
checkout. Each name creates a new directory under `build/renderer/shader24`.
Use the same toolchain for each side. The optional fullscreen test opens
the real interactive visit on the active desktop for about one minute.

```powershell
pwsh -NoProfile -File shaders/build.ps1
pwsh -NoProfile -File renderer-check.ps1 -EngineOnly -Endurance
python -B engine/benchmarks/rectangle_test.py
python -B engine/benchmarks/shader_fixtures.py old --source $env:STRATA3D_ARCHIVE
python -B engine/benchmarks/shader_fixtures.py new
python -B engine/benchmarks/shader_fixtures.py direct --direct --no-seed --match build/renderer/shader24/new
python -B engine/benchmarks/shader_fixtures.py live --fullscreen
```

## Remaining cost

Source shading averaged 7.28 ms. World composition and environment
averaged 3.35 ms, and the screen-space horizon pass alone took 2.75 ms.
Even eliminating the entire source pass would leave about 9.9 ms. The
next useful measurements are the cost of world-field and stack lighting
in the hall, the 5 × 2 × 7 horizon taps, and the cost of full-resolution
attachment traffic and water composition. Keep the direct and image
comparisons alongside any lower-bandwidth experiment.
