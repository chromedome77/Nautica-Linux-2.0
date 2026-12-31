# Music, links and pictures

Start in **Player → Playlist**. Use **⌘F** for YouTube Music search. Results and playback use the official site in your browser. Paste a copied song link with **⌘V** to give it a title. Player keeps the canonical song URL and your title locally. It discards sharing parameters. Only a deliberate action opens a link. Online playback, controls and video visibility belong to YouTube Music. The [YouTube developer policies](https://developers.google.com/youtube/terms/developer-policies) rule out a hidden embedded player.

**V** shows or hides a local video or an embedded album picture. Player keeps a video’s existing decoder and clock running while hidden so it can show the current frame immediately, including when paused. Hidden video still costs decoding time. A separate on-demand FFmpeg process gets a verified descriptor for the current track and reads one attached picture. It cannot access the network. Stop or changing tracks clears the temporary frame.

**M** opens the stereo mixer. Its 200 Hz and 4 kHz crossovers split the output of stereo or headphone rendering into three bands, each adjustable from −12 to +12 dB. Flat settings preserve the original integer volume calculation. Reduce Master if a boost makes the peaks reach the red zone. The mixer affects only Player’s local audio.

**T** opens Themes. Choose a palette or edit the two background and two visualizer colors using the desktop color picker. The separate Player preference domain stores settings and the playlist. Sharing can hide tracks without losing their positions. A stale session cannot overwrite another session’s playlist.

**Audio Output** offers plain Stereo or 3D Surround for headphones in one of seven rooms. Player remembers the choice. The [renderer](host/media/spatial_audio.nmedia) places five virtual speakers at 0°, ±30° and ±115°. Stereo is spread over all five: part of what both channels share goes to the centre, what differs goes to the rear pair, delayed and diffused. 5.1 files keep their own channels and the bass channel is limited to 120 Hz.

[rooms.tsv](rooms.tsv) is the one list of rooms, read by the menu and the renderer. Add a line to add a room. Wall reflections come from the room's size, the reverb from its decay times. Everything is linear, so it becomes one set of impulse responses per room and playback adds no delay.

The dummy-head measurements are used relative to their average over all directions. Used raw, as before 189.1, they contain the ear canal resonance, which the listener's own ears add again, and have no bass. With both channels alike that made 2–4 kHz about 16 dB louder than 125 Hz to 1 kHz. A filter now gives the middle and the sides of every room the balance of plain stereo, and `tests/test_media.py` holds it within 4 dB from 125 Hz to 12 kHz.

## Focused checks

From the Native source directory, with the Swift toolchain and an extracted package, run the following. The Player tests use synthetic noise and test patterns. They do not download media.

```sh
lib=/usr/lib/pacific-native
tmp=$(mktemp -d)
swiftc -static-stdlib -I "$lib/Kit" Swift/Apps/PlayerLibrary.swift tests/PlayerQueueTests.swift "$lib/Kit/libPacificNativeKit.a" -o "$tmp/test"
"$tmp/test" "$tmp"
python3 -IB tests/pcm.py "$lib/libpacific-pcm.so"
python3 -IB tests/player_controls.py "$lib"
python3 -IB tests/player_modes.py /path/to/Desktop "$lib" "$tmp/modes" 1
python3 -IB tests/player_library.py /path/to/Desktop "$lib" "$tmp/controls" 2
```

# Player latency

Select a file in Music or Videos, press Space to pause, then seek with the arrow keys or release the scrubber. Click or drag the timeline in Player or the Now Playing widget. Both show the selected time while you drag. For music, release to seek once, even while paused or with Player minimized. For video, pausing a drag briefly also requests a preview frame.

## Work per request

* The [broker](host/media/media_service.nmedia) opens and authorizes the file for each play and seek. Each decoder gets an independent position on the verified file in a private namespace without network access. Only the hardware video worker receives graphics device access. The broker rechecks sharing before output. Unchanged-file metadata may be reused on a seek.
* [MP3](PlayerMP3.cpp) uses the system libmpg123 and libsoxr. The worker sends duration, offset and input channels once decoded PCM is available. A missing worker, rejected header, startup timeout or unavailable library falls back to FFmpeg. [mpg123's length and scan documentation](https://www.mpg123.de/api/group__mpg123__status.shtml) explains when a file length is an estimate. For headerless VBR, scan before reporting length. Seeks start on a 40 ms grid to preserve resampler phase, decode history and discard the lead-in.
* [CPU volume and metering](PlayerPCM.cpp) apply the integer gain and measure 48 peaks in the same native call. Stereo output uses 480 frames at 48 kHz. The playback client requests 20 ms. Microphone and system capture retain 60 ms. The server controls actual scheduling and buffering, including [per-client minimums](https://docs.pipewire.org/page_man_pipewire-pulse_conf_5.html).
* For video, start CPU decoding alongside stream discovery. The broker uses Linux splice to transfer complete RGB frames from the pipe into RAM-backed files without a Python frame buffer. Atomic replacement keeps a previously mapped frame valid. [Swift](Swift/Apps/Player.swift) maps the slot for texture upload. This path targets 24 frames per second.

## GPU handoff

The [selector](host/media/video_surface.nmedia) checks the render node, driver, renderer support, stream metadata and remaining duration. It tries NVIDIA VA-API on progressive 8-bit 4:2:0 H.264, HEVC, VP9 or AV1 video with square pixels, even dimensions up to 4096 per axis, at least 2560 × 1440 pixels in total and at least three seconds left. Unsupported material and software desktops keep the CPU path. Set `PACIFIC_VIDEO_CPU=1` before starting a session to disable the attempt.

The [worker](PlayerVideo.cpp) exports NV12 planes as DMA-BUF descriptors. The [renderer](Swift/Bridge/PlayerVideo.c) imports them with EGL and runs color conversion and scaling into a reusable 960 × 540 texture. This avoids a download of every decoded frame into host memory and a second upload. GPU conversion and driver-internal transfers can still occur. Hardware presentation follows the source timestamps up to 60 fps. Both paths keep the same preview resolution.

One frame can be outstanding. The decoder holds it until the renderer acknowledges sampling. CPU decoding continues until the first successful handoff. On a timeout or rejected frame the broker keeps or restarts CPU playback at the playback clock. The audio stream continues independently.

## What changed

Median request times on one workstation with synthetic media, in milliseconds. The 159.2 audio and preview overhaul and the 160.1 GPU handoff were measured on the same host. The monitor includes capture. The preview timing ends before display.

| Request | 158.1 | 159.2 | 160.1 |
| --- | ---: | ---: | ---: |
| MP3 play to processed PCM | 51.29 | 4.13 | 4.00 |
| MP3 seek to processed PCM | 99.97 | 5.84 | 5.73 |
| Play to private PipeWire monitor | 58.58 | 23.81 | 23.77 |
| Paused seek and resume to monitor | 127.58 | 26.41 | 21.22 |
| 1080p first preview | 150.26 | 77.15 | 74.71 |

The hardware path in 160.1 targets sustained playback. In a packaged 4K H.264 test, the first CPU preview arrived at 133 ms and the first DMA-BUF at 540 ms. Those are single broker observations, before scanout. Forced rejection after handoff returned playback to CPU. In a separate Swift Player run, the first 2.4 seconds included 55 distinct GPU frames. Pause, scrub and GPU resume passed. Actual startup varies with source, load and driver.

## Reproduce

Run from this directory on a Native desktop with FFmpeg, libmpg123, libsoxr, NumPy, Bubblewrap and PipeWire installed. Set lib to the extracted package directory to compare builds. The fixtures are seeded noise, silence and test patterns. None of these commands plays to a physical output.

```sh
lib=/usr/lib/pacific-native
python3 -IB tests/player_latency.py "$lib" 5
python3 -IB tests/player_monitor.py "$lib" 10
python3 -IB tests/player_video.py "$lib" 10
python3 -IB tests/player_output.py "$lib"
```

On a compatible NVIDIA host with libva-nvidia-driver, run `python3 -IB tests/player_surfaces.py "$lib"` for the 4K handoff, forced fallback, paused seek and small-file checks. This test acknowledges descriptors without drawing. To check actual Swift rendering, run `PACIFIC_PILOT_VIEW=0 python3 -IB tests/player_gpu.py /path/to/Desktop "$lib" /path/to/evidence` in a private test session. It checks moving color bars, pause, scrub and GPU resume.

The first probe measures command handling to the first processed block, excluding the output device. The second goes through the request pipe, a private PipeWire null sink and a monitor. It includes capture latency. The third times the first complete frame in the broker, before display. Compare medians and p90 on the same host. Physical output needs a separate loopback measurement.

On a CUDA-enabled FFmpeg installation, run `python3 -IB tests/player_decode.py` to compare two and four CPU threads with NVDEC and GPU scaling. It times five shuffled runs per method with 96 synthetic H.264 frames at each resolution. The benchmark runs locally outside Player's decoder sandbox and reads only its own generated files.
