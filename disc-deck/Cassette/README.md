# Cassette

![A clear cassette winding its tape from one reel to the other, turning over to side B and winding back](InMotion.webp)

A clear cassette that plays your music. It is a 3D model with working parts. The first half of your tracks is side A, the rest is side B.

- **The tape is really wound.** What has been played sits on the other reel. The reels turn at tape speed, 47.6 mm a second, so a full one turns slower than an empty one.
- **Turn it over in the middle** and you are in the middle of the other side. At the end of a side it turns over by itself.
- **You can see through it.** The plastic bends what is behind it a little and lets it show, on your desktop too.

| To | Do this |
| --- | --- |
| Play or pause | Click a reel, or press Space |
| Wind the tape | Drag a reel to the left or right |
| Turn it over | Click the label, or press F |
| Change the track or volume | ← and →, ↑ and ↓ |
| Turn, move, resize | Drag the plastic, Shift-drag, scroll or + and − |
| Move the light | Option-drag |

A right-click turns it to face you and opens a card with its options. It starts with what is in `~/Music`.

**Open Music…** pulls out a drawer with your music as cassettes. Click one or drag it over, and it plays. What you drop on the player goes into the drawer too. [More about the drawer](../#disc-deck)

![Clear Red, Clear Blue, Smoke and Sea Glass](Themes.png)

*Clear Red, Clear Blue, Smoke and Sea Glass. Both pictures are drawn by the app's own 3D code.*

It is built together with [Disc Deck](../#build) and shares everything except its shape (`make.py`) and its reels (`Tape` in `../Machine.swift`, `../Core/reels.cpp`).

By User 0101 + Claude. The shape follows a real cassette, without any connection to its maker.
