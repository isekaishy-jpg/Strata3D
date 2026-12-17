# Observatory shader stabilization

## Result on the GTX 1070

The 12-camera native 2560×1440 route averaged **19.60 ms** of GPU work per frame.
Five views met the 16.67 ms budget. The [previous route](ocean27/final-native.csv)
averaged 18.79 ms with simpler geometry and a different shader target. This run
does not establish a full-quality speedup. It does remove the large penalty for
disabling screen-space lighting on the split environment path.

| Camera | Native GPU ms | Source including seed | Horizon | Compose | Water |
| --- | ---: | ---: | ---: | ---: | ---: |
| Crossing | 14.12 | 5.65 | 1.97 | 1.60 | 0.78 |
| Lamp | 19.49 | 9.79 | 2.88 | 2.18 | 0.32 |
| Door | 30.92 | 20.35 | 3.47 | 2.55 | 0.04 |
| Inland | 22.86 | 11.38 | 2.74 | 1.85 | 2.43 |
| Dock | 20.73 | 7.88 | 2.75 | 2.07 | 3.75 |

[Native route](shaders28/native.csv) · [Instrumented route](shaders28/families.csv) · [Settings matrix](shaders28/settings.csv)

The timed route uses Observatory's default scene detail, one sample per pixel
and the native offscreen target. For each camera take the last 18 frames in
each traversal, compute two medians, then average them. The 677 recorded frames
include settling frames. GPU times exclude display pacing, readback and CPU work.
The table omits smaller passes. It cannot predict interactive fullscreen FPS.

## What changed

* AO and GI now choose gathering independently of hybrid shading on eligible
  views. With both off, the shader binds valid input and composition consumes
  neutral indirect light. Reflection captures use their own target and forward
  path. MSAA, screen-space reflections and contact shadows still have separate
  forward requirements. The depth seed follows coverage eligibility and its
  own setting even when local lighting changes.
* Forward rendering has a single-material program for eligible draws. Complex
  and mixed draws keep their general fallback. The standard metal response
  respects specular weight. Glass uses the scene probe or sky when available.
  Layer sampling propagates warped gradients and follows the filtering switch.
* Nine full-precision RGB irradiance coefficients and the origin fit into
  128 bytes per probe. Visibility moments and metadata sit in a separate
  array. Area lights skip clipping for fully visible quads. The gather,
  reconstruction and temporal depth rejection paths received targeted changes.
  A wider shadow sampling experiment was discarded after it increased GPU cost.
* The ridge now uses half-metre samples with terrain-following planting,
  localized rock, scree, lichen and heath colours, and finer coastal geometry.
  Six seeded tree variants use two authored detail bands. These bands remain
  fixed by planting region. They do not switch with camera distance. Grouping
  shared trunks and crowns by mesh and detail reduced **90 to 24** submitted
  draws for the same upgraded 138 trees, 276 instances and 64,402 triangles.
  Counts precede GPU visibility compaction.

## Checks and limits

The earlier isolation test measured 93.40 ms at the door with AO and GI off
and 110.40 ms with AO alone. The new matrix measured 27.17 and 32.41 ms
respectively, with both on at 31.62 ms. Scene geometry, shader target and
validation conditions changed between runs. Use the matrix to check routing
and stability. Use the native run for performance comparisons.

Four cameras each run six states in order — neither, AO, both, GI, neither,
both. All 24 cases stayed hybrid with the depth seed enabled. Eight repeat
pairs matched byte for byte. All 12 family-instrumented captures matched the
native captures. The scene lab also compares 16 outdoor frames with and
without TAA across view switches. Same-program submission replay requires
exact equality. The separate specialized versus general program comparison
allows one representable step in fewer than 1 in 65,536 channels per buffer,
with exact alpha, depth and motion. Across the 16 frames on this driver,
15 half-float colour channels and one display channel differed by one step.

The Vulkan 1.3 audit passed 76 embedded SPIR-V 1.6 modules and 16 material
interfaces. Runtime checks covered scene replay, effects including presentation
and minimal device mode, lighting, optics, settings, reprojection, tracing
and GI with synchronization validation. The 49 focused Strata tests passed in
both build modes. This evidence covers one GPU and driver.

The biggest costs remain opaque shading at the door and masked foliage
inland. On the instrumented run the door spent 10.01 ms on layered draws
and 9.37 ms on standard draws. Inland spent 7.04 ms on masks. These are GPU
intervals around consecutive runs, including draw setup. They are nested in
source time, as is depth_seed_ms. The profiler rejects incomplete measurements
above 256 runs. Forward and composition now have separate intervals. The
current data cannot isolate the savings from probes, rectangular lights or
shadows individually. Repeat controlled lighting toggles before trading away
image quality. Even the fastest view exceeds 10 ms.

## Reproduce from the repository root

Use Windows, a Strata checkout, Vulkan 1.3 with shaderDemoteToHelperInvocation,
and the Vulkan SDK with validation layers. The first two commands regenerate
the embedded shaders and verify the host interfaces. The third rebuilds
Observatory and runs the native tour. The fourth runs the full audit in
build/renderer/shader-audit. Use -Reuse to recheck an existing capture set.

~~~powershell
./shaders/build.ps1
./renderer-abi.ps1
./observatory.ps1 shader-bench
./renderer-shaders.ps1
~~~
