# What is built, and what isn't

The specification has twelve steps in its build order. This is where each one stands in version 0.1.

| Step | State | What there is, and what is missing |
|---|---|---|
| 1. Hardware and capability discovery | Built | `pacific-adaptive capabilities` tries out each interface and says yes, partly or no |
| 2. Telemetry | Built | Processor, waiting time (PSI), memory, temperatures; load, memory, temperature and power of an NVIDIA card. Missing: memory bandwidth of the graphics card, other makers' cards |
| 3. Baseline benchmarking | Built | 66 tasks of PacificBench, five rounds each, kept for each system. Not part of it: input latency and starting real apps |
| 4. Bottleneck detection | Built | Heat, a busy processor, full or lazily kept graphics memory, growing programs, large shader caches, tasks that became slower after an update. Missing: which program holds up the graphics card |
| 5. Transactional configuration | Built | Every change is written down first, and taken back by a program of its own |
| 6. Runtime resource policies | Partly | Two policies: free fast cores, power profile. For the graphics card there is none: the driver lets only administrators change time slices |
| 7. Shader and memory analysis | Partly | Leaks are told from caches by their growth, for own and graphics memory. A notification names the program, and Codex can look at it. A watchdog pauses a program before memory runs out. Shader caches are watched and have a budget that only warns. Missing: which line of source code leaks (Codex only suggests), hit ratios, single Vulkan objects |
| 8. Compositor optimization | Partly, measuring only | The window measures its own latency and dropped refreshes. The engine changes nothing in the compositor. Pacific's labwc now asks much less of NVIDIA's driver (measured in the full desktop sources). Damage regions, hidden windows, blur cost and direct scanout are not evaluated |
| 9. Staged source-code optimization | Mostly missing | `pacific-adaptive compare A B` tells whether a new build is really faster and gives the same output. The engine neither writes nor installs source code. Pacific Care has a staged way for repairs, and the two aren't connected |
| 10. Automated regression testing | Partly | `Tests/checks.swift` for the engine, `Tests/service.py` for the engine as systemd runs it, the live check after each change, `compare`, and the baseline after updates. Nothing runs by itself when Pacific's source changes |
| 11. Rollback and recovery | Built for its own changes | Watchdog, recovery after a crash and at login, and a trial that breaks off twice is not repeated. It keeps no older versions of programs, since it installs none |
| 12. Dashboard | Built | The app Adaptive Engine. Its toolkit, Pacific's SwiftUI, uses GTK 3 underneath. The engine doesn't |

Also missing: **profiling of Swift programs** (section 3: hotspots, reference counting, blocked main threads). It needs the package `perf`, which isn't installed, and this version contains no code for it.

## What may happen by itself

Only the low risk class: changes at run time that can be taken back, that were proved on this computer, and only in a mode that the user chose. Everything of medium and high risk (settings of apps, source code, services, drivers, kernel) stays advice.
