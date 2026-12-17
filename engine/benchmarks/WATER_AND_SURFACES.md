# Observatory water and surface shading

## Water depth and short waves

Marine water resolves a separate optical path through the surface. The
direct pass filters sunlight at the receiver. The ocean pass also attenuates
the ambient sky component of submerged receivers, using their reconstructed
height below mean sea level. Along the refracted ray, the in-scattering
source decays with depth. For downward cosine `u`, extinction `k`, distance
`s` and near-surface source `L`, the integrated contribution per channel is
`L * (1 - exp(-k * s * f)) / f`, where `f = 1 + 1.32 * u`. The coefficient
1.32 approximates the longer path of diffuse skylight. A missed bottom
uses the optically deep limit. The forward fallback has combined radiance
and cannot filter the receiver's ambient term separately.

A reflection ray now refines a depth crossing using the ratio of ray
depth to visible depth. On a plane this ratio is linear in distance along
the ray. Interpolating the crossing reduces false bands on oblique walls.
If the near sample is missing, refinement falls back to bisection. As with
other screen-space traces, the estimate breaks down on silhouettes.

The ocean lab reads linear RGB from the transmission diagnostic over a
single light matte receiver. No waves, surface reflection or tone curve
enter this measurement. The brightness must decrease as the plate descends.

| Water above plate (m) | Red | Green | Blue |
|---:|---:|---:|---:|
| 0.25 | 0.3386 | 0.3726 | 0.3657 |
| 2 | 0.0632 | 0.2009 | 0.2377 |
| 7 | 0.0040 | 0.0518 | 0.0901 |
| 18 | 0.0036 | 0.0250 | 0.0399 |

Two short-wave bands use 24 Fourier modes each with gravity and surface
tension dispersion. Wind steers their amplitudes and travel direction.
The water compute pass writes their gradients into the remaining half of
the existing 1 MiB allocation. The 10 m and 1.87 m tiles repeat in surface
coordinates. Unresolved detail fades into roughness. The four displaced
waves still define geometry, buoyancy and impacts. The short waves only
change shading and need the compute path. The `foam_us` timestamp includes
both ripple generation and foam.

Native 2560 × 1440 balanced runs on the GTX 1070, in milliseconds.
Each camera value averages medians from both traversal orders. The last
column includes every pass in the main submission. The GPU cost increased
most where the near surface fills the view. Both builds use local reflections
and neither submitted a mirror capture.

| Run | Water draw | Foam and ripple compute | Main GPU |
|---|---:|---:|---:|
| Dock before | 3.242 | 0.042 | 18.826 |
| Dock after | 3.735 | 0.052 | 19.492 |
| Twelve cameras before | 1.313 | 0.039 | 18.531 |
| Twelve cameras after | 1.471 | 0.050 | 18.788 |

[Previous build rerun](ocean27/prior.csv) and [updated build](ocean27/final-native.csv).
The inlet comparison at tick 2960 isolates the reflection bands on the right
wall. Some bright speckles remain along the wall silhouette.

## Ocean update

Observatory now enables `outdoors.System.screen_reflections`. The marine
shader traces nearby opaque surfaces in the current view with up to eight
probes and two refinements. It fades misses into the environment. This
works in the hybrid renderer without selecting the scene-wide trace pass.
The TRACE effect bit gates the local trace. Explicit planar or scene-wide
trace requests take precedence through `features.apply`. The standalone
`planar` fixture exercises the retained mirror path.

The 256² foam grid tracks 16 m around the camera at 6.25 cm per cell.
Up to 16 `waves.Pile` sections seed foam in world space, including hidden
sides. The other sources are wave compression, wakes and visible depth
contact. The alpha channel stores a periodic texture of overlapping
rounded voids, pores and flecks. Fine and coarse detail fade independently.
At a paused tick, changing wakes or piles resets the old simulation.
On a moving timeline, the previous field drifts and decays normally.

Compare [the archived build rerun](ocean26/baseline.csv) and
[the ocean update](ocean26/updated.csv) in milliseconds at native 1440p.
These are means of per-camera medians over both camera orders. The last
column estimates GPU work by adding the separately timed submissions.
It does not measure wall time or presentation.

| Sample | Main | Water within main | Foam compute within main | Separate mirror | Sum |
|---|---:|---:|---:|---:|---:|
| Dock before | 18.105 | 2.511 | 0.031 | 1.393 | 19.498 |
| Dock after | 19.013 | 3.241 | 0.042 | 0 | 19.013 |
| Twelve cameras before | 18.614 | 1.137 | 0.028 | 0.747 | 19.360 |
| Twelve cameras after | 18.966 | 1.333 | 0.040 | 0 | 18.966 |

The extra work in the water shader consumes much of the capture saving.
Small differences are sensitive to GPU load. Thin objects and occluded
surfaces can still disappear from a traced reflection. The projected
refraction lookup blends back to the straight path around uncertain hits.
It can still alias at submerged edges.

To compare the exact same impact, run `shader-inspect` and `no-ssr`
through observatory.ps1. Use water-64-2604.png to see the breaking crest.
The foam diagnostic uses red for shaded foam weight, green for accumulated
coverage and blue for immediate contact. The two foam diagnostics matched
pixel for pixel. The headless ocean lab also checks that the last pile
slot alone can generate coverage and a history cut clears it.

## Earlier native GPU time

On the GTX 1070 the previous build averaged 17.49 ms and the updated
build averaged 18.00 ms. Surface lighting accounts for the largest
increase. The combined world pass is approximately flat. The 300 FPS
budget of 3.33 ms remains out of reach. These figures measure offscreen
GPU duration. A live visit also pays for CPU simulation, presentation
and separate reflection submissions.

Milliseconds at 2560 x 1440, balanced tour. Each row averages two
medians, one in each camera order. Each median uses the final 16 of 26
draws after settling. The twelve cameras have equal weight. Water,
composition, sky and foam are components of World. The surface column
includes the hybrid depth prepass. Reflection capture is independent.

| Camera | Prior GPU | GPU | Prior surface | Surface | World | Compose | Water | Foam | Sky |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| crossing | 12.67 | 12.67 | 4.31 | 4.60 | 2.67 | 1.52 | 0.67 | 0.025 | 0.46 |
| lamp | 17.74 | 19.58 | 8.08 | 10.15 | 2.60 | 2.09 | 0.30 | 0.028 | 0.18 |
| sealed | 24.91 | 26.08 | 14.51 | 15.83 | 2.50 | 2.46 | 0.01 | 0.028 | 0.00 |
| door | 27.89 | 29.20 | 17.55 | 18.99 | 2.52 | 2.44 | 0.04 | 0.027 | 0.01 |
| dawn | 14.75 | 15.14 | 4.86 | 5.21 | 4.32 | 1.51 | 2.32 | 0.026 | 0.46 |
| tunnel | 14.78 | 14.85 | 5.36 | 5.61 | 2.45 | 2.23 | 0.06 | 0.025 | 0.13 |
| servo | 14.59 | 14.97 | 5.11 | 5.63 | 2.53 | 2.17 | 0.17 | 0.025 | 0.17 |
| dock | 17.07 | 17.73 | 6.06 | 6.55 | 4.77 | 1.98 | 2.50 | 0.031 | 0.25 |
| dive | 14.99 | 14.75 | 3.65 | 4.28 | 3.83 | 1.87 | 1.92 | 0.029 | 0.00 |
| cavern | 16.09 | 16.29 | 4.13 | 4.51 | 4.86 | 2.33 | 2.48 | 0.030 | 0.02 |
| inland | 20.65 | 20.91 | 9.38 | 9.96 | 4.37 | 1.76 | 2.30 | 0.027 | 0.28 |
| night | 13.72 | 13.80 | 5.49 | 5.79 | 2.68 | 1.51 | 0.50 | 0.028 | 0.63 |
| Mean | 17.49 | 18.00 | 7.37 | 8.09 | 3.34 | 1.99 | 1.11 | 0.027 | 0.22 |

[Previous](shaders25/previous.csv), [updated](shaders25/updated.csv)
and [input hashes](shaders25/inputs.json). The previous executable is
the archived shader24 candidate, rerun for this comparison. The new
water impacts change a small number of translucent triangles. This is
a whole-build comparison including changes in lighting, material
response and effect placement. The fixed camera list excludes the
retimed spray bookmark.

An [intermediate run](shaders25/intermediate.csv) averaged 19.33 ms.
The subsequent changes included selecting smaller exterior shaders when
every receiver in a draw misses the rectangular light and both probe
volumes, rejecting back-facing area lights early, removing an unsuccessful
shadow gather experiment and shortening the underwater trace. A separate
[repeat](shaders25/repeat.csv) with other CPU checks active averaged
18.58 ms. The updated and repeat runs produced identical PNGs for all
twelve views. Avoid attributing small timing differences to a single
change across runs.

## Reproduction

From the repository root with STRATA_HOME pointing at the Strata checkout,
run the following commands. Give the Python fixture a fresh output name.

```powershell
./renderer-abi.ps1
./observatory.ps1 -Mode shader-inspect -Validation
./observatory.ps1 -Mode shader-bench
python engine/benchmarks/shader_fixtures.py water-review
```

The inspection run holds the camera on the moving water at the pilings,
then samples the route through a dive at 60 fixed simulation steps per
second. It also saves eight inspection views. The spray bookmark now
uses tick 2576 so it follows a measured rising wave impact. The ordinary
direct and indexed tours matched on 32 of 32 PNGs. The general material
route differed by at most one RGB code value. The high, general, balanced,
direct, inspection and no-indirect runs completed with no Vulkan validation
or synchronization errors.

## Limits

The wave field drives geometry and buoyancy. Capillary waves, foam and
caustics are shading effects. Foam uses a camera-local simulation with
screen depth for contact, so it cannot remember a distant offscreen wake.
Underwater reflection and refraction can lose occluded objects or miss the
viewport. Deep scatter, a sky approximation and an undistorted sample
cover these cases. The underwater scatter uses an analytic approximation
for suspended matter. Caustics use projected bands modulated by the sun
and shadows. The planar capture still omits shadow and indirect passes.

The isotropic rectangle path integrates separate base and coat lobes.
Directional anisotropy, film and sheen use four-point quadrature, which
can undersample a narrow lobe on a nearby large emitter. Glossy occlusion
uses a roughness and view-angle approximation. Mean-normal variance is
preserved in the engine-generated normal chain. Existing prefiltered or
compressed assets can already have lost that information.
