# Strata3D

**A 3D game engine for Windows x64, written entirely in Strata.**

Strata3D renders through a software rasterizer or Vulkan, models geometry from signed distance fields, simulates rigid bodies and characters, and streams editable procedural terrain. Games can generate meshes, textures, light maps and sound in code. Skytrail streams separate title and race tracks. It has no third-party native dependencies beyond the Windows system libraries and the Vulkan driver.

Two example games show the engine at work: **[Skytrail](games/skytrail)**, a 64-gate coastal air race, and **[Tidebreak](games/tidebreak)**, a first-person puzzle level on a coastal relay.

> Strata3D is under active development alongside the Strata language and toolchain. Expect APIs to change.

## Features

**Rendering**
- A software rasterizer (reciprocal depth, near-plane clipping) and a Vulkan backend, switchable at run time
- [Layered opaque OpenPBR](engine/RENDERING.md) with energy-preserving rough diffuse, anisotropic GGX, metallic edge tint, independent clear coat, fuzz, RGB thin film, emission and alpha cutouts
- Textured materials (base color, normal, ORM and emission maps) with full mip chains and anisotropic filtering
- Forward+ clustered lighting: up to 128 point, spot and directional lights, with a heatmap to see per-tile light counts
- HDR rendering to RGBA16F, with exposure and Reinhard or filmic tone mapping, plus MSAA
- GTAO or finite-thickness bitmask occlusion, with optional one-bounce screen-space indirect light
- Directional, spot and point shadow maps, HDR probe lighting, atmospheric scattering, procedural clouds and water reflections
- Optional temporal AA with camera and rigid object motion vectors on indexed draws
- [Renderer benchmarks and validation](engine/benchmarks/README.md) with GPU timestamps, per-pass costs, image comparisons and gameplay tests
- GPU timestamp profiling

**UI and text**
- A UI overlay layer: image atlases, nine-slice panels, clipping and opacity, at native resolution with independent layout scaling
- GPU vector text and icons through Slug outlines, plus depth-tested lettering in the world
- Software-renderer parity for every overlay command, and XML/CSS menus through `kit.ui`

**Geometry and assets**
- Signed-distance-field modeling with CSG, repetition and material-aware cuts
- Dual-contouring meshing (centroid or Hermite fits, with adaptive octrees)
- Splines, sweeps, lathes and bevels
- Mesh optimization (welding, vertex-cache and fetch ordering, normal generation)
- QEM simplification, and LOD chains selected by screen-space error
- UV unwrapping and atlas packing, plus triplanar projection
- glTF 2.0 / GLB import and export, and OBJ/MTL export
- Binary asset (`.s3d`) and scene (`.s3s`) formats, with a dependency-hashed cache
- A scene world with generational handles, hierarchy and prefabs

**Physics**
- Rigid bodies through `kit.physics`: box stacks, capsules, continuous collision, triggers and a sweep-and-prune broadphase
- A first-person character controller (Pogo) bridged to the rigid-body world
- Level geometry carved once, so rendering and collision share the same pockets

**Characters and cameras** (the `play` layer)
- Build a controller or camera from parts, like Unity's character controller and Cinemachine or Unreal's movement modes and spring arm: use a ready-made setup, tune any field (the physics and camera kits' own settings, never copies), or plug in your own movement mode, camera body, aim or effect
- Characters with walking (`kit.physics` Pogo), flight and custom modes; movement presets from everyday walking to platformer, arena and heavy
- First-person cameras stabilized on stairs (`kit.camera`), third-person spring arms swept against the scene, orbit, free and placed cameras, with shake, head bob, field-of-view kick, lean and landing dip
- A director with priorities, eased blends that land exactly, and cinematic shots along smooth paths
- One scene for the movement and rigid-body worlds, with moving platforms, zones and checkpoints, carrying and throwing, and pushing loose objects
- A ready-made player options panel (field of view, look, view mode, stabilization, bob, shake, toggles)

**Terrain**
- Procedural heightfield recipes, with volumetric features (arches, tunnels, caves) carved from signed distance fields
- Crack-free stitching between levels of detail, transactional edits with undo and redo, and collision and navigation meshes
- Asynchronous streaming on the `kit.jobs` runtime:
  - chunks build on background workers from immutable recipe snapshots
  - batches are validated and committed whole on the frame thread
  - GPU uploads roll back if any part fails

**Platform**
- A Win32 host: windowing, raw mouse input, borderless fullscreen and VSync control
- A fixed 120 Hz simulation step with interpolated rendering

## Example games

### Skytrail

Fly a twin-engine racer through four coastal districts to Black Relay’s *Afterimage*. Aim for the centre of each gold gate or take the tighter cyan line to chase a higher score. Skytrail starts on Vulkan and falls back to the software renderer.

```powershell
.\build.ps1 run
```

Controls and settings: [games/skytrail](games/skytrail).

### Tidebreak

Restore a coastal relay and clear the channel for a pilot boat. It is a first-person level that brings most of the engine together: the character controller and rigid-body physics, a carried power cell you can throw, a lift, a rising bridge, a HUD and pause menu built with the UI overlay, and generated geometry, light maps, sea, sky and sound. It requires Vulkan.

```powershell
.\build.ps1 tide
```

Walkthrough and controls: [games/tidebreak](games/tidebreak).

## Getting started

**Requirements**
- **Windows x64.**
- **A Strata 1.7 checkout:** the compiler plus its matching `std` and `kit`. The engine and toolchain evolve together, so use them from the same checkout.
- **Vulkan 1.3** with `shaderDemoteToHelperInvocation`. Tidebreak, Observatory and the GPU checks require it. Skytrail can fall back to software.
- **The Vulkan SDK's `glslc`.** Only needed to edit shaders; the compiled SPIR-V ships as Strata source.

Set `STRATA_HOME` to the Strata checkout (the folder containing `target/release/strata.exe`), or put `strata.exe` on your `PATH`. Then, from PowerShell in this folder:

```powershell
.\build.ps1 run          # Skytrail
.\build.ps1 tide         # Tidebreak
.\build.ps1 build        # build the engine, its tools and every game
.\build.ps1 tide-build   # build/release/Tidebreak.exe
```

## Using the engine in your own game

The engine is the Strata kit `strata3d`. A game is a project of its own that uses it from a checkout of this repository, as a dev dependency:

```toml
# strata.toml
[package]
name = "MyGame"
version = "0.1.0"
entry = "src/main.str"
kind = "gui"

[dev-dependencies]
strata3d = "../Strata3D/engine"   # the engine's folder, relative to this manifest
```

Implement `host.Game` and hand it to the host, which owns the window, input, timing and presentation:

```strata
use kit.window.run
use kit.strata3d.host

up fn main() -> i64 {
    var game = MyGame {}   // implements host.Game: window, running, event, update, draw
    return host.play(&game, run.WindowConfig { title: "My Game", width: 1280, height: 720 })
}
```

The game builds against the engine's sources as they are, so engine changes need no install step. A package with dev dependencies can't be installed or packed, so to ship a game, depend on a released engine instead: install it into your kit store with `.\publish.ps1`, and declare it under `[dependencies]` as `strata3d = "0.1.0"`.

The [engine guide](engine/README.md) covers the host, rendering, the UI overlay, materials and lighting, and asset building. [Skytrail's source](games/skytrail/src) is a compact reference game.

## Repository layout

| Path | Contents |
|---|---|
| [`engine/`](engine) | The engine: the kit `strata3d` |
| [`tools/`](tools) | Terrain Lab, the terrain tool, benches, and the engine and terrain test suites |
| [`games/`](games) | The example games, each its own project: [`skytrail`](games/skytrail), [`tidebreak`](games/tidebreak) |
| [`shaders/`](shaders) | GLSL sources, and the script that compiles them into the engine |
| `build.ps1`, `publish.ps1` | Builds, runs, tests and publishes |
| `terrain.ps1`, `jobs.ps1` | Terrain and job-runtime verification |

The repository root is the engine's Strata workspace (`engine` and `tools`). Each game builds from its own folder and uses the engine folder as a dev dependency, with nothing to publish.

## Testing

```powershell
.\build.ps1 test                # engine, tools and game tests
.\build.ps1 test -DebugBuild    # the same in debug builds, with runtime checks
.\build.ps1 gpu                 # Vulkan readback, presentation and window checks
.\openpbr.ps1 -Mode all         # live material comparisons, window checks and gallery
.\openpbr.ps1 -Mode lab         # interactive vertex and texture painting, decals and material study
.\openpbr.ps1 -Mode profile     # presented Vulkan sweep, no readback
.\openpbr.ps1 -Mode stroke      # continuous paint benchmarks
.\terrain.ps1                   # terrain suites, routes, Terrain Lab and a real-window smoke run
.\jobs.ps1                      # the job runtime and asynchronous terrain streaming
```

The core test suites run without a GPU. The Vulkan checks and [OpenPBR study](examples/openpbr/src/openpbr_study.str) require a Vulkan device and the matching Strata checkout with `kit.openpbr` and `kit.texture`. See the [material lab controls](engine/RENDERING.md) and [renderer benchmarks](engine/benchmarks/FINISH.md).

## Roadmap

- Profile shadow updates, cache static casters and expand atlas coverage.
- Compare temporal AA with MSAA during camera motion and add dedicated temporal filtering for AO and indirect light.
