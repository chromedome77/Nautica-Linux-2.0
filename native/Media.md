# Player latency

Select a file in Music or Videos, press Space to pause, then seek with the arrow keys or release the scrubber. Player sends the new position on release. While dragging, a short delay coalesces changes. A paused video seek still displays a frame.

## Work per request

* The [broker](host/media/media_service.nmedia) opens and authorizes the file for each play and seek. Each decoder gets an independent position on the verified file in a private namespace without network or graphics devices. The broker rechecks sharing before output. Unchanged-file metadata may be reused on a seek.
* [MP3](PlayerMP3.cpp) uses the system libmpg123 and libsoxr. The worker sends duration, offset and input channels once decoded PCM is available. A missing worker, rejected header, startup timeout or unavailable library falls back to FFmpeg. [mpg123's length and scan documentation](https://www.mpg123.de/api/group__mpg123__status.shtml) explains when a file length is an estimate. For headerless VBR, scan before reporting length. Seeks start on a 40 ms grid to preserve resampler phase, decode history and discard the lead-in.
* [CPU volume and metering](PlayerPCM.cpp) apply the integer gain and measure 48 peaks in the same native call. Stereo output uses 480 frames at 48 kHz. The playback client requests 20 ms. Microphone and system capture retain 60 ms. The server controls actual scheduling and buffering, including [per-client minimums](https://docs.pipewire.org/page_man_pipewire-pulse_conf_5.html).
* For video, start decoding alongside stream discovery. The worker signals a ready frame through an event descriptor. The broker atomically replaces one of three RAM-backed slots. [Swift](Swift/Apps/Player.swift) maps the frame for texture upload and the compositor reuses the GPU texture for display. Preview stays at 960 × 540 and 24 fps. [FFmpeg's hardware acceleration notes](https://ffmpeg.org/ffmpeg.html#Advanced-Video-options) describe the cost of moving frames back to system memory. A GPU-resident pipeline would need a new comparison.

## Reproduce

Run from this directory on a Native desktop with FFmpeg, libmpg123, libsoxr, NumPy, Bubblewrap and PipeWire installed. Set lib to the extracted package directory to compare builds. The fixtures are seeded noise, silence and test patterns. None of these commands plays to a physical output.

```sh
lib=/usr/lib/pacific-native
python3 -IB tests/player_latency.py "$lib" 5
python3 -IB tests/player_monitor.py "$lib" 10
python3 -IB tests/player_video.py "$lib" 10
python3 -IB tests/player_output.py "$lib"
```

The first probe measures command handling to the first processed block, excluding the output device. The second goes through the request pipe, a private PipeWire null sink and a monitor. It includes capture latency. The third times the first complete frame in the broker, before display. Compare medians and p90 on the same host. Physical output needs a separate loopback measurement.

On a CUDA-enabled FFmpeg installation, run `python3 -IB tests/player_decode.py` to compare two and four CPU threads with NVDEC and GPU scaling. It times five shuffled runs per method with 96 synthetic H.264 frames at each resolution. The benchmark runs locally outside Player's decoder sandbox and reads only its own generated files.
