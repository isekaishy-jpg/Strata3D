# Skytrail

A sunset flight through eight mountain gates, and the smallest complete game built on Strata3D. The plane, terrain, water, rings and lettering are all drawn in code, and it runs on either the software rasterizer or Vulkan.

The sound is generated too, on the engine's audio system: wind that rises with the plane's speed, a bell at each gate (bright through it, dull past it), an arpeggio at the finish, and music composed by `kit.music` on a thread of its own while the course loads. It goes muffled behind the settings and runs silent without an audio endpoint.

## Run it

Use a Strata checkout with its matching `std` and `kit` directories. Development and testing used Strata 1.7.0 with optional pointers and allocator interfaces. The compiler and kits are evolving together, so use the same checkout for both.

From PowerShell in this folder, set `STRATA_HOME` to the checkout containing `target/release/strata.exe`, or put the compiler on PATH.

```powershell
.\build.ps1 run
```

With Strata on PATH, `strata run` also works. The release build produces `build/release/Skytrail.exe`. The executable needs no separate game assets.

| Control | Action |
| --- | --- |
| Space | Start, pause, resume or fly again after the finish |
| W / S or Up / Down | Climb or descend |
| A / D or Left / Right | Bank left or right |
| R | Reset to the starting screen |
| Left click | Use the flight button, Settings, or the options inside the panel |
| Move mouse | Steer using relative motion during grabbed flight |
| Left Alt | Release the pointer without pausing. Click the playfield to grab again |
| Hold left and drag | Steer when Mouse Grab is off or raw input is unavailable |
| F11 | Toggle borderless fullscreen on the current monitor |
| F1 | Open or close Settings |
| Esc | Close Settings, or quit if the panel is closed |

Fly the center of the plane through the gold ring. The square shows where level, straight flight would cross its plane. It turns turquoise when lined up. The marks at the top right track hits and misses. Losing focus pauses the flight.

## Settings and renderers


The plane is a controller of its own on the engine's `play` layer: it publishes where it is, and a chase camera (a spring arm with a little lag) follows it, drawn between ticks for smooth motion. Finishing the course circles the plane once in a short flyover before settling back behind it.

Settings pauses flight. The panel is a `kit.ui` screen written in XML and CSS ([settings.str](src/settings.str)), and the HUD ([course_hud.str](src/course_hud.str)) is drawn as `kit.ui` commands. Both use real type through the engine's `ui` layer and look the same on either renderer. Choose Software or Vulkan, pick a mouse sensitivity, invert vertical mouse movement or hide the flight marker. Changes take effect immediately and last for this session. Closing the panel resumes a running flight unless the window lost focus.


On the Window tab, choose borderless fullscreen or windowed mode. The client-size presets are 960×540, 1280×720 and 1600×900. Choosing a size returns to windowed mode. VSync uses FIFO. When switched off, the renderer requests immediate presentation, then mailbox, then FIFO if neither is available.

Starting or resuming captures the mouse by default. Left Alt releases it until you click the playfield or start or resume flight. Settings, pause, focus loss, minimize and exit release it too. Turn Mouse Grab off to use the original drag controls.

Skytrail starts with Vulkan and falls back to software when unavailable. The Win32 path uses a graphics queue with presentation support, two frames in flight and a depth image and presentation semaphore per swapchain image. The sky, terrain, plane, HUD and settings are rendered at client resolution. The host requests 4× MSAA and resolves into the scene image before the display pass writes to the swapchain. It falls back to 2× or single sampling according to color and depth support. Offscreen renderers default to one sample. Set `renderer.samples` before selecting Vulkan to request more. Only headless Vulkan tests read the image back. The software backend uses the pixel buffer presenter.

A device needs a compatible UNORM surface format, a sampleable RGBA16F color attachment, D32 float depth and coherent host-visible memory. The SPIR-V modules ship as Strata arrays. Only editing the GLSL requires the SDK's `glslc` and running `./shaders/build.ps1`.
