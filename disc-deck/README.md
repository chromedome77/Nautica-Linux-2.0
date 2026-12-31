# Disc Deck

![Disc Deck in Ivory, Cream, Graphite and Navy, each turned a little differently](Themes.png)

A disc player you can pick up. It is a real 3D model: turn it, move the light, press its keys, and it plays your music.

It stands on the desktop by itself, with only its shadow. Clicks beside it reach what is behind it. Right-click it: it turns to face you and shows what it can do in a bubble, such as themes, size and music. **Keep in Front** decides whether it stays over other windows. **Show Window** puts it into an ordinary window.

Drop music or a folder on the window, or choose **Open Music…**. Without that it starts with what is in `~/Music`.

| To | Do this |
| --- | --- |
| Turn, move, resize | Drag, Shift-drag, scroll or + and − |
| Move the light and its shadows | Option-drag |
| Set the volume | Drag or scroll on the knob, or press ↑ and ↓ |
| Open and close the lid | Click the lid or the disc, or press L |
| Play or pause, change the track | Space, ← and → |

**2D** is the straight view of the same model. **Theme** changes its colours: Ivory, Graphite, Navy and Cream. FUNCTION switches between repeat all, repeat one and shuffle. DISPLAY switches between track, time, time left and title.

![The player closing its lid, turning, moving its shadow and opening its bubble of options](../docs/tour/player-in-motion.webp)

*Filmed on a test desktop. Limits: while it is kept in front it stays on one monitor, and more than one monitor is untested.*

## Build

Needs Pacific Swift, libepoxy, cairo, GTK 3, gtk-layer-shell, libpulse, ffmpeg, librsvg and the pinned GLM 1.0.1 (see `../tidepool/dependencies.sh`). `./build OUT GLM` writes `OUT/Disc Deck.app` and `OUT/Cassette.app`. `python3 Tests/check.py OUT` tests it. The sound test plays silently and needs a running sound server and `XDG_RUNTIME_DIR`.

`Devices/make-player.py` and `Cassette/make.py` hold every measurement and material, built from the shapes in `Devices/parts.py`. `Core/device.cpp` draws any device described that way, so a new device needs a new list and no new drawing code. `Machine.swift` holds what differs in behaviour, the lid of one and the reels of the other. `Core/deck.cpp` plays, `Player.swift` keeps the tracks, `App.swift` is the window.

The second device made from the same parts is [Cassette](Cassette/).

By User 0101 + Claude. The shape follows a real tabletop player, without any connection to its maker. GLM is by G-Truc Creation, see `GLM-LICENSE.txt` in the app.
