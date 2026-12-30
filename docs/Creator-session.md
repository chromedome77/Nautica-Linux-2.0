# Nautica OS under load

## 1. Target process boundaries

```mermaid
flowchart TB
    subgraph Clients["Separate processes"]
        Shell["Nautica shell<br/>Dock and menus"]
        Lock["Lock screen<br/>Survives shell failure"]
        Apps["Built-in apps<br/>Risky apps first"]
        External["External apps<br/>Blender and others"]
    end
    Clients --> W["Wayland and labwc<br/>Windows and input"]
    Clients --> B["Broker<br/>Permissions"]
    B -->|Approved work| G["Governor<br/>CPU time and GPU memory"]
    G --> J["Workers<br/>Media and local AI"]
    W --> K["Linux kernel and hardware<br/>Frozen Arch snapshot"]
    J --> K
```

This is the destination. The diagram does not describe a shipped release. Keep frame and audio buffers off the permission channel. The window server owns focus and surfaces. A shell restart must never unlock the session or tear down unrelated clients. A permission grant authorizes a particular operation. Scheduling may delay a grant but cannot broaden it.

## 2. What this branch exercises

* Start with a temporary account and a fresh headless labwc instance. The opt-in `NAUTICA_SEPARATE_ACTIVITY=1` window mode opens Activity Monitor as a second Swift process from the same executable. It has its own Wayland surface, private mount and PID namespaces, read-only runtime, artwork, GPU device access and one Activity service. It gets no native data mount or general desktop service directory. The host service still checks process identity and permitted operations. The lab uses the outer compositor. Seat integration, focus, accessibility and broker review remain release gates.
* The remaining built-in views still share the shell. The default stays unchanged. Calculator is a useful control for this experiment. The lock keeper and compositor run independently. Lock testing here uses an empty headless display and no credentials.
* The broker checks the guest allowlist and launch budget. A separate session module owns restart limits, request framing and guest lifetime across a Swift restart. Both modules currently share a Python process. Existing service-specific permission paths still exist.
* The governor queries the first GPU in a disposable process. It times out, backs off and returns unknown if the driver stalls. Activity Monitor shows per-process memory where supported, free capacity and warning levels. Notifications require active monitoring, including a menu or widget summary. Warning headroom is the smaller of one quarter of capacity and the larger of one eighth or 1.5 GiB. Critical starts at half the warning reserve.
* At dispatch of a local chat, low headroom or a GPU client running Blender selects zero model retention after the reply. Ordinary requests keep their original duration. This cannot evict a running job or guarantee allocations. Never stop an arbitrary process to try to free VRAM. For the underlying behavior see [Ollama’s model lifetime controls](https://docs.ollama.com/faq#how-do-i-keep-a-model-loaded-in-memory-or-make-it-unload-immediately).
* Thumbnail work lowers the priority of its own dedicated thread. The load test applies the batch policy before starting each of its own render, export and model workers. It leaves the first two eligible logical CPUs out of those workers' affinity masks on systems with four or more available. These are soft scheduling choices. They neither reserve physical cores nor change system services.

## 3. Reproduce and recover

Build Native into `Native/Packages/native-build` from the retained source and dependency set. In the Native repository run the following with the matching Desktop source tree. Use a disposable test environment with GPU access. Treat the local screenshots as private since Activity Monitor sees real process names.

```sh
python3 -IB -m unittest discover -s native/tests -p 'test_*.py'
proof=$(mktemp -d)
python3 -IBu native/tests/creator_session.py ../Desktop "$proof"
```

The integration test only signals descendants of its own temporary display. It exercises window controls, freezes and kills the monitor, opens Calculator and Spotlight, relaunches the monitor, kills Swift, checks fresh navigation and keyboard input, and repeats the shell failure while locked. It never supplies a password. The 10-second startup grace and three-restart budget still apply. A successful run cannot demonstrate recovery of an in-process editor or the physical login seat.

Closing the test session removes the temporary account. Drop the opt-in variable to use the existing in-shell monitor. Keep the installed package untouched until compatibility, rollback and release checks pass.

## 4. Creator workload acceptance

Use the same hardware, display mode, power settings, test files, GPU drivers and input replay for each desktop. Preserve raw measurements and disclose losses. Run with and without capture. Overlap Cycles, 3840 × 2160 export, local inference, pointer drags, typing and a private MP3 test. Verify the rendered image, exported frame count, model completion, model release and input results. Report per-job throughput alongside latency so a governor cannot win by starving jobs. Record compositor presentation intervals, missed deadlines, input latency percentiles and audio underruns. A silent movie or a headless submit time alone cannot prove smooth physical playback.

### First local measurements

These results describe one RTX 5080 and a headless 1280 × 800 output configured at 120 Hz. Seven drags per pass. Profiling timestamps start at the first pending pointer motion in the Swift bridge and end on return from EGL swap. Several motions can coalesce into one sample. They exclude device transport and physical display time.

| Drag submissions | Count | Median | p95 | Worst | Above 8.33 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Idle | 419 | 3.34 ms | 8.20 ms | 11.35 ms | 16 |
| Under load | 353 | 5.82 ms | 11.25 ms | 21.36 ms | 51 |
| Under load with capture, separate pass | 296 | 3.46 ms | 18.71 ms | 32.28 ms | 94 |

The unrecorded run had a 14.97 ms p95 gap between consecutive drag submissions. The 120 Hz goal is open. Across 14 clicks and keypresses the median was 0.51 ms under load. Seeded MP3 play, resume and seek-to-monitor medians were 23.91, 11.15 and 26.19 ms over eight trials. Physical round trip and underruns remain unmeasured.

The synthetic export completed 300 H.264 frames at 3840 × 2160 using NVENC, paced to 30 fps. Cycles confirmed CUDA path tracing. The local model generated 1,536 tokens. The three GPU jobs held memory concurrently during 23 samples while the audio test was active. A separate 96-token test released the model after the governor recognized the private Cycles loader. Peak sampled GPU utilization was 100%. A single pair of short runs cannot establish an advantage over any other desktop.

## 5. Where I would take Nautica next

| Order | Priority | Evidence required |
| --- | --- | --- |
| 1 | Frame latency | Measure actual presentation at 120 Hz under sustained load. Report missed 8.33 ms budgets, p50, p95, p99 and worst interval. |
| 2 | Process isolation | Freeze and crash each extracted app. Keep input and audio live. Restart the shell in about a second with surviving windows and lock state intact. Move Player and Pictures behind narrow service channels next. |
| 3 | GPU-native media | Trace decode through presentation, count copies, test device loss and CPU fallback, and measure seek latency and dropped frames by codec. |
| 4 | Private storage | Verify System, Data and per-app Library separation, cross-app denial, restore and offline rollback. Keep the Library rollout on hold until separately cleared. |
| 5 | Professional audio | Measure physical input-to-output round trips with loopback hardware and count xruns under load at each sample rate and buffer size. |
| 6 | Reliability | Interrupt staged updates and document writes on disposable images. Boot the last known good version and verify document recovery byte for byte. |
| 7 | Hardware coverage | Repeat with mixed DPI and fractional scaling, display hotplug, suspend and resume, including NVIDIA. Check focus, lock state and audio routing after each transition. |

After the first three priorities, project restore should reopen documents, layout and audio routing together. Color-managed previews, HDR, creative-format Quick Look and offline, permissioned AI remain product goals. Include keyboard navigation, text input, assistive technology and third-party file dialogs, drops and screen sharing in every app migration.
