# Strata3D engine guide

The engine is the kit `strata3d` (this folder). A game imports its modules as `use kit.strata3d.<module>` and uses this folder as a dev dependency, or an installed version for a release (see the [repository README](../README.md)).

See the [2.3 rendering worklist](benchmarks/WORKLIST_23.md) and [preflight findings](benchmarks/PREFLIGHT_23.md) for planned development. The [2.2 implementation report](benchmarks/R22_RESULTS.md) and [client guide](benchmarks/ENGINE_22_GUIDE.md) describe the current renderer.

## Layout

The kit is organized by layer. A module imports only from its own layer or the layers below it; `tools/src/layer_checks.str` enforces this in the test suite.

| Layer | Modules | May import |
|---|---|---|
| [`core`](src/core) | `geometry`, `material`, `affine`, `camera`, `clock`, `controls`, `texture`, `lighting` | none |
| [`mesh`](src/mesh) | `sdf`, `solid`, `model`, `meshopt`, `simplify`, `lod`, `uv`, `spline`, `atlas`, `clearance`, `wavefront` | core |
| [`assets`](src/assets) | `asset`, `gltf`, `cache`, `sceneio`, `world`, `texasset` | core, mesh |
| [`gpu`](src/gpu) | `vulkan`, `vkprocs`, `shaders` (generated), `surface`, `sampling`, `timing`, `visibility`, `display`, `overlay` | core |
| [`ui`](src/ui) | `gpu` (kit.ui draw lists onto the Vulkan overlay), `layer`, `outlines`, `pixels` | core, gpu |
| [`render`](src/render) | `render`, `canvas`, `host`, `texture_upload` | core, mesh, assets, gpu |
| [`physics`](src/physics) | `physics`, `spatial` | core, mesh, assets |
| [`play`](src/play) | `scene`, `character`, `movement`, `look`, `intent`, `camera`, `effects`, `director`, `setup`, `follow`, `movers`, `zones`, `interact`, `shot`, `options`, `options_panel`, `sound` | core, mesh, assets, physics, audio |
| [`audio`](src/audio) | `system`, `bus`, `fx`, `mix`, `room`, `falloff`, `emitter`, `live`, `procedural`, `music`, `options` | core |
| [`terrain`](src/terrain) | `terrain_gen`, `sdf_field`, `sdf_extract`, `terrain_world`, `terrain_sim`, `terrain_async`, `terrain_exec`, `terrain_session` | any |

Rules worth knowing:
- **Full import paths.** Import every engine module by its full path, `use kit.strata3d.<layer>.<module>`, never a bare sibling name.
- **Headless physics.** Physics never reaches the GPU, so simulations stay headless.
- **Assets without the GPU.** `texasset` describes and decodes textures; uploading them is `render/texture_upload`.
- **The view camera** (`Camera`, `look_at`) lives in `core/camera`. `render` re-exports it, so `render.Camera` keeps working.

## Use the engine

The reusable code is in [engine/src](src), the `strata3d` kit. The game supplies the rest.

- [host.str](src/render/host.str) owns the Win32 window, event handling, simulation timing and presentation. Its event callback receives pointer positions in framebuffer coordinates and returns true to consume an event and request a redraw. Implement `host.Game` on a record and pass a pointer to `host.play`. See [game.str](../games/skytrail/src/game.str) and [main.str](../games/skytrail/src/main.str).
- [clock.str](src/core/clock.str) advances simulation at 120 Hz and limits catch-up to 100 ms per frame. When paused the host sleeps until an event arrives.
- [physics.str](src/physics/physics.str) exports rigid bodies to Pogo through `export_pogo_scene`. Pass the paired proxy and stable ID slices to `tick_scene_ids` before advancing the world. Resolve a body contact with `pogo_body_index(ids[contact.index])` using that tick's mapping. Grabs and trigger filtering can change proxy indices. Clearing the physics world retires its IDs. Call `controller.remap_ground(null)` when replacing the whole world. Upright boxes carry translation and yaw. Strongly tilted boxes and curved shapes use translating world bounds. See Maintenance Bay for wall contact and pushing.
- [camera.str](src/core/camera.str) interpolates first-person positions between physics ticks. Call `motion.capture(position)` before each tick and `motion.cut()` on a teleport, respawn or mode switch. During a host draw, use `r.view_frame.eye(&motion, position)` with the latest look direction. The host redraws between ticks while the eye moves. Standalone snapshots use the current position. Terrain Lab uses the same helper with its own clock via `motion.sample(position, timer.fraction())`. This preserves the controller's vertical motion, including small floor variations.
- [render.str](src/render/render.str) projects world-space geometry, clips triangles at the near plane and uses a reciprocal-depth buffer. Draw triangles, quads or indexed meshes with flat per-face colors. Camera space uses positive Z forward, X right and Y up.
- [flight.str](../games/skytrail/src/flight.str) implements the course and scoring independently of the window. [scene.str](../games/skytrail/src/scene.str) and [course_hud.str](../games/skytrail/src/course_hud.str) build the scene and overlay.

For offscreen rendering, create a `render.Renderer`, call `resize`, then optionally call `select(render.Backend.Vulkan)`. For each frame call `begin`, submit geometry, call `finish` once and draw any HUD into `color.pixels`. Switch backends between frames. Pass an initialized renderer by pointer. Mesh indices must be valid, the camera target must differ from the eye, and near distance and focal length must be positive. The host uses a 450-unit-high canvas and adjusts its logical width between 480 and 1280. Windowed apps use `renderer.canvas` for rectangles before and after geometry. The host flushes the canvas and presents the frame. The game exposes its window state to the host with `window()`. See [controls.str](src/core/controls.str).

## Building a player

The [`play`](src/play) layer is a toolkit for controllers and cameras. Use a ready-made setup, tune any of its fields, or write your own part. [Pogo Lab](../games/pogo/src/pogo_lab.str) is the smallest example.

```strata
use kit.strata3d.play.scene
use kit.strata3d.play.setup
use kit.strata3d.play.movement
use kit.strata3d.play.intent

var sc = scene.Scene.new()               // the world a character moves through
_ = sc.solid(v.vec3(-5.0,-0.5,-5.0), v.vec3(5.0,0.0,5.0))
var player = setup.FirstPerson {}
player.setup(v.vec3(0.0,0.0,0.0), 0.0, 0.0, movement.walker())

// each fixed tick, and each frame:
player.tick(&sc, intent.from_keys(app), clock.STEP)
r.begin(player.view(&r.view_frame), sky)
```

- **The scene** holds the physics kit's bodies (`sc.bodies`), an optional broadphase and triangle mesh, and the engine's rigid world (`sc.rigid`), and advances them in one order: `begin`, every character's `tick`, `end`. `rigid_mode` says how the rigid world takes part: `Off` (the game steps it), `Stepped`, or `Shared` (characters meet its bodies, and the physics kit's own coupling moves loose ones: each controller's recorded pushes, momentum-based and capped by its tuning's `max_push_force`, and its weight on what it stands on are applied back as impulses; `pushing` and `support` switch them off). `share` copies scene colliders into it as static boxes. `Scene.move`, `raycast` and `ground` are the building blocks for custom movement. Surface presets (`ice`, `grip`, `soft`, `pushable`) set a body's friction and push behaviour.
- **A character** has movement modes. `walk` is the physics kit's whole `pogo.Controller`, so `character.walk.tuning` is a `pogo.Tuning`. `fly` is free flight, with or without collision. A custom mode is any value with `fn tick(self, c: *Character, t: *Step) -> i32`, registered with `add_mode`; it returns `STAY` or the next mode. `spawn`, `teleport` and `respawn` are camera cuts. `events` reports jumps, landings, walls and mode changes each tick.
- **Movement presets** return a `pogo.Tuning`: `legacy` (the kit's defaults), `walker` (stairs and seams stay grounded), `explorer`, `heavy`, `platformer`, `arena`, `rugged`.
- **A virtual camera** runs body, then aim, then effects, then lens each tick. Bodies: `attach` (first person, with `kit.camera`'s stabilizer in `attach.stab` and ceiling clearance), `boom` (third person: a spring arm swept against the scene, with shoulder side, zoom range, follow lag, pull-in and recovery, and optional swing behind the motion), `orbit`, `free`, `fixed`, or your own with `set_body`. Aims: `pov` (the `Look`), `look_at`, or your own with `set_aim`. It follows anything with an `anchor` method (`set_target`).
- **Effects** add to the shown pose without moving anything: trauma `shake` (also from hard landings), head `bob`, a field-of-view kick with speed, `lean` into strafes, a landing `dip`, and up to four of your own (`effects.add`).
- **Camera presets:** `first_person`, `first_person_raw`, `first_person_lively` (bob, kick, lean, dip), `shoulder`, `chase`, `wide`, `top_down`, `inspect`, `spectator`, `watcher`, `shot`.
- **The director** shows one camera and interpolates once per frame with the clock's remainder. It cuts, or blends (eye, orientation the shorter way, field of view) to the incoming camera's live pose with an ease. With `auto` it shows the highest-priority enabled camera, using the blend set for each pair or the default. A teleport between a tick and a frame shows at once.
- **Setups:** `FirstPerson`, `ThirdPerson` (the body turns toward where it goes), and `Player` with both views and `toggle`, as in Pogo Lab (`V`).

- **Movers** set a collider's velocity before the tick, so riders are carried exactly: `Slide` (lifts, doors, bridges; an edge driven to a target at a top speed, with optional easing and a mirrored partner), `Turn` and `Path` (up to 16 points, once, looping or back and forth).
- **Zones** report what a character's feet are in: `below(y)` and `area(lo, hi, action)` with `Kill`, `Save` (a `Checkpoint`: feet and facing), `Launch` and `Gravity`. Setups have `respawn_at(checkpoint)`.
- **Interaction:** `Focus` finds the loose body or collider in front of the eye; `Carry` holds one on the rigid world's grab spring at a hold point and throws it (`light()` and `crate()` presets); `Use` turns a button into presses or hold time.
- **Intent** can carry a world-space wish (`world`, `wish`) instead of axes, for AI, scripted movement and replays.

- **Cinematics:** a `Shot` is a timed move along a smooth path through up to 12 points, travelled at even speed, with an aim (`At` a target moving between two points, `Along` the path, or `Keyed` angles), field-of-view and roll keys, and an ease. A `Sequence` plays shots in order, flowing on or cutting; `pace(seconds)` times a flowing move so it lasts that long with matched speed at every join. A sequence is a camera body and aim, so it runs inside an ordinary camera. `Cinematic` plays one on a director and lands in another camera (the player's) with a blend that ends exactly on it; `skip` goes straight to the landing.

- **Player options:** `Options` holds what players expect to set (field of view, look speed, invert, first or third person, shoulder, distance, stabilization, head bob, shake, toggle or hold for sprint and crouch, skipping cinematics). `camera` and `player` apply them to the kits' own settings, and `filter` turns held sprint and crouch into toggles. `options_panel` is a ready-made `kit.ui` panel that edits them; it lays itself out on input and paints into the game's label layer on either renderer (Pogo Lab, `O`).

Every game and tool with a player is built on these parts: Pogo Lab (first and third person, options), Tidebreak (lift, bridge, gates, the cell, falls, checkpoints and its opening fly-through), Maintenance Bay (shared rigid world, pushing, crates, flight), Terrain Lab (a walker on the streamed terrain's collision mesh) and Skytrail, whose plane is a controller of its own that a chase camera follows, with a flyover at the finish. The design is in `docs/play/DESIGN.md`.

## Sound

The [`audio`](src/audio) layer is the engine's sound system, built on `kit.audio` (a miniaudio port with a WASAPI device), with `kit.synth` and `kit.music` for procedural sound and music. All five stages of [the design](../docs/audio/DESIGN.md) are in place:

- **`AudioSystem`** opens the device (`game()`, `low_latency()`) or renders offline (`offline(rate)`, then `render`) for tests and export. Its state lives on the heap, so the game's value can move. `set_enabled` turns sound on and off; `listen` places the listener from the camera; `tick` advances cooldowns.
- **Buses** are `kit.audio` mixer tracks under a master: music, world, ambience, voice, interface and reverb. `volume(bus, value, seconds)` tweens one.
- **Cues** are recipes for sounds: bus, 2D or 3D, falloff, volume and pitch variation, looping, an instance limit that steals the oldest or refuses, cooldown, fade-in, and `pitched` (false skips the pitch resampler, for fixed-pitch procedural sound that must come out exactly). Presets: `click`, `footstep`, `impact`, `loop_3d`, `bed`, `stinger`. Variations are audio files (`add_file`, decoded or streamed) or procedural renderers (`host`, any value with public `render_frames`, `reset_to`, `channels`, `sample_rate` and `total_frames`), mixed freely. Every voice is made when its variation is added, and rendering allocates nothing. `play` returns a `Voice` that stops working when its slot is reused.
- **Falloff** presets: `natural`, `gameplay`, `large`, `near`, `flat` (no falloff, still panned).
- **Emitters** follow a moving thing with a looping cue, start within range, fade out beyond it or when switched off, and take volume and pitch for hums that follow speed.
- **Live renderers** (`live`) also have a public `command(c: Command)`. `host_live` puts one behind a wait-free queue that the audio thread drains before each block it reads, so the game steers procedural sound with `send(voice, command)` and never touches state the audio thread is using. `host` and `host_live` return the system's own copy; `host_owned` also calls the renderer's `free` at shutdown. `play_variation` starts a chosen variation, for renderers that idle silently until commanded.
- **Procedural sound** (`procedural`): `impacts(s, count, falloff, seed)` is a pool of positional `kit.synth` impact voices, struck with `play(s, surface, impulse, size, at)` (metal, pipe, wood, stone, glass, gravel) or `steam`; `instrument(s, preset, polyphony, cue)` is a `kit.synth` polysynth on the music bus, played with `note_on`, `note_off`, `sustain`, `bend`, `param` and `set_preset` (by name) through the synth's own command ring; `harbour(s, seed)` plays `kit.synth`'s harbour ambience as a bed.

- **Scheduling.** `now()` is the engine's clock in frames; `play_at`, `play_variation_at` and `stop_at` start and stop voices on it, with a fade, sample-accurately.
- **Music** (`music`): a `Music` director holds up to 16 tracks, each with a `Tempo` (bpm and beats per bar): audio files (`file`, streamed), rendered clips (`clip`), live scores (`score`) and `kit.music`'s adaptive player (`adaptive_track`). `play(track, fade, sync)` crossfades to a track starting `Now`, on the next `Beat` or on the next `Bar` of the one playing, and returns the frame it starts at; `stop` fades out the same way, and `stinger(cue, sync)` lands a stinger cue on the beat or bar.
  - **Generated music:** `render_brief(brief, rate)` composes a `kit.music.gen` brief and renders it into a `Clip` that loops seamlessly (the reverb tail is folded onto the start); `generate(brief, rate)` does it on a thread of its own, then `ready()` and `take()`.
  - **Live scores:** `sequence(score, rate, looping)` plays a `kit.music` score sample-accurately on its own polysynth, exactly as `kit.music.player` renders it offline, looping at the end of its last bar.
  - **Adaptive music:** `state(state, quantize)` or `intensity(0 to 1, quantize)` changes the state on the player's beat, bar or phrase; `adaptive_stinger(kind, sync)` waits for the next beat or bar; `layers(mask)` solos layers; `adaptive_state()` and `adaptive_transitions()` report what the audio thread is doing. The player renders its six synths a frame at a time, about a third of a core in release builds.

- **Effects** (`fx`): every bus ends in an effect node: a low-pass that glides in octaves, a smoothed gain with ducking, a level meter (`level(bus)`) and a chain of up to four effects (`Effect`, any value with a public `process(buf, frames, channels)`; `buses.fx(bus).add`). An idle node leaves the samples exactly as they were. The master's chain holds a peak limiter (transparent below 0.98); the reverb bus's holds the room reverb, fed by sends from the world and voice buses.
- **Snapshots** (`mix`): `snapshot(snap, seconds)` fades in a mixer state (bus volumes, cutoffs, reverb level) and returns an id for `release(id, seconds)`. Snapshots stack (volumes multiply, the lowest cutoff wins), applied by `tick`. Presets: `paused()`, `cinematic()`, `underwater()`, `focus_lost(level)`, or build one with `Snapshot {}.set(bus, volume, cutoff)`. `volume(bus, …)` sets the game's own level under them.
- **Pause and focus.** `pause(on, music)` holds the world, ambience and voice buses (and music if asked) where they are; the interface bus never pauses. `focus(has)` follows `Config.focus`: `Keep`, `Duck` (down to a quarter) or `Mute`.
- **Ducking.** Music and ambience duck under the voice bus by default; `duck(bus, under, depth, threshold, attack, release)` sets any pair, `no_duck(bus)` stops it.
- **Reverb rooms** (`room`): `room(box(…))` or `room(sphere(…))` adds a zone with a `Room` (`small_room`, `hall`, `cave`, `corridor`, `outdoors`, `dry`); the listener's zone, blended across its fade margin and smoothed, sets the reverb and the world and voice sends each `tick`. Outside every zone it is `outside(room)`, dry until set.
- **Occlusion.** A cue with `occlusion` (on in `impact()` and `loop_3d()`) gives each voice its own effect node. `occluder(o)` sets an `Occluder` (`blocked(from, to)`, 0 to 1) that `tick` asks for every playing voice; a blocked voice drops to 0.35 and is low-passed to 700 Hz. `occlude(voice, amount)` sets it by hand.

- **Device loss.** `lost()` is true while the device is gone (unplugged, disabled, a failed driver); `tick` reopens the default device once a second and sounds carry on where they were. `Config.null_device` runs a real device thread on the null backend, and `inject_loss` simulates a loss, for checks.
- **Recording.** An offline system can `record(seconds)` what `render` produces and `save_recording(path)` a WAV: each game's check leaves a listening render beside its previews.
- **Player options** (`audio/options`): `AudioOptions` holds a volume per bus in ten steps (squared, so they sound even), sound on or off (the device), what losing focus does, the dynamic range (full, or night mode: a compressor on the master) and mono output; `apply(system, seconds)` puts them on. The play layer's `options_panel` shows them as its **Audio** tab when the game passes its `AudioOptions` to `arrange` and `route` (null keeps the single Player page); `route` says which side changed (`Change.Player` or `Change.Audio`).
- **More procedural sound:** `Hum` and `hum_cue` (a machine's drone, for emitters), and `Wind` with `wind(system, level, seed)` and `wind_level` (noise that brightens and swells with its level, gusting).

### The game's side: `play/sound`

`sound.sound(system, seed)` gives a game sensible sound in a few lines:

- `listen(system, pose, dt)` each frame, from the player's `pose(frame)` (the setups' linked pose).
- `character(system, scene, character, dt)` each tick: footsteps by distance walked (longer, harder strides running), landings by fall speed, jumps; on the material underfoot (`mark` scene colliders and `mark_rigid` rigid bodies as `Metal`, `Pipe`, `Wood`, `Stone`, `Glass`, `Gravel` or `Silent`; `default` for the rest, `loose` for unmarked dynamic bodies). `footstep_cue` swaps in a game's own footstep cue.
- `physics(system, scene)` after the scene's `end`: a rigid body that has just struck something knocks once, by its material and the speed it lost, with a per-body gap.
- `machine(body, cue, top_speed)` and `machines(system, scene)`: a hum whose level and pitch follow a mover's speed, quiet when it stops.
- `cinematic(system, cinematic)` holds the cinematic snapshot while a cut-scene holds the camera.
- `Walls { scene }` is an `Occluder` from the scene: three rays from beside the listener to the sound.

The games use it: Pogo Lab (footsteps and landings by surface, the lift's hum, the options' Audio tab, muffled behind the options), Maintenance Bay (steps on the deck, wooden crates knocking on metal, the bulkhead's motor, the bay's and the annex's reverb, walls), Skytrail (wind with speed, a bell at each gate, bright through it and dull past it, a finish arpeggio, music composed at start-up on a thread, muffled behind the settings) and Tidebreak (below).

Tidebreak's relay sound runs this way: the game works out its packed controls each tick and sends them when they change; the audio system plays a live copy that matches the original mixer sample for sample (`tide-check` compares them). Over it: adaptive music by stage (calm on the pier, exploring with the cell, tension at the valve, action from the bridge to the gate, victory at the beacon), hums on the lift, the bridge and the gate leaves, the cell knocking as metal, the cinematic mix through the opening, M muting everything and the pause menu muffling the station.

## Drawing a UI overlay

[Tidebreak's HUD](../games/tidebreak/src/tide_hud.str) uses native client pixels for the final overlay and a separate logical scale for layout. The 3D scene and the older rectangle canvas can keep their own dimensions. The font and panel assets are shared across frames. The [pause menu](../games/tidebreak/src/tide_menu.str) binds XML and CSS to a persistent `kit.ui.runtime.Session`. Its text joins the HUD's draw list and glyph atlas. Set `Window.client_input` when the overlay uses full client coordinates. Other hosts retain framebuffer mouse coordinates.

[Skytrail](../games/skytrail/src/game.str) draws the same kind of overlay on both renderers from one draw list. A native Vulkan frame lays the list out at client resolution, scaled from canvas units and offset by the canvas letterbox, and submits it with `sgpu.overlay_list`. Every other target (the software window, offscreen snapshots) paints it over `color.pixels` with `pixels.render` after the canvas. Its [settings panel](../games/skytrail/src/settings.str) is a `kit.ui` session that keeps the framebuffer mouse coordinates and scales them into the session's pixels. It lays itself out on input with `Layer.init` and the mapping of its last frame, so a click works even before anything has been drawn.

The `ui` layer holds everything that knows about `kit.ui` and `kit.text`; the `gpu` layer only sees generic quads ([overlay.str](src/gpu/overlay.str)). Import the bridge as `use kit.strata3d.ui.gpu as sgpu`; its calls take the `*vulkan.Gpu` first.

1. Create an [engine UI layer](src/ui/layer.str) and keep it alive through presentation. Register each immutable straight-alpha RGBA image once per device with `sgpu.ui_image(g,id,&pixels)`. Caller-defined image IDs and atlas page numbers occupy separate namespaces.
2. After `Renderer.begin`, call `Layer.begin` with physical dimensions, scale and a fixed number of label slots. Reuse a slot for each persistent label. Call `measure` and `paint` on that slot, interleaving images, nine-slice panels, clips and solids in the layer's draw list.
3. Call `sgpu.overlay_list(g,&layer.list,&layer.pages)` once before `Renderer.finish`, then end the atlas frame. The GPU backend copies draw data and dirty texels, including partial rows. It acknowledges the captured revisions only after successful submission. Keep the atlas alive until the host presents. The final pass draws over the tone-mapped scene and legacy canvas in list order. Free the layer on shutdown.
4. For a software target, [pixels.render](src/ui/pixels.str) paints the same commands over a matching pixel buffer with a borrowed table of images. It leaves GPU upload state untouched.

### Slug outlines and world lettering

[Book](src/ui/outlines.str) associates Slug glyphs with UI image IDs and explicit view boxes. Use distinct IDs for images and shapes. Assign a different catalog key to different content, even if both atlases have the same generation. Add outlines before submitting the frame. The GPU retains one curve/band texture pair per device. It synchronously replaces both textures when the key or generation changes. Preload fixed symbols to keep that cost out of gameplay.

- Use `outlines.draw` and `sgpu.overlay_shapes` for ordered, clipped UI geometry. The software counterpart is `pixels.render_shapes`. Small text uses A8 glyph masks. After measuring a label, `Layer.paint_auto` uses its shaped glyph positions when the complete label has registered outlines for the selected display face and the em is at least 32 physical pixels. Otherwise the whole label uses the bitmap path.
- Use `sgpu.world_shape` with an origin and two basis vectors, then submit `sgpu.world_outlines` before the overlay with the same catalog. World glyphs blend into the HDR scene with depth testing and no depth writes. They use a fixed ink color and receive tone mapping. They do not participate in lighting or cast shadows.
- Tidebreak [preloads](../games/tidebreak/src/tide_type.str) its SVG icons and Segoe UI Bold outlines once. The pause heading and waypoint use the display pass. The [station and boat signs](../games/tidebreak/src/tide_art.str) use a single world batch. The shared [fragment shader](../shaders/slug.frag) follows the kit shader with separate descriptor sets and the CPU evaluator's linear-segment guard.

Run `.\build.ps1 ui-bench` for 31 warmed samples per mode at 1280×720. GPU display timestamps include tone mapping, exclude readback and exclude the world lettering rendered earlier. HUD preparation time covers CPU work through overlay submission. The benchmark checks for one outline upload and no further dirty glyph bytes during sampling.

### Image filtering

Both backends smooth UI images by default. Tidebreak packs the two rounded panel profiles into one nine-slice sheet. Resizing the window reuses the sheet and the Slug curves.

The [UI shader](../shaders/ui.frag) and software renderer interpolate premultiplied RGBA within each submitted sprite or nine-slice cell. This keeps hidden colors in transparent pixels and neighboring sprites out of the result. Enlarging uses one bilinear sample. Shrinking uses up to four samples per axis, so supply a smaller source for reductions much beyond 8×. UI filtering is independent of scene MSAA.

For pixel art, import `kit.strata3d.gpu.overlay` and use `sgpu.ui_image_filtered(g,id,&pixels,overlay.Filter.Nearest)`. Set `filter:overlay.Filter.Nearest` on the corresponding `pixels.Image` for software rendering. Register the same source under separate IDs if both modes are needed.

`.\build.ps1 gpu` includes the [UI readback test](../tools/src/ui_check.str). It compares Vulkan and software output at 100%, 125%, 150% and 200% and checks filtering, atlas bleed, clipping, opacity, adjacent batching, dirty uploads, invalidation and stale glyph rejection. It compares Slug coverage against the kit CPU evaluator and exercises an atlas revision and world-space occlusion.

## Materials and lighting

### Textured materials

The Vulkan mesh pipeline consumes UVs and signed tangents from `geometry.Vertex`. The [shared material shader](../shaders/surface.glsl) evaluates maps and alpha cutoff for both forward shading and the GI prepass. Untextured materials use set zero and skip the texture reads. The vertex and instance strides remain 48 and 128 bytes.

| Field in `texture.Maps` | Upload as sRGB | What the channels multiply |
| --- | --- | --- |
| `base` | Yes | RGB multiplies base color, alpha multiplies geometry opacity before the cutoff |
| `normal` | No | Tangent-space XYZ, positive Y, with handedness from the mesh |
| `orm` | No | Red scales indirect light, green scales roughness, blue scales metalness |
| `emission` | Yes | RGB multiplies emission color and luminance |

For example, with `kit.strata3d.texture`, `kit.strata3d.material` and `kit.strata3d.vulkan` imported, load the maps once per device.

```strata
fn copper(g: *vulkan.Gpu) -> ?u32 {
    let color = g.load_texture("assets/copper.png",true)
    let normal = g.load_texture("assets/copper-normal.png",false)
    let orm = g.load_texture("assets/copper-orm.png",false)
    if color == null || normal == null || orm == null { return null }
    return g.texture_set(texture.Maps { base: color, normal: normal, orm: orm })
}
```

Assign the returned ID to `instance.surface.maps`. Set `base_color`, `base_metalness` and `specular_roughness` to one to use the full values from the maps. Set `emission_luminance` above zero for an emissive map. All four maps are optional. Pass separate grayscale images to `texture.pack_orm` to combine their red channels. Missing channels default to white.

- [texture.str](src/core/texture.str) loads PNG, JPEG and BMP using the built-in Windows codecs. Use `texture.load(path,allocator)` for CPU access or pass your own straight-alpha RGBA8 `texture.Pixels` to `gpu.upload_texture(&pixels,srgb)`. Inputs are limited to 16,384 pixels per axis and 64 megapixels in total, subject to device limits.
- Upload is synchronous and the CPU pixels can be released on return. The [sampler](src/gpu/sampling.str) repeats, filters trilinearly and enables up to 8× anisotropy when supported. Formats with linear blit support get a full mip chain. Other supported formats use the base level.
- The device caches identical texture sets. Group adjacent instances by set to keep them in a single draw. Mixed sets preserve submission order. Handles survive resize and are released on device teardown. Individual texture eviction, streaming and texture references in asset import/export are still pending.

### Forward+ lighting

After `renderer.begin`, call `renderer.lights()` to get the current Vulkan [lighting scene](src/core/lighting.str). Each frame starts with studio lighting. Keep the returned pointer within the frame. This example uses `kit.math.linalg as v`.

```strata
let lights = renderer.lights()
if lights != null {
    lights.clear()
    lights.ambient = 0.3
    lights.exposure = 1.0
    lights.directional(v.vec3(-0.3,0.9,-0.5),v.vec3(1.9,1.65,1.3))
    lights.point(v.vec3(1.0,1.0,-2.0),4.0,v.vec3(6.0,1.5,0.4))
}
```

- Submit up to 128 lights in total. Positions and radii use world units. Intensities use linear RGB. A directional vector points toward the source. A spot direction points out from the source. Pass the inner and outer cone cosines in decreasing order. The add methods return false on capacity overflow or invalid radius, direction or cone.
- [Compute](../shaders/cluster.comp) builds a 128-bit mask for each 16×16 pixel tile and 24 logarithmic depth slices. Tiles grow to cap mask storage at 16 MiB per target. The final slice extends to infinity. The [lighting loop](../shaders/surface.glsl) tests spot cones at the receiver and always includes directional lights. With no local lights, dispatch is skipped. A graphics queue without compute uses the all-lights path.
- Set `instance.surface.flags` to `material.UNLIT` or `material.NO_BOUNCE` to bypass lighting or the screen-space gather for a receiver. These are runtime flags. The asset format and 128-byte instance stride are unchanged. `gpu.clustered`, `gpu.heatmap` and `gpu.indirect` switch behavior without rebuilding pipelines.
- Enable `gpu.profile.enabled` to collect timestamps when supported. The window reads results from an earlier frame after its normal fence wait. The forward interval includes world geometry and MSAA resolve. The display interval covers tone mapping plus native canvas draws.

### HDR and display

Indexed meshes write linear radiance to an RGBA16F scene target. With MSAA, Vulkan resolves the floating-point samples before the [display shader](../shaders/display.frag) applies exposure and tone mapping. A single fullscreen triangle handles both tone curves. The [compositor](src/gpu/display.str) draws the background first, blends the world over it using resolved coverage, then draws the HUD. Offscreen frames can also use the same composition path with `gpu.submit_batches`.

- Set `lights.exposure` after `renderer.begin` and any `lights.clear()`. This is a linear multiplier. The default is 1.0 and each doubling adds one stop.
- Set `gpu.curve` to `display.REINHARD` (default) or `display.FILMIC`. The filmic option uses a fitted curve. Both share one pipeline. The output is gamma-encoded SDR on a UNORM surface. HDR here refers to the internal lighting range.
- Flat-only scenes such as Skytrail and the diagnostic heatmap keep their authored display colors. When a scene mixes flat world triangles and indexed meshes, the renderer linearizes flat colors and shares depth testing and tone mapping. Canvas colors are independent of exposure.

### Renderer direction

Keep material features in the shared forward shader when the vertex interface, attachments and fixed-function state are compatible. Use per-instance flags for material choices and frame data for lighting options. Introduce a separate pipeline for work that needs different state, such as depth-only shadows, or for a measured bottleneck. Keep the all-lights path as a reference when changing culling.

With HDR and textured materials in place, the next milestones are planned in this order.

1. **Shadows.** Start with directional shadows, then add spot lights and measure the cost of updating shadow maps.
2. **Temporal rendering.** Track previous transforms, motion vectors and history validity across resizes and camera cuts. Stabilize AO and indirect light, then compare temporal AA with MSAA.
3. **Maintenance bay demo.** Exercise these features together with repeated props, mixed materials and many small light volumes. Keep Material Lab as the smaller controlled comparison.

## Building assets

Start with cargo.str. The field case combines a carved SDF shell with mesh hardware. The recipe owns the dimensions, placement, module selection and materials.

1. Implement `solid.Shape.sample` for a record containing the adjustable parameters. [solid.str](src/mesh/solid.str) supplies negative-inside primitives, finite repetition, rotation, join, intersection and subtraction. A cutter can assign its own material to the inside of a recess.
2. Call `Model.bake` on a domain enclosing the complete field. For a conservative distance field, `Model.bake_adaptive` also skips empty blocks and merges flat patches in a sparse octree. [model.str](src/mesh/model.str) splits triangles along material transitions and groups the resulting parts by material and movable layer. Add bevelled blocks and revolved profiles directly to these parts for precise small details.
3. Use workbench.str as an example of GPU upload, reuse and layer transforms. Edits to the mesh rebuild it synchronously. Changing paint or camera reuses the uploaded geometry unless automatic detail selects a new level.
4. Use [wavefront.str](src/mesh/wavefront.str) for portable geometry. Run `./build.ps1 bake` to generate the three example presets in the repository's `exports` directory without opening a window. Run `./build.ps1 workshop-preview` to regenerate these screenshots.

A fine grid helps resolve narrow vents. The assembled hardware includes separate intersecting parts and is intended for rendering and editing. The atlas uses planar charts with a shared scale and padding. It does not bake textures. The static glTF reader handles GLB or embedded buffers and triangle meshes. For the scope and limits of each stage, see the asset pipeline roadmap.

Run `./build.ps1 bake-s3d` twice to compare a cold three-level bake and a cache hit, `./build.ps1 export-glb` to generate the preview GLB and embedded glTF pair, and `./build.ps1 meshopt-bench` to measure vertex cache optimization.
