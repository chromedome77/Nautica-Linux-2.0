# Disc Deck

![Disc Deck in Ivory, Cream, Graphite and Navy, each turned a little differently](Themes.png)

A disc player you can pick up. It is a real 3D model: turn it, move the light, press its keys, and it plays your music.

It stands on the desktop by itself, with only its shadow. Clicks beside it reach what is behind it. Right-click it: it turns to face you and a card opens beside it. The card shows the player in each theme, and has the size, the light and your music. Changes take effect at once. **Keep in Front** decides whether it stays over other windows. **Show in a Window** puts it into an ordinary window.

**Open Music…** pulls out a drawer with your music as discs: one for each folder in `~/Music` and one for each loose track, with its cover if it has one. Click a disc or drag it onto the player. The lid opens, the disc flies in and plays. Music and folders that you drop on the player or into the drawer stay there until you take them out with ×. Your files are never moved or copied.

![The drawer beside the Stereo Stack, with a cassette being dragged from it to the deck](Drawer.png)

*The same drawer in Stereo Stack, where your music lies as cassettes. Sample titles.*

| To | Do this |
| --- | --- |
| Turn, move, resize | Drag, Shift-drag, scroll or + and − |
| Move the light and its shadows | Option-drag |
| Set the volume | Drag or scroll on the knob, or press ↑ and ↓ |
| Open and close the lid | Click the lid or the disc, or press L |
| Play or pause, change the track | Space, ← and → |

**2D** is the straight view of the same model. **Theme** changes its colours: Ivory, Graphite, Navy and Cream. FUNCTION switches between repeat all, repeat one and shuffle. DISPLAY switches between track, time, time left and title.

![The player closing its lid, turning, moving its shadow and showing its options](../docs/tour/player-in-motion.webp)

*Filmed on a test desktop. Limits: while it is kept in front it stays on one monitor, and more than one monitor is untested.*

## Build

Needs Pacific Swift, libepoxy, cairo, GTK 3, gtk-layer-shell, libpulse, ffmpeg, librsvg and the pinned GLM 1.0.1 (see `../tidepool/dependencies.sh`). `./build OUT GLM` writes `Disc Deck.app`, `Cassette.app` and `Stereo Stack.app`. A new folder with a `make.py`, an `Info.plist` and an `Icon.svg` becomes an app by itself. `python3 Tests/check.py OUT` tests it. The sound test plays silently and needs a running sound server and `XDG_RUNTIME_DIR`.

`Devices/make-player.py` and `Cassette/make.py` hold every measurement and material, built from the shapes in `Devices/parts.py`. `Core/device.cpp` draws any device described that way, so a new device needs a new list and no new drawing code. `Machine.swift` and `Stack.swift` hold what differs in behaviour. `Controls.swift` runs the ready-made controls, `Rack.swift` moves sections, `Tray.swift` is the card of options, `Drawer.swift` the drawer, `Shelf.swift` finds the music for it and `Devices/media.py` holds its cassette and disc. `Core/deck.cpp` plays, `Player.swift` keeps the tracks, `App.swift` is the window.

The other devices made from the same parts are [Cassette](Cassette/) and [Stereo Stack](StereoStack/).

## Parts for a new device

![One plate with a spectrum display, a needle meter, knobs, switches, a lamp, a jack, a button, a dial pointer, piano keys and a cassette](Devices/Parts.png)

`Devices/controls.py` has these ready. One line places a control at a spot measured in a picture and gives it its shape, material, movement and behavior. `Devices/sampler.py`, which draws the plate above, is the shortest example.

| Part | In `make.py` | In Swift |
| --- | --- | --- |
| Knob | `p.knob("bass",36,867,18)` | `controls["bass"]`, 0 to 1, remembered |
| Switch with two or more positions | `p.switch("tape",397,541,17,13,3)` | `controls["tape"]`, 0 to 2, remembered |
| Key, button | `p.key("play",…,"play")`, `p.button("standby",…)` | `play`, `stop`, `previous`, `next` and `standby` work without code |
| Needle meter | `p.meter("left",158,870,66,marks)` | `controls.measure("left", dB)` |
| Pointer on a dial | `p.pointer("dial",122,281,711,772)` | `controls.set("dial", 0.5)` |
| Spectrum display | `p.spectrum(83,158,363,291)` | `Columns`, fed by `player.scope(36)` |
| Lamp | `p.lamp("signal",33,71)` | `lights`, by its name |
| Cassette, any size | `p.cassette(124,483,321)` | `Winder` turns the reels and winds the tape |
| Plate, cabinet, window, screw, jack | `p.plate(…)`, `p.cabinet(…)`, … | |
| Any side of the device | `q=p.face(right,451)`, then the same parts on `q` | |
| Sheet metal cover with slots, socket, loudspeaker terminal | `q.cover(…,q.slots(…))`, `q.socket(…)`, `q.post(…)` | |
| Section that can be taken off | `p.unit("deck",459,684)`, before its parts | `Rack` moves and snaps it, `rack = Rack(m.units)` |

Bass, treble, balance, loudness, filters and tape sound are in `Core/tone.cpp`; a device only sets `player.sound`. While working on a shape, `RELIEF_CORE=1 ./build OUT GLM` builds just the 3D core and `Tests/relief.py` draws the device without a window.

By User 0101 + Claude. The shape follows a real tabletop player, without any connection to its maker. GLM is by G-Truc Creation, see `GLM-LICENSE.txt` in the app.
