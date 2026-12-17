# Coastal Observatory

Run `./observatory.ps1` from Strata3D in PowerShell on Windows with a Vulkan 1.3
driver supporting `shaderDemoteToHelperInvocation` and Strata installed. Set `STRATA_HOME` to the language checkout if it
is not next to Strata3D. The first launch cooks the bridge and warms Vulkan
pipelines. The app opens on a moving route. Escape exits. The original
eight crossing fixtures remain available with `./observatory.ps1 crossing`.

See the [shader review](../../engine/benchmarks/SHADER_REVIEW.md) for
native 1440p captures, the measured pass costs and reproducible comparisons.
The balanced and high visits use the new surface finishes and outdoor
lighting automatically. For marine shading, depth measurements and the
wind-driven ripples see [water and surfaces](../../engine/benchmarks/WATER_AND_SURFACES.md).
The first launch after changing shaders rebuilds
the driver pipeline cache.

Run `./observatory.ps1 shader-matrix -Validation` to exercise a cold
direct frame, AO only, AO plus GI, GI only, and repeated direct and combined
frames. The sequence includes the hall, dock and trees. For a full check
after a build, run `./renderer-shaders.ps1`. The script verifies repeated
captures, then runs the native 1440p benchmark and a separate per-family
timing pass. Results go to `build/renderer/shader-audit`.

The windbreak uses six seeded shapes, two mesh detail levels and separate
trunk and needle draws. Planting follows the triangulated half-metre
height field. The headlands use a separate volumetric mesh for the arches.
Continuous mesh coordinates select the mineral, wet rock, scree, lichen
and heath colours and their roughness and occlusion response.

| Input | Action |
|---|---|
| 1 through 6 | Headland, service road, instrument hall, antenna drive, harbour, storm flight |
| R | Restart from dawn and clear overrides |
| F, G | Fly from the current pose, walk from the tunnel entrance |
| WASD, Shift, E/Q | Move, boost, rise or descend in flight |
| Mouse, Left Alt, click | Look around, release cursor, capture again |
| Space, period, brackets | Pause, step one 60 Hz tick, seek back or forward one second |
| T | Cycle authored weather, dawn, noon, storm, night |
| O, L | Cycle door and lamp independently through authored, off or closed, on or open |
| F5, F7 | Save and restore the last bookmark for this detail level |
| F6 | Toggle clusters, motion and rejection diagnostics |
| F8, Tab, arrows, Enter, Escape | Graphics, change page or value, confirm, cancel |
| F9, F10 | Cycle frame, pass, memory and draw overlays, export recent frames |

Walk east through the tunnel, cross the bridge and turn south into the hall
or north to climb the stairs. The freight lift is on the south side midway
across the bridge. Wait for the platform to align before stepping on or off.
Walking tests the authored decks, door and stair heights. It does not model
dynamic body collisions. Switch to flight for the caves and trees. Pausing
freezes simulation while leaving camera inspection active.

`visit-high` uses the same poses and attachment coordinates. It increases
bridge tessellation, coastal sampling, tree geometry, material and reflection
resolution, fog and cloud sampling and shadow cascade count. The 512-pixel
shadow limit still applies. Settings and bookmarks live under
`build/observatory/<mode>`. Bookmarks record the current tick, route, pose,
overrides, seed, last 64 commands with simulation ticks, graphics settings,
active view's automatic scale feedback and GPU exposure. Loading causes a
camera cut. It does not serialize temporal images, page residency or inactive
view histories. The explicit save is the only meter readback.

## Regression modes

Run `./observatory.ps1 <mode>`. Add `-NoBuild` for an unchanged executable.
Use `-Validation` for correctness runs. Each offline launch prints its own
output directory. The binary can also run directly with `--<mode>` from a
dedicated folder. `--cook` forces a replacement of that folder's bridge
bundle. Start in an empty directory to test recovery from missing files.

| Mode | Output |
|---|---|
| shader-bench | Native 2560 x 1440, 12 settled cameras in forward and reverse order, 26 measured frames each. Each block in obs.log gives the starting frame offset in frames.csv. Use the median of the final 16 frames. |
| shader-inspect | Fixed-step dock impact and waterline crossing, eight shader inspection views and per-pass timings. Fails if the dock never emits spray. |
| no-ssr | Repeat the shader inspection sequence using only the sky for above-water reflections. |
| planar | Exercise the optional flat mirror in the standalone crossing fixture. |
| tour, tour-high | 32 stills after residency settles and eight accumulation frames at each pose |
| tour-direct, tour-general | Same balanced poses with direct submission or general surface shader |
| tour-buffers | Additional FP16 linear RGBA and XY motion, previous and current depth |
| motion, motion-direct | Moving images including consecutive simulation ticks around transitions |
| queue, queue-high | Two laps in a 1920×1080 window with real presentation, no readback or streaming wait |
| tails, tails-high | Same simulation offscreen, synchronous fence, no presentation or readback |
| queue-smoke, visit-smoke | Short presentation and scripted interactive checks |

Join `obs.log` serial to `frames.csv` parent. The final two presentation
iterations drain timestamp slots. Discard warm-up frames 1–24. Read
`routes.csv` for actual packet paths. The tour runs without a mirror capture. Bit 1 previously tracked planar
submission and stays clear. The other observed bits report depth pyramid (2), diffuse field (4), media and clouds (8),
spray (16), deformation (32), temporal reconstruction (64) and exposure (128).
Settled stills OR the per-frame bits for each shot. Use the frame export for
individual costs. A ready page can still have a pending finer request.

See the [shader audit](../../engine/benchmarks/SHADER_STABILIZATION.md) for
the settings matrix, image comparison procedure and measured GPU costs.

## Editing the scene

[tour.str](src/tour.str) owns all poses, climate and event times.
[station.str](src/station.str) advances one shared retained world.
[crossing.str](src/crossing.str) owns the recipe and assembly pivots.
[works.str](src/works.str) places stairs, rails, drainage, utility lines
and dock fittings. [actuator.str](src/actuator.str) swaps a single
cylinder sleeve while preserving its entity, transform and motion contract.
[coast.str](src/coast.str) and [windbreak.str](src/windbreak.str)
own the coast, galleries and planting surface. [hall.str](src/hall.str)
builds the light transport model and visible walls from the same dimensions.
The controller and graphics panel are consumers of this scene. No game
save format or audio assets are required.
