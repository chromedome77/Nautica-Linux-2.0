# Pacific Adaptive Engine

A service that watches this computer, finds what slows it down, and changes only what was proved to help here. It is written in Swift, needs no administrator rights and no GTK, and tells honestly what it can't do. What of the specification is built, and what isn't, is in [STATUS.md](STATUS.md).

    ./build.py                      the engine, its recovery program and the app, into build/
    ./build.py --tests && PACIFIC_ADAPTIVE_HOME=$(mktemp -d) build/checks
    Tests/service.py daily          the engine as systemd runs it, with the limits of its unit: always before it is installed
    Tests/service.py compile        the same with hundreds of short programs
    Tests/service.py failures       the same with crashes and stops at the wrong moment
    pacific-adaptive help           all commands

**Turn On** in the app copies the engine to `~/.local/lib/pacific-adaptive` and starts it with systemd, now and at each login. It begins with “Observation Only”. To stop it without the app:

    systemctl --user disable --now pacific-adaptive.service

## Modes

| Mode | What it may do |
|---|---|
| Observation Only | Measure and report |
| Manual Approval | Use a change after you approved it |
| Conservative | Use proved changes by itself after 10 seconds of heavy load |
| Balanced | The same after 3 seconds |
| Performance | Also hold the power profile Performance during long work, if that was proved |

## What it can change

| Change | When | Proof on the first computer (Core Ultra 7 265KF, scx_lavd) |
|---|---|---|
| Background work without a window leaves two fast cores free, one on a processor with fewer than 12 | The processor is more than 85 % busy, and one command uses at least half of it | A small app starts in 98 instead of 188 ms, as on a calm computer (gain 37 to 54 %), and no picture of a desktop comes late. The work loses 8 % |
| Power profile Performance | Long work, only in the mode Performance | No gain, so it is not used |

Tried by hand and not built, because they gained nothing: lower priority (`nice`, `SCHED_IDLE`: much weaker than a free core under scx_lavd), a Vulkan pipeline cache of our own (the driver's cache does it already: 91 → 0.4 ms, with or without ours), and a higher priority on the graphics card (programs get it already, and it made no difference).

**Why two cores.** The first version freed one, because a small app started nearly as fast with it. But then the app and the desktop share that core: while apps started during a compilation, 47 of 884 pictures of a desktop with 120 in a second came late, without the change 4 of 921, with two free cores none of 873. So a trial now counts late pictures, too, and a change that makes them more by one in a hundred is not used.

**What it does for Pacific-Native** (its apps are views of one program, so opening them starts nothing): little is lost there in the first place. Under full load the Dock still answers in 1 ms, and a window is dragged with 56.5 instead of 59.4 pictures a second on a screen with 60. With free cores it is 59.2. Programs of their own start as fast as in the table.

**How much it helps depends on the work.** With hundreds of short programs, as a compiler starts them, a small app opens in 100 instead of about 200 ms, at worst 105 instead of 260. A single steady calculation is sometimes handled well by the scheduler alone after a few seconds. Then it is 97 instead of 104 ms. On a computer that isn't fully busy the engine changes nothing.

**Short programs.** Most programs of a compiler begin and end between two looks. So the time of a command is counted as a whole, with that of its programs that have ended (`pae_used`). After the kernel's alarm the engine looks every second, and acts about 3 to 4 seconds after the work began.

## Memory: the watchdog, the notice and Codex

`pacific-adaptive-guard` is a small program of its own in C, with its memory locked, so that it still works when nothing is left. It runs without
the engine, and has a switch on the page Memory.

| Left of all memory | What it does |
|---|---|
| less than 12 % | says which program grows, and looks more often |
| less than 6 % | pauses the program that grows. A notification asks: Continue or End Program. A paused program loses nothing |
| less than 3 % | ends the program that grows, or else the largest one |

A part of the desktop is never paused or ended: without the window manager the whole session would be gone. Files in `/tmp` lie in memory, too;
it says so above 20 %.

**A leak is found long before that.** The engine tells steady growth from a cache, and a notification names the program, once for each run and again
when it has doubled. **Ask Codex** starts `pacific-adaptive-review`: Codex gets sizes, times, the name and version of the program, and the source if it
is Pacific's own. No files of the user, nothing that the program shows. It can only read, and answers in a few minutes. Its report and its
suggested change lie in `~/.local/state/pacific-adaptive/leaks`. Nothing of it is installed by itself. The leak of NVIDIA's driver that is known here
(how it was found in the full desktop sources) is named at once.

## How it is safe

1. **First written, then done.** Each change is a file in `~/.local/state/pacific-adaptive/open` before anything happens.
2. **A program of its own takes it back.** `pacific-adaptive-recover` is 100 lines of C without Swift. systemd starts it after the engine ended, however it ended, and at each login.
3. **Proof first.** In turns with and without, in changing order, nine rounds, on a cooled processor, while the work has been running for some seconds as in real use. The lower limit of the gain must be above zero, the gain above the noise (at least 3 %), the loss of the background work at most 15 %, pictures of the desktop not later than before, and each answer of the work right. A proof counts only for the same kernel, scheduler, processor and driver.
4. **Checked again in real use.** Two seconds after a change, small steps are measured. If they became slower, it goes back and pauses for an hour.
5. **Left alone:** programs with a window or sound, those of other users, those that chose their cores themselves, and all files.
6. **A trial that doesn't end is not repeated for ever.** It is counted on the disk before it begins. After two the engine leaves it alone and says so.
7. **Nothing else is changed by itself.** Source code, drivers, kernel, fans, power limits and the compositor get only advice.

## Files

| Place | What |
|---|---|
| `Engine/` | The service: `Capabilities` finds out what works, `Reserve` the free core, `Trials` the proofs, `Statistics` what decides, `Inspect` memory and shader caches, `Engine` the loop, `main` the commands; `engine.c` calls of the kernel, `recover.c` the recovery program, `guard.c` the watchdog for memory, `tell.c` the notifications with buttons |
| `Review/` | Swift review helper. Run `python3 -IB Tests/review.py` for the offline report, privacy and failure cases. |
| `App/` | The window. It is built with Pacific's SwiftUI, whose windows use GTK 3 underneath |
| `Shared/State.swift` | What the engine tells the app |
| `units/` | The four services for systemd |
| `Tests/checks.swift` | Checks of everything that decides, with real processes |
| `Tests/guard.py`, `tell.py` | The watchdog with programs that really use up a sealed group's memory, and the notifications |
| `~/.local/state/pacific-adaptive/journal.jsonl` | Every change, trial and recovery. Lines are only added |

Measurements of processes and the graphics card come from `PacificTelemetry`, which Activity uses, too. Speed is measured with [PacificBench](../benchmark/README.md).

## Other programs, and why not Foundation's Process

The engine starts other programs with `pae_start` and waits with `pae_finish` in `Engine/engine.c`. Foundation's `Process` learns about the end of a program through a socket of the kind that `RestrictAddressFamilies=AF_UNIX` forbids. Then `waitUntilExit` never returns, and the watchdog ended the engine 16 times on 2026-12-24. By hand it worked, because only systemd sets that limit. The limit stays, since the engine needs no network.

The separate on-demand review unit can use Foundation Process. The network restrictions on the measurement service do not apply to it. Version 0.2 build 2 looks up the shared Desktop and Native trees under Projects/NauticaOS. The reviewer uses bounded source excerpts, aggregates compositor errors by component and discards a stale suggested diff after a failed review. It runs only when requested. The watchdog, notifications and emergency recovery still use the small C programs.
