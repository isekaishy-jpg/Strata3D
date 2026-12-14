# Strata3D

**A 3D game engine for Windows x64, written entirely in Strata.**

Strata3D renders through a software rasterizer or Vulkan, models geometry from signed distance fields, simulates rigid bodies and characters, and streams editable procedural terrain. Games describe their worlds in code: meshes, textures, light maps and sounds are generated at run time, so the executables ship without asset folders. It has no third-party native dependencies beyond the Windows system libraries and the Vulkan driver.

Two example games show the engine at work: **[Skytrail](games/skytrail)**, a sunset flight through eight mountain gates, and **[Tidebreak](games/tidebreak)**, a first-person puzzle level on a coastal relay.

> Strata3D is under active development alongside the Strata language and toolchain. Expect APIs to change.

## Features

**Rendering**
- A software rasterizer (reciprocal depth, near-plane clipping) and a Vulkan backend, switchable at run time
- Physically based forward shading modelled on the opaque base of OpenPBR: GGX specular, metalness, dielectric IOR, emission and alpha cutoff
- Textured materials (base color, normal, ORM and emission maps) with full mip chains and anisotropic filtering
- Forward+ clustered lighting: up to 128 point, spot and directional lights, with a heatmap to see per-tile light counts
- HDR rendering to RGBA16F, with exposure and Reinhard or filmic tone mapping, plus MSAA
- Screen-space ambient occlusion and one-bounce indirect light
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

Fly a plane through eight gold rings over a sunset landscape. It is the smallest complete game on the engine: six modules that use the host, both renderers, the HUD and the settings panel. It starts on Vulkan and falls back to the software renderer.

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
- **A Vulkan driver.** Optional for Skytrail (it falls back to software); required for Tidebreak and the GPU checks.
- **The Vulkan SDK's `glslc`.** Only needed to edit shaders; the compiled SPIR-V ships as Strata source.

Set `STRATA_HOME` to the Strata checkout (the folder containing `target/release/strata.exe`), or put `strata.exe` on your `PATH`. Then, from PowerShell in this folder:

```powershell
.\build.ps1 run          # Skytrail
.\build.ps1 tide         # Tidebreak
.\build.ps1 build        # build the engine, its tools and every game
.\build.ps1 tide-build   # build/release/Tidebreak.exe
```

## Using the engine in your own game

The engine is the Strata kit `strata3d`. A game is a project of its own that depends on it:

```toml
# strata.toml
[package]
name = "MyGame"
version = "0.1.0"
entry = "src/main.str"
kind = "gui"

[dependencies]
strata3d = "0.1.0"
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

Install the engine into your kit store with `.\publish.ps1` before building the game. During engine development, `.\publish.ps1 -Replace` swaps a changed build of the same version. `build.ps1` does this automatically for the bundled games. Strata's upcoming development-dependency manifests will let a game use the engine's source directly, without this step.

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

The repository root is the engine's Strata workspace (`engine` and `tools`). Each game builds from its own folder against the published engine.

## Testing

```powershell
.\build.ps1 test                # engine, tools and game tests
.\build.ps1 test -DebugBuild    # the same in debug builds, with runtime checks
.\build.ps1 gpu                 # Vulkan readback, presentation and window checks
.\terrain.ps1                   # terrain suites, routes, Terrain Lab and a real-window smoke run
.\jobs.ps1                      # the job runtime and asynchronous terrain streaming
```

The test suites run without a GPU. `gpu` needs a Vulkan device, and checks each renderer path against the software rasterizer.

## Roadmap

- **Shadows:** directional first, then spot lights, with the cost of shadow-map updates measured.
- **Temporal rendering:** motion vectors and history, then temporally stable AO and indirect light, and temporal AA compared against MSAA.
- **Development dependencies:** once Strata ships development-dependency manifests, games will use the engine's source directly, without publishing.
