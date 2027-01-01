# Stereo Stack

![Four stereo stacks in Champagne, Silver, Midnight and Walnut, playing](Themes.png)

A spectrum display, a cassette deck, a tuner and an amplifier, stacked on your desktop. Everything on the front works, and it has real sides, a top and a back.

- **The display and the needles show what you hear.** 36 bands from 50 Hz to 16 kHz, with the highest lamp staying for a moment. The needles have weight.
- **The dial tunes your own music.** Each folder in `~/Music` is a station, and so is what you dropped. Without folders, each track is one. Nothing comes from the internet.
- **Open Music…** pulls out a drawer with your music as cassettes. Click one or drag it over, and it plays. What you drop on the player goes into the drawer too. [More about the drawer](../#disc-deck).
- **RECORD makes a mixtape.** It puts the track that is playing on your list, which becomes the first station. Press it again to take the track off. No audio is copied or recorded.

![The spectrum display stands on the left. The cassette deck and the tuner stand on the amplifier beside it](Sections.png)

- **It comes apart.** Right-click and the four sections lift off each other. Drag one on top of another or beside it, and it snaps into place. They are solid and never pass through each other. The card beside it also has three ready arrangements.

For a standalone build, run `./build OUT GLM "Stereo Stack"` from the parent folder. On software OpenGL, the renderer uses fewer segments for small parts and a lighter shadow filter. Turning the camera reuses the existing shadows until a part or the light moves. No graphics permission change is required.

| Control | What it does |
| --- | --- |
| BASS, TREBLE, BALANCE, VOLUME | Drag or scroll. The first three stop briefly in the middle |
| LOUDNESS | Lifts bass and treble when the volume is low |
| IR, 8K, 12K | Take away rumble below 30 Hz, or everything above 8 or 12 kHz |
| TAPE SELECT | Normal is plain, CrO2 has softer treble, Metal is warmer |
| HUE | Changes the color of the display |
| TUNING | Drag it along the dial, or scroll from station to station |
| REW, FF | Change the track. Hold them to wind |
| STOP | Stops. Once stopped, it opens the cassette door |
| POWER | Switches the lights and the music off |

Keys: Space plays, ← and → change the track, ↑ and ↓ the volume. B, T and N turn bass, treble and balance down, with Shift up. [ and ] tune, O is loudness, H hue, M tape, R record, L the door. Right-click for themes, size and the rest, or press ⌘I. The jacks are only for looks.

*The picture is drawn by the app's own 3D code. On the test computer it uses about a third of one processor core while playing, and none when stopped.*

It is built together with [Disc Deck](../#build). `make.py` places the controls, `../Stack.swift` says what they are for, and everything else comes from the [parts](../#parts-for-a-new-device) that any device can use.

By User 0101 + Claude. The front follows a picture of a vintage stereo, without any connection to a maker.
