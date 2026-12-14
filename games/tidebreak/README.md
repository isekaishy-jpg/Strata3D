# Tidebreak

Restore a coastal relay and clear the channel for a pilot boat. This standalone first-person level uses the same movement controller and rigid-body solver as the labs. It requires Windows x64 and Vulkan. The meshes, light map, sea, sky and sounds are generated locally.


Run `.\build.ps1 tide` or use `.\build.ps1 tide-build` to produce `build/release/Tidebreak.exe`. The build needs a matching Strata checkout with `kit.ui.runtime`, `kit.text.label`, `kit.text.slug`, `kit.text.slug_gdi`, `kit.vector` and the allocator-aware audio device API. The executable runs without an asset directory or an audio endpoint.

A new game opens with a short fly-through of the relay that lands in your view; press any key or click to skip it. Click to look around, move with **WASD**, sprint with **Shift** and jump with **Space**. The yellow diamond marks the next objective. Head left up the stairs to the power workshop. Use **E** to pick up the cell and bring it back to the east lift. Try **Q** to throw it into the socket. Hold **E** at the brake wheel until the turbine starts. Wait for the bridge to rise and its edge lights to turn green. Jump the remaining 1.5 m gap, open the gate and light the beacon. Watch the water from the end of the pier.

**C** crouches, **Left Alt** releases the mouse, **F11** toggles fullscreen, **H** hides the HUD, **M** mutes sound, **R** restarts and **Esc** pauses or resumes. Arrow keys also turn the camera.

The pause screen releases the pointer, silences playback and stops the simulation. Click a row or navigate with Tab, Shift+Tab or the arrow keys and activate with Enter or Space. Switch fullscreen, vertical sync, audio, look speed or the interaction key (E/F). Prompts follow the binding. The menu's restart and quit actions need a second activation. Escape cancels a pending confirmation. Settings last for the running session.

The bridge slides out below the landing before lifting to deck height. The sea gate retracts into slotted piers. Both use [box subtraction](../../engine/src/mesh/clearance.str) at level construction so the instanced geometry and collision use the same pocket walls. The separate SDF mesher is available for sculpted assets.

Run `.\build.ps1 tide-check` for a deterministic traversal, including a dropped cell, a successful throw, the lift ride, a missed jump, checkpoint recovery and the closed door. Run `.\build.ps1 tide-preview` to test native presentation, resize, menu navigation, settings and HUD visibility in a hidden window and render the HUD preview plus seven HUD-free views. The walkthrough uses the controller at 120 Hz and checks moving bodies against the static level during deployment. The preview checks for overlapping, coplanar faces on differently coloured axis-aligned boxes. The preview also opens the engine's audio system, muted. `tide-check` renders the sound offline: the relay's own matches its original mixer sample for sample, the music follows the stages, the lift hums, and it leaves a listening render in `docs/tidebreak.wav`.

Carrying the cell · Brake wheel · Bridge deploying · Spillway · Sea gate opening · Pilot launch

Tidebreak's HUD and pause menu are the reference for the engine's UI overlay; see [Drawing a UI overlay](../../engine/README.md#drawing-a-ui-overlay).
