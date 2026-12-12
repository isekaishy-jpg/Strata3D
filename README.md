# Strata3D

A small Windows x64 game engine written in Strata. The included game, **Skytrail**, is a sunset flight through eight mountain gates. The plane, terrain, water, rings and lettering are all drawn in code.

![Skytrail opening frame rendered by the engine](docs/skytrail.png)

## Run Skytrail

Use a Strata checkout with its matching `std` and `kit` directories. Development and testing used Strata 1.6.0 with optional pointers and allocator interfaces. The compiler and kits are evolving together, so use the same checkout for both.

From PowerShell in this folder, set `STRATA_HOME` to the checkout containing `target/release/strata.exe`, or put the compiler on PATH.

```powershell
.\build.ps1 run
```

With Strata on PATH, `strata run` also works. The release build produces `build/release/Skytrail.exe`. The executable needs no separate game assets.

| Key | Action |
| --- | --- |
| Space | Start, pause, resume or fly again after the finish |
| W / S or Up / Down | Climb or descend |
| A / D or Left / Right | Bank left or right |
| R | Reset to the starting screen |
| Esc | Quit |

Fly the center of the plane through the gold ring. The square shows where level, straight flight would cross its plane. It turns turquoise when lined up. The marks at the top right track hits and misses. Losing focus pauses the flight.

## Use the engine

The reusable code is in [src/engine](src/engine). The game supplies the rest.

- [host.str](src/engine/host.str) owns the Win32 window, event handling, simulation timing and presentation. Implement `host.Game` on a record and pass a pointer to `host.play`. See [game.str](src/game.str) and [main.str](src/main.str).
- [clock.str](src/engine/clock.str) advances simulation at 120 Hz and limits catch-up to 100 ms per frame. When paused the host sleeps until an event arrives.
- [render.str](src/engine/render.str) projects world-space geometry, clips triangles at the near plane and uses a reciprocal-depth buffer. Draw triangles, quads or indexed meshes with flat per-face colors. Camera space uses positive Z forward, X right and Y up.
- [flight.str](src/flight.str) implements the course and scoring independently of the window. [scene.str](src/scene.str) and [hud.str](src/hud.str) build the scene and overlay.

For offscreen rendering, create a `render.Renderer`, call `resize`, call `begin` for each frame and read `color.pixels` before destroying the renderer. Pass an initialized renderer by pointer. Mesh indices must be valid, the camera target must differ from the eye, and near distance and focal length must be positive. The window host renders at 450 pixels high, adjusting width between 480 and 1280 pixels and fitting the image without stretching.

## Build and verify

```powershell
.\build.ps1 build
.\build.ps1 test
.\build.ps1 test -DebugBuild
.\build.ps1 preview
```

The tests cover depth ordering, clipping, simulation timing, gate scoring and a hidden Windows host. The preview command regenerates the opening frame in `docs/skytrail.png` using the same scene code as the game.

This first version uses CPU rasterization and the Strata pixel buffer presenter. It has no GPU backend, asset importer, general-purpose physics system or scene editor.
