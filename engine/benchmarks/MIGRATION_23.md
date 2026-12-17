# Adopting the 2.3 renderer

Use [Coastal Observatory](../../examples/observatory/README.md) as an integration
client and [Study](../../examples/openpbr/src/openpbr_study.str) for the fixed
workload. Keep the current game build as a separate reference until the
combined migration.

## Before changing a client

1. Keep the current captured routes, save formats, camera cuts, input
   ownership, sound mix and UI drawing order. Record frame time independently
   of capture. The two-flight window path publishes timestamp rows later.
2. Match the paired Strata and Strata3D source manifests. Regenerate embedded
   modules after changes under `shaders`. Run `./renderer-abi.ps1`. A shader
   compiled against an older light table can read data at the wrong offset.
3. Test `./renderer-check.ps1 -EngineOnly`. For headless asset services use
   [Animation Lab](../../tools/src/animation_lab.str). It imports glTF and
   GLB, samples poses, cooks a rig and clip, reloads both and checks malformed
   input. It needs neither a surface nor a graphics driver at runtime.

## Asset and pose migration

- Keep stable logical IDs on [mesh references](../src/assets/world.str).
  [Scene IO](../src/assets/sceneio.str) keeps compatibility with plain
  scenes. Select optional identities when saving rich assets. Never write
  Vulkan handles, map slots or material row indices into authored files.
- Add CPU meshes to [Library](../src/render/scene.str) and register named
  [palette](../src/render/palette.str) definitions. The meshes, LOD chains,
  backing maps and streams are borrowed. Hold them through teardown. The
  library resolves logical bindings and checks device and generation.
  Retry after a failed outer upload. Avoid freeing or resizing arrays
  containing borrowed objects.
- Version the input recipes, dependency fingerprints, mesh slots, UVs and
  paint topology. Rebuild derived S3PK pages on mismatch. Keep the coarse
  geometry and mip tail available. `Plan.begin` resets demand, so request
  every visible view and reflection before one `Library.pump` at a frame
  boundary. Draw while upgrades are pending. The last complete publication
  stays live on refusal. Drain the stream before destroying the jobs runtime.
  [Dockyard](../../examples/observatory/src/dockyard.str) shows the file
  path and [Transfer Lab](../../examples/observatory/src/transfer_lab.str)
  demonstrates cancellation, admission limits and corruption.
- `kit.anim.interchange` now follows the glTF identity default for absent
  inverse binds. Re-export assets that accidentally depended on inferred
  rest matrices. Authored rigs can still derive their own binds. The
  conservative deformation envelope is wider on nonuniform or sheared
  transforms. Rebuild cached bounds. Keep collision geometry independent of
  visual LOD and explicitly remap or invalidate paint after retopology.
- Assign GPU skin slots with [deformation](../src/gpu/deformation.str)
  and `Library.animate`. Stage current and previous palettes before drawing
  either a capture or the main view. Commit the rendered pose only after
  a successful frame. Keep the simulation on its own timebase. Reset
  correspondence on a cut, skipped draw, incompatible topology or new
  device. See [machine](../../examples/observatory/src/machine.str) and
  [hoist](../../examples/observatory/src/hoist.str).

## Per frame

1. Set client dimensions and install `RenderSettings` before backend
   selection. Read `effective` and [feature status](../src/render/features.str).
   Migrate saved preferences with the versioned settings loader. Consume
   fallback reasons, the active plan and measured counters. A supported
   feature can have no eligible receiver this frame.
2. Use `Renderer.select_view` for distinct camera histories. A camera cut
   invalidates temporal data without evicting the world. Set view quality
   and the medium before the first auxiliary pass. A mirror should use
   the same animation time and lights and exclude recursive surfaces.
   Request a supported capture size. If a request is busy, retain the
   last published capture and record its age.
3. Begin the main camera, apply the environment once, submit the retained
   scene, then add local sources and translucent receivers. Give the sky and
   ocean their reserved IDs. Use `begin_mesh` only for complete offscreen
   mesh draws. Use `begin` for the normal window, mixed CPU overlays or
   partial output. Draw UI at display resolution. Finish and present
   before advancing pose history.
4. Use fixed source radiometry and measured emitter units. Check
   [OpenPBR coverage](R23_RESULTS.md#m3--measured-material-and-light-response)
   before enabling compensation or replacing baked lighting. Separate
   distant sky, local irradiance and visible-surface bounce. Bind a
   compatible field for each active region and disable it on exit.
5. On a graphics change compare `device_key`, recreate dynamic resources
   and invalidate cached handles. Keep the graphics panel in the normal
   event loop ahead of gameplay. Release mouse capture on focus loss,
   minimize or opening the panel. The example hosts own input and window
   policy. GPU exposure readback is explicit and intended for bookmarks.
6. Use `Timeline.record` for a long trace and `export_csv` plus
   `export_routes` after draining timestamps. Join auxiliary work by
   submission and parent. Device timestamps, wall
   intervals and memory estimates describe different quantities.

## Skytrail handoff

Leave game integration for a single coordinated pass. The current
[flight scene](../../games/skytrail/src/scene.str) issues immediate
geometry. The [title port](../../games/skytrail/src/sound_port.str)
also draws quads. Switching the backend alone does not confer mesh
visibility, velocity, world-space lighting or retained material identity.

1. Record title orbit, selection, cockpit, finish spin, restart, two
   approach lines and poor-weather reference frames first. Keep the
   existing game and audio clocks and interpolated race pose. Treat
   restarts, teleports, track swaps and camera switches as cuts.
2. Move one gate, racer and shoreline into retained meshes. Author
   normals, UV seams, scale, thin-surface policy and opaque blockers.
   Preserve distinct IDs for racers, gates, moving finials, water and
   sky. Keep translucent trails and HUD separate. Compare conventional
   and packed frames before opting into regrouping. Keep the CPU path
   until the game can render with unsupported features disabled.
3. Preserve the existing F1 menu, profile saves, cursor release and
   graphics preferences. Map the engine panel commands once. Do not
   let a camera cut or graphics change restart music. Use a dedicated
   mirror slot, independent history per view and the same sky clock
   through the final camera spin. Never use the previous camera's
   depth as a hard visibility test.
4. Measure native 1080p, including fast camera motion, exposure, alpha,
   markers, UI, stream misses, device rebind and real presentation.
   The populated hall and reflection tails still make a blanket
   full-quality default risky. Start with the required local passes
   and check memory admission and actual coverage before raising caps.

### Dependency readiness

- Renderer. Use the [release evidence](R23_RESULTS.md). The core medium
  and irradiance types live in `core.media` and `core.irradiance`.
  `assets.volume`, `assets.transport` and `assets.lightmap` supply the
  CPU field, trace scene and baked pages. Register the field before
  view submission. Wind, animation and material revisions have separate
  invalidation rules. Rebuild shader arrays, rig bounds and old cooks.
- UI and text. The inspector and window checks exercise kit draw lists,
  virtual rows, text and Slug. Title art, game menu focus, scaled icons
  and input conflict testing remain game work.
- Audio. [SkySound](../../games/skytrail/src/sky_sound.str) still requests
  `dead_current.flac` for menus and `afterimage.mp3` for flight. Both
  files are present locally. [AudioSystem](../src/audio/system.str)
  owns voices and the device. This pass did not run listening, latency,
  packaging, underrun or audio device-loss tests. Confirm those with
  the audio work before combining changes.
- Game. Recheck course timing, scores, saves, key rebinding, UI, mouse
  capture, focus and recovery in the combined build. No game or audio
  changes, publication or asset distribution are part of this pass.

