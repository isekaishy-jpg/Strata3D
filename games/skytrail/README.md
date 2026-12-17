# Skytrail · Afterimage

Race 3.89 km from the lighthouses of Amber Sound to the finish at Solar Reach. Each gate is one bar of **Black Relay / Afterimage** away. The jet accelerates through Windspire, settles into the neon canal at Glass Harbor and makes one last sprint at sunrise.

## Play on Windows x64

Extract the whole ZIP and launch `Skytrail.exe`. Keep the `assets` folder beside it for music. On first launch type a callsign of 1–14 letters (A–Z), digits, hyphens or underscores and press **Enter**. Select **Play**, choose an airframe in the hangar and select a course to launch. Use the arrow keys and Enter or click a menu item. The jet flies forward automatically. Use **WASD**, the **arrow keys** or the **mouse** to steer.

Kestrel is balanced. Mistral banks faster and climbs more slowly. Solstice has broader wings and a stronger climb. Both Coastal Run and Ridge Rush cross the four districts at the same pace. Ridge Rush places gates on a different path with more vertical changes.

The dot shows where level flight would cross the next gate. It turns turquoise when you’re lined up. Two short marks indicate the centre bonus. Every fourth gate offers a choice of lines. Only one scores.

| Line | Base points |
| --- | ---: |
| Gold | 100 |
| Gold centre | 150 |
| Cyan | 250 |

A streak of 4, 8 or 12 hits earns a 2×, 3× or 4× multiplier, starting with that hit. Missing resets the streak. All 64 gates count toward the final grade. B starts at 13,500 points, A at 23,000 and S at 33,000. A flawless run with all 16 cyan gates scores **41,350**.

Use **Pilots** to create or switch between up to five local profiles. **Records** shows your best run per course with its date (UTC), aircraft, score and gate statistics. Pilot changes, last race selections and completed runs save automatically to two alternating files under `%LOCALAPPDATA%\Skytrail\`. If a file fails its integrity check the previous generation can be recovered. A warning appears when changes are only available for the session.

| Control | Action |
| --- | --- |
| Space | Confirm a selection, pause, resume or fly again after the finish |
| W / S or Up / Down | Climb or descend |
| A / D or Left / Right | Bank left or right |
| R | Restart the current race |
| Left click | Use the flight button, Settings, or the options inside the panel |
| Move mouse | Steer using relative motion during grabbed flight |
| Left Alt | Release the pointer without pausing. Click the playfield to grab again |
| Hold left and drag | Steer when Mouse Grab is off or raw input is unavailable |
| F11 | Toggle borderless fullscreen on the current monitor |
| F1 | Open or close Settings |
| Esc | Back, close Settings, pause a race, return home from pause or results, or quit from the main menu |

## Sound and timing

**Dead Current** loops through the title screen, pilot selection and hangar. The [Strata composition](music/dead_current.str) synthesizes an 80-bar track at 144 BPM. The game streams [the stereo FLAC](assets/dead_current.flac) on the interface bus alongside the shoreline and fades it out over 180 ms at launch. Returning home restarts the loop.

The shoreline, gulls, formation pass, hangar and menu sounds are synthesized in stereo. The passing aircraft and the Doppler shift follow a shared clock. The race audio adds different turbine pitches per racer, bridge wakes, gate cues and stronger reflections in Glass Harbor.

The original 100 BPM final mix comes from `strata run examples/black_relay_afterimage.str -- final` in the Strata repository. The game streams a 48 kHz stereo MP3 from [assets/afterimage.mp3](assets/afterimage.mp3). The flight takes 64 bars (2 minutes 33.6 seconds) and the last eight bars play over the results. Each bar spans 288 simulation ticks. The simulation and audio device use separate clocks, so long stalls can shift the timing.

[Turbines](src/turbines.str) synthesizes the detuned fans and air rush. [SkySound](src/sky_sound.str) mixes them with wind and separate bell patterns for hits, misses and the finish. Pausing, opening Settings or losing focus during flight pauses the track. The game still runs without an audio endpoint.

## Build from source

Use the matching Strata compiler and kits. From this folder with Strata on PATH, run the following commands.

```powershell
strata run
strata build
strata test src/skytrail_checks.str --both --timeout 240
strata run src/snapshot.str
strata run src/audio_preview.str
```

The release executable finds both tracks in the project’s `assets` folder from `build/release`. Ship the entire `assets` folder alongside `Skytrail.exe`. From the engine root, `.\build.ps1 run` launches the example. The snapshot program writes the opening shot, each district, results and both settings pages to `docs/`.

To rebuild Dead Current from this folder, render the 24-bit master with Strata, then encode the 16-bit game asset with Python and SoundFile. Keep all 6,400,000 frames for the loop. The render exports the Reed lead and the pulsing Tenor accompaniment as `docs/dead_current_lead` and `docs/dead_current_tenor`. Each has a MIDI score with the written notes and velocities and a dry WAV with the synth's glides and sustains. The Tenor runs through the pad bus so the kick ducks it and only the Reed feeds the lead delay.

```powershell
strata run music/dead_current.str
python -c "import soundfile as sf; x,sr=sf.read('docs/dead_current.wav'); sf.write('assets/dead_current.flac',x,sr,subtype='PCM_16')"
```

## Settings and renderers

The animated title and hangar use the flat triangle path on both backends. The engine's maritime module supplies layered sky colour, distance haze and animated waves with Fresnel highlights. Three nested light-space depth maps capture selected casters before the receiving surfaces are drawn. Visibility is filtered on the CPU per receiver triangle. These stylized effects are separate from the indexed Forward+ shaders.

The plane is a controller of its own on the engine's `play` layer: it publishes where it is, and a chase camera (a spring arm with a little lag) follows it, drawn between ticks for smooth motion. Finishing the course circles the plane once in a short flyover before settling back behind it.

Settings pauses flight. The panel is a `kit.ui` screen written in XML and CSS ([settings.str](src/settings.str)), and the HUD ([course_hud.str](src/course_hud.str)) is drawn as `kit.ui` commands. Both use real type through the engine's `ui` layer and look the same on either renderer. Choose Software or Vulkan, pick a mouse sensitivity, invert vertical mouse movement or hide the flight marker. Changes take effect immediately and last for this session. Closing the panel resumes a running flight unless the window lost focus.

On the Window tab, choose borderless fullscreen or windowed mode. The client-size presets are 960×540, 1280×720 and 1600×900. Choosing a size returns to windowed mode. VSync uses FIFO. When switched off, the renderer requests immediate presentation, then mailbox, then FIFO if neither is available.

Starting or resuming captures the mouse by default. Left Alt releases it until you click the playfield or start or resume flight. Settings, pause, focus loss, minimize and exit release it too. Turn Mouse Grab off to use the original drag controls.

Skytrail starts with Vulkan and falls back to software when unavailable. The Win32 path uses a graphics queue with presentation support, two frames in flight and a depth image and presentation semaphore per swapchain image. The sky, terrain, plane, HUD and settings are rendered at client resolution. The host requests 4× MSAA and resolves into the scene image before the display pass writes to the swapchain. It falls back to 2× or single sampling according to color and depth support. Offscreen renderers default to one sample. Set `renderer.samples` before selecting Vulkan to request more. Only headless Vulkan tests read the image back. The software backend uses the pixel buffer presenter.

A device needs a compatible UNORM surface format, a sampleable RGBA16F color attachment, D32 float depth and coherent host-visible memory. The SPIR-V modules ship as Strata arrays. Only editing the GLSL requires the SDK's `glslc` and running `shaders/build.ps1` from the engine root.
