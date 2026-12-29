# Tidepool

Open Tidepool in Applications. Pick a play box, type a short prompt and press Return. The examples under the prompt run on click. Everything runs locally. The app understands a defined set of phrases. It uses no model calls or API keys.

| Play box | Prompt | What changes |
| --- | --- | --- |
| Ramps | `land 12 m away at sunset and launch` | The surveyor adjusts the angle and, if necessary, the speed. The ball runs up a motorized ramp and flies toward the centre of the deck. |
| Astronomy | `astronomy and altitude 12000 and orbit` | Change the circular orbit around a planet of Earth’s radius. Mass is in Earth masses and time is accelerated. |
| Nautical | `nautical and wind 8 and trim 40 and set sail` | A sailing model combines current and a wind component proportional to sin(2 × trim). |
| Aerospace | `aerospace and thrust 2 and burn 3 and lift off` | A vertical rocket accelerates at a constant thrust-to-weight ratio, then coasts under gravity. |
| Particles | `particles and 50000 particles and play` | A fountain emits independent ballistic droplets with randomized velocities. |

**Compare a shot.** Choose Ramps, set the distance and press Design. Try `high arc` or `low arc`. The ramp drive reaches the specified speed at the lip. From there PhysX 5.9.1 steps a rigid sphere and deck at 480 Hz, with motion constrained to the X-Y plane. The dots predict vacuum flight to equal centre height. They omit the drive and bounce. The recorded number is the first deck contact or water entry, which can be farther than the equal-height range. Water entry ends the trajectory. Use Copy plot and paste into Calculator → Study to graph the parabola. Tidepool runs independently.

**Camera.** Drag to orbit, Shift-drag or WASD to pan, Option-drag to roll and scroll to zoom. Shift-scroll changes the field of view. The Camera inspector gives precise control. In 2D the grid spacing is one metre except in Astronomy, where one grid cell is one Earth radius. Ruler switches to side view and measures a drag in the plane. Use the timeline to scrub, Space to play or pause, and period for one frame. Click the canvas before using keys if the prompt has focus.

**Save work.** Type `save as harbor`, then `open harbor` or `repeat harbor at sunset`. A saved scene stores settings, camera and placed models. The local library is editable JSON in `~/.local/share/tidepool/recipes.json`. Give copies different names. Each change can be undone with the Undo icon or Command-Z.

**Reuse assets.** In Assets, place a model and adjust X, Y, Z and size. The origin is the launch point, Y points up and positive Z points toward the initial camera. Try `add lighthouse at 7 -2.45 -6 and add sailboat at 3 -2.45 -5 and save as cove`. In another box press Kit on the saved row, or type `add kit cove at 4 -2.45 -7 scale 0.8`. Placement is relative to the first added model. Scene props are visual. They do not add collision shapes to the flight. Use up to 32 objects. Rendered water, reflections, rain, spray and exhaust are visual effects. The sailing, orbit and rocket experiments are simplified models for exploration.

## Ultra Real

Select **Ultra Real** in the lower right corner of the 3D coast or press **U**. **Classic** restores the original scenery. Camera → Forest trail, Lighthouse cove and Sunset bay are three starting points. Home returns to the experiment. Astronomy and the 2D ruler keep their original views. Save a scene to retain its look and weather. Existing 1.0 scenes default to Classic.

**Sky & Wind** controls the sun, wind speed, cloud drift, day cycle and branches independently of simulation playback. A day lasts 200 seconds. Moving the hour slider stops the cycle. In Nautical the same wind speed drives the sailing model. Tree motion affects scenery only. Try `sunset bay and moving clouds`, `forest trail and wind 10`, `hour 8.5 and day cycle` or `freeze clouds and freeze time and still trees`. In a preview the weather advances for the requested seconds even after the experiment has ended.

The native OpenGL renderer requests 4.3 for compute culling and indirect indexed draws. OpenGL 3.3 uses CPU culling and instancing. Set TIDEPOOL_CPU_LOD=1 to exercise this path. The 512-slot terrain cache fills from procedural height fields as patches enter the view. Each patch selects one of four resolutions based on projected height error. A fixed edge ring keeps neighboring levels connected. Firs, rocks and ferns each have three levels. The near fir combines reduced wood geometry, scanned needle sprays and recursive lateral shoots. Four crossed projections represent each far tree. Shape and wind vary with position and orientation. Transitions are discrete. Mesh and texture assets stay resident. Epic Nanite, disk streaming and occlusion culling are outside this implementation.

The packaged scenery is ready for offline use. To reproduce the LODs, use Python 3.14 with NumPy and meshoptimizer 0.2.30a0 and run `python3 Tools/bake.py /path/to/empty-cache` with a writable cache directory. The script downloads only pinned files, verifies SHA-256, and writes the assets. Allow about 550 MB of cache space. Credits and licenses are in Assets/Credits.txt.

## Short prompts for agents

Reuse a named scene or kit before generating new geometry. Run the installed binary with one prompt, or render the world at a given simulation time in seconds to a new PNG without opening a window. Previews never change the library.

```sh
app="$HOME/Applications/Tidepool.app/Contents/MacOS/Tidepool"
"$app" --prompt "repeat the moon jump at sunset"
"$app" --render "high orbit and follow" 2 orbit.png
"$app" --render "land 12 m away and 2d" 1 shot.png
```

- `Recipe.swift` owns settings, limits, kinematics and timeline. `Prompt.swift` maps commands onto those settings, handles presets and validates saved scenes. Extend these before adding another input path.
- `World/World.h` is the interface between Swift and the renderer and rigid body simulation. `World/Mesh.hpp`, `Island.hpp`, `Survey.hpp` and `Models.hpp` contain reusable geometry. Append new enum cases so saved numeric IDs remain stable.
- `App.swift` and `Paint.swift` are the Pacific AppKit window and controls. Use grouped icons with short captions. Keep one blue primary action. Check the full and 930 × 635 views in both appearances.
- `World/Coast.cpp` owns EGL, camera, readback and render passes. Particles use one point draw per effect. `Assets/particles.vert` derives each particle from its ID and time, so scrubbing needs no particle history or per-frame position upload. Static terrain and unchanged frames are reused. The camera, surface shaders and sky require OpenGL 3.3 or later. See [credits](Assets/Credits.txt).

## Rebuild and check

This standalone app is built separately from OS packages. Use the Nautica Desktop worktree and the installed Pacific Swift SDK. The tests also use the installed PacificNativeKit Calculator module. Dependencies include Bash, curl, CMake 3.31, Ninja, g++, pkg-config, libepoxy, Cairo and libjpeg. Dependency downloads are pinned by SHA-256. The first build can take several minutes. From this directory run

```sh
stage=$(mktemp -d)
./dependencies.sh "$stage"
./build.sh "$stage"
pacific build "$stage/Tidepool.app" --json
./Tests/preview.sh "$stage/Tidepool.app"
__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1 TIDEPOOL_SOFTWARE=1 ./Tests/preview.sh "$stage/Tidepool.app"
./benchmark.sh "$stage"
```

The benchmark measures a 900 × 522 fountain viewport, including GPU readback and excluding the AppKit interface and compositor. It uses 10 warm-up frames and 100 measured frames per budget. At 100,000 particles on the RTX 5080 the medians were 0.73 ms for Classic and 2.45 ms for Ultra Real. The 95th percentiles were 0.75 and 2.48 ms. Both rendered internally at 1350 × 783. The interactive view caps the render width at 2020 pixels. Timing the renderer alone does not measure display FPS. In separate nine-second samples on a 2560 × 1440 Pacific test desktop, the fullscreen app submitted 59.1 frames/s to Wayland during Ultra Real fountain playback and 30.5 frames/s during weather-only animation in Sunset bay. These numbers describe one system. Use the standalone app installer `pacific install "$stage/Tidepool.app"` after verification.
